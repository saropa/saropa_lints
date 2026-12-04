/**
 * Tests for where doc-placement signals count (blockquotes, comments, status
 * areas), which trackers qualify, and where the diagnostic lands.
 */
import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';
import * as path from 'node:path';

import { computeDocPlacementDiagnostic, statesClosed } from '../../extensionChecks/docPlacementDiagnostic';
import { maskNonProse } from '../../extensionChecks/docPlacementMask';
import { DEFAULT_CLOSED_SIGNALS, DEFAULT_OPEN_SIGNALS } from '../../extensionChecks/docPlacementSettings';
import { createTrackerLookup, type TrackerFiles } from '../../extensionChecks/docPlacementTrackers';
const OPTIONS = { openSignals: DEFAULT_OPEN_SIGNALS, closedSignals: DEFAULT_CLOSED_SIGNALS, openIssuesDir: 'bugs/' };
const diagnose = (text: string) => computeDocPlacementDiagnostic(text, OPTIONS);
const closed = (text: string): boolean => statesClosed(text, DEFAULT_CLOSED_SIGNALS);

describe('docPlacement blockquotes and comments', () => {
  const masked = (text: string): string => maskNonProse(text.split('\n')).join('\n');

  it('recognizes fences inside blockquotes', () => {
    assert.ok(!masked('> ```\n> | High |\n> ```').includes('High'));
    assert.ok(!masked('> > ~~~\n> > | High |\n> > ~~~').includes('High'));
    // Leaving the quote ends the search, so a later fence cannot pair with it.
    assert.ok(masked('> ```\n\n## TODO\n\n> ```').includes('TODO'));
  });

  it('ignores headings and signals inside multi-line comments', () => {
    assert.strictEqual(diagnose('# T\n\n<!--\n## Open items\nSeverity: High\n-->\n'), null);
    assert.ok(diagnose('# T\n\n<!--\nStatus: Fixed\n-->\n\n## TODO\n'));
  });

  it('keeps unterminated comments and quoted openers as text', () => {
    assert.ok(diagnose('# T\n\n<!--\n\n## TODO\n'));
    assert.ok(diagnose('# T\n\nUse `<!--` here.\n\n## TODO\n\n-->\n'));
  });

  it('does not let a mid-line or indented opener span lines', () => {
    assert.ok(diagnose('# T\n\nText <!-- stray\n\n## TODO\n\nA --> B\n'));
    assert.ok(diagnose('# T\n\n    <!--\n\n## TODO\n\n-->\n'));
    assert.ok(!masked('a <!-- stray <!-- b --> c').includes(' b '));
  });

  it('does not close a comment on an arrow inside a fenced block', () => {
    assert.ok(diagnose('# T\n\n<!-- stray\n\n## TODO\n\n```mermaid\nA --> B\n```\n'));
    assert.strictEqual(diagnose('# T\n\n<!--\n```\nA --> B\n```\n## TODO\n-->\n'), null);
  });

  it('preserves line count and columns', () => {
    const lines = ['<!-- x', 'y --> | High |', '```', 'z', '```'];
    const result = maskNonProse(lines);
    assert.strictEqual(result.length, lines.length);
    assert.strictEqual(result[1].indexOf('| High |'), lines[1].indexOf('| High |'));
  });
});

describe('docPlacement closing status areas', () => {
  it('honors a status in the header area or under a status or finish report heading', () => {
    for (const text of [
      '**Status: Fixed**\n\n## TODO\n',
      '# T\n\n**Status:** Done\n\n## TODO\n',
      '## T\nStatus: Closed\n### TODO\n',
      '# T\n\n## Status\n\nStatus: Fixed\n\n## TODO\n',
      '# T\n\n## TODO\n\n## Finish Report (2026-12-03)\n\n**Status: Fixed**\n',
    ]) {
      assert.strictEqual(closed(text), true, text);
    }
  });

  it('ignores a status that belongs to one section', () => {
    for (const text of [
      '# T\n\n## Finding 1\n\nStatus: Fixed\n\n## TODO\n',
      '# T\n\n## Finding\n\n### Status\n\nStatus: Fixed\n',
      'Intro.\n\n## Finding\n\nStatus: Fixed\n',
      '## Finding 1\n\nStatus: Fixed\n\n## Finding 2\n',
      '### Finding\n\nStatus: Fixed\n\n## Next\n',
    ]) {
      assert.strictEqual(closed(text), false, text);
    }
  });
});

describe('docPlacement diagnostic location', () => {
  it('covers the triggering line and quotes it', () => {
    const diag = diagnose('# T\r\n\r\n<!-- c -->\r\n\r\n## Open items\r\n\r\nSeverity: High\r\n');
    assert.deepStrictEqual(
      [diag?.range.start.line, diag?.range.start.character, diag?.range.end.line, diag?.range.end.character],
      [4, 0, 4, '## Open items'.length],
    );
    assert.ok(diag?.message.includes('"## Open items"'), String(diag?.message));
  });

  it('points at a table cell and truncates a long custom match', () => {
    const cell = diagnose('# T\n\n| X | High |\n');
    assert.deepStrictEqual([cell?.range.start.line, cell?.range.start.character], [2, 4]);
    const long = computeDocPlacementDiagnostic('x'.repeat(200), { ...OPTIONS, openSignals: ['x+'] });
    assert.ok(long?.message.includes(`${'x'.repeat(80)}…`));
    assert.strictEqual(long?.range.end.character, 200);
  });
});

describe('docPlacement tracker packages and status', () => {
  const root = path.resolve('/repo');
  const at = (file: string): string => path.resolve(root, file);
  const contents = new Map<string, string>([
    [at('packages/a/pubspec.yaml'), ''],
    [at('packages/a/bugs/open.md'), '# Bug\n\n**Status: Open**\n'],
    [at('packages/a/bugs/done.md'), '# Bug\n\n**Status: Fixed**\n'],
    [at('packages/a/docs/plans/x.md'), '# x'],
    [at('packages/b/bugs/other.md'), '# other'],
    [at('bugs/root.md'), '# root'],
  ]);
  const files: TrackerFiles = { isFile: (file) => contents.has(file), read: (file) => contents.get(file) };
  const lookup = createTrackerLookup(
    {
      docPath: at('packages/a/plans/history/2026/report.md'),
      rootPath: root,
      openIssuesDir: 'bugs/',
      archiveGlob: '**/plans/history/**/*.md',
      isClosed: closed,
    },
    files,
  );

  it('accepts trackers of the own package and the workspace', () => {
    for (const reference of ['bugs/open.md', '../../../bugs/open.md', 'bugs/root.md']) {
      assert.strictEqual(lookup(reference), true, reference);
    }
  });

  it('terminates for a document that cannot be placed inside the workspace', () => {
    const scope = { docPath: 'Z:\\other\\a.md', rootPath: root, openIssuesDir: 'bugs/', archiveGlob: '', isClosed: closed };
    assert.strictEqual(createTrackerLookup(scope, files)('bugs/missing.md'), false);
  });

  it('rejects closed trackers, look-alike folders and other packages', () => {
    for (const reference of ['bugs/done.md', 'docs/plans/x.md', 'packages/b/bugs/other.md']) {
      assert.strictEqual(lookup(reference), false, reference);
    }
  });
});
