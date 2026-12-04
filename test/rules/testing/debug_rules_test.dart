import 'dart:io';

import 'package:saropa_lints/src/rules/testing/debug_rules.dart';
import 'package:test/test.dart';
import '../../helpers/fixture_discovery.dart';
import '../../support/resolved_rule_harness.dart';

/// Wraps [body] in a function with local stand-ins for the Flutter symbols
/// (the example package has no Flutter dependency) and returns how many times
/// `avoid_unguarded_debug` fires.
Future<int> _unguardedCount(String body) async {
  final diags = await runRuleResolved(AvoidUnguardedDebugRule(), '''
const bool kReleaseMode = false;
void debugPrint(String message) {}

void run(bool verbose) {
$body
}
''');
  return diags.length;
}

/// Tests for 12 Debug lint rules.
///
/// Test fixtures: example/lib/debug/*
// Test-only print/debug patterns and fail helpers in example fixtures.
void main() {
  group('Debug Rules - Rule Instantiation', () {
    test('AlwaysFailRule (prefer_fail_test_case)', () {
      final rule = AlwaysFailRule();
      expect(rule.code.lowerCaseName, 'prefer_fail_test_case');
      expect(rule.code.problemMessage, contains('[prefer_fail_test_case]'));
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
    test('AvoidUnguardedDebugRule (avoid_unguarded_debug)', () {
      final rule = AvoidUnguardedDebugRule();
      expect(rule.code.lowerCaseName, 'avoid_unguarded_debug');
      expect(rule.code.problemMessage, contains('[avoid_unguarded_debug]'));
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
    test('GuardDebuggerAgainstTestEnvironmentRule '
        '(guard_debugger_against_test_environment)', () {
      final rule = GuardDebuggerAgainstTestEnvironmentRule();
      expect(
        rule.code.lowerCaseName,
        'guard_debugger_against_test_environment',
      );
      expect(
        rule.code.problemMessage,
        contains('[guard_debugger_against_test_environment]'),
      );
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
    test('PreferCommentingAnalyzerIgnoresRule', () {
      final rule = PreferCommentingAnalyzerIgnoresRule();
      expect(rule.code.lowerCaseName, 'prefer_commenting_analyzer_ignores');
      expect(
        rule.code.problemMessage,
        contains('[prefer_commenting_analyzer_ignores]'),
      );
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
    test('PreferDebugPrintRule (prefer_debug_print)', () {
      final rule = PreferDebugPrintRule();
      expect(rule.code.lowerCaseName, 'prefer_debug_print');
      expect(rule.code.problemMessage, contains('[prefer_debug_print]'));
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
    test('AvoidPrintInReleaseRule (avoid_print_in_release)', () {
      final rule = AvoidPrintInReleaseRule();
      expect(rule.code.lowerCaseName, 'avoid_print_in_release');
      expect(rule.code.problemMessage, contains('[avoid_print_in_release]'));
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
    test('RequireStructuredLoggingRule', () {
      final rule = RequireStructuredLoggingRule();
      expect(rule.code.lowerCaseName, 'require_structured_logging');
      expect(
        rule.code.problemMessage,
        contains('[require_structured_logging]'),
      );
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
    test('AvoidSensitiveInLogsRule (avoid_sensitive_in_logs)', () {
      final rule = AvoidSensitiveInLogsRule();
      expect(rule.code.lowerCaseName, 'avoid_sensitive_in_logs');
      expect(rule.code.problemMessage, contains('[avoid_sensitive_in_logs]'));
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
    test('RequireLogLevelForProductionRule', () {
      final rule = RequireLogLevelForProductionRule();
      expect(rule.code.lowerCaseName, 'require_log_level_for_production');
      expect(
        rule.code.problemMessage,
        contains('[require_log_level_for_production]'),
      );
      expect(rule.code.problemMessage.length, greaterThan(50));
      expect(rule.code.correctionMessage, isNotNull);
    });
  });

  group('avoid_unguarded_debug - kReleaseMode guards', () {
    // Each body holds exactly one debugPrint that release builds never reach.
    const silent = <String>[
      "if (kReleaseMode) return; debugPrint('a');",
      "if (kReleaseMode) { return; } verbose = true; debugPrint('a');",
      "if (kReleaseMode == true) return; debugPrint('a');",
      "if (false != kReleaseMode) return; debugPrint('a');",
      "if (kReleaseMode || verbose) return; debugPrint('a');",
      "if (!kReleaseMode) { debugPrint('a'); }",
      "if (!(kReleaseMode)) debugPrint('a');",
      "if (kReleaseMode == false) { debugPrint('a'); }",
      "if (kReleaseMode != true) { debugPrint('a'); }",
      "if (!kReleaseMode && verbose) { debugPrint('a'); }",
      "if (kReleaseMode) {} else { debugPrint('a'); }",
      "if (kReleaseMode) {} else debugPrint('a');",
      "if (!kReleaseMode) { if (verbose) { debugPrint('a'); } }",
      "if (kReleaseMode) return; [1].forEach((_) { debugPrint('a'); });",
    ];
    // Each body holds exactly one debugPrint that release builds can reach.
    const firing = <String>[
      "debugPrint('a');",
      "if (kReleaseMode) { debugPrint('a'); }",
      "if (!kReleaseMode) return; debugPrint('a');",
      "if (!kReleaseMode) {} else { debugPrint('a'); }",
      "if (kReleaseMode && verbose) return; debugPrint('a');",
      "if (!kReleaseMode || verbose) { debugPrint('a'); }",
      "if (kReleaseMode && verbose) {} else { debugPrint('a'); }",
      "if (kReleaseMode == false) return; debugPrint('a');",
      "debugPrint('a'); if (kReleaseMode) return;",
      "if (kReleaseMode) { verbose = true; } debugPrint('a');",
      "if (kReleaseMode) return; else {} debugPrint('a');",
      "if (verbose) { if (kReleaseMode) return; } debugPrint('a');",
    ];

    for (final body in silent) {
      test('silent: $body', () async {
        expect(await _unguardedCount(body), 0);
      });
    }
    for (final body in firing) {
      test('fires: $body', () async {
        expect(await _unguardedCount(body), 1);
      });
    }
  });

  group('Debug Rules - Fixture Verification', () {
    final fixtureDir = Directory('example/lib/debug');
    final fixtures = discoverFixtures(fixtureDir);
    test('fixture directory exists and is not empty', () {
      expect(fixtureDir.existsSync(), isTrue);

      expect(fixtures, isNotEmpty);
    });

    for (final fixture in fixtures) {
      test('$fixture fixture exists', () {
        final file = File('example/lib/debug/${fixture}_fixture.dart');

        expect(file.existsSync(), isTrue);
      });
    }
  });
}
