import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import { findEnvironmentLine, findPluginLocation, locateFactSources } from '../../compat/factSources';
import { buildCompatSection } from '../../compat/compatCardHtml';
import { hasPendingEdits } from '../../compat/compatController';

const PUBSPEC = [
  'name: app', // 0
  'environment:', // 1
  '  # comment', // 2
  '  sdk: ^3.9.0', // 3
  '  flutter: ">=3.35.0"', // 4
  'dependencies:', // 5
  '  flutter:', // 6
  '    sdk: flutter', // 7
  'dev_dependencies:', // 8
  '  saropa_lints: ^17.0.0', // 9
  '',
].join('\r\n');

const LOCK = [
  'packages:', // 0
  '  analyzer:', // 1
  '    source: hosted', // 2
  '    version: "14.7.0"', // 3
  '  saropa_lints:', // 4
  '    source: hosted', // 5
  '    version: "17.10.2"', // 6
  '',
].join('\n');

/** Temp project holding exactly the given relative files. */
function project(files: Record<string, string>): string {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'compat-src-'));
  for (const [rel, text] of Object.entries(files)) {
    const file = path.join(dir, rel);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, text);
  }
  return dir;
}

const shown = (root: string): Record<string, string> =>
  Object.fromEntries(locateFactSources(root).map((s) => [s.id, `${s.kind} ${s.display}`]));

describe('findEnvironmentLine', () => {
  it('finds the constraints inside environment only', () => {
    assert.strictEqual(findEnvironmentLine(PUBSPEC, 'sdk'), 3);
    assert.strictEqual(findEnvironmentLine(PUBSPEC, 'flutter'), 4);
  });
  it('ignores the flutter sdk dependency when there is no environment', () => {
    const text = 'dependencies:\n  flutter:\n    sdk: flutter\n';
    assert.strictEqual(findEnvironmentLine(text, 'sdk'), undefined);
    assert.strictEqual(findEnvironmentLine(text, 'flutter'), undefined);
  });
});

describe('findPluginLocation', () => {
  it('points at the version line', () => {
    const text = 'plugins:\n  saropa_lints:\n    version: "17.10.2"\n';
    assert.deepStrictEqual(findPluginLocation(text), { kind: 'location', line: 2 });
  });
  it('falls back to the entry, then the header, then the file top', () => {
    assert.deepStrictEqual(findPluginLocation('a: 1\nplugins:\n  saropa_lints:\n'), { kind: 'pluginNoVersion', line: 2 });
    assert.deepStrictEqual(findPluginLocation('a: 1\nplugins:\n  other: 1\n'), { kind: 'pluginNoEntry', line: 1 });
    assert.deepStrictEqual(findPluginLocation('# plugins:\nlinter:\n'), { kind: 'pluginNoBlock', line: 0 });
  });
});

describe('locateFactSources', () => {
  it('links every row to the file and line holding it', () => {
    const root = project({
      'pubspec.yaml': PUBSPEC,
      'pubspec.lock': LOCK,
      'analysis_options.yaml': 'plugins:\n  saropa_lints:\n    version: "17.10.2"\n',
      '.dart_tool/package_config.json': '{\n  "configVersion": 2,\n  "generatorVersion": "3.14.0"\n}\n',
      '.dart_tool/version': '3.50.1',
    });
    assert.deepStrictEqual(shown(root), {
      'dart.toolchain': 'dartToolchain .dart_tool/package_config.json:3',
      'flutter.toolchain': 'flutterToolchain .dart_tool/version:1',
      'dart.constraint': 'constraint pubspec.yaml:4',
      'flutter.constraint': 'constraint pubspec.yaml:5',
      'lockedSaropa.lock': 'location pubspec.lock:7',
      'lockedAnalyzer.lock': 'location pubspec.lock:4',
      'route.dependency': 'location pubspec.yaml:10',
      'plugin.options': 'location analysis_options.yaml:3',
      'route.plugin': 'location analysis_options.yaml:2',
    });
  });

  it('omits links whose file or line does not exist', () => {
    assert.deepStrictEqual(shown(project({ 'pubspec.yaml': 'name: app\n' })), {});
  });

  it('reads lock and .dart_tool from the workspace root for a member', () => {
    const ws = project({
      'pubspec.yaml': 'name: ws\nworkspace:\n  - pkg\n',
      'pubspec.lock': LOCK,
      'pkg/pubspec.yaml': 'name: a\nresolution: workspace\n',
    });
    assert.strictEqual(shown(path.join(ws, 'pkg'))['lockedAnalyzer.lock'], 'location ../pubspec.lock:4');
  });
});

describe('compat card links', () => {
  it('renders a link with the source id and no absolute path', () => {
    const root = project({ 'pubspec.lock': LOCK });
    const html = buildCompatSection({
      facts: { locked: { analyzer: '14.7.0' }, inPubspec: false, pluginBlockDisabled: false },
      sources: locateFactSources(root),
    });
    assert.ok(html.includes('data-action="compatOpen" data-source="lockedAnalyzer.lock"'));
    assert.ok(html.includes('pubspec.lock:4'));
    assert.ok(!html.includes(root));
  });
});

describe('hasPendingEdits', () => {
  const rec = (messageKey: string) => ({
    route: 'dependency' as const, constraint: '^17.10.2', pluginVersion: '17.10.2',
    messageKey, messageParams: {}, blockers: [], fixes: [], notes: [],
  });
  it('is false when already correct even though the constraint text differs', () => {
    const root = project({ 'pubspec.yaml': PUBSPEC });
    assert.strictEqual(hasPendingEdits(root, rec('compat.recommend.alreadyCorrect')), false);
    // Positive case: the same edit is offered when there is something to do.
    assert.strictEqual(hasPendingEdits(root, rec('compat.recommend.latestOk')), true);
  });
});
