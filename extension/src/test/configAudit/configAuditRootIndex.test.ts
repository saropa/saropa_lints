/**
 * Multi-root config audit results: per-root replacement, nested-root
 * ownership (no double report, no cross-clearing, no resurfacing on removal),
 * stale-entry guard for applied fixes, and the disk snapshot each root's
 * entries are built from. The store only renders what these answer.
 */
import * as assert from 'node:assert';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import type { ConfigAuditFinding, ConfigAuditReport } from '../../configAudit/configAuditContract';
import { pathKey } from '../../configAudit/configAuditPaths';
import { ConfigAuditRootIndex } from '../../configAudit/configAuditRootIndex';
import { buildEntries, type ConfigAuditFileEntry } from '../../configAudit/configAuditSnapshot';
import { cliTextFingerprint, currentFinding } from '../../configAudit/configAuditText';

/** A finding in [file] at offset 0 with an optional one-edit fix. */
function finding(file: string, withFix = false): ConfigAuditFinding {
  return {
    checkId: 'arb_icu_and_encoding_health', severity: 'warning', file,
    line: 1, column: 1, endLine: 1, endColumn: 2, offset: 0, length: 1,
    messageKey: 'configAudit.arbHealth.x', message: `m ${file}`, args: {},
    fix: withFix ? { descriptionKey: 'k', description: 'd', edits: [{ offset: 0, length: 1, newText: '' }], dependsOn: [] } : undefined,
  };
}

/** A report whose findings are one per file of [files]. */
function report(files: readonly string[], fingerprints: Record<string, string> = {}): ConfigAuditReport {
  return { root: '', filesScanned: [...files], fileFingerprints: fingerprints, skippedFiles: [], findings: files.map((f) => finding(f)) };
}

/** Index plus a publish helper that builds entries the way the store does. */
function harness(): { index: ConfigAuditRootIndex<ConfigAuditFileEntry>; publish: (root: string, files: string[]) => string[] } {
  const index = new ConfigAuditRootIndex<ConfigAuditFileEntry>();
  const publish = (root: string, files: string[]): string[] => {
    const r = report(files);
    return index.replace(root, r, buildEntries(root, r));
  };
  return { index, publish };
}

/** Root of the entry a file shows, or undefined when it shows nothing. */
function shownRoot(index: ConfigAuditRootIndex<ConfigAuditFileEntry>, fsPath: string): string | undefined {
  return index.entryFor(fsPath)?.root;
}

/** Absolute test path (resolved so assertions match on every OS). */
const abs = (p: string): string => path.resolve(p);

