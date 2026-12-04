/**
 * "Fix All" commands: apply saropa_lints quick fixes in bulk.
 *
 * Flow (mirrors what VS Code / Dart-Code do for their own bulk fixes):
 * command -> availability check -> unsaved-file check -> modal prompt with
 * counts (fixes, files, rules) -> cancellable collection in file batches ->
 * Refactor Preview (bottom panel, checkable tree; capped, with a notice, at
 * BULK_FIX_PREVIEW_CAP fixes; watched for edits by anyone else while open)
 * -> apply -> notification with applied / skipped totals and a details
 * report. Collection lives in bulkFixCollectRun.ts and the preview/apply
 * half in bulkFixOutcome.ts.
 *
 * Every exit path shows something: a canceled prompt, an empty scope, a
 * stopped server and a discarded preview each have their own message, so a
 * click never ends in silence.
 */

import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { collectWithProgress } from './bulkFixCollectRun';
import { ruleCount, ruleFromArg } from './bulkFixGrouping';
import { previewAndApply } from './bulkFixOutcome';
import { confirmRun, ensureSaved, showEmpty, showUnavailable } from './bulkFixPrompts';
import { showFailure } from './bulkFixResultMessages';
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
    showEmpty({ kind: 'workspace' }, summary.failedFiles ?? 0);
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

/**
 * Summary with a cancellable progress notification; undefined (after a
 * message) on failure, warm-up or cancel. Cancellable because the server
 * re-analyzes every changed file in scope before counting (minutes after a
 * branch switch); the token reaches it as `$/cancelRequest`.
 */
async function summarizeWithProgress(provider: BulkFixProvider, scope: BulkFixScope): Promise<BulkFixSummary | undefined> {
  let canceled = false;
  try {
    const summary = await vscode.window.withProgress(
      { location: vscode.ProgressLocation.Notification, title: l10n('bulkFix.progress.counting'), cancellable: true },
      (_progress, token) => {
        token.onCancellationRequested(() => (canceled = true));
        return provider.summarize(scope, token);
      },
    );
    // First: a canceled request resolves empty, which reads as warm-up.
    if (canceled) return summaryCanceled();
    if (!summary?.ready) {
      void vscode.window.showInformationMessage(l10n('bulkFix.warming'));
      return undefined;
    }
    return summary;
  } catch (err) {
    if (canceled) return summaryCanceled();
    showFailure(err);
    return undefined;
  }
}

/** Says the run stopped while counting (nothing changed). */
function summaryCanceled(): undefined {
  void vscode.window.showInformationMessage(l10n('bulkFix.canceled'));
  return undefined;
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
    // Failed files passed on: "no fixes" is not an all-clear when some
    // files could not be analyzed.
    showEmpty(scope, summary.failedFiles ?? 0);
    return;
  }
  if (!(await confirmRun(provider, scope, summary, ruleCount(summary.byRule)))) return;
  // Collection (batches, progress, snapshots) lives in bulkFixCollectRun.ts.
  const collected = await collectWithProgress(provider, scope, files);
  if (!collected) return;
  await previewAndApply(scope, collected, getChannel);
}
