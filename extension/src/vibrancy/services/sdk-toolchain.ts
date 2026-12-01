/**
 * SDK toolchain resolution for the Vibrancy CLI wrapper (`flutter-cli.ts`).
 *
 * Why this exists: the wrapper used to spawn bare `dart` / `flutter` from the
 * extension host's PATH. In a project pinned to an older SDK (FVM), the PATH
 * SDK is a different, newer one; `dart pub outdated` / `dart pub deps` then
 * re-resolve the project and rewrite `pubspec.lock` and
 * `.dart_tool/package_config.json` against the wrong SDK. This module picks
 * the workspace's SDK (reusing the LSP launcher's resolver so there is ONE
 * resolution order) and decides whether a read-only pub command is safe.
 */

import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import { execFile } from 'node:child_process';
import * as semver from 'semver';
import {
    resolveDartExecutable, resolveFlutterExecutable, DartSdkSettings, ResolvedDart,
} from '../../debug/lspResolution';
import { l10n } from '../../i18n/runtime';
import { parsePubspecYaml, parsePubspecLock } from './pubspec-parser';
import { recordGuardOutcome, fvmInstallCommand, type ProjectVersionSource } from './pub-guard-record';
import { parseDepSpecs, DepSpec, usesFlutterSdk } from './pub-dep-specs';

/** Loads `vscode` lazily so the pure helpers stay importable outside an extension host. */
function tryVscode(): typeof import('vscode') | undefined {
    try {
        // eslint-disable-next-line @typescript-eslint/no-require-imports
        return require('vscode') as typeof import('vscode');
    } catch {
        // Not running inside an extension host (plain mocha): no settings, no UI.
        return undefined;
    }
}

/**
 * The workspace folder containing [cwd], or undefined. Used as the scope for
 * `dart.*` settings (multi-root workspaces can pin different SDKs per folder)
 * and as the base for relative SDK paths.
 */
export function workspaceFolderOf(cwd: string): string | undefined {
    const vscode = tryVscode();
    try {
        return vscode?.workspace.getWorkspaceFolder(vscode.Uri.file(cwd))?.uri.fsPath;
    } catch {
        // Mock/partial vscode without Uri or getWorkspaceFolder: treat as no folder.
        return undefined;
    }
}

/** Reads Dart-Code's `dart.sdkPath` / `dart.flutterSdkPath`, scoped to [cwd]'s workspace folder. */
export function readDartSdkSettings(cwd?: string): DartSdkSettings {
    const vscode = tryVscode();
    if (!vscode) { return {}; }
    try {
        // Scope to the folder so a multi-root workspace reads that folder's override.
        const scope = cwd ? vscode.Uri.file(cwd) : undefined;
        const cfg = vscode.workspace.getConfiguration('dart', scope);
        return {
            dartSdkPath: cfg.get<string>('sdkPath') ?? undefined,
            flutterSdkPath: cfg.get<string>('flutterSdkPath') ?? undefined,
        };
    } catch {
        // Settings API unavailable/throwing: behave as "nothing configured" (FVM / PATH).
        return {};
    }
}

/**
 * Directory against which relative SDK settings and the `.fvm` pin resolve.
 * Walks up from [cwd] to the containing workspace folder looking for
 * `.fvm/flutter_sdk` (a pubspec in a sub-package of a monorepo is pinned by the
 * FVM dir at the repo root, not next to it). Falls back to the workspace folder
 * (where users write relative `dart.sdkPath`), then [cwd].
 */
export function findSdkBase(
    cwd: string,
    workspaceFolder: string | undefined,
    exists: (p: string) => boolean = fs.existsSync,
): string {
    let dir = cwd;
    for (;;) {
        if (exists(path.join(dir, '.fvm', 'flutter_sdk'))) { return dir; }
        const parent = path.dirname(dir);
        // Stop at the workspace folder (do not climb out of the user's project)
        // or at the filesystem root (dirname fixed point).
        if (dir === workspaceFolder || parent === dir) { break; }
        dir = parent;
    }
    return workspaceFolder ?? cwd;
}

/**
 * Quotes a command for `shell: true` spawning. Node joins command and args with
 * spaces under a shell, so an absolute SDK path containing a space (e.g.
 * `C:\Program Files\...`) would be split without quoting.
 */
export function shellSafeCommand(command: string, useShell: boolean): string {
    return useShell && command.includes(' ') && !command.startsWith('"')
        ? `"${command}"` : command;
}

/** Extracts `3.8.1` from `Dart SDK version: 3.8.1 (stable) ...`; undefined if absent. */
export function parseDartVersion(text: string): string | undefined {
    const m = /Dart SDK version:\s*(\d+\.\d+\.\d+(?:-[0-9A-Za-z.\-]+)?)/.exec(text);
    return m ? m[1] : undefined;
}

/** Reads a UTF-8 file; injectable for tests. */
type ReadFile = (p: string) => string;
const realRead: ReadFile = (p) => fs.readFileSync(p, 'utf8');

/**
 * Raw `.dart_tool/version` text. Undefined when absent/unreadable.
 *
 * Bug fix (units): this file is written by the FLUTTER tool, not by pub, and
 * holds the Flutter FRAMEWORK version (flutter_tools `_updateVersionAndPackageConfig`
 * writes `FlutterVersion.frameworkVersion`; pub never writes it). Comparing it
 * to a Dart SDK version (Flutter 3.32.8 vs Dart 3.8.1) refused every Flutter
 * project. Callers must treat it as a Flutter version: see [readProjectEvidence].
 */
export function readProjectSdkVersion(projectRoot: string, readFile: ReadFile = realRead): string | undefined {
    try {
        const v = readFile(path.join(projectRoot, '.dart_tool', 'version')).trim();
        return v || undefined;
    } catch {
        // No .dart_tool/version: project never resolved (or file unreadable).
        return undefined;
    }
}

/**
 * Dart SDK version pub recorded as `generatorVersion` in
 * `.dart_tool/package_config.json`. This is the value pub itself compares on
 * every command ("The Dart SDK was updated since last package resolution"), so
 * it is the exact Dart-version evidence for any project kind. Undefined when the
 * config is missing, malformed or has no such field.
 */
export function readGeneratorVersion(lockRoot: string, readFile: ReadFile = realRead): string | undefined {
    try {
        const cfg = JSON.parse(readFile(path.join(lockRoot, '.dart_tool', 'package_config.json'))) as { generatorVersion?: unknown };
        // Only a non-empty string is evidence; anything else is "unknown", never a match.
        return typeof cfg.generatorVersion === 'string' && cfg.generatorVersion.trim()
            ? cfg.generatorVersion.trim() : undefined;
    } catch {
        // Missing or malformed config: no generator evidence.
        return undefined;
    }
}

/**
 * Everything known about the SDK that last resolved a project, each value in its
 * OWN units so it is only ever compared with a like value.
 */
export interface ProjectSdkEvidence {
    /** Flutter framework version from `.dart_tool/version` (Flutter projects only). */
    readonly flutterVersion?: string;
    /** Dart SDK version from package_config.json `generatorVersion`. */
    readonly dartVersion?: string;
    /** `sdks: dart:` constraint from pubspec.lock (Dart units). */
    readonly lockConstraint?: string;
}

/**
 * Reads [ProjectSdkEvidence] for the project at [cwd] whose lock lives at
 * [lockRoot]. `.dart_tool/version` is used only for Flutter projects (pubspec
 * depends on `sdk: flutter`): in a pure Dart project it can only exist because
 * someone ran `flutter pub get` there, and a Flutter version says nothing useful
 * about a standalone Dart SDK. An unreadable pubspec counts as Flutter, matching
 * `planPubGet`'s default.
 */
