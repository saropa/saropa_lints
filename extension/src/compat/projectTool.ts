/**
 * The `dart` / `flutter` executable to spawn for a project command that can
 * re-resolve packages (`pub get`, `dart run`).
 *
 * Why: Apply, Enable and Initialize config spawned the bare PATH `dart`. In an
 * FVM-pinned project the PATH SDK is a different, usually newer one, so its
 * `pub get` (or the implicit one inside `dart run`) rewrote pubspec.lock and
 * `.dart_tool/package_config.json` for the wrong SDK. This picks the
 * workspace SDK (Dart-Code settings, `.fvm/flutter_sdk`) and, when that finds
 * nothing but a pin exists, the pinned SDK in the FVM cache. A pin whose SDK
 * is not installed refuses to run rather than fall back to PATH.
 *
 * `projectToolSpawn` (user-started runs) and `autoProjectToolSpawn` (runs
 * nobody clicked, which also refuse when they could rewrite pubspec.lock)
 * turn that decision into spawn arguments for every `dart run` site.
 */
import * as path from 'node:path';
import type { ResolvedDart } from '../debug/lspResolution';
import { l10n } from '../i18n/runtime';
import {
  describeGuard, findMatchingSdkReal, guardPubCommand, resolveDartForProject, resolveFlutterForProject, shellSafeCommand,
  workspaceFolderOf, type SdkGuardResult,
} from '../vibrancy/services/sdk-toolchain';
import { findFvmPin, type FvmPin } from './fvmPin';

export type ProjectTool = { ok: true; exe: ResolvedDart } | { ok: false; reason: string };

/** Collaborators, injectable so the decision is unit-tested without an SDK. */
export interface ProjectToolDeps {
  readonly resolve: (root: string, tool: 'dart' | 'flutter') => ResolvedDart;
  readonly findPin: (root: string) => FvmPin | undefined;
  readonly platform: NodeJS.Platform;
}

const realDeps: ProjectToolDeps = {
  resolve: (root, tool) => (tool === 'dart' ? resolveDartForProject(root) : resolveFlutterForProject(root)),
  findPin: (root) => findFvmPin(root),
  platform: process.platform,
};

/** Executable inside an installed Flutter SDK root, matching lspResolution's layout. */
function sdkExecutable(sdkDir: string, tool: 'dart' | 'flutter', platform: NodeJS.Platform): ResolvedDart {
  const win = platform === 'win32';
  if (tool === 'dart') {
    // Absolute native exe: no shell, so a path with spaces is not split.
    return { command: path.join(sdkDir, 'bin', 'cache', 'dart-sdk', 'bin', win ? 'dart.exe' : 'dart'), useShell: false, source: 'fvm' };
  }
  // flutter.bat needs a shell on Windows even by absolute path.
  return { command: path.join(sdkDir, 'bin', win ? 'flutter.bat' : 'flutter'), useShell: win, source: 'fvm' };
}

/** Which executable to run `tool` with for `root`, or why it must not run. */
export function resolveProjectTool(
  root: string,
  tool: 'dart' | 'flutter',
  deps: ProjectToolDeps = realDeps,
): ProjectTool {
  const exe = deps.resolve(root, tool);
  // A configured or linked SDK is the user's choice: use it as is.
  if (exe.source !== 'path') return { ok: true, exe };
  const pin = deps.findPin(root);
  // Not pinned: PATH is the only SDK there is (previous behavior).
  if (!pin) return { ok: true, exe };
  if (pin.sdkDir) return { ok: true, exe: sdkExecutable(pin.sdkDir, tool, deps.platform) };
  return { ok: false, reason: l10n('compat.sdk.pinNotInstalledRefused', { pinned: pin.pinned ?? '', tool }) };
}

/** A ready-to-spawn command: already shell-quoted when `shell` is true. */
export interface ToolSpawn {
  readonly command: string;
  readonly shell: boolean;
}

export type ToolSpawnResult = { ok: true; spawn: ToolSpawn } | { ok: false; reason: string };

/**
 * Turns a resolved executable into spawn arguments. A bare PATH tool keeps the
 * caller's own shell choice (`pathShell`) so unpinned projects spawn exactly as
 * before (same `.bat` / PATHEXT handling); an absolute SDK executable uses the
 * resolver's shell decision and is quoted when a shell would split it.
 */
function toSpawn(exe: ResolvedDart, tool: 'dart' | 'flutter', pathShell: boolean): ToolSpawn {
  if (exe.source === 'path') return { command: tool, shell: pathShell };
  return { command: shellSafeCommand(exe.command, exe.useShell), shell: exe.useShell };
}

/**
 * Spawn arguments for a run the user started (a click or a command), or the
 * localized reason it must not run. Bug fix: cross-file, stale-ignore, audit,
 * Project Health / Map / Code Health and similar runners spawned bare PATH
 * `dart run`, which in an FVM-pinned project re-resolved packages with a
 * different SDK and rewrote pubspec.lock.
 */
export function projectToolSpawn(
  root: string,
  tool: 'dart' | 'flutter',
  pathShell: boolean,
  deps: ProjectToolDeps = realDeps,
): ToolSpawnResult {
  const sdk = resolveProjectTool(root, tool, deps);
  // Refusal (pinned SDK not installed) passes its localized reason through.
  if (!sdk.ok) return sdk;
  return { ok: true, spawn: toSpawn(sdk.exe, tool, pathShell) };
}

/** Collaborators for {@link autoProjectToolSpawn}; the guard is injectable for tests. */
export interface AutoRunDeps extends ProjectToolDeps {
  readonly guard: (root: string, exe: ResolvedDart) => Promise<SdkGuardResult>;
}

const realAutoDeps: AutoRunDeps = {
  ...realDeps,
  // Not recorded: these skips must not replace Vibrancy's "last skip" record.
  guard: (root, exe) => guardPubCommand(root, exe, { stopAt: workspaceFolderOf(root), record: false, findSdk: findMatchingSdkReal }),
};

/**
 * Spawn arguments for a run nobody clicked (scan-on-save, the scan daemon,
 * the background baseline scan), or the localized reason it was skipped.
 *
 * Beyond {@link projectToolSpawn}: in a pinned project the run is skipped when
 * `dart run` would re-resolve packages (stale lock, or the project was
 * resolved with a different SDK), because that implicit `pub get` would
 * rewrite pubspec.lock without the user asking. Unpinned projects skip the
 * guard so they behave exactly as before.
 */
export async function autoProjectToolSpawn(
  root: string,
  tool: 'dart' | 'flutter',
  pathShell: boolean,
  deps: AutoRunDeps = realAutoDeps,
): Promise<ToolSpawnResult> {
  const sdk = resolveProjectTool(root, tool, deps);
  if (!sdk.ok) return sdk;
  // Only a pinned project gains the lock guard (non-pinned: previous behavior).
  if (deps.findPin(root)) {
    let guard: SdkGuardResult;
    try {
      guard = await deps.guard(root, sdk.exe);
    } catch {
      // A guard that cannot decide must not let the run touch the lock.
      guard = { safe: false, reasonKey: 'pubGuard.staleLock' };
    }
    if (!guard.safe) {
      return { ok: false, reason: l10n('compat.sdk.autoRunSkipped', { reason: describeGuard(guard) }) };
    }
    // The guard found an installed SDK matching the project: run with that one.
    if (guard.sdk) {
      return { ok: true, spawn: toSpawn(tool === 'dart' ? guard.sdk.dart : guard.sdk.flutter, tool, pathShell) };
    }
  }
  return { ok: true, spawn: toSpawn(sdk.exe, tool, pathShell) };
}
