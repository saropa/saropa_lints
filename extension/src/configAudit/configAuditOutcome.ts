/**
 * Turns a finished config-audit run into something the user sees.
 *
 * Manual runs answer with a toast (with a "Show Problems" button when there
 * are findings); save-triggered runs answer in the status bar so a background
 * re-check never steals focus. A per-check and skipped-file summary goes to
 * the shared Output channel on every completed run: with hundreds of
 * findings, "which check is noisy" is the first question, and the Problems
 * panel alone does not answer it.
 */
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { getSharedOutputChannel, showToolRefusal } from '../setup';
import type { ConfigAuditReport } from './configAuditContract';
import { summarizeReport, type ConfigAuditSummary } from './configAuditMapping';
import type { ConfigAuditRunOutcome } from './configAuditRunner';
import type { ConfigAuditTrigger } from './configAuditScheduler';

/** How long a save-run status message stays visible. */
const STATUS_MS = 6000;
/** File names listed in the skipped-files warning before it is cut short. */
const MAX_NAMED_FILES = 5;

/**
 * [text] prefixed with [folder] when one is given (multi-root workspace), so
 * a result is never read as another folder's. A catalog template, not
 * concatenation, so a translator can reorder it.
 */
function inFolder(text: string, folder: string | undefined): string {
  return folder === undefined ? text : l10n('configAudit.notify.inFolder', { folder, message: text });
}

/**
 * Shows [outcome] in the way [trigger] calls for; [folder] names the
 * audited folder in every message when the workspace has several.
 */
export function showRunOutcome(outcome: ConfigAuditRunOutcome, trigger: ConfigAuditTrigger, folder?: string): void {
  // One project of "Re-check all folders": its per-check counts still go to
  // Output, but the batch's single summary toast is its visible answer.
  if (trigger === 'batch') {
    if (outcome.kind === 'ok') writeOutputSummary(outcome.report, summarizeReport(outcome.report), folder);
    return;
  }
  if (outcome.kind === 'ok') {
    showReport(outcome.report, trigger, folder);
    return;
  }
  if (outcome.kind === 'cancelled') {
    vscode.window.setStatusBarMessage(inFolder(l10n('configAudit.notify.cancelled'), folder), STATUS_MS);
    return;
  }
  // Only unattended (save) runs are skipped by the lock guard; the status
  // bar says why, so the missing refresh is never silent.
  if (outcome.kind === 'skipped') {
    const skipped = l10n('configAudit.notify.saveRunSkipped', { reason: outcome.reason });
    vscode.window.setStatusBarMessage(inFolder(skipped, folder), STATUS_MS);
    return;
  }
  const message = inFolder(failureMessage(outcome), folder);
  if (trigger === 'save') {
    vscode.window.setStatusBarMessage(message, STATUS_MS);
  } else if (outcome.kind === 'refused') {
    showToolRefusal(outcome.message);
  } else {
    void showErrorWithOutput(message);
  }
}

/**
 * A run that threw instead of returning an outcome (a VS Code API or
 * reporting failure, not a CLI result): the stack goes to Output and the
 * message is returned for the toast or the batch summary; the scheduler
 * goes on with the next queued root either way.
 */
export function logRunError(error: unknown): string {
  const message = error instanceof Error ? error.message : String(error);
  // Developer diagnostic (stack trace), so not localized.
  getSharedOutputChannel().appendLine(error instanceof Error && error.stack ? error.stack : message);
  return message;
}

/** Error toast for a run that threw ([message] from {@link logRunError}), pointing at Output. */
export function showRunError(message: string, folder: string | undefined): void {
  void showErrorWithOutput(inFolder(l10n('configAudit.error.runError', { message }), folder));
}

/** Localized text for every non-ok, non-cancelled outcome; exported for the batch summary. */
export function failureMessage(
  outcome: Exclude<ConfigAuditRunOutcome, { kind: 'ok' } | { kind: 'cancelled' } | { kind: 'skipped' }>,
): string {
  switch (outcome.kind) {
    case 'missingDep': return l10n('configAudit.error.missingDep');
    case 'refused': return outcome.message;
    case 'failed': return l10n('configAudit.error.failed', { message: outcome.message });
    case 'badOutput': return l10n('configAudit.error.badOutput');
  }
}

