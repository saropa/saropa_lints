/**
 * Notifications that close a Fix All run: the applied totals, the "changed
 * while the preview was open" warning, and request failures. Split from the
 * orchestration (bulkFixCommands.ts / bulkFixOutcome.ts) to keep each file
 * within the 200-line limit; each message's wording and buttons live here.
 */

import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { relativePathText } from './bulkFixPreview';

/**
 * Result after an apply during which a previewed file was changed by
 * someone else. Replaces the normal result (and its Save All button):
 * fixes in those files may sit at the wrong place, so the files are listed
 * in the details for review instead of being saved blindly.
 */
export async function reportChangedWhileOpen(
  uris: readonly string[],
  getChannel: () => vscode.OutputChannel,
): Promise<void> {
  const channel = getChannel();
  channel.appendLine('');
  channel.appendLine(l10n('bulkFix.details.changedWhileOpenHeader', { count: String(uris.length) }));
  for (const uri of uris) channel.appendLine(l10n('bulkFix.details.fileLine', { location: relativePathText(uri) }));
  await warnWithDetails(l10n('bulkFix.result.changedWhileOpen', { count: String(uris.length) }), getChannel);
}

/** A warning message with a Show Details button that opens the report. */
export async function warnWithDetails(message: string, getChannel: () => vscode.OutputChannel): Promise<void> {
  const showDetails = l10n('bulkFix.result.showDetails');
  const pick = await vscode.window.showWarningMessage(message, showDetails);
  if (pick === showDetails) getChannel().show(true);
}

/** Totals for the result notification. */
export interface ApplyTotals {
  /** Fixes shown in the preview (some may have been unchecked there). */
  readonly offered: number;
  /** Files whose text the apply actually changed. */
  readonly filesChanged: number;
  readonly skipped: number;
}

/**
 * Result notification with totals and follow-up buttons. The count is
 * "offered", not "applied": VS Code reports only that the preview was
 * applied, not which entries stayed checked, so calling every offered fix
 * applied overstated the result. The file count is measured, not assumed.
 */
export async function reportApplied(totals: ApplyTotals, getChannel: () => vscode.OutputChannel): Promise<void> {
  const saveAll = l10n('bulkFix.result.saveAll');
  const showDetails = l10n('bulkFix.result.showDetails');
  const pick = await vscode.window.showInformationMessage(
    l10n('bulkFix.result.applied', {
      offered: String(totals.offered),
      files: String(totals.filesChanged),
      skipped: String(totals.skipped),
    }),
    saveAll,
    showDetails,
  );
  if (pick === saveAll) {
    // Saving triggers didSave, so the server re-analyzes and the Problems
    // panel drops the fixed findings.
    await vscode.workspace.saveAll(false);
    vscode.window.setStatusBarMessage(l10n('bulkFix.result.saved'), 4000);
  } else if (pick === showDetails) {
    getChannel().show(true);
  }
}

/** Error notification for a failed request. */
export function showFailure(err: unknown): void {
  const reason = err instanceof Error ? err.message : String(err);
  void vscode.window.showErrorMessage(l10n('bulkFix.requestFailed', { reason }));
}
