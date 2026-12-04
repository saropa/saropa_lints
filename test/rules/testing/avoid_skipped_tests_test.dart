/// Regression tests for `avoid_skipped_tests`: a skip whose value the host or
/// environment decides is intentional; an unconditional one, or one that only
/// mentions the host, is not. Each case runs resolved (IDE plugin) and
/// syntactic (default scan), because identifier following differs between
/// the two.
library;

import 'package:saropa_lints/src/rules/testing/test_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';
import '../../support/syntactic_rule_harness.dart';

/// A test file declaring [declarations] and one test skipped with [skip].
/// [body] is placed in `main` before the test call (for locals).
String _source(String skip, String declarations, String body) =>
    '''
import 'dart:io';

void test(String name, void Function() body, {Object? skip}) {}
$declarations
void main() {
$body
  test('computes total', () {}, skip: $skip);
}
''';

/// Resolved findings for [skip].
Future<int> _resolved(
  String skip, {
  String declarations = '',
  String body = '',
}) async {
  final diags = await runRuleResolved(
    AvoidSkippedTestsRule(),
    _source(skip, declarations, body),
    fileStem: 'skip_gate_test',
  );
  return diags.length;
}

/// Syntactic (unresolved) findings for [skip].
int _syntactic(String skip, {String declarations = '', String body = ''}) =>
    runRuleSyntactic(
      AvoidSkippedTestsRule(),
      _source(skip, declarations, body),
      pathHint: 'test/skip_gate_test.dart',
    ).length;

/// One case: a skip expression plus the declarations it relies on.
typedef _Case = ({String skip, String declarations, String body});

_Case _c(String skip, {String declarations = '', String body = ''}) =>
    (skip: skip, declarations: declarations, body: body);

/// The helper from test/bin/fix_cli_test.dart, verbatim in shape: a POSIX
/// root check whose `return false` is decided by `Platform.isWindows`.
const String _runningAsRoot = '''
/// Doc comment only; [Platform.isWindows] here must not matter.
bool _runningAsRoot() {
  if (Platform.isWindows) return false;
  try {
    final result = Process.runSync('id', ['-u']);
    return result.exitCode == 0 && (result.stdout as String).trim() == '0';
  } on ProcessException {
    return false;
  }
}
''';

/// Gated skips: neither mode reports them.
final Map<String, _Case> _exempt = <String, _Case>{
  'inline host check': _c('Platform.isWindows'),
  'negated host check': _c('!Platform.isLinux'),
  'host check selecting a reason or null': _c(
    "Platform.isWindows ? 'reason' : null",
  ),
  'operatingSystem comparison': _c("Platform.operatingSystem == 'linux'"),
  'environment variable presence': _c("Platform.environment['CI'] != null"),
  'environment variable value': _c("Platform.environment['SKIP_GOLDEN']"),
  'fromEnvironment const': _c(
    '!_shots',
    declarations: "const bool _shots = bool.fromEnvironment('SHOTS');",
  ),
  'inline const fromEnvironment': _c("!const bool.fromEnvironment('SHOTS')"),
  'two disjoint host checks': _c('Platform.isWindows || Platform.isMacOS'),
  'host check and an unknown flag': _c(
    'Platform.isWindows && _flag',
    declarations: 'bool _flag = true;',
  ),
  'fix_cli_test _runningAsRoot helper': _c(
    "_runningAsRoot()\n      ? 'running as root: not enforced'\n      : false",
    declarations: _runningAsRoot,
  ),
  'getter delegating to a helper': _c(
    '_skipHere',
    declarations:
        'bool get _skipHere => _mac();\nbool _mac() => Platform.isMacOS;',
  ),
  'top-level final': _c(
    '_win',
    declarations: 'final bool _win = Platform.isWindows;',
  ),
  'local final': _c('win', body: '  final win = Platform.isWindows;'),
  'static final': _c(
    'Hosts.win',
    declarations:
        'class Hosts {\n  static final bool win = Platform.isWindows;\n}',
  ),
  // Environment values reached through a variable or helper.
  'compared fromEnvironment const': _c(
    "mode != 'full'",
    declarations: "const mode = String.fromEnvironment('MODE');",
  ),
  'compared operatingSystem final': _c(
    "os == 'linux'",
    declarations: 'final os = Platform.operatingSystem;',
  ),
  'isEmpty of a fromEnvironment const': _c(
    'dir.isEmpty',
    declarations: "const dir = String.fromEnvironment('DIR');",
  ),
  'helper returning an environment variable': _c(
    '_ci() == null',
    declarations: "String? _ci() => Platform.environment['CI'];",
  ),
  'lookup in a final environment map': _c(
    "env['CI'] != null",
    declarations: 'final env = Platform.environment;',
  ),
  // A null assertion on a lookup keeps it an environment value.
  'isEmpty of a null-asserted lookup': _c("Platform.environment['X']!.isEmpty"),
  'comparison of a null-asserted lookup': _c(
    "Platform.environment['X']! == 'y'",
  ),
  // Guard-clause helpers: the fall-through value is reached only on hosts
  // where the guard does not fire.
  'guard clause returning a reason, else null': _c(
    '_noSymlinks()',
    declarations:
        'String? _noSymlinks() {\n'
        "  if (Platform.isWindows) return 'no symlinks';\n"
        '  return null;\n}',
  ),
  'guard clause returning true, else false': _c(
    '_onLinux()',
    declarations:
        'bool _onLinux() {\n'
        '  if (Platform.isLinux) return true;\n'
        '  return false;\n}',
  ),
  // Two different conjunctions sharing a flag are not a tautology.
  'disjunction of conjunctions sharing a flag': _c(
    '(Platform.isWindows && ci) || (Platform.isMacOS && ci)',
    declarations: "const ci = bool.fromEnvironment('CI');",
  ),
};

