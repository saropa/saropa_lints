/**
 * Read-only facts about a target project, gathered from files on disk only
 * (no network, no process spawn except the optional Flutter SDK lookup that
 * `deriveSdkPinsOrNull` already performs). Slice A of the extension
 * compatibility design in plans/history/2026.10/2026.10.28/PLAN_analyzer_12_to_13_14_upgrade.md.
 *
 * Every field is optional/absent when its source is missing or unparseable;
 * a reader never throws.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';
import { getPluginsIntegrationState } from '../setup';
import { readConfiguredPluginVersion } from '../analysisOptionsVersion';
import { readInstalledVersion } from '../upgrade-checker';
import { deriveSdkPinsOrNull } from '../vibrancy/services/sdk-pins';
import { parseEnvironmentConstraints } from '../vibrancy/services/pubspec-parser';
import { parseDepSpecs, usesFlutterSdk } from '../vibrancy/services/pub-dep-specs';
import * as semver from 'semver';
import { findFvmPin } from './fvmPin';
import { comparePinWithResolution, type PinMismatch } from './pinResolution';

export interface ProjectFacts {
  dartVersion?: string;
  flutterVersion?: string;
  flutterMetaPin?: string;
  locked: {
    saropaLints?: { version: string; source: string };
    analyzer?: string;
    meta?: string;
  };
  /** saropa_lints is declared in pubspec.yaml dependencies or dev_dependencies. */
  inPubspec: boolean;
  /** Version string from the live `plugins: saropa_lints: version:` entry. */
  pluginVersion?: string;
  /** The plugins block was commented out by the extension's Off toggle. */
  pluginBlockDisabled: boolean;
  /** Set when this package is a pub workspace member; the workspace root dir. */
  workspaceRoot?: string;
  /**
   * Set when an FVM pin (`.fvmrc` / `.fvm/`) governs the project. The SDK
   * versions above then come from the pinned SDK, never from `.dart_tool/`.
   */
  fvm?: {
    /** Release as written in the pin. */
    pinned?: string;
    /** False when the pinned SDK is not on this machine, so its Dart is unknown. */
    installed: boolean;
    /** The last `pub get` was run by a different SDK than the pin. */
    mismatch?: PinMismatch;
  };
  /** Lowest Dart version pubspec.yaml's `environment: sdk:` admits. */
  minDartVersion?: string;
}

function readText(file: string): string | undefined {
  try {
    return fs.readFileSync(file, 'utf8');
  } catch {
    return undefined;
  }
}

/** Pure: Dart SDK version from `.dart_tool/package_config.json` generatorVersion. */
export function parseDartVersion(packageConfigJson: string): string | undefined {
  try {
    const v = (JSON.parse(packageConfigJson) as { generatorVersion?: unknown }).generatorVersion;
    return typeof v === 'string' && /^\d+\.\d+\.\d+/.test(v.trim()) ? v.trim() : undefined;
  } catch {
    return undefined;
  }
}

/**
 * Pure: zero-based line of `generatorVersion` in package_config.json, for the
 * card's link. Undefined when the file yields no version to point at.
 */
export function findDartVersionLine(packageConfigJson: string): number | undefined {
  if (parseDartVersion(packageConfigJson) === undefined) return undefined;
  const i = packageConfigJson.split(/\r?\n/).findIndex((l) => /"generatorVersion"\s*:/.test(l));
  return i < 0 ? undefined : i;
}

/** Pure: Flutter version from `.dart_tool/version` (first non-empty line). */
export function parseFlutterVersion(versionFile: string): string | undefined {
  const first = versionFile.split(/\r?\n/).map((l) => l.trim()).find((l) => l.length > 0);
  return first && /^\d+\.\d+\.\d+/.test(first) ? first : undefined;
}

/** Pure: zero-based line holding the version parseFlutterVersion returns. */
export function findFlutterVersionLine(versionFile: string): number | undefined {
  if (parseFlutterVersion(versionFile) === undefined) return undefined;
  return versionFile.split(/\r?\n/).findIndex((l) => l.trim().length > 0);
}

/**
 * Pure: a package's locked version and the zero-based line it is written on.
 * One scan serves both the shown value and its link, so they cannot disagree.
 */
