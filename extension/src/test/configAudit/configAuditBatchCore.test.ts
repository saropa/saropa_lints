/**
 * "Re-check all folders" rules: which projects a batch audits (deduped,
 * nested folders, folders without a project), how its per-project waiters
 * settle, and how results add up for the summary.
 */
import * as assert from 'node:assert';
import * as fs from 'node:fs';
import * as path from 'node:path';
import {
  BatchWaiters,
  discoverBatchRoots,
  HAS_PROJECT_CONTEXT,
  ownFindingsOnly,
  RUN_ALL_COMMAND,
  tallyBatch,
  type BatchEntry,
  type RootSettlement,
} from '../../configAudit/configAuditBatchCore';

/** Absolute test paths, so `pathKey` resolution leaves them unchanged. */
const p = (...parts: string[]): string => path.resolve('/ws', ...parts);

/** A fake one-level project lookup from a folder-to-project table. */
function lookup(table: Record<string, string | undefined>): (folder: string) => string | undefined {
  return (folder) => table[folder];
}

describe('config audit batch: project discovery', () => {
  it('audits a project reached through two folders once', () => {
    const found = discoverBatchRoots([p('a'), p('a2')], lookup({ [p('a')]: p('a'), [p('a2')]: p('a') }));
    assert.deepStrictEqual(found.roots, [p('a')]);
    assert.deepStrictEqual(found.noProject, []);
  });

  it('keeps a nested project as its own root', () => {
    const found = discoverBatchRoots([p('mono'), p('mono', 'pkg')], lookup({
      [p('mono')]: p('mono'),
      [p('mono', 'pkg')]: p('mono', 'pkg'),
    }));
    assert.deepStrictEqual(found.roots, [p('mono'), p('mono', 'pkg')]);
  });

  // A nested folder without a pubspec is covered by the project around it.
  it('does not report a nested folder inside a project as having no project', () => {
    const found = discoverBatchRoots([p('app'), p('app', 'lib')], lookup({ [p('app')]: p('app') }));
    assert.deepStrictEqual(found.roots, [p('app')]);
    assert.deepStrictEqual(found.noProject, []);
  });

  it('reports a folder with no project, and finds nothing in an empty workspace', () => {
    const found = discoverBatchRoots([p('app'), p('docs')], lookup({ [p('app')]: p('app') }));
    assert.deepStrictEqual(found.noProject, [p('docs')]);
    assert.deepStrictEqual(discoverBatchRoots([], lookup({})), { roots: [], noProject: [] });
  });
});

describe('config audit batch: waiters', () => {
  const checked: RootSettlement = { kind: 'checked', findings: 2, skipped: 0, findingFiles: [] };

  it('settles every waiter of a root, matching any spelling of it', async () => {
    const w = new BatchWaiters();
    const first = w.wait(p('a'));
    const second = w.wait(p('b', '..', 'a'));
    w.settle(p('a'), checked);
    assert.deepStrictEqual(await Promise.all([first, second]), [checked, checked]);
  });

  it('ignores a settle nobody waits for and settles only once', async () => {
    const w = new BatchWaiters();
    w.settle(p('x'), checked);
    const pending = w.wait(p('a'));
    w.settle(p('a'), checked);
    w.settle(p('a'), { kind: 'failed', message: 'late' });
    assert.deepStrictEqual(await pending, checked);
  });

  it('settleWhere settles only the matching roots', async () => {
    const w = new BatchWaiters();
    const a = w.wait(p('a'));
    const b = w.wait(p('b'));
    const removed: RootSettlement = { kind: 'notRun', reason: 'removed' };
    w.settleWhere((root) => root.toLowerCase().endsWith('b'), removed);
    assert.deepStrictEqual(await b, removed);
    w.settle(p('a'), checked);
    assert.deepStrictEqual(await a, checked);
  });
});

describe('config audit batch: one batch at a time', () => {
  // Regression: a second batch shared the first's queue entries and cancel reported them in both.
  it('refuses a second batch until the first ends', () => {
    const w = new BatchWaiters();
    assert.strictEqual(w.begin(), true);
    assert.strictEqual(w.begin(), false);
    w.end();
    assert.strictEqual(w.begin(), true);
  });
});

describe('config audit batch: nested project findings', () => {
  /** A checked entry for [root] with one finding per file in [files]. */
  const entry = (root: string, files: string[]): BatchEntry => ({
    root,
    label: root,
    settlement: { kind: 'checked', findings: files.length, skipped: 0, findingFiles: files },
  });
  const counts = (entries: BatchEntry[]): number[] =>
    entries.map((e) => (e.settlement.kind === 'checked' ? e.settlement.findings : -1));

  // Regression: the outer project's run also reads the nested project's ARB files, counted twice.
  it('counts a nested project file only for the deepest root', () => {
    const outer = entry(p('mono'), [p('mono', 'l10n', 'a.arb'), p('mono', 'pkg', 'l10n', 'b.arb')]);
    const inner = entry(p('mono', 'pkg'), [p('mono', 'pkg', 'l10n', 'b.arb')]);
    assert.deepStrictEqual(counts(ownFindingsOnly([outer, inner], [])), [1, 1]);
  });

  it('keeps the outer count when the nested project was not checked and has no results', () => {
    const outer = entry(p('mono'), [p('mono', 'pkg', 'l10n', 'b.arb')]);
    const failed: BatchEntry = { root: p('mono', 'pkg'), label: 'pkg', settlement: { kind: 'failed', message: 'x' } };
    assert.deepStrictEqual(counts(ownFindingsOnly([outer, failed], [])), [1, -1]);
    // A nested root with earlier results owns its files, as in the Problems panel.
    assert.deepStrictEqual(counts(ownFindingsOnly([outer, failed], [p('mono', 'pkg')])), [0, -1]);
  });
});

describe('config audit batch: manifest gating', () => {
  // Compiled to out-test/test/configAudit, three levels below the extension root.
  const manifest = JSON.parse(fs.readFileSync(path.resolve(__dirname, '..', '..', '..', 'package.json'), 'utf8'));

  // Regression: gated on saropaLints.isDartProject (first folder only).
  it('enables the command and a banner button by the all-folders key', () => {
    const command = manifest.contributes.commands.find((c: { command: string }) => c.command === RUN_ALL_COMMAND);
    assert.strictEqual(command.enablement, HAS_PROJECT_CONTEXT);
    const button = manifest.contributes.menus['view/title'].find((m: { command: string }) => m.command === RUN_ALL_COMMAND);
    assert.match(button.when, /view == saropaLints\.banner/);
    assert.ok(button.when.includes(HAS_PROJECT_CONTEXT));
  });
});

describe('config audit batch: tally', () => {
  it('adds findings of checked projects and lists failed and not-run ones', () => {
    const tally = tallyBatch([
      { root: 'a', label: 'a', settlement: { kind: 'checked', findings: 3, skipped: 1, findingFiles: [] } },
      { root: 'b', label: 'b', settlement: { kind: 'checked', findings: 0, skipped: 0, findingFiles: [] } },
      { root: 'c', label: 'c', settlement: { kind: 'failed', message: 'x' } },
      { root: 'd', label: 'd', settlement: { kind: 'notRun', reason: 'cancelled' } },
    ]);
    assert.deepStrictEqual(
      [tally.total, tally.checked, tally.findings, tally.failed.map((e) => e.label), tally.notRun.map((e) => e.label)],
      [4, 2, 3, ['c'], ['d']],
    );
  });
});
