/// Resolved-analyzer regression tests for `avoid_skipped_tests`: a skip gated
/// on the host or environment is intentional, an unconditional one is not.
library;

import 'package:saropa_lints/src/rules/testing/test_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Number of findings for a test file declaring [declarations] and one test
/// skipped with the expression [skip].
Future<int> _findings(String skip, {String declarations = ''}) async {
  final diags = await runRuleResolved(AvoidSkippedTestsRule(), '''
import 'dart:io';

void test(String name, void Function() body, {Object? skip}) {}
$declarations
void main() {
  test('computes total', () {}, skip: $skip);
}
''', fileStem: 'skip_gate_test');
  return diags.length;
}

void main() {
  group('avoid_skipped_tests does not report a gated skip', () {
    test('when the argument is a host check', () async {
      expect(await _findings('Platform.isWindows'), 0);
    });

    test('when a same-file function holds the host check', () async {
      expect(
        await _findings(
          "_root() ? 'running as root' : false",
          declarations:
              'bool _root() {\n  if (Platform.isWindows) return false;\n'
              '  return true;\n}',
        ),
        0,
      );
    });

    test('when a same-file getter delegates to another helper', () async {
      expect(
        await _findings(
          '_skipHere',
          declarations:
              'bool get _skipHere => _mac();\nbool _mac() => Platform.isMacOS;',
        ),
        0,
      );
    });
  });

  group('avoid_skipped_tests still reports an ungated skip', () {
    test('when the argument is a literal reason', () async {
      expect(await _findings("'flaky'"), 1);
    });

    test('when a same-file helper has no host check', () async {
      expect(
        await _findings(
          '_reason()',
          declarations: "String? _reason() => 'flaky';",
        ),
        1,
      );
    });

    test('when a recursive helper never reaches a host check', () async {
      expect(
        await _findings('_loop()', declarations: 'bool _loop() => _loop();'),
        1,
      );
    });

    test('when an unrelated same-named method holds the check', () async {
      expect(
        await _findings(
          '_gate()',
          declarations:
              'bool _gate() => true;\n'
              'class Other {\n  bool _gate() => Platform.isWindows;\n}',
        ),
        1,
      );
    });
  });
}
