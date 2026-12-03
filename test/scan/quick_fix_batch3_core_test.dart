// Quick fixes for style, async, error-handling and performance rules, applied
// to resolved source and re-checked for compile errors.
library;

import 'package:saropa_lints/src/rules/code_quality/code_quality_avoid_rules.dart';
import 'package:saropa_lints/src/rules/core/async_rules.dart';
import 'package:saropa_lints/src/rules/core/performance_rules.dart';
import 'package:saropa_lints/src/rules/flow/error_handling_rules.dart';
import 'package:saropa_lints/src/rules/stylistic/stylistic_rules.dart';
import 'package:test/test.dart';

import '../support/qf3_fix_harness.dart';

void main() {
  group('use_truncating_division_strict', () {
    final rule = UseTruncatingDivisionRule();

    test('rewrites to ~/', () async {
      await expectFixed(
        rule,
        'int f(int a, int b) => (a / b).toInt();\n',
        '(a / b).toInt()',
        'a ~/ b',
      );
    });

    test('parenthesizes inside multiplication', () async {
      await expectFixed(
        rule,
        'int f(int a, int b) => a * ((a + 1) / b).toInt();\n',
        '((a + 1) / b).toInt()',
        '((a + 1) ~/ b)',
      );
    });

    test('no fix for dynamic operands', () async {
      await expectNoFix(rule, 'f(dynamic a) => (a / 2).toInt();\n');
    });
  });

  group('annotate_inherited_member_redeclaration', () {
    final rule = AnnotateRedeclaresRule();
    const base = 'class A {\n  void m() {}\n}\n';

    test('adds @override on its own line', () async {
      await expectFixed(
        rule,
        '${base}class B extends A {\n  void m() {}\n}\n',
        'B extends A {\n  void m',
        'B extends A {\n  @override\n  void m',
      );
    });

    test('no fix when the namesake is static', () async {
      // Redeclaring an inherited static is not an override.
      final source =
          'class A {\n  static void m() {}\n}\n'
          'class B extends A {\n  void m() {}\n}\n';
      await expectNoFix(rule, source);
    });
  });

  for (final rule in [
    PreferInterpolationToComposeRule(),
    AvoidMissingInterpolationRule(),
  ]) {
    group(rule.code.lowerCaseName, () {
      test('merges literals and identifiers', () async {
        await expectFixed(
          rule,
          "String f(String n) => 'Hi ' + n + '!';\n",
          "'Hi ' + n + '!'",
          r"'Hi $n!'",
        );
      });

      test('braces before identifier text and for expressions', () async {
        await expectFixed(
          rule,
          "String f(String n) => n.trim() + ' ' + n + 'x';\n",
          "n.trim() + ' ' + n + 'x'",
          r"'${n.trim()} ${n}x'",
        );
      });

      test('escapes the other quote style', () async {
        await expectFixed(
          rule,
          'String f(String n) => \'a\' + n + " it\'s";\n',
          '\'a\' + n + " it\'s"',
          r"'a$n it\'s'",
        );
      });

      test('no fix for a dynamic operand', () async {
        // Interpolation would stringify what `+` would reject at runtime.
        await expectNoFix(rule, "String f(dynamic d) => 'a' + d;\n");
      });

      test('no fix for a triple-quoted literal', () async {
        await expectNoFix(rule, "String f(String n) => '''a''' + n;\n");
      });
    });
  }

  group('prefer_specifying_future_value_type', () {
    final rule = PreferSpecifyingFutureValueTypeRule();

    test('writes the inferred type', () async {
      await expectFixed(
        rule,
        'final a = Future.value(<int?>[1]);\n',
        'Future.value',
        'Future<List<int?>>.value',
      );
    });

    test('no fix when inference gives dynamic', () async {
      await expectNoFix(rule, 'final a = Future.value();\n');
    });

    test('no fix for a type that needs an import', () async {
      await expectNoFix(
        rule,
        "import 'dart:io' as io;\n"
        "final a = Future.value(io.File('a'));\n",
      );
    });
  });

  group('avoid_catch_all', () {
    final rule = AvoidCatchAllRule();

    test('adds on Object', () async {
      await expectFixed(
        rule,
        'void f() {\n  try {} catch (e) {\n    print(e);\n  }\n}\n',
        'catch (e)',
        'on Object catch (e)',
      );
    });

    test('no fix when Object is shadowed', () async {
      await expectNoFix(
        rule,
        'class Object {}\nvoid f() {\n  try {} catch (e) {}\n}\n',
      );
    });
  });

  group('prefer_static_const_widgets', () {
    final rule = PreferStaticConstWidgetsRule();
    const head =
        "import 'package:flutter/widgets.dart';\n"
        'class W extends StatelessWidget {\n';
    const flutter = <String, String>{
      'widgets.dart': '''
abstract class Widget {
  const Widget();
}
abstract class StatelessWidget extends Widget {
  const StatelessWidget();
}
class Divider extends Widget {
  const Divider();
}
''',
    };

    test('adds static to a private const field', () async {
      await expectFixed(
        rule,
        '$head  const _d = Divider();\n  Widget get d => _d;\n}\n',
        'const _d',
        'static const _d',
        flutter: flutter,
      );
    });

    test('no fix for a public field', () async {
      await expectNoFix(
        rule,
        '$head  const d = Divider();\n}\n',
        flutter: flutter,
      );
    });

    test('no fix when read through an instance', () async {
      await expectNoFix(
        rule,
        '$head  const _d = Divider();\n  Widget get d => this._d;\n}\n',
        flutter: flutter,
      );
    });
  });
}
