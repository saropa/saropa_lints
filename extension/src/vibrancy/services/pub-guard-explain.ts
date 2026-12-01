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
    MatchedSdk, PubGetChoice, resetProbeCache, useMatchedSdk, useSdkConfirmMessage,
    writeFolderSdkSetting, readFolderSdkSetting, installWithFvm, isDartSdkPathConfigured,
} from './sdk-toolchain';
import { ResolvedDart } from '../../debug/lspResolution';
import {
    buildExplainModel, buildFolderPickItems, FolderPickItem, getSkips, GuardDecision, VIBRANCY_SCAN_COMMAND,
} from './pub-guard-record';

/** Command id contributed in package.json. */
export const EXPLAIN_SKIP_COMMAND = 'saropaLints.packageVibrancy.explainLastSkip';

/** VS Code command that opens the Settings UI filtered to one setting key. */
export const OPEN_SETTINGS_COMMAND = 'workbench.action.openSettings';

/** Result shape of a `pub get` run; only what the dialog reports. */
interface PubGetResult { readonly success: boolean; readonly errorMessage?: string }

/**
 * Every side effect of the Explain dialog, injected. Why: the dialog's choices
 * (which button runs which action, the FVM terminal call, the settings command)
 * are the risky part and need unit tests without an Extension Host; production
 * binds this to `vscode` via [realEnv], tests pass a recording fake.
 */
export interface ExplainEnv {
    readonly getSkips: () => readonly GuardDecision[];
    /** Multi-root folder picker; undefined = dismissed. */
    readonly pickFolder: (items: readonly FolderPickItem[]) => Promise<FolderPickItem | undefined>;
    /** Modal info dialog; resolves the clicked button label, undefined = dismissed. */
    readonly showInfo: (message: string, detail: string, buttons: readonly string[]) => Promise<string | undefined>;
    /** Modal warning confirmation; resolves the clicked button label, undefined = dismissed. */
    readonly showWarn: (message: string, button: string) => Promise<string | undefined>;
    /** Non-modal outcome messages (no silent async). */
    readonly notify: (level: 'info' | 'warning', message: string) => void;
    readonly executeCommand: (id: string, ...args: unknown[]) => PromiseLike<unknown>;
    /** Creates a terminal; the dialog must `show()` it before typing. */
    readonly createTerminal: (name: string, cwd: string) => { show(): void; sendText(text: string): void };
    readonly planTool: (cwd: string) => 'dart' | 'flutter';
    readonly choosePubGetAction: (cwd: string) => Promise<PubGetChoice>;
    readonly runPubGet: (cwd: string, exe: ResolvedDart) => Promise<PubGetResult>;
    readonly isDartSdkPathSet: (cwd: string) => boolean;
    /** Folder-level value of the setting (undefined = unset), captured for rollback. */
    readonly readSetting: (cwd: string, key: 'sdkPath' | 'flutterSdkPath') => string | undefined;
    /** Undefined value clears the folder-level entry (rollback of a previously unset setting). */
    readonly writeSetting: (cwd: string, key: 'sdkPath' | 'flutterSdkPath', value: string | undefined) => Promise<void>;
    readonly resetCache: () => void;
}

/** Production binding of [ExplainEnv] to the real `vscode` API and Vibrancy services. */
export function realEnv(): ExplainEnv {
    return {
        getSkips,
        pickFolder: async (items) => vscode.window.showQuickPick(items, {
            placeHolder: l10n('pubGuard.explain.pickFolder'),
        }),
        showInfo: async (message, detail, buttons) => vscode.window.showInformationMessage(
            message, { modal: true, detail }, ...buttons),
        showWarn: async (message, button) => vscode.window.showWarningMessage(message, { modal: true }, button),
        notify: (level, message) => {
            void (level === 'info'
                ? vscode.window.showInformationMessage(message)
                : vscode.window.showWarningMessage(message));
        },
        executeCommand: (id, ...args) => vscode.commands.executeCommand(id, ...args),
        createTerminal: (name, cwd) => vscode.window.createTerminal({ name, cwd }),
        planTool: (cwd) => planPubGet(cwd).tool,
        choosePubGetAction,
        runPubGet: runPubGetWithProjectSdk,
        isDartSdkPathSet: isDartSdkPathConfigured,
        readSetting: readFolderSdkSetting,
        writeSetting: (cwd, key, value) => writeFolderSdkSetting(cwd, { key, value }),
        resetCache: resetProbeCache,
    };
}

/**
 * Picks which skipped folder to explain: the only one directly, a QuickPick
 * when a multi-root workspace has several. Undefined when the user cancels.
 */
async function chooseSkip(env: ExplainEnv, all: readonly GuardDecision[]): Promise<GuardDecision | undefined> {
    if (all.length <= 1) { return all[0]; }
    const picked = await env.pickFolder(buildFolderPickItems(all));
    return picked?.decision;
}