export function findLockedVersion(lock: string, pkg: string): { version: string; line: number } | undefined {
  let inBlock = false;
  const lines = lock.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (/^ {2}[\w-]+:\s*$/.test(line)) {
      inBlock = line.trim() === `${pkg}:`;
      continue;
    }
    if (/^\S/.test(line)) inBlock = false;
    if (!inBlock) continue;
    const m = line.match(/^ {4}version:\s*["']?([^"'\s#]+)["']?/);
    if (m) return { version: m[1], line: i };
  }
  return undefined;
}

/** Pure: a package's locked version from pubspec.lock content. */
export function parseLockedVersion(lock: string, pkg: string): string | undefined {
  return findLockedVersion(lock, pkg)?.version;
}

/** Pure: pubspec has top-level `resolution: workspace`. */
export function isWorkspaceMember(pubspec: string): boolean {
  return /^resolution:\s*["']?workspace["']?\s*(?:#.*)?$/m.test(pubspec.replace(/\r/g, ''));
}

/** Pure: pubspec declares a top-level `workspace:` list (workspace root). */
function isWorkspaceRoot(pubspec: string): boolean {
  return /^workspace:\s*(?:#.*)?$/m.test(pubspec.replace(/\r/g, ''));
}

/** Pure: zero-based line of the saropa_lints key under dependencies: or dev_dependencies:. */
export function findSaropaDependencyLine(pubspec: string): number | undefined {
  let inDeps = false;
  const lines = pubspec.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i];
    // Any unindented line starts a new top-level section.
    if (/^\S/.test(raw)) {
      inDeps = /^(dev_)?dependencies:\s*(?:#.*)?$/.test(raw);
      continue;
    }
    if (inDeps && /^ {2}saropa_lints:/.test(raw)) return i;
  }
  return undefined;
}

/** Pure: saropa_lints is a key under dependencies: or dev_dependencies:. */
export function pubspecDeclaresSaropaLints(pubspec: string): boolean {
  return findSaropaDependencyLine(pubspec) !== undefined;
}

/**
 * Pure: version under the live top-level `plugins:` -> `saropa_lints:` entry.
 * Handles the nested form (`version: "x"`) and the shorthand (`saropa_lints: x`).
 */
export function parsePluginVersion(analysisOptions: string): string | undefined {
  return readConfiguredPluginVersion(analysisOptions)?.raw;
}

/** Nearest ancestor directory whose pubspec declares a workspace. */
function findWorkspaceRoot(start: string): string | undefined {
  let dir = path.dirname(start);
  for (;;) {
    const text = readText(path.join(dir, 'pubspec.yaml'));
    if (text !== undefined && isWorkspaceRoot(text)) return dir;
    const parent = path.dirname(dir);
    if (parent === dir) return undefined;
    dir = parent;
  }
}

/** Directory holding pubspec.lock and .dart_tool: the workspace root for a pub workspace member. */
export function resolveDataRoot(root: string): string {
  const pubspec = readText(path.join(root, 'pubspec.yaml'));
  const member = pubspec !== undefined && isWorkspaceMember(pubspec);
  return (member ? findWorkspaceRoot(root) : undefined) ?? root;
}

/**
 * Pure: lowest Dart version pubspec.yaml's `environment: sdk:` admits
 * (`^3.8.0` -> 3.8.0, `>=2.17.0 <4.0.0` -> 2.17.0). Undefined when absent or
 * not a range semver can read.
 */
export function parseMinDartVersion(pubspec: string): string | undefined {
  // The shared parser keeps single quotes and trailing comments; strip both.
  const sdk = parseEnvironmentConstraints(pubspec.replace(/\r/g, '')).sdk?.replace(/#.*$/, '').replace(/['"]/g, '').trim();
  if (!sdk) return undefined;
  const range = semver.validRange(sdk, { includePrerelease: true });
  // Unreadable range: report nothing rather than guess a floor.
  if (range === null) return undefined;
  const min = semver.minVersion(range);
  // `>=2.17.0-0` floors at a prerelease; the release itself is the meaningful floor.
  return min ? `${min.major}.${min.minor}.${min.patch}` : undefined;
}

/**
 * True unless the project's own pubspec provably has no Flutter SDK dependency.
 * Same rule as the SDK guard's evidence reader (`usesFlutterSdk`): a missing or
 * unreadable pubspec counts as Flutter, so only an affirmative pure-Dart pubspec
 * discards `.dart_tool/version`.
 */
function isFlutterProject(root: string): boolean {
  const text = readText(path.join(root, 'pubspec.yaml'));
  if (text === undefined) return true;
  try {
    return usesFlutterSdk(parseDepSpecs(text));
  } catch {
    // Unparseable pubspec: keep the Flutter default rather than drop real evidence.
    return true;
  }
}

/**
 * SDK rows of the facts. With an FVM pin the pinned SDK is the source and
 * `.dart_tool/` is only compared against it: `.dart_tool/` records whichever
 * SDK last ran `pub get`, which was the cause of the pinned-Flutter bug.
 * Without a pin, the previous `.dart_tool/` reading is kept.
 */
async function readSdkFacts(
  facts: ProjectFacts,
  root: string,
  dataRoot: string,
  findFlutterRoot?: () => Promise<string | null>,
): Promise<void> {
  const pkgConfig = readText(path.join(dataRoot, '.dart_tool', 'package_config.json'));
  const flutterFile = readText(path.join(dataRoot, '.dart_tool', 'version'));
  const pin = findFvmPin(root);
  if (pin) {
    if (pin.dartVersion) facts.dartVersion = pin.dartVersion;
    if (pin.flutterVersion) facts.flutterVersion = pin.flutterVersion;
    const mismatch = comparePinWithResolution(pin, pkgConfig, flutterFile);
    facts.fvm = {
      ...(pin.pinned ? { pinned: pin.pinned } : {}),
      installed: pin.sdkDir !== undefined,
      ...(mismatch ? { mismatch } : {}),
    };
  } else {
    if (pkgConfig !== undefined) facts.dartVersion = parseDartVersion(pkgConfig);
    // `.dart_tool/version` is written by the Flutter tool, so in a pure Dart project it
    // only exists because someone ran `flutter pub get` there. It must not make a
    // Dart project look like a Flutter one (wrong version row, meta pin lookup).
    if (flutterFile !== undefined && isFlutterProject(root)) {
      facts.flutterVersion = parseFlutterVersion(flutterFile);
    }
  }
  if (!facts.flutterVersion) return;
  // Pinned SDK not installed: the default lookup would ask the PATH Flutter and
  // show another SDK's meta pin as this project's. Report none instead.
  if (pin && !pin.sdkDir && !findFlutterRoot) return;
  // The meta pin comes from the pinned SDK too, when one is installed.
  const flutterRoot = findFlutterRoot ?? (pin?.sdkDir ? async () => pin.sdkDir ?? null : undefined);
  const pins = flutterRoot
    ? await deriveSdkPinsOrNull(dataRoot, flutterRoot)
    : await deriveSdkPinsOrNull(dataRoot);
  facts.flutterMetaPin = pins?.get('meta');
}

export async function readProjectFacts(
  root: string,
  findFlutterRoot?: () => Promise<string | null>,
): Promise<ProjectFacts> {
  const pubspec = readText(path.join(root, 'pubspec.yaml'));
  const member = pubspec !== undefined && isWorkspaceMember(pubspec);
  const workspaceRoot = member ? findWorkspaceRoot(root) : undefined;
  // Pub workspaces keep lock and .dart_tool at the workspace root.
  const dataRoot = workspaceRoot ?? root;

  const facts: ProjectFacts = {
    locked: {},
    inPubspec: pubspec !== undefined && pubspecDeclaresSaropaLints(pubspec),
    pluginBlockDisabled: false,
  };
  if (workspaceRoot) facts.workspaceRoot = workspaceRoot;

  await readSdkFacts(facts, root, dataRoot, findFlutterRoot);
  // Item 3 of the pinned-Flutter bug: a release must also run on the lowest
  // Dart the pubspec admits, not only on the SDK that happens to be installed.
  const minDart = pubspec !== undefined ? parseMinDartVersion(pubspec) : undefined;
  if (minDart) facts.minDartVersion = minDart;

  const lock = readText(path.join(dataRoot, 'pubspec.lock'));
  if (lock !== undefined) {
    const saropa = readInstalledVersion(lock);
    if (saropa) facts.locked.saropaLints = saropa;
    const analyzer = parseLockedVersion(lock, 'analyzer');
    if (analyzer) facts.locked.analyzer = analyzer;
    const meta = parseLockedVersion(lock, 'meta');
    if (meta) facts.locked.meta = meta;
  }

  const options = readText(path.join(root, 'analysis_options.yaml'));
  if (options !== undefined) {
    facts.pluginVersion = parsePluginVersion(options);
    try {
      facts.pluginBlockDisabled = getPluginsIntegrationState(root) === 'disabled';
    } catch {
      /* unreadable: leave false */
    }
  }
  return facts;
}
