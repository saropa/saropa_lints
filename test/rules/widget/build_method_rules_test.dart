import 'dart:io';

import 'package:test/test.dart';

import 'package:saropa_lints/src/rules/widget/build_method_rules.dart';
import '../../helpers/fixture_discovery.dart';
import '../../support/resolved_rule_harness.dart';

/// Tests for 11 Build Method lint rules.
///
/// Test fixtures: example/lib/build_method/*
void main() {
  group('Build Method Rules - Rule Instantiation', () {
    void testRule(String name, String codeName, dynamic Function() create) {
      test(name, () {
        final rule = create();
        expect(rule.code.lowerCaseName, codeName);
        expect(rule.code.problemMessage, contains('[$codeName]'));
        expect(rule.code.problemMessage.length, greaterThan(50));
        expect(rule.code.correctionMessage, isNotNull);
      });
    }

    testRule(
      'AvoidGradientInBuildRule',
      'avoid_gradient_in_build',
      () => AvoidGradientInBuildRule(),
    );

    testRule(
      'AvoidDialogInBuildRule',
      'avoid_dialog_in_build',
      () => AvoidDialogInBuildRule(),
    );

    testRule(
      'AvoidSnackbarInBuildRule',
      'avoid_snackbar_in_build',
      () => AvoidSnackbarInBuildRule(),
    );

    testRule(
      'AvoidAnalyticsInBuildRule',
      'avoid_analytics_in_build',
      () => AvoidAnalyticsInBuildRule(),
    );

    testRule(
      'AvoidJsonEncodeInBuildRule',
      'avoid_json_encode_in_build',
      () => AvoidJsonEncodeInBuildRule(),
    );

    testRule(
      'AvoidCanvasInBuildRule',
      'avoid_canvas_operations_in_build',
      () => AvoidCanvasInBuildRule(),
    );

    testRule(
      'AvoidHardcodedFeatureFlagsRule',
      'avoid_hardcoded_feature_flags',
      () => AvoidHardcodedFeatureFlagsRule(),
    );

    testRule(
      'PreferSingleSetStateRule',
      'prefer_single_setstate',
      () => PreferSingleSetStateRule(),
    );

    testRule(
      'PreferComputeOverIsolateRunRule',
      'prefer_compute_over_isolate_run',
      () => PreferComputeOverIsolateRunRule(),
    );

    testRule(
      'PreferForLoopInChildrenRule',
      'prefer_for_loop_in_children',
      () => PreferForLoopInChildrenRule(),
    );

    testRule(
      'PreferContainerRule',
      'prefer_single_container',
      () => PreferContainerRule(),
    );
  });

  group('Build Method Rules - Fixture Verification', () {
    final fixtureDir = Directory('example/lib/build_method');
    final fixtures = discoverFixtures(fixtureDir);
    test('fixture directory exists and is not empty', () {
      expect(fixtureDir.existsSync(), isTrue);

      expect(fixtures, isNotEmpty);
    });

    for (final fixture in fixtures) {
      test('$fixture fixture exists', () {
        final file = File('example/lib/build_method/${fixture}_fixture.dart');

        expect(file.existsSync(), isTrue);
      });
    }
  });

  group('prefer_single_container - behavior', _singleContainerTests);
}

/// Local stand-ins: the rule matches widgets by resolved class name, and the
/// harness has no Flutter dependency.
const String _stubs = '''
class Widget { const Widget(); }
class Padding extends Widget {
  const Padding({Object? key, Object? padding, Widget? child});
}
class SizedBox extends Widget {
  const SizedBox({Object? key, double? width, double? height, Widget? child});
  const SizedBox.expand({Widget? child});
  const SizedBox.shrink({Widget? child});
  const SizedBox.square({double? dimension, Widget? child});
}
class ColoredBox extends Widget {
  const ColoredBox({Object? color, bool isAntiAlias = true, Widget? child});
}
enum DecorationPosition { background, foreground }
class BoxDecoration { const BoxDecoration({Object? color, Object? border}); }
class DecoratedBox extends Widget {
  const DecoratedBox({
    Object? decoration,
    DecorationPosition position = DecorationPosition.background,
    Widget? child,
  });
}
class Align extends Widget {
  const Align({Object? alignment, double? widthFactor, Widget? child});
}
class Center extends Widget {
  const Center({double? heightFactor, Widget? child});
}
class Leaf extends Widget { const Leaf(); }
// The rule only runs on files that declare a widget (content-based gate).
class StatelessWidget extends Widget { const StatelessWidget(); }
class Host extends StatelessWidget {}

''';

/// Wraps [expression] in a function with nullable and non-null locals.
String _source(String expression) =>
    '$_stubs\nvoid f(Widget w, Widget? maybe, double? d, BoxDecoration deco) {\n'
    '  $expression;\n}\n';

