/**
 * User-facing prompts of the "Fix All" flow: availability, unsaved files,
 * the modal confirmation with counts, and the empty state. Split from the
 * orchestration so each message's wording and buttons live in one place.
 */

import * as path from 'node:path';
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { isScanInFlight } from '../scanProgressMath';
import { BULK_FIX_LARGE_SET } from './bulkFixModel';
import type { BulkFixProvider, BulkFixScope, BulkFixSummary } from './bulkFixTypes';

/** Title naming the scope; used in the prompt and the details report. */
export function scopeTitle(scope: BulkFixScope): string {
  switch (scope.kind) {
    case 'file':
      return l10n('bulkFix.title.file', { file: scope.fileName });
    case 'rule':
      return l10n('bulkFix.title.rule', { rule: scope.rule });
    default:
      return l10n('bulkFix.title.workspace');
  }
}

/**
 * True when the provider can run. Otherwise shows an actionable message:
 * start the server, preview in a terminal with the CLI (works without the
 * server, including analyzer-plugin mode), or upgrade an outdated engine.
 */
export async function showUnavailable(provider: BulkFixProvider): Promise<boolean> {
  const state = provider.availability();
  if (state === 'ready') return true;
  if (state === 'outdated') {
    const open = l10n('bulkFix.outdated.openPubspec');
    const pick = await vscode.window.showWarningMessage(l10n('bulkFix.outdated.message'), open);
    if (pick === open) await openPubspec();
    return false;
  }
  const start = l10n('bulkFix.lspOff.start');
  const terminal = l10n('bulkFix.lspOff.terminal');
  const pick = await vscode.window.showWarningMessage(l10n('bulkFix.lspOff.message'), start, terminal);
  if (pick === start) {
    // The start command itself offers to enable the setting when it is off.
    await vscode.commands.executeCommand('saropaLints.lspServer.start');
  } else if (pick === terminal) {
    runCliPreview();
  }
  return false;
}

/** Opens the first workspace folder's pubspec.yaml. */
async function openPubspec(): Promise<void> {
  const folder = vscode.workspace.workspaceFolders?.[0];
  if (!folder) return;
  await vscode.commands.executeCommand('vscode.open', vscode.Uri.file(path.join(folder.uri.fsPath, 'pubspec.yaml')));
}

/**
 * Runs the CLI equivalent in dry-run mode in a terminal. Dry run so nothing
 * changes without review: the terminal path has no Refactor Preview.
 */
function runCliPreview(): void {
  const folder = vscode.workspace.workspaceFolders?.[0];
  const terminal = vscode.window.createTerminal({
    name: l10n('bulkFix.terminalName'),
    cwd: folder?.uri.fsPath,
  });
  terminal.show();
  terminal.sendText('dart run saropa_lints fix --dry-run');
}

/**
 * Makes sure no Dart file in [scope] has unsaved edits. Fixes are computed
 * from disk, so a dirty buffer would get edits at the wrong positions (the
 * server would skip those files anyway; asking first fixes them instead).
 * Returns false (after a status message) when the user cancels.
 */
export async function ensureSaved(scope: BulkFixScope): Promise<boolean> {
  const dirty = vscode.workspace.textDocuments.filter(
    (d) => d.isDirty && d.languageId === 'dart' && (scope.kind !== 'file' || d.uri.toString() === scope.uri),
  );
  if (dirty.length === 0) return true;
  const save = l10n('bulkFix.dirty.saveAndContinue');
  const pick = await vscode.window.showWarningMessage(
    l10n('bulkFix.dirty.message', { count: String(dirty.length) }),
    { modal: true },
    save,
  );
  if (pick !== save) {
    vscode.window.setStatusBarMessage(l10n('bulkFix.canceled'), 4000);
    return false;
  }
  await Promise.all(dirty.map((d) => d.save()));
  return true;
}

/**
 * Modal confirmation with fix, file and rule counts plus the caveats that
 * apply to this run. Returns false (after a status message) on cancel.
 */
export async function confirmRun(
  provider: BulkFixProvider,
  scope: BulkFixScope,
  summary: BulkFixSummary,
  rules: number,
): Promise<boolean> {
  const review = l10n('bulkFix.confirm.review');
  const pick = await vscode.window.showInformationMessage(
    scopeTitle(scope),
    {
      modal: true,
      detail: confirmDetail(provider, scope, summary, rules),
    },
    review,
  );
  if (pick !== review) {
    vscode.window.setStatusBarMessage(l10n('bulkFix.canceled'), 4000);
    return false;
  }
  return true;
}

/** Detail lines of the confirmation: counts first, then applicable caveats. */
function confirmDetail(provider: BulkFixProvider, scope: BulkFixScope, summary: BulkFixSummary, rules: number): string {
  const fixes = summary.fixes ?? 0;
  const lines = [
    l10n('bulkFix.confirm.counts', {
      fixes: String(fixes),
      files: String(summary.files?.length ?? 0),
      rules: String(rules),
    }),
    l10n('bulkFix.confirm.preview'),
    l10n('bulkFix.confirm.firstFix'),
  ];
  if ((summary.withoutFix ?? 0) > 0) {
    lines.push(l10n('bulkFix.confirm.withoutFix', { count: String(summary.withoutFix) }));
  }
  // Coverage caveats only matter when the run spans more than one file.
  if (scope.kind !== 'file') lines.push(...coverageLines(provider, summary));
  // Files whose analysis failed are not in the counts; say so, since the
  // server dropped their findings and a silent omission looked like "fixed".
  if ((summary.failedFiles ?? 0) > 0) {
    lines.push(l10n('bulkFix.confirm.failedFiles', { count: String(summary.failedFiles) }));
  }
  if (fixes > BULK_FIX_LARGE_SET) lines.push(l10n('bulkFix.confirm.large'));
  return lines.join('\n');
}

/** Says which files the counts cover: a running scan or a disabled one leaves files out. */
function coverageLines(provider: BulkFixProvider, summary: BulkFixSummary): string[] {
  const progress = provider.scanProgress?.();
  if (progress && isScanInFlight(progress)) {
    return [
      l10n('bulkFix.confirm.scanRunning', {
        done: String(progress.filesScanned),
        total: String(progress.totalFiles),
      }),
    ];
  }
  const workspaceScan = vscode.workspace.getConfiguration('saropaLints.lspServer').get<boolean>('workspaceScan', true);
  if (!workspaceScan) {
    return [l10n('bulkFix.confirm.coverage', { count: String(summary.analyzedFiles ?? 0) })];
  }
  return [];
}

/**
 * Empty-state message naming the scope. When [failedFiles] could not be
 * analyzed, "no fixes" would be a false all-clear, so a warning says so.
 */
export function showEmpty(scope: BulkFixScope, failedFiles = 0): void {
  if (failedFiles > 0) {
    void vscode.window.showWarningMessage(l10n('bulkFix.empty.failedFiles', { count: String(failedFiles) }));
    return;
  }
  const message =
    scope.kind === 'file'
      ? l10n('bulkFix.empty.file', { file: scope.fileName })
      : scope.kind === 'rule'
        ? l10n('bulkFix.empty.rule', { rule: scope.rule })
        : l10n('bulkFix.empty.workspace');
  void vscode.window.showInformationMessage(message);
}
