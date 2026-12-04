/**
 * Wires the config audit into VS Code: the "Check Config Files" and
 * "Re-check all folders" commands, the quick-fix provider, run-on-save for
 * audited files, and the settings that turn it off.
 *
 * Every run goes through one scheduler (no overlap, debounced saves, the
 * project root carried with each request) and ends in a visible outcome: a
 * toast for a manual run, a status-bar message for a save-triggered one, so
 * a 10-second background run never finishes silently and never interrupts
 * typing with a modal. Results are kept per project root, so runs of
 * different workspace folders never replace each other's squiggles.
 */
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { APPLY_FIX_COMMAND, RUN_COMMAND, ConfigAuditCodeActionProvider, applyConfigAuditFix } from './configAuditCodeActions';
import type { ConfigAuditFinding } from './configAuditContract';
import { rootForSave, runDisposition, type RunDisposition } from './configAuditDecisions';
import { runBatch, settlementOf } from './configAuditBatch';
import { BatchWaiters, RUN_ALL_COMMAND, type RootSettlement } from './configAuditBatchCore';
import { runManual, type ManualRunContext } from './configAuditManualRun';
import { logRunError, showRunError, showRunOutcome } from './configAuditOutcome';
import { runWithProgress } from './configAuditRunner';
import { ConfigAuditScheduler, type ScheduledRun } from './configAuditScheduler';
import { ConfigAuditStore } from './configAuditStore';
import { isOpenRoot, messageFolderFor, onFoldersRemoved, resolveAuditRoot, updateProjectsContext } from './configAuditWorkspace';

/** Settings section; keys below are relative to it. */
const SECTION = 'saropaLints.configAudit';
/** Quiet period after the last save; long enough to absorb "save all". */
const SAVE_DEBOUNCE_MS = 1500;
/** How long the "queued" status-bar note stays visible. */
const QUEUED_MS = 4000;
/** How long the "results discarded" / "not run" status-bar notes stay visible. */
const DISCARDED_MS = 6000;
/** Files the code-action provider is asked about (it no-ops elsewhere). */
const AUDITED_FILES: vscode.DocumentSelector = [
  { scheme: 'file', pattern: '**/*.arb' },
  { scheme: 'file', pattern: '**/.vscode/{settings,launch}.json' },
];

/** Collaborators shared by the commands, save hook and run. */
interface AuditContext {
  readonly store: ConfigAuditStore;
  readonly provider: ConfigAuditCodeActionProvider;
  readonly scheduler: ConfigAuditScheduler;
  /** Projects a "Re-check all folders" batch is waiting for. */
  readonly waiters: BatchWaiters;
}

/** Reads a boolean config-audit setting, defaulting to on. */
function setting(key: 'enabled' | 'runOnSave'): boolean {
  return vscode.workspace.getConfiguration(SECTION).get<boolean>(key, true);
}

/** Shows a transient status-bar note (discarded results, dropped runs). */
function note(text: string): void {
  vscode.window.setStatusBarMessage(text, DISCARDED_MS);
}

/** Registers everything; disposables are pushed to [context]. */
export function registerConfigAudit(context: vscode.ExtensionContext): void {
  const store = new ConfigAuditStore();
  // The scheduler's execute callback needs the context that holds it.
  const ctx: AuditContext = {
    store,
    provider: new ConfigAuditCodeActionProvider(store),
    scheduler: new ConfigAuditScheduler({
      execute: async (run, stop) => settleWaiters(ctx, run, await executeRun(ctx, run, stop)),
      onQueued: () => vscode.window.setStatusBarMessage(l10n('configAudit.notify.queued'), QUEUED_MS),
      onError: (run, error) => onRunError(ctx, run, error),
      debounceMs: SAVE_DEBOUNCE_MS,
    }),
    waiters: new BatchWaiters(),
  };
  const manual: ManualRunContext = {
    scheduler: ctx.scheduler,
    store,
    enabled: () => setting('enabled'),
    settingsSection: SECTION,
    resolveRoot: (resource) => resolveAuditRoot(resource, store),
    isOpen: isOpenRoot,
  };
  updateProjectsContext();
  context.subscriptions.push(
    store,
    { dispose: () => ctx.scheduler.cancelAll() },
    vscode.commands.registerCommand(RUN_COMMAND, (resource?: unknown) => runManual(manual, resource)),
    vscode.commands.registerCommand(RUN_ALL_COMMAND, () => runBatch({ manual, waiters: ctx.waiters })),
    vscode.commands.registerCommand(APPLY_FIX_COMMAND, (uri: vscode.Uri, finding: ConfigAuditFinding) =>
      applyConfigAuditFix(store, uri, finding)),
    vscode.languages.registerCodeActionsProvider(AUDITED_FILES, ctx.provider, {
      providedCodeActionKinds: [vscode.CodeActionKind.QuickFix],
    }),
    vscode.workspace.onDidSaveTextDocument((doc) => onSaved(ctx, doc)),
    vscode.workspace.onDidChangeConfiguration((e) => onSettingsChanged(ctx, e)),
    vscode.workspace.onDidChangeWorkspaceFolders((e) => onFoldersChanged(ctx, e)),
  );
}