export function readProjectEvidence(cwd: string, lockRoot: string, readFile: ReadFile = realRead): ProjectSdkEvidence {
    let flutter = true;
    try {
        flutter = usesFlutterSdk(parseDepSpecs(readFile(path.join(cwd, 'pubspec.yaml'))));
    } catch {
        // Unreadable pubspec: keep the Flutter default (same as planPubGet).
    }
    return {
        flutterVersion: flutter ? readProjectSdkVersion(lockRoot, readFile) : undefined,
        dartVersion: readGeneratorVersion(lockRoot, readFile),
        lockConstraint: readLockDartConstraint(lockRoot, readFile),
    };
}

/** Versions of a candidate/selected SDK, each in its own units; undefined = unknown. */
export interface ToolVersions {
    readonly dart?: string;
    readonly flutter?: string;
}

/** Which project/tool pair to compare, in matching units, and where the project side came from. */
export interface SdkComparison {
    readonly units: 'flutter' | 'dart';
    readonly projectVersion?: string;
    readonly toolVersion?: string;
    readonly source: ProjectVersionSource;
}

/**
 * Picks a like-for-like comparison so a Flutter version is never compared with
 * a Dart version. Order: Flutter version vs the SDK's Flutter version (when both
 * are known; equal Flutter implies equal bundled Dart), else pub's
 * `generatorVersion` vs the SDK's Dart version, else the lock constraint (or
 * nothing) against the Dart version.
 */
export function selectComparison(e: ProjectSdkEvidence, tool: ToolVersions): SdkComparison {
    if (e.flutterVersion && tool.flutter) {
        return { units: 'flutter', projectVersion: e.flutterVersion, toolVersion: tool.flutter, source: 'dartToolVersion' };
    }
    if (e.dartVersion) {
        return { units: 'dart', projectVersion: e.dartVersion, toolVersion: tool.dart, source: 'generatorVersion' };
    }
    return { units: 'dart', toolVersion: tool.dart, source: e.lockConstraint ? 'lockConstraint' : 'none' };
}

/**
 * The project's version evidence to SHOW when no SDK was compared (e.g. the
 * freshness check refused first): the most specific value available.
 */
function primaryEvidence(e: ProjectSdkEvidence): Pick<SdkComparison, 'projectVersion' | 'source'> {
    if (e.flutterVersion) { return { projectVersion: e.flutterVersion, source: 'dartToolVersion' }; }
    if (e.dartVersion) { return { projectVersion: e.dartVersion, source: 'generatorVersion' }; }
    return { source: e.lockConstraint ? 'lockConstraint' : 'none' };
}

/**
 * [checkSdkCompatibility] over a like-for-like [selectComparison]. A Flutter
 * mismatch gets its own reason key so the message says "Flutter x" rather than
 * mislabeling a Flutter version as "Dart x".
 */
export function checkProjectSdk(
    e: ProjectSdkEvidence,
    tool: ToolVersions,
    source: ResolvedDart['source'],
): SdkGuardResult {
    const c = selectComparison(e, tool);
    const r = checkSdkCompatibility(c.projectVersion, e.lockConstraint, c.toolVersion, source);
    return c.units === 'flutter' && r.reasonKey === 'pubGuard.sdkMismatch'
        ? { ...r, reasonKey: 'pubGuard.flutterSdkMismatch' } : r;
}

/**
 * True when the project's SDK evidence is provably BELOW [floor]. Why: callers
 * that hold a minimum SDK (e.g. the LSP's Dart floor) must compare in the same
 * units as the evidence: a Flutter project's `.dart_tool/version` is a FLUTTER
 * version and a pure-Dart project's only Dart evidence is `generatorVersion`.
 * Reuses [selectComparison] so this check and the pub guard pick the same units.
 * No evidence (or an unparseable version) is false: "unknown" is never "too old".
 */
export function isProjectSdkBelow(e: ProjectSdkEvidence, floor: Required<ToolVersions>): boolean {
    const c = selectComparison(e, floor);
    // The lock constraint alone is not a version, so only real versions can be below a floor.
    if (!c.projectVersion || !c.toolVersion || c.source === 'lockConstraint') { return false; }
    // coerce tolerates suffixes such as `3.33.0-0.2.pre`; unparseable input yields null => unknown.
    const project = semver.coerce(c.projectVersion);
    const min = semver.coerce(c.toolVersion);
    return project !== null && min !== null && semver.lt(project, min);
}

/**
 * Flutter SDK root that contains [command], or undefined. Recognizes
 * `<root>/bin/flutter[.bat]` and Flutter's bundled Dart
 * `<root>/bin/cache/dart-sdk/bin/dart[.exe]`; a standalone Dart SDK or a bare
 * PATH name has no Flutter root.
 */
export function flutterRootOf(command: string): string | undefined {
    // A bare name came from PATH: there is no directory to inspect.
    if (!path.isAbsolute(command)) { return undefined; }
    const bin = path.dirname(command);
    if (/^flutter(\.bat)?$/i.test(path.basename(command))) { return path.dirname(bin); }
    const sdk = path.dirname(bin);
    const cache = path.dirname(sdk);
    const rootBin = path.dirname(cache);
    // Only the exact bundled layout counts; anything else is a standalone Dart SDK.
    if (path.basename(sdk) === 'dart-sdk' && path.basename(cache) === 'cache' && path.basename(rootBin) === 'bin') {
        return path.dirname(rootBin);
    }
    return undefined;
}

/**
 * Flutter framework version of the SDK at [root]. Newer Flutter keeps it only in
 * `bin/cache/flutter.version.json` (`frameworkVersion`; the root `version` file
 * no longer exists, e.g. Flutter 3.50.1); older SDKs have the root `version`
 * file. Undefined when neither is readable.
 */
export function readFlutterVersion(root: string, readFile: ReadFile = realRead, join: (...p: string[]) => string = path.join): string | undefined {
    try {
        const json = JSON.parse(readFile(join(root, 'bin', 'cache', 'flutter.version.json'))) as { frameworkVersion?: unknown };
        if (typeof json.frameworkVersion === 'string' && json.frameworkVersion.trim()) { return json.frameworkVersion.trim(); }
    } catch {
        // No/malformed JSON (older SDK, or never run): fall through to the legacy file.
    }
    try {
        return readFile(join(root, 'version')).trim() || undefined;
    } catch {
        return undefined;
    }
}

/**
 * Dart and Flutter versions of a resolved executable. The Dart version comes
 * from the SDK's `version` file, probing `dart --version` only for a dart
 * executable without one (a bare `flutter` cannot report Dart without spawning).
 */
export async function readToolVersions(
    exe: ResolvedDart,
    io: Pick<GuardIo, 'readFile' | 'probe'>,
): Promise<ToolVersions> {
    const root = flutterRootOf(exe.command);
    const flutter = root ? readFlutterVersion(root, io.readFile) : undefined;
    if (/^flutter(\.bat)?$/i.test(path.basename(exe.command))) {
        // <root>/bin/flutter -> the bundled Dart's version file.
        let dart: string | undefined;
        try {
            dart = root ? io.readFile(path.join(root, 'bin', 'cache', 'dart-sdk', 'version')).trim() || undefined : undefined;
        } catch {
            // Version unreadable: treated as unknown by the compatibility check.
        }
        return { dart, flutter };
    }
    const dart = readSdkVersionFromExecutable(exe.command, io.readFile) ?? await io.probe(exe.command, exe.useShell);
    return { dart, flutter };
}

/**
 * Dart SDK constraint pub recorded in `pubspec.lock` (`sdks:` -> `dart: "..."`).
 * Fallback evidence when `.dart_tool/version` is missing. Undefined if absent.
 */
export function readLockDartConstraint(projectRoot: string, readFile: ReadFile = realRead): string | undefined {
    try {
        const text = readFile(path.join(projectRoot, 'pubspec.lock'));
        const m = /^sdks:\s*\r?\n(?:[ \t]+.*\r?\n)*?[ \t]+dart:\s*["']?([^"'\r\n]+)["']?/m.exec(text);
        return m ? m[1].trim() : undefined;
    } catch {
        // No/unreadable lockfile: no constraint to enforce.
        return undefined;
    }
}

