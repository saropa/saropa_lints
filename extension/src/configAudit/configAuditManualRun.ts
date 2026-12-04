/**
 * The "Check Config Files" command: resolve the project, save unsaved
 * audited files with consent, then queue a manual run. Every path that does
 * not run leaves a visible note. The decisions live in pure modules
 * ({@link saveBeforeRun}, the scheduler); this file only adapts VS Code.
 */
import * as path from 'node:path';
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { isConfigAuditTarget } from './configAuditContract';
import { runDisposition } from './configAuditDecisions';
import { saveBeforeRun, type SaveFlowResult } from './configAuditSaveFlow';
import type { ConfigAuditScheduler } from './configAuditScheduler';
import type { ConfigAuditStore } from './configAuditStore';

/** How long the "not run" status-bar notes stay visible. */
const NOTE_MS = 5000;

/** What the command needs from the controller. */
export interface ManualRunContext {
  readonly scheduler: ConfigAuditScheduler;
  readonly store: ConfigAuditStore;
  /** Current value of the `enabled` setting. */
  readonly enabled: () => boolean;
  /** Settings section opened from the "turned off" message. */
  readonly settingsSection: string;
  /**
   * Project root for the clicked resource / active editor, or a folder the
   * user picks in a multi-root workspace; undefined (already explained to
   * the user) when there is none or the pick was dismissed.
   */
  readonly resolveRoot: (resource: unknown) => Promise<string | undefined>;
  /** True while an open workspace folder contains [root]. */
  readonly isOpen: (root: string) => boolean;
}

/** Manual entry point; a disabled feature explains itself instead of doing nothing. */
export async function runManual(ctx: ManualRunContext, resource: unknown): Promise<void> {
  if (!ctx.enabled()) {
    await explainDisabled(ctx.settingsSection);
    return;
  }
  const root = await ctx.resolveRoot(resource);
  // The resolver already showed why (no project, or no folder chosen).
  if (!root) return;
  const result = await saveBeforeRun({
    dirty: () => dirtyAuditedDocuments(root, ctx.store),
    confirm: confirmSave,
  });
  if (!announceSaveResult(result) || !stillRunnable(ctx, root)) return;
  // The root travels with the request, so a request that has to wait for
  // another run can never redirect that run to a different folder.
  await ctx.scheduler.requestManual(root);
}

/**
 * Re-checks what may have changed while the pick and save prompts were
 * open; false (with a visible note) when the run must not be requested.
 *
 * Bug fix: a folder removed (or the feature turned off) while a prompt was
 * open still got its run requested; the run then audited a folder no
 * longer in the workspace, or was dropped from the queue without a word.
 */
function stillRunnable(ctx: ManualRunContext, root: string): boolean {
  // Same rule that decides whether a finished run's result is shown.
  const disposition = runDisposition(ctx.enabled(), ctx.isOpen(root));
  if (disposition === 'show') return true;
  const text = disposition === 'disabled'
    ? l10n('configAudit.notify.notRunDisabled')
    : l10n('configAudit.notify.notRunRemoved', { folder: root });
  vscode.window.setStatusBarMessage(text, NOTE_MS);
  return false;
}

/** "Turned off" message with a button to the setting. */
export async function explainDisabled(section: string): Promise<void> {
  const open = l10n('configAudit.action.openSettings');
  const choice = await vscode.window.showInformationMessage(l10n('configAudit.notify.disabled'), open);
  if (choice === open) await vscode.commands.executeCommand('workbench.action.openSettings', section);
}

/**
 * Open, unsaved, on-disk documents the audit of [root] reads; [root]'s own
 * last scan decides, so another folder's unsaved files are never saved.
 */
export function dirtyAuditedDocuments(root: string, store: ConfigAuditStore): vscode.TextDocument[] {
  const scanned = store.filesScannedFor(root);
  return vscode.workspace.textDocuments.filter((d) => d.isDirty && !d.isClosed && d.uri.scheme === 'file'
    && isConfigAuditTarget(path.relative(root, d.uri.fsPath), scanned));
}

/** Warning with a "Save and Run" button; true when it was chosen. */
export async function confirmSave(count: number): Promise<boolean> {
  const save = l10n('configAudit.action.saveAndRun');
  const message = l10n('configAudit.notify.unsavedFiles', { count: String(count) });
  return (await vscode.window.showWarningMessage(message, save)) === save;
}

/** Shows what the save step did; true when the run should go ahead. */
export function announceSaveResult(result: SaveFlowResult): boolean {
  if (result.kind === 'declined') {
    vscode.window.setStatusBarMessage(l10n('configAudit.notify.notRunUnsaved'), NOTE_MS);
    return false;
  }
  if (result.kind === 'allFailed') {
    void vscode.window.showErrorMessage(l10n('configAudit.notify.saveFailed', { count: String(result.failed) }));
    return false;
  }
  // Partial failure: the files that saved changed on disk, so the run goes
  // ahead, and the user is told which part of the request did not happen.
  if (result.failed > 0) {
    void vscode.window.showErrorMessage(l10n('configAudit.notify.savePartial', {
      failed: String(result.failed),
      total: String(result.total),
    }));
  }
  return true;
}
