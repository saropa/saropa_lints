/// Tests for the shared member-removal fix used by the `.vscode` checks:
/// comma handling and refusal whenever a comment would be deleted. Split
/// from `vscode_checks_test.dart` to keep each test file under the 200-line
/// limit. Every fixture is synthetic.
library;

import 'package:saropa_lints/src/cli/config_audit/audit_finding.dart';
import 'package:saropa_lints/src/cli/config_audit/check_namespaces.dart';
import 'package:test/test.dart';

import 'audit_test_support.dart';

void main() {
  group('member removal fix', () {
    test('last member without trailing comma removes the previous comma', () {
      const String text =
          '{\n  "saropaCapture.a": 1,\n  "saropaLogCapture.a": 1\n}';
      final AuditIssue issue = checkConflictingNamespaces(
        jsoncDoc(text),
      ).single;
      expect(applyFix(text, issue.fix!), '{\n  "saropaCapture.a": 1\n}');
    });

    test('no fix when a comment would be deleted', () {
      const String text =
          '{"saropaCapture.a": 1, // why\n "saropaLogCapture.a": 1}';
      final AuditIssue issue = checkConflictingNamespaces(
        jsoncDoc(text),
      ).single;
      expect(issue.fix, isNull);
    });

    // Regression: the key-to-value span was deleted without a comment check.
    test('no fix when a comment sits between key and value', () {
      const String text =
          '{"saropaCapture.a": 1,\n "saropaLogCapture.a": /* why */ 1}';
      final List<AuditIssue> issues = checkConflictingNamespaces(
        jsoncDoc(text),
      );
      expect(issues.single.fix, isNull);
    });

    // Regression: comments inside an object/array value were deleted with
    // the member, because only the key-to-value gap was scanned.
    test('no fix when the removed value contains a comment', () {
      const String text =
          '{"saropaCapture.a": {"x": 1},\n'
          ' "saropaLogCapture.a": {// why\n "x": 1}}';
      expect(checkConflictingNamespaces(jsoncDoc(text)).single.fix, isNull);
      const String block =
          '{"saropaCapture.a": [1],\n "saropaLogCapture.a": [/* why */ 1]}';
      expect(checkConflictingNamespaces(jsoncDoc(block)).single.fix, isNull);
    });

    test('slashes inside string values do not block the fix', () {
      const String text =
          '{"saropaCapture.a": {"p": "lib/**"},\n'
          ' "saropaLogCapture.a": {"p": "lib/**"}}';
      final AuditIssue issue = checkConflictingNamespaces(
        jsoncDoc(text),
      ).single;
      expect(
        applyFix(text, issue.fix!),
        '{"saropaCapture.a": {"p": "lib/**"}}',
      );
    });
  });
}
