/**
 * Tests for the Explain Last Vibrancy Skip dialog wiring: which button label
 * picks which action, the FVM terminal call, the settings-open command and the
 * "use this SDK" writes. Every vscode-facing call goes through the injected
 * ExplainEnv, so these run without an Extension Host.
 */

import '../register-vscode-mock';
import * as assert from 'assert';
import * as path from 'path';
import { explainLastSkip, ExplainEnv, OPEN_SETTINGS_COMMAND } from '../../../vibrancy/services/pub-guard-explain';
import { GuardDecision, VIBRANCY_SCAN_COMMAND } from '../../../vibrancy/services/pub-guard-record';
import { MatchedSdk, PubGetChoice } from '../../../vibrancy/services/sdk-toolchain';
import { ResolvedDart } from '../../../debug/lspResolution';
import { l10n } from '../../../i18n/runtime';

const decision = (cwd = '/proj'): GuardDecision => ({
    at: 1_700_000_000_000, cwd, sdkCommand: '/sdk/bin/dart', sdkSource: 'fvm',
    projectVersion: '3.32.8', projectVersionSource: 'dartToolVersion', toolVersion: '3.14.0',
    reasonKey: 'pubGuard.sdkMismatch', reasonParams: { project: '3.32.8', tool: '3.14.0' },
});

const exe = (source: ResolvedDart['source'] = 'fvm'): ResolvedDart => ({ command: '/sdk/bin/flutter', useShell: false, source });
const FLUTTER_ROOT = path.join(path.sep, 'fvm', 'versions', '3.32.8');
const matched: MatchedSdk = { flutterRoot: FLUTTER_ROOT, dart: exe(), flutter: exe(), version: '3.8.1', flutterVersion: '3.32.8' };

/** Everything the fake env records, in call order. */
interface Rec {
    log: string[];
    infoButtons: string[][];
    warnings: string[];
    notes: Array<[string, string]>;
    commands: Array<[string, unknown[]]>;
    terminals: Array<{ name: string; cwd: string; shown: boolean; sent: string[]; showedBeforeSend: boolean }>;
    writes: Array<[string, string, string]>;
    pubGets: string[];
}

/**
 * Builds a fake env. `infoReply(buttons)` decides the main-dialog click and
 * `warnReply(message, button)` the confirmation click (default: confirm).
 */
function makeEnv(
    planned: PubGetChoice,
    opts: {
        infoReply?: (buttons: readonly string[]) => string | undefined;
        warnReply?: (message: string, button: string) => string | undefined;
        tool?: 'dart' | 'flutter';
        dartSdkPathSet?: boolean;
        skips?: GuardDecision[];
        pubGetOk?: boolean;
    } = {},
): { env: ExplainEnv; rec: Rec } {
    const rec: Rec = { log: [], infoButtons: [], warnings: [], notes: [], commands: [], terminals: [], writes: [], pubGets: [] };
    const env: ExplainEnv = {
        getSkips: () => opts.skips ?? [decision()],
        pickFolder: async (items) => items[0],
        showInfo: async (_m, _d, buttons) => { rec.infoButtons.push([...buttons]); return opts.infoReply?.(buttons); },
        showWarn: async (message, button) => {
            rec.warnings.push(message);
            return opts.warnReply ? opts.warnReply(message, button) : button;
        },
        notify: (level, message) => { rec.notes.push([level, message]); },
        executeCommand: async (id, ...args) => { rec.commands.push([id, args]); return undefined; },
        createTerminal: (name, cwd) => {
            const t = { name, cwd, shown: false, sent: [] as string[], showedBeforeSend: false };
            rec.terminals.push(t);
            return {
                show: () => { t.shown = true; },
                sendText: (text) => { t.showedBeforeSend = t.shown; t.sent.push(text); },
            };
        },
        planTool: () => opts.tool ?? 'flutter',
        choosePubGetAction: async () => planned,
        runPubGet: async (cwd) => {
            rec.pubGets.push(cwd);
            return opts.pubGetOk === false ? { success: false, errorMessage: 'boom' } : { success: true };
        },
        isDartSdkPathSet: () => opts.dartSdkPathSet ?? false,
        readSetting: () => undefined,
        writeSetting: async (cwd, key, value) => { rec.writes.push([cwd, key, value]); },
        resetCache: () => { rec.log.push('reset'); },
    };
    return { env, rec };
}

