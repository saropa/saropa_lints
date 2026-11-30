/**
 * Tests for the pinned-Flutter bug: an FVM-pinned project (Flutter 3.32.8 =
 * Dart 3.8.1) whose last `pub get` ran with a global Flutter (Dart 3.14.0) was
 * told saropa_lints 17.11.0 "works with this project". Covers the pin lookup,
 * the resolution mismatch, the pubspec Dart floor, the executable choice for
 * pub commands, and the end-to-end card text from the bug report's fixture.
 */
import '../vibrancy/register-vscode-mock';
import * as assert from 'node:assert';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import { pathToFileURL } from 'node:url';
import { findFvmPin, fvmCacheDirs, type FvmIo } from '../../compat/fvmPin';
import { comparePinWithResolution } from '../../compat/pinResolution';
import { parseMinDartVersion, readProjectFacts, type ProjectFacts } from '../../compat/projectFacts';
import { recommend } from '../../compat/recommend';
import { buildCompatSection } from '../../compat/compatCardHtml';
import { locateFactSources } from '../../compat/factSources';
import { resolveProjectTool } from '../../compat/projectTool';
import type { PubVersion } from '../../compat/pubVersions';

const K = 'compat.recommend.';

/** The pub.dev SDK constraints quoted in the bug report. */
const REPORT_VERSIONS: PubVersion[] = [
  { version: '17.11.0', sdk: '>=3.11.0 <4.0.0' },
  { version: '15.2.10', sdk: '>=3.9.0 <4.0.0' },
  { version: '9.10.0', sdk: '>=3.9.0 <4.0.0' },
  { version: '9.8.0', sdk: '>=3.6.0 <4.0.0' },
  { version: '4.15.1', sdk: '>=3.1.0 <4.0.0' },
];

/** In-memory filesystem for the pin lookup; keys are absolute paths. */
function memIo(files: Record<string, string>, o: Partial<FvmIo> = {}): FvmIo {
  const all = new Map(Object.entries(files).map(([k, v]) => [path.resolve(k), v]));
  return {
    // A directory "exists" when any file lives under it.
    exists: (p) => {
      const r = path.resolve(p);
      return all.has(r) || [...all.keys()].some((k) => k.startsWith(r + path.sep));
    },
    readFile: (p) => all.get(path.resolve(p)),
    env: {},
    platform: 'linux',
    home: path.resolve('/home/u'),
    ...o,
  };
}

function tmp(): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'fvmpin-'));
}
function write(root: string, rel: string, text: string): void {
  const f = path.join(root, rel);
  fs.mkdirSync(path.dirname(f), { recursive: true });
  fs.writeFileSync(f, text);
}

describe('findFvmPin home guard on Windows', () => {
  // VS Code hands out a lower-case drive letter; os.homedir() does not.
  it('ignores the home .fvm when only the letter case differs', () => {
    const home = path.resolve('/Home/U');
    const io = memIo({ [path.join(home, '.fvm', 'version')]: '3.32.8' }, { home: home.toLowerCase(), platform: 'win32' });
    assert.strictEqual(findFvmPin(path.join(home, 'app'), io), undefined);
  });
});

describe('readProjectFacts with an uninstalled pin', () => {
  // The meta pin must not come from whatever Flutter is on PATH.
  it('reports no Flutter meta pin', async () => {
    const root = tmp();
    write(root, '.fvmrc', '{ "flutter": "0.0.1" }');
    write(root, 'pubspec.yaml', 'name: app');
    const facts = await readProjectFacts(root);
    assert.strictEqual(facts.fvm?.installed, false);
    assert.strictEqual(facts.flutterMetaPin, undefined);
  });
});

