/**
 * Tests for the Vibrancy SDK toolchain resolver and the pub-command guard.
 * Regression: bare PATH `dart pub outdated/deps` rewrote pubspec.lock with the
 * wrong SDK in FVM-pinned projects.
 */

import * as assert from 'assert';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import {
    shellSafeCommand, parseDartVersion, readProjectSdkVersion,
    readSdkVersionFromExecutable, readLockDartConstraint, satisfiesDartConstraint,
    checkSdkCompatibility, checkFreshness, findSdkBase, findLockRoot, guardPubCommand,
    probeDartVersion, resetProbeCache, GuardIo, affectsSdkSelection,
    registerSdkCacheInvalidation, findMatchingSdk, choosePubGetSdk, SdkSearchEnv,
    sdkSettingFor, useMatchedSdk, UseSdkDeps, MatchedSdk, settingsToWrite, useSdkConfirmMessage, isProjectSdkBelow,
    readGeneratorVersion, readProjectEvidence, selectComparison, checkProjectSdk, flutterRootOf,
    readFlutterVersion, readToolVersions, absolutePathDirs, isOnPath, fvmInstallOffer, installWithFvm,
    FvmInstallDeps, writeFolderSdkSetting, readFolderSdkSetting, FolderSettingsApi,
} from '../../../vibrancy/services/sdk-toolchain';
import { VIBRANCY_SCAN_COMMAND } from '../../../vibrancy/services/pub-guard-record';
import { l10n } from '../../../i18n/runtime';
import { runDartPubOutdated } from '../../../vibrancy/services/flutter-cli';
import { resolveDartExecutable, resolveFlutterExecutable } from '../../../debug/lspResolution';

