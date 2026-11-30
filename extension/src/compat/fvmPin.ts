/**
 * FVM pin detection for the version-compatibility card.
 *
 * Why this exists: the card used to take the project's Dart version from
 * `.dart_tool/package_config.json` `generatorVersion`. That field records which
 * SDK last ran package resolution, not the SDK the project is pinned to. One
 * `pub get` from a newer global Flutter made an FVM-pinned project (Flutter
 * 3.32.8 = Dart 3.8.1) read as Dart 3.14.0, and the card then recommended a
 * saropa_lints release the pinned SDK cannot run. When a pin exists, the pinned
 * SDK on disk (`<sdk>/bin/cache/dart-sdk/version`) is the source of truth.
 *
 * No `vscode` here; all filesystem and environment access is injectable so the
 * lookup is unit-tested without a real FVM install.
 */
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';

/** Filesystem and environment access used by the pin lookup. */
export interface FvmIo {
  readonly exists: (p: string) => boolean;
  /** File text, or undefined when missing/unreadable. */
  readonly readFile: (p: string) => string | undefined;
  readonly env: NodeJS.ProcessEnv;
  readonly platform: NodeJS.Platform;
  readonly home: string;
}

/** What an FVM pin says, and what of it is installed on this machine. */
export interface FvmPin {
  /** Directory that holds `.fvmrc` / `.fvm/`. */
  readonly dir: string;
  /** The file that names the pinned release; undefined when only `.fvm/` exists. */
  readonly pinFile?: string;
  /** Zero-based line of the release in `pinFile`, for the card's link. */
  readonly pinLine?: number;
  /** Release as written in the pin (`3.32.8`, or a channel such as `stable`). */
  readonly pinned?: string;
  /** Root of the installed pinned Flutter SDK; undefined when not installed here. */
  readonly sdkDir?: string;
  /** Flutter version of the installed SDK (falls back to a numeric pin). */
  readonly flutterVersion?: string;
  /** Dart version shipped in the installed SDK. */
  readonly dartVersion?: string;
}

const realIo: FvmIo = {
  exists: (p) => fs.existsSync(p),
  readFile: (p) => {
    try {
      return fs.readFileSync(p, 'utf8');
    } catch {
      // Missing or unreadable: the caller treats it as "no such source".
      return undefined;
    }
  },
  env: process.env,
  platform: process.platform,
  home: os.homedir(),
};

const VERSION_RE = /^\d+\.\d+\.\d+/;

/** Pure: a JSON string field, or undefined when the text is not JSON or the field is not a string. */
function jsonField(text: string | undefined, field: string): string | undefined {
  if (text === undefined) return undefined;
  try {
    const v = (JSON.parse(text) as Record<string, unknown>)[field];
    return typeof v === 'string' && v.trim() ? v.trim() : undefined;
  } catch {
    // Malformed pin file: no release can be read from it.
    return undefined;
  }
}

/** Pure: zero-based line holding `"field":` in a JSON file, or undefined. */
function jsonFieldLine(text: string, field: string): number | undefined {
  const i = text.split(/\r?\n/).findIndex((l) => new RegExp(`"${field}"\\s*:`).test(l));
  return i < 0 ? undefined : i;
}

/**
 * Directories FVM may keep installed releases in, in lookup order. Each is
 * only checked for existence, so listing a layout this machine does not use
 * costs nothing. `FVM_CACHE_PATH` (FVM 3) and `FVM_HOME` (FVM 2) override the
 * defaults; FVM keeps releases under `<home>/versions/<release>`.
 */
export function fvmCacheDirs(io: Pick<FvmIo, 'env' | 'platform' | 'home'>): string[] {
  const homes: string[] = [];
  for (const v of [io.env.FVM_CACHE_PATH, io.env.FVM_HOME]) {
    if (v && v.trim()) homes.push(v.trim());
  }
  if (io.platform === 'win32') {
    // FVM 3 defaults to %LOCALAPPDATA%\fvm on Windows; FVM 2 used the home folder.
    if (io.env.LOCALAPPDATA) homes.push(path.join(io.env.LOCALAPPDATA, 'fvm'));
    homes.push(path.join(io.home, 'fvm'));
  } else {
    // macOS and Linux default to ~/fvm; some Linux installs follow XDG cache.
    homes.push(path.join(io.home, 'fvm'));
    if (io.env.XDG_CACHE_HOME) homes.push(path.join(io.env.XDG_CACHE_HOME, 'fvm'));
    homes.push(path.join(io.home, '.cache', 'fvm'));
  }
  return homes.map((h) => path.join(h, 'versions'));
}