describe('findFvmPin', () => {
  const proj = path.resolve('/work/app');

  it('returns undefined for an unpinned project', () => {
    assert.strictEqual(findFvmPin(proj, memIo({ [`${proj}/pubspec.yaml`]: 'name: app' })), undefined);
  });

  it('reads Dart and Flutter from the linked .fvm/flutter_sdk', () => {
    const sdk = `${proj}/.fvm/flutter_sdk`;
    const pin = findFvmPin(proj, memIo({
      [`${proj}/.fvmrc`]: '{\n  "flutter": "3.32.8"\n}\n',
      [`${sdk}/bin/cache/dart-sdk/version`]: '3.8.1\n',
      [`${sdk}/version`]: '3.32.8\n',
    }));
    assert.strictEqual(pin?.pinned, '3.32.8');
    assert.strictEqual(pin?.dartVersion, '3.8.1');
    assert.strictEqual(pin?.flutterVersion, '3.32.8');
    assert.strictEqual(pin?.sdkDir, path.resolve(sdk));
    assert.strictEqual(pin?.pinLine, 1);
  });

  it('falls back to the FVM cache when there is no link (Linux default ~/fvm)', () => {
    const sdk = '/home/u/fvm/versions/3.32.8';
    const pin = findFvmPin(proj, memIo({
      [`${proj}/.fvmrc`]: '{"flutter":"3.32.8"}',
      [`${sdk}/bin/cache/dart-sdk/version`]: '3.8.1',
      [`${sdk}/bin/cache/flutter.version.json`]: '{"frameworkVersion":"3.32.8"}',
    }));
    assert.strictEqual(pin?.sdkDir, path.resolve(sdk));
    assert.strictEqual(pin?.dartVersion, '3.8.1');
  });

  it('honors FVM_CACHE_PATH and the Windows LOCALAPPDATA default', () => {
    const win = fvmCacheDirs({ env: { LOCALAPPDATA: 'C:\\Users\\u\\AppData\\Local' }, platform: 'win32', home: 'C:\\Users\\u' });
    assert.strictEqual(win[0], path.join('C:\\Users\\u\\AppData\\Local', 'fvm', 'versions'));
    const env = fvmCacheDirs({ env: { FVM_CACHE_PATH: '/opt/fvm' }, platform: 'darwin', home: '/Users/u' });
    assert.strictEqual(env[0], path.join('/opt/fvm', 'versions'));
    assert.ok(env.includes(path.join('/Users/u', 'fvm', 'versions')));
  });

  it('reads the FVM 2 pin file', () => {
    const pin = findFvmPin(proj, memIo({ [`${proj}/.fvm/fvm_config.json`]: '{"flutterSdkVersion":"3.32.8"}' }));
    assert.strictEqual(pin?.pinned, '3.32.8');
  });

  it('pinned SDK not installed: no Dart version, Flutter from the numeric pin', () => {
    const pin = findFvmPin(proj, memIo({ [`${proj}/.fvmrc`]: '{"flutter":"3.32.8"}' }));
    assert.strictEqual(pin?.sdkDir, undefined);
    assert.strictEqual(pin?.dartVersion, undefined);
    assert.strictEqual(pin?.flutterVersion, '3.32.8');
  });

  it('does not treat FVM state in the home folder as a project pin', () => {
    const home = path.resolve('/home/u');
    const io = memIo({ [`${home}/.fvm/version`]: '3.32.8' }, { home });
    assert.strictEqual(findFvmPin(path.join(home, 'src', 'app'), io), undefined);
  });
});

