/// Behavior tests for `use_closest_build_context` and
/// `require_context_in_build_descendants`.
///
/// Both rules prove BuildContext and Widget come from Flutter by element, so a
/// temp project maps `package:flutter` and `package:provider` to small stubs.
library;

import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../../support/fixture_marker_parser.dart';
import '../../support/qf3_fix_harness.dart';
import '../../support/resolved_fix_apply.dart';
import '../../support/resolved_rule_harness.dart';
import '../../support/safe_delete.dart';

const String _flutterStub = '''
class BuildContext { bool get mounted => true; }
abstract class Widget { const Widget(); }
abstract class PreferredSizeWidget implements Widget {}
abstract class StatelessWidget extends Widget {
  const StatelessWidget();
  Widget build(BuildContext context);
}
abstract class StatefulWidget extends Widget { const StatefulWidget(); }
abstract class State<T extends StatefulWidget> {
  BuildContext get context => BuildContext();
  bool get mounted => true;
  Widget build(BuildContext context);
}
class Text extends Widget { const Text(String data); }
class Column extends Widget { Column({List<Widget> children = const []}); }
class TextButton extends Widget {
  const TextButton({void Function()? onPressed, Widget? child});
}
class Builder extends Widget {
  const Builder({required Widget Function(BuildContext) builder});
}
class ThemeData { ThemeData(); }
class Theme extends Widget {
  const Theme({required ThemeData data, required Widget child});
  static ThemeData of(BuildContext context) => ThemeData();
}
class ScaffoldState { void openDrawer() {} }
class Scaffold extends Widget {
  const Scaffold({Widget? body, Object? backgroundColor});
  static ScaffoldState of(BuildContext context) => ScaffoldState();
  static ScaffoldState? maybeOf(BuildContext context) => null;
}
class NavigatorState { void pop() {} }
class Navigator {
  static NavigatorState of(BuildContext context) => NavigatorState();
}
Future<void> showDialog({
  required BuildContext context,
  required Widget Function(BuildContext) builder,
}) async {}
''';

const String _providerStub = '''
import 'package:flutter/material.dart';
class InheritedProvider<T> extends Widget {
  InheritedProvider({T Function(BuildContext)? create, Widget? child});
}
class Provider<T> extends InheritedProvider<T> {
  Provider({super.create, super.child});
  static T of<T>(BuildContext context) => throw 0;
}
class ChangeNotifierProvider<T> extends InheritedProvider<T> {
  ChangeNotifierProvider({super.create, super.child});
}
''';

const String _import =
    "import 'package:flutter/material.dart';\n"
    "import 'package:provider/provider.dart';\n";

