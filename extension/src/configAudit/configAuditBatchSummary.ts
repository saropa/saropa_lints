/**
 * The one outcome of "Re-check all folders": a toast with the totals and
 * each project's finding count, naming the projects that failed or were not
 * checked, plus a per-project report in the shared Output channel (with the
 * folders that hold no Dart project, so none is skipped silently).
 */
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { getSharedOutputChannel } from '../setup';
import { tallyBatch, type BatchEntry, type BatchTally, type NotRunReason } from './configAuditBatchCore';
import { folderLabel } from './configAuditPaths';
import { namedFolders } from './configAuditWorkspace';

/** Catalog key per not-run reason; literal keys so the catalog checks can see them. */
const REASON_KEYS: Readonly<Record<NotRunReason, string>> = {
  cancelled: 'configAudit.batch.reason.cancelled',
  disabled: 'configAudit.batch.reason.disabled',
  removed: 'configAudit.batch.reason.removed',
};

/** Projects named in the toast before the list is cut short (Output has all). */
const MAX_NAMED = 8;

/** Writes the Output report, then shows the summary toast. */
export function showBatchSummary(entries: readonly BatchEntry[], noProject: readonly string[]): void {
  const tally = tallyBatch(entries);
  writeOutput(entries, noProject, tally);
  const problems = l10n('configAudit.action.showProblems');
  const output = l10n('configAudit.action.showOutput');
  const buttons = tally.findings > 0 ? [problems, output] : [output];
  const text = summaryText(tally, entries);
  // Anything not checked earns the warning style, so it is not read as clean.
  const shown = tally.failed.length + tally.notRun.length > 0
    ? vscode.window.showWarningMessage(text, ...buttons)
    : vscode.window.showInformationMessage(text, ...buttons);
  void shown.then((choice) => {
    if (choice === problems) void vscode.commands.executeCommand('workbench.actions.view.problems');
    if (choice === output) getSharedOutputChannel().show(true);
  });
}

/** Totals with each checked project's count, then failed and not-checked projects. */
function summaryText(tally: BatchTally, entries: readonly BatchEntry[]): string {
  const counts = entries.filter((e) => e.settlement.kind === 'checked').map(countItem);
  let text = counts.length === 0
    ? l10n('configAudit.batch.summaryNone', { total: String(tally.total) })
    : l10n('configAudit.batch.summary', {
      checked: String(tally.checked),
      total: String(tally.total),
      findings: String(tally.findings),
      folders: shortList(counts),
    });
  // Catalog templates wrap the sentence, so a translator can reorder them.
  if (tally.failed.length > 0) {
    text = l10n('configAudit.batch.withFailed', { summary: text, folders: shortList(tally.failed.map((e) => e.label)) });
  }
  if (tally.notRun.length > 0) {
    text = l10n('configAudit.batch.withNotRun', { summary: text, folders: shortList(tally.notRun.map(notRunItem)) });
  }
  return text;
}

/** `app (3)`, or with the files that could not be read, so 0 is not read as clean. */
function countItem(entry: BatchEntry): string {
  const s = entry.settlement;
  if (s.kind !== 'checked') return entry.label;
  const count = String(s.findings);
  return s.skipped > 0
    ? l10n('configAudit.batch.folderCountSkipped', { folder: entry.label, count, skipped: String(s.skipped) })
    : l10n('configAudit.batch.folderCount', { folder: entry.label, count });
}

/** `web (canceled)`: a not-checked project with its reason. */
function notRunItem(entry: BatchEntry): string {
  const s = entry.settlement;
  if (s.kind !== 'notRun') return entry.label;
  return l10n('configAudit.batch.notRunItem', { folder: entry.label, reason: l10n(REASON_KEYS[s.reason]) });
}

/** A comma list, cut after {@link MAX_NAMED}; a list of names, not prose, so no word order to translate. */
function shortList(items: readonly string[]): string {
  const shown = items.slice(0, MAX_NAMED).join(', ');
  return items.length > MAX_NAMED ? `${shown}, …` : shown;
}

/** Per-project report in the shared Output channel, including folders with no project. */
function writeOutput(entries: readonly BatchEntry[], noProject: readonly string[], tally: BatchTally): void {
  const channel = getSharedOutputChannel();
  channel.appendLine(l10n('configAudit.batch.output.header', {
    checked: String(tally.checked),
    total: String(tally.total),
    findings: String(tally.findings),
  }));
  for (const entry of entries) channel.appendLine(outputLine(entry));
  const folders = namedFolders();
  for (const folder of noProject) {
    channel.appendLine(l10n('configAudit.batch.output.noProject', { folder: folderLabel(folder, folders) }));
  }
}

/** One project's Output line. */
function outputLine(entry: BatchEntry): string {
  const s = entry.settlement;
  const folder = entry.label;
  if (s.kind === 'failed') return l10n('configAudit.batch.output.failed', { folder, message: s.message });
  if (s.kind === 'notRun') {
    return l10n('configAudit.batch.output.notRun', { folder, reason: l10n(REASON_KEYS[s.reason]) });
  }
  const count = String(s.findings);
  return s.skipped > 0
    ? l10n('configAudit.batch.output.checkedSkipped', { folder, count, skipped: String(s.skipped) })
    : l10n('configAudit.batch.output.checked', { folder, count });
}
