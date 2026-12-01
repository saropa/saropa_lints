/// Builds a throwaway project with path dependencies for the usage counter
/// tests.
///
/// Written to a temp directory at test time instead of being checked in
/// under `test/`: checked-in sources importing `package:pkg_a` would fail
/// the repository's own `dart analyze`, which has no such package.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// A fixture on disk.
class UsageFixture {
  UsageFixture._(this.base);

  /// Temp directory holding the project and its dependencies.
  final Directory base;

  /// The project root (`<base>/app`).
  String get projectRoot => p.join(base.path, 'app');

  /// Writes [content] to [relative] under [projectRoot].
  void writeProjectFile(String relative, String content) =>
      _write(p.join(projectRoot, relative), content);

  /// Deletes the fixture.
  void dispose() => base.deleteSync(recursive: true);

  /// Creates the fixture: `pkg_a` (direct, re-exports `Helper` from
  /// `pkg_b`), `pkg_b` (transitive), `pkg_c` (direct but not fetched: in
  /// the lockfile, absent from `package_config.json`).
  static UsageFixture create() {
    final fixture = UsageFixture._(
      Directory.systemTemp.createTempSync('usage_fixture_'),
    );
    fixture._writeDependencies();
    fixture._writeProject();
    return fixture;
  }

  void _write(String path, String content) {
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  void _writeDependencies() {
    final a = p.join(base.path, 'pkg_a');
    final b = p.join(base.path, 'pkg_b');
    _write(p.join(b, 'pubspec.yaml'), 'name: pkg_b\n');
    _write(
      p.join(b, 'lib', 'pkg_b.dart'),
      'class Helper {\n'
      '  const Helper();\n'
      '  int twice(int x) => x * 2;\n'
      '}\n',
    );
    _write(p.join(a, 'pubspec.yaml'), 'name: pkg_a\n');
    _write(
      p.join(a, 'lib', 'pkg_a.dart'),
      "export 'src/widget.dart';\n"
      "export 'src/fns.dart';\n"
      "export 'package:pkg_b/pkg_b.dart' show Helper;\n",
    );
    _write(
      p.join(a, 'lib', 'extra.dart'),
      "export 'src/widget.dart' show Widget;\n",
    );
    _write(
      p.join(a, 'lib', 'src', 'widget.dart'),
      'class Widget {\n'
      '  Widget({this.label, this.flag = false});\n'
      '  Widget.named(String this.label) : flag = true;\n'
      '  final String? label;\n'
      '  final bool flag;\n'
      '  static const int defaultSize = 4;\n'
      '  int get count => 1;\n'
      '  void run({int times = 1}) {}\n'
      '}\n'
      '\n'
      'class Base {\n'
      '  void onEvent() {}\n'
      '}\n',
    );
    _write(
      p.join(a, 'lib', 'src', 'fns.dart'),
      "import 'widget.dart';\n"
      '\n'
      'int topFn({int? n}) => n ?? 0;\n'
      '\n'
      'extension WidgetX on Widget {\n'
      "  String get shout => '\${label}!';\n"
      '}\n',
    );
  }

  void _writeProject() {
    final root = projectRoot;
    _write(p.join(root, 'pubspec.yaml'), 'name: app\n');
    _write(
      p.join(root, 'pubspec.lock'),
      'packages:\n'
      '  pkg_a:\n'
      '    dependency: "direct main"\n'
      '    source: path\n'
      '    version: "1.2.0"\n'
      '  pkg_b:\n'
      '    dependency: transitive\n'
      '    source: path\n'
      '    version: "0.3.0"\n'
      '  pkg_c:\n'
      '    dependency: "direct main"\n'
      '    source: hosted\n'
      '    version: "0.1.0"\n',
    );
    _writePackageConfig();
    writeProjectFile(
      'lib/main.dart',
      "import 'package:pkg_a/pkg_a.dart';\n"
          '\n'
          'void main() {\n'
          "  final w = Widget(label: 'x', flag: true);\n"
          '  w.run(times: 2);\n'
          '  print(w.count + Widget.defaultSize);\n'
          '  print(topFn(n: 1));\n'
          '  print(w.shout);\n'
          '  print(const Helper().twice(2));\n'
          '}\n'
          '\n'
          'class MyBase extends Base {\n'
          '  @override\n'
          '  void onEvent() {}\n'
          '}\n',
    );
    writeProjectFile(
      'lib/models.g.dart',
      '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
          "import 'package:pkg_a/pkg_a.dart';\n"
          '\n'
          "Widget make() => Widget(label: 'g');\n",
    );
    writeProjectFile(
      'lib/uses_c.dart',
      "import 'package:pkg_c/pkg_c.dart';\n"
          '\n'
          'void useC() {}\n',
    );
    writeProjectFile(
      'test/main_test.dart',
      "import 'package:pkg_a/pkg_a.dart';\n"
          '\n'
          'void main() {\n'
          "  Widget.named('t');\n"
          '}\n',
    );
  }

  /// `package_config.json` with absolute `file:` URIs; `pkg_c` is left out
  /// on purpose so its import cannot resolve.
  void _writePackageConfig() {
    Map<String, Object?> entry(String name, String dir) => {
      'name': name,
      'rootUri': Uri.directory(dir).toString(),
      'packageUri': 'lib/',
      'languageVersion': '3.5',
    };
    final config = {
      'configVersion': 2,
      'packages': [
        entry('pkg_a', p.join(base.path, 'pkg_a')),
        entry('pkg_b', p.join(base.path, 'pkg_b')),
        entry('app', projectRoot),
      ],
    };
    _write(
      p.join(projectRoot, '.dart_tool', 'package_config.json'),
      jsonEncode(config),
    );
  }
}
