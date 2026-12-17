// Resolved-analyzer regression tests for false positives in the tap-absorber,
// semantics-through-a-local, reduced-motion, text-scaler, painter, ISO date
// slice and fromLTRB paths. Each silent case is paired with a near miss that
// must still be reported.
//
// Flutter does not resolve in the harness, so the preamble declares minimal
// local stand-ins; the rules match on type and element names.
library;

import 'package:saropa_lints/src/rules/platforms/ios_capabilities_permissions_rules.dart';
import 'package:saropa_lints/src/rules/ui/accessibility_rules.dart';
import 'package:saropa_lints/src/rules/ui/internationalization_rules.dart';
import 'package:saropa_lints/src/rules/widget/widget_patterns_avoid_prefer_rules.dart';
import 'package:saropa_lints/src/rules/widget/widget_patterns_require_rules.dart';
import 'package:saropa_lints/src/saropa_lint_rule.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _preamble = '''
typedef Cb = void Function();
class Widget { const Widget(); }
class StatelessWidget extends Widget { const StatelessWidget(); }
class Holder extends StatelessWidget { const Holder(); }
class Semantics extends Widget {
  const Semantics({this.onTap, this.onLongPress, this.button, this.child});
  final Cb? onTap;
  final Cb? onLongPress;
  final bool? button;
  final Object? child;
}
class GestureDetector extends Widget {
  const GestureDetector({
    this.onTap,
    this.onLongPress,
    this.excludeFromSemantics,
    this.child,
  });
  final Cb? onTap;
  final Cb? onLongPress;
  final bool? excludeFromSemantics;
  final Object? child;
}
class Scaffold extends Widget { const Scaffold({Object? body}); }
class Column extends Widget { const Column({List<Object>? children}); }
class AnimatedSize extends Widget {
  const AnimatedSize({Duration? duration, Object? child});
}
class TextScaler {
  const TextScaler.linear(double factor);
  static const TextScaler noScaling = TextScaler.linear(1);
  double scale(double size) => size;
}
class TextStyle {
  const TextStyle({double? fontSize});
}
class TextSpan {
  const TextSpan({TextStyle? style});
}
class TextPainter {
  const TextPainter({TextSpan? text, TextScaler? textScaler});
}
class Text extends Widget {
  const Text(String s, {TextStyle? style, TextScaler? textScaler});
}
class EdgeInsets {
  const EdgeInsets.fromLTRB(double l, double t, double r, double b);
}
class Motion {
  static bool isMotionReduced() => false;
}
void tap() {}
''';

/// Number of diagnostics [rule] reports for [code] after the preamble.
Future<int> _count(SaropaLintRule rule, String code) async =>
    (await runRuleResolved(rule, '$_preamble\n$code\n')).length;

/// Wraps statements in a function so locals and returns are legal.
String _fn(String body) => 'Object f(bool flag) {\n$body\n}';

void main() {
  group('empty onTap tap absorber', () {
    // All four rules named in the report share one helper.
    final Map<String, SaropaLintRule Function()> rules = {
      'avoid_gesture_only_interactions': AvoidGestureOnlyInteractionsRule.new,
      'require_button_semantics': RequireButtonSemanticsRule.new,
      'require_focus_indicator': RequireFocusIndicatorRule.new,
      'require_hover_states': RequireHoverStatesRule.new,
      'prefer_cursor_for_buttons': PreferCursorForButtonsRule.new,
    };
    for (final MapEntry<String, SaropaLintRule Function()> e in rules.entries) {
      test('${e.key}: empty onTap is silent', () async {
        expect(
          await _count(
            e.value(),
            _fn('return GestureDetector(onTap: () {/* absorb */});'),
          ),
          0,
        );
      });

      test('${e.key}: non-empty onTap is reported', () async {
        expect(
          await _count(
            e.value(),
            _fn('return GestureDetector(onTap: () { tap(); });'),
          ),
          1,
        );
      });
    }

    test('a real callback beside the empty one is reported', () async {
      expect(
        await _count(
          AvoidGestureOnlyInteractionsRule(),
          _fn('return GestureDetector(onTap: () {}, onLongPress: tap);'),
        ),
        1,
      );
    });
  });

  group('Semantics applied through a local', () {
    const String detector =
        'final detector = GestureDetector('
        'excludeFromSemantics: true, onLongPress: tap);\n';

    for (final SaropaLintRule Function() create in <SaropaLintRule Function()>[
      AvoidGestureOnlyInteractionsRule.new,
      RequireButtonSemanticsRule.new,
    ]) {
      final String name = create().code.lowerCaseName;

      test('$name: wrapped local is silent', () async {
        expect(
          await _count(
            create(),
            _fn(
              '${detector}return Semantics(onLongPress: tap, child: detector);',
            ),
          ),
          0,
        );
      });

      test('$name: conditional value flowing through two locals', () async {
        expect(
          await _count(
            create(),
            _fn(
              'final pressed = flag ? GestureDetector('
              'excludeFromSemantics: true, onLongPress: tap) : null;\n'
              'final body = flag ? pressed : Holder();\n'
              'return Semantics(onLongPress: flag ? tap : null, child: body);',
            ),
          ),
          0,
        );
      });

      test('$name: one bare read keeps the report', () async {
        expect(
          await _count(
            create(),
            _fn(
              '${detector}if (flag) return detector;\n'
              'return Semantics(onLongPress: tap, child: detector);',
            ),
          ),
          1,
        );
      });

      test('$name: unwrapped local is reported', () async {
        expect(await _count(create(), _fn('${detector}return detector;')), 1);
      });

      // Regression: layers and page boundaries inside the initializer were
      // forgotten at the local, so a Semantics around a whole local page
      // silenced the detector deep inside it.
      test('$name: Semantics around a local page is reported', () async {
        expect(
          await _count(
            create(),
            _fn(
              'final page = Scaffold(body: Column(children: [GestureDetector('
              'excludeFromSemantics: true, onLongPress: tap)]));\n'
              'return Semantics(onLongPress: tap, button: true, child: page);',
            ),
          ),
          1,
        );
      });

      test('$name: local deeper than the layer budget is reported', () async {
        expect(
          await _count(
            create(),
            _fn(
              'final deep = Semantics(child: Semantics(child: Semantics('
              'child: Semantics(child: GestureDetector('
              'excludeFromSemantics: true, onLongPress: tap)))));\n'
              'return Semantics(onLongPress: tap, button: true, child: deep);',
            ),
          ),
          1,
        );
      });

      test('$name: one wrapper inside the local is silent', () async {
        expect(
          await _count(
            create(),
            _fn(
              'final near = Semantics(child: GestureDetector('
              'excludeFromSemantics: true, onLongPress: tap));\n'
              'return Semantics(onLongPress: tap, button: true, child: near);',
            ),
          ),
          0,
        );
      });
    }

    test('require_button_semantics: tap detector still needs button', () async {
      expect(
        await _count(
          RequireButtonSemanticsRule(),
          _fn(
            'final d = GestureDetector(excludeFromSemantics: true, onTap: tap);\n'
            'return Semantics(onTap: tap, child: d);',
          ),
        ),
        1,
      );
    });
  });

  group('avoid_motion_without_reduce - early return', () {
    Future<int> run(String guard) => _count(
      AvoidMotionWithoutReduceRule(),
      'Object f(Duration d, Duration other, bool flag) {\n'
      '  $guard\n  return AnimatedSize(duration: d);\n}',
    );

    for (final String guard in <String>[
      'if (Motion.isMotionReduced()) return 0;',
      'if (flag || Motion.isMotionReduced()) { return 0; }',
      'if (d == Duration.zero) return 0;',
      'if (Duration.zero == d) return 0;',
    ]) {
      test('silent after: $guard', () async => expect(await run(guard), 0));
    }

    for (final String guard in <String>[
      '',
      'if (!Motion.isMotionReduced()) return 0;',
      'if (flag && Motion.isMotionReduced()) return 0;',
      'if (Motion.isMotionReduced()) { flag = false; }',
      'if (other == Duration.zero) return 0;',
      'if (flag) return 0;',
    ]) {
      test('reported after: $guard', () async => expect(await run(guard), 1));
    }
  });

  // A flag named only `reduce` is credited in the early-exit condition, but
  // only as a bool read: the Iterable `reduce` method and non-bool members
  // named `reduce` must not silence the report.
  group('avoid_motion_without_reduce - flag named reduce', () {
    Future<int> run(String guard) => _count(
      AvoidMotionWithoutReduceRule(),
      'class Opts { const Opts(this.reduce); final bool reduce; }\n'
      'Object f(Duration d, bool reduce, Opts o, List<bool> bits) {\n'
      '  $guard\n  return AnimatedSize(duration: d);\n}',
    );

    for (final String guard in <String>[
      'if (reduce) return 0;',
      'if (o.reduce) { return 0; }',
      'if (bits.isEmpty || reduce) return 0;',
    ]) {
      test('silent after: $guard', () async => expect(await run(guard), 0));
    }

    for (final String guard in <String>[
      'if (!reduce) return 0;',
      'if (reduce && bits.isEmpty) return 0;',
      'if (bits.reduce((a, b) => a && b)) return 0;',
      'if (reduce) { bits.clear(); }',
    ]) {
      test('reported after: $guard', () async => expect(await run(guard), 1));
    }
  });

  group('prefer_scalable_text - size already scaled', () {
    Future<int> run(String setup, String size) => _count(
      PreferScalableTextRule(),
      'Object f(TextScaler s, double raw) {\n  $setup\n'
      "  return Text('a', style: TextStyle(fontSize: $size), "
      'textScaler: TextScaler.noScaling);\n}',
    );

    test('local from TextScaler.scale is silent', () async {
      expect(await run('final px = s.scale(14);', 'px'), 0);
    });

    test('arithmetic on a scale ratio is silent', () async {
      expect(await run('final ratio = s.scale(14) / 14;', 'raw * ratio'), 0);
    });

    test('literal size with noScaling is reported', () async {
      expect(await run('', '14'), 1);
    });

    test('untraceable parameter is reported', () async {
      expect(await run('', 'raw'), 1);
    });

    test('dividing by a scaled size is reported', () async {
      expect(await run('final px = s.scale(14);', 'raw / px'), 1);
    });

    // Parameter tracing: the size is scaled by the caller of a private helper.
    Future<int> helper(String callers, {String vis = '_'}) => _count(
      PreferScalableTextRule(),
      'Object ${vis}build(double size) => Text(\'a\', '
      'style: TextStyle(fontSize: size), textScaler: TextScaler.noScaling);\n'
      'Object f(TextScaler s, double raw) {\n  $callers\n}',
    );

    test('private helper whose only caller scales is silent', () async {
      expect(await helper('return _build(s.scale(14));'), 0);
    });

    test('private helper with one unscaled caller is reported', () async {
      expect(await helper('_build(s.scale(14));\n  return _build(raw);'), 1);
    });

    test('public helper keeps reporting', () async {
      expect(await helper('return build(s.scale(14));', vis: ''), 1);
    });

    test('torn-off private helper keeps reporting', () async {
      expect(
        await helper('final g = _build;\n  return _build(s.scale(14));'),
        1,
      );
    });
  });

  group('require_ios_accessibility_large_text - painter opt-out', () {
    Future<int> run(String scaler) => _count(
      RequireIosAccessibilityLargeTextRule(),
      _fn(
        'return TextPainter(text: TextSpan(style: TextStyle(fontSize: 11))'
        '$scaler);',
      ),
    );

    test('explicit noScaling is silent', () async {
      expect(await run(', textScaler: TextScaler.noScaling'), 0);
    });

    test('omitted scaler is reported', () async => expect(await run(''), 1));

    test('linear(1) is reported', () async {
      expect(await run(', textScaler: TextScaler.linear(1)'), 1);
    });
  });

  group('avoid_manual_date_formatting - ISO slice', () {
    Future<int> run(String name) => _count(
      AvoidManualDateFormattingRule(),
      'String $name(DateTime d) => d.toIso8601String().substring(0, 10);',
    );

    test('day bucket helper is silent', () async {
      expect(await run('dayBucket'), 0);
    });

    test('display helper is reported', () async {
      expect(await run('isoLabel'), 1);
    });

    // Regression: `id` / `tag` matched as substrings, exempting display
    // builders whose names merely contain those letters.
    for (final String name in <String>[
      'buildSidebar',
      'providerLabel',
      'validUntilText',
      'stageLabel',
    ]) {
      test('$name (token only inside a word) is reported', () async {
        expect(await run(name), 1);
      });
    }

    // Regression: `userIDs` (all-caps run + plural s) split into `I`, `Ds`
    // and lost its `id` token; `userIds` / `userID` pin the other spellings.
    for (final String name in <String>[
      'cacheKey',
      'userIdText',
      'day_tags',
      'userIDs',
      'userIds',
      'userID',
    ]) {
      test('$name (whole key word) is silent', () async {
        expect(await run(name), 0);
      });
    }
  });

  group('require_rtl_layout_support - fromLTRB', () {
    Future<int> run(String args) => _count(
      RequireRtlLayoutSupportRule(),
      'class W extends StatelessWidget {\n'
      '  Object build(double a, double b) => EdgeInsets.fromLTRB($args);\n}',
    );

    for (final String args in <String>[
      '8, 0, 8, 4',
      '8, 0, 8.0, 4',
      'a, 0, a, b',
      '-a, 0, -a, 0',
    ]) {
      test(
        'symmetric ($args) is silent',
        () async => expect(await run(args), 0),
      );
    }

    for (final String args in <String>[
      '8, 0, 4, 0',
      'a, 0, b, 0',
      '-a, 0, a, 0',
    ]) {
      test('asymmetric ($args) is reported', () async {
        expect(await run(args), 1);
      });
    }
  });
}
