/**
 * "Re-check all folders": the config audit for every Dart project of the
 * workspace, in one action with one save prompt, one "N of M" progress
 * notification (cancel drops the projects still waiting) and one summary.
 *
 * Every project runs through the shared scheduler as a `batch` request, so
 * the batch never overlaps another run, waits behind a busy one, and a
 * project someone clicks meanwhile still runs once. The rules (which
 * projects, how waiting works, how results add up) are in the pure
 * `configAuditBatchCore.ts`; this file only adapts VS Code.
 */
import * as path from 'node:path';
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { ownFindingsOnly, type BatchEntry, type BatchWaiters, type RootSettlement } from './configAuditBatchCore';
import { showBatchSummary } from './configAuditBatchSummary';
import { announceSaveResult, confirmSave, dirtyAuditedDocuments, explainDisabled, type ManualRunContext } from './configAuditManualRun';
import { failureMessage } from './configAuditOutcome';
import { pathKey, folderLabel } from './configAuditPaths';
import type { ConfigAuditRunOutcome } from './configAuditRunner';
import { saveBeforeRun } from './configAuditSaveFlow';
import { namedFolders, workspaceProjects } from './configAuditWorkspace';

/** How long the "not run" status-bar note stays visible. */
const NOTE_MS = 5000;

/** What the batch needs from the controller. */
export interface BatchContext {
  /** Scheduler, store, settings and folder checks shared with the single run. */
  readonly manual: ManualRunContext;
  /** Per-project promises the controller settles as runs end or are dropped. */
  readonly waiters: BatchWaiters;
}

/** The progress notification's two handles, passed together. */
interface BatchUi {
  readonly progress: vscode.Progress<{ message?: string; increment?: number }>;
  readonly token: vscode.CancellationToken;
}

/**
 * Command entry point; each path that does not run says why. A second batch
 * while one is active is refused with a note (see `BatchWaiters.begin`).
 */
export async function runBatch(ctx: BatchContext): Promise<void> {
  if (!ctx.manual.enabled()) {
    await explainDisabled(ctx.manual.settingsSection);
    return;
  }
  if (!ctx.waiters.begin()) {
    void vscode.window.showInformationMessage(l10n('configAudit.batch.alreadyRunning'));
    return;
  }
  try {
    await runClaimedBatch(ctx);
  } finally {
    ctx.waiters.end();
  }
}

/** The batch itself, run while it holds the one batch slot. */
async function runClaimedBatch(ctx: BatchContext): Promise<void> {
  const found = workspaceProjects();
  if (found.roots.length === 0) {
    void vscode.window.showErrorMessage(l10n('configAudit.error.noWorkspace'));
    return;
  }
  // One prompt for every project's unsaved audited files, not one per project.
  const saved = await saveBeforeRun({ dirty: () => dirtyAcross(found.roots, ctx), confirm: confirmSave });
  if (!announceSaveResult(saved)) return;
  // The setting can be turned off while the prompt is open.
  if (!ctx.manual.enabled()) {
    vscode.window.setStatusBarMessage(l10n('configAudit.notify.notRunDisabled'), NOTE_MS);
    return;
  }
  const entries = await vscode.window.withProgress(
    { location: vscode.ProgressLocation.Notification, title: l10n('configAudit.batch.progressTitle'), cancellable: true },
    (progress, token) => runAll(ctx, found.roots, { progress, token }),
  );
  // Attributed once every project ended, so run order does not change counts.
  showBatchSummary(ownFindingsOnly(entries, ctx.manual.store.roots()), found.noProject);
}

/** Unsaved audited documents of every project, each once (projects can nest). */
function dirtyAcross(roots: readonly string[], ctx: BatchContext): vscode.TextDocument[] {
  return [...new Set(roots.flatMap((root) => dirtyAuditedDocuments(root, ctx.manual.store)))];
}

/**
 * Queues every project and waits for each to settle. A project whose folder
 * left the workspace during the save prompt is reported, never requested.
 */
async function runAll(ctx: BatchContext, roots: readonly string[], ui: BatchUi): Promise<BatchEntry[]> {
  const removed: RootSettlement = { kind: 'notRun', reason: 'removed' };
  // Waiters first: a run can start inside requestManual itself.
  const settled = roots.map((root) => (ctx.manual.isOpen(root) ? ctx.waiters.wait(root) : Promise.resolve(removed)));
  roots.filter(ctx.manual.isOpen).forEach((root) => void ctx.manual.scheduler.requestManual(root, 'batch'));
  const cancel = ui.token.onCancellationRequested(() => cancelWaiting(ctx, roots, ui.progress));
  let done = 0;
  reportProgress(ui.progress, done, roots.length);
  try {
    return await Promise.all(settled.map(async (pending, i) => {
      const settlement = await pending;
      reportProgress(ui.progress, ++done, roots.length);
      // Labeled when settled: a folder that left meanwhile reads as its full path.
      return { root: roots[i], label: folderLabel(roots[i], namedFolders()), settlement };
    }));
  } finally {
    cancel.dispose();
  }
}

/** "N of M projects checked", advancing the bar one project's share at a time. */
function reportProgress(progress: BatchUi['progress'], done: number, total: number): void {
  const message = l10n('configAudit.batch.progress', { done: String(done), total: String(total) });
  progress.report({ message, increment: done === 0 ? 0 : 100 / total });
}

/**
 * Cancel: drops this batch's projects still waiting in the queue and
 * settles them as canceled, and stops this batch's running project (the CLI
 * only reads, so killing it loses nothing; its run settles as canceled).
 * Requests someone else made (a click, a save) stay queued and running.
 *
 * Bug fix: the running project was left to finish, so a hung `dart run`
 * kept the batch, and every run queued behind it, waiting forever.
 */
function cancelWaiting(ctx: BatchContext, roots: readonly string[], progress: BatchUi['progress']): void {
  const inBatch = new Set(roots.map(pathKey));
  const ours = (root: string, trigger: string): boolean => trigger === 'batch' && inBatch.has(pathKey(root));
  const dropped: string[] = [];
  ctx.manual.scheduler.cancelWhere((root, trigger) => {
    const hit = ours(root, trigger);
    if (hit) dropped.push(root);
    return hit;
  });
  ctx.manual.scheduler.stopActive((run) => ours(run.root, run.trigger));
  dropped.forEach((root) => ctx.waiters.settle(root, { kind: 'notRun', reason: 'cancelled' }));
  progress.report({ message: l10n('configAudit.batch.cancelling') });
}

/** What a finished run of [root] tells a waiting batch. */
export function settlementOf(outcome: ConfigAuditRunOutcome, root: string): RootSettlement {
  if (outcome.kind === 'ok') {
    // Absolute paths (finding files are root-relative, `/`-separated) so the
    // summary can attribute files of nested projects to their deepest root.
    const findingFiles = outcome.report.findings.map((f) => path.resolve(root, f.file));
    return { kind: 'checked', findings: findingFiles.length, skipped: outcome.report.skippedFiles.length, findingFiles };
  }
  if (outcome.kind === 'cancelled') return { kind: 'notRun', reason: 'cancelled' };
  // Only save runs are skipped by the lock guard; its reason is the message.
  if (outcome.kind === 'skipped') return { kind: 'failed', message: outcome.reason };
  return { kind: 'failed', message: failureMessage(outcome) };
}
