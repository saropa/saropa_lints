/**
 * Pure helpers behind "Scan with latest engine": version gating, SDK path
 * resolution and argv shape (project root must be the first positional token).
 */
import * as assert from 'node:assert';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import {
  buildEngineActivateArgs,
  buildEngineScanArgs,
  isDartNewEnough,
  projectNeedsExternalEngine,
  readProjectDartVersion,
  parseDartVersion,
  resolveEngineDart,
} from '../../externalEngine/externalEngine';

describe('parseDartVersion', () => {
  it('reads major.minor from `dart --version` output', () => {
    assert.deepStrictEqual(parseDartVersion('Dart SDK version: 3.14.0 (stable) on "windows_x64"'), [3, 14]);
    assert.deepStrictEqual(parseDartVersion('Dart SDK version: 3.8.1 (stable)'), [3, 8]);
  });
  it('is undefined for unrelated output', () => {
    assert.strictEqual(parseDartVersion('command not found'), undefined);
  });
});

describe('isDartNewEnough', () => {
  it('requires Dart 3.11+', () => {
    assert.strictEqual(isDartNewEnough([3, 10]), false);
    assert.strictEqual(isDartNewEnough([3, 8]), false);
    assert.strictEqual(isDartNewEnough([3, 11]), true);
    assert.strictEqual(isDartNewEnough([4, 0]), true);
  });
});

describe('resolveEngineDart', () => {
  it('uses the configured SDK root, no shell', () => {
    const r = resolveEngineDart('/sdk/dart-3.14', 'linux');
    assert.deepStrictEqual(r, { command: path.join('/sdk/dart-3.14', 'bin', 'dart'), useShell: false });
  });
  it('uses dart.exe on Windows', () => {
    assert.ok(resolveEngineDart('C:/sdk', 'win32').command.endsWith('dart.exe'));
  });
  it('falls back to PATH dart; shell only on Windows', () => {
    assert.deepStrictEqual(resolveEngineDart('  ', 'win32'), { command: 'dart', useShell: true });
    assert.deepStrictEqual(resolveEngineDart(undefined, 'linux'), { command: 'dart', useShell: false });
  });
});

describe('engine argv', () => {
  it('activates saropa_lints globally', () => {
    assert.deepStrictEqual(buildEngineActivateArgs(), ['pub', 'global', 'activate', 'saropa_lints']);
  });
  it('puts the project root immediately after the scan target', () => {
    const a = buildEngineScanArgs('D:/p', 'essential');
    assert.strictEqual(a[a.indexOf('saropa_lints:scan') + 1], 'D:/p');
    assert.ok(a.includes('--format') && a.includes('json'));
    assert.ok(!a.includes('--no-pub'));
  });
});

/** Writes a project with the given pubspec, optional generatorVersion and optional Flutter `.dart_tool/version`. */
function makeProject(opts: { flutter: boolean; generator?: string; versionFile?: string }): string {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'saropa-engine-'));
  fs.writeFileSync(
    path.join(root, 'pubspec.yaml'),
    // Flutter projects declare the SDK dependency; pure Dart ones do not.
    opts.flutter ? 'name: app\ndependencies:\n  flutter:\n    sdk: flutter\n' : 'name: app\ndependencies:\n  http: ^1.0.0\n',
  );
  fs.mkdirSync(path.join(root, '.dart_tool'));
  if (opts.generator) {
    fs.writeFileSync(path.join(root, '.dart_tool', 'package_config.json'), JSON.stringify({ generatorVersion: opts.generator }));
  }
  if (opts.versionFile) fs.writeFileSync(path.join(root, '.dart_tool', 'version'), opts.versionFile);
  return root;
}

/** Runs [body] with a project dir and always removes it. */
function withProject(opts: Parameters<typeof makeProject>[0], body: (root: string) => void): void {
  const root = makeProject(opts);
  try {
    body(root);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
}

describe('readProjectDartVersion / projectNeedsExternalEngine', () => {
  it('Flutter 3.35 on Dart 3.5 needs the external engine (Flutter number is not a Dart version)', () => {
    withProject({ flutter: true, generator: '3.5.4', versionFile: '3.35.0' }, (root) => {
      const v = readProjectDartVersion(root);
      assert.deepStrictEqual(v, [3, 5]);
      assert.strictEqual(projectNeedsExternalEngine(v), true);
    });
  });
  it('Flutter project resolved with Dart 3.11+ does not need it', () => {
    withProject({ flutter: true, generator: '3.11.0', versionFile: '3.41.0' }, (root) => {
      const v = readProjectDartVersion(root);
      assert.deepStrictEqual(v, [3, 11]);
      assert.strictEqual(projectNeedsExternalEngine(v), false);
    });
  });
  it('pure Dart project uses its generatorVersion', () => {
    withProject({ flutter: false, generator: '3.8.1' }, (root) => {
      const v = readProjectDartVersion(root);
      assert.deepStrictEqual(v, [3, 8]);
      assert.strictEqual(projectNeedsExternalEngine(v), true);
    });
  });
  it('no generatorVersion: undefined, so nothing is flagged, even with a Flutter .dart_tool/version', () => {
    // Prior behavior (no files at all) was also undefined; the only change is that a
    // lone Flutter version file is no longer misread as a Dart version.
    withProject({ flutter: true, versionFile: '3.35.0' }, (root) => {
      assert.strictEqual(readProjectDartVersion(root), undefined);
    });
    withProject({ flutter: false }, (root) => {
      assert.strictEqual(readProjectDartVersion(root), undefined);
      assert.strictEqual(projectNeedsExternalEngine(readProjectDartVersion(root)), false);
    });
  });
  it('does not flag Dart 3.14 or an unknown version', () => {
    assert.strictEqual(projectNeedsExternalEngine([3, 14]), false);
    assert.strictEqual(projectNeedsExternalEngine(undefined), false);
  });
});
