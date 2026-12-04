/**
 * Config audit decisions: multi-root folder targeting, the save hook's
 * gates, and the save-triggered (unattended) spawn plan including the
 * `autoProjectToolSpawn` skip. Run scheduling is in
 * configAuditScheduler.test.ts.
 */
import * as assert from 'node:assert';
import * as path from 'node:path';
import { pathKey } from '../../configAudit/configAuditPaths';
import {
  chooseAuditRoot,
  isUnattended,
  planUnattendedSpawn,
  rootForSave,
  runDisposition,
  type AuditRootLookup,
  type SaveRunState,
  type UnattendedPlanDeps,
} from '../../configAudit/configAuditDecisions';

/**
 * Workspace of [folders] whose Dart projects are [projects]; a folder's
 * project is itself or a direct child, like `findProjectRootIn`. Defaults:
 * /ws/app (a project) and /ws/docs (none).
 */
function lookup(folders: readonly string[] = ['/ws/app', '/ws/docs'], projects = ['/ws/app']): AuditRootLookup {
  const isProject = (dir: string): boolean => projects.some((p) => pathKey(p) === pathKey(dir));
  return {
    folders: () => folders,
    isProject,
    projectRootIn: (f) => (isProject(f) ? f : projects.find((p) => pathKey(path.dirname(p)) === pathKey(f))),
  };
}

describe('config audit root targeting (multi-root)', () => {
  it('audits the project containing the file', () => {
    assert.deepStrictEqual(chooseAuditRoot('/ws/app/.vscode/settings.json', lookup()), { kind: 'root', root: '/ws/app' });
  });

  it('uses the only project when nothing points at one', () => {
    const only = { kind: 'root', root: '/ws/app' };
    assert.deepStrictEqual(chooseAuditRoot(undefined, lookup()), only);
    // Outside the workspace, or not a file type the audit reads: no hint.
    assert.deepStrictEqual(chooseAuditRoot('/elsewhere/x.arb', lookup()), only);
    assert.deepStrictEqual(chooseAuditRoot('/ws/docs/README.md', lookup()), only);
  });

  // Regression: a file in a folder whose project is one level down audited
  // that project, which never checks the file.
  it('asks, saying so, when an audited file is in no project', () => {
    const outside = '/ws/docs/.vscode/settings.json';
    assert.deepStrictEqual(chooseAuditRoot(outside, lookup()), { kind: 'pick', roots: ['/ws/app'], outside });
    const oneDown = lookup(['/ws'], ['/ws/game']);
    const top = '/ws/.vscode/settings.json';
    assert.deepStrictEqual(chooseAuditRoot(top, oneDown), { kind: 'pick', roots: ['/ws/game'], outside: top });
    assert.deepStrictEqual(chooseAuditRoot('/ws/game/l10n/a.arb', oneDown), { kind: 'root', root: '/ws/game' });
  });

  // Regression: the palette in a multi-root workspace audited the first
  // folder, which the user had not pointed at.
  it('asks for a pick when several folders hold projects and nothing points at one', () => {
    const two = lookup(['/ws/app', '/ws/api', '/ws/docs'], ['/ws/app', '/ws/api']);
    assert.deepStrictEqual(chooseAuditRoot(undefined, two), { kind: 'pick', roots: ['/ws/app', '/ws/api'] });
    assert.deepStrictEqual(chooseAuditRoot('/ws/api/l10n/a.arb', two), { kind: 'root', root: '/ws/api' });
  });

  it('reports none when no folder holds a project', () => {
    assert.deepStrictEqual(chooseAuditRoot(undefined, lookup(['/ws/docs'], [])), { kind: 'none' });
    assert.deepStrictEqual(chooseAuditRoot('/ws/docs/a.arb', lookup(['/ws/docs'], [])), { kind: 'none' });
  });

  it('picks the nested project for its own files, offering each root once', () => {
    const nested = lookup(['/ws/mono', '/ws/mono/pkg'], ['/ws/mono', '/ws/mono/pkg']);
    assert.deepStrictEqual(chooseAuditRoot('/ws/mono/pkg/a.arb', nested), { kind: 'root', root: '/ws/mono/pkg' });
    assert.deepStrictEqual(chooseAuditRoot('/ws/mono/a.arb', nested), { kind: 'root', root: '/ws/mono' });
    const same = { ...nested, projectRootIn: () => '/ws/mono' };
    assert.deepStrictEqual(chooseAuditRoot(undefined, same), { kind: 'root', root: '/ws/mono' });
  });

  // Regression: a nested folder without its own pubspec.yaml fell back to
  // the first project (or a pick) instead of the project around it.
  it('resolves a nested folder without a pubspec to the project containing it', () => {
    const tools = lookup(['/ws/mono', '/ws/mono/tools', '/ws/api'], ['/ws/mono', '/ws/api']);
    const file = '/ws/mono/tools/.vscode/settings.json';
    assert.deepStrictEqual(chooseAuditRoot(file, tools), { kind: 'root', root: '/ws/mono' });
  });

  it('treats a root with shown results as a project even without a pubspec', () => {
    const base = lookup(['/ws/app'], []);
    const audited = { ...base, isProject: (d: string) => pathKey(d) === pathKey('/ws/app') };
    assert.deepStrictEqual(chooseAuditRoot('/ws/app/l10n/a.arb', audited), { kind: 'root', root: '/ws/app' });
  });
});

