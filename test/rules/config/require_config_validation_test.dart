import 'dart:io';

import 'package:saropa_lints/src/rules/config/config_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Behavior of `require_config_validation`.
Future<int> _count(String code) async =>
    (await runRuleResolved(RequireConfigValidationRule(), code)).length;

/// 1-based lines that directly follow an `expect_lint` marker.
List<int> _markedLines(String source) {
  final lines = source.split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      if (lines[i].trim().startsWith('// expect_lint:')) i + 2,
  ];
}

void main() {
  group('require_config_validation fires', () {
    test('on an unchecked top-level String', () async {
      expect(
        await _count('''
const url = String.fromEnvironment('URL');
void f() => print(url);
'''),
        1,
      );
    });

    test('on an unchecked static const int with const keyword', () async {
      expect(
        await _count('''
class C {
  static const n = const int.fromEnvironment('N');
}
'''),
        1,
      );
    });

    test('on a local, when only another variable is checked', () async {
      expect(
        await _count('''
void f(String other) {
  final url = const String.fromEnvironment('URL');
  if (other.isEmpty) return;
  print(url);
}
'''),
        1,
      );
    });

    test('when hasEnvironment names a different variable', () async {
      expect(
        await _count('''
const url = String.fromEnvironment('URL');
const has = bool.hasEnvironment('OTHER');
'''),
        1,
      );
    });
  });

  group('require_config_validation stays silent', () {
    const cases = <String, String>{
      'defaultValue':
          "const u = String.fromEnvironment('U', defaultValue: '');",
      'bool flag': "const v = bool.fromEnvironment('V');",
      'isEmpty': '''
const u = String.fromEnvironment('U');
void f() { if (u.isEmpty) throw StateError('U'); }
''',
      'qualified isNotEmpty': '''
class C { static const u = String.fromEnvironment('U'); }
bool f() => C.u.isNotEmpty;
''',
      'comparison': '''
const n = int.fromEnvironment('N');
void f() { if (n <= 0) throw StateError('N'); }
''',
      'assert': '''
const u = String.fromEnvironment('U');
class C { const C() : assert(u != ''); }
''',
      'hasEnvironment': '''
const u = String.fromEnvironment('U');
const has = bool.hasEnvironment('U');
''',
      'dynamic hasEnvironment': '''
const u = String.fromEnvironment('U');
bool f(String n) => bool.hasEnvironment(n);
''',
      'tryParse argument': '''
const u = String.fromEnvironment('U');
bool f() => Uri.tryParse(u) == null;
''',
      'hasMatch argument': '''
const u = String.fromEnvironment('U');
bool f() => RegExp('^https').hasMatch(u);
''',
      'allow list': '''
const u = String.fromEnvironment('U');
bool f() => const ['a', 'b'].contains(u);
''',
      'validator call': '''
const u = String.fromEnvironment('U');
void requireValue(String v) {}
void f() => requireValue(u);
''',
      'switch': '''
const u = String.fromEnvironment('U');
int f() => switch (u) { 'a' => 1, _ => 0 };
''',
      'inline use without a variable':
          "void f() => print(String.fromEnvironment('U'));",
    };

    cases.forEach((name, code) {
      test(name, () async => expect(await _count(code), 0));
    });
  });

  test('fixture reports exactly the marked lines', () async {
    final source = File(
      'example/lib/config/require_config_validation_fixture.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final diagnostics = await runRuleResolved(
      RequireConfigValidationRule(),
      source,
    );
    expect(
      diagnostics.map((d) => d.line).toList()..sort(),
      _markedLines(source),
    );
  });
}
