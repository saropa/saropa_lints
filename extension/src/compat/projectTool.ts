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
 */
import * as path from 'node:path';
import type { ResolvedDart } from '../debug/lspResolution';
import { l10n } from '../i18n/runtime';
import { resolveDartForProject, resolveFlutterForProject } from '../vibrancy/services/sdk-toolchain';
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
