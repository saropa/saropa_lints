/**
 * Tests for the doc-placement finish-report allowance: tracker resolution,
 * and fenced code handling.
 */
import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';
import * as path from 'node:path';

import { computeDocPlacementDiagnostic } from '../../extensionChecks/docPlacementDiagnostic';
import { DEFAULT_OPEN_SIGNALS } from '../../extensionChecks/docPlacementSettings';
import { createTrackerLookup } from '../../extensionChecks/docPlacementTrackers';

const ROOT = path.resolve('/repo');
const DOC = path.join(ROOT, 'plans', 'history', '2026.12', 'report.md');
const FILES = ['bugs/a.md', 'plans/PLAN_x.md', 'issues/a.md', 'plans/history/done.md', 'docs/plans/x.md', '../out/bugs/a.md'];
const EXISTING = new Set(FILES.map((file) => path.resolve(ROOT, file)));
const FAKE_FILES = { isFile: (file: string) => EXISTING.has(file), read: () => '' };
const CLOSED = [String.raw`^Status:\s*Fixed\s*$`];
const ARCHIVE = '**/plans/history/**/*.md';

/** Runs the default open signals with trackers resolved against the fake file set. */
function diagnose(text: string, openIssuesDir = 'bugs/'): unknown {
  const scope = { docPath: DOC, rootPath: ROOT, openIssuesDir, archiveGlob: ARCHIVE, isClosed: () => false };
  const isTracker = createTrackerLookup(scope, FAKE_FILES);
  const options = { openSignals: DEFAULT_OPEN_SIGNALS, closedSignals: CLOSED, openIssuesDir, isTracker };
  return computeDocPlacementDiagnostic(text, options);
}

/** A finish report whose "Open items" section holds `body`. */
function report(body: string): string {
  return `# Finish Report (2026-12-03): fixes\n\n## Verification\n\n- Not done: F5.\n\n## Open items\n\n${body}\n`;
}

const POINTER = '- `bugs/a.md` remains open.';

describe('docPlacement finish-report open items', () => {
  const tracked: Array<[string, string]> = [
    ['root-relative paths', '- Plan `plans/PLAN_x.md` stays active.\n- `bugs/a.md` remains open.'],
    ['document-relative links', '- See [bug](../../../bugs/a.md#cause).\n- See [plan](../../PLAN_x.md).'],
    ['a leading slash and backslashes', '- See /bugs/a.md.\n- See `plans\\PLAN_x.md`.'],
    ['a pointer on a continuation line', '- Locale work remains,\n  tracked in `plans/PLAN_x.md`.'],
  ];
  for (const [name, body] of tracked) {
    it(`ignores a section tracked through ${name}`, () => {
      assert.strictEqual(diagnose(report(body)), null);
      assert.strictEqual(diagnose(report(body).replaceAll('\n', '\r\n')), null);
    });
  }

  const stillOpen: Array<[string, string]> = [
    ['an untracked item', `${POINTER}\n- Fix the race.`],
    ['an unchecked box', '- [ ] Fix the race, see `bugs/a.md`.'],
    ['loose prose', 'The race is still unfixed.'],
    ['a tracker that does not exist', '- `bugs/missing.md` remains open.'],
    ['a pointer into the archive', '- See `plans/history/done.md`.'],
    ['a nested look-alike directory', '- See `docs/plans/x.md`.'],
    ['a file outside the workspace', '- See `../../../../out/bugs/a.md`.'],
    ['a URL', '- See https://example.com/bugs/a.md.'],
    ['an empty section', ''],
  ];
  for (const [name, body] of stillOpen) {
    it(`still flags ${name}`, () => {
      assert.ok(diagnose(report(body)));
    });
  }

  it('counts no tracker without a workspace folder or without a lookup', () => {
    const scope = { docPath: DOC, rootPath: undefined, openIssuesDir: 'bugs/', archiveGlob: ARCHIVE, isClosed: () => false };
    assert.strictEqual(createTrackerLookup(scope, FAKE_FILES)('bugs/a.md'), false);
    const options = { openSignals: DEFAULT_OPEN_SIGNALS, closedSignals: CLOSED, openIssuesDir: 'bugs/' };
    assert.ok(computeDocPlacementDiagnostic(report(POINTER), options));
  });

  it('accepts other spellings of the open-issues directory', () => {
    for (const dir of ['./issues/', 'issues\\', '/issues']) {
      assert.strictEqual(diagnose(report('- See `issues/a.md`.'), dir), null, dir);
    }
  });

  it('still flags pointer-only items in a document that is not a finish report', () => {
    assert.ok(diagnose(`# Audit\n\n## Open items\n\n${POINTER}\n`));
  });

  it('covers action sections nested in an appended Finish Report section', () => {
    assert.strictEqual(diagnose(`# Plan\n\n## Finish Report (2026-12-03)\n\n### Open items\n\n${POINTER}\n`), null);
    assert.ok(diagnose(`# Plan\n\n## Finish Report (2026-12-03)\n\nDone.\n\n## Open items\n\n${POINTER}\n`));
    assert.ok(diagnose(`# Plan\n\n### Open items\n\n${POINTER}\n\n## Finish Report (2026-12-03)\n`));
  });

  it('takes the report title from the first heading only', () => {
    assert.ok(diagnose(`# Plan\n\n# Finish Report\n\n## Open items\n\n${POINTER}\n`));
  });

  it('still evaluates the rest of the report', () => {
    assert.ok(diagnose(`${report(POINTER)}\n## Findings\n\n| X | Critical |\n`));
  });
});

describe('docPlacement fenced code', () => {
  for (const fence of ['```', '~~~', '````']) {
    it(`ignores open and closed signals inside ${fence} blocks`, () => {
      const quoted = (line: string): string => `# Notes\n\n  ${fence}md\n${line}\n  ${fence}\n`;
      assert.strictEqual(diagnose(quoted('## Open items')), null);
      assert.ok(diagnose(`${quoted('Status: Fixed')}\n## Open items\n`));
    });
  }

  it('does not let a fenced heading create a report or end a section', () => {
    assert.ok(diagnose(`# Plan\n\n\`\`\`\n## Finish Report (x)\n\`\`\`\n\n### Open items\n\n${POINTER}\n`));
    assert.strictEqual(diagnose(`\`\`\`sh\n# comment\n\`\`\`\n\n${report(POINTER)}`), null);
  });

  it('keeps evaluating text after a fence that is never closed', () => {
    assert.ok(diagnose('# Notes\n\n```\n\n## Open items\n'));
  });

  it('treats a code block inside an open section as untracked content', () => {
    assert.ok(diagnose(report(`${POINTER}\n\n\`\`\`\nfix me\n\`\`\``)));
  });
});