/// Firing and non-firing parent/child pairs.
void _singleContainerTests() {
  const String fg = 'position: DecorationPosition.foreground';
  const String box = 'decoration: BoxDecoration()';
  const String bordered = 'decoration: BoxDecoration(border: 1)';

  const List<String> firing = <String>[
    'Padding(child: Padding(child: w))',
    'Padding(child: SizedBox(width: 1, child: w))',
    'Padding(child: DecoratedBox($box, child: w))',
    'Padding(child: ColoredBox(color: 1, child: w))',
    'Padding(child: Align(child: w))',
    'Padding(child: Center(child: w))',
    'SizedBox(width: 1, child: DecoratedBox($box, child: w))',
    'SizedBox(width: 1, child: ColoredBox(color: 1, child: w))',
    'SizedBox(width: 1, child: Padding(child: w))',
    'SizedBox(height: d, child: Align(child: w))',
    'SizedBox.expand(child: Center(child: w))',
    'DecoratedBox($box, child: Padding(child: w))',
    'DecoratedBox($box, child: Center(child: w))',
    'DecoratedBox($bordered, $fg, child: DecoratedBox($box, child: w))',
    'DecoratedBox($bordered, $fg, child: ColoredBox(color: 1, child: w))',
    'ColoredBox(color: 1, child: Padding(child: w))',
    'ColoredBox(color: 1, child: Align(child: w))',
    // Childless leaves are fine when both dimensions are fixed.
    'Padding(child: SizedBox(width: 1, height: double.infinity))',
    'Padding(child: SizedBox.shrink())',
    'Padding(child: SizedBox.square(dimension: 1))',
    'SizedBox(width: 1, height: 1, child: ColoredBox(color: 1))',
  ];

  const List<String> silent = <String>[
    // Wrong nesting order.
    'Align(child: SizedBox(width: 1, child: w))',
    'Center(child: Padding(child: w))',
    'Align(child: Center(child: w))',
    'SizedBox(width: 1, child: SizedBox(height: 1, child: w))',
    'DecoratedBox($box, child: SizedBox(width: 1, child: w))',
    'ColoredBox(color: 1, child: SizedBox(width: 1, child: w))',
    'ColoredBox(color: 1, child: ColoredBox(color: 2, child: w))',
    'DecoratedBox($box, child: DecoratedBox($box, $fg, child: w))',
    // color and decoration are mutually exclusive.
    'DecoratedBox($box, child: ColoredBox(color: 1, child: w))',
    'ColoredBox(color: 1, child: DecoratedBox($box, child: w))',
    // Decoration may add padding.
    'Padding(child: DecoratedBox($bordered, child: w))',
    'Padding(child: DecoratedBox(decoration: deco, child: w))',
    // Arguments Container cannot express.
    'Padding(child: Align(widthFactor: 2, child: w))',
    'SizedBox(width: 1, child: Center(heightFactor: 2, child: w))',
    'Padding(child: ColoredBox(color: 1, isAntiAlias: false, child: w))',
    'Padding(child: SizedBox(key: 1, width: 1, child: w))',
    // Childless (or possibly childless) without tight constraints.
    'Padding(child: SizedBox(width: 1))',
    'Padding(child: SizedBox(width: d, height: 1))',
    'Padding(child: ColoredBox(color: 1))',
    'Padding(child: Align(child: maybe))',
    'SizedBox(width: 1, child: Padding(child: null))',
    // Unrelated child.
    'Padding(child: Leaf())',
  ];

  for (final String expression in firing) {
    test('fires: $expression', () async {
      final codes = await reportedRuleCodes(
        PreferContainerRule(),
        _source(expression),
      );
      expect(codes, contains('prefer_single_container'));
    });
  }

  for (final String expression in silent) {
    test('silent: $expression', () async {
      final codes = await reportedRuleCodes(
        PreferContainerRule(),
        _source(expression),
      );
      expect(codes, isEmpty);
    });
  }

  test('fixture markers match the reported lines exactly', () async {
    final String code = File(
      'example/lib/build_method/prefer_single_container_fixture.dart',
    ).readAsStringSync();
    final List<String> lines = code.split('\n');
    // A marker sits on the line directly above the violation (1-based + 1).
    final List<int> expected = <int>[
      for (int i = 0; i < lines.length; i++)
        if (lines[i].contains('// expect_lint: prefer_single_container')) i + 2,
    ];
    final diagnostics = await runRuleResolved(PreferContainerRule(), code);
    expect(diagnostics.map((d) => d.line).toList()..sort(), expected);
  });

  test('reports only the outer constructor name', () async {
    final String code = _source('Padding(child: Center(child: w))');
    final diagnostics = await runRuleResolved(PreferContainerRule(), code);
    final d = diagnostics.single;
    expect(code.substring(d.offset, d.offset + d.length), 'Padding');
  });
}
