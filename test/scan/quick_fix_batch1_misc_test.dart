// Applies the batch-1 collection, annotation, codegen, package, naming and SDK
// quick fixes to resolved source and checks the rewritten text.
library;

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../support/quick_fix_apply_batch1.dart';
import '../support/resolved_rule_harness.dart';

/// Asserts the fix turns [before] into [after], or declines when equal.
void _case(
  String name,
  SaropaLintRule Function() rule,
  String before, [
  String? after,
]) {
  test(name, () async {
    expect(await applyRuleFix(rule, before), after ?? before);
  });
}

/// A function over two lists whose body is [body].
String _lists(String body) =>
    'void f(List<int> out, List<int> src, List<num> wide, dynamic d) {\n'
    '  $body\n'
    '}\n';

/// A Freezed-shaped class with [members] ahead of a method.
String _freezed(String members, {String heritage = r'with _$A'}) =>
    'const freezed = Object();\n'
    'mixin _\$A {}\n'
    'class Base {}\n'
    '@freezed\n'
    'class A $heritage {\n'
    '$members'
    '  int twice() => 2;\n'
    '}\n'
    'class _A implements A {\n'
    '  const _A();\n'
    '  int twice() => 0;\n'
    '}\n';

/// Import line that opts a fixture into the awesome_notifications rules.
const String _awesomeImport =
    "import 'package:awesome_notifications/awesome_notifications.dart';\n";

/// A class registering its own instance method by bare name.
String _bareListener(String header, String returnType) =>
    '$_awesomeImport$header {\n'
    '  $returnType onAction(Object a) async {}\n'
    '  void f() {\n'
    '    AwesomeNotifications().setListeners(onActionReceivedMethod: onAction);\n'
    '  }\n'
    '}\n';

/// A listener registration whose handler class body is [handler].
String _awesome(String handler) =>
    '${_awesomeImport}class H {\n'
    '$handler\n'
    '}\n'
    'void f() {\n'
    '  AwesomeNotifications().setListeners(onActionReceivedMethod: H.onAction);\n'
    '}\n';

/// A try/catch whose clause is [clause].
String _catch(String clause) => 'void f() {\n  try {} $clause\n}\n';

