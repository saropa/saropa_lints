/**
 * Module overview (comment coverage pass).
 * comment-coverage: module overview (batch).
 *
 * Vibrancy UI experiment: scoring, providers, and webview assets.
 */

import { execFile } from 'child_process';
import * as fs from 'node:fs';
import * as path from 'node:path';
import { parseDepSpecs, usesFlutterSdk } from './pub-dep-specs';
import type { ResolvedDart } from '../../debug/lspResolution';
import {
    describeGuard, guardPubCommand, resolveDartForProject, workspaceFolderOf, resolveFlutterForProject,
    shellSafeCommand, findMatchingSdkReal, choosePubGetSdk, readSdkEvidence, realPubGetIo, type PubGetChoice,
    fvmInstallOffer, isFvmOnPathReal,
} from './sdk-toolchain';
import { resolveProjectTool } from '../../compat/projectTool';

/** Result of a Flutter CLI command execution. */
export interface CommandResult {
    readonly success: boolean;
    readonly output: string;
    /**
     * Node error message when the process failed to spawn or exited
     * with non-zero status. Populated only on failure so callers can
     * log a concrete reason instead of a generic "CLI failed".
     */
    readonly errorMessage?: string;
}

/**
 * Spawns [exe] and folds the result into a [CommandResult].
 *
 * Shell use is decided by the resolver (`exe.useShell`): bare PATH `dart` /
 * `flutter` on Windows are `.bat` files that `execFile` cannot find without a
 * shell (PATHEXT is not consulted), while absolute SDK paths need none. Args
 * are hardcoded and `cwd` is a workspace path we control — no injection risk.
 */
function spawnCommand(
    exe: ResolvedDart, args: string[], cwd: string, timeout: number,
): Promise<CommandResult> {
    return new Promise((resolve) => {
        execFile(
            // Quote absolute SDK paths with spaces when a shell is in play.
            shellSafeCommand(exe.command, exe.useShell), args,
            { encoding: 'utf-8', timeout, cwd, shell: exe.useShell },
            (err, stdout, stderr) => {
                resolve({
                    success: !err,
                    output: (stdout || '') + (stderr || ''),
                    errorMessage: err ? err.message : undefined,
                });
            },
        );
    });
}

/**
 * Bug fix: `flutter` used to be spawned by bare name from the host PATH, so a
 * newer global SDK ran against an FVM-pinned project. Resolve the workspace's
 * SDK instead (settings -> FVM pin -> PATH).
 */
function runFlutterCommand(
    args: string[], cwd: string, timeout: number,
): Promise<CommandResult> {
    // resolveProjectTool adds the FVM-cache step: a pin with no
    // `.fvm/flutter_sdk` link used to fall through to the PATH Flutter.
    return spawnProjectTool('flutter', args, cwd, timeout);
}

/**
 * Spawns [tool] with the project's SDK (settings -> `.fvm/flutter_sdk` -> FVM
 * cache -> PATH when unpinned). A pin whose SDK is not installed is reported
 * as a failed command with the localized reason instead of running PATH.
 */
function spawnProjectTool(
    tool: 'dart' | 'flutter', args: string[], cwd: string, timeout: number,
): Promise<CommandResult> {
    const sdk = resolveProjectTool(cwd, tool);
    if (!sdk.ok) {
        return Promise.resolve({ success: false, output: sdk.reason, errorMessage: sdk.reason });
    }
    return spawnCommand(sdk.exe, args, cwd, timeout);
}

/**
 * Runs a READ-ONLY `dart pub` query. Bug fix: bare PATH `dart` re-resolved the
 * project with the wrong SDK and rewrote pubspec.lock / package_config.json.
 * Now (1) the workspace SDK is used and (2) when that SDK still differs from
 * the one that last resolved the project, the command is NOT run, because pub
 * would re-resolve and mutate the lockfile. A skipped run reports failure with
 * the reason so callers degrade like any other CLI failure.
 */
async function runDartCommand(
    args: string[], cwd: string, timeout: number,
): Promise<CommandResult> {
    // Project SDK incl. the FVM cache; a pin that is not installed is a failed
    // command with its localized reason (never the PATH SDK).
    const sdk = resolveProjectTool(cwd, 'dart');
    if (!sdk.ok) return { success: false, output: '', errorMessage: sdk.reason };
    const dart = sdk.exe;
    const guard = await guardPubCommand(cwd, dart, { stopAt: workspaceFolderOf(cwd), findSdk: findMatchingSdkReal });
    if (!guard.safe) {
        // The guard already recorded this skip (status-bar item + "Explain Last
        // Vibrancy Skip"); the same localized text is the failure reason.
        const reason = describeGuard(guard);
        return { success: false, output: '', errorMessage: reason };
    }
    // A matched installed SDK replaces the selected one that did not fit.
    return spawnCommand(guard.sdk?.dart ?? dart, args, cwd, timeout);
}

