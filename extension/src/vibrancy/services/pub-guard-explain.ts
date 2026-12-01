/**
 * UI for the Vibrancy pub guard: the "Explain Last Vibrancy Skip" command.
 *
 * The skip cue itself is a Problems row in the existing Saropa status bar item
 * (see statusBarTooltip.ts), not a second footer item: the footer already has a
 * Saropa section, and a separate item duplicated it. That row links here.
 */

import * as vscode from 'vscode';
import { l10n } from '../../i18n/runtime';
import { choosePubGetAction, planPubGet, runPubGetWithProjectSdk } from './flutter-cli';
import {
    MatchedSdk, resetProbeCache, useMatchedSdk, writeFolderSdkSetting, installWithFvm,
} from './sdk-toolchain';
import {
    buildExplainModel, buildFolderPickItems, getSkips, GuardDecision, VIBRANCY_SCAN_COMMAND,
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
 * "Use this SDK for the workspace": one modal confirmation naming the SDK path
 * and the setting, then the folder-scoped write, probe-cache reset, rescan and a
 * visible outcome message. All sequencing lives in [useMatchedSdk] (unit-tested);
 * this only binds it to VS Code UI and settings.
 */
async function applyMatchedSdk(cwd: string, matched: MatchedSdk): Promise<void> {
    await useMatchedSdk(planPubGet(cwd).tool, matched, {
        confirm: async (setting, sdkPath) => {
            const use = l10n('pubGuard.useSdk.confirmButton');
            const choice = await vscode.window.showWarningMessage(
                l10n('pubGuard.useSdk.confirm', { setting, path: sdkPath }), { modal: true }, use);
            return choice === use;
        },
        writeSetting: (key, value) => writeFolderSdkSetting(cwd, { key, value }),
        resetCache: resetProbeCache,
        // Command id shared with pub-guard-record (manifest-checked by a test).
        rescan: () => vscode.commands.executeCommand(VIBRANCY_SCAN_COMMAND),
        notify: (level, message) => {
            void (level === 'info'
                ? vscode.window.showInformationMessage(message)
                : vscode.window.showWarningMessage(message));
        },
    });
}

/**
 * "Install Flutter <version> with FVM": one modal confirmation showing the exact
 * command, then the command runs in a new, shown terminal (visible, never a
 * hidden spawn) and an info message says what to do once it finishes. Sequencing
 * lives in [installWithFvm] (unit-tested); this only binds it to VS Code UI.
 */
async function runFvmInstall(cwd: string, version: string): Promise<void> {
    await installWithFvm(version, {
        confirm: async (command) => {
            const run = l10n('pubGuard.fvmInstall.confirmButton');
            const choice = await vscode.window.showWarningMessage(
                l10n('pubGuard.fvmInstall.confirm', { command }), { modal: true }, run);
            return choice === run;
        },
        runInTerminal: (command) => {
            const terminal = vscode.window.createTerminal({ name: l10n('pubGuard.fvmInstall.terminalName'), cwd });
            // Show before typing so the install output is in front of the user.
            terminal.show();
            terminal.sendText(command);
        },
        notify: (message) => { void vscode.window.showInformationMessage(message); },
    });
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
    // A match found by the SDK search (selected SDK did not fit) also gets the
    // "use this SDK for the workspace" button; without a match the settings button
    // exists, plus "install with FVM" when FVM can install the project's Flutter.
    const matched = planned.kind === 'run' ? planned.matched : undefined;
    const fvmVersion = planned.kind === 'settings' ? planned.fvmInstallVersion : undefined;
    const model = buildExplainModel(
        skip, undefined, planned.kind === 'run' ? 'runPubGet' : 'openSdkSettings',
        { matchedSdkRoot: matched?.flutterRoot, fvmInstallVersion: fvmVersion });
    if (model.kind !== 'skip') { return; }
    const buttons = model.secondary ? [model.actionLabel, model.secondary.label] : [model.actionLabel];
    const choice = await vscode.window.showInformationMessage(
        model.title, { modal: true, detail: model.detail }, ...buttons);
    if (model.secondary && choice === model.secondary.label) {
        // Dispatch on the model's own action kind so a label collision cannot misroute.
        if (model.secondary.action === 'useMatchedSdk' && matched) { await applyMatchedSdk(skip.cwd, matched); }
        if (model.secondary.action === 'installWithFvm' && fvmVersion) { await runFvmInstall(skip.cwd, fvmVersion); }
        return;
    }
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
