/**
 * "Fix All" commands: apply saropa_lints quick fixes in bulk.
 *
 * Flow (mirrors what VS Code / Dart-Code do for their own bulk fixes):
 * command -> availability check -> unsaved-file check -> modal prompt with
 * counts (fixes, files, rules) -> cancellable collection in file batches ->
 * Refactor Preview (bottom panel, checkable tree) -> apply -> notification
 * with applied / skipped totals and a details report.
 *
 * Every exit path shows something: a canceled prompt, an empty scope, a
 * stopped server and a discarded preview each have their own message, so a
 * click never ends in silence.
 */

import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import {
  BULK_FIX_BATCH_SIZE,
  BulkFixAccumulator,
  editedFileCount,
  ruleCount,
  ruleFromArg,
  toBatches,
} from './bulkFixModel';
import { buildPreviewEdit, writeReport } from './bulkFixPreview';
import { confirmRun, ensureSaved, scopeTitle, showEmpty, showUnavailable } from './bulkFixPrompts';
import type { BulkFixProvider, BulkFixScope, BulkFixSummary } from './bulkFixTypes';

/** Command ids; also referenced from package.json menus. */
export const BULK_FIX_COMMANDS = {
  workspace: 'saropaLints.bulkFix.workspace',
  file: 'saropaLints.bulkFix.file',
  rule: 'saropaLints.bulkFix.rule',
} as const;

/** Registers the three Fix All commands. */
export function registerBulkFixCommands(context: vscode.ExtensionContext, provider: BulkFixProvider): void {
  // Created lazily on first report so an unused feature adds no Output entry.
  let channel: vscode.OutputChannel | undefined;
  const getChannel = (): vscode.OutputChannel =>
    (channel ??= vscode.window.createOutputChannel(l10n('bulkFix.outputChannel')));
  context.subscriptions.push(
    { dispose: () => channel?.dispose() },
    vscode.commands.registerCommand(BULK_FIX_COMMANDS.workspace, () =>
      runBulkFix(provider, { kind: 'workspace' }, getChannel),
    ),
    vscode.commands.registerCommand(BULK_FIX_COMMANDS.file, (arg?: unknown) => runFileScope(provider, arg, getChannel)),
    vscode.commands.registerCommand(BULK_FIX_COMMANDS.rule, (arg?: unknown) => runRuleScope(provider, arg, getChannel)),
  );
}

/** File scope: the clicked resource (editor/explorer menus) or the active editor. */
async function runFileScope(provider: BulkFixProvider, arg: unknown, getChannel: () => vscode.OutputChannel): Promise<void> {
  const uri = arg instanceof vscode.Uri ? arg : vscode.window.activeTextEditor?.document.uri;
  if (!uri || !uri.fsPath.endsWith('.dart')) {
    void vscode.window.showInformationMessage(l10n('bulkFix.noFile'));
    return;
  }
  const fileName = vscode.workspace.asRelativePath(uri, false);
  await runBulkFix(provider, { kind: 'file', uri: uri.toString(), fileName }, getChannel);
}

/**
 * Rule scope: a rule name passed by a caller (Problems context menu, other
 * commands), else a pick list of rules that have fixes, with counts.
 */
async function runRuleScope(provider: BulkFixProvider, arg: unknown, getChannel: () => vscode.OutputChannel): Promise<void> {
  if (!(await showUnavailable(provider))) return;
  const rule = ruleFromArg(arg) ?? (await pickRule(provider));
  if (!rule) return;
  await runBulkFix(provider, { kind: 'rule', rule }, getChannel);
}

/** Pick list of rules with fixable findings in the workspace. */
async function pickRule(provider: BulkFixProvider): Promise<string | undefined> {
  const summary = await summarizeWithProgress(provider, { kind: 'workspace' });
  if (!summary) return undefined;
  const entries = Object.entries(summary.byRule ?? {}).sort((a, b) => b[1] - a[1]);
  if (entries.length === 0) {
    showEmpty({ kind: 'workspace' });
    return undefined;
  }
  const pick = await vscode.window.showQuickPick(
    entries.map(([rule, count]) => ({ label: rule, description: l10n('bulkFix.rulePick.count', { count: String(count) }) })),
    { placeHolder: l10n('bulkFix.rulePick.placeholder'), matchOnDescription: false },
  );
  if (!pick) {
    vscode.window.setStatusBarMessage(l10n('bulkFix.canceled'), 4000);
    return undefined;
  }
  return pick.label;
}

