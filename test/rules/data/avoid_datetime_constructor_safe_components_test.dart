// Regression tests for `avoid_datetime_constructor` and
// `avoid_datetime_constructor_unvalidated`: calls that cannot roll over stay
// silent, and calls that can still report.
library;

import 'dart:io';

import 'package:saropa_lints/src/rules/data/json_datetime_rules.dart';
import 'package:saropa_lints/src/saropa_lint_rule.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _primary = 'avoid_datetime_constructor';
const String _unvalidated = 'avoid_datetime_constructor_unvalidated';

/// Wraps [body] in a function with the inputs the cases below use.
String _fn(String body) =>
    '''
const int k28 = 28;
const int k13 = 13;
void f(DateTime d, DateTime other, int y, int m, int day, int n, dynamic x) {
  $body
}''';

/// Cases for the primary rule that must stay silent.
final Map<String, String> _safe = <String, String>{
  'day omitted': _fn('final a = DateTime(d.year, d.month);'),
  'day omitted, mixed receivers': _fn(
    'final a = DateTime(d.year, other.month);',
  ),
  'int day offset': _fn('final a = DateTime(d.year, d.month, d.day + n);'),
  'negative int day offset': _fn(
    'final a = DateTime.utc(d.year, d.month, d.day - (n - 1) * 7);',
  ),
  'month arithmetic, day omitted': _fn(
    'final a = DateTime(d.year, d.month + 1);',
  ),
  'constant day on a DateTime month': _fn(
    'final a = DateTime(d.year, d.month, 15);',
  ),
  'year only': _fn('final a = DateTime(y); final b = DateTime.utc(y);'),
  'only year varies': _fn('final a = DateTime(y, 1, 4);'),
  'named consts': _fn(
    'final a = DateTime(d.year, DateTime.december, 31, 23, 59);',
  ),
  'leap year constant with DateTime month and day': _fn(
    'final a = DateTime(0, d.month, d.day);',
  ),
  'days-in-month idiom': _fn('final a = DateTime(y, m + 1, 0).day;'),
  'range-guarded month': _fn(
    'if (m < 1 || m > 12) return; final a = DateTime(y, m); '
    'final b = DateTime(y, m + 1); final c = DateTime(y, m, k28);',
  ),
  'reversed and split guards, throwing': _fn(
    'if (1 > m) throw StateError(""); if (m >= 13) { return; } '
    'final a = DateTime(y, m);',
  ),
  'guard in an enclosing block': _fn(
    'if (m < 1 || m > 12) return; if (n > 0) { final a = DateTime(y, m); }',
  ),
  'range-guarded day and hour': _fn(
    'if (day < 1 || day > 28 || n < 0 || n > 23) return; '
    'final a = DateTime(y, 2, day, n);',
  ),
  'implicit this getters': '''
extension B on DateTime {
  DateTime get a => DateTime(year, month, day);
  DateTime get b => DateTime(year, month);
  DateTime c(int k) => DateTime.utc(year, month, day - k);
  DateTime get e => DateTime(this.year, month, day);
}''',
};

/// Cases for the primary rule that must still report.
final Map<String, String> _unsafe = <String, String>{
  'raw components': _fn('final a = DateTime(y, m, day);'),
  'raw month, day omitted': _fn('final a = DateTime(y, m);'),
  'month arithmetic keeping the day': _fn(
    'final a = DateTime(d.year, d.month + 1, d.day);',
  ),
  'month arithmetic with day 31': _fn(
    'final a = DateTime(d.year, d.month + 1, 31);',
  ),
  'other year with DateTime month and day': _fn(
    'final a = DateTime(y, d.month, d.day);',
  ),
  'mixed receivers': _fn('final a = DateTime(d.year, other.month, d.day);'),
  'dynamic year': _fn('final a = DateTime(x);'),
  'dynamic day offset': _fn('final a = DateTime(d.year, d.month, d.day + x);'),
  'out-of-range const': _fn('final a = DateTime(y, k13, 1);'),
  'leap day with varying year': _fn('final a = DateTime(y, 2, 29);'),
  'raw time part': _fn('final a = DateTime(y, 1, 1, n);'),
  'days-in-month result used as a date': _fn(
    'final a = DateTime(y, m + 1, 0);',
  ),
  'guard that does not exit': _fn(
    'if (m < 1 || m > 12) print(m); final a = DateTime(y, m);',
  ),
  'one-sided guard': _fn('if (m > 12) return; final a = DateTime(y, m);'),
  'guard joined with &&': _fn(
    'if (m < 1 && m > 12) return; final a = DateTime(y, m);',
  ),
  'guard with bounds that are too wide': _fn(
    'if (m < 0 || m > 99) return; final a = DateTime(y, m);',
  ),
  'guard after the call': _fn(
    'final a = DateTime(y, m); if (m < 1 || m > 12) return;',
  ),
  'guarded variable written later': _fn(
    'if (m < 1 || m > 12) return; m += n; final a = DateTime(y, m);',
  ),
  'guarded day above 28': _fn(
    'if (day < 1 || day > 31) return; final a = DateTime(y, 2, day);',
  ),
};

