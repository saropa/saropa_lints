// Regression tests for avoid_stack_trace_in_production's dart:developer
// log() exemption in unresolved passes, where no element is available and the
// binding must be read from imports and local declarations.
//
// See plans/history/2026.12/2026.12.03/avoid_stack_trace_in_production_false_positive_unresolved_developer_log.md
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/rules/security/security_network_input_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';
import '../../support/syntactic_rule_harness.dart';

/// Wraps [call] in a catch block, preceded by [header] (imports and any
/// top-level declarations).
String _code(String header, String call, {String params = ''}) =>
    '''
$header

void decode($params) {
  try {
    int.parse('x');
  } on FormatException catch (e, stackTrace) {
    $call
  }
}
''';

/// A path outside this repository: the rule skips CLI and analyzer-plugin
/// packages, so a path inside saropa_lints would make every case pass.
final String _appPath = p.join(
  Directory.systemTemp.path,
  'saropa_stack_trace_app',
  'lib',
  'fixture.dart',
);

/// Number of diagnostics the rule reports on [code] without type resolution.
int _unresolved(String code) => runRuleSyntactic(
  AvoidStackTraceInProductionRule(),
  code,
  pathHint: _appPath,
).length;

const String _bare = "log('failed', error: e, stackTrace: stackTrace);";
const String _prefixed =
    "developer.log('failed', error: e, stackTrace: stackTrace);";
const String _import = "import 'dart:developer';";
const String _asDeveloper = "import 'dart:developer' as developer;";

void main() {
  group('unresolved: dart:developer log is exempt', () {
    final Map<String, String> cases = <String, String>{
      'bare import': _code(_import, _bare),
      'show log': _code("import 'dart:developer' show log;", _bare),
      'hide of another name': _code(
        "import 'dart:developer' hide inspect;",
        _bare,
      ),
      'prefixed': _code(_asDeveloper, _prefixed),
      'prefixed with show log': _code(
        "import 'dart:developer' as developer show log;",
        _prefixed,
      ),
      'dart:math beside it with log hidden': _code(
        "$_import\nimport 'dart:math' hide log;",
        _bare,
      ),
      'prefixed dart:math beside it': _code(
        "$_import\nimport 'dart:math' as math;",
        _bare,
      ),
      'unrelated class declares log': _code(
        '$_import\nclass Other { void log(String m) {} }',
        _bare,
      ),
      'unrelated function has a log parameter': _code(
        '$_import\nvoid other(int log) {}',
        _bare,
      ),
      'function type names a parameter log': _code(
        _import,
        _bare,
        params: 'void Function(int log)? cb',
      ),
    };
    cases.forEach((String name, String code) {
      test(name, () => expect(_unresolved(code), 0));
    });
  });

  group('unresolved: other log calls are still reported', () {
    final Map<String, String> cases = <String, String>{
      'no import': _code('', _bare),
      'locally declared top-level log': _code(
        '$_import\nvoid log(String m, {Object? error, Object? stackTrace}) {}',
        _bare,
      ),
      'local function log': _code(
        _import,
        'void log(String m, {Object? stackTrace}) {}\n'
        "    log('failed', stackTrace: stackTrace);",
      ),
      'parameter named log': _code(_import, _bare, params: 'Function log'),
      'enclosing class member log':
          '''
$_import

class Decoder {
  void log(String m, {Object? error, Object? stackTrace}) {}

  void decode(Object e, StackTrace stackTrace) {
    $_bare
  }
}
''',
      'hide log': _code("import 'dart:developer' hide log;", _bare),
      'show of another name': _code(
        "import 'dart:developer' show inspect;",
        _bare,
      ),
      'prefix-only import, bare call': _code(_asDeveloper, _bare),
      'other library shows log': _code(
        "$_import\nimport 'package:x/logger.dart' show log;",
        _bare,
      ),
      'other library under the prefix': _code(
        "import 'package:x/logger.dart' as developer;",
        _prefixed,
      ),
      'prefix shared with another library': _code(
        "$_asDeveloper\nimport 'package:x/logger.dart' as developer;",
        _prefixed,
      ),
      'unknown target': _code(
        _import,
        "logger.log('failed', stackTrace: stackTrace);",
      ),
      'local variable shadows the prefix': _code(
        _asDeveloper,
        'final developer = Logger();\n    $_prefixed',
      ),
      'arguments that do not fit dart:developer': _code(
        _import,
        'log(e, stackTrace);',
      ),
      'print next to the import': _code(_import, 'print(stackTrace);'),
    };
    cases.forEach((String name, String code) {
      test(name, () => expect(_unresolved(code), 1));
    });
  });

  group('resolved pass agrees with the unresolved pass', () {
    test('show log is exempt', () async {
      final diagnostics = await runRuleResolved(
        AvoidStackTraceInProductionRule(),
        _code("import 'dart:developer' show log;", _bare),
      );
      expect(diagnostics, isEmpty);
    });

    test('locally declared log is reported', () async {
      final diagnostics = await runRuleResolved(
        AvoidStackTraceInProductionRule(),
        _code(
          'void log(String m, {Object? error, Object? stackTrace}) {}',
          _bare,
        ),
      );
      expect(diagnostics, hasLength(1));
    });
  });
}
