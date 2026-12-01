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
  // dart:async/dart:io are always imported so TimeoutException and the IO
  // exception types resolve to their real SDK types (an unresolved type
  // would be treated as narrow and hide the behavior under test).
  final diagnostics = await runRuleResolved(
    RequireCatchLoggingRule(),
    "import 'dart:async';\nimport 'dart:io';\n$code",
  );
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
      // Narrow, user-visible failure types stay exempt. `Exception` and IO
      // types moved to the "still fires" group below (too broad).
      'on TimeoutException': 'on TimeoutException { return s; }',
      'on StateError': 'on StateError { return s; }',
      'assignment plus return': "on FormatException { s = ''; return s; }",
      // Calls inside the returned expression are the fallback answer.
      'return with call in expression':
          'on FormatException { return (int.tryParse(s) ?? 0).toString(); }',
      'return null-ish literal': "on FormatException { return ''; }",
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
      // Broad types: one clause covers many unrelated failures, so a silent
      // fallback hides security-relevant errors (failed login, TLS reject).
      'on Exception': 'on Exception { return s; }',
      'on SocketException': 'on SocketException { return s; }',
      'on HandshakeException': 'on HandshakeException { return s; }',
      'on IOException': 'on IOException { return s; }',
      'on HttpException': 'on HttpException { return s; }',
      'on TlsException': 'on TlsException { return s; }',
      'on OSError': 'on OSError { return s; }',
      'narrow type plus unrelated call':
          'on FormatException { s.trim(); return s; }',
      // Deep call bypasses of the narrow-type exemption.
      'call in local declaration':
          'on FormatException { final x = s.trim(); return x; }',
      'call in nested block':
          'on FormatException { if (s.isEmpty) { s.trim(); } return s; }',
      'call on assignment right side':
          'on FormatException { s = s.trim(); return s; }',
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
    final diagnostics = await runRuleResolved(
      RequireCatchLoggingRule(),
      source,
    );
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
