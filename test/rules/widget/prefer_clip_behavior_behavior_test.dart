// Behavior tests for prefer_clip_behavior. Flutter types are stubbed locally so
// the resolved harness runs without a Flutter dependency. The stubs matter:
// `Positioned(...)` only parses as an instance creation once it resolves.
library;

import 'package:saropa_lints/src/rules/widget/widget_layout_constraints_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

// `extends StatelessWidget` also satisfies the rule's FileType.widget gate,
// which is detected from the source text.
const String _stubs = '''
class Widget { const Widget(); }
class StatelessWidget extends Widget { const StatelessWidget(); }
class Host extends StatelessWidget { const Host(); }
class Clip { static const Clip none = Clip(); const Clip(); }
class Stack extends Widget {
  const Stack({Clip? clipBehavior, List<Widget>? children});
}
class Positioned extends Widget {
  const Positioned({double? left, double? top, double? right, double? bottom, Widget? child});
  const Positioned.fill({double? left, double? top, double? right, double? bottom, Widget? child});
}
class PositionedDirectional extends Widget {
  const PositionedDirectional({double? start, double? top, double? end, double? bottom, Widget? child});
}
class AnimatedPositioned extends Widget {
  const AnimatedPositioned({double? left, double? top, double? right, double? bottom});
}
class AnimatedPositionedDirectional extends Widget {
  const AnimatedPositionedDirectional({double? start, double? top, double? end, double? bottom});
}
class PositionedTransition extends Widget { const PositionedTransition({Object? rect}); }
class RelativePositionedTransition extends Widget {
  const RelativePositionedTransition({Object? rect});
}
const double kGap = 8;
const int kZero = 0;
const double kNegative = -8;
class Spacing { static const double zero = 0; }
class Align extends Widget { const Align({Widget? child}); }
class Container extends Widget { const Container({double? width, Widget? child}); }
class ClipRect extends Widget { const ClipRect({Widget? child}); }
class ClipRRect extends Widget { const ClipRRect({Widget? child}); }
class ClipOval extends Widget { const ClipOval({Widget? child}); }
class Text extends Widget { const Text(String data); }
''';

/// Runs the rule over [expression] placed in a function that has a runtime
/// flag, offset, and child list in scope.
Future<Set<String>> _codesFor(String expression) {
  return reportedRuleCodes(PreferClipBehaviorRule(), '''
$_stubs
Object build(bool flag, double offset, List<Widget> others) => $expression;
''');
}

void main() {
  group('prefer_clip_behavior reports', () {
    const Map<String, String> bad = <String, String>{
      'negative offset':
          "Stack(children: [Positioned(top: -4, child: Text('a'))])",
      'partly pinned child':
          "Stack(children: [Positioned(top: 0, left: 0, child: Text('a'))])",
      'four sides with one negative':
          'Stack(children: [Positioned(top: 0, left: -1, right: 0, bottom: 0)])',
      'non-literal inset':
          'Stack(children: [Positioned(top: 0, left: offset, right: 0, bottom: 0)])',
      'negative Positioned.fill': 'Stack(children: [Positioned.fill(top: -2)])',
      'directional child': 'Stack(children: [PositionedDirectional(start: 4)])',
      'collection if': 'Stack(children: [if (flag) Positioned(top: 1)])',
      'else branch':
          "Stack(children: [if (flag) Text('a') else Positioned(top: 1)])",
      'collection for':
          'Stack(children: [for (final w in others) Positioned(top: 1, child: w)])',
      'spread literal': 'Stack(children: [...[Positioned(top: 1)]])',
      'ternary': "Stack(children: [flag ? Positioned(top: 1) : Text('a')])",
      'AnimatedPositioned': 'Stack(children: [AnimatedPositioned(top: -1)])',
      'AnimatedPositionedDirectional':
          'Stack(children: [AnimatedPositionedDirectional(start: 1)])',
      'PositionedTransition': 'Stack(children: [PositionedTransition()])',
      'RelativePositionedTransition':
          'Stack(children: [RelativePositionedTransition()])',
      'switch expression':
          "Stack(children: [switch (flag) { true => Positioned(top: 1), false => Text('a') }])",
      'null-aware element':
          'Stack(children: [?(flag ? Positioned(top: 1) : null)])',
      'parenthesized entry': 'Stack(children: [(Positioned(top: 1))])',
      'if-null right operand':
          'Stack(children: [(flag ? others.first : null) ?? Positioned(top: 1)])',
      'negative named constant':
          'Stack(children: [Positioned(top: kNegative, left: 0, right: 0, bottom: 0)])',
    };

    bad.forEach((String name, String source) {
      test(name, () async {
        expect(await _codesFor(source), contains('prefer_clip_behavior'));
      });
    });
  });

  group('prefer_clip_behavior stays silent', () {
    const Map<String, String> good = <String, String>{
      'explicit clipBehavior':
          'Stack(clipBehavior: Clip.none, children: [Positioned(top: -4)])',
      'unpositioned children':
          "Stack(children: [Text('0'), Align(child: Text('Now'))])",
      'no children argument': 'Stack()',
      'unidentifiable children list': 'Stack(children: others)',
      'pinned inside on four sides':
          'Stack(children: [Positioned(top: 0, left: 0, right: 0, bottom: 4.5)])',
      'Positioned.fill': 'Stack(children: [Positioned.fill()])',
      'pinned directional child':
          'Stack(children: [PositionedDirectional(start: 0, end: 0, top: 0, bottom: 0)])',
      'Positioned of a nested Stack':
          'Stack(children: [Stack(clipBehavior: Clip.none, children: [Positioned(top: -1)])])',
      'childless Container': 'Container(width: 10)',
      'Container with child': "Container(child: Text('a'))",
      'ClipRect': "ClipRect(child: Text('a'))",
      'ClipRRect': "ClipRRect(child: Text('a'))",
      'ClipOval': "ClipOval(child: Text('a'))",
      'named constant insets':
          'Stack(children: [Positioned(top: kGap, left: kZero, right: kGap, bottom: kGap)])',
      'static constant insets':
          'Stack(children: [Positioned(top: Spacing.zero, left: Spacing.zero, right: Spacing.zero, bottom: Spacing.zero)])',
      'parenthesized and computed constant insets':
          'Stack(children: [Positioned(top: (0), left: ((kGap)), right: kGap * 2, bottom: 0)])',
      // Closure-built children are deliberately not followed.
      'map toList children':
          'Stack(children: others.map((w) => Positioned(top: 1, child: w)).toList())',
      'List.generate children':
          'Stack(children: List.generate(2, (i) => Positioned(top: 1)))',
    };

    good.forEach((String name, String source) {
      test(name, () async {
        expect(await _codesFor(source), isEmpty);
      });
    });
  });
}