describe('sdk-toolchain', () => {
    const root = path.join(path.sep, 'proj');

    describe('resolution (shared resolver)', () => {
        it('prefers the FVM pin over PATH so the pinned SDK runs pub', () => {
            const fvmDart = path.join(root, '.fvm', 'flutter_sdk', 'bin', 'cache', 'dart-sdk', 'bin', 'dart');
            const r = resolveDartExecutable(root, {}, (p) => p === fvmDart, 'linux');
            assert.strictEqual(r.command, fvmDart);
            assert.strictEqual(r.source, 'fvm');
        });

        it('resolves flutter: setting, then FVM, then PATH', () => {
            const f = path.join(root, 'sdk', 'bin', 'flutter');
            assert.strictEqual(
                resolveFlutterExecutable(root, { flutterSdkPath: 'sdk' }, (p) => p === f, 'linux').command, f);
            const fvm = path.join(root, '.fvm', 'flutter_sdk', 'bin', 'flutter');
            assert.strictEqual(resolveFlutterExecutable(root, {}, (p) => p === fvm, 'linux').source, 'fvm');
            assert.strictEqual(resolveFlutterExecutable(root, {}, () => false, 'linux').source, 'path');
        });

        it('uses flutter.bat through a shell on Windows', () => {
            const r = resolveFlutterExecutable('C:\\p', { flutterSdkPath: 'C:\\sdk' }, () => true, 'win32');
            assert.ok(r.command.endsWith('flutter.bat'));
            assert.strictEqual(r.useShell, true);
        });
    });

    describe('findSdkBase', () => {
        it('walks up from a sub-package to the folder holding .fvm', () => {
            const pin = path.join(root, '.fvm', 'flutter_sdk');
            const sub = path.join(root, 'packages', 'a');
            assert.strictEqual(findSdkBase(sub, root, (p) => p === pin), root);
        });

        it('stops at the workspace folder and falls back to it', () => {
            const sub = path.join(root, 'packages', 'a');
            assert.strictEqual(findSdkBase(sub, root, () => false), root);
            assert.strictEqual(findSdkBase(sub, undefined, () => false), sub);
        });
    });

    describe('shellSafeCommand', () => {
        it('quotes only spaced commands under a shell', () => {
            assert.strictEqual(shellSafeCommand('C:\\a b\\dart.exe', true), '"C:\\a b\\dart.exe"');
            assert.strictEqual(shellSafeCommand('C:\\a b\\dart.exe', false), 'C:\\a b\\dart.exe');
            assert.strictEqual(shellSafeCommand('dart', true), 'dart');
        });
    });

    describe('version parsing', () => {
        it('parses `dart --version` output', () => {
            assert.strictEqual(parseDartVersion('Dart SDK version: 3.8.1 (stable) (Mon)'), '3.8.1');
            assert.strictEqual(parseDartVersion('garbage'), undefined);
        });

        it('reads project, SDK-root and lock versions', () => {
            assert.strictEqual(readProjectSdkVersion(root, () => '3.8.1\n'), '3.8.1');
            assert.strictEqual(readProjectSdkVersion(root, () => { throw new Error('x'); }), undefined);
            const exe = path.join(root, 'sdk', 'bin', 'dart');
            let read = '';
            assert.strictEqual(readSdkVersionFromExecutable(exe, (p) => { read = p; return '3.14.0'; }), '3.14.0');
            assert.strictEqual(read, path.join(root, 'sdk', 'version'));
            assert.strictEqual(readSdkVersionFromExecutable('dart', () => '1.0.0'), undefined);
        });

        it('reads the sdks.dart constraint from pubspec.lock (positive parse)', () => {
            const lock = 'packages:\n  a:\n    dependency: direct\nsdks:\n  dart: ">=3.8.0 <4.0.0"\n  flutter: ">=3.29.0"\n';
            assert.strictEqual(readLockDartConstraint(root, () => lock), '>=3.8.0 <4.0.0');
            assert.strictEqual(readLockDartConstraint(root, () => 'packages: {}\n'), undefined);
        });

        it('evaluates pub constraints', () => {
            assert.strictEqual(satisfiesDartConstraint('3.8.1', '>=3.8.0 <4.0.0'), true);
            assert.strictEqual(satisfiesDartConstraint('3.7.9', '>=3.8.0 <4.0.0'), false);
            assert.strictEqual(satisfiesDartConstraint('4.0.0', '>=3.8.0 <4.0.0'), false);
            assert.strictEqual(satisfiesDartConstraint('3.14.0', '>=3.13.0-0 <4.0.0'), true);
        });
    });

    describe('checkSdkCompatibility', () => {
        it('blocks a version mismatch', () => {
            const g = checkSdkCompatibility('3.8.1', undefined, '3.14.0', 'fvm');
            assert.strictEqual(g.safe, false);
            assert.strictEqual(g.reasonKey, 'pubGuard.sdkMismatch');
            assert.deepStrictEqual(g.reasonParams, { project: '3.8.1', tool: '3.14.0' });
        });

        it('allows equal versions', () => {
            assert.strictEqual(checkSdkCompatibility('3.8.1', undefined, '3.8.1', 'fvm').safe, true);
        });

        it('falls back to the lock constraint when .dart_tool/version is missing', () => {
            const bad = checkSdkCompatibility(undefined, '>=3.8.0 <4.0.0', '4.1.0', 'dart.sdkPath');
            assert.strictEqual(bad.reasonKey, 'pubGuard.lockSdkConstraint');
            assert.strictEqual(checkSdkCompatibility(undefined, '>=3.8.0 <4.0.0', '3.9.0', 'path').safe, true);
        });

        it('refuses an unknown PATH SDK but trusts an unknown configured SDK', () => {
            assert.strictEqual(checkSdkCompatibility('3.8.1', undefined, undefined, 'path').safe, false);
            assert.strictEqual(checkSdkCompatibility('3.8.1', undefined, undefined, 'fvm').safe, true);
        });
    });

    describe('checkFreshness (mirrors pub isResolutionUpToDate)', () => {
        const yamlText = 'name: x\ndependencies:\n  http: ^1.0.0\ndev_dependencies:\n  lints: ^4.0.0\n';
        const lockText = (names: string[]): string =>
            'packages:\n' + names.map((n) => `  ${n}:\n    dependency: direct\n    version: "${n === 'lints' ? '4.1.0' : '1.2.0'}"\n`).join('')
            + 'sdks:\n  dart: ">=3.8.0 <4.0.0"\n';
        const cfgText = (names: string[]): string => JSON.stringify({ packages: names.map((name) => ({ name })) });
        /** Builds an io from mtimes (yaml, lock, config) plus optional file contents. */
        const mk = (yaml?: number, lock?: number, cfg?: number, lockNames = ['http', 'lints'],
            cfgNames = ['http', 'lints'], yamlBody = yamlText) => ({
            mtimeMs: (p: string): number | undefined =>
                p.endsWith('pubspec.yaml') ? yaml : p.endsWith('pubspec.lock') ? lock
                    : p.endsWith('package_config.json') ? cfg : undefined,
            readFile: (p: string): string =>
                p.endsWith('pubspec.yaml') ? yamlBody : p.endsWith('pubspec.lock') ? lockText(lockNames)
                    : cfgText(cfgNames),
        });

        it('passes pub fast path: lock strictly newer than yaml, config not older', () => {
            assert.strictEqual(checkFreshness(root, mk(100, 200, 300)).safe, true);
            assert.strictEqual(checkFreshness(root, mk(100, 200, 200)).safe, true);
        });

        it('refuses when pubspec.lock is missing (pub resolves unconditionally)', () => {
            assert.strictEqual(checkFreshness(root, mk(100, undefined, 300)).reasonKey, 'pubGuard.staleLock');
        });

        it('refuses when package_config.json is missing (pub resolves unconditionally)', () => {
            assert.strictEqual(checkFreshness(root, mk(100, 200, undefined)).reasonKey, 'pubGuard.staleConfig');
        });

        it('does nothing without a pubspec.yaml', () => {
            assert.strictEqual(checkFreshness(root, mk(undefined, 200, 300)).safe, true);
        });

        it('git-checkout skew: yaml newer but every dependency locked -> safe (pub only touches mtimes)', () => {
            assert.strictEqual(checkFreshness(root, mk(500, 200, 900)).safe, true);
        });

        it('yaml newer and a declared dependency missing from the lock -> refuse', () => {
            const g = checkFreshness(root, mk(500, 200, 900, ['http']));
            assert.strictEqual(g.reasonKey, 'pubGuard.depsNotLocked');
        });

        it('yaml equal to lock is NOT strictly newer, so content decides', () => {
            assert.strictEqual(checkFreshness(root, mk(200, 200, 300)).safe, true);
            assert.strictEqual(checkFreshness(root, mk(200, 200, 300, ['http'])).reasonKey, 'pubGuard.depsNotLocked');
        });

        it('config older than lock but listing every locked package -> safe', () => {
            assert.strictEqual(checkFreshness(root, mk(100, 300, 200)).safe, true);
        });

        it('config older than lock and missing a locked package -> refuse', () => {
            assert.strictEqual(
                checkFreshness(root, mk(100, 300, 200, ['http', 'lints'], ['http'])).reasonKey, 'pubGuard.staleConfig');
        });

        it('unreadable files while out of order -> refuse', () => {
            const io = { mtimeMs: mk(500, 200, 900).mtimeMs, readFile: (): string => { throw new Error('EIO'); } };
            assert.strictEqual(checkFreshness(root, io).reasonKey, 'pubGuard.staleLock');
        });
    });

    describe('checkFreshness: constraints, path deps, workspaces', () => {
        const lock = (pairs: Array<[string, string]>): string =>
            'packages:\n' + pairs.map(([n, v]) => `  ${n}:\n    dependency: direct\n    version: "${v}"\n`).join('');
        const cfg = (names: string[]): string => JSON.stringify({ packages: names.map((name) => ({ name })) });
        /** files: path-suffix -> {m: mtime, t: text}. Longest suffix wins. */
        const fsio = (files: Record<string, { m: number; t: string }>) => {
            const find = (p: string): { m: number; t: string } | undefined => {
                const norm = p.split(path.sep).join('/');
                const k = Object.keys(files).filter((x) => norm.endsWith(x)).sort((a, b) => b.length - a.length)[0];
                return k ? files[k] : undefined;
            };
            return {
                mtimeMs: (p: string): number | undefined => find(p)?.m,
                readFile: (p: string): string => { const f = find(p); if (!f) { throw new Error('ENOENT'); } return f.t; },
            };
        };

        it('constraint edit (^1.0.0 -> ^2.0.0) with unchanged names -> refuse', () => {
            const io = fsio({
                '/proj/pubspec.yaml': { m: 500, t: 'dependencies:\n  foo: ^2.0.0\n' },
                '/proj/pubspec.lock': { m: 200, t: lock([['foo', '1.4.0']]) },
                '/proj/.dart_tool/package_config.json': { m: 900, t: cfg(['foo']) },
            });
            const g = checkFreshness('/proj', io);
            assert.strictEqual(g.reasonKey, 'pubGuard.constraintNotSatisfied');
            assert.deepStrictEqual(g.reasonParams, { name: 'foo', version: '1.4.0', constraint: '^2.0.0' });
        });

        it('yaml newer but locked version still satisfies the constraint -> safe', () => {
            const io = fsio({
                '/proj/pubspec.yaml': { m: 500, t: 'dependencies:\n  foo: ^1.0.0\n' },
                '/proj/pubspec.lock': { m: 200, t: lock([['foo', '1.4.0']]) },
                '/proj/.dart_tool/package_config.json': { m: 900, t: cfg(['foo']) },
            });
            assert.strictEqual(checkFreshness('/proj', io).safe, true);
        });

        it('dependency_overrides and dev_dependencies are checked too', () => {
            const base = { m: 200, t: lock([['foo', '1.4.0'], ['bar', '1.0.0']]) };
            const mk = (yaml: string) => fsio({
                '/proj/pubspec.yaml': { m: 500, t: yaml }, '/proj/pubspec.lock': base,
                '/proj/.dart_tool/package_config.json': { m: 900, t: cfg(['foo', 'bar']) },
            });
            assert.strictEqual(checkFreshness('/proj', mk('dev_dependencies:\n  bar: ^2.0.0\n')).reasonKey,
                'pubGuard.constraintNotSatisfied');
            assert.strictEqual(checkFreshness('/proj', mk('dependency_overrides:\n  foo: 2.0.0\n')).reasonKey,
                'pubGuard.constraintNotSatisfied');
        });

        it('pubspec_overrides.yaml content is checked', () => {
            const io = fsio({
                '/proj/pubspec.yaml': { m: 100, t: 'dependencies:\n  foo: ^1.0.0\n' },
                '/proj/pubspec_overrides.yaml': { m: 500, t: 'dependency_overrides:\n  foo: ^3.0.0\n' },
                '/proj/pubspec.lock': { m: 200, t: lock([['foo', '1.4.0']]) },
                '/proj/.dart_tool/package_config.json': { m: 900, t: cfg(['foo']) },
            });
            assert.strictEqual(checkFreshness('/proj', io).reasonKey, 'pubGuard.constraintNotSatisfied');
        });

        it('git, custom and unparseable forms are not evaluable -> refuse', () => {
            const mk = (yaml: string) => fsio({
                '/proj/pubspec.yaml': { m: 500, t: yaml },
                '/proj/pubspec.lock': { m: 200, t: lock([['foo', '1.4.0']]) },
                '/proj/.dart_tool/package_config.json': { m: 900, t: cfg(['foo']) },
            });
            assert.strictEqual(checkFreshness('/proj', mk('dependencies:\n  foo:\n    git:\n      url: x\n')).reasonKey,
                'pubGuard.constraintUnverifiable');
            assert.strictEqual(checkFreshness('/proj', mk('dependencies:\n  foo: {git: x}\n')).reasonKey,
                'pubGuard.constraintUnverifiable');
            assert.strictEqual(checkFreshness('/proj', mk('dependencies:\n  foo: ">=banana"\n')).reasonKey,
                'pubGuard.constraintUnverifiable');
        });

        it('sdk deps and hosted-with-version maps are fine', () => {
            const io = fsio({
                '/proj/pubspec.yaml': { m: 500, t: 'dependencies:\n  flutter:\n    sdk: flutter\n  foo:\n    hosted: https://x\n    version: ^1.0.0\n' },
                '/proj/pubspec.lock': { m: 200, t: lock([['flutter', '0.0.0'], ['foo', '1.4.0']]) },
                '/proj/.dart_tool/package_config.json': { m: 900, t: cfg(['flutter', 'foo']) },
            });
            assert.strictEqual(checkFreshness('/proj', io).safe, true);
        });

        it('path dependency pubspec newer than the lock -> refuse, even when the root yaml is old', () => {
            const io = fsio({
                '/proj/pubspec.yaml': { m: 100, t: 'dependencies:\n  loc:\n    path: ../loc\n' },
                '/loc/pubspec.yaml': { m: 500, t: 'name: loc\n' },
                '/proj/pubspec.lock': { m: 200, t: lock([['loc', '0.0.1']]) },
                '/proj/.dart_tool/package_config.json': { m: 900, t: cfg(['loc']) },
            });
            const g = checkFreshness('/proj', io);
            assert.strictEqual(g.reasonKey, 'pubGuard.pathDepNewer');
            assert.deepStrictEqual(g.reasonParams, { name: 'loc' });
        });

        it('path dependency older than the lock keeps pub fast path', () => {
            const io = fsio({
                '/proj/pubspec.yaml': { m: 100, t: 'dependencies:\n  loc:\n    path: ../loc\n' },
                '/loc/pubspec.yaml': { m: 150, t: 'name: loc\n' },
                '/proj/pubspec.lock': { m: 200, t: lock([['loc', '0.0.1']]) },
                '/proj/.dart_tool/package_config.json': { m: 900, t: cfg(['loc']) },
            });
            assert.strictEqual(checkFreshness('/proj', io).safe, true);
        });

        it('findLockRoot climbs to the workspace root and stops at the boundary', () => {
            const mt = (p: string): number | undefined => (p.split(path.sep).join('/').endsWith('/ws/pubspec.lock') ? 1 : undefined);
            const member = path.join(path.sep, 'ws', 'packages', 'a');
            assert.strictEqual(findLockRoot(member, path.join(path.sep, 'ws'), mt), path.join(path.sep, 'ws'));
            // Boundary below the lock: falls back to the member itself.
            assert.strictEqual(findLockRoot(member, path.join(path.sep, 'ws', 'packages'), mt), member);
        });

        it('workspace member: lock + package_config at the root, constraints from both pubspecs', () => {
            const files = {
                '/ws/packages/a/pubspec.yaml': { m: 100, t: 'resolution: workspace\ndependencies:\n  foo: ^1.0.0\n' },
                '/ws/pubspec.yaml': { m: 100, t: 'workspace:\n  - packages/a\n' },
                '/ws/pubspec.lock': { m: 200, t: lock([['foo', '1.4.0']]) },
                '/ws/.dart_tool/package_config.json': { m: 300, t: cfg(['foo']) },
            };
            assert.strictEqual(checkFreshness('/ws/packages/a', fsio(files), '/ws').safe, true);
            // Without the root lock the old code reported "lock missing"; now a real edit is named.
            const edited = { ...files, '/ws/packages/a/pubspec.yaml': { m: 500, t: 'dependencies:\n  foo: ^2.0.0\n' } };
            assert.strictEqual(checkFreshness('/ws/packages/a', fsio(edited), '/ws').reasonKey,
                'pubGuard.constraintNotSatisfied');
        });
    });

    describe('satisfiesDartConstraint (real-world sdks.dart values)', () => {
        const table: Array<[string, string, boolean | undefined]> = [
            ['3.8.1', '>=3.8.0 <4.0.0', true],
            ['3.7.0', '>=3.8.0 <4.0.0', false],
            ['3.14.0', '>=2.17.0-0 <4.0.0', true],
            ['4.0.0', '>=2.17.0-0 <4.0.0', false],
            ['3.5.0', '^3.5.0', true],
            ['3.4.9', '^3.5.0', false],
            ['4.0.0', '^3.5.0', false],
            ['3.0.0', '>=3.0.0', true],
            ['2.19.0', '>=3.0.0', false],
            ['3.8.1', 'any', true],
            ['3.8.1', '', undefined],
            ['3.8.1', '>=banana', undefined],
            ['3.8.1', '>=3.0.0 ||<2.0.0', undefined],
            ['not-a-version', '>=3.0.0', undefined],
            // caret on 0.x (pub semantics)
            ['0.0.3', '^0.0.3', true],
            ['0.0.4', '^0.0.3', false],
            ['0.2.9', '^0.2.1', true],
            ['0.3.0', '^0.2.1', false],
            // prerelease sorts before its release
            ['3.14.0-edge.1', '>=3.13.0-0 <4.0.0', true],
            ['3.8.0-dev', '>=3.8.0 <4.0.0', false],
            ['4.0.0-dev', '<4.0.0', false],
            ['2.0.0', '^1.0.0', false],
        ];
        for (const [version, constraint, expected] of table) {
            it(`${version} vs "${constraint}" -> ${expected}`, () => {
                assert.strictEqual(satisfiesDartConstraint(version, constraint), expected);
            });
        }

        it('malformed constraint on a bare PATH SDK is refused (unknown rule); configured SDK allowed', () => {
            assert.strictEqual(checkSdkCompatibility(undefined, '>=banana', '3.8.1', 'path').reasonKey,
                'pubGuard.unknownPathSdk');
            assert.strictEqual(checkSdkCompatibility(undefined, '>=banana', '3.8.1', 'fvm').safe, true);
            assert.strictEqual(checkSdkCompatibility(undefined, undefined, '3.8.1', 'path').safe, false);
        });
    });

    describe('probe cache invalidation', () => {
        beforeEach(() => resetProbeCache());

        it('resetProbeCache forces a fresh probe (settings / FVM pin changed)', async () => {
            let calls = 0;
            const run = async (): Promise<string | undefined> => { calls++; return '3.8.1'; };
            await probeDartVersion('dart', false, run);
            resetProbeCache();
            await probeDartVersion('dart', false, run);
            assert.strictEqual(calls, 2);
        });

        it('only dart.sdkPath / dart.flutterSdkPath changes invalidate', () => {
            assert.strictEqual(affectsSdkSelection((s) => s === 'dart.sdkPath'), true);
            assert.strictEqual(affectsSdkSelection((s) => s === 'dart.flutterSdkPath'), true);
            assert.strictEqual(affectsSdkSelection((s) => s === 'editor.fontSize'), false);
        });

        it('registerSdkCacheInvalidation returns disposables under the vscode mock', () => {
            const d = registerSdkCacheInvalidation();
            assert.ok(Array.isArray(d));
            d.forEach((x) => x.dispose());
        });
    });

    describe('guardPubCommand', () => {
        // Pure Dart project (empty pubspec): its Dart evidence is pub's generatorVersion.
        const io = (over: Partial<GuardIo>): GuardIo => ({
            readFile: (p) => {
                if (p.endsWith('package_config.json')) { return '{"generatorVersion":"3.8.1"}'; }
                if (p.endsWith('pubspec.yaml') || p.endsWith('pubspec.lock')) { return ''; }
                throw new Error('ENOENT');
            },
            mtimeMs: (p) => (p.endsWith('pubspec.yaml') ? 1 : p.endsWith('pubspec.lock') ? 2 : p.endsWith('package_config.json') ? 3 : undefined),
            probe: async () => '3.14.0',
            ...over,
        });

        it('refuses on a PATH SDK that differs from the project SDK', async () => {
            const g = await guardPubCommand(root, { command: 'dart', useShell: false, source: 'path' }, { io: io({}) });
            assert.strictEqual(g.reasonKey, 'pubGuard.sdkMismatch');
        });

        it('allows when the probe matches the project SDK', async () => {
            const g = await guardPubCommand(root, { command: 'dart', useShell: false, source: 'path' },
                { io: io({ probe: async () => '3.8.1' }) });
            assert.strictEqual(g.safe, true);
        });

        it('refuses on stale files before consulting the SDK', async () => {
            let probed = false;
            const g = await guardPubCommand(root, { command: 'dart', useShell: false, source: 'path' },
                { io: io({
                    mtimeMs: (p) => (p.endsWith('pubspec.yaml') ? 9 : 2),
                    // yaml newer than lock AND declares a dependency the lock lacks.
                    readFile: (p) => (p.endsWith('pubspec.yaml') ? 'dependencies:\n  foo: ^1.0.0\n'
                        : p.endsWith('pubspec.lock') ? '' : '3.8.1'),
                    probe: async () => { probed = true; return '3.8.1'; },
                }) });
            assert.strictEqual(g.reasonKey, 'pubGuard.depsNotLocked');
            assert.strictEqual(probed, false);
        });
    });

    describe('probeDartVersion cache', () => {
        beforeEach(() => resetProbeCache());

        it('does not cache a failed probe', async () => {
            let calls = 0;
            const run = async (): Promise<string | undefined> => (++calls === 1 ? undefined : '3.8.1');
            assert.strictEqual(await probeDartVersion('dart', false, run), undefined);
            // Let the eviction microtask run before the retry.
            await Promise.resolve();
            assert.strictEqual(await probeDartVersion('dart', false, run), '3.8.1');
            assert.strictEqual(calls, 2);
        });

        it('caches a success and shares an in-flight probe', async () => {
            let calls = 0;
            const run = async (): Promise<string | undefined> => { calls++; return '3.8.1'; };
            const [a, b] = await Promise.all([
                probeDartVersion('dart', false, run), probeDartVersion('dart', false, run)]);
            assert.deepStrictEqual([a, b, calls], ['3.8.1', '3.8.1', 1]);
            await probeDartVersion('dart', false, run);
            assert.strictEqual(calls, 1);
        });

        it('expires a success after the TTL', async () => {
            let calls = 0;
            const run = async (): Promise<string | undefined> => { calls++; return '3.8.1'; };
            await probeDartVersion('dart', false, run, () => 0);
            await probeDartVersion('dart', false, run, () => 10 * 60 * 1000);
            assert.strictEqual(calls, 2);
        });
    });

    describe('runDartPubOutdated end to end (no spawn on mismatch)', () => {
        /**
         * Real temp project with a fake FVM-linked SDK (Dart 3.14.0, Flutter 9.9.9).
         * The exe is an empty file, so running it would fail differently from the
         * guard's message. Implausible project versions (0.0.1) keep the real-disk
         * SDK search from legitimately matching an SDK on the dev machine.
         */
        const withProject = async (
            pubspec: string, packageConfig: string, dartToolVersion: string | undefined,
            check: (dir: string) => Promise<void>,
        ): Promise<void> => {
            const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'vib-guard-'));
            try {
                const exe = process.platform === 'win32' ? 'dart.exe' : 'dart';
                const flutterRoot = path.join(dir, '.fvm', 'flutter_sdk');
                const sdk = path.join(flutterRoot, 'bin', 'cache', 'dart-sdk');
                fs.mkdirSync(path.join(sdk, 'bin'), { recursive: true });
                fs.writeFileSync(path.join(sdk, 'bin', exe), '');
                fs.writeFileSync(path.join(sdk, 'version'), '3.14.0\n');
                fs.writeFileSync(path.join(flutterRoot, 'bin', 'cache', 'flutter.version.json'), '{"frameworkVersion":"9.9.9"}');
                fs.mkdirSync(path.join(dir, '.dart_tool'));
                if (dartToolVersion) { fs.writeFileSync(path.join(dir, '.dart_tool', 'version'), dartToolVersion); }
                // Ordered mtimes: yaml <= lock <= config so only the SDK check can refuse.
                const t = (n: number): Date => new Date(1_700_000_000_000 + n * 1000);
                const files: Array<[string, number, string]> = [
                    [path.join(dir, 'pubspec.yaml'), 0, pubspec], [path.join(dir, 'pubspec.lock'), 1, ''],
                    [path.join(dir, '.dart_tool', 'package_config.json'), 2, packageConfig]];
                for (const [f, n, text] of files) { fs.writeFileSync(f, text); fs.utimesSync(f, t(n), t(n)); }
                await check(dir);
            } finally {
                fs.rmSync(dir, { recursive: true, force: true });
            }
        };

        it('Dart project: refuses on a generatorVersion mismatch without running the SDK', async () => {
            await withProject('', '{"generatorVersion":"0.0.1"}', undefined, async (dir) => {
                const r = await runDartPubOutdated(dir);
                assert.strictEqual(r.success, false);
                assert.ok(r.errorMessage?.includes('0.0.1') && r.errorMessage.includes('3.14.0'), String(r.errorMessage));
            });
        });

        it('Flutter project: compares .dart_tool/version with the SDK Flutter version, not its Dart', async () => {
            const pubspec = 'dependencies:\n  flutter:\n    sdk: flutter\n';
            // Implausible generatorVersion too, so no real SDK can match through the Dart fallback.
            await withProject(pubspec, '{"generatorVersion":"0.0.2"}', '0.0.1', async (dir) => {
                const r = await runDartPubOutdated(dir);
                assert.strictEqual(r.success, false);
                // Flutter units on both sides: project Flutter 0.0.1 vs SDK Flutter 9.9.9.
                assert.ok(r.errorMessage?.includes('Flutter 0.0.1') && r.errorMessage.includes('Flutter 9.9.9'), String(r.errorMessage));
            });
        });
    });

    describe('findMatchingSdk / choosePubGetSdk', () => {
        // Fake disk: map of path -> file text; directories are derived from file paths.
        const home = path.join(path.sep, 'home', 'u');
        const envWith = (files: Record<string, string>, pathEnv?: string): SdkSearchEnv => ({
            home, pathEnv, platform: 'linux',
            readFile: (p) => { if (p in files) { return files[p]; } throw new Error('ENOENT'); },
            exists: (p) => p in files,
            listDirs: (dir) => [...new Set(Object.keys(files)
                .filter((f) => f.startsWith(dir + path.sep))
                .map((f) => path.join(dir, f.slice(dir.length + 1).split(path.sep)[0])))],
        });
        const dartVersionFile = (flutterRoot: string): string => path.join(flutterRoot, 'bin', 'cache', 'dart-sdk', 'version');

        it('finds the SDK bundled with flutter on PATH', () => {
            const rootDir = path.join(path.sep, 'opt', 'flutter');
            const env = envWith({
                [path.join(rootDir, 'bin', 'flutter')]: '',
                [dartVersionFile(rootDir)]: '3.44.9\n',
            }, `${path.join(path.sep, 'usr', 'bin')}:${path.join(rootDir, 'bin')}`);
            const m = findMatchingSdk({ dartVersion: '3.44.9' }, env);
            assert.strictEqual(m?.flutterRoot, rootDir);
            assert.strictEqual(m?.version, '3.44.9');
            assert.strictEqual(m?.dart.command, path.join(rootDir, 'bin', 'cache', 'dart-sdk', 'bin', 'dart'));
            assert.strictEqual(m?.flutter.command, path.join(rootDir, 'bin', 'flutter'));
        });

        it('finds a matching SDK in the FVM cache and skips non-matching entries', () => {
            const old = path.join(home, 'fvm', 'versions', '3.0.0');
            const wanted = path.join(home, 'fvm', 'versions', '3.44.0');
            const env = envWith({ [dartVersionFile(old)]: '3.0.1', [dartVersionFile(wanted)]: '3.44.9' });
            assert.strictEqual(findMatchingSdk({ dartVersion: '3.44.9' }, env)?.flutterRoot, wanted);
        });

        it('matches the lock constraint when there is no version file', () => {
            const root2 = path.join(home, '.fvm', 'versions', 'stable');
            const env = envWith({ [dartVersionFile(root2)]: '3.9.2' });
            assert.strictEqual(findMatchingSdk({ lockConstraint: '>=3.8.0 <4.0.0' }, env)?.version, '3.9.2');
            assert.strictEqual(findMatchingSdk({ lockConstraint: '>=3.10.0 <4.0.0' }, env), undefined);
        });

        it('returns undefined without project evidence or without a matching SDK', () => {
            const root2 = path.join(home, 'fvm', 'versions', 'x');
            const env = envWith({ [dartVersionFile(root2)]: '3.9.2' });
            assert.strictEqual(findMatchingSdk({}, env), undefined);
            assert.strictEqual(findMatchingSdk({ dartVersion: '3.44.9' }, env), undefined);
        });

        const io = { readFile: (): string => { throw new Error('ENOENT'); }, probe: async () => '3.14.0' as string | undefined };
        const pathDart = { command: 'dart', useShell: false, source: 'path' as const };

        it('guardPubCommand uses a matched SDK instead of refusing', async () => {
            const rootDir = path.join(home, 'fvm', 'versions', '3.44.9');
            const env = envWith({ [dartVersionFile(rootDir)]: '3.44.9' });
            const g = await guardPubCommand(root, pathDart, {
                io: {
                    readFile: (p) => (p.endsWith('package_config.json') ? '{"generatorVersion":"3.44.9"}' : ''),
                    mtimeMs: (p) => (p.endsWith('pubspec.yaml') ? 1 : p.endsWith('pubspec.lock') ? 2 : p.endsWith('package_config.json') ? 3 : undefined),
                    probe: async () => '3.14.0',
                },
                record: false,
                findSdk: (e) => findMatchingSdk(e, env),
            });
            assert.strictEqual(g.safe, true);
            assert.strictEqual(g.sdk?.flutterRoot, rootDir);
        });

        it('offers run with the selected SDK when it matches the project', async () => {
            const c = await choosePubGetSdk('dart', pathDart, { dartVersion: '3.14.0' }, io, () => undefined);
            assert.strictEqual(c.kind, 'run');
            assert.strictEqual(c.kind === 'run' && c.exe, pathDart);
        });

        it('switches to a matched SDK when the selected one mismatches', async () => {
            const rootDir = path.join(home, 'fvm', 'versions', '3.44.9');
            const env = envWith({ [dartVersionFile(rootDir)]: '3.44.9' });
            const c = await choosePubGetSdk('dart', pathDart, { dartVersion: '3.44.9' }, io,
                (e) => findMatchingSdk(e, env));
            assert.strictEqual(c.kind === 'run' && c.exe.source, 'fvm');
            const f = await choosePubGetSdk('flutter', { command: 'flutter', useShell: false, source: 'path' },
                { dartVersion: '3.44.9' }, io, (e) => findMatchingSdk(e, env));
            assert.strictEqual(f.kind === 'run' && f.exe.command, path.join(rootDir, 'bin', 'flutter'));
        });

        it('mismatch with no matching SDK never offers run; it offers the settings', async () => {
            const d = await choosePubGetSdk('dart', pathDart, { dartVersion: '3.44.9' }, io, () => undefined);
            assert.deepStrictEqual(d, { kind: 'settings', settingKey: 'dart.sdkPath' });
            const f = await choosePubGetSdk('flutter', { command: 'flutter', useShell: false, source: 'path' },
                { lockConstraint: '>=3.44.0 <4.0.0' }, io, () => undefined);
            assert.deepStrictEqual(f, { kind: 'settings', settingKey: 'dart.flutterSdkPath' });
        });

        it('runs as before when the project has no SDK evidence (fresh project)', async () => {
            const c = await choosePubGetSdk('dart', pathDart, {}, io, () => undefined);
            assert.strictEqual(c.kind, 'run');
        });

        it('carries the matched SDK on the run choice, but not when the selected SDK fits', async () => {
            const rootDir = path.join(home, 'fvm', 'versions', '3.44.9');
            const env = envWith({ [dartVersionFile(rootDir)]: '3.44.9' });
            const switched = await choosePubGetSdk('dart', pathDart, { dartVersion: '3.44.9' }, io,
                (e) => findMatchingSdk(e, env));
            assert.strictEqual(switched.kind === 'run' && switched.matched?.flutterRoot, rootDir);
            const own = await choosePubGetSdk('dart', pathDart, { dartVersion: '3.14.0' }, io, () => undefined);
            assert.strictEqual(own.kind === 'run' && own.matched, undefined);
        });

        it('labels an SDK found via flutter on PATH as flutterPath, never fvm', () => {
            const rootDir = path.join(path.sep, 'opt', 'flutter');
            const env = envWith({
                [path.join(rootDir, 'bin', 'flutter')]: '', [dartVersionFile(rootDir)]: '3.44.9',
            }, path.join(rootDir, 'bin'));
            const m = findMatchingSdk({ dartVersion: '3.44.9' }, env);
            assert.strictEqual(m?.dart.source, 'flutterPath');
            assert.strictEqual(m?.flutter.source, 'flutterPath');
        });

        it('still labels an FVM cache hit as fvm', () => {
            const rootDir = path.join(home, 'fvm', 'versions', '3.44.9');
            const m = findMatchingSdk({ dartVersion: '3.44.9' }, envWith({ [dartVersionFile(rootDir)]: '3.44.9' }));
            assert.strictEqual(m?.dart.source, 'fvm');
        });

        it('a root reachable by PATH and FVM keeps the PATH label (first discovery wins)', () => {
            const rootDir = path.join(home, 'fvm', 'versions', '3.44.9');
            const env = envWith({
                [path.join(rootDir, 'bin', 'flutter')]: '', [dartVersionFile(rootDir)]: '3.44.9',
            }, path.join(rootDir, 'bin'));
            assert.strictEqual(findMatchingSdk({ dartVersion: '3.44.9' }, env)?.dart.source, 'flutterPath');
        });

        it('searches FVM_CACHE_PATH/versions', () => {
            const cache = path.join(path.sep, 'custom', 'cache');
            const wanted = path.join(cache, 'versions', '3.44.9');
            const m = findMatchingSdk({ dartVersion: '3.44.9' }, { ...envWith({ [dartVersionFile(wanted)]: '3.44.9' }), fvmCachePath: cache });
            assert.strictEqual(m?.flutterRoot, wanted);
            assert.strictEqual(m?.dart.source, 'fvm');
        });

        it('searches FVM_HOME/versions', () => {
            const fvmHome = path.join(path.sep, 'opt', 'fvmhome');
            const wanted = path.join(fvmHome, 'versions', '3.44.9');
            const m = findMatchingSdk({ dartVersion: '3.44.9' }, { ...envWith({ [dartVersionFile(wanted)]: '3.44.9' }), fvmHome });
            assert.strictEqual(m?.flutterRoot, wanted);
        });

        it('ignores the env locations when they are empty strings', () => {
            assert.strictEqual(findMatchingSdk({ dartVersion: '3.44.9' }, { ...envWith({}), fvmCachePath: '', fvmHome: '' }), undefined);
        });

        it('finds the Windows default LOCALAPPDATA fvm versions dir with Windows path rules', () => {
            const w = path.win32;
            const local = 'C:\\Users\\u\\AppData\\Local';
            const wanted = w.join(local, 'fvm', 'versions', '3.44.9');
            const versionFile = w.join(wanted, 'bin', 'cache', 'dart-sdk', 'version');
            const m = findMatchingSdk({ dartVersion: '3.44.9' }, {
                home: 'C:\\Users\\u', pathEnv: undefined, platform: 'win32', localAppData: local,
                readFile: (f) => { if (f === versionFile) { return '3.44.9'; } throw new Error('ENOENT'); },
                exists: () => false,
                listDirs: (d) => (d === w.join(local, 'fvm', 'versions') ? [wanted] : []),
            });
            assert.strictEqual(m?.flutterRoot, wanted);
            assert.strictEqual(m?.dart.command, w.join(wanted, 'bin', 'cache', 'dart-sdk', 'bin', 'dart.exe'));
            assert.strictEqual(m?.flutter.command, w.join(wanted, 'bin', 'flutter.bat'));
            assert.strictEqual(m?.flutter.useShell, true);
        });

        it('does NOT treat a prerelease SDK as the release (pub compares the version exactly)', () => {
            const rootDir = path.join(home, 'fvm', 'versions', 'dev');
            const env = envWith({ [dartVersionFile(rootDir)]: '3.9.0-dev' });
            assert.strictEqual(findMatchingSdk({ dartVersion: '3.9.0' }, env), undefined);
            assert.strictEqual(findMatchingSdk({ dartVersion: '3.9.0-dev' }, env)?.version, '3.9.0-dev');
        });
    });

    describe('use matched SDK for the workspace', () => {
        const matched = (flutterRoot: string): MatchedSdk => ({
            flutterRoot, version: '3.44.9',
            dart: { command: 'd', useShell: false, source: 'fvm' }, flutter: { command: 'f', useShell: false, source: 'fvm' },
        });
        const fvmRoot = path.join(path.sep, 'fvm', 'versions', '3.44.9');
        /** Recording deps; every call is logged in order so ordering is asserted too. */
        const makeDeps = (over: Partial<UseSdkDeps> = {}) => {
            const log: string[] = [];
            const writes: Array<[string, string]> = [];
            const notes: Array<[string, string]> = [];
            const deps: UseSdkDeps = {
                readSetting: () => undefined,
                confirm: async (ws) => { log.push(`confirm:${ws.map((w) => `${w.settingId}:${w.value}`).join('+')}`); return true; },
                isDartSdkPathSet: () => false,
                writeSetting: async (k, v) => { log.push('write'); writes.push([k, v as string]); },
                resetCache: () => { log.push('reset'); },
                rescan: () => { log.push('rescan'); },
                notify: (l, m) => { log.push('notify'); notes.push([l, m]); },
                ...over,
            };
            return { deps, log, writes, notes };
        };

        it('a Flutter project gets dart.flutterSdkPath = the Flutter SDK root', () => {
            const w = sdkSettingFor('flutter', matched(fvmRoot));
            assert.deepStrictEqual(w, { settingId: 'dart.flutterSdkPath', key: 'flutterSdkPath', value: fvmRoot });
        });

        it('a Dart project gets dart.sdkPath = the bundled dart-sdk root', () => {
            const w = sdkSettingFor('dart', matched(fvmRoot));
            assert.strictEqual(w.settingId, 'dart.sdkPath');
            assert.strictEqual(w.key, 'sdkPath');
            assert.strictEqual(w.value, path.join(fvmRoot, 'bin', 'cache', 'dart-sdk'));
        });

        it('confirm, write, reset, notify, rescan in order, with a visible info outcome', async () => {
            const { deps, log, writes, notes } = makeDeps();
            const r = await useMatchedSdk('flutter', matched(fvmRoot), deps);
            assert.strictEqual(r, 'applied');
            assert.deepStrictEqual(log, [`confirm:dart.flutterSdkPath:${fvmRoot}`, 'write', 'reset', 'notify', 'rescan']);
            assert.deepStrictEqual(writes, [['flutterSdkPath', fvmRoot]]);
            assert.strictEqual(notes[0][0], 'info');
            assert.ok(notes[0][1].includes(fvmRoot) && notes[0][1].includes('dart.flutterSdkPath'));
        });

        it('Flutter project with dart.sdkPath set: one confirmation names BOTH settings, both are written', async () => {
            const dartRoot = path.join(fvmRoot, 'bin', 'cache', 'dart-sdk');
            const { deps, log, writes, notes } = makeDeps({ isDartSdkPathSet: () => true });
            assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'applied');
            // Exactly one confirm, listing both settings with the Flutter root and the bundled dart-sdk root.
            assert.deepStrictEqual(log, [
                `confirm:dart.flutterSdkPath:${fvmRoot}+dart.sdkPath:${dartRoot}`, 'write', 'write', 'reset', 'notify', 'rescan',
            ]);
            assert.deepStrictEqual(writes, [['flutterSdkPath', fvmRoot], ['sdkPath', dartRoot]]);
            assert.ok(notes[0][1].includes('dart.flutterSdkPath') && notes[0][1].includes('dart.sdkPath'));
            assert.ok(notes[0][1].includes(fvmRoot) && notes[0][1].includes(dartRoot));
        });

        it('Flutter project with dart.sdkPath NOT set: only dart.flutterSdkPath is written (unchanged behavior)', async () => {
            const { deps, writes } = makeDeps({ isDartSdkPathSet: () => false });
            await useMatchedSdk('flutter', matched(fvmRoot), deps);
            assert.deepStrictEqual(writes, [['flutterSdkPath', fvmRoot]]);
        });

        it('Dart project: only dart.sdkPath is written even when dart.sdkPath is set', async () => {
            const { deps, writes } = makeDeps({ isDartSdkPathSet: () => true });
            await useMatchedSdk('dart', matched(fvmRoot), deps);
            assert.deepStrictEqual(writes, [['sdkPath', path.join(fvmRoot, 'bin', 'cache', 'dart-sdk')]]);
        });

        it('cancel with both settings pending writes nothing', async () => {
            const { deps, log, writes } = makeDeps({ isDartSdkPathSet: () => true, confirm: async () => false });
            assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'cancelled');
            assert.deepStrictEqual(log, []);
            assert.deepStrictEqual(writes, []);
        });

        it('a failure on the second write names that setting and skips reset/rescan', async () => {
            let n = 0;
            const { deps, log, notes } = makeDeps({
                isDartSdkPathSet: () => true,
                writeSetting: async () => { n++; if (n === 2) { throw new Error('denied'); } },
            });
            assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'failed');
            assert.ok(!log.includes('reset') && !log.includes('rescan'));
            assert.ok(notes[0][1].includes('dart.sdkPath') && notes[0][1].includes('denied'));
        });

        describe('rollback when the second of two writes fails', () => {
            const dartRoot = path.join(fvmRoot, 'bin', 'cache', 'dart-sdk');
            /** Two-write setup: the Flutter write succeeds, the Dart write rejects with `denied`. */
            const twoWrites = (prior: Record<string, string | undefined>, restoreFails = false) => {
                const calls: Array<[string, string | undefined]> = [];
                const harness = makeDeps({
                    isDartSdkPathSet: () => true,
                    readSetting: (k) => prior[k],
                    writeSetting: async (k, v) => {
                        calls.push([k, v]);
                        // The failing write is the first (and only) attempt at sdkPath.
                        if (k === 'sdkPath' && v === dartRoot) { throw new Error('denied'); }
                        if (restoreFails && k === 'flutterSdkPath' && v !== fvmRoot) { throw new Error('locked'); }
                    },
                });
                return { ...harness, calls };
            };

            it('restores the first setting to its prior folder value and says nothing was changed', async () => {
                const { deps, calls, notes, log } = twoWrites({ flutterSdkPath: '/old/flutter' });
                assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'failed');
                assert.deepStrictEqual(calls, [
                    ['flutterSdkPath', fvmRoot], ['sdkPath', dartRoot], ['flutterSdkPath', '/old/flutter'],
                ]);
                assert.strictEqual(notes.length, 1);
                assert.strictEqual(notes[0][0], 'warning');
                assert.strictEqual(notes[0][1], l10n('pubGuard.useSdk.failedRolledBack', { setting: 'dart.sdkPath', error: 'denied' }));
                assert.ok(notes[0][1].includes('nothing was changed'));
                assert.ok(!log.includes('reset') && !log.includes('rescan'));
            });

            it('clears the first setting (undefined) when it was unset before', async () => {
                const { deps, calls } = twoWrites({});
                assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'failed');
                assert.deepStrictEqual(calls[calls.length - 1], ['flutterSdkPath', undefined]);
            });

            it('a failed restore gets a distinct message naming the setting left changed', async () => {
                const { deps, notes } = twoWrites({ flutterSdkPath: '/old/flutter' }, true);
                assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'failed');
                assert.strictEqual(notes.length, 1);
                assert.strictEqual(notes[0][1], l10n('pubGuard.useSdk.failedRestoreFailed', {
                    setting: 'dart.sdkPath', error: 'denied', changed: `dart.flutterSdkPath = ${fvmRoot}`,
                }));
                assert.notStrictEqual(notes[0][1], l10n('pubGuard.useSdk.failedRolledBack', { setting: 'dart.sdkPath', error: 'denied' }));
                assert.ok(notes[0][1].includes('dart.flutterSdkPath') && notes[0][1].includes('could not be undone'));
            });

            it('a failure on the FIRST write restores nothing and keeps the plain message', async () => {
                const calls: string[] = [];
                const { deps, notes } = makeDeps({
                    isDartSdkPathSet: () => true,
                    writeSetting: async (k) => { calls.push(k); throw new Error('read-only'); },
                });
                assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'failed');
                assert.deepStrictEqual(calls, ['flutterSdkPath']);
                assert.strictEqual(notes[0][1], l10n('pubGuard.useSdk.failed', { setting: 'dart.flutterSdkPath', error: 'read-only' }));
            });

            it('success path is unchanged: no restore writes, no rollback message', async () => {
                const { deps, writes, notes } = makeDeps({ isDartSdkPathSet: () => true, readSetting: () => '/old' });
                assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'applied');
                assert.deepStrictEqual(writes, [['flutterSdkPath', fvmRoot], ['sdkPath', dartRoot]]);
                assert.deepStrictEqual(notes.map((n) => n[0]), ['info']);
            });
        });

        describe('readFolderSdkSetting', () => {
            const api = (folderValue: unknown, folder: string | null = '/ws/app'): FolderSettingsApi => ({
                workspace: {
                    getWorkspaceFolder: () => (folder ?{ uri: { fsPath: folder } } : undefined),
                    getConfiguration: () => ({
                        update: async () => undefined,
                        inspect: () => ({ workspaceFolderValue: folderValue }),
                    }),
                },
                Uri: { file: (p: string) => p },
                ConfigurationTarget: { WorkspaceFolder: 'WorkspaceFolder' },
            });
            it('returns the folder-level string value', () => {
                assert.strictEqual(readFolderSdkSetting('/ws/app', 'flutterSdkPath', api('/old/flutter')), '/old/flutter');
            });
            it('returns undefined when unset at folder level or no folder is open', () => {
                assert.strictEqual(readFolderSdkSetting('/ws/app', 'sdkPath', api(undefined)), undefined);
                assert.strictEqual(readFolderSdkSetting('/x', 'sdkPath', api('/v', null)), undefined);
            });
        });

        it('settingsToWrite returns one write, or two only for Flutter with dart.sdkPath set', () => {
            assert.deepStrictEqual(settingsToWrite('flutter', matched(fvmRoot), false).map((w) => w.settingId), ['dart.flutterSdkPath']);
            assert.deepStrictEqual(settingsToWrite('flutter', matched(fvmRoot), true).map((w) => w.settingId), ['dart.flutterSdkPath', 'dart.sdkPath']);
            assert.deepStrictEqual(settingsToWrite('dart', matched(fvmRoot), true).map((w) => w.settingId), ['dart.sdkPath']);
        });

        it('useSdkConfirmMessage names both settings and paths for two writes, one for a single write', () => {
            const two = useSdkConfirmMessage(settingsToWrite('flutter', matched(fvmRoot), true));
            assert.ok(two.includes('dart.flutterSdkPath') && two.includes('dart.sdkPath') && two.includes(fvmRoot));
            const one = useSdkConfirmMessage(settingsToWrite('flutter', matched(fvmRoot), false));
            assert.ok(one.includes('dart.flutterSdkPath') && !one.includes('dart.sdkPath'));
        });

        it('cancel writes nothing, resets nothing, rescans nothing', async () => {
            const { deps, log } = makeDeps({ confirm: async () => false });
            assert.strictEqual(await useMatchedSdk('dart', matched(fvmRoot), deps), 'cancelled');
            assert.deepStrictEqual(log, []);
        });

        it('a rejected write is reported as a warning and does not rescan or reset', async () => {
            const { deps, log, notes } = makeDeps({ writeSetting: async () => { throw new Error('read-only'); } });
            assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'failed');
            assert.deepStrictEqual(log.filter((l) => l !== 'notify' && !l.startsWith('confirm')), []);
            assert.strictEqual(notes[0][0], 'warning');
            assert.ok(notes[0][1].includes('read-only'));
        });

        it('a rejected rescan still reports applied, with a visible warning (no unhandled error)', async () => {
            const { deps, notes, writes } = makeDeps({ rescan: () => Promise.reject(new Error('no such command')) });
            assert.strictEqual(await useMatchedSdk('flutter', matched(fvmRoot), deps), 'applied');
            assert.deepStrictEqual(writes, [['flutterSdkPath', fvmRoot]]);
            assert.deepStrictEqual(notes.map((n) => n[0]), ['info', 'warning']);
            assert.ok(notes[1][1].includes('no such command'));
        });
    });

    describe('writeFolderSdkSetting (VS Code settings wiring)', () => {
        /** Recording fake of the vscode slice the writer uses. */
        const fakeApi = (folder: string | undefined) => {
            const WorkspaceFolder = { target: 'WorkspaceFolder' };
            const calls: Array<{ section: string; scope: unknown; key: string; value: unknown; target: unknown }> = [];
            const api: FolderSettingsApi = {
                workspace: {
                    getWorkspaceFolder: () => (folder ? { uri: { fsPath: folder } } : undefined),
                    getConfiguration: (section, scope) => ({
                        update: async (key, value, target) => { calls.push({ section, scope, key, value, target }); },
                    }),
                },
                Uri: { file: (p) => ({ fsPath: p }) },
                ConfigurationTarget: { WorkspaceFolder },
            };
            return { api, calls, WorkspaceFolder };
        };

        it('updates dart.<key> with the value at WorkspaceFolder scope for the containing folder', async () => {
            const { api, calls, WorkspaceFolder } = fakeApi('/ws/app');
            await writeFolderSdkSetting('/ws/app/pkg', { key: 'flutterSdkPath', value: '/fvm/versions/3.32.8' }, api);
            assert.strictEqual(calls.length, 1);
            assert.strictEqual(calls[0].section, 'dart');
            assert.deepStrictEqual(calls[0].scope, { fsPath: '/ws/app' });
            assert.strictEqual(calls[0].key, 'flutterSdkPath');
            assert.strictEqual(calls[0].value, '/fvm/versions/3.32.8');
            assert.strictEqual(calls[0].target, WorkspaceFolder);
        });

        it('writes dart.sdkPath for a Dart project through the same path', async () => {
            const { api, calls } = fakeApi('/ws/app');
            await writeFolderSdkSetting('/ws/app', { key: 'sdkPath', value: '/sdk/bin/cache/dart-sdk' }, api);
            assert.strictEqual(calls[0].key, 'sdkPath');
            assert.strictEqual(calls[0].value, '/sdk/bin/cache/dart-sdk');
        });

        it('refuses (no write) when the project is not in an open workspace folder', async () => {
            const { api, calls } = fakeApi(undefined);
            await assert.rejects(
                writeFolderSdkSetting('/elsewhere', { key: 'sdkPath', value: '/x' }, api),
                (e: Error) => e.message === l10n('pubGuard.useSdk.noFolder'));
            assert.strictEqual(calls.length, 0);
        });

        it('the rescan command id is contributed in package.json (a rename fails here)', () => {
            // out-test/test/vibrancy/services -> extension/package.json
            const manifest = JSON.parse(fs.readFileSync(path.resolve(__dirname, '..', '..', '..', '..', 'package.json'), 'utf8')) as {
                contributes: { commands: Array<{ command: string }> };
            };
            assert.ok(manifest.contributes.commands.some((c) => c.command === VIBRANCY_SCAN_COMMAND));
        });
    });

    describe('Flutter vs Dart version units (.dart_tool/version is a Flutter version)', () => {
        const flutterPubspec = 'dependencies:\n  flutter:\n    sdk: flutter\n';
        /** Fake disk: exact path -> text; anything else is ENOENT. */
        const disk = (files: Record<string, string>) => (p: string): string => {
            if (p in files) { return files[p]; }
            throw new Error('ENOENT');
        };

        it('reads generatorVersion from package_config.json, ignoring malformed values', () => {
            const cfg = path.join(root, '.dart_tool', 'package_config.json');
            assert.strictEqual(readGeneratorVersion(root, disk({ [cfg]: '{"generator":"pub","generatorVersion":"3.8.1"}' })), '3.8.1');
            assert.strictEqual(readGeneratorVersion(root, disk({ [cfg]: '{"generatorVersion":3}' })), undefined);
            assert.strictEqual(readGeneratorVersion(root, disk({ [cfg]: 'not json' })), undefined);
            assert.strictEqual(readGeneratorVersion(root, disk({})), undefined);
        });

        it('Flutter project: .dart_tool/version is read as the Flutter version', () => {
            const e = readProjectEvidence(root, root, disk({
                [path.join(root, 'pubspec.yaml')]: flutterPubspec,
                [path.join(root, '.dart_tool', 'version')]: '3.32.8\n',
                [path.join(root, '.dart_tool', 'package_config.json')]: '{"generatorVersion":"3.8.1"}',
            }));
            assert.deepStrictEqual(e, { flutterVersion: '3.32.8', dartVersion: '3.8.1', lockConstraint: undefined });
        });

        it('Dart project: .dart_tool/version is ignored (only the Flutter tool writes it)', () => {
            const e = readProjectEvidence(root, root, disk({
                [path.join(root, 'pubspec.yaml')]: 'dependencies:\n  path: ^1.9.0\n',
                [path.join(root, '.dart_tool', 'version')]: '3.32.8',
                [path.join(root, '.dart_tool', 'package_config.json')]: '{"generatorVersion":"3.8.1"}',
            }));
            assert.strictEqual(e.flutterVersion, undefined);
            assert.strictEqual(e.dartVersion, '3.8.1');
        });

        it('selects a like-for-like pair: Flutter/Flutter, else Dart generator/Dart, else lock', () => {
            const e = { flutterVersion: '3.32.8', dartVersion: '3.8.1', lockConstraint: '>=3.8.0 <4.0.0' };
            assert.deepStrictEqual(selectComparison(e, { dart: '3.8.1', flutter: '3.32.8' }),
                { units: 'flutter', projectVersion: '3.32.8', toolVersion: '3.32.8', source: 'dartToolVersion' });
            // SDK Flutter version unknown (standalone Dart SDK): fall back to Dart units.
            assert.deepStrictEqual(selectComparison(e, { dart: '3.8.1' }),
                { units: 'dart', projectVersion: '3.8.1', toolVersion: '3.8.1', source: 'generatorVersion' });
            assert.deepStrictEqual(selectComparison({ lockConstraint: '>=3.8.0' }, { dart: '3.9.0' }),
                { units: 'dart', toolVersion: '3.9.0', source: 'lockConstraint' });
        });

        it('regression: a Flutter project on its own SDK is allowed (Flutter 3.32.8 vs bundled Dart 3.8.1 was refused)', () => {
            const e = { flutterVersion: '3.32.8', dartVersion: '3.8.1' };
            assert.strictEqual(checkProjectSdk(e, { dart: '3.8.1', flutter: '3.32.8' }, 'fvm').safe, true);
        });

        it('Flutter project on another Flutter release: refused with the Flutter wording', () => {
            const g = checkProjectSdk({ flutterVersion: '3.32.8', dartVersion: '3.8.1' }, { dart: '3.14.0', flutter: '3.50.1' }, 'fvm');
            assert.strictEqual(g.safe, false);
            assert.strictEqual(g.reasonKey, 'pubGuard.flutterSdkMismatch');
            assert.deepStrictEqual(g.reasonParams, { project: '3.32.8', tool: '3.50.1' });
            assert.ok(l10n(g.reasonKey ?? '', g.reasonParams).includes('Flutter 3.32.8'));
        });

        it('Dart project: generatorVersion vs the Dart SDK version (allowed and refused)', () => {
            assert.strictEqual(checkProjectSdk({ dartVersion: '3.8.1' }, { dart: '3.8.1' }, 'dart.sdkPath').safe, true);
            const g = checkProjectSdk({ dartVersion: '3.8.1' }, { dart: '3.14.0' }, 'dart.sdkPath');
            assert.strictEqual(g.reasonKey, 'pubGuard.sdkMismatch');
        });

        it('finds the Flutter root of bundled dart and flutter executables only', () => {
            const fr = path.join(root, 'flutter');
            assert.strictEqual(flutterRootOf(path.join(fr, 'bin', 'cache', 'dart-sdk', 'bin', 'dart')), fr);
            assert.strictEqual(flutterRootOf(path.join(fr, 'bin', 'flutter')), fr);
            assert.strictEqual(flutterRootOf(path.join(root, 'dart-sdk', 'bin', 'dart')), undefined);
            assert.strictEqual(flutterRootOf('dart'), undefined);
        });

        it('reads the Flutter version from flutter.version.json, else the legacy root version file', () => {
            const fr = path.join(root, 'flutter');
            const json = path.join(fr, 'bin', 'cache', 'flutter.version.json');
            const legacy = path.join(fr, 'version');
            assert.strictEqual(readFlutterVersion(fr, disk({ [json]: '{"frameworkVersion":"3.50.1"}', [legacy]: '1.0.0' })), '3.50.1');
            assert.strictEqual(readFlutterVersion(fr, disk({ [legacy]: '3.32.8\n' })), '3.32.8');
            assert.strictEqual(readFlutterVersion(fr, disk({})), undefined);
        });

        it('readToolVersions reads both versions of a bundled dart without probing', async () => {
            const fr = path.join(root, 'flutter');
            let probed = false;
            const v = await readToolVersions(
                { command: path.join(fr, 'bin', 'cache', 'dart-sdk', 'bin', 'dart'), useShell: false, source: 'fvm' },
                {
                    readFile: disk({
                        [path.join(fr, 'bin', 'cache', 'dart-sdk', 'version')]: '3.8.1',
                        [path.join(fr, 'bin', 'cache', 'flutter.version.json')]: '{"frameworkVersion":"3.32.8"}',
                    }),
                    probe: async () => { probed = true; return 'x'; },
                });
            assert.deepStrictEqual(v, { dart: '3.8.1', flutter: '3.32.8' });
            assert.strictEqual(probed, false);
        });

        it('SDK search: a Flutter project picks the exact Flutter release among equal bundled Darts', () => {
            const home = path.join(path.sep, 'home', 'u');
            const r1 = path.join(home, 'fvm', 'versions', '3.32.7');
            const r2 = path.join(home, 'fvm', 'versions', '3.32.8');
            const files: Record<string, string> = {
                [path.join(r1, 'bin', 'cache', 'dart-sdk', 'version')]: '3.8.1',
                [path.join(r1, 'bin', 'cache', 'flutter.version.json')]: '{"frameworkVersion":"3.32.7"}',
                [path.join(r2, 'bin', 'cache', 'dart-sdk', 'version')]: '3.8.1',
                [path.join(r2, 'version')]: '3.32.8',
            };
            const env = {
                home, pathEnv: undefined, platform: 'linux' as const, readFile: disk(files), exists: (p: string) => p in files,
                listDirs: (d: string) => (d === path.join(home, 'fvm', 'versions') ? [r1, r2] : []),
            };
            const m = findMatchingSdk({ flutterVersion: '3.32.8', dartVersion: '3.8.1' }, env);
            assert.strictEqual(m?.flutterRoot, r2);
            assert.strictEqual(m?.flutterVersion, '3.32.8');
            // A Flutter version is never matched against a candidate's Dart version.
            assert.strictEqual(findMatchingSdk({ flutterVersion: '3.8.1' }, env), undefined);
        });

        it('guard: Flutter project on the matching FVM SDK runs, and records Flutter evidence', async () => {
            const fr = path.join(root, '.fvm', 'flutter_sdk');
            const g = await guardPubCommand(root,
                { command: path.join(fr, 'bin', 'cache', 'dart-sdk', 'bin', 'dart'), useShell: false, source: 'fvm' }, {
                    io: {
                        readFile: disk({
                            [path.join(root, 'pubspec.yaml')]: flutterPubspec,
                            [path.join(root, 'pubspec.lock')]: '',
                            [path.join(root, '.dart_tool', 'version')]: '3.32.8',
                            [path.join(root, '.dart_tool', 'package_config.json')]: '{"generatorVersion":"3.8.1"}',
                            [path.join(fr, 'bin', 'cache', 'dart-sdk', 'version')]: '3.8.1',
                            [path.join(fr, 'bin', 'cache', 'flutter.version.json')]: '{"frameworkVersion":"3.32.8"}',
                        }),
                        mtimeMs: (p) => (p.endsWith('pubspec.yaml') ? 1 : p.endsWith('pubspec.lock') ? 2 : p.endsWith('package_config.json') ? 3 : undefined),
                        probe: async () => undefined,
                    },
                    record: false,
                });
            assert.strictEqual(g.safe, true);
        });
    });

    describe('FVM install offer', () => {
        const flutterEvidence = { flutterVersion: '3.32.8', dartVersion: '3.8.1' };

        it('offers the exact Flutter version for a Flutter project with fvm on PATH', () => {
            assert.strictEqual(fvmInstallOffer('flutter', flutterEvidence, true), '3.32.8');
            assert.strictEqual(fvmInstallOffer('flutter', { flutterVersion: '3.33.0-0.2.pre' }, true), '3.33.0-0.2.pre');
        });

        it('not offered for a Dart project (FVM installs Flutter, not Dart)', () => {
            assert.strictEqual(fvmInstallOffer('dart', flutterEvidence, true), undefined);
        });

        it('not offered when fvm is not on PATH', () => {
            assert.strictEqual(fvmInstallOffer('flutter', flutterEvidence, false), undefined);
        });

        it('not offered without an exact, well-formed Flutter version', () => {
            assert.strictEqual(fvmInstallOffer('flutter', { dartVersion: '3.8.1', lockConstraint: '>=3.8.0' }, true), undefined);
            assert.strictEqual(fvmInstallOffer('flutter', { flutterVersion: '3.32' }, true), undefined);
            assert.strictEqual(fvmInstallOffer('flutter', { flutterVersion: '3.32.8 && rm -rf x' }, true), undefined);
            assert.strictEqual(fvmInstallOffer('flutter', { flutterVersion: 'stable' }, true), undefined);
        });

        it('detects fvm on PATH by existence only (Windows launchers and POSIX)', () => {
            const winDir = 'D:\\tools\\Pub\\Cache\\bin';
            const win = { pathEnv: `C:\\Windows;"${winDir}"`, platform: 'win32' as const, exists: (p: string) => p === path.win32.join(winDir, 'fvm.bat') };
            assert.strictEqual(isOnPath('fvm', win), true);
            assert.strictEqual(isOnPath('fvm', { ...win, exists: () => false }), false);
            const posix = { pathEnv: '/usr/bin:/home/u/.pub-cache/bin', platform: 'linux' as const, exists: (p: string) => p === path.join('/home/u/.pub-cache/bin', 'fvm') };
            assert.strictEqual(isOnPath('fvm', posix), true);
            assert.strictEqual(isOnPath('fvm', { ...posix, pathEnv: undefined }), false);
        });

        it('PATH parsing strips quotes and drops relative entries (never a relative SDK root)', () => {
            assert.deepStrictEqual(absolutePathDirs('"C:\\a b\\bin";.;bin;D:\\f\\bin', 'win32'), ['C:\\a b\\bin', 'D:\\f\\bin']);
            const home = path.join(path.sep, 'home', 'u');
            const relRoot = 'flutter';
            const env: SdkSearchEnv = {
                home, pathEnv: path.join(relRoot, 'bin'), platform: process.platform === 'win32' ? 'win32' : 'linux',
                readFile: () => '3.44.9', exists: () => true, listDirs: () => [],
            };
            assert.strictEqual(findMatchingSdk({ dartVersion: '3.44.9' }, env), undefined);
        });

        /** Recording deps for the install flow. */
        const makeDeps = (confirmed: boolean) => {
            const log: string[] = [];
            const deps: FvmInstallDeps = {
                confirm: async (c) => { log.push(`confirm:${c}`); return confirmed; },
                runInTerminal: (c) => { log.push(`terminal:${c}`); },
                notify: (m) => { log.push(`notify:${m}`); },
            };
            return { deps, log };
        };

        it('confirms the exact command, then runs it in the terminal and says what to do next', async () => {
            const { deps, log } = makeDeps(true);
            assert.strictEqual(await installWithFvm('3.32.8', deps), 'started');
            assert.strictEqual(log[0], 'confirm:fvm install 3.32.8');
            assert.strictEqual(log[1], 'terminal:fvm install 3.32.8');
            assert.ok(log[2].startsWith('notify:') && log[2].includes('fvm install 3.32.8') && !log[2].includes('pubGuard.'));
        });

        it('cancel runs nothing and announces nothing', async () => {
            const { deps, log } = makeDeps(false);
            assert.strictEqual(await installWithFvm('3.32.8', deps), 'cancelled');
            assert.deepStrictEqual(log, ['confirm:fvm install 3.32.8']);
        });
    });
});

