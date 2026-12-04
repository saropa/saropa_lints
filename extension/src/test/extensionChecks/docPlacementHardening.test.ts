/**
 * Tests for mid-line multi-line comments and tracker
 * paths that contain spaces or percent escapes.
 */
import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';

import { computeDocPlacementDiagnostic } from '../../extensionChecks/docPlacementDiagnostic';
import { DEFAULT_CLOSED_SIGNALS, DEFAULT_OPEN_SIGNALS } from '../../extensionChecks/docPlacementSettings';
import { markdownReferences } from '../../extensionChecks/docPlacementTrackers';

const flags = (text: string): boolean =>
  computeDocPlacementDiagnostic(text, {
    openSignals: DEFAULT_OPEN_SIGNALS,
    closedSignals: DEFAULT_CLOSED_SIGNALS,
    openIssuesDir: 'bugs/',
  }) !== null;

describe('docPlacement mid-line multi-line comments', () => {
  it('ignores headings inside one that is properly terminated', () => {
    assert.strictEqual(flags('# T\n\nText <!-- parked\n## TODO\nend -->\n'), false);
    assert.strictEqual(flags('# T\n\nText <!--\n\n## TODO\n\n-->\n'), false);
  });

  it('does not pair a stray opener with an arrow, a quoted closer, a fence or a later comment', () => {
    for (const tail of ['A --> B', 'Type `-->`', '```\n-->\n```', '<!-- real -->', 'x <!-- real\n-->']) {
      assert.strictEqual(flags(`# T\n\nUse <!-- here\n\n## TODO\n\n${tail}\n`), true, tail);
    }
  });
});

describe('docPlacement tracker path spellings', () => {
  const has = (text: string, expected: string): void => {
    assert.ok(markdownReferences(text).includes(expected), `${text} -> ${markdownReferences(text).join(' | ')}`);
  };

  it('reads whole paths from link targets and code spans', () => {
    has('See [x](../bugs/old%20crash.md#why).', '../bugs/old crash.md');
    has('See [x](<bugs/old crash.md> "title").', 'bugs/old crash.md');
    has('See [x](bugs/old crash.md).', 'bugs/old crash.md');
    has('See `plans/My Plan.md`.', 'plans/My Plan.md');
    has('See `bugs\\a b.md`.', 'bugs/a b.md');
  });

  it('keeps finding plain paths, labels and paths inside commands', () => {
    has('See bugs/a.md.', 'bugs/a.md');
    has('See [bugs/label.md](https://example.com/x).', 'bugs/label.md');
    has('Run `git mv bugs/a.md plans/b.md`.', 'bugs/a.md');
    has('See `bugs/a.md#part`.', 'bugs/a.md');
  });

  it('invents no fragment of a spaced or escaped name', () => {
    for (const text of ['See `My Plan.md`.', 'See my%20plan.md.', 'See [x](https://e.com/bugs/a.md).']) {
      assert.ok(!markdownReferences(text).some((found) => /^(Plan|20plan|0plan|bugs\/a)\.md$/.test(found)), text);
    }
  });
});