/// Ungated skips: both modes report them.
final Map<String, _Case> _reported = <String, _Case>{
  'literal reason': _c("'flaky'"),
  'always-true disjunction': _c('true || Platform.isWindows'),
  'host tautology': _c('Platform.isWindows || !Platform.isWindows'),
  // As the skip value itself, a null-asserted lookup is never null.
  'null-asserted lookup as the skip value': _c("Platform.environment['X']!"),
  'nested host tautology': _c(
    'Platform.isLinux || (ci || !Platform.isLinux)',
    declarations: "const ci = bool.fromEnvironment('CI');",
  ),
  'parameter shadowing a gated outer final': _c(
    '_f(true)',
    declarations:
        'final force = Platform.isWindows;\n'
        'bool _f(bool force) => force;',
  ),
  'helper whose guard condition is a contradiction': _c(
    '_never()',
    declarations:
        'bool _never() {\n'
        '  if (Platform.isWindows && !Platform.isWindows) return false;\n'
        '  return true;\n}',
  ),
  'host value interpolated into the reason': _c(
    "'flaky on \${Platform.operatingSystem}'",
  ),
  'host check choosing between two reasons': _c(
    "Platform.isWindows ? 'a' : 'b'",
  ),
  'environment value with an always-set fallback': _c(
    "Platform.environment['X'] ?? 'always'",
  ),
  'property of a host value that is always true': _c(
    'Platform.operatingSystem.isNotEmpty',
  ),
  'helper that reads the host but always returns true': _c(
    '_c()',
    declarations:
        'bool _c() {\n  print(Platform.operatingSystem);\n  return true;\n}',
  ),
  'helper whose host check is only in its doc comment': _c(
    '_d()',
    declarations: '/// See [Platform.isWindows].\nbool _d() => true;',
  ),
  'helper without a host check': _c(
    '_reason()',
    declarations: "String? _reason() => 'flaky';",
  ),
  'recursive helper': _c('_loop()', declarations: 'bool _loop() => _loop();'),
  'unrelated same-named method': _c(
    '_gate()',
    declarations:
        'bool _gate() => true;\n'
        'class Other {\n  bool _gate() => Platform.isWindows;\n}',
  ),
  'dynamic receiver with an unrelated same-named getter': _c(
    'cfg.reason',
    declarations:
        'dynamic cfg;\n'
        'class O {\n  bool get reason => Platform.isWindows;\n}',
  ),
  'mutable variable': _c('win', body: '  var win = Platform.isWindows;'),
  'local shadowing a gated top-level const': _c(
    '_shots',
    declarations: "const bool _shots = bool.fromEnvironment('SHOTS');",
    body: '  const bool _shots = true;',
  ),
};

void main() {
  for (final MapEntry<String, _Case> e in _exempt.entries) {
    final _Case c = e.value;
    group('avoid_skipped_tests does not report: ${e.key}', () {
      test('resolved', () async {
        expect(
          await _resolved(c.skip, declarations: c.declarations, body: c.body),
          0,
        );
      });
      test('syntactic', () {
        expect(
          _syntactic(c.skip, declarations: c.declarations, body: c.body),
          0,
        );
      });
    });
  }

  for (final MapEntry<String, _Case> e in _reported.entries) {
    final _Case c = e.value;
    group('avoid_skipped_tests reports: ${e.key}', () {
      test('resolved', () async {
        expect(
          await _resolved(c.skip, declarations: c.declarations, body: c.body),
          1,
        );
      });
      test('syntactic', () {
        expect(
          _syntactic(c.skip, declarations: c.declarations, body: c.body),
          1,
        );
      });
    });
  }
}