void main() {
  group('prefer_add_all fix', () {
    SaropaLintRule rule() => PreferAddAllRule();
    _case(
      'rewrites for-in',
      rule,
      _lists('for (final x in src) {\n    out.add(x);\n  }'),
      _lists('out.addAll(src);'),
    );
    _case(
      'rewrites forEach',
      rule,
      _lists('src.forEach((x) => out.add(x));'),
      _lists('out.addAll(src);'),
    );
    _case(
      'no fix when elements need a cast',
      rule,
      _lists('for (final x in d) {\n    out.add(x);\n  }'),
    );
    _case(
      'no fix when the source is wider',
      rule,
      _lists(
        'wide.forEach((x) => out.add(x as dynamic));\n'
        '  for (final dynamic x in wide) {\n    out.add(x);\n  }',
      ),
    );
    _case(
      'no fix when a comment would be lost',
      rule,
      _lists('for (final x in src) {\n    // keep\n    out.add(x);\n  }'),
    );
    _case(
      'no fix for a custom add',
      rule,
      'class Bag {\n  void add(int v) {}\n}\n'
          'void f(Bag bag, List<int> src) {\n'
          '  src.forEach((x) => bag.add(x));\n}\n',
    );
  });

  group('prefer_null_aware_elements fix', () {
    SaropaLintRule rule() => PreferNullAwareElementsRule();
    _case(
      'rewrites a parameter check',
      rule,
      'List<int> f(int? a) => [if (a != null) a];\n',
      'List<int> f(int? a) => [?a];\n',
    );
    _case(
      'no fix for a computed getter',
      rule,
      'int? get a => 1;\nList<int?> f() => [if (a != null) a];\n',
    );
    _case(
      'no fix with an else branch',
      rule,
      'List<int> f(int? a) => [if (a != null) a else 0];\n',
    );
  });

  group('package:meta annotation fixes', () {
    const meta = "import 'package:meta/meta.dart';\n";
    _case(
      'removes @literal on its own line',
      InvalidLiteralAnnotationRule.new,
      '${meta}class A {\n  @literal\n  A();\n}\n',
      '${meta}class A {\n  A();\n}\n',
    );
    _case(
      'removes @nonVirtual sharing a line',
      InvalidNonVirtualAnnotationRule.new,
      '${meta}class A {\n  @nonVirtual static void f() {}\n}\n',
      '${meta}class A {\n  static void f() {}\n}\n',
    );
  });

  group('require_freezed_private_constructor fix', () {
    SaropaLintRule rule() => RequireFreezedPrivateConstructorRule();
    const factory = '  const factory A() = _A;\n';
    _case(
      'adds the constructor',
      rule,
      _freezed(factory),
      _freezed('  const A._();\n$factory'),
    );
    _case(
      'no fix with an instance field',
      rule,
      _freezed('$factory  int count = 0;\n'),
    );
    _case(
      'no fix with a superclass',
      rule,
      _freezed(factory, heritage: r'extends Base with _$A'),
    );
    _case('no fix without a redirecting factory', rule, _freezed(''));
  });

  group('awesome_notifications_missing_pragma_annotation fix', () {
    SaropaLintRule rule() => AwesomeNotificationsMissingPragmaAnnotationRule();
    _case(
      'annotates the handler',
      rule,
      _awesome('  static Future<void> onAction(Object a) async {}'),
      _awesome(
        "  @pragma('vm:entry-point')\n"
        '  static Future<void> onAction(Object a) async {}',
      ),
    );
    _case(
      'no fix over a different pragma',
      rule,
      _awesome(
        "  @pragma('vm:prefer-inline')\n"
        '  static Future<void> onAction(Object a) async {}',
      ),
    );
  });

  // Regression: the rule tested the method's direct parent and never reported.
  group('awesome_notifications_non_static_listener detection', () {
    Future<int> reports(String source) async => (await runRuleResolved(
      AwesomeNotificationsNonStaticListenerRule(),
      source,
    )).length;

    test('reports an instance handler', () async {
      expect(
        await reports(_awesome('  Future<void> onAction(Object a) async {}')),
        1,
      );
    });
    test('reports a bare instance handler in the enclosing class', () async {
      expect(await reports(_bareListener('class H', 'Future<void>')), 1);
    });
    test('accepts a static handler', () async {
      expect(
        await reports(
          _awesome('  static Future<void> onAction(Object a) async {}'),
        ),
        0,
      );
    });
    test('accepts a top-level handler sharing a method name', () async {
      expect(
        await reports(
          '${_awesomeImport}class Other {\n  void onAction(Object a) {}\n}\n'
          'void onAction(Object a) {}\n'
          'void f() {\n'
          '  AwesomeNotifications().setListeners(onActionReceivedMethod: onAction);\n'
          '}\n',
        ),
        0,
      );
    });
  });

  group('prefer_correct_error_name fix', () {
    SaropaLintRule rule() => PreferCorrectErrorNameRule();
    _case(
      'renames the parameter and its uses',
      rule,
      _catch("catch (oops) {\n    print('\$oops \${oops.hashCode}');\n  }"),
      _catch("catch (e) {\n    print('\$e \${e.hashCode}');\n  }"),
    );
    _case(
      'falls back to error when e is taken',
      rule,
      _catch('catch (oops) {\n    const e = 1;\n    print([e, oops]);\n  }'),
      _catch('catch (error) {\n    const e = 1;\n    print([e, error]);\n  }'),
    );
    _case(
      'no fix when both names are taken',
      rule,
      _catch('catch (oops) {\n    const e = 1, error = 2;\n  }'),
    );
    _case(
      'no fix when the name is shadowed',
      rule,
      _catch('catch (oops) {\n    int twice(int oops) => oops * 2;\n  }'),
    );
    // Nested catches: each clause is picked by the offset of its parameter
    // name, not by report order, so the tests do not depend on the rule
    // visiting the outer clause first.
    String nested(String inner) => _catch(
      'catch (oops) {\n    try {} catch ($inner) {\n'
      '      print([oops, $inner]);\n    }\n  }',
    );
    int inner(String source) => source.indexOf('(bad)') + 1;
    int outer(String source) => source.indexOf('(oops)') + 1;
    test('no fix for an inner catch that reads the outer exception', () async {
      // Regression: outer and inner were both renamed to `e` in one Fix All
      // run, so the inner `e` silently captured the outer reference.
      final source = nested('bad');
      expect(await applyRuleFix(rule, source, at: inner(source)), source);
    });
    test(
      'an inner catch that ignores the outer one is still renamed',
      () async {
        final source = _catch(
          'catch (oops) {\n    print(oops);\n'
          '    try {} catch (bad) {\n      print(bad);\n    }\n  }',
        );
        expect(
          await applyRuleFix(rule, source, at: inner(source)),
          source.replaceAll('bad', 'e'),
        );
      },
    );
    test('the outer catch is renamed, inner references included', () async {
      // The other half of a Fix All run over nested catches: the outer fix,
      // computed against the same original source, renames the outer
      // parameter and its use inside the inner clause, and leaves `bad`.
      // Combined with the declined inner fix the result stays correct in
      // whichever order the two fixes are applied.
      final source = nested('bad');
      expect(
        await applyRuleFix(rule, source, at: outer(source)),
        source.replaceAll('oops', 'e'),
      );
    });
  });

  group('avoid_deprecated_network_interface_list_supported fix', () {
    const io = "import 'dart:io' as io;\n";
    _case(
      'replaces the getter with true',
      AvoidDeprecatedNetworkInterfaceListSupportedRule.new,
      '${io}bool f() => io.NetworkInterface.listSupported;\n',
      '${io}bool f() => true;\n',
    );
  });
}