void main() {
  late Directory root;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('context_closest_');
    void write(String path, String content) => File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    write('flutter/lib/material.dart', _flutterStub);
    write('provider/lib/provider.dart', _providerStub);
    write(
      '.dart_tool/package_config.json',
      jsonEncode({
        'configVersion': 2,
        'packages': [
          for (final name in ['flutter', 'provider'])
            {
              'name': name,
              'rootUri': '../$name/',
              'packageUri': 'lib/',
              'languageVersion': '3.11',
            },
        ],
      }),
    );
  });

  tearDownAll(() => safeDeleteDir(root));

  Future<List<HarnessDiagnostic>> run(SaropaLintRule rule, String code) =>
      runRuleResolved(rule, code, projectRoot: root);

  /// Asserts the reported lines of a fixture equal its `// LINT:` markers.
  Future<void> checkFixture(SaropaLintRule rule) async {
    final name = rule.code.lowerCaseName;
    final code = File(
      'example/lib/context/${name}_fixture.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final expected = [for (final e in parseFixtureMarkers(code)) e.targetLine];
    final diags = await run(rule, code);
    expect(expected, isNotEmpty);
    expect(diags.map((d) => d.line).toList()..sort(), expected);
  }

  /// The rewritten source for the first diagnostic, or null without an edit.
  Future<String?> applyFixOrNull(SaropaLintRule rule, String source) =>
      applyResolvedFix(rule, source, projectRoot: root);

  group('use_closest_build_context', () {
    Future<int> count(String code) async =>
        (await run(UseClosestBuildContextRule(), '$_import$code')).length;

    test('fixture markers', () => checkFixture(UseClosestBuildContextRule()));

    test('flags State.context and this.context inside a builder', () async {
      expect(
        await count('''
class W extends StatefulWidget {}
class S extends State<W> {
  Widget build(BuildContext _) => Column(children: [
    Builder(builder: (inner) => Text('\${Theme.of(context)}')),
    Builder(builder: (inner) => Text('\${Theme.of(this.context)}')),
  ]);
}
'''),
        2,
      );
    });

    test('flags a middle context but nothing inside a dialog route', () async {
      expect(
        await count('''
Widget a(BuildContext context) => Builder(
  builder: (middle) => Builder(
    builder: (inner) => Text('\${Theme.of(middle)}'),
  ),
);
Future<void> b(BuildContext context) => showDialog(
  context: context,
  builder: (dialogContext) => TextButton(
    onPressed: () => Navigator.of(context).pop(),
  ),
);
'''),
        1,
      );
    });

    test('allows outer contexts inside modal route builders', () async {
      // The dialog context cannot see providers below the navigator, so
      // neither the builder nor a builder nested in it may be rewritten.
      expect(
        await count('''
class Cart extends Widget { const Cart(); }
Future<void> a(BuildContext context) => showDialog(
  context: context,
  builder: (_) => Column(children: [Text('\${Provider.of<int>(context)}')]),
);
Future<void> b(BuildContext context) => showDialog(
  context: context,
  builder: (_) => Builder(
    builder: (inner) => Text('\${Provider.of<int>(context)}'),
  ),
);
'''),
        0,
      );
    });

    test('still flags the route context shadowed by a nearer one', () async {
      expect(
        await count('''
Future<void> a(BuildContext context) => showDialog(
  context: context,
  builder: (dialogContext) => Builder(
    builder: (inner) => Text('\${Theme.of(dialogContext)}'),
  ),
);
'''),
        1,
      );
    });

    test('allows non-builders, locals, fields and local functions', () async {
      expect(
        await count('''
void each(BuildContext context, List<int> items) {
  items.forEach((i) => Theme.of(context));
}
Widget local(BuildContext context) {
  final BuildContext root = context;
  return Builder(builder: (inner) => Text('\${Theme.of(root)}'));
}
class Holder {
  Holder(this.context);
  final BuildContext context;
  Widget make() => Builder(builder: (inner) => Text('\${Theme.of(context)}'));
}
Widget nested(BuildContext context) {
  Widget helper(BuildContext c) => Text('\${Theme.of(c)}');
  return Builder(builder: (inner) => helper(inner));
}
class Other { BuildContext get context => BuildContext(); }
Widget property(Other other) =>
    Builder(builder: (inner) => Text('\${Theme.of(other.context)}'));
'''),
        0,
      );
    });

    test('a non-Flutter BuildContext is not reported', () async {
      final diags = await run(UseClosestBuildContextRule(), '''
class BuildContext {}
class Widget {}
Widget run(Widget Function(BuildContext) f) => Widget();
Widget a(BuildContext context) => run((inner) { context; return Widget(); });
''');
      expect(diags, isEmpty);
    });

    Future<void> fixes(String source, String from, String to) => expectFixed(
      UseClosestBuildContextRule(),
      "import 'package:flutter/material.dart';\n$source",
      from,
      to,
      flutter: {'material.dart': _flutterStub},
    );

    test('fix uses the named builder parameter', () async {
      await fixes(
        'Widget a(BuildContext context) =>\n'
            '    Builder(builder: (inner) => Text("\${Theme.of(context)}"));\n',
        'Theme.of(context)',
        'Theme.of(inner)',
      );
    });

    test('no wildcard rename when it would rebind a mounted check', () async {
      final String? fixed = await applyFixOrNull(
        UseClosestBuildContextRule(),
        '${_import}Widget use(BuildContext c) => const Text("");\n'
        'Widget a(BuildContext context) => Builder(builder: (_) {\n'
        '  use(context);\n'
        '  void later() { context.mounted; }\n'
        '  later();\n'
        '  return const Text("");\n'
        '});\n',
      );
      expect(fixed, isNull);
    });

    test('fix renames a wildcard parameter', () async {
      await fixes(
        'Widget a(BuildContext context) =>\n'
            '    Builder(builder: (_) => Text("\${Theme.of(context)}"));\n',
        '(_)',
        '(context)',
      );
    });
  });

  group('require_context_in_build_descendants', () {
    Future<int> count(String code) async => (await run(
      RequireContextInBuildDescendantsRule(),
      '$_import$code',
    )).length;

    test(
      'fixture markers',
      () => checkFixture(RequireContextInBuildDescendantsRule()),
    );

    test('flags maybeOf, children lists and providers', () async {
      expect(
        await count('''
Widget a(BuildContext context) => Scaffold(
  body: Column(children: [Text('\${Scaffold.maybeOf(context)}')]),
);
Widget b(BuildContext context) => Provider<int>(
  child: Text('\${Provider.of<int>(context)}'),
);
Widget c(BuildContext context) => ChangeNotifierProvider<int>(
  child: Text('\${Provider.of<int>(context)}'),
);
'''),
        3,
      );
    });

    test('allows other types, data slots and newer contexts', () async {
      expect(
        await count('''
Widget a(BuildContext context) => Provider<String>(
  child: Text('\${Provider.of<int>(context)}'),
);
Widget b(BuildContext context) => Provider<int>(
  create: (_) => Provider.of<int>(context),
);
Widget c(BuildContext context) => Scaffold(
  backgroundColor: Theme.of(context),
);
Widget d(BuildContext context) => Scaffold(
  body: Text('\${Theme.of(context)}'),
);
Widget e(BuildContext context) => Scaffold(
  body: Builder(builder: (inner) => Text('\${Scaffold.of(inner)}')),
);
Widget f(BuildContext context) {
  Scaffold.of(context);
  return const Scaffold();
}
'''),
        0,
      );
    });
  });
}
