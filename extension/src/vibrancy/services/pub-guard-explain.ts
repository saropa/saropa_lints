/**
 * UI for the Vibrancy pub guard: the "Explain Last Vibrancy Skip" command.
 *
 * The skip cue itself is a Problems row in the existing Saropa status bar item
 * (see statusBarTooltip.ts), not a second footer item: the footer already has a
 * Saropa section, and a separate item duplicated it. That row links here.
 */

import * as vscode from 'vscode';
import { l10n } from '../../i18n/runtime';
import { choosePubGetAction, runPubGetWithProjectSdk } from './flutter-cli';
import {
    buildExplainModel, buildFolderPickItems, getSkips, GuardDecision,
} from './pub-guard-record';

/** Command id contributed in package.json. */
export const EXPLAIN_SKIP_COMMAND = 'saropaLints.packageVibrancy.explainLastSkip';

/**
 * Picks which skipped folder to explain: the only one directly, a QuickPick
 * when a multi-root workspace has several. Undefined when the user cancels.
 */
async function chooseSkip(all: readonly GuardDecision[]): Promise<GuardDecision | undefined> {
    if (all.length <= 1) { return all[0]; }
    const picked = await vscode.window.showQuickPick(buildFolderPickItems(all), {
        placeHolder: l10n('pubGuard.explain.pickFolder'),
    });
    return picked?.decision;
}

/**
 * Confirms `pub get` when the SDK would come from bare PATH: that is the
 * configuration that originally rewrote pubspec.lock with the wrong SDK, so
 * running it must be an explicit, informed choice.
 */
async function confirmPathPubGet(): Promise<boolean> {
    const run = l10n('pubGuard.explain.pathConfirmRun');
    const choice = await vscode.window.showWarningMessage(
        l10n('pubGuard.explain.pathConfirm'), { modal: true }, run);
    return choice === run;
}

/**
 * Runs the command: show the recorded decision in a modal, and on request run
 * `pub get` with the project's own SDK (dart or flutter by project type). That
 * is the one action that legitimately rewrites the lock; it is user-initiated.
 */
export async function explainLastSkip(): Promise<void> {
    const all = getSkips();
    if (all.length === 0) {
        // No silent no-op: say that nothing was recorded.
        void vscode.window.showInformationMessage(l10n('pubGuard.explain.none'));
        return;
    }
    const skip = await chooseSkip(all);
    if (!skip) { return; }
    // Decide the action first: only a compatible SDK may be offered for pub get.
    const planned = await choosePubGetAction(skip.cwd);
    const model = buildExplainModel(skip, undefined, planned.kind === 'run' ? 'runPubGet' : 'openSdkSettings');
    if (model.kind !== 'skip') { return; }
    const choice = await vscode.window.showInformationMessage(
        model.title, { modal: true, detail: model.detail }, model.actionLabel);
    if (choice !== model.actionLabel) { return; }
    if (planned.kind === 'settings') {
        // No compatible SDK installed: send the user to the setting that selects one.
        await vscode.commands.executeCommand('workbench.action.openSettings', planned.settingKey);
        return;
    }
    // A PATH-resolved SDK (only reachable with no project SDK evidence) needs a
    // second, explicit confirmation.
    if (planned.exe.source === 'path' && !(await confirmPathPubGet())) { return; }
    const result = await runPubGetWithProjectSdk(skip.cwd, planned.exe);
    if (result.success) {
        void vscode.window.showInformationMessage(l10n('pubGuard.explain.pubGetDone'));
    } else {
        void vscode.window.showWarningMessage(
            l10n('pubGuard.explain.pubGetFailed', { error: result.errorMessage ?? '' }));
    }
}

/**
 * Registers the explain command. Returns disposables for
 * `context.subscriptions`.
 */
export function registerExplainSkip(): Array<{ dispose(): unknown }> {
    return [vscode.commands.registerCommand(EXPLAIN_SKIP_COMMAND, explainLastSkip)];
}