describe('isProjectSdkBelow (like-for-like floor comparison)', () => {
    const floor = { dart: '3.9.0', flutter: '3.35.0' };
    it('Flutter evidence is compared with the Flutter floor', () => {
        assert.strictEqual(isProjectSdkBelow({ flutterVersion: '3.32.8' }, floor), true);
        assert.strictEqual(isProjectSdkBelow({ flutterVersion: '3.35.0' }, floor), false);
    });
    it('Dart evidence is compared with the Dart floor', () => {
        assert.strictEqual(isProjectSdkBelow({ dartVersion: '3.8.1' }, floor), true);
        assert.strictEqual(isProjectSdkBelow({ dartVersion: '3.9.0' }, floor), false);
    });
    it('Flutter evidence wins over Dart evidence when both exist', () => {
        assert.strictEqual(isProjectSdkBelow({ flutterVersion: '3.38.0', dartVersion: '3.8.1' }, floor), false);
    });
    it('a prerelease suffix is tolerated', () => {
        assert.strictEqual(isProjectSdkBelow({ flutterVersion: '3.33.0-0.2.pre' }, floor), true);
    });
    it('no evidence, a lock constraint only, or garbage is false', () => {
        assert.strictEqual(isProjectSdkBelow({}, floor), false);
        assert.strictEqual(isProjectSdkBelow({ lockConstraint: '>=2.0.0 <3.0.0' }, floor), false);
        assert.strictEqual(isProjectSdkBelow({ dartVersion: 'garbage' }, floor), false);
    });
});