/// Cases where the result lands in a local, so only the primary rule applies.
final Map<String, String> _intoLocal = <String, String>{
  'local reassignment': _fn('DateTime a; a = DateTime(y, m, day);'),
  'parameter reassignment': _fn('d = DateTime(y, m, day);'),
  'ternary initializer': _fn(
    'final a = n > 0 ? DateTime.utc(y, m, day) : DateTime(y, m, day);',
  ),
  'nested parenthesized ternary assignment': _fn(
    'DateTime a; a = n > 0 ? (n > 1 ? DateTime(y, m, day) : d) : d;',
  ),
};

/// Cases the unvalidated rule must still report.
final Map<String, String> _inline = <String, String>{
  'returned': 'DateTime f(int y, int m) { return DateTime(y, m); }',
  'property target': '''
class H { DateTime? when; }
void f(H h, int y, int m) { h.when = DateTime(y, m); }''',
  'field assigned by bare name': '''
class H { DateTime? when; void f(int y, int m) { when = DateTime(y, m); } }''',
  'compound assignment': _fn('DateTime? a; a ??= DateTime(y, m);'),
  'returned ternary':
      'DateTime f(bool c, int y, int m) { '
      'return c ? DateTime.utc(y, m) : DateTime(y, m); }',
  'ternary argument': _fn('print(n > 0 ? DateTime(y, m) : d);'),
};

/// Pins reported lines of the example fixture to its `expect_lint` markers.
Future<void> _expectFixtureLines(SaropaLintRule rule, String id) async {
  final String code = File(
    'example/lib/json_datetime/${id}_fixture.dart',
  ).readAsStringSync();
  final List<String> lines = code.split('\n');
  final Set<int> expected = <int>{
    // The marker sits on the line above the violation; lines are 1-based.
    for (int i = 0; i < lines.length; i++)
      if (lines[i].trim() == '// expect_lint: $id') i + 2,
  };
  expect(expected, isNotEmpty);

  final diagnostics = await runRuleResolved(rule, code);
  expect(diagnostics.map((d) => d.line).toSet(), expected);
}

void main() {
  AvoidDateTimeConstructorRule primary() => AvoidDateTimeConstructorRule();
  AvoidDateTimeConstructorUnvalidatedRule unvalidated() =>
      AvoidDateTimeConstructorUnvalidatedRule();

  for (final MapEntry<String, String> c in _safe.entries) {
    test('NO lint: ${c.key}', () async {
      expect(await reportedRuleCodes(primary(), c.value), isEmpty);
      // Same shapes returned directly must not trip the companion rule.
      expect(await reportedRuleCodes(unvalidated(), c.value), isEmpty);
    });
  }
  for (final MapEntry<String, String> c in _unsafe.entries) {
    test('LINT: ${c.key}', () async {
      expect(await reportedRuleCodes(primary(), c.value), contains(_primary));
    });
  }
  for (final MapEntry<String, String> c in _intoLocal.entries) {
    test('local target: ${c.key}', () async {
      expect(await reportedRuleCodes(primary(), c.value), contains(_primary));
      expect(await reportedRuleCodes(unvalidated(), c.value), isEmpty);
    });
  }
  for (final MapEntry<String, String> c in _inline.entries) {
    test('LINT unvalidated: ${c.key}', () async {
      expect(
        await reportedRuleCodes(unvalidated(), c.value),
        contains(_unvalidated),
      );
    });
  }

  // Arrow bodies were never covered by the companion rule; pinned so a change
  // to that scope is deliberate.
  test('unvalidated rule does not report an arrow body', () async {
    const String code = 'DateTime f(int y, int m) => DateTime(y, m);';
    expect(await reportedRuleCodes(unvalidated(), code), isEmpty);
    expect(await reportedRuleCodes(primary(), code), contains(_primary));
  });

  test('primary example fixture reports exactly its marked lines', () async {
    await _expectFixtureLines(primary(), _primary);
  });

  test('unvalidated example fixture reports exactly its marked lines', () {
    return _expectFixtureLines(unvalidated(), _unvalidated);
  });
}
