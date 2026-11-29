/**
 * Where each fact on the version-compatibility card is written: file and line.
 * The line finders live next to the parsers they mirror (projectFacts,
 * analysisOptionsVersion), so a link can never point at a different line from
 * the one the shown value was read from. No `vscode` here.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';
import { findPluginEntry } from '../analysisOptionsVersion';
import {
  findDartVersionLine,
  findFlutterVersionLine,
  findLockedVersion,
  findSaropaDependencyLine,
  resolveDataRoot,
} from './projectFacts';
import { findFvmPin } from './fvmPin';

/** The card rows that can carry links. */
export type FactRow = 'dart' | 'flutter' | 'lockedSaropa' | 'lockedAnalyzer' | 'plugin' | 'route';

/**
 * What the linked line is, so the card can say so. `location` needs no
 * explanation (the line holds exactly the row's value); every other kind is
 * labeled because the file is generated, only constrains the value, or does
 * not set it at all.
 */
export type SourceKind =
  | 'location'
  | 'dartToolchain'
  | 'flutterToolchain'
  | 'constraint'
  | 'pluginNoVersion'
  | 'pluginNoEntry'
  | 'pluginNoBlock'
  /** The FVM pin file: the SDK versions were read from the SDK it pins. */
  | 'fvmPin';

export interface FactSource {
  /** Key the webview sends back; the host maps it to the path, never the reverse. */
  id: string;
  row: FactRow;
  kind: SourceKind;
  /** Absolute path, used only on the host side. */
  file: string;
  /** Zero-based line index. */
  line: number;
  /** `relative/path:line` (one-based) as shown on the card. */
  display: string;
}

/** Missing or unreadable file reads as undefined, which yields no link. */
function readText(file: string): string | undefined {
  try {
    return fs.readFileSync(file, 'utf8');
  } catch {
    return undefined;
  }
}

/**
 * Pure: line of `sdk:` or `flutter:` under the top-level `environment:` block.
 * Scoped to that block because `flutter:` and `sdk:` also occur under
 * `dependencies:` and at top level, where they are not version constraints.
 */
