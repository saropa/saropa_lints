/**
 * Tests for decision recording / explain formatting of the Vibrancy pub guard,
 * the lock-watcher gate decision, and guard -> record wiring.
 */

import * as assert from 'assert';
import {
    GuardDecision, recordGuardOutcome, getSkips, clearSkips, onGuardOutcome,
    formatDecision, buildExplainModel, buildFolderPickItems, ruleName, sourceLabel,
} from '../../../vibrancy/services/pub-guard-record';
import { l10n } from '../../../i18n/runtime';
import { guardPubCommand, GuardIo } from '../../../vibrancy/services/sdk-toolchain';

const decision = (over: Partial<GuardDecision> = {}): GuardDecision => ({
    at: 1_700_000_000_000, cwd: '/proj', sdkCommand: '/sdk/bin/dart', sdkSource: 'fvm',
    projectVersion: '3.8.1', projectVersionSource: 'dartToolVersion', toolVersion: '3.14.0',
    reasonKey: 'pubGuard.sdkMismatch', reasonParams: { project: '3.8.1', tool: '3.14.0' },
    ...over,
});

describe('pub-guard-record', () => {
    beforeEach(() => clearSkips());

    it('records refused decisions only, and notifies listeners of both outcomes', () => {
        const seen: boolean[] = [];
        const off = onGuardOutcome((safe) => seen.push(safe));
        recordGuardOutcome(true, decision({ reasonKey: '' }));
        assert.strictEqual(getSkips().length, 0);
        recordGuardOutcome(false, decision());
        assert.strictEqual(getSkips()[0]?.reasonKey, 'pubGuard.sdkMismatch');
        // An allowed pass for the SAME folder clears its skip; another folder's skip survives.
        recordGuardOutcome(false, decision({ cwd: '/other' }));
        recordGuardOutcome(true, decision({ reasonKey: '' }));
        assert.deepStrictEqual(getSkips().map((d) => d.cwd), ['/other']);
        off();
        recordGuardOutcome(false, decision());
        assert.deepStrictEqual(seen, [true, false, false, true]);
    });

    it('a throwing listener does not break recording', () => {
        const off = onGuardOutcome(() => { throw new Error('ui'); });
        recordGuardOutcome(false, decision());
        off();
        assert.ok(getSkips()[0]);
    });

    it('keeps one skip per folder; an allowed pass clears only its own folder', () => {
        recordGuardOutcome(false, decision({ cwd: '/a', at: 1 }));
        recordGuardOutcome(false, decision({ cwd: '/b', at: 2 }));
        assert.deepStrictEqual(getSkips().map((d) => d.cwd), ['/b', '/a']);
        recordGuardOutcome(true, decision({ cwd: '/b', reasonKey: '' }));
        assert.deepStrictEqual(getSkips().map((d) => d.cwd), ['/a']);
        recordGuardOutcome(false, decision({ cwd: '/a', at: 5, reasonKey: 'pubGuard.staleLock' }));
        assert.strictEqual(getSkips().length, 1);
        assert.strictEqual(getSkips()[0].reasonKey, 'pubGuard.staleLock');
    });

    it('shows a localized rule name, never the raw key', () => {
        assert.strictEqual(ruleName('pubGuard.sdkMismatch'), 'SDK version mismatch');
        assert.ok(!formatDecision(decision(), () => 'T').includes('pubGuard.'));
        assert.strictEqual(ruleName(''), 'unknown');
    });

    it('builds QuickPick rows with folder name, path and reason', () => {
        const items = buildFolderPickItems([decision({ cwd: '/work/app' })]);
        assert.strictEqual(items[0].label, 'app');
        assert.strictEqual(items[0].description, '/work/app');
        assert.ok(items[0].detail.includes('3.14.0'));
    });

    it('formats every field of the decision', () => {
        const text = formatDecision(decision(), () => 'T');
        for (const needle of ['3.8.1', '3.14.0', '/sdk/bin/dart', 'FVM', '.dart_tool/version',
            '/proj', 'SDK version mismatch', 'T']) {
            assert.ok(text.includes(needle), `missing ${needle} in:\n${text}`);
        }
        assert.strictEqual(text.split('\n').length, 7);
    });

    it('formats unknown evidence instead of printing undefined', () => {
        const text = formatDecision(decision({
            projectVersion: undefined, projectVersionSource: 'none', toolVersion: undefined,
            reasonKey: 'pubGuard.unknownPathSdk', sdkSource: 'path',
        }), () => 'T');
        assert.ok(!text.includes('undefined'));
        assert.ok(text.includes('unknown'));
    });

    it('builds the "none" model when nothing was skipped', () => {
        const m = buildExplainModel(undefined);
        assert.strictEqual(m.kind, 'none');
        assert.ok(m.kind === 'none' && m.message.length > 0 && !m.message.includes('pubGuard.'));
    });

    it('builds the skip model with title, detail and action label', () => {
        const m = buildExplainModel(decision(), () => 'T');
        assert.ok(m.kind === 'skip' && m.title && m.detail.includes('3.14.0') && m.actionLabel);
    });

    it('mismatch action is the SDK settings button, never run pub get', () => {
        const m = buildExplainModel(decision(), () => 'T', 'openSdkSettings');
        assert.ok(m.kind === 'skip' && m.action === 'openSdkSettings');
        assert.ok(m.kind === 'skip' && m.actionLabel === l10n('pubGuard.explain.openSettings'));
        assert.ok(m.kind === 'skip' && m.actionLabel !== l10n('pubGuard.explain.runPubGet'));
        assert.ok(m.kind === 'skip' && m.detail.includes(l10n('pubGuard.explain.noMatchingSdk')));
    });

    it('flutterPath source has its own label, distinct from the FVM one', () => {
        assert.strictEqual(sourceLabel('flutterPath'), l10n('pubGuard.source.flutterPath'));
        assert.notStrictEqual(sourceLabel('flutterPath'), sourceLabel('fvm'));
        assert.ok(formatDecision(decision({ sdkSource: 'flutterPath' }), () => 'T').includes(sourceLabel('flutterPath')));
    });

    it('offers the use-this-SDK action alongside run pub get when a matching SDK exists', () => {
        const m = buildExplainModel(decision(), () => 'T', 'runPubGet', { matchedSdkRoot: '/fvm/versions/3.8.1' });
        assert.ok(m.kind === 'skip');
        assert.strictEqual(m.action, 'runPubGet');
        assert.strictEqual(m.secondary?.action, 'useMatchedSdk');
        assert.strictEqual(m.secondary?.label, l10n('pubGuard.explain.useSdk'));
        assert.ok(m.detail.includes('/fvm/versions/3.8.1'));
    });

    it('offers no use-this-SDK action without a match, or alongside the settings action', () => {
        const none = buildExplainModel(decision(), () => 'T');
        assert.ok(none.kind === 'skip' && none.secondary === undefined);
        const settings = buildExplainModel(decision(), () => 'T', 'openSdkSettings');
        assert.ok(settings.kind === 'skip' && settings.secondary === undefined);
    });

    it('offers install-with-FVM next to the settings action when no SDK matches', () => {
        const m = buildExplainModel(decision(), () => 'T', 'openSdkSettings', { fvmInstallVersion: '3.32.8' });
        assert.ok(m.kind === 'skip');
        assert.strictEqual(m.action, 'openSdkSettings');
        assert.strictEqual(m.secondary?.action, 'installWithFvm');
        assert.strictEqual(m.secondary?.label, l10n('pubGuard.explain.installWithFvm', { version: '3.32.8' }));
        assert.ok(m.secondary?.label.includes('3.32.8'));
        // The exact command is visible before the confirmation.
        assert.ok(m.detail.includes('fvm install 3.32.8'));
    });

    it('no install-with-FVM without a version, or when an SDK already fits (run pub get)', () => {
        const noVersion = buildExplainModel(decision(), () => 'T', 'openSdkSettings', {});
        assert.ok(noVersion.kind === 'skip' && noVersion.secondary === undefined);
        const run = buildExplainModel(decision(), () => 'T', 'runPubGet', { fvmInstallVersion: '3.32.8' });
        assert.ok(run.kind === 'skip' && run.secondary === undefined && !run.detail.includes('fvm install'));
    });

    it('labels generatorVersion evidence and the Flutter mismatch rule in plain words', () => {
        const text = formatDecision(decision({
            projectVersionSource: 'generatorVersion', reasonKey: 'pubGuard.flutterSdkMismatch',
            reasonParams: { project: '3.32.8', tool: '3.50.1' },
        }), () => 'T');
        assert.ok(text.includes(l10n('pubGuard.projectSource.generatorVersion')));
        assert.ok(text.includes('Flutter 3.32.8') && text.includes(ruleName('pubGuard.flutterSdkMismatch')));
        assert.ok(!text.includes('pubGuard.'));
    });

    it('defaults to the run pub get action', () => {
        const m = buildExplainModel(decision(), () => 'T');
        assert.ok(m.kind === 'skip' && m.action === 'runPubGet');
        assert.ok(m.kind === 'skip' && m.actionLabel === l10n('pubGuard.explain.runPubGet'));
    });

    describe('guardPubCommand records its outcome', () => {
        // Pure Dart project (empty pubspec): Dart evidence is pub's generatorVersion.
        const io = (probe: string, pubspec = ''): GuardIo => ({
            readFile: (p) => {
                if (p.endsWith('package_config.json')) { return '{"generatorVersion":"3.8.1"}'; }
                if (p.includes('.dart_tool') && p.endsWith('version')) { return '3.32.8'; }
                if (p.endsWith('pubspec.yaml')) { return pubspec; }
                if (p.endsWith('pubspec.lock')) { return ''; }
                throw new Error('ENOENT');
            },
            mtimeMs: (p) => (p.endsWith('pubspec.yaml') ? 1 : p.endsWith('pubspec.lock') ? 2 : p.endsWith('package_config.json') ? 3 : undefined),
            probe: async () => probe,
        });

        it('records a mismatch with SDK source and versions', async () => {
            await guardPubCommand('/proj', { command: 'dart', useShell: false, source: 'path' }, { io: io('3.14.0'), now: () => 42 });
            const d = getSkips()[0];
            assert.strictEqual(d?.sdkSource, 'path');
            assert.strictEqual(d?.projectVersion, '3.8.1');
            assert.strictEqual(d?.projectVersionSource, 'generatorVersion');
            assert.strictEqual(d?.toolVersion, '3.14.0');
            assert.strictEqual(d?.at, 42);
            assert.strictEqual(d?.reasonKey, 'pubGuard.sdkMismatch');
        });

        it('Flutter project on a bare PATH dart: compares Dart units, never Flutter 3.32.8 vs Dart', async () => {
            // The bare PATH dart has no Flutter root, so its Flutter version is unknown and
            // the guard falls back to generatorVersion (Dart) vs the probed Dart version.
            const flutterPubspec = 'dependencies:\n  flutter:\n    sdk: flutter\n';
            await guardPubCommand('/proj', { command: 'dart', useShell: false, source: 'path' }, { io: io('3.8.1', flutterPubspec) });
            assert.strictEqual(getSkips().length, 0);
        });

        it('does not record a skip when allowed', async () => {
            await guardPubCommand('/proj', { command: 'dart', useShell: false, source: 'path' }, { io: io('3.8.1') });
            assert.strictEqual(getSkips().length, 0);
        });
    });
});