/** Error toast whose button opens the Output channel holding the details. */
async function showErrorWithOutput(message: string): Promise<void> {
  const show = l10n('configAudit.action.showOutput');
  if ((await vscode.window.showErrorMessage(message, show)) === show) getSharedOutputChannel().show(true);
}

/** Summary for a completed run: Output always, then toast or status bar. */
function showReport(report: ConfigAuditReport, trigger: ConfigAuditTrigger, folder: string | undefined): void {
  const summary = summarizeReport(report);
  writeOutputSummary(report, summary, folder);
  const files = String(report.filesScanned.length);
  const skipped = report.skippedFiles.length;
  if (trigger === 'save') {
    vscode.window.setStatusBarMessage(inFolder(statusText(summary.total, report), folder), STATUS_MS);
    return;
  }
  // Bug fix: an unparsable settings.json or launch.json only reached the
  // Output channel, and the toast said "no problems found" for a project
  // whose config was never checked. Skipped files now get their own warning
  // and suppress the clean toast.
  if (skipped > 0) void showSkippedWarning(report, folder);
  if (summary.total > 0) {
    void showFoundToast(summary, folder);
  } else if (skipped === 0) {
    void vscode.window.showInformationMessage(inFolder(l10n('configAudit.notify.clean', { files }), folder));
  }
}

/** Status-bar line for a save run; skipped files are named, not just counted. */
function statusText(total: number, report: ConfigAuditReport): string {
  if (report.skippedFiles.length > 0) {
    return l10n('configAudit.notify.statusSkipped', { total: String(total), files: skippedNames(report) });
  }
  return total === 0
    ? l10n('configAudit.notify.statusClean')
    : l10n('configAudit.notify.statusFound', { total: String(total) });
}

/**
 * The skipped files as a short list. A list of paths, not prose, so joining
 * them needs no word order a translator would have to change.
 */
function skippedNames(report: ConfigAuditReport): string {
  const names = report.skippedFiles.map((s) => s.file);
  const shown = names.slice(0, MAX_NAMED_FILES).join(', ');
  return names.length > MAX_NAMED_FILES ? `${shown}, …` : shown;
}

/** Warning naming the files that were not audited; reasons are in Output. */
async function showSkippedWarning(report: ConfigAuditReport, folder: string | undefined): Promise<void> {
  const text = inFolder(l10n('configAudit.notify.skippedFiles', {
    count: String(report.skippedFiles.length),
    files: skippedNames(report),
  }), folder);
  const show = l10n('configAudit.action.showOutput');
  if ((await vscode.window.showWarningMessage(text, show)) === show) getSharedOutputChannel().show(true);
}

/** Findings toast; "Show Problems" focuses the panel where they are listed. */
async function showFoundToast(summary: ConfigAuditSummary, folder: string | undefined): Promise<void> {
  const problems = l10n('configAudit.action.showProblems');
  const text = inFolder(l10n('configAudit.notify.found', {
    total: String(summary.total),
    files: String(summary.files),
    errors: String(summary.errors),
    warnings: String(summary.warnings),
    infos: String(summary.infos),
    fixable: String(summary.fixable),
  }), folder);
  // Errors mean a tool will reject a file, so they earn the warning style.
  const choice = summary.errors > 0
    ? await vscode.window.showWarningMessage(text, problems)
    : await vscode.window.showInformationMessage(text, problems);
  if (choice === problems) await vscode.commands.executeCommand('workbench.actions.view.problems');
}

/** Per-check counts and skipped files, appended to the shared Output channel. */
function writeOutputSummary(report: ConfigAuditReport, summary: ConfigAuditSummary, folder: string | undefined): void {
  const channel = getSharedOutputChannel();
  channel.appendLine(inFolder(l10n('configAudit.output.header', {
    files: String(report.filesScanned.length),
    total: String(summary.total),
  }), folder));
  for (const [check, count] of summary.byCheck) {
    channel.appendLine(l10n('configAudit.output.byCheck', { check, count: String(count) }));
  }
  for (const skipped of report.skippedFiles) {
    channel.appendLine(l10n('configAudit.output.skipped', { file: skipped.file, reason: skipped.reason }));
  }
}