/**
 * Evaluates [version] against a pub constraint (SDK constraint from
 * pubspec.lock, or a dependency constraint from pubspec.yaml) using `semver`.
 *
 * Why semver and `includePrerelease`: pub's caret/range syntax is semver's
 * (`^0.0.3` -> `<0.0.4`, `^0.2.1` -> `<0.3.0`, `>=2.17.0-0 <4.0.0`), and
 * `includePrerelease` gives pub's ordering where a prerelease sorts BEFORE its
 * release (`3.8.0-dev` does not satisfy `>=3.8.0`; `4.0.0-dev` does not
 * satisfy `<4.0.0`).
 *
 * Returns UNDEFINED for empty/malformed/unsupported input (including `||`,
 * which pub does not support): the caller must treat that as "unknown", never
 * as a pass, because silently passing a constraint we cannot read is how the
 * wrong SDK got through before.
 */
export function satisfiesDartConstraint(version: string, constraint: string): boolean | undefined {
    const text = constraint.replace(/["']/g, '').trim();
    if (!text || text.includes('||')) { return undefined; }
    const v = semver.valid(version.trim());
    if (!v) { return undefined; }
    if (text === 'any') { return true; }
    // pub excludes the prereleases of an exclusive upper bound (`<4.0.0` does not
    // admit `4.0.0-dev`); semver only does that for caret/tilde, so rewrite
    // plain `<X.Y.Z` bounds to `<X.Y.Z-0` (the lowest prerelease) first.
    const pubText = text.replace(/(^|\s)<(\d+\.\d+\.\d+)(?![-+\d.])/g, '$1<$2-0');
    const range = semver.validRange(pubText, { includePrerelease: true });
    // validRange returns null for text semver cannot parse.
    if (!range) { return undefined; }
    return semver.satisfies(v, range, { includePrerelease: true });
}

/**
 * Version of a Dart SDK located by an absolute `<sdk>/bin/dart` path, read from
 * the `version` file at the SDK root. The two-levels-up step assumes the
 * standard SDK layout (`<root>/bin/dart[.exe]`); any other layout simply has no
 * `version` file there and yields undefined (then the caller probes instead).
 */
export function readSdkVersionFromExecutable(dartExe: string, readFile: ReadFile = realRead): string | undefined {
    // A bare name came from a PATH lookup: there is no directory to read.
    if (!path.isAbsolute(dartExe)) { return undefined; }
    try {
        const v = readFile(path.join(path.dirname(path.dirname(dartExe)), 'version')).trim();
        return v || undefined;
    } catch {
        return undefined;
    }
}

/** Outcome of the pre-flight check for a pub command that could rewrite the lockfile. */
export interface SdkGuardResult {
    readonly safe: boolean;
    /** l10n key of the skip reason; set only when `safe` is false. */
    readonly reasonKey?: string;
    readonly reasonParams?: Record<string, string>;
    /**
     * Set when the selected SDK did not fit the project but a matching installed
     * SDK was found: callers must run with THIS SDK instead of the selected one.
     */
    readonly sdk?: MatchedSdk;
}

/**
 * Pure SDK decision. Evidence order: the version pub last resolved with
 * (`.dart_tool/version`), else the `sdks: dart:` constraint in pubspec.lock.
 * A bare-PATH `dart` whose version cannot be learned is refused: it is the
 * exact configuration that caused the bug, and "unknown" must not mean "safe".
 * A configured/FVM SDK with unreadable version is allowed (the user chose it).
 */
export function checkSdkCompatibility(
    projectSdkVersion: string | undefined,
    lockConstraint: string | undefined,
    toolSdkVersion: string | undefined,
    source: ResolvedDart['source'],
): SdkGuardResult {
    if (!toolSdkVersion) {
        return source === 'path'
            ? { safe: false, reasonKey: 'pubGuard.unknownPathSdk' }
            : { safe: true };
    }
    if (projectSdkVersion) {
        return projectSdkVersion === toolSdkVersion
            ? { safe: true }
            : {
                safe: false, reasonKey: 'pubGuard.sdkMismatch',
                reasonParams: { project: projectSdkVersion, tool: toolSdkVersion },
            };
    }
    // No .dart_tool/version: fall back to what the lockfile says the SDK must satisfy.
    const verdict = lockConstraint ? satisfiesDartConstraint(toolSdkVersion, lockConstraint) : undefined;
    if (verdict === false) {
        return {
            safe: false, reasonKey: 'pubGuard.lockSdkConstraint',
            reasonParams: { constraint: lockConstraint ?? '', tool: toolSdkVersion },
        };
    }
    // Missing/unparseable constraint (verdict undefined) = the project's SDK is
    // unknown. Same rule as an unknown tool version: a bare PATH SDK is the
    // configuration that caused the bug, so it is refused; a configured/FVM SDK
    // was chosen by the user and is allowed.
    if (verdict === undefined && source === 'path') {
        return { safe: false, reasonKey: 'pubGuard.unknownPathSdk' };
    }
    return { safe: true };
}

/** Filesystem/process access for the guard; injectable for tests. */
export interface GuardIo {
    readonly readFile: ReadFile;
    readonly mtimeMs: (p: string) => number | undefined;
    readonly probe: (command: string, useShell: boolean) => Promise<string | undefined>;
}

/** Package names listed in a package_config.json; undefined when unreadable/malformed. */
function configPackageNames(text: string): Set<string> | undefined {
    try {
        const pkgs = (JSON.parse(text) as { packages?: Array<{ name?: unknown }> }).packages;
        if (!Array.isArray(pkgs)) { return undefined; }
        return new Set(pkgs.map((p) => p?.name).filter((n): n is string => typeof n === 'string'));
    } catch {
        // Malformed JSON: caller treats it as "config does not list the locked packages".
        return undefined;
    }
}

/**
 * First directory at or above [projectRoot] that holds a `pubspec.lock`.
 * Why: `resolution: workspace` members have no lock or `.dart_tool` of their
 * own; pub keeps both at the workspace root, so judging a member by its own
 * folder would refuse it forever with a misleading "lock missing". [stopAt]
 * (the VS Code workspace folder) bounds the climb. Falls back to
 * [projectRoot] when no lock exists anywhere, which then reports the missing
 * lock honestly.
 */
export function findLockRoot(
    projectRoot: string,
    stopAt: string | undefined,
    mtimeMs: (p: string) => number | undefined,
): string {
    let dir = projectRoot;
    for (;;) {
        if (mtimeMs(path.join(dir, 'pubspec.lock')) !== undefined) { return dir; }
        const parent = path.dirname(dir);
        // Do not climb out of the workspace folder, or past the filesystem root.
        if (dir === stopAt || parent === dir) { break; }
        dir = parent;
    }
    return projectRoot;
}

/**
 * Decides whether pub WOULD re-resolve (and so rewrite pubspec.lock) for the
 * project at [projectRoot], mirroring pub's own `Entrypoint.isResolutionUpToDate`
 * (dart-lang/pub, lib/src/entrypoint.dart) rather than a stricter mtime rule.
 * [lockRoot] is where pubspec.lock / .dart_tool live (differs from
 * [projectRoot] for workspace members; see [findLockRoot]).
 *
 *  1. `.dart_tool/package_config.json` missing -> pub resolves (no existing
 *     resolution). `pubspec.lock` missing -> pub resolves.
 *  2. Fast path: pubspec.lock STRICTLY newer than pubspec.yaml,
 *     pubspec_overrides.yaml AND every path dependency's pubspec.yaml (member
 *     and workspace root), and package_config.json not older than the lock
 *     -> up to date, nothing else is checked.
 *  3. Otherwise pub does CONTENT checks and, if they pass, only touches
 *     mtimes (git-checkout skew lands here and is NOT a re-resolve). We
 *     approximate those checks:
 *       - a path dependency whose pubspec is newer than the lock -> refuse
 *         (pub re-reads it and may re-resolve; not worth emulating);
 *       - lock out of date vs pubspecs: every declared dependency (deps,
 *         dev_deps, dependency_overrides, pubspec_overrides.yaml) must be in
 *         the lock AND its locked version must satisfy the declared
 *         constraint (pub's `isLockFileUpToDate`). Anything we cannot evaluate
 *         (git, unparseable constraint, inline maps) counts as "pub may
 *         re-resolve";
 *       - config older than lock: every locked package must be listed in
 *         package_config.json.
 *  The SDK-change trigger of pub's check (generatorVersion / Flutter root) is
 *  covered separately by [checkSdkCompatibility].
 */
export function checkFreshness(
    projectRoot: string,
    io: Pick<GuardIo, 'mtimeMs' | 'readFile'>,
    lockRoot: string = projectRoot,
): SdkGuardResult {
    const lockPath = path.join(lockRoot, 'pubspec.lock');
    const cfgPath = path.join(lockRoot, '.dart_tool', 'package_config.json');
    // No pubspec.yaml in the member folder: nothing pub could resolve here.
    if (io.mtimeMs(path.join(projectRoot, 'pubspec.yaml')) === undefined) { return { safe: true }; }
    const lock = io.mtimeMs(lockPath);
    if (lock === undefined) { return { safe: false, reasonKey: 'pubGuard.staleLock' }; }
    const cfg = io.mtimeMs(cfgPath);
    if (cfg === undefined) { return { safe: false, reasonKey: 'pubGuard.staleConfig' }; }

    // Both the member's and (for workspaces) the root's pubspecs feed the resolution.
    const roots = lockRoot === projectRoot ? [projectRoot] : [projectRoot, lockRoot];
    let newest = -Infinity;
    let newestPathDep: string | undefined;
    const specs: DepSpec[] = [];
    try {
        for (const root of roots) {
            for (const file of ['pubspec.yaml', 'pubspec_overrides.yaml']) {
                const full = path.join(root, file);
                const m = io.mtimeMs(full);
                if (m === undefined) { continue; }
                newest = Math.max(newest, m);
                const parsed = parseDepSpecs(io.readFile(full));
                specs.push(...parsed);
                // pub also compares each path dependency's own pubspec.yaml to the lock.
                for (const s of parsed.filter((d) => d.kind === 'path' && d.path)) {
                    const pm = io.mtimeMs(path.resolve(root, s.path ?? '', 'pubspec.yaml'));
                    if (pm !== undefined && pm > lock) { newestPathDep = s.name; }
                    if (pm !== undefined) { newest = Math.max(newest, pm); }
                }
            }
        }
    } catch {
        // Cannot read the files pub would read: cannot prove pub stays read-only.
        return { safe: false, reasonKey: 'pubGuard.staleLock' };
    }
    const lockNewer = lock > newest;
    const configCurrent = cfg >= lock;
    // pub's fast path: nothing further is inspected.
    if (lockNewer && configCurrent) { return { safe: true }; }
    if (newestPathDep) {
        return { safe: false, reasonKey: 'pubGuard.pathDepNewer', reasonParams: { name: newestPathDep } };
    }

    try {
        if (!lockNewer) {
            const verdict = checkLockedConstraints(specs, io.readFile(lockPath));
            if (!verdict.safe) { return verdict; }
        }
        if (!configCurrent) {
            const inConfig = configPackageNames(io.readFile(cfgPath));
            const locked = parsePubspecLock(io.readFile(lockPath), []).map((p) => p.name);
            if (!inConfig || locked.some((n) => !inConfig.has(n))) {
                return { safe: false, reasonKey: 'pubGuard.staleConfig' };
            }
        }
    } catch {
        // Cannot read the files pub would read: cannot prove pub stays read-only.
        return { safe: false, reasonKey: 'pubGuard.staleLock' };
    }
    // Content is consistent: pub would only touch timestamps (git-checkout skew).
    return { safe: true };
}

/**
 * pub's `isLockFileUpToDate` approximation: every declared dependency is
 * locked and the locked version satisfies the declared constraint. A
 * constraint edit (`^1.0.0` -> `^2.0.0`) makes pub re-resolve even though the
 * package NAMES are unchanged, which is why names alone are not enough.
 */
function checkLockedConstraints(specs: readonly DepSpec[], lockText: string): SdkGuardResult {
    const locked = new Map(parsePubspecLock(lockText, []).map((p) => [p.name, p.version]));
    for (const s of specs) {
        const version = locked.get(s.name);
        if (version === undefined) { return { safe: false, reasonKey: 'pubGuard.depsNotLocked' }; }
        // sdk deps are pinned by the SDK and path deps are covered by the mtime check.
        if (s.kind === 'sdk' || s.kind === 'path') { continue; }
        // git / inline-map / unrecognized forms cannot be evaluated here.
        if (s.kind !== 'hosted') { return { safe: false, reasonKey: 'pubGuard.constraintUnverifiable' }; }
        // Hosted with no declared constraint accepts any version.
        if (!s.constraint) { continue; }
        const ok = satisfiesDartConstraint(version, s.constraint);
        if (ok === undefined) { return { safe: false, reasonKey: 'pubGuard.constraintUnverifiable' }; }
        if (!ok) {
            return {
                safe: false, reasonKey: 'pubGuard.constraintNotSatisfied',
                reasonParams: { name: s.name, version, constraint: s.constraint },
            };
        }
    }
    return { safe: true };
}

/**
 * How long a successful `dart --version` probe stays valid. Also the accepted
 * staleness bound for a change we cannot observe: an FVM `flutter_sdk` symlink
 * retargeted outside the watched files, or an SDK upgraded in place, is picked
 * up at the latest when this TTL expires (a 5-minute window of at most one
 * wrong probe is acceptable; the SDK `version` file read has no such window).
 */
const PROBE_TTL_MS = 5 * 60 * 1000;

/** Runs `<command> --version`; resolves its text, or undefined on error/timeout. */
export type VersionRunner = (command: string, useShell: boolean) => Promise<string | undefined>;

const defaultVersionRunner: VersionRunner = (command, useShell) => new Promise((resolve) => {
    execFile(
        shellSafeCommand(command, useShell), ['--version'],
        { encoding: 'utf-8', timeout: 15_000, shell: useShell },
        (err, stdout, stderr) => resolve(err ? undefined : parseDartVersion(`${stdout || ''}${stderr || ''}`)),
    );
});

/** Probe cache keyed by command + PATH, holding the in-flight promise so concurrent calls share one spawn. */
const probeCache = new Map<string, { at: number; promise: Promise<string | undefined> }>();

/**
 * Forgets every cached `dart --version` probe. Called when the SDK selection
 * can have changed (dart.* settings, FVM pin files) so a stale version never
 * validates a different SDK.
 */
export function resetProbeCache(): void {
    probeCache.clear();
}

/**
 * Asks `dart` for its version. Concurrent callers share one in-flight spawn;
 * successes are cached for [PROBE_TTL_MS] keyed by command+PATH; failures
 * (undefined) are evicted immediately so a transient timeout is retried
 * instead of poisoning the session as "unknown".
 */
export function probeDartVersion(
    command: string,
    useShell: boolean,
    run: VersionRunner = defaultVersionRunner,
    now: () => number = Date.now,
): Promise<string | undefined> {
    const key = `${command}\u0000${process.env.PATH ?? ''}`;
    const hit = probeCache.get(key);
    if (hit && now() - hit.at < PROBE_TTL_MS) { return hit.promise; }
    const promise = run(command, useShell);
    const entry = { at: now(), promise };
    probeCache.set(key, entry);
    void promise.then((v) => {
        // Only evict our own entry; a newer probe may have replaced it.
        if (v === undefined && probeCache.get(key) === entry) { probeCache.delete(key); }
    });
    return promise;
}

/** True when a configuration change can alter which SDK is selected. */
export function affectsSdkSelection(affects: (section: string) => boolean): boolean {
    return affects('dart.sdkPath') || affects('dart.flutterSdkPath');
}

/**
 * Wires cache invalidation to the things that change the selected SDK: the
 * `dart.sdkPath` / `dart.flutterSdkPath` settings and the FVM pin files
 * (`.fvmrc`, `.fvm/fvm_config.json`, `.fvm/flutter_sdk`). Without it a probe
 * result cached for the old SDK would validate the new one for up to the TTL.
 * Returns disposables the caller must push to `context.subscriptions`.
 */
export function registerSdkCacheInvalidation(): Array<{ dispose(): unknown }> {
    const vscode = tryVscode();
    // Outside an extension host there is nothing to listen to.
    if (!vscode) { return []; }
    const disposables: Array<{ dispose(): unknown }> = [];
    disposables.push(vscode.workspace.onDidChangeConfiguration((e) => {
        if (affectsSdkSelection((s) => e.affectsConfiguration(s))) { resetProbeCache(); }
    }));
    for (const glob of ['**/.fvmrc', '**/.fvm/fvm_config.json', '**/.fvm/flutter_sdk', '**/.fvm/flutter_sdk/version']) {
        const w = vscode.workspace.createFileSystemWatcher(glob);
        // Any create/change/delete of a pin file can re-point the SDK.
        disposables.push(w, w.onDidChange(resetProbeCache), w.onDidCreate(resetProbeCache), w.onDidDelete(resetProbeCache));
    }
    return disposables;
}

const realIo: GuardIo = {
    readFile: realRead,
    mtimeMs: (p) => {
        try { return fs.statSync(p).mtimeMs; } catch { return undefined; }
    },
    probe: (c, s) => probeDartVersion(c, s),
};

/** Optional collaborators for [guardPubCommand]; all default to the real thing. */
export interface GuardOptions {
    readonly io?: GuardIo;
    readonly now?: () => number;
    /** VS Code workspace folder; bounds the climb to a workspace-root lock. */
    readonly stopAt?: string;
    /**
     * False for callers outside Vibrancy (the rule-count `dart run`): their
     * skips must not overwrite the Vibrancy skip shown in the status bar.
     */
    readonly record?: boolean;
    /**
     * Searches installed SDKs for one matching the project. Opt-in (not
     * defaulted) so unit tests never scan the developer's real disk.
     */
    readonly findSdk?: SdkFinder;
}

/**
 * Pre-flight for read-only pub commands. Refuses (safe=false) when pub would
 * mutate pubspec.lock: it would re-resolve per [checkFreshness], or the
 * resolved SDK differs from / does not satisfy the one that resolved the
 * project. Every outcome is recorded (per project folder) for "Explain Last
 * Vibrancy Skip" and the status-bar item.
 */
export async function guardPubCommand(
    cwd: string,
    dart: ResolvedDart,
    options: GuardOptions = {},
): Promise<SdkGuardResult> {
    const io = options.io ?? realIo;
    const now = options.now ?? Date.now;
    // Workspace members keep lock + .dart_tool at the workspace root.
    const lockRoot = findLockRoot(cwd, options.stopAt, io.mtimeMs);
    // Flutter vs Dart units are kept apart (see readProjectEvidence / selectComparison).
    const evidence = readProjectEvidence(cwd, lockRoot, io.readFile);
    // What is recorded for the explain dialog; refined once an SDK is compared.
    let shown: Pick<SdkComparison, 'projectVersion' | 'source' | 'toolVersion'> = primaryEvidence(evidence);
    // The SDK the outcome is recorded against: the matched one when the search succeeds.
    let effective = dart;
    let result = checkFreshness(cwd, io, lockRoot);
    // Skip the (possibly spawning) SDK probe when freshness already refused.
    if (result.safe) {
        // Prefer the SDK's own version files; probe only when they are not available.
        const tool = await readToolVersions(dart, io);
        shown = selectComparison(evidence, tool);
        result = checkProjectSdk(evidence, tool, dart.source);
        // The selected SDK does not fit: look for an installed one that does (flutter
        // on PATH, FVM cache) instead of just refusing. Only SDK-version refusals
        // qualify; a stale lock is not fixed by a different SDK.
        if (!result.safe && isSdkReason(result.reasonKey) && options.findSdk) {
            const matched = options.findSdk(evidence);
            if (matched) {
                effective = matched.dart;
                // Record the pair the match was made on (may be Flutter units).
                shown = selectComparison(evidence, { dart: matched.version, flutter: matched.flutterVersion });
                result = { safe: true, sdk: matched };
            }
        }
    }
    // Only Vibrancy's own runs feed "Explain Last Vibrancy Skip".
    if (options.record !== false) recordGuardOutcome(result.safe, {
        at: now(), cwd, sdkCommand: effective.command, sdkSource: effective.source,
        projectVersion: shown.projectVersion,
        projectVersionSource: shown.source,
        lockConstraint: evidence.lockConstraint, toolVersion: shown.toolVersion,
        reasonKey: result.reasonKey ?? '', reasonParams: result.reasonParams,
    });
    return result;
}

/** Localized, human-readable skip reason for a refused guard result. */
export function describeGuard(g: SdkGuardResult): string {
    return g.reasonKey ? l10n(g.reasonKey, g.reasonParams) : '';
}

/** Resolves `dart` for [cwd] from the workspace settings / FVM pin / PATH. */
export function resolveDartForProject(cwd: string): ResolvedDart {
    const base = findSdkBase(cwd, workspaceFolderOf(cwd));
    return resolveDartExecutable(base, readDartSdkSettings(cwd));
}

/** Resolves `flutter` for [cwd] from the workspace settings / FVM pin / PATH. */
export function resolveFlutterForProject(cwd: string): ResolvedDart {
    const base = findSdkBase(cwd, workspaceFolderOf(cwd));
    return resolveFlutterExecutable(base, readDartSdkSettings(cwd));
}

/** Reason keys that mean "the selected SDK is the wrong one" (as opposed to a stale lock). */
function isSdkReason(key: string | undefined): boolean {
    // flutterSdkMismatch is the same rule in Flutter units, so it also triggers the search.
    return key === 'pubGuard.sdkMismatch' || key === 'pubGuard.flutterSdkMismatch'
        || key === 'pubGuard.lockSdkConstraint' || key === 'pubGuard.unknownPathSdk';
}

/** An installed Flutter SDK that matches the project (Flutter version, else bundled Dart). */
export interface MatchedSdk {
    readonly flutterRoot: string;
    readonly dart: ResolvedDart;
    readonly flutter: ResolvedDart;
    /** The bundled Dart SDK's version. */
    readonly version: string;
    /** The SDK's Flutter framework version, when readable. */
    readonly flutterVersion?: string;
}

/**
 * Absolute directories listed in a PATH value. Why the filters: Windows PATH
 * entries may be quoted (`"C:\x y\bin"`), and a relative entry (`.`, `bin`)
 * depends on the shell's current directory, so an SDK "found" through one has
 * no stable location and must never be written to settings as a relative path.
 */
export function absolutePathDirs(pathEnv: string | undefined, platform: NodeJS.Platform): string[] {
    const win = platform === 'win32';
    const p = win ? path.win32 : path;
    return (pathEnv ?? '').split(win ? ';' : ':')
        .map((d) => d.trim().replace(/^"(.*)"$/, '$1'))
        .filter((d) => d !== '' && p.isAbsolute(d));
}

/**
 * True when an executable named [name] is on PATH. Cheap existence checks only
 * (no spawn); on Windows the usual launcher extensions are tried, since FVM
 * installs as `fvm.bat` under the pub cache and as `fvm.exe` via package managers.
 */
export function isOnPath(
    name: string,
    env: Pick<SdkSearchEnv, 'pathEnv' | 'platform' | 'exists'>,
): boolean {
    const win = env.platform === 'win32';
    const p = win ? path.win32 : path;
    const names = win ? ['.exe', '.bat', '.cmd'].map((ext) => name + ext) : [name];
    return absolutePathDirs(env.pathEnv, env.platform).some((dir) => names.some((n) => env.exists(p.join(dir, n))));
}

/** Filesystem/environment access for the SDK search; injectable so it is unit-testable. */
export interface SdkSearchEnv {
    readonly home: string | undefined;
    readonly pathEnv: string | undefined;
    readonly platform: NodeJS.Platform;
    readonly readFile: ReadFile;
    readonly exists: (p: string) => boolean;
    /** Full paths of the sub-directories of [dir]; empty when it does not exist. */
    readonly listDirs: (dir: string) => string[];
    /**
     * Environment variables that relocate or default the FVM cache. Optional so
     * callers that predate them keep compiling; absent means "not set".
     * `fvmCachePath` = FVM_CACHE_PATH, `fvmHome` = FVM_HOME, `localAppData` =
     * LOCALAPPDATA (Windows' default FVM location).
     */
    readonly fvmCachePath?: string;
    readonly fvmHome?: string;
    readonly localAppData?: string;
}

/** Finds an SDK matching the project evidence, or undefined. */
export type SdkFinder = (evidence: ProjectSdkEvidence) => MatchedSdk | undefined;

/**
 * Whether an installed SDK with versions [tool] counts as the project's SDK,
 * judged on the same like-for-like pair as the guard ([selectComparison]).
 *
 * Deliberately an EXACT string comparison, with prereleases NOT loosened
 * (3.9.0-dev is not treated as 3.9.0). pub compares the running SDK's version
 * with `generatorVersion` verbatim, and the Flutter tool does the same with
 * `.dart_tool/version`; if this search accepted 3.9.0 for a project resolved
 * with 3.9.0-dev, the tool would still see a different SDK and re-resolve,
 * rewriting pubspec.lock, which is the exact outcome the guard exists to
 * prevent. SemVer `+build` metadata is likewise left alone. With only a lock
 * constraint the semver range check applies (pub's own rule).
 */
function sdkVersionMatches(e: ProjectSdkEvidence, tool: ToolVersions): boolean {
    const c = selectComparison(e, tool);
    // An unknown candidate version is never a match.
    if (!c.toolVersion) { return false; }
    if (c.projectVersion) { return c.toolVersion === c.projectVersion; }
    return satisfiesDartConstraint(c.toolVersion, e.lockConstraint ?? '') === true;
}

/**
 * Searches installed Flutter SDKs for one matching the project (see
 * [sdkVersionMatches]: Flutter version for Flutter projects, else the bundled
 * Dart). Candidates, in order: the `flutter` found on PATH (labeled
 * `flutterPath`), then every FVM cache entry (labeled `fvm`) under
 * FVM_CACHE_PATH, FVM_HOME, the Windows default %LOCALAPPDATA%/fvm and the
 * home-directory defaults. Versions come from the SDK's version files; no
 * process is ever spawned, so the search is cheap and side-effect free. Nothing
 * is persisted or configured: the caller uses the match for this run only.
 */
export function findMatchingSdk(
    evidence: ProjectSdkEvidence,
    env: SdkSearchEnv,
): MatchedSdk | undefined {
    // No evidence about the project's SDK means nothing can be called a match.
    if (!evidence.flutterVersion && !evidence.dartVersion && !evidence.lockConstraint) { return undefined; }
    const win = env.platform === 'win32';
    // Join with the TARGET platform's rules so a Windows-style layout is built
    // correctly (and testable) whatever OS the extension host runs on.
    const p = win ? path.win32 : path;
    const flutterName = win ? 'flutter.bat' : 'flutter';
    // root -> how it was found; first discovery wins so a PATH hit keeps its own label.
    const roots = new Map<string, 'flutterPath' | 'fvm'>();
    // A flutter on PATH lives at <root>/bin/flutter. Relative/quoted entries are
    // normalized away so a matched root is always absolute (it may be written to settings).
    for (const dir of absolutePathDirs(env.pathEnv, env.platform)) {
        if (env.exists(p.join(dir, flutterName)) && !roots.has(p.dirname(dir))) {
            roots.set(p.dirname(dir), 'flutterPath');
        }
    }
    // FVM keeps each installed version in its own directory under a `versions` dir.
    // Env overrides first: they are the user's explicit statement of where FVM lives.
    const caches: string[] = [];
    if (env.fvmCachePath) { caches.push(p.join(env.fvmCachePath, 'versions')); }
    if (env.fvmHome) { caches.push(p.join(env.fvmHome, 'versions')); }
    // FVM's default on Windows is under %LOCALAPPDATA%, not the profile folder.
    if (env.localAppData) { caches.push(p.join(env.localAppData, 'fvm', 'versions')); }
    if (env.home) {
        caches.push(p.join(env.home, 'fvm', 'versions'), p.join(env.home, '.fvm', 'versions'));
    }
    for (const cache of caches) {
        for (const dir of env.listDirs(cache)) {
            if (!roots.has(dir)) { roots.set(dir, 'fvm'); }
        }
    }
    for (const [root, source] of roots) {
        const dartSdk = p.join(root, 'bin', 'cache', 'dart-sdk');
        let version: string;
        try {
            version = env.readFile(p.join(dartSdk, 'version')).trim();
        } catch {
            // Not a Flutter SDK root (or Dart not yet downloaded): not a candidate.
            continue;
        }
        const flutterVersion = readFlutterVersion(root, env.readFile, p.join);
        if (!version || !sdkVersionMatches(evidence, { dart: version, flutter: flutterVersion })) { continue; }
        return {
            flutterRoot: root, version, flutterVersion,
            // The source records how the SDK was FOUND, not a user setting: a PATH hit is
            // 'flutterPath' (never mislabeled as an FVM pin). The label is only shown in
            // the recorded outcome.
            dart: { command: p.join(dartSdk, 'bin', win ? 'dart.exe' : 'dart'), useShell: false, source },
            // flutter.bat needs a shell on Windows even by absolute path.
            flutter: { command: p.join(root, 'bin', flutterName), useShell: win, source },
        };
    }
    return undefined;
}

/** [findMatchingSdk] against the real disk and environment. */
export const findMatchingSdkReal: SdkFinder = (evidence) => findMatchingSdk(
    evidence, {
        home: os.homedir(), pathEnv: process.env.PATH, platform: process.platform,
        fvmCachePath: process.env.FVM_CACHE_PATH, fvmHome: process.env.FVM_HOME,
        localAppData: process.env.LOCALAPPDATA,
        readFile: realRead, exists: fs.existsSync,
        listDirs: (dir) => {
            try {
                return fs.readdirSync(dir, { withFileTypes: true })
                    .filter((e) => e.isDirectory() || e.isSymbolicLink())
                    .map((e) => path.join(dir, e.name));
            } catch {
                // Cache dir absent/unreadable: simply no candidates from it.
                return [];
            }
        },
    });

/** What the Explain dialog may offer for `pub get`. */
export type PubGetChoice =
    | {
        readonly kind: 'run'; readonly exe: ResolvedDart;
        /**
         * Set only when [exe] came from the installed-SDK search because the selected
         * SDK did not fit: the dialog may then offer to persist that SDK.
         */
        readonly matched?: MatchedSdk;
    }
    | {
        readonly kind: 'settings'; readonly settingKey: string;
        /**
         * Flutter version FVM could install, set only when [fvmInstallOffer]
         * allows it (Flutter project, fvm on PATH, exact Flutter version known).
         */
        readonly fvmInstallVersion?: string;
    };

/**
 * Decides whether `pub get` may run with [exe] for [tool]. Running is offered
 * only with an SDK compatible with the project (the selected one, else a
 * matched installed one); an incompatible SDK with no match yields the settings
 * action so the dialog never offers to rewrite the lock with the wrong SDK.
 * With no project evidence a mismatch cannot be proven (fresh project), so the
 * selected SDK runs as before.
 */
export async function choosePubGetSdk(
    tool: 'dart' | 'flutter',
    exe: ResolvedDart,
    evidence: ProjectSdkEvidence,
    io: Pick<GuardIo, 'readFile' | 'probe'>,
    findSdk: SdkFinder,
): Promise<PubGetChoice> {
    if (!evidence.flutterVersion && !evidence.dartVersion && !evidence.lockConstraint) { return { kind: 'run', exe }; }
    // Same like-for-like comparison as the guard, so the two never disagree.
    if (checkProjectSdk(evidence, await readToolVersions(exe, io), exe.source).safe) {
        return { kind: 'run', exe };
    }
    const matched = findSdk(evidence);
    if (matched) { return { kind: 'run', exe: tool === 'dart' ? matched.dart : matched.flutter, matched }; }
    return { kind: 'settings', settingKey: tool === 'dart' ? 'dart.sdkPath' : 'dart.flutterSdkPath' };
}

/** Project SDK evidence ([readProjectEvidence]) for [cwd], read at its lock root. */
export function readSdkEvidence(
    cwd: string,
    stopAt: string | undefined,
    io: Pick<GuardIo, 'readFile' | 'mtimeMs'> = realIo,
): ProjectSdkEvidence {
    const lockRoot = findLockRoot(cwd, stopAt, io.mtimeMs);
    return readProjectEvidence(cwd, lockRoot, io.readFile);
}

/**
 * Shape of a Flutter release version (`3.32.8`, `3.33.0-0.2.pre`). Strict on
 * purpose: the value is typed into a terminal, so anything outside digits, dots,
 * letters and one hyphenated suffix is refused rather than escaped.
 */
const FLUTTER_VERSION_RE = /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.]+)?$/;

