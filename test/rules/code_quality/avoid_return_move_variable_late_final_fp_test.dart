// False-positive regressions for avoid_ignoring_return_values,
// move_variable_closer_to_its_usage, prefer_late_final and no_equal_arguments.
// Each pairs the silent form with a near-miss that must still report.
library;

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

void main() {
  Future<int> count(SaropaLintRule rule, String code) async =>
      (await runRuleResolved(rule, code)).length;

  group('avoid_ignoring_return_values', () {
    const String binding =
        'class B { bool removeObserver(Object o) => true; '
        'bool detach(Object o) => true; } ';

    test('discarded removeObserver -> silent', () async {
      expect(
        await count(
          AvoidIgnoringReturnValuesRule(),
          '${binding}void f(B b) { b.removeObserver(b); }',
        ),
        0,
      );
    });

    test('other discarded bool -> reported', () async {
      expect(
        await count(
          AvoidIgnoringReturnValuesRule(),
          '${binding}void f(B b) { b.detach(b); }',
        ),
        1,
      );
    });
  });

  group('move_variable_closer_to_its_usage', () {
    String source(String second) =>
        '''
class N { bool get hasFocus => true; void requestFocus() {} }
class S {
  final N node = N();
  void setState(void Function() f) => f();
  void log() {}
  void f() {
    final had = node.hasFocus;
    $second
    log();
    log();
    if (had) node.requestFocus();
  }
}
''';

    test('state read before setState -> silent', () async {
      expect(
        await count(MoveVariableCloserToUsageRule(), source('setState(log);')),
        0,
      );
    });

    test('no setState in between -> reported', () async {
      expect(await count(MoveVariableCloserToUsageRule(), source('log();')), 1);
    });
  });

  group('prefer_late_final', () {
    Future<int> late_(String members) =>
        count(PreferLateFinalRule(), 'class P { late int v; $members }');

    test('single site in a repeatable method -> silent', () async {
      expect(await late_('void paint(int s) { if (s > 0) v = s; }'), 0);
    });

    test('loop inside initState -> silent', () async {
      expect(
        await late_('void initState() { for (var i = 0; i < 2; i++) v = i; }'),
        0,
      );
    });

    test('single site in initState -> reported', () async {
      expect(await late_('void initState() { v = 1; }'), 1);
    });

    test('single site in a constructor -> reported', () async {
      expect(await late_('P() { v = 1; }'), 1);
    });

    test('initializer only -> reported', () async {
      expect(
        await count(PreferLateFinalRule(), 'class P { late int v = 1; }'),
        1,
      );
    });

    // Regression: writes other than `v = x` / `this.v = x` were not counted,
    // so `late final` was offered for fields that are written again.
    for (final MapEntry<String, String> e in <String, String>{
      'postfix ++': 'void inc() { v++; }',
      'prefix --': 'void dec() { --v; }',
      'cascade write': 'void reset() { this..v = 2; }',
      'write through another instance': 'void copy(P o) { o.v = 3; }',
    }.entries) {
      test('initState plus ${e.key} -> silent', () async {
        expect(await late_('void initState() { v = 0; } ${e.value}'), 0);
      });
    }

    test('++ inside initState alone -> silent', () async {
      // The `++` reads the uninitialized field and writes it again; neither
      // is a one-time initialization the fix could rely on.
      expect(await late_('void initState() { v = 0; v++; }'), 0);
    });
  });

  group('no_equal_arguments', () {
    const String types =
        'class Alignment { const Alignment(double x, double y); } '
        'class AlignmentDirectional { '
        'const AlignmentDirectional(double s, double y); } ';

    for (final String name in <String>['Alignment', 'AlignmentDirectional']) {
      test('$name(d, d) -> silent', () async {
        expect(
          await count(
            NoEqualArgumentsRule(),
            '${types}f(double d) => $name(d, d);',
          ),
          0,
        );
      });
    }

    test('other callee with repeated value -> reported', () async {
      expect(
        await count(
          NoEqualArgumentsRule(),
          'void setPosition(double x, double y) {} '
          'void f(double v) { setPosition(v, v); }',
        ),
        1,
      );
    });
  });
}