const runLabel = (): string => l10n('pubGuard.explain.runPubGet');
const settingsLabel = (): string => l10n('pubGuard.explain.openSettings');
const useSdkLabel = (): string => l10n('pubGuard.explain.useSdk');
const fvmLabel = (v: string): string => l10n('pubGuard.explain.installWithFvm', { version: v });
const pick = (label: string) => (buttons: readonly string[]): string | undefined => buttons.find((b) => b === label);

describe('explainLastSkip (dialog wiring)', () => {
    it('with no recorded skip it says so and does nothing else', async () => {
        const { env, rec } = makeEnv({ kind: 'run', exe: exe() }, { skips: [] });
        await explainLastSkip(env);
        assert.deepStrictEqual(rec.notes, [['info', l10n('pubGuard.explain.none')]]);
        assert.strictEqual(rec.infoButtons.length, 0);
    });

    describe('model kind -> buttons', () => {
        it('run kind offers only "Run pub get"', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe() });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.infoButtons, [[runLabel()]]);
        });
        it('run kind with a matched SDK also offers "Use this SDK"', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe(), matched });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.infoButtons, [[runLabel(), useSdkLabel()]]);
        });
        it('settings kind offers only "Open SDK settings"', async () => {
            const { env, rec } = makeEnv({ kind: 'settings', settingKey: 'dart.flutterSdkPath' });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.infoButtons, [[settingsLabel()]]);
        });
        it('settings kind with an FVM version also offers the FVM install button', async () => {
            const { env, rec } = makeEnv({ kind: 'settings', settingKey: 'dart.flutterSdkPath', fvmInstallVersion: '3.32.8' });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.infoButtons, [[settingsLabel(), fvmLabel('3.32.8')]]);
        });
    });

    describe('dismissal', () => {
        it('an undefined choice does nothing (every kind)', async () => {
            const plans: PubGetChoice[] = [
                { kind: 'run', exe: exe(), matched },
                { kind: 'settings', settingKey: 'dart.sdkPath', fvmInstallVersion: '3.32.8' },
            ];
            for (const planned of plans) {
                const { env, rec } = makeEnv(planned, { infoReply: () => undefined });
                await explainLastSkip(env);
                assert.deepStrictEqual(rec.commands, []);
                assert.deepStrictEqual(rec.terminals, []);
                assert.deepStrictEqual(rec.writes, []);
                assert.deepStrictEqual(rec.pubGets, []);
                assert.deepStrictEqual(rec.warnings, []);
                assert.deepStrictEqual(rec.notes, []);
            }
        });
        it('an unknown label does nothing', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe() }, { infoReply: () => 'Cancel' });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.pubGets, []);
            assert.deepStrictEqual(rec.notes, []);
        });
    });

    describe('primary actions', () => {
        it('"Run pub get" runs pub get in the skipped folder and reports success', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe() }, { infoReply: pick(runLabel()) });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.pubGets, ['/proj']);
            assert.deepStrictEqual(rec.notes, [['info', l10n('pubGuard.explain.pubGetDone')]]);
        });
        it('a failing pub get is reported as a warning with the error', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe() }, { infoReply: pick(runLabel()), pubGetOk: false });
            await explainLastSkip(env);
            assert.strictEqual(rec.notes[0][0], 'warning');
            assert.ok(rec.notes[0][1].includes('boom'));
        });
        it('a PATH SDK needs a second confirmation; declining runs nothing', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe('path') }, {
                infoReply: pick(runLabel()), warnReply: () => undefined,
            });
            await explainLastSkip(env);
            assert.strictEqual(rec.warnings.length, 1);
            assert.deepStrictEqual(rec.pubGets, []);
        });
        it('a PATH SDK runs pub get once the second confirmation is accepted', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe('path') }, { infoReply: pick(runLabel()) });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.pubGets, ['/proj']);
        });
        it('"Open SDK settings" opens dart.flutterSdkPath for a Flutter project', async () => {
            const { env, rec } = makeEnv({ kind: 'settings', settingKey: 'dart.flutterSdkPath' }, { infoReply: pick(settingsLabel()) });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.commands, [[OPEN_SETTINGS_COMMAND, ['dart.flutterSdkPath']]]);
        });
        it('"Open SDK settings" opens dart.sdkPath for a Dart project', async () => {
            const { env, rec } = makeEnv({ kind: 'settings', settingKey: 'dart.sdkPath' }, { infoReply: pick(settingsLabel()) });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.commands, [[OPEN_SETTINGS_COMMAND, ['dart.sdkPath']]]);
        });
    });

    describe('FVM install', () => {
        const planned: PubGetChoice = { kind: 'settings', settingKey: 'dart.flutterSdkPath', fvmInstallVersion: '3.32.8' };
        it('sends exactly `fvm install <version>` to a shown terminal only after confirmation', async () => {
            let terminalsAtConfirm = -1;
            const { env, rec } = makeEnv(planned, {
                infoReply: pick(fvmLabel('3.32.8')),
                warnReply: (_m, button) => { terminalsAtConfirm = rec.terminals.length; return button; },
            });
            await explainLastSkip(env);
            assert.strictEqual(terminalsAtConfirm, 0, 'no terminal may exist before the confirmation');
            assert.strictEqual(rec.terminals.length, 1);
            const t = rec.terminals[0];
            assert.deepStrictEqual(t.sent, ['fvm install 3.32.8']);
            assert.strictEqual(t.shown, true);
            assert.strictEqual(t.showedBeforeSend, true, 'terminal is shown before the text is sent');
            assert.strictEqual(t.cwd, '/proj');
            assert.strictEqual(t.name, l10n('pubGuard.fvmInstall.terminalName'));
            // The confirmation shows the exact command, and the start is announced.
            assert.ok(rec.warnings[0].includes('fvm install 3.32.8'));
            assert.strictEqual(rec.notes[0][0], 'info');
            assert.ok(rec.notes[0][1].includes('fvm install 3.32.8'));
            // The settings command is not the chosen action.
            assert.deepStrictEqual(rec.commands, []);
        });
        it('declining the confirmation creates no terminal', async () => {
            const { env, rec } = makeEnv(planned, { infoReply: pick(fvmLabel('3.32.8')), warnReply: () => undefined });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.terminals, []);
            assert.deepStrictEqual(rec.notes, []);
        });
    });

    describe('use this SDK', () => {
        const dartRoot = path.join(FLUTTER_ROOT, 'bin', 'cache', 'dart-sdk');
        it('Flutter project without dart.sdkPath: confirms once, writes only dart.flutterSdkPath, rescans', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe(), matched }, { infoReply: pick(useSdkLabel()) });
            await explainLastSkip(env);
            assert.strictEqual(rec.warnings.length, 1);
            assert.ok(rec.warnings[0].includes('dart.flutterSdkPath') && !rec.warnings[0].includes('dart.sdkPath'));
            assert.deepStrictEqual(rec.writes, [['/proj', 'flutterSdkPath', FLUTTER_ROOT]]);
            assert.deepStrictEqual(rec.commands, [[VIBRANCY_SCAN_COMMAND, []]]);
            assert.deepStrictEqual(rec.pubGets, []);
        });
        it('Flutter project with dart.sdkPath set: one modal names both settings, both are written', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe(), matched }, {
                infoReply: pick(useSdkLabel()), dartSdkPathSet: true,
            });
            await explainLastSkip(env);
            assert.strictEqual(rec.warnings.length, 1);
            assert.ok(rec.warnings[0].includes('dart.flutterSdkPath') && rec.warnings[0].includes('dart.sdkPath'));
            assert.deepStrictEqual(rec.writes, [
                ['/proj', 'flutterSdkPath', FLUTTER_ROOT], ['/proj', 'sdkPath', dartRoot],
            ]);
        });
        it('Dart project writes dart.sdkPath only', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe(), matched }, {
                infoReply: pick(useSdkLabel()), tool: 'dart', dartSdkPathSet: true,
            });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.writes, [['/proj', 'sdkPath', dartRoot]]);
        });
        it('cancelling the confirmation writes nothing and does not rescan', async () => {
            const { env, rec } = makeEnv({ kind: 'run', exe: exe(), matched }, {
                infoReply: pick(useSdkLabel()), dartSdkPathSet: true, warnReply: () => undefined,
            });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.writes, []);
            assert.deepStrictEqual(rec.commands, []);
            assert.deepStrictEqual(rec.notes, []);
        });
    });

    describe('multi-root', () => {
        it('explains the folder chosen in the picker; a dismissed picker does nothing', async () => {
            const skips = [decision('/a'), decision('/b')];
            const { env, rec } = makeEnv({ kind: 'run', exe: exe() }, { skips, infoReply: pick(runLabel()) });
            await explainLastSkip(env);
            assert.deepStrictEqual(rec.pubGets, ['/a']);

            const dismissed = makeEnv({ kind: 'run', exe: exe() }, { skips, infoReply: pick(runLabel()) });
            dismissed.env = { ...dismissed.env, pickFolder: async () => undefined };
            await explainLastSkip(dismissed.env);
            assert.deepStrictEqual(dismissed.rec.pubGets, []);
            assert.deepStrictEqual(dismissed.rec.infoButtons, []);
        });
    });
});
