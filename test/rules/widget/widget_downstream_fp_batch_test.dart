// Resolved-AST regression tests for eight widget-rule false positives reported
// from a downstream app. Each rule is checked both ways: the reported shape
// stays silent and a real violation still fires.
//
// Flutter is not resolvable in the harness, so minimal stand-ins are declared
// inline; that makes constructor calls resolve to InstanceCreationExpression.
library;

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _stubs = '''
class BuildContext {}
class Widget { const Widget(); }
class StatelessWidget extends Widget { const StatelessWidget(); }
class StatefulWidget extends Widget { const StatefulWidget(); }
class State<T> { void initState() {} void dispose() {} }
class Controller {
  Controller();
  void addListener(void Function() f) {}
  void removeListener(void Function() f) {}
  void addStatusListener(void Function() f) {}
  void dispose() {}
}
class EdgeInsets { const EdgeInsets(); }
class Padding extends Widget {
  const Padding({Object? padding, Widget? child});
}
extension Wrap on Widget { Widget withPadding(Object? p) => this; }
class InkWell extends Widget {
  const InkWell({Object? onTap, Object? onLongPress, Widget? child});
}
class GestureDetector extends Widget {
  const GestureDetector({Object? onTap, Widget? child});
}
class Text extends Widget { const Text(String data); }
class ListTile extends Widget { const ListTile(); }
class ToastCard extends Widget { const ToastCard({Widget? child}); }
class ProfileCard extends Widget { const ProfileCard(); }
class Opacity extends Widget {
  const Opacity({double? opacity, Widget? child});
}
class ValueListenableBuilder<T> extends Widget {
  const ValueListenableBuilder({
    Widget Function(BuildContext, T, Widget?)? builder,
  });
}
class AnimatedBuilder extends Widget {
  const AnimatedBuilder({Widget Function(BuildContext, Widget?)? builder});
}
class Column extends Widget { const Column({List<Widget>? children}); }
class SizedBox extends Widget { const SizedBox({double? width}); }
class Size { double get width => 0; }
class MediaQueryData { Size get size => Size(); }
class MediaQuery {
  static MediaQueryData of(BuildContext c) => MediaQueryData();
  static Size sizeOf(BuildContext c) => Size();
}
class Dialog extends Widget { const Dialog({Widget? child}); }
class Builder extends Widget {
  const Builder({Widget Function(BuildContext)? builder});
}
class ListView extends Widget {
  const ListView({bool? shrinkWrap, List<Widget>? children});
}
void showDialogCommon({Widget? child}) {}
// FileType.widget is detected from source text; without a widget subclass the
// harness would skip the rule and every "silent" case would pass vacuously.
class Marker extends StatelessWidget {}
''';

/// Number of diagnostics [rule] reports for [body] declared after the stubs.
Future<int> _count(SaropaLintRule rule, String body) async =>
    (await runRuleResolved(rule, '$_stubs\n$body')).length;

