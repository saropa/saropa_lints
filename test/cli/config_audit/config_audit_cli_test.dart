/// End-to-end tests of the `config_audit` executable: exit codes and the
/// documented `--path ../dir` form, on synthetic temp projects. Split from
/// `config_audit_runner_test.dart` to keep each test file under the 200-line
/// limit; tagged slow because each case spawns `dart run`.
@Tags(<String>['slow'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/safe_delete.dart';
import 'audit_test_support.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('saropa_cfg_'));
  tearDown(() => safeDeleteDir(root));

  /// Runs the CLI in-process via `dart run` with [args].
  ProcessResult cli(List<String> args) => Process.runSync(
    Platform.resolvedExecutable,
    <String>['run', 'bin/config_audit.dart', ...args],
  );

  test('exit 1 with findings, 0 clean, 2 on bad flags', () {
    writeProjectFiles(root, kSampleProject);
    final ProcessResult found = cli(<String>[
      '--path',
      root.path,
      '--output',
      'json',
    ]);
    expect(found.exitCode, 1, reason: '${found.stderr}');
    expect(jsonDecode(found.stdout as String), isA<Map<String, Object?>>());
    final Directory empty = Directory(p.join(root.path, 'empty'))
      ..createSync();
    expect(cli(<String>['--path', empty.path]).exitCode, 0);
    expect(cli(<String>['--disable', 'nope']).exitCode, 2);
    expect(cli(<String>['--bogus']).exitCode, 2);
  });

  test('--path ../dir works and a skipped file exits 3', () {
    writeProjectFiles(root, <String, String>{
      'proj/.vscode/settings.json': '{"a": ',
    });
    final Directory here = Directory(p.join(root.path, 'here'))..createSync();
    // Absolute script path: the process runs from `here`, so the
    // project is reached only through the documented `..` form.
    final ProcessResult r =
        Process.runSync(Platform.resolvedExecutable, <String>[
          'run',
          p.join(Directory.current.path, 'bin', 'config_audit.dart'),
          '--path',
          '../proj',
          '--no-rate-prompt',
        ], workingDirectory: here.path);
    expect(r.exitCode, 3, reason: '${r.stdout}\n${r.stderr}');
    expect(r.stdout as String, contains('Skipped .vscode/settings.json'));
  });
}