export function findEnvironmentLine(pubspec: string, key: 'sdk' | 'flutter'): number | undefined {
  const lines = pubspec.split(/\r?\n/);
  const wanted = new RegExp(`^\\s+${key}\\s*:\\s*[^\\s#]`);
  let inEnv = false;
  let childIndent: number | undefined;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    // Blank and comment lines neither end the block nor set the child indent.
    if (line.trim() === '' || /^\s*#/.test(line)) continue;
    if (/^\S/.test(line)) {
      inEnv = /^environment\s*:\s*(#.*)?$/.test(line);
      childIndent = undefined;
      continue;
    }
    if (!inEnv) continue;
    const indent = line.length - line.trimStart().length;
    childIndent ??= indent;
    if (indent === childIndent && wanted.test(line)) return i;
  }
  return undefined;
}

/** The line to open for the plugin row, and how much of the setting exists there. */
export interface PluginLocation {
  kind: 'location' | 'pluginNoVersion' | 'pluginNoEntry' | 'pluginNoBlock';
  line: number;
}

/**
 * Pure: the plugin version line; failing that the nearest enclosing thing the
 * user would edit to add one (entry, then `plugins:` header, then file top).
 * A commented-out block is not a live block, so it falls through to the top.
 */
export function findPluginLocation(analysisOptions: string): PluginLocation {
  const lines = analysisOptions.split(/\r?\n/);
  const entry = findPluginEntry(lines);
  if (entry) {
    return entry.valueLine >= 0
      ? { kind: 'location', line: entry.valueLine }
      : { kind: 'pluginNoVersion', line: entry.entry };
  }
  const header = lines.findIndex((l) => /^plugins\s*:\s*(#.*)?$/.test(l));
  return header >= 0 ? { kind: 'pluginNoEntry', line: header } : { kind: 'pluginNoBlock', line: 0 };
}

type Add = (id: string, row: FactRow, kind: SourceKind, file: string, line: number | undefined) => void;

/**
 * SDK rows: the record the value is read from, plus the pubspec constraint.
 * With an FVM pin the values come from the pinned SDK (see readProjectFacts),
 * so the rows link to the pin file instead of `.dart_tool/`; linking the
 * generated record there would cite the very file the value was not read from.
 */
function addSdkSources(add: Add, root: string, dataRoot: string, pubspecFile: string, pubspec: string | undefined): void {
  const pin = findFvmPin(root);
  if (pin) {
    if (pin.pinFile) {
      add('dart.fvm', 'dart', 'fvmPin', pin.pinFile, pin.pinLine);
      add('flutter.fvm', 'flutter', 'fvmPin', pin.pinFile, pin.pinLine);
    }
  } else {
    const config = path.join(dataRoot, '.dart_tool', 'package_config.json');
    const configText = readText(config);
    if (configText !== undefined) {
      add('dart.toolchain', 'dart', 'dartToolchain', config, findDartVersionLine(configText));
    }
    const versionFile = path.join(dataRoot, '.dart_tool', 'version');
    const versionText = readText(versionFile);
    if (versionText !== undefined) {
      add('flutter.toolchain', 'flutter', 'flutterToolchain', versionFile, findFlutterVersionLine(versionText));
    }
  }
  if (pubspec === undefined) return;
  add('dart.constraint', 'dart', 'constraint', pubspecFile, findEnvironmentLine(pubspec, 'sdk'));
  add('flutter.constraint', 'flutter', 'constraint', pubspecFile, findEnvironmentLine(pubspec, 'flutter'));
}

/** Locked-version rows: the `version:` line of each package block in pubspec.lock. */
function addLockSources(add: Add, dataRoot: string): void {
  const lockFile = path.join(dataRoot, 'pubspec.lock');
  const lock = readText(lockFile);
  if (lock === undefined) return;
  add('lockedSaropa.lock', 'lockedSaropa', 'location', lockFile, findLockedVersion(lock, 'saropa_lints')?.line);
  add('lockedAnalyzer.lock', 'lockedAnalyzer', 'location', lockFile, findLockedVersion(lock, 'analyzer')?.line);
}

/**
 * Plugin row, and the install-route row: the route is decided by which of the
 * pubspec dependency and the live plugin entry exist, so it links to each one
 * that is actually present.
 */
function addPluginAndRouteSources(add: Add, root: string, pubspecFile: string, pubspec: string | undefined): void {
  if (pubspec !== undefined) {
    add('route.dependency', 'route', 'location', pubspecFile, findSaropaDependencyLine(pubspec));
  }
  const optionsFile = path.join(root, 'analysis_options.yaml');
  const options = readText(optionsFile);
  if (options === undefined) return;
  const plugin = findPluginLocation(options);
  add('plugin.options', 'plugin', plugin.kind, optionsFile, plugin.line);
  add('route.plugin', 'route', 'location', optionsFile, findPluginEntry(options.split(/\r?\n/))?.entry);
}

/** Every link the card can offer for `root`; absent files and lines are omitted. */
export function locateFactSources(root: string): FactSource[] {
  // Same split as readProjectFacts: pub workspaces keep lock and .dart_tool at the workspace root.
  const dataRoot = resolveDataRoot(root);
  const pubspecFile = path.join(root, 'pubspec.yaml');
  const pubspec = readText(pubspecFile);
  const sources: FactSource[] = [];
  const add: Add = (id, row, kind, file, line) => {
    if (line === undefined) return;
    const rel = path.relative(root, file).replace(/\\/g, '/');
    sources.push({ id, row, kind, file, line, display: `${rel}:${line + 1}` });
  };
  addSdkSources(add, root, dataRoot, pubspecFile, pubspec);
  addLockSources(add, dataRoot);
  addPluginAndRouteSources(add, root, pubspecFile, pubspec);
  return sources;
}