describe('config audit per-root results', () => {
  // Regression: one store-wide result, so auditing a second folder wiped
  // the first folder's squiggles.
  it('replaces only the publishing root', () => {
    const { index, publish } = harness();
    publish('/ws/a', ['x.arb', 'y.arb']);
    publish('/ws/b', ['z.arb']);
    assert.strictEqual(shownRoot(index, abs('/ws/a/x.arb')), '/ws/a');
    assert.strictEqual(shownRoot(index, abs('/ws/b/z.arb')), '/ws/b');
    // Re-run of a: y.arb is clean now and must clear; b is not re-rendered.
    const affected = publish('/ws/a', ['x.arb']);
    assert.deepStrictEqual(affected.map(pathKey).sort(), [abs('/ws/a/x.arb'), abs('/ws/a/y.arb')].map(pathKey).sort());
    assert.strictEqual(shownRoot(index, abs('/ws/a/y.arb')), undefined);
    assert.strictEqual(shownRoot(index, abs('/ws/b/z.arb')), '/ws/b');
  });

  it('shows a nested file once, from the deepest root, in either publish order', () => {
    for (const order of [['outer', 'inner'], ['inner', 'outer']]) {
      const { index, publish } = harness();
      for (const which of order) {
        if (which === 'outer') publish('/ws/mono', ['pkg/l10n/a.arb', 'pkg/l10n/b.arb', 'top.arb']);
        else publish('/ws/mono/pkg', ['l10n/a.arb']);
      }
      assert.strictEqual(shownRoot(index, abs('/ws/mono/pkg/l10n/a.arb')), '/ws/mono/pkg');
      // The nested root found b.arb clean: the outer copy stays hidden.
      assert.strictEqual(shownRoot(index, abs('/ws/mono/pkg/l10n/b.arb')), undefined);
      assert.strictEqual(shownRoot(index, abs('/ws/mono/top.arb')), '/ws/mono');
    }
  });

  // Regression: removing the nested root let the outer root's hidden (and
  // possibly stale) entries for its files show again.
  it('removes the roots containing a removed root, never resurfacing their copies', () => {
    const { index, publish } = harness();
    publish('/ws/mono', ['pkg/l10n/b.arb', 'top.arb']);
    publish('/ws/mono/pkg', ['l10n/a.arb']);
    publish('/ws/other', ['x.arb']);
    const { files, roots } = index.remove('/ws/mono/pkg');
    assert.deepStrictEqual(roots.sort(), ['/ws/mono', '/ws/mono/pkg']);
    const expected = ['/ws/mono/pkg/l10n/a.arb', '/ws/mono/pkg/l10n/b.arb', '/ws/mono/top.arb'];
    assert.deepStrictEqual(files.map(pathKey).sort(), expected.map((p) => pathKey(abs(p))).sort());
    assert.strictEqual(shownRoot(index, abs('/ws/mono/pkg/l10n/b.arb')), undefined);
    assert.strictEqual(shownRoot(index, abs('/ws/mono/top.arb')), undefined);
    assert.strictEqual(shownRoot(index, abs('/ws/other/x.arb')), '/ws/other');
  });

  it('keeps the nested root when the outer root is removed or re-run', () => {
    const { index, publish } = harness();
    publish('/ws/mono', ['pkg/l10n/a.arb']);
    publish('/ws/mono/pkg', ['l10n/a.arb']);
    publish('/ws/mono', []);
    assert.strictEqual(shownRoot(index, abs('/ws/mono/pkg/l10n/a.arb')), '/ws/mono/pkg');
    index.remove('/ws/mono');
    assert.strictEqual(shownRoot(index, abs('/ws/mono/pkg/l10n/a.arb')), '/ws/mono/pkg');
    assert.deepStrictEqual(index.all().map((r) => r.root), ['/ws/mono/pkg']);
  });

  it('clear drops every root and lists every file that showed findings', () => {
    const { index, publish } = harness();
    publish('/ws/a', ['x.arb']);
    publish('/ws/b', ['z.arb']);
    assert.strictEqual(index.clear().length, 2);
    assert.deepStrictEqual(index.all(), []);
  });

  // Regression guard: a fix applied while a newer run published must not
  // drop or shift the newer run's diagnostics.
  it('updates an entry only while it is still the shown one', () => {
    const { index, publish } = harness();
    publish('/ws/a', ['x.arb']);
    const old = index.entryFor(abs('/ws/a/x.arb'));
    assert.ok(old);
    publish('/ws/a', ['x.arb']);
    assert.strictEqual(index.updateEntry(old, { ...old, specs: [] }), false);
    assert.strictEqual(index.entryFor(abs('/ws/a/x.arb'))?.specs.length, 1);
    const current = index.entryFor(abs('/ws/a/x.arb'));
    assert.ok(current);
    assert.strictEqual(index.updateEntry(current, { ...current, specs: [] }), true);
    assert.strictEqual(index.entryFor(abs('/ws/a/x.arb'))?.specs.length, 0);
  });
});

describe('config audit fix root', () => {
  // A lightbulb built from the outer root's copy must not apply once the
  // nested root owns the file: its paths are relative to another root.
  it('refuses a finding reported by another root for the same file', () => {
    const { index, publish } = harness();
    publish('/ws/mono', ['pkg/l10n/a.arb']);
    const outerFinding = index.entryFor(abs('/ws/mono/pkg/l10n/a.arb'))?.specs[0].finding;
    assert.ok(outerFinding);
    publish('/ws/mono/pkg', ['l10n/a.arb']);
    const shown = index.entryFor(abs('/ws/mono/pkg/l10n/a.arb'));
    assert.strictEqual(currentFinding(shown?.specs.map((s) => s.finding) ?? [], outerFinding), undefined);
  });
});

describe('config audit entry snapshot', () => {
  it('records root, path and fix safety per file from disk', () => {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'cfg-audit-'));
    try {
      fs.writeFileSync(path.join(root, 'a.arb'), 'x{}');
      const r = { ...report(['a.arb', 'gone.arb']), fileFingerprints: { 'a.arb': cliTextFingerprint('x{}') } };
      const [a, gone] = buildEntries(root, r);
      assert.strictEqual(a.root, root);
      assert.strictEqual(a.fsPath, path.join(root, 'a.arb'));
      assert.strictEqual(a.positionsMatch, true);
      // Unreadable since the run: findings shown, fixes off.
      assert.strictEqual(gone.positionsMatch, false);
      assert.strictEqual(gone.fingerprint, '');
      // The CLI read other text than the disk holds now: fixes off.
      const changed = buildEntries(root, { ...r, fileFingerprints: { 'a.arb': cliTextFingerprint('y{}') } });
      assert.strictEqual(changed[0].positionsMatch, false);
    } finally {
      fs.rmSync(root, { recursive: true, force: true });
    }
  });
});