/**
 * Confirms `pub get` when the SDK would come from bare PATH: that is the
 * configuration that originally rewrote pubspec.lock with the wrong SDK, so
 * running it must be an explicit, informed choice.
 */
async function confirmPathPubGet(env: ExplainEnv): Promise<boolean> {
    const run = l10n('pubGuard.explain.pathConfirmRun');
    return (await env.showWarn(l10n('pubGuard.explain.pathConfirm'), run)) === run;
}

/**
 * "Use this SDK for the workspace": one modal confirmation naming every setting
 * that will be written (both `dart.flutterSdkPath` and `dart.sdkPath` when the
 * latter is already set, since Dart-Code prefers it), then the folder-scoped
 * writes, probe-cache reset, rescan and a visible outcome message. All sequencing
 * lives in [useMatchedSdk] (unit-tested); this only binds it to [env].
 */
async function applyMatchedSdk(env: ExplainEnv, cwd: string, matched: MatchedSdk): Promise<void> {
    await useMatchedSdk(env.planTool(cwd), matched, {
        confirm: async (writes) => {
            const use = l10n('pubGuard.useSdk.confirmButton');
            return (await env.showWarn(useSdkConfirmMessage(writes), use)) === use;
        },
        isDartSdkPathSet: () => env.isDartSdkPathSet(cwd),
        readSetting: (key) => env.readSetting(cwd, key),
        writeSetting: (key, value) => env.writeSetting(cwd, key, value),
        resetCache: env.resetCache,
        // Command id shared with pub-guard-record (manifest-checked by a test).
        rescan: () => env.executeCommand(VIBRANCY_SCAN_COMMAND),
        notify: env.notify,
    });
}

/**
 * "Install Flutter <version> with FVM": one modal confirmation showing the exact
 * command, then the command runs in a new, shown terminal (visible, never a
 * hidden spawn) and an info message says what to do once it finishes. Sequencing
 * lives in [installWithFvm] (unit-tested); this only binds it to [env].
 */
async function runFvmInstall(env: ExplainEnv, cwd: string, version: string): Promise<void> {
    await installWithFvm(version, {
        confirm: async (command) => {
            const run = l10n('pubGuard.fvmInstall.confirmButton');
            return (await env.showWarn(l10n('pubGuard.fvmInstall.confirm', { command }), run)) === run;
        },
        runInTerminal: (command) => {
            const terminal = env.createTerminal(l10n('pubGuard.fvmInstall.terminalName'), cwd);
            // Show before typing so the install output is in front of the user.
            terminal.show();
            terminal.sendText(command);
        },
        notify: (message) => env.notify('info', message),
    });
}

/**
 * Runs the command: show the recorded decision in a modal, and on request run
 * `pub get` with the project's own SDK (dart or flutter by project type). That
 * is the one action that legitimately rewrites the lock; it is user-initiated.
 * [env] defaults to the real VS Code binding; tests inject a fake.
 */
export async function explainLastSkip(env: ExplainEnv = realEnv()): Promise<void> {
    const all = env.getSkips();
    if (all.length === 0) {
        // No silent no-op: say that nothing was recorded.
        env.notify('info', l10n('pubGuard.explain.none'));
        return;
    }
    const skip = await chooseSkip(env, all);
    if (!skip) { return; }
    // Decide the action first: only a compatible SDK may be offered for pub get.
    const planned = await env.choosePubGetAction(skip.cwd);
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
    const choice = await env.showInfo(model.title, model.detail, buttons);
    if (model.secondary && choice === model.secondary.label) {
        // Dispatch on the model's own action kind so a label collision cannot misroute.
        if (model.secondary.action === 'useMatchedSdk' && matched) { await applyMatchedSdk(env, skip.cwd, matched); }
        if (model.secondary.action === 'installWithFvm' && fvmVersion) { await runFvmInstall(env, skip.cwd, fvmVersion); }
        return;
    }
    // Dismissed (undefined) or any unknown label: do nothing.
    if (choice !== model.actionLabel) { return; }
    if (planned.kind === 'settings') {
        // No compatible SDK installed: send the user to the setting that selects one.
        await env.executeCommand(OPEN_SETTINGS_COMMAND, planned.settingKey);
        return;
    }
    // A PATH-resolved SDK (only reachable with no project SDK evidence) needs a
    // second, explicit confirmation.
    if (planned.exe.source === 'path' && !(await confirmPathPubGet(env))) { return; }
    const result = await env.runPubGet(skip.cwd, planned.exe);
    if (result.success) {
        env.notify('info', l10n('pubGuard.explain.pubGetDone'));
    } else {
        env.notify('warning', l10n('pubGuard.explain.pubGetFailed', { error: result.errorMessage ?? '' }));
    }
}

/**
 * Registers the explain command. Returns disposables for
 * `context.subscriptions`.
 */
export function registerExplainSkip(): Array<{ dispose(): unknown }> {
    // Wrapper so the command's invocation args are never mistaken for an env.
    return [vscode.commands.registerCommand(EXPLAIN_SKIP_COMMAND, () => explainLastSkip())];
}
