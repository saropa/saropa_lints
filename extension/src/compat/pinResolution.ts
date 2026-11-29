/**
 * Does the project's last package resolution match its FVM pin?
 *
 * Why: `.dart_tool/package_config.json` (`generatorVersion`, `flutterRoot`)
 * and `.dart_tool/version` are rewritten by whichever SDK last ran
 * `pub get`. When that was a global Flutter rather than the pinned one, the
 * lock and package config describe a resolution the pinned SDK did not make,
 * so any upgrade advice built on them is unreliable. The card then warns
 * instead of advising, and Apply is withheld. No `vscode` here.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';
import { fileURLToPath } from 'node:url';
import type { FvmPin } from './fvmPin';

/** Values the last resolution recorded that disagree with the pin. Each is set only when it disagrees. */
export interface PinMismatch {
  /** `generatorVersion` (the Dart that ran pub get). */
  dart?: string;
  /** `.dart_tool/version` (the Flutter that ran pub get). */
  flutter?: string;
  /** `flutterRoot` as a filesystem path. */
  flutterRoot?: string;
}

/** Canonical path for comparison; undefined when the path does not exist. */
export type Realpath = (p: string) => string | undefined;

const realRealpath: Realpath = (p) => {
  try {
    return fs.realpathSync.native(p);
  } catch {
    // Missing path (an SDK since deleted): compare the written text instead.
    return undefined;
  }
};

/** Pure: a string field of package_config.json, or undefined. */
function configField(text: string, field: string): string | undefined {
  try {
    const v = (JSON.parse(text) as Record<string, unknown>)[field];
    return typeof v === 'string' && v.trim() ? v.trim() : undefined;
  } catch {
    // Malformed package_config.json: nothing to compare.
    return undefined;
  }
}

/** Pure: `file:` URI to a path; other text is taken as a path already. */
function uriToPath(value: string): string | undefined {
  if (!value.startsWith('file:')) return value;
  try {
    return fileURLToPath(value);
  } catch {
    // A URI that cannot name a local path cannot be compared.
    return undefined;
  }
}

/**
 * Same directory? `.fvm/flutter_sdk` is a link into the FVM cache, so both
 * sides are canonicalized first; Windows paths compare case-insensitively.
 */
function sameDir(a: string, b: string, realpath: Realpath, platform: NodeJS.Platform): boolean {
  const norm = (p: string): string => {
    const resolved = path.resolve(realpath(p) ?? p).replace(/[\\/]+$/, '');
    return platform === 'win32' ? resolved.toLowerCase() : resolved;
  };
  return norm(a) === norm(b);
}

/**
 * The disagreements between the pinned, installed SDK and the files the last
 * `pub get` wrote. Undefined when they agree, when nothing was resolved yet,
 * or when the pinned SDK is not installed (that case is reported on its own).
 */
export function comparePinWithResolution(
  pin: FvmPin,
  packageConfig: string | undefined,
  dartToolVersion: string | undefined,
  realpath: Realpath = realRealpath,
  platform: NodeJS.Platform = process.platform,
): PinMismatch | undefined {
  if (!pin.sdkDir) return undefined;
  const out: PinMismatch = {};
  if (packageConfig !== undefined) {
    const generator = configField(packageConfig, 'generatorVersion');
    if (generator && pin.dartVersion && generator !== pin.dartVersion) out.dart = generator;
    const rootText = configField(packageConfig, 'flutterRoot');
    const root = rootText ? uriToPath(rootText) : undefined;
    if (root && !sameDir(root, pin.sdkDir, realpath, platform)) out.flutterRoot = root;
  }
  const flutter = dartToolVersion?.split(/\r?\n/).map((l) => l.trim()).find((l) => l.length > 0);
  if (flutter && pin.flutterVersion && flutter !== pin.flutterVersion) out.flutter = flutter;
  return Object.keys(out).length > 0 ? out : undefined;
}