/** Pure-ish: Flutter version of an SDK root, from the files the Flutter tool writes. */
function readSdkFlutterVersion(sdkDir: string, io: FvmIo): string | undefined {
  // Newer Flutter writes bin/cache/flutter.version.json; older ships a root `version` file.
  const json = io.readFile(path.join(sdkDir, 'bin', 'cache', 'flutter.version.json'));
  const fromJson = jsonField(json, 'frameworkVersion') ?? jsonField(json, 'flutterVersion');
  if (fromJson && VERSION_RE.test(fromJson)) return fromJson;
  const first = io.readFile(path.join(sdkDir, 'version'))?.split(/\r?\n/)[0]?.trim();
  return first && VERSION_RE.test(first) ? first : undefined;
}

/** Dart version file of a Flutter SDK; present only once the SDK has been set up. */
function dartVersionFile(sdkDir: string): string {
  return path.join(sdkDir, 'bin', 'cache', 'dart-sdk', 'version');
}

/**
 * The installed SDK for a pin: the project's `.fvm/flutter_sdk` link first
 * (what FVM itself points the IDE at), then the FVM cache by release name.
 * An SDK whose Dart cache was never downloaded counts as not installed,
 * because its Dart version cannot be read.
 */
function locatePinnedSdk(dir: string, pinned: string | undefined, io: FvmIo): string | undefined {
  const candidates = [path.join(dir, '.fvm', 'flutter_sdk')];
  if (pinned) candidates.push(...fvmCacheDirs(io).map((c) => path.join(c, pinned)));
  return candidates.find((c) => io.exists(dartVersionFile(c)));
}

/**
 * True when `dir/.fvm` is a project pin folder. A bare `.fvm` folder is not
 * enough: FVM installs can keep global state in a `.fvm` folder under the
 * user's home, which must not read as a pin for every project below it.
 */
function hasProjectFvmDir(dir: string, io: FvmIo): boolean {
  return ['flutter_sdk', 'fvm_config.json', 'version'].some((f) => io.exists(path.join(dir, '.fvm', f)));
}

/** Nearest directory at or above `start` that holds `.fvmrc` or a project `.fvm/`. */
function findPinDir(start: string, io: FvmIo): string | undefined {
  // Windows paths are case-insensitive, and VS Code's `fsPath` lower-cases the
  // drive letter while `os.homedir()` does not: an exact string compare never
  // matched there, so FVM's global `~/.fvm` read as a pin.
  const key = (p: string): string =>
    io.platform === 'win32' ? path.resolve(p).toLowerCase() : path.resolve(p);
  const home = key(io.home);
  let dir = start;
  for (;;) {
    // The home folder holds FVM's global state, never a project pin.
    if (key(dir) === home) return undefined;
    if (io.exists(path.join(dir, '.fvmrc')) || hasProjectFvmDir(dir, io)) return dir;
    const parent = path.dirname(dir);
    // dirname fixed point = filesystem root: no pin anywhere above.
    if (parent === dir) return undefined;
    dir = parent;
  }
}

/**
 * The FVM pin governing `start`, or undefined when the project is not pinned.
 * The release is read from `.fvmrc` (FVM 3), then `.fvm/fvm_config.json`
 * (FVM 2), then `.fvm/version` (written by FVM 3 next to the link).
 */
export function findFvmPin(start: string, io: FvmIo = realIo): FvmPin | undefined {
  const dir = findPinDir(start, io);
  if (!dir) return undefined;
  const sources: Array<{ file: string; field?: string }> = [
    { file: path.join(dir, '.fvmrc'), field: 'flutter' },
    { file: path.join(dir, '.fvm', 'fvm_config.json'), field: 'flutterSdkVersion' },
    { file: path.join(dir, '.fvm', 'version') },
  ];
  let pinned: string | undefined;
  let pinFile: string | undefined;
  let pinLine: number | undefined;
  for (const s of sources) {
    const text = io.readFile(s.file);
    const value = s.field ? jsonField(text, s.field) : text?.split(/\r?\n/)[0]?.trim() || undefined;
    if (text === undefined || !value) continue;
    pinned = value;
    pinFile = s.file;
    pinLine = s.field ? jsonFieldLine(text, s.field) : 0;
    break;
  }
  const sdkDir = locatePinnedSdk(dir, pinned, io);
  const dartVersion = sdkDir ? io.readFile(dartVersionFile(sdkDir))?.trim().split(/\s/)[0] : undefined;
  // A numeric pin names the Flutter release even when the SDK is not installed.
  const flutterVersion = (sdkDir ? readSdkFlutterVersion(sdkDir, io) : undefined)
    ?? (pinned && VERSION_RE.test(pinned) ? pinned : undefined);
  return {
    dir,
    ...(pinFile ? { pinFile } : {}),
    ...(pinLine !== undefined ? { pinLine } : {}),
    ...(pinned ? { pinned } : {}),
    ...(sdkDir ? { sdkDir } : {}),
    ...(flutterVersion ? { flutterVersion } : {}),
    ...(dartVersion && VERSION_RE.test(dartVersion) ? { dartVersion } : {}),
  };
}