/**
 * The Flutter version to offer `fvm install` for, or undefined. FVM installs
 * FLUTTER versions, so it is offered only when (1) the project is a Flutter
 * project, (2) `fvm` is on PATH, and (3) the project's exact Flutter version is
 * known (`.dart_tool/version`, read for Flutter projects only) and well formed.
 * A Dart project, or one known only by a Dart version / lock constraint, has no
 * Flutter version FVM could install.
 */
export function fvmInstallOffer(
    tool: 'dart' | 'flutter',
    evidence: ProjectSdkEvidence,
    fvmOnPath: boolean,
): string | undefined {
    if (tool !== 'flutter' || !fvmOnPath) { return undefined; }
    const v = evidence.flutterVersion?.trim();
    return v && FLUTTER_VERSION_RE.test(v) && semver.valid(v) ? v : undefined;
}

/** Whether `fvm` is on the real PATH (existence checks only, no spawn). */
export function isFvmOnPathReal(): boolean {
    return isOnPath('fvm', { pathEnv: process.env.PATH, platform: process.platform, exists: fs.existsSync });
}

/** Real-disk, probe-backed IO for [choosePubGetSdk]. */
export const realPubGetIo: Pick<GuardIo, 'readFile' | 'probe'> = { readFile: realRead, probe: realIo.probe };

