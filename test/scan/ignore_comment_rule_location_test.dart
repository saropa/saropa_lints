/// Pins the reported LINE of the two line-scanning ignore-comment rules,
/// `document_analyzer_ignore_rationale` and `duplicate_ignore_comment`.
///
/// Both walk `content.split('\n')` with a 0-based index and convert it to an
/// offset with `LineInfo.getOffsetOfLine`, which is also 0-based. They passed
/// `i + 1`, so every finding landed on the line BELOW the offending comment
/// (the code it governs), and a comment on the file's last line threw. See
/// bugs/document_analyzer_ignore_rationale_wrong_location_off_by_one.md.
///
/// Runs the real rules through [ScanRunner] (the same path the scan CLI uses)
/// so the assertion is on the emitted diagnostic, not on a copied regex.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/scan/scan_diagnostic.dart';
import 'package:saropa_lints/src/scan/scan_runner.dart';
import 'package:test/test.dart';

const String _rationale = 'document_analyzer_ignore_rationale';
const String _duplicate = 'duplicate_ignore_comment';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ignore_rule_location_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// Writes [content] to a non-`_fixture` file (fixture names are skipped by
  /// the engine) and returns the diagnostics of [rule] only.
  List<ScanDiagnostic> scan(String rule, String content) {
    final path = p.join(tempDir.path, 'lib', 'sample.dart');
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    final result = ScanRunner(
      targetPath: tempDir.path,
      dartFiles: [path],
      enabledRuleNames: {rule},
      maxIssues: 0,
      messageSink: (_) {},
    ).run();
    expect(result, isNotNull);
    return result!.where((d) => d.ruleName == rule).toList();
  }

  group(_rationale, () {
    test('reports the bare ignore on its own line, not the line below', () {
      final found = scan(_rationale, '''
// ignore: some_rule
final x = 1;
''');
      expect(found.map((d) => d.line), [1]);
    });

    test('a documented ignore stays silent', () {
      final found = scan(_rationale, '''
// ignore: dead_code -- kept for the fixture
void _documentedIgnore() {}
''');
      expect(found, isEmpty);
    });

    test('a bare ignore on the last line (no newline) is reported there', () {
      // `i + 1` overran LineInfo here and threw instead of reporting.
      final found = scan(_rationale, 'final x = 1;\n// ignore: some_rule');
      expect(found.map((d) => d.line), [2]);
    });
  });

  group(_duplicate, () {
    test('reports the duplicate on the comment line, not the line below', () {
      final found = scan(_duplicate, '''
final x = 1;
// ignore: a_rule, a_rule
final y = 2;
''');
      expect(found.map((d) => d.line), [2]);
    });
  });
}