/**
 * Run `dart pub outdated --json --transitive` in the given directory.
 *
 * `--transitive` is required so contested SHARED transitive deps (analyzer,
 * meta, characters, …) appear in the output with their own resolvable/latest.
 * Diamond-conflict detection pivots on those rows: a direct dep is held back
 * because a sibling caps a shared transitive dep below the version the direct
 * dep needs. Without `--transitive` the pivot dep is invisible and the block
 * looks like an unexplained "constrained" with no named blocker. Adding
 * transitive rows is strictly more data — direct-dep classification still
 * keys off the direct entries, so the extra rows do not change it.
 */
export function runDartPubOutdated(cwd: string): Promise<CommandResult> {
    return runDartCommand(
        ['pub', 'outdated', '--json', '--transitive'], cwd, 120_000,
    );
}

/** Run `dart pub deps --json` in the given directory. */
export function runDartPubDeps(cwd: string): Promise<CommandResult> {
    return runDartCommand(['pub', 'deps', '--json'], cwd, 60_000);
}

/** Run `flutter pub get` in the given directory. */
export function runPubGet(cwd: string): Promise<CommandResult> {
    return runFlutterCommand(['pub', 'get'], cwd, 60_000);
}

/** Run `flutter test` in the given directory. */
export function runFlutterTest(cwd: string): Promise<CommandResult> {
    return runFlutterCommand(['test'], cwd, 300_000);
}

/** Which tool `pub get` should use for a project, and the resolved executable. */
export interface PubGetPlan {
    readonly tool: 'dart' | 'flutter';
    readonly exe: ResolvedDart;
}

/**
 * Chooses `flutter pub get` for projects that depend on the Flutter SDK
 * (`sdk: flutter`) and `dart pub get` otherwise. Why: a pure-Dart project with
 * only `dart.sdkPath` set has no Flutter SDK configured, so always running
 * `flutter` would fall back to the PATH Flutter, the exact wrong-SDK situation
 * this guard exists to prevent. An unreadable pubspec defaults to flutter (the
 * pre-existing behavior).
 */
export function planPubGet(cwd: string): PubGetPlan {
    let flutter = true;
    try {
        flutter = usesFlutterSdk(parseDepSpecs(fs.readFileSync(path.join(cwd, 'pubspec.yaml'), 'utf8')));
    } catch {
        // Unreadable pubspec: keep the default (flutter).
    }
    return flutter
        ? { tool: 'flutter', exe: resolveFlutterForProject(cwd) }
        : { tool: 'dart', exe: resolveDartForProject(cwd) };
}

/**
 * Runs `pub get` with the project's own SDK per [planPubGet]. This is the
 * user-initiated remedy for a guard skip, so it is deliberately NOT guarded:
 * rewriting the lock is its job.
 */
export function runPubGetWithProjectSdk(cwd: string, exe?: ResolvedDart): Promise<CommandResult> {
    // An SDK already vetted by [choosePubGetAction] (possibly a matched one) runs as is.
    if (exe) { return spawnCommand(exe, ['pub', 'get'], cwd, 120_000); }
    // Same tool choice as planPubGet, resolved with the FVM-cache step so an
    // unlinked pin still runs its own SDK (or refuses when not installed).
    return spawnProjectTool(planPubGet(cwd).tool, ['pub', 'get'], cwd, 120_000);
}

/**
 * What the Explain dialog may offer for [cwd]: run `pub get` with a compatible
 * SDK (selected or matched), or open the SDK settings when the selected SDK does
 * not fit the project and no installed SDK does. Why: offering to run with a
 * mismatched SDK is exactly what rewrote pubspec.lock with the wrong SDK.
 */
export async function choosePubGetAction(cwd: string): Promise<PubGetChoice> {
    const plan = planPubGet(cwd);
    // Same resolution (incl. the FVM cache step) the run itself uses.
    const sdk = resolveProjectTool(cwd, plan.tool);
    // A pin that is not installed: let the run report its own localized refusal.
    if (!sdk.ok) { return { kind: 'run', exe: plan.exe }; }
    const evidence = readSdkEvidence(cwd, workspaceFolderOf(cwd));
    const choice = await choosePubGetSdk(plan.tool, sdk.exe, evidence, realPubGetIo, findMatchingSdkReal);
    // No installed SDK fits: when FVM can install the project's exact Flutter
    // version, carry that so the dialog can offer it (PATH check only, no spawn).
    if (choice.kind === 'settings') {
        const version = fvmInstallOffer(plan.tool, evidence, isFvmOnPathReal());
        if (version) { return { ...choice, fvmInstallVersion: version }; }
    }
    return choice;
}