/** A workspace-folder setting to write: Dart-Code key (under `dart.`) and the SDK root value. */
export interface SdkSettingWrite {
    /** Full setting id, e.g. `dart.flutterSdkPath` (shown in the confirmation). */
    readonly settingId: string;
    /** Key inside the `dart` configuration section. */
    readonly key: 'sdkPath' | 'flutterSdkPath';
    readonly value: string;
}

/**
 * Which setting and value pin [matched] for a [tool] project. Why two shapes:
 * Dart-Code expects `dart.flutterSdkPath` to be the Flutter SDK ROOT and
 * `dart.sdkPath` the Dart SDK root (the `dart-sdk` folder bundled in Flutter),
 * so a Flutter project gets the former and a pure-Dart project the latter.
 */
export function sdkSettingFor(tool: 'dart' | 'flutter', matched: MatchedSdk): SdkSettingWrite {
    return tool === 'flutter'
        ? { settingId: 'dart.flutterSdkPath', key: 'flutterSdkPath', value: matched.flutterRoot }
        : {
            settingId: 'dart.sdkPath', key: 'sdkPath',
            value: path.join(matched.flutterRoot, 'bin', 'cache', 'dart-sdk'),
        };
}

/** Collaborators for [useMatchedSdk]; every side effect is injected so the flow is unit-testable. */
export interface UseSdkDeps {
    /** One modal confirmation naming every setting that will be written; true = proceed. */
    readonly confirm: (writes: readonly SdkSettingWrite[]) => Promise<boolean>;
    /**
     * True when the EFFECTIVE `dart.sdkPath` for the project folder is non-empty
     * (folder, workspace or user level). Dart-Code prefers it over
     * `dart.flutterSdkPath`, so it must be pinned too or the selected dart never changes.
     */
    readonly isDartSdkPathSet: () => boolean;
    /**
     * Current workspace-FOLDER-level value of the setting (undefined = not set at
     * folder level). Captured before each write so a later failure can put it back.
     */
    readonly readSetting: (key: SdkSettingWrite['key']) => string | undefined;
    /**
     * Writes the workspace-FOLDER-scoped setting; rejects on failure. An undefined
     * value clears the folder-level entry (used to restore a previously unset one).
     */
    readonly writeSetting: (key: SdkSettingWrite['key'], value: string | undefined) => Promise<void>;
    readonly resetCache: () => void;
    /** Triggers the Vibrancy rescan so the skip is re-evaluated with the new SDK. */
    readonly rescan: () => PromiseLike<unknown> | void;
    /** Visible outcome (no silent async). */
    readonly notify: (level: 'info' | 'warning', message: string) => void;
}