/** Summary with a progress notification; undefined (after a message) on failure or warm-up. */
async function summarizeWithProgress(provider: BulkFixProvider, scope: BulkFixScope): Promise<BulkFixSummary | undefined> {
  try {
    const summary = await vscode.window.withProgress(
      { location: vscode.ProgressLocation.Notification, title: l10n('bulkFix.progress.counting') },
      () => provider.summarize(scope),
    );
    if (!summary?.ready) {
      void vscode.window.showInformationMessage(l10n('bulkFix.warming'));
      return undefined;
    }
    return summary;
  } catch (err) {
    showFailure(err);
    return undefined;
  }
}

/** The whole flow for one scope. */
export async function runBulkFix(
  provider: BulkFixProvider,
  scope: BulkFixScope,
  getChannel: () => vscode.OutputChannel,
): Promise<void> {
  if (!(await showUnavailable(provider))) return;
  if (!(await ensureSaved(scope))) return;
  const summary = await summarizeWithProgress(provider, scope);
  if (!summary) return;
  const files = summary.files ?? [];
  if ((summary.fixes ?? 0) === 0 || files.length === 0) {
    showEmpty(scope);
    return;
  }
  if (!(await confirmRun(provider, scope, summary, ruleCount(summary.byRule)))) return;
  const collected = await collectWithProgress(provider, scope, files);
  if (!collected) return;
  await previewAndApply(scope, collected, getChannel);
}

/** Collects all batches; undefined (after a message) when canceled or failed. */
async function collectWithProgress(
  provider: BulkFixProvider,
  scope: BulkFixScope,
  files: readonly string[],
): Promise<BulkFixAccumulator | undefined> {
  const acc = new BulkFixAccumulator();
  const batches = toBatches(files, BULK_FIX_BATCH_SIZE);
  let done = 0;
  try {
    const finished = await vscode.window.withProgress(
      { location: vscode.ProgressLocation.Notification, title: l10n('bulkFix.progress.collecting'), cancellable: true },
      async (progress, token) => {
        for (const batch of batches) {
          // Checked between batches: the server finishes a batch it started.
          if (token.isCancellationRequested) return false;
          const result = await provider.collect(batch, scope, token);
          acc.add(result.candidates, result.skipped);
          done += batch.length;
          progress.report({
            increment: (batch.length / files.length) * 100,
            message: l10n('bulkFix.progress.files', { done: String(done), total: String(files.length) }),
          });
        }
        return true;
      },
    );
    if (!finished) {
      void vscode.window.showInformationMessage(
        l10n('bulkFix.canceledDuringCollect', { done: String(done), total: String(files.length) }),
      );
      return undefined;
    }
    return acc;
  } catch (err) {
    showFailure(err);
    return undefined;
  }
}

/** Opens the Refactor Preview, then reports the outcome. */
async function previewAndApply(
  scope: BulkFixScope,
  acc: BulkFixAccumulator,
  getChannel: () => vscode.OutputChannel,
): Promise<void> {
  const title = scopeTitle(scope);
  writeReport(getChannel(), title, acc.accepted, acc.skipped);
  const showDetails = l10n('bulkFix.result.showDetails');
  if (acc.accepted.length === 0) {
    // Fixable findings existed but none produced an edit: say why, per finding.
    const pick = await vscode.window.showWarningMessage(
      l10n('bulkFix.nothingProduced', { count: String(acc.skipped.length) }),
      showDetails,
    );
    if (pick === showDetails) getChannel().show(true);
    return;
  }
  // needsConfirmation on every entry: this resolves only after the user
  // applies or discards in the Refactor Preview tab.
  const applied = await vscode.workspace.applyEdit(buildPreviewEdit(acc.accepted));
  if (!applied) {
    void vscode.window.showInformationMessage(l10n('bulkFix.preview.discarded'));
    return;
  }
  await reportApplied(acc, getChannel);
}

/** Result notification with totals and follow-up buttons. */
async function reportApplied(acc: BulkFixAccumulator, getChannel: () => vscode.OutputChannel): Promise<void> {
  const saveAll = l10n('bulkFix.result.saveAll');
  const showDetails = l10n('bulkFix.result.showDetails');
  const pick = await vscode.window.showInformationMessage(
    l10n('bulkFix.result.applied', {
      applied: String(acc.accepted.length),
      files: String(editedFileCount(acc.accepted)),
      skipped: String(acc.skipped.length),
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
function showFailure(err: unknown): void {
  const reason = err instanceof Error ? err.message : String(err);
  void vscode.window.showErrorMessage(l10n('bulkFix.requestFailed', { reason }));
}