/**
 * Turning the feature off removes every root's squiggles and every waiting
 * run at once; an active run finishes but publishes nothing. A manual run
 * that was waiting gets a note instead of silently never happening.
 */
function onSettingsChanged(ctx: AuditContext, e: vscode.ConfigurationChangeEvent): void {
  if (!e.affectsConfiguration(`${SECTION}.enabled`) || setting('enabled')) return;
  const dropped = ctx.scheduler.cancelAll();
  // A waiting batch reports these projects in its summary instead.
  ctx.waiters.settleWhere(() => true, { kind: 'notRun', reason: 'disabled' });
  ctx.store.clear();
  ctx.provider.reset();
  if (dropped.length > 0) note(l10n('configAudit.notify.notRunDisabled'));
}

/**
 * Adding a folder changes no result; removals drop the roots no open folder
 * contains any more, explain each dropped manual run, and re-run any outer
 * root cleared with them that is still in the workspace.
 */
function onFoldersChanged(ctx: AuditContext, e: vscode.WorkspaceFoldersChangeEvent): void {
  // Additions too: a folder added with a project enables "Re-check all folders".
  updateProjectsContext();
  if (e.removed.length === 0) return;
  const removal = onFoldersRemoved(ctx.store, ctx.scheduler);
  ctx.waiters.settleWhere((root) => !isOpenRoot(root), { kind: 'notRun', reason: 'removed' });
  for (const root of removal.droppedManual) note(l10n('configAudit.notify.notRunRemoved', { folder: root }));
  // A re-run nobody clicked: only when unattended runs are allowed at all.
  if (setting('enabled') && setting('runOnSave')) removal.requeue.forEach((root) => ctx.scheduler.requestOnSave(root));
  ctx.provider.reset();
}

/**
 * Save hook. Only re-runs a root that already has results this session, so
 * saving a settings file in a project that never asked for the audit costs
 * nothing; once results exist, re-running keeps squiggles from pointing at
 * text that has moved. The saved file's own project is the one re-audited.
 * The decision is {@link rootForSave}; this only gathers the VS Code facts.
 */
function onSaved(ctx: AuditContext, doc: vscode.TextDocument): void {
  const root = rootForSave(
    { scheme: doc.uri.scheme, fsPath: doc.uri.fsPath },
    { enabled: setting('enabled'), runOnSave: setting('runOnSave'), audited: ctx.store.auditedRoots() },
  );
  if (root) ctx.scheduler.requestOnSave(root);
}

/**
 * One run, then its result: published and shown, or discarded with a note
 * saying why ({@link runDisposition}: turned off, or no open folder contains
 * the root any more). Containment is checked when the run ends, so a folder
 * added meanwhile (even a nested one) never discards it. Returns what a
 * waiting "Re-check all folders" batch reports for this root. [stop] is the
 * scheduler's abort for this run (a cancelled batch stopping it).
 */
async function executeRun(ctx: AuditContext, run: ScheduledRun, stop: AbortSignal): Promise<RootSettlement> {
  const outcome = await runWithProgress(run, stop);
  const disposition = runDisposition(setting('enabled'), isOpenRoot(run.root));
  if (disposition !== 'show') {
    note(discardedText(disposition, run.root));
    return { kind: 'notRun', reason: disposition };
  }
  if (outcome.kind === 'ok') {
    ctx.store.publish(run.root, outcome.report);
    ctx.provider.reset();
  }
  showRunOutcome(outcome, run.trigger, messageFolderFor(run.root));
  return settlementOf(outcome, run.root);
}

/**
 * Answers a waiting batch for [run]'s root. Any clicked run (batch or a
 * single "Check Config Files" that took the batch's place) answers it; a
 * save run does not, because the batch's own request is still queued.
 */
function settleWaiters(ctx: AuditContext, run: ScheduledRun, settlement: RootSettlement): void {
  if (run.trigger !== 'save') ctx.waiters.settle(run.root, settlement);
}

/**
 * A run that threw: the stack goes to Output; a single run gets its error
 * toast, a batch project is reported in the batch summary instead.
 */
function onRunError(ctx: AuditContext, run: ScheduledRun, error: unknown): void {
  const message = logRunError(error);
  if (run.trigger !== 'batch') showRunError(message, messageFolderFor(run.root));
  settleWaiters(ctx, run, { kind: 'failed', message });
}

/** Note for a discarded run; the folder is gone, so only the full path names it. */
function discardedText(disposition: Exclude<RunDisposition, 'show'>, root: string): string {
  return disposition === 'disabled'
    ? l10n('configAudit.notify.discardedDisabled')
    : l10n('configAudit.notify.discardedRemoved', { folder: root });
}