/**
 * Every setting that must change to make [matched] the selected SDK. A pure-Dart
 * project only needs `dart.sdkPath`. A Flutter project needs `dart.flutterSdkPath`
 * and, when `dart.sdkPath` is also set, that too: Dart-Code prefers `dart.sdkPath`,
 * so writing only the Flutter setting would leave the old dart selected.
 */
export function settingsToWrite(
    tool: 'dart' | 'flutter', matched: MatchedSdk, dartSdkPathSet: boolean,
): SdkSettingWrite[] {
    const primary = sdkSettingFor(tool, matched);
    return tool === 'flutter' && dartSdkPathSet ? [primary, sdkSettingFor('dart', matched)] : [primary];
}

/**
 * The single confirmation text for [writes]: names both settings and both paths
 * when two are written, so the user consents to everything that changes.
 */
export function useSdkConfirmMessage(writes: readonly SdkSettingWrite[]): string {
    if (writes.length === 2) {
        return l10n('pubGuard.useSdk.confirmBoth', {
            flutterSetting: writes[0].settingId, flutterPath: writes[0].value,
            dartSetting: writes[1].settingId, dartPath: writes[1].value,
        });
    }
    return l10n('pubGuard.useSdk.confirm', { setting: writes[0].settingId, path: writes[0].value });
}

