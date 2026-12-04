/// Tests for the `.vscode` checks misplaced_dart_launch_setting,
/// duplicate_json_keys and conflicting_extension_setting_namespaces. The
/// shared member-removal fix is in `member_removal_test.dart`. Every fixture
/// is synthetic.
library;

import 'package:saropa_lints/src/cli/config_audit/audit_finding.dart';
import 'package:saropa_lints/src/cli/config_audit/check_duplicate_keys.dart';
import 'package:saropa_lints/src/cli/config_audit/check_misplaced_launch.dart';
import 'package:saropa_lints/src/cli/config_audit/check_namespaces.dart';
import 'package:saropa_lints/src/cli/config_audit/jsonc_document.dart';
import 'package:saropa_lints/src/cli/config_audit/jsonc_parser.dart';
import 'package:test/test.dart';

import 'audit_test_support.dart';

const String _launch = '''
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "app (debug)",
      "type": "dart",
      "request": "launch",
      // keep this note
      "evaluateGettersInDebugViews": false,
      "sendLogsToClient": true,
      "program": "lib/main.dart"
    },
    {
      "name": "node thing",
      "type": "node",
      "sendLogsToClient": true
    }
  ],
  "compounds": [
    {"name": "both", "configurations": ["app (debug)"], "sendLogsToClient": 1}
  ]
}
''';

void main() {
  group('misplaced_dart_launch_setting', () {
    test('flags properties only in dart configurations', () {
      final List<AuditIssue> issues = checkMisplacedDartLaunchSettings(
        jsoncDoc(_launch, path: '.vscode/launch.json'),
        null,
      );
      expect(issues.map((AuditIssue i) => i.args['property']), <String>[
        'evaluateGettersInDebugViews',
        'sendLogsToClient',
      ]);
      expect(issues.first.args['setting'], 'dart.evaluateGettersInDebugViews');
      expect(issues.first.args['configuration'], 'app (debug)');
      expect(issues.first.message, contains('3.148.0'));
    });

    test('move has no fix unless settings.json already agrees', () {
      final JsoncDocument launch = jsoncDoc(_launch, path: 'l.json');
      final AuditIssue without = checkMisplacedDartLaunchSettings(
        launch,
        jsoncDoc('{"dart.evaluateGettersInDebugViews": true}'),
      ).first;
      expect(without.fix, isNull);
      final AuditIssue agreeing = checkMisplacedDartLaunchSettings(
        launch,
        jsoncDoc('{"dart.evaluateGettersInDebugViews": false}'),
      ).first;
      // Regression: the fix is only safe while settings.json agrees, so it
      // must name settings.json for the consumer to re-check before applying.
      expect(agreeing.fix!.dependsOn, <String>['.vscode/settings.json']);
      final String fixed = applyFix(_launch, agreeing.fix!);
      expect(fixed, isNot(contains('evaluateGettersInDebugViews')));
      expect(fixed, contains('// keep this note'));
      expect(() => parseJsonc(fixed), returnsNormally);
    });

    test('remove-only property carries a removal fix', () {
      final AuditIssue send = checkMisplacedDartLaunchSettings(
        jsoncDoc(_launch, path: 'l.json'),
        null,
      ).last;
      expect(send.messageKey, endsWith('.remove'));
      // Remove-only: safe regardless of settings.json.
      expect(send.fix!.dependsOn, isEmpty);
      final String fixed = applyFix(_launch, send.fix!);
      expect(
        fixed.indexOf('sendLogsToClient'),
        greaterThan(fixed.indexOf('node')),
      );
    });

    test('no findings without configurations or for clean configs', () {
      const String clean =
          '{"configurations": [{"type": "dart", "name": "x"}]}';
      expect(checkMisplacedDartLaunchSettings(jsoncDoc(clean), null), isEmpty);
      expect(checkMisplacedDartLaunchSettings(jsoncDoc('{}'), null), isEmpty);
    });
  });

  group('duplicate_json_keys', () {
    test('reports shadowed copies, nested objects included', () {
      const String text = '''
{
  "a": 1,
  "b": {"x": 1, "x": 2},
  "a": 2
}''';
      final List<AuditIssue> issues = checkDuplicateJsonKeys(jsoncDoc(text));
      expect(issues, hasLength(2));
      final AuditIssue top = issues.firstWhere(
        (AuditIssue i) => i.args['key'] == 'a',
      );
      expect(top.args['winnerLine'], '4');
      expect(top.args['valuesDiffer'], 'true');
      expect(top.severity, AuditSeverity.warning);
      final String fixed = applyFix(text, top.fix!);
      expect(parseJsonc(fixed).toDart(), parseJsonc(text).toDart());
    });

    test('equal duplicates are info; unique keys are clean', () {
      final List<AuditIssue> same = checkDuplicateJsonKeys(
        jsoncDoc('{"a": [1], "a": [1]}'),
      );
      expect(same.single.severity, AuditSeverity.info);
      expect(
        checkDuplicateJsonKeys(jsoncDoc('{"a": 1, "b": {"a": 1}}')),
        isEmpty,
      );
    });
  });

  group('conflicting_extension_setting_namespaces', () {
    test('equal legacy copy is info with a removal fix', () {
      const String text = '''
{
  "saropaLogCapture.enabled": true,
  "saropaCapture.enabled": true
}''';
      final AuditIssue issue = checkConflictingNamespaces(
        jsoncDoc(text),
      ).single;
      expect(issue.args['currentKey'], 'saropaCapture.enabled');
      expect(issue.severity, AuditSeverity.info);
      expect(
        applyFix(text, issue.fix!),
        '{\n  "saropaCapture.enabled": true\n}',
      );
    });

    test('differing legacy copy is a warning without a fix', () {
      final AuditIssue issue = checkConflictingNamespaces(
        jsoncDoc('{"saropaLogCapture.a": 1, "saropaCapture.a": 2}'),
      ).single;
      expect(issue.severity, AuditSeverity.warning);
      expect(issue.args['valuesDiffer'], 'true');
      expect(issue.fix, isNull);
    });

    test('legacy key without its current counterpart is not reported', () {
      expect(
        checkConflictingNamespaces(
          jsoncDoc('{"saropaLogCapture.a": 1, "saropaCapture.b": 1}'),
        ),
        isEmpty,
      );
    });
  });
}