void main() {
  group('always_remove_listener', () {
    Future<int> state(String members) => _count(AlwaysRemoveListenerRule(), '''
class W extends StatefulWidget {}
class S extends State<W> {
  Controller access = Controller();
  Controller? _held;
  late Controller _c;
  void _on() {}
  $members
}
''');

    test('silent: add by cascade on the assigned field', () async {
      expect(
        await state('''
  void initState() { _c = Controller()..addListener(_on); }
  void dispose() { _c..removeListener(_on)..dispose(); }
'''),
        0,
      );
    });

    test('silent: listener added on a local handed to a field', () async {
      expect(
        await state('''
  void initState() { final a = access; _held = a; a.addListener(_on); }
  void dispose() { _held?.removeListener(_on); }
'''),
        0,
      );
    });

    test('fires: cascade listener never removed', () async {
      expect(
        await state('''
  void initState() { _c = Controller()..addListener(_on); }
  void dispose() { _c.dispose(); }
'''),
        1,
      );
    });

    test('fires: removal targets an unrelated field', () async {
      expect(
        await state('''
  void initState() { final a = access; a.addListener(_on); }
  void dispose() { _held?.removeListener(_on); }
'''),
        1,
      );
    });

    test('fires: same local name bound to different objects', () async {
      expect(
        await state('''
  void initState() { final a = access; a.addListener(_on); }
  void dispose() { final a = _c; a.removeListener(_on); }
'''),
        1,
      );
    });
  });

  group('avoid_misnamed_padding', () {
    Future<int> widget(String build) => _count(AvoidMisnamedPaddingRule(), '''
class W extends StatelessWidget {
  final EdgeInsets? padding;
  const W(this.padding);
  Widget build(BuildContext c) => $build;
}
''');

    test('silent: padding inside a tap target', () async {
      expect(
        await widget(
          'InkWell(onTap: () {}, child: Padding(padding: padding, '
          "child: const Text('a')))",
        ),
        0,
      );
      expect(
        await widget(
          "InkWell(onTap: () {}, child: const Text('a').withPadding(padding))",
        ),
        0,
      );
    });

    test('fires: padding outside the tap target or on a null tap', () async {
      expect(
        await widget(
          "Padding(padding: padding, child: InkWell(child: const Text('a')))",
        ),
        1,
      );
      expect(
        await widget(
          'InkWell(onTap: null, child: Padding(padding: padding, '
          "child: const Text('a')))",
        ),
        1,
      );
    });

    // Regression: the tap-target walk climbed to the build method, so a page
    // wrapped in a dismiss-keyboard GestureDetector exempted every Padding.
    test('fires: tap target above a multi-child list', () async {
      expect(
        await widget(
          'GestureDetector(onTap: () {}, child: Column(children: '
          "[Padding(padding: padding, child: const Text('a'))]))",
        ),
        1,
      );
    });

    test('fires: tap target beyond the wrapper depth cap', () async {
      expect(
        await widget(
          'InkWell(onTap: () {}, child: ToastCard(child: ToastCard(child: '
          'ToastCard(child: Padding(padding: padding, '
          "child: const Text('a'))))))",
        ),
        1,
      );
    });

    test('silent: tap target through two single-child wrappers', () async {
      expect(
        await widget(
          'InkWell(onTap: () {}, child: ToastCard(child: ToastCard(child: '
          "Padding(padding: padding, child: const Text('a')))))",
        ),
        0,
      );
    });
  });

  group('avoid_opacity_misuse', () {
    Future<int> build(String body) => _count(AvoidOpacityMisuseRule(), '''
class W extends StatelessWidget {
  final bool shown = true;
  double fade(int elapsed) => 1;
  Widget note(String s) => Text(s);
  Widget build(BuildContext context) { $body }
}
''');

    test('silent: value computed from builder data', () async {
      expect(
        await build('''
return ValueListenableBuilder<int>(
  builder: (c, elapsed, child) => Opacity(opacity: shown ? fade(elapsed) : 1),
);'''),
        0,
      );
    });

    test('silent: ternary inside AnimatedBuilder', () async {
      expect(
        await build(
          'return AnimatedBuilder(builder: (c, child) => '
          'Opacity(opacity: shown ? 1 : 0));',
        ),
        0,
      );
    });

    test('silent: placeholder reserving space', () async {
      expect(
        await build('''
final String? date = null;
return Opacity(opacity: date == null ? 0 : 1, child: note(date ?? '0000'));'''),
        0,
      );
    });

    test('fires: state toggle, also when fed through a builder', () async {
      expect(await build('return Opacity(opacity: shown ? 1 : 0);'), 1);
      expect(
        await build(
          'return ValueListenableBuilder<bool>(builder: (c, v, child) => '
          'Opacity(opacity: v ? 1 : 0));',
        ),
        1,
      );
    });

    test('fires: null test without a placeholder child', () async {
      expect(
        await build('''
final String? date = null;
return Opacity(opacity: date == null ? 0 : 1, child: note('x'));'''),
        1,
      );
    });
  });

  group('prefer_layout_builder_for_constraints', () {
    Future<int> build(String expression) =>
        _count(PreferLayoutBuilderForConstraintsRule(), '''
int blocks({required double availableWidth}) => 3;
Widget box({required double extent}) => const SizedBox();
class W extends StatelessWidget {
  Widget build(BuildContext context) { $expression; return const SizedBox(); }
}
''');

    test('silent: named argument of an int calculation', () async {
      expect(
        await build('blocks(availableWidth: MediaQuery.sizeOf(context).width)'),
        0,
      );
    });

    test('fires: widget width and widget-returning helper', () async {
      expect(
        await build('SizedBox(width: MediaQuery.sizeOf(context).width)'),
        1,
      );
      expect(await build('box(extent: MediaQuery.sizeOf(context).width)'), 1);
    });
  });

  group('avoid_mediaquery_in_build', () {
    const String helpers = '''
String describe(MediaQueryData data) => '';
String show(Object o) => '';
''';

    test('silent: whole data passed to a MediaQueryData parameter', () async {
      expect(
        await _count(
          AvoidMediaQueryInBuildRule(),
          '$helpers String f(BuildContext c) => describe(MediaQuery.of(c));',
        ),
        0,
      );
    });

    test('fires: property read and untyped parameter', () async {
      expect(
        await _count(
          AvoidMediaQueryInBuildRule(),
          'Size f(BuildContext c) => MediaQuery.of(c).size;',
        ),
        1,
      );
      expect(
        await _count(
          AvoidMediaQueryInBuildRule(),
          '$helpers String f(BuildContext c) => show(MediaQuery.of(c));',
        ),
        1,
      );
    });
  });

  group('prefer_const_literals_to_create_immutables_widget_scoped', () {
    test('silent: null-aware element over a variable', () async {
      expect(
        await _count(
          PreferConstLiteralsToCreateImmutablesRule(),
          'Widget f(Widget? x) => Column(children: [?x]);',
        ),
        0,
      );
    });

    test('fires: null-aware element over a const value', () async {
      expect(
        await _count(
          PreferConstLiteralsToCreateImmutablesRule(),
          "Widget f() => Column(children: [?const Text('a')]);",
        ),
        1,
      );
    });
  });

  group('require_long_press_callback', () {
    Future<int> child(String value) => _count(
      RequireLongPressCallbackRule(),
      'Widget f() => GestureDetector(onTap: () {}, child: $value);',
    );

    test('silent: toast card and its content', () async {
      expect(await child('const ToastCard()'), 0);
      expect(await child('const ToastCard(child: ProfileCard())'), 0);
    });

    test('silent: "Item" only in a string', () async {
      expect(await child("const Text('Item')"), 0);
    });

    test('fires: list tile and card', () async {
      expect(await child('const ListTile()'), 1);
      expect(await child('const ProfileCard()'), 1);
      expect(await child('const Padding(child: ProfileCard())'), 1);
    });
  });

  group('avoid_shrink_wrap_expensive', () {
    Future<int> list(String children) => _count(
      AvoidShrinkWrapExpensiveRule(),
      'Widget f(List<Widget> all) => '
      'ListView(shrinkWrap: true, children: $children);',
    );

    test('silent: short literal children', () async {
      expect(await list("const [Text('a'), Text('b')]"), 0);
    });

    test('fires: variable, spread, or long literal', () async {
      expect(await list('all'), 1);
      expect(await list('[...all]'), 1);
      expect(await list('[for (final w in all) w]'), 1);
      expect(
        await list('const [${List.filled(6, "Text('a')").join(', ')}]'),
        1,
      );
    });
  });

  group('require_refresh_indicator_on_lists', () {
    const String list = 'Builder(builder: (c) => ListView(children: const []))';

    test('silent: inline list under a project dialog wrapper', () async {
      expect(
        await _count(
          RequireRefreshIndicatorOnListsRule(),
          'void open() { showDialogCommon(child: $list); }',
        ),
        0,
      );
    });

    test('fires: the same list on a screen', () async {
      expect(
        await _count(
          RequireRefreshIndicatorOnListsRule(),
          'Widget screen() => $list;',
        ),
        1,
      );
    });
  });
}