/**
 * Undoes the already-applied [done] writes (newest first) after [failed] could
 * not be written, and returns the warning text. Why: the Flutter + Dart settings
 * are one logical change; keeping only the first would leave Dart-Code selecting
 * an inconsistent SDK pair. Nothing applied: the plain failure message. All
 * restored: says nothing was changed. A restore that itself fails is named with
 * the value it left behind so the user can fix it by hand.
 */
async function failureMessage(
    failed: SdkSettingWrite,
    error: string,
    done: ReadonlyArray<{ write: SdkSettingWrite; previous: string | undefined }>,
    deps: UseSdkDeps,
): Promise<string> {
    if (done.length === 0) {
        return l10n('pubGuard.useSdk.failed', { setting: failed.settingId, error });
    }
    const stuck: SdkSettingWrite[] = [];
    for (const d of [...done].reverse()) {
        try {
            await deps.writeSetting(d.write.key, d.previous);
        } catch {
            // Keep going: restoring the other settings is still worth doing.
            stuck.push(d.write);
        }
    }
    if (stuck.length === 0) {
        return l10n('pubGuard.useSdk.failedRolledBack', { setting: failed.settingId, error });
    }
    // Identifiers/paths only, so joining them is not a translatable-sentence concatenation.
    return l10n('pubGuard.useSdk.failedRestoreFailed', {
        setting: failed.settingId, error,
        changed: stuck.map((w) => `${w.settingId} = ${w.value}`).join(', '),
    });
}

