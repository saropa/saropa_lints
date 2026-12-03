/// End-to-end tests for `dart run saropa_lints fix` (bin/fix.dart): the
/// dry run lists the fix without writing, and a real run writes it.
///
/// Why end-to-end: the CLI's value is the whole chain (config -> resolved
/// scan -> first fix per finding -> overlap plan -> file write), and the
/// dry-run promise ("no file changes") can only be checked on disk.
@Timeout(Duration(minutes: 4))
@Tags(['slow'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/safe_delete.dart';

/// Rule with a real fix the fixture triggers once.
const _rule = 'prefer_logger_over_print';

/// Fixture source: one `print()` call.
const _source = "void f() {\n  print('a');\n}\n";

void main() {
  late Directory dir;
  late String project;
  late File mainFile;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('saropa_fix_cli_');
    project = dir.resolveSymbolicLinksSync();
    File(
      p.join(project, 'pubspec.yaml'),
    ).writeAsStringSync("name: t\nenvironment:\n  sdk: '>=3.0.0 <4.0.0'\n");
    File(
      p.join(project, 'analysis_options.yaml'),
    ).writeAsStringSync('saropa_lints:\n  tier: pedantic\n');
    mainFile = File(p.join(project, 'lib', 'main.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(_source);
  });

  tearDown(() => safeDeleteDir(dir));

  /// Runs bin/fix.dart against the fixture with [extra] arguments.
  ProcessResult runFix(List<String> extra) {
    final root = Directory.current.path;
    return Process.runSync(Platform.resolvedExecutable, [
      '--packages=${p.join(root, '.dart_tool', 'package_config.json')}',
      p.join(root, 'bin', 'fix.dart'),
      project,
      '--tier',
      'pedantic',
      '--rule',
      _rule,
      ...extra,
    ]);
  }

  test('--dry-run lists the fix and leaves the file unchanged', () {
    final result = runFix(['--dry-run']);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout as String, contains('Would apply'));
    expect(result.stdout as String, contains(_rule));
    expect(mainFile.readAsStringSync(), _source);
  });

  test('a real run writes the fix', () {
    final result = runFix([]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout as String, contains('Wrote 1 file(s).'));
    expect(mainFile.readAsStringSync(), isNot(_source));
  });

  test('an unknown flag is a usage error, not a whole-project run', () {
    final result = runFix(['--no-such-flag']);
    expect(result.exitCode, 2);
    expect(mainFile.readAsStringSync(), _source);
  });
}