describe('config audit run disposition', () => {
  // Regression: a run finishing after the feature was turned off still
  // showed its findings toast.
  it('discards a run finishing while the feature is off, whatever the folder', () => {
    assert.strictEqual(runDisposition(false, true), 'disabled');
    assert.strictEqual(runDisposition(false, false), 'disabled');
  });

  it('discards only when no open folder contains the root any more', () => {
    assert.strictEqual(runDisposition(true, true), 'show');
    assert.strictEqual(runDisposition(true, false), 'removed');
  });
});

/** Save-hook state with everything enabled and /ws/app already audited. */
function state(over: Partial<SaveRunState> = {}): SaveRunState {
  return { enabled: true, runOnSave: true, audited: [{ root: '/ws/app', filesScanned: [] }], ...over };
}

/** A saved file at [fsPath]. */
const saved = (fsPath: string, scheme = 'file'): { scheme: string; fsPath: string } => ({ scheme, fsPath });

describe('config audit save hook', () => {
  it('re-audits the saved file in its own folder', () => {
    assert.strictEqual(rootForSave(saved('/ws/app/.vscode/launch.json'), state()), '/ws/app');
    assert.strictEqual(rootForSave(saved('/ws/app/lib/l10n/app_fr.arb'), state()), '/ws/app');
  });

  it('ignores files outside every audited root and non-audited files', () => {
    assert.strictEqual(rootForSave(saved('/ws/docs/.vscode/settings.json'), state()), undefined);
    assert.strictEqual(rootForSave(saved('/ws/app/lib/main.dart'), state()), undefined);
  });

  // Results are per root: a folder never audited this session is not re-run
  // because another folder was.
  it('only re-runs roots that have results', () => {
    const two = state({ audited: [{ root: '/ws/app', filesScanned: [] }, { root: '/ws/api', filesScanned: [] }] });
    assert.strictEqual(rootForSave(saved('/ws/api/.vscode/settings.json'), two), '/ws/api');
    assert.strictEqual(rootForSave(saved('/ws/web/.vscode/settings.json'), two), undefined);
  });

  it('re-runs the deepest audited root for a nested file', () => {
    const nested = state({ audited: [{ root: '/ws/mono', filesScanned: [] }, { root: '/ws/mono/pkg', filesScanned: [] }] });
    assert.strictEqual(rootForSave(saved('/ws/mono/pkg/l10n/a.arb'), nested), '/ws/mono/pkg');
    assert.strictEqual(rootForSave(saved('/ws/mono/l10n/a.arb'), nested), '/ws/mono');
    // Outer only: the nested ARB is part of the outer project's scan.
    const outer = state({ audited: [{ root: '/ws/mono', filesScanned: [] }] });
    assert.strictEqual(rootForSave(saved('/ws/mono/pkg/l10n/a.arb'), outer), '/ws/mono');
    assert.strictEqual(rootForSave(saved('/ws/mono/pkg/.vscode/settings.json'), outer), undefined);
  });

  it('respects every gate', () => {
    const file = saved('/ws/app/.vscode/settings.json');
    assert.strictEqual(rootForSave(file, state({ audited: [] })), undefined);
    assert.strictEqual(rootForSave(file, state({ enabled: false })), undefined);
    assert.strictEqual(rootForSave(file, state({ runOnSave: false })), undefined);
    assert.strictEqual(rootForSave(saved('/ws/app/.vscode/settings.json', 'untitled'), state()), undefined);
  });
});

describe('config audit unattended spawn', () => {
  const args = ['run', 'saropa_lints:config_audit', '--path', '/p q'];
  const deps: UnattendedPlanDeps = {
    quote: (a) => a.map((x) => `"${x}"`),
    unsafePathReason: () => 'unsafe',
  };

  it('only save-triggered runs are unattended', () => {
    assert.strictEqual(isUnattended('save'), true);
    assert.strictEqual(isUnattended('manual'), false);
  });

  it('turns an autoProjectToolSpawn refusal into a skip with its reason', () => {
    const plan = planUnattendedSpawn({ ok: false, reason: 'FVM pin 3.29.0 not installed' }, args, deps);
    assert.deepStrictEqual(plan, { skipped: 'FVM pin 3.29.0 not installed' });
  });

  it('spawns raw args without a shell, quoted args with one', () => {
    const direct = planUnattendedSpawn({ ok: true, spawn: { command: '/sdk/dart', shell: false } }, args, deps);
    assert.deepStrictEqual(direct, { command: '/sdk/dart', args, shell: false, fallbackArgs: deps.quote(args) });
    const viaShell = planUnattendedSpawn({ ok: true, spawn: { command: 'dart', shell: true } }, args, deps);
    assert.deepStrictEqual('skipped' in viaShell ? undefined : viaShell.args, deps.quote(args));
  });

  it('skips a shell spawn whose arguments cannot be quoted safely', () => {
    const noQuote: UnattendedPlanDeps = { ...deps, quote: () => null };
    const plan = planUnattendedSpawn({ ok: true, spawn: { command: 'dart', shell: true } }, args, noQuote);
    assert.deepStrictEqual(plan, { skipped: 'unsafe' });
    // Without a shell the raw argv is safe; only the retry is forbidden.
    const direct = planUnattendedSpawn({ ok: true, spawn: { command: 'dart', shell: false } }, args, noQuote);
    assert.deepStrictEqual(direct, { command: 'dart', args, shell: false, fallbackArgs: null });
  });
});