describe('comparePinWithResolution', () => {
  const sdkDir = path.resolve('/home/u/fvm/versions/3.32.8');
  const pin = { dir: '/p', sdkDir, dartVersion: '3.8.1', flutterVersion: '3.32.8' };
  const same = (p: string): string => p;

  it('flags generatorVersion and flutterRoot written by another SDK', () => {
    const config = JSON.stringify({ generatorVersion: '3.14.0', flutterRoot: pathToFileURL(path.resolve('/opt/flutter')).href });
    const m = comparePinWithResolution(pin, config, '3.32.8\n', same, 'linux');
    assert.strictEqual(m?.dart, '3.14.0');
    assert.strictEqual(m?.flutterRoot, path.resolve('/opt/flutter'));
    assert.strictEqual(m?.flutter, undefined);
  });

  it('agrees when the pinned SDK resolved the project', () => {
    const config = JSON.stringify({ generatorVersion: '3.8.1', flutterRoot: pathToFileURL(sdkDir).href });
    assert.strictEqual(comparePinWithResolution(pin, config, '3.32.8', same, 'linux'), undefined);
  });

  it('follows the .fvm/flutter_sdk link before comparing', () => {
    const link = path.resolve('/p/.fvm/flutter_sdk');
    const config = JSON.stringify({ generatorVersion: '3.8.1', flutterRoot: pathToFileURL(link).href });
    const realpath = (p: string): string => (path.resolve(p) === link ? sdkDir : p);
    assert.strictEqual(comparePinWithResolution(pin, config, undefined, realpath, 'linux'), undefined);
  });
});

describe('parseMinDartVersion', () => {
  it('reads the pubspec floor in caret, range, quoted and commented forms', () => {
    assert.strictEqual(parseMinDartVersion('environment:\n  sdk: ^3.8.0\n'), '3.8.0');
    assert.strictEqual(parseMinDartVersion('environment:\r\n  sdk: ">=2.17.0-0 <4.0.0"\r\n'), '2.17.0');
    assert.strictEqual(parseMinDartVersion("environment:\n  sdk: '>=3.1.0 <4.0.0' # c\n"), '3.1.0');
    assert.strictEqual(parseMinDartVersion('name: x\n'), undefined);
  });
});

describe('recommend: pubspec Dart floor (item 3)', () => {
  const base: ProjectFacts = { dartVersion: '3.14.0', minDartVersion: '3.8.0', locked: {}, inPubspec: true, pluginBlockDisabled: false };

  it('never says latestOk for a release the pubspec floor cannot run', async () => {
    const r = await recommend(base, REPORT_VERSIONS);
    assert.strictEqual(r.messageKey, K + 'needsNewerDart');
    assert.strictEqual(r.constraint, '^9.8.0');
    assert.strictEqual(r.messageParams.newest, '17.11.0');
    assert.strictEqual(r.messageParams.dart, '3.8.0');
  });

  it('still says latestOk when the floor admits the newest release', async () => {
    const r = await recommend({ ...base, minDartVersion: '3.11.0' }, REPORT_VERSIONS);
    assert.strictEqual(r.messageKey, K + 'latestOk');
  });
});

describe('recommend: FVM pin problems (items 1-2)', () => {
  const base: ProjectFacts = { dartVersion: '3.8.1', locked: {}, inPubspec: true, pluginBlockDisabled: false };

  it('pinned SDK not installed: no advice, route none', async () => {
    const r = await recommend({ ...base, dartVersion: undefined, fvm: { pinned: '3.32.8', installed: false } }, REPORT_VERSIONS);
    assert.strictEqual(r.messageKey, K + 'pinNotInstalled');
    assert.strictEqual(r.route, 'none');
    assert.strictEqual(r.constraint, '');
  });

  it('resolution mismatch: warning, route none, no upgrade fix', async () => {
    const r = await recommend({ ...base, fvm: { pinned: '3.32.8', installed: true, mismatch: { dart: '3.14.0' } } }, REPORT_VERSIONS);
    assert.strictEqual(r.messageKey, K + 'pinMismatch');
    assert.strictEqual(r.route, 'none');
    assert.deepStrictEqual(r.fixes.map((f) => f.key), [K + 'fixResolveWithPin']);
  });
});

