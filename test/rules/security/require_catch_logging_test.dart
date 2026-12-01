// Behavioral tests for `require_catch_logging`: runs the rule with full type
// resolution so the `on <Type>` clause is judged by its real type.
//
// Regression: bugs/require_catch_logging_false_positive_paramless_typed_catch_fallback.md
// (a narrow typed catch with no used exception variable that returned a
// fallback was reported).
library;

import 'dart:io';

import 'package:saropa_lints/src/rules/security/security_network_input_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Number of diagnostics the rule reports for [code].
Future<int> _count(String code) async {
  final diagnostics = await runRuleResolved(RequireCatchLoggingRule(), code);
  return diagnostics.length;
}

/// Wraps [catchClause] in a `String` function so each case only states the
/// clause under test.
String _wrap(String catchClause) =>
    '''
String f(String s) {
  try {
    return Uri.decodeComponent(s);
  } $catchClause
  return '';
}
''';

void main() {
  group('require_catch_logging narrow typed catch with control flow', () {
    // Each of these names a specific failure and answers it with control flow.
    const Map<String, String> good = <String, String>{
      'returns an identifier': 'on FormatException { return s; }',
      'returns a literal': "on NoSuchMethodError { return ''; }",
      'on Exception': 'on Exception { return s; }',
      'wildcard variable': 'on FormatException catch (_) { return s; }',
      'unused named variable': 'on FormatException catch (e) { return s; }',
    };

    for (final MapEntry<String, String> entry in good.entries) {
      test('silent: ${entry.key}', () async {
        expect(await _count(_wrap(entry.value)), 0);
      });
    }

    test('silent: continue and break in a loop', () async {
      expect(
        await _count('''
void f(List<String> items) {
  for (final item in items) {
    try {
      Uri.decodeComponent(item);
    } on FormatException {
      continue;
    }
    try {
      Uri.decodeComponent(item);
    } on FormatException {
      break;
    }
  }
}
'''),
        0,
      );
    });
  });

  group('require_catch_logging still fires', () {
    // Broad, untyped, empty, or fall-through catches remain swallows.
    const Map<String, String> bad = <String, String>{
      'on Object': 'on Object { return s; }',
      'on dynamic': 'on dynamic { return s; }',
      'on Error': 'on Error { return s; }',
      'alias of Object': 'on Anything { return s; }',
      'untyped, e discarded': "catch (e) { return ''; }",
      'empty typed body': 'on FormatException {}',
      'typed without control flow': 'on FormatException { s.trim(); }',
    };

    for (final MapEntry<String, String> entry in bad.entries) {
      test('reports: ${entry.key}', () async {
        // The alias declaration is harmless to cases that do not name it.
        expect(
          await _count('typedef Anything = Object;\n${_wrap(entry.value)}'),
          1,
        );
      });
    }
  });

  // The fixture's GOOD cases were never executed, which is how this bug went
  // unnoticed: run the rule over it and require every hit to be in a BAD case.
  test('fixture: only the _bad600* functions are reported', () async {
    final String source = File(
      'example/lib/security/require_catch_logging_fixture.dart',
    ).readAsStringSync();
    final diagnostics = await runRuleResolved(RequireCatchLoggingRule(), source);
    final List<String> lines = source.split('\n');
    // A top-level function header: unindented, with a name before `(`.
    final RegExp header = RegExp(r'^[^\s/].*?\b(_\w+)\(');
    final Set<String> reported = <String>{
      for (final d in diagnostics)
        lines
            .take(d.line)
            .toList()
            .reversed
            .map((String line) => header.firstMatch(line)?.group(1))
            .firstWhere((String? name) => name != null)!,
    };
    final Set<String> expected = <String>{
      for (final String line in lines)
        if (header.firstMatch(line)?.group(1) case final String name
            when name.startsWith('_bad600'))
          name,
    };
    expect(reported, expected);
  });
}