/**
 * "Use this SDK for the workspace". Nothing is written unless [UseSdkDeps.confirm]
 * resolves true (one confirmation for all writes); cancel is a clean no-op. After
 * a successful write the probe cache is dropped (a cached `dart --version` for the
 * old SDK must not validate the new one) and a rescan is triggered; every
 * non-cancel outcome is announced.
 */
export async function useMatchedSdk(
    tool: 'dart' | 'flutter',
    matched: MatchedSdk,
    deps: UseSdkDeps,
): Promise<'applied' | 'cancelled' | 'failed'> {
    const writes = settingsToWrite(tool, matched, tool === 'flutter' && deps.isDartSdkPathSet());
    if (!(await deps.confirm(writes))) { return 'cancelled'; }
    // Identifiers only (not prose), so joining them is not a translatable-sentence concatenation.
    const ids = writes.map((w) => w.settingId).join(', ');
    // Writes that already succeeded, with the folder-level value each replaced, so a
    // later failure can undo them instead of leaving a half-applied pair of settings.
    const done: Array<{ write: SdkSettingWrite; previous: string | undefined }> = [];
    for (const w of writes) {
        try {
            // Captured BEFORE the write: afterwards the old value is gone and cannot be restored.
            const previous = deps.readSetting(w.key);
            await deps.writeSetting(w.key, w.value);
            done.push({ write: w, previous });
        } catch (e) {
            // A rejected write (read-only settings file, no folder) must be visible, not swallowed.
            const error = e instanceof Error ? e.message : String(e);
            deps.notify('warning', await failureMessage(w, error, done, deps));
            return 'failed';
        }
    }
    deps.resetCache();
    deps.notify('info', writes.length === 2
        ? l10n('pubGuard.useSdk.doneBoth', {
            flutterSetting: writes[0].settingId, flutterPath: writes[0].value,
            dartSetting: writes[1].settingId, dartPath: writes[1].value,
        })
        : l10n('pubGuard.useSdk.done', { setting: writes[0].settingId, path: writes[0].value }));
    try {
        await deps.rescan();
    } catch (e) {
        // Bug fix: a rejected rescan (command unavailable) escaped as an unhandled
        // command error after the setting was already written. The write stands;
        // the failed rescan is reported so the user knows to rescan by hand.
        deps.notify('warning', l10n('pubGuard.useSdk.rescanFailed', {
            setting: ids, error: e instanceof Error ? e.message : String(e),
        }));
    }
    return 'applied';
}

/**
 * True when Dart-Code's effective `dart.sdkPath` for [cwd]'s folder is non-empty.
 * Reads through the folder-scoped configuration, so a folder, workspace or user
 * value all count (the same precedence Dart-Code sees).
 */
export function isDartSdkPathConfigured(cwd: string): boolean {
    return !!readDartSdkSettings(cwd).dartSdkPath?.trim();
}

/**
 * The slice of the `vscode` API the settings writer uses. Declared structurally
 * so tests pass a recording fake; the real `vscode` module satisfies it.
 */
export interface FolderSettingsApi {
    readonly workspace: {
        getWorkspaceFolder(uri: unknown): { readonly uri: { readonly fsPath: string } } | undefined;
        getConfiguration(section: string, scope: unknown): {
            update(key: string, value: unknown, target: unknown): PromiseLike<void>;
            /** Per-level values; only the folder level matters for restoring. */
            inspect?(key: string): { workspaceFolderValue?: unknown } | undefined;
        };
    };
    readonly Uri: { file(p: string): unknown };
    readonly ConfigurationTarget: { readonly WorkspaceFolder: unknown };
}

/**
 * Real settings writer: updates `dart.<key>` at WORKSPACE-FOLDER scope for the
 * folder containing [cwd]. Folder scope (not user/workspace) so one project's
 * pinned SDK never leaks into another folder of a multi-root workspace, and so
 * it overrides a user- or workspace-level value for this folder only. The value
 * is always absolute (matched roots come from absolute PATH/FVM locations), so
 * Dart-Code never resolves it against a different base. [api] is injectable for tests.
 */
export async function writeFolderSdkSetting(
    cwd: string,
    setting: { readonly key: SdkSettingWrite['key']; readonly value: string | undefined },
    api: FolderSettingsApi | undefined = tryVscode() as unknown as FolderSettingsApi | undefined,
): Promise<void> {
    let folder: string | undefined;
    try {
        folder = api?.workspace.getWorkspaceFolder(api.Uri.file(cwd))?.uri.fsPath;
    } catch {
        // Partial API: treated like "no folder" below.
    }
    // Folder-scoped writes need an open folder to attach to; refuse rather than guess a scope.
    if (!api || !folder) { throw new Error(l10n('pubGuard.useSdk.noFolder')); }
    await api.workspace.getConfiguration('dart', api.Uri.file(folder))
        .update(setting.key, setting.value, api.ConfigurationTarget.WorkspaceFolder);
}

/**
 * The value `dart.<key>` has at WORKSPACE-FOLDER level for the folder containing
 * [cwd] (undefined = unset there). Folder level only, not the effective value:
 * [writeFolderSdkSetting] writes that level, so restoring must put back exactly it
 * (restoring an inherited user value would pin it into the folder). [api] is injectable.
 */
export function readFolderSdkSetting(
    cwd: string,
    key: SdkSettingWrite['key'],
    api: FolderSettingsApi | undefined = tryVscode() as unknown as FolderSettingsApi | undefined,
): string | undefined {
    try {
        const folder = api?.workspace.getWorkspaceFolder(api.Uri.file(cwd))?.uri.fsPath;
        if (!api || !folder) { return undefined; }
        const v = api.workspace.getConfiguration('dart', api.Uri.file(folder)).inspect?.(key)?.workspaceFolderValue;
        return typeof v === 'string' ? v : undefined;
    } catch {
        // Unreadable settings: treated as unset; the write itself reports real failures.
        return undefined;
    }
}

/** Collaborators for [installWithFvm]; every side effect is injected so the flow is unit-testable. */
export interface FvmInstallDeps {
    /** One modal confirmation showing the exact command; true = proceed. */
    readonly confirm: (command: string) => Promise<boolean>;
    /** Runs [command] in a VISIBLE terminal (never a hidden spawn). */
    readonly runInTerminal: (command: string) => void;
    /** Visible outcome (no silent async). */
    readonly notify: (message: string) => void;
}

/**
 * "Install the project's Flutter with FVM". Nothing runs unless the user confirms
 * the exact command. The install runs in a terminal the user can watch: it can
 * take minutes and its completion cannot be observed from here, so the follow-up
 * message tells the user to rescan / use the SDK once it finishes instead of
 * claiming success.
 */
export async function installWithFvm(version: string, deps: FvmInstallDeps): Promise<'started' | 'cancelled'> {
    const command = fvmInstallCommand(version);
    if (!(await deps.confirm(command))) { return 'cancelled'; }
    deps.runInTerminal(command);
    deps.notify(l10n('pubGuard.fvmInstall.started', { command }));
    return 'started';
}
