/// Behavior tests for `avoid_expanded_outside_flex` and custom widgets that
/// forward `children` to a flex.
///
/// The rule tells SDK widgets from custom ones by element, so a temp project
/// maps `package:flutter` to a minimal stub.
library;

import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/src/rules/widget/widget_layout_flex_scroll_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';
import '../../support/safe_delete.dart';

const String _flutterStub = '''
class Widget { const Widget(); }
class StatelessWidget extends Widget { const StatelessWidget(); }
class StatefulWidget extends Widget { const StatefulWidget(); }
class Row extends Widget { const Row({List<Widget>? children}); }
class Column extends Widget { const Column({List<Widget>? children}); }
class Stack extends Widget { const Stack({List<Widget>? children}); }
class IndexedStack extends Stack { const IndexedStack({super.children}); }
class Wrap extends Widget { const Wrap({List<Widget>? children}); }
class RenderObjectWidget extends Widget { const RenderObjectWidget(); }
class MultiChildRenderObjectWidget extends RenderObjectWidget {
  const MultiChildRenderObjectWidget({List<Widget>? children});
}
class Flex extends MultiChildRenderObjectWidget {
  const Flex({super.children});
}
class InheritedWidget extends Widget { const InheritedWidget(); }
class Center extends Widget { const Center({Widget? child}); }
class Padding extends Widget { const Padding({Widget? child}); }
class Expanded extends Widget { const Expanded({Widget? child}); }
class Flexible extends Widget { const Flexible({Widget? child}); }
class Spacer extends Widget { const Spacer(); }
''';

// Project-local widgets: declared in the fixture, so not Flutter SDK.
// `extends StatelessWidget` also satisfies the FileType.widget gate.
const String _preamble = '''
import 'package:flutter/widgets.dart';
class MyColumn extends StatelessWidget {
  const MyColumn({this.children = const [], this.child});
  const MyColumn.centerMin({required this.children}) : child = null;
  final List<Widget> children;
  final Widget? child;
}
class MyStack extends Stack { const MyStack({super.children}); }
class TagWrap extends Wrap { const TagWrap({super.children}); }
class MyRow extends Row { const MyRow({super.children}); }
class MyRenderLayout extends MultiChildRenderObjectWidget {
  const MyRenderLayout({super.children});
}
class MyFlex extends Flex { const MyFlex({super.children}); }
class MyScope extends InheritedWidget {
  const MyScope({this.children = const []});
  final List<Widget> children;
}
class MyStateful extends StatefulWidget {
  const MyStateful({this.children = const []});
  final List<Widget> children;
}
Widget wrapIt(Widget w) => w;
extension Padded on Widget { Widget padded() => this; }
''';

void main() {
  late Directory root;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('expanded_flex_rule_');
    File('${root.path}/flutter/lib/widgets.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(_flutterStub);
    File('${root.path}/.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'configVersion': 2,
          'packages': [
            {
              'name': 'flutter',
              'rootUri': '../flutter/',
              'packageUri': 'lib/',
              'languageVersion': '3.5',
            },
          ],
        }),
      );
  });

  tearDownAll(() => safeDeleteDir(root));

  /// Number of diagnostics for a widget expression placed after the preamble.
  Future<int> count(String expression) async {
    final diags = await runRuleResolved(
      AvoidExpandedOutsideFlexRule(),
      // The rule trusts top-level functions, so the expression has to live in
      // a class build method to be reportable.
      '${_preamble}class Host extends StatelessWidget {\n'
      '  Widget build() => $expression;\n'
      '}\n',
      projectRoot: root,
    );
    return diags.length;
  }

  group('not reported', () {
    test('Flexible in the children of a custom widget', () async {
      expect(await count('MyColumn(children: [Flexible()])'), 0);
    });

    test('through a named constructor', () async {
      expect(
        await count('MyColumn.centerMin(children: [Expanded(), Spacer()])'),
        0,
      );
    });

    test('behind a collection-if inside custom children', () async {
      expect(await count('MyColumn(children: [if (true) Expanded()])'), 0);
    });

    test('spread, collection-for, conditional and parentheses', () async {
      expect(await count('MyColumn(children: [...[Expanded()]])'), 0);
      expect(await count('MyColumn(children: [for (;;) Spacer()])'), 0);
      expect(
        await count('MyColumn(children: [true ? (Expanded()) : this])'),
        0,
      );
      expect(await count('MyColumn(children: true ? [Expanded()] : [])'), 0);
    });

    test('custom StatefulWidget and subclass of an SDK flex', () async {
      expect(await count('MyStateful(children: [Expanded()])'), 0);
      expect(await count('MyRow(children: [Expanded()])'), 0);
    });

    // Flex is itself a render-object widget; its subclasses must be matched
    // at Flex, before the walk reaches the RenderObjectWidget bases.
    test('custom subclass of Flex', () async {
      expect(await count('MyFlex(children: [Expanded()])'), 0);
    });

    test('direct child of an SDK Column', () async {
      expect(await count('Column(children: [Expanded()])'), 0);
    });
  });

  group('still reported', () {
    test('SDK Stack children', () async {
      expect(await count('Stack(children: [Expanded()])'), 1);
    });

    test('SDK widgets outside the name list', () async {
      expect(await count('Wrap(children: [Expanded()])'), 1);
      expect(await count('IndexedStack(children: [Expanded()])'), 1);
      expect(await count('Center(child: Flexible())'), 1);
    });

    test('custom subclass of a non-flex container', () async {
      expect(await count('MyStack(children: [Expanded()])'), 1);
    });

    // Known limit: a custom render-object widget that really lays out a flex
    // is still reported, because its render object is not inspected.
    test('custom RenderObjectWidget subclass', () async {
      expect(await count('MyRenderLayout(children: [Expanded()])'), 1);
    });

    // Any SDK base outside the forwarding list decides, layout widget or not.
    test('custom subclass of a non-layout SDK widget', () async {
      expect(await count('MyScope(children: [Expanded()])'), 1);
    });

    test('custom subclass of an SDK layout outside the name list', () async {
      expect(await count('TagWrap(children: [Expanded()])'), 1);
    });

    test('helper call or extension method inside custom children', () async {
      expect(await count('MyColumn(children: [wrapIt(Expanded())])'), 1);
      expect(await count('MyColumn(children: [Expanded().padded()])'), 1);
    });

    test('single child slot of a custom widget', () async {
      expect(await count('MyColumn(child: Expanded())'), 1);
    });

    test('non-flex widget between the child and a custom wrapper', () async {
      expect(
        await count('MyColumn(children: [Padding(child: Expanded())])'),
        1,
      );
    });
  });
}