describe('resolveProjectTool', () => {
  const pathDart = { command: 'dart', useShell: false, source: 'path' as const };

  it('uses the pinned SDK from the FVM cache when nothing else resolves', () => {
    const t = resolveProjectTool('/p', 'dart', {
      resolve: () => pathDart,
      findPin: () => ({ dir: '/p', pinned: '3.32.8', sdkDir: '/c/3.32.8' }),
      platform: 'linux',
    });
    assert.ok(t.ok && t.exe.command === path.join('/c/3.32.8', 'bin', 'cache', 'dart-sdk', 'bin', 'dart'));
  });

  it('refuses PATH when the pinned SDK is not installed', () => {
    const t = resolveProjectTool('/p', 'dart', { resolve: () => pathDart, findPin: () => ({ dir: '/p', pinned: '3.32.8' }), platform: 'linux' });
    assert.ok(!t.ok && t.reason.includes('3.32.8'));
  });

  it('keeps PATH for an unpinned project and a configured SDK as is', () => {
    assert.ok(resolveProjectTool('/p', 'dart', { resolve: () => pathDart, findPin: () => undefined, platform: 'linux' }).ok);
    const configured = { command: '/sdk/bin/dart', useShell: false, source: 'dart.sdkPath' as const };
    const t = resolveProjectTool('/p', 'dart', { resolve: () => configured, findPin: () => ({ dir: '/p' }), platform: 'linux' });
    assert.ok(t.ok && t.exe === configured);
  });
});

/** The fixture from the bug report's "Test to add" section, on a real temp dir. */
describe('bug report fixture: pinned 3.32.8, resolved by global 3.14.0', () => {
  function fixture(generator: string, flutterRoot: (sdk: string) => string): string {
    const root = tmp();
    const sdk = path.join(root, '.fvm', 'flutter_sdk');
    write(root, '.fvmrc', '{\n  "flutter": "3.32.8"\n}\n');
    write(sdk, 'bin/cache/dart-sdk/version', '3.8.1\n');
    write(sdk, 'version', '3.32.8\n');
    write(root, '.dart_tool/version', '3.32.8\n');
    write(root, '.dart_tool/package_config.json', JSON.stringify(
      { configVersion: 2, generatorVersion: generator, flutterRoot: pathToFileURL(flutterRoot(sdk)).href }, null, 2));
    write(root, 'pubspec.yaml', 'name: app\nenvironment:\n  sdk: ^3.8.0\n  flutter: ">=3.32.0"\ndev_dependencies:\n  saropa_lints: ^4.15.1\n');
    write(root, 'pubspec.lock', 'packages:\n  saropa_lints:\n    dependency: "direct dev"\n    source: hosted\n    version: "4.15.1"\n');
    return root;
  }
  const noFlutter = async (): Promise<string | null> => null;

  it('shows the pinned SDK, warns of the mismatch, never says "works with this project"', async () => {
    const globalFlutter = tmp();
    const root = fixture('3.14.0', () => globalFlutter);
    const facts = await readProjectFacts(root, noFlutter);
    assert.strictEqual(facts.dartVersion, '3.8.1');
    assert.strictEqual(facts.flutterVersion, '3.32.8');
    assert.strictEqual(facts.fvm?.mismatch?.dart, '3.14.0');
    assert.ok(facts.fvm?.mismatch?.flutterRoot);
    const rec = await recommend(facts, REPORT_VERSIONS);
    const html = buildCompatSection({ facts, rec, hasEdits: true, sources: locateFactSources(root) });
    assert.ok(!html.includes('works with this project'));
    assert.ok(html.includes('packages were resolved with a different Flutter'));
    assert.ok(/data-action="compatApply"[^>]*disabled/.test(html));
    assert.ok(html.includes('.fvmrc:2'));
  });

  it('once resolved with the pin: needsNewerDart with the newest compatible release', async () => {
    const root = fixture('3.8.1', (sdk) => sdk);
    const facts = await readProjectFacts(root, noFlutter);
    assert.strictEqual(facts.fvm?.mismatch, undefined);
    const rec = await recommend(facts, REPORT_VERSIONS);
    assert.strictEqual(rec.messageKey, K + 'needsNewerDart');
    assert.strictEqual(rec.constraint, '^9.8.0');
    const html = buildCompatSection({ facts, rec, hasEdits: true });
    assert.ok(!html.includes('works with this project'));
  });
});
