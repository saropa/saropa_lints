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

  test('a real run keeps the UTF-8 BOM and places the fix as without it', () {
    // Reference: the same source fixed without a BOM.
    expect(runFix([]).exitCode, 0);
    final expected = mainFile.readAsBytesSync();
    mainFile.writeAsBytesSync([0xEF, 0xBB, 0xBF, ..._source.codeUnits]);
    final result = runFix([]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    final bytes = mainFile.readAsBytesSync();
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    // The writer applies the analyzer's offsets to the BOM-less text. If
    // the analyzer counted the BOM as a character, every edit would land
    // one character early; identical bytes after the BOM prove the two
    // agree on where offset 0 is.
    expect(bytes.skip(3).toList(), expected);
  });

  test(
    'a file that cannot be written makes the run exit 1',
    () {
      // Read-only fixture: the fix is computed but the write fails. Before,
      // the run still exited 0 and CI read a partial run as success.
      _setReadOnly(mainFile.path, readOnly: true);
      addTearDown(() => _setReadOnly(mainFile.path, readOnly: false));
      final result = runFix([]);
      expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout as String, contains('Failed to write 1 file(s).'));
      expect(mainFile.readAsStringSync(), _source);
    },
    // Root (uid 0) writes through read-only permissions, so the write would
    // succeed and the test would fail for a reason unrelated to the CLI.
    // Reported as skipped, with the reason, rather than passing vacuously.
    skip: _runningAsRoot()
        ? 'running as root: read-only permissions are not enforced'
        : false,
  );

  test('an unknown flag is a usage error, not a whole-project run', () {
    final result = runFix(['--no-such-flag']);
    expect(result.exitCode, 2);
    expect(mainFile.readAsStringSync(), _source);
  });
}

/// True on POSIX when the test process runs as root. Windows has no uid 0;
/// its read-only attribute binds administrators too, so it never skips.
bool _runningAsRoot() {
  if (Platform.isWindows) return false;
  try {
    final result = Process.runSync('id', ['-u']);
    return result.exitCode == 0 && (result.stdout as String).trim() == '0';
  } on ProcessException {
    // No `id` tool: assume an ordinary user; a root run then fails loudly
    // instead of being hidden.
    return false;
  }
}

/// Toggles the read-only attribute of [path] with the platform's own tool,
/// since dart:io has no portable permission setter.
void _setReadOnly(String path, {required bool readOnly}) {
  if (Platform.isWindows) {
    Process.runSync('attrib', [readOnly ? '+R' : '-R', path]);
  } else {
    Process.runSync('chmod', [readOnly ? '444' : '644', path]);
  }
}
