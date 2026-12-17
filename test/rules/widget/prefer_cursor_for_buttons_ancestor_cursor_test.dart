// Regression tests for prefer_cursor_for_buttons: a GestureDetector under an
// ancestor that already sets the cursor (FocusableActionDetector.mouseCursor
// or MouseRegion.cursor) must be silent; the same detector without one must
// still be reported.
//
// Flutter does not resolve in the harness, so the preamble declares minimal
// local stand-ins; the rule matches on type names.
library;

import 'package:saropa_lints/src/rules/widget/widget_patterns_avoid_prefer_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _preamble = '''
typedef Cb = void Function();
class Widget { const Widget(); }
class StatelessWidget extends Widget { const StatelessWidget(); }
class Holder extends StatelessWidget { const Holder(); }
class SystemMouseCursors { static const Object click = Object(); }
class FocusableActionDetector extends Widget {
  const FocusableActionDetector({this.mouseCursor, this.child});
  final Object? mouseCursor;
  final Object? child;
}
class MouseRegion extends Widget {
  const MouseRegion({this.cursor, this.child});
  final Object? cursor;
  final Object? child;
}
class GestureDetector extends Widget {
  const GestureDetector({this.onTap, this.child});
  final Cb? onTap;
  final Object? child;
}
void tap() {}
''';

/// Number of diagnostics the rule reports for [body] wrapped in a function.
Future<int> _count(String body) async => (await runRuleResolved(
  PreferCursorForButtonsRule(),
  '$_preamble\nObject f() {\n$body\n}\n',
)).length;

void main() {
  group('prefer_cursor_for_buttons ancestor cursor', () {
    test('FocusableActionDetector with mouseCursor is silent', () async {
      expect(
        await _count(
          'return FocusableActionDetector(mouseCursor: SystemMouseCursors.click,'
          ' child: GestureDetector(onTap: tap));',
        ),
        0,
      );
    });

    test('MouseRegion with cursor is silent', () async {
      expect(
        await _count(
          'return MouseRegion(cursor: SystemMouseCursors.click,'
          ' child: GestureDetector(onTap: tap));',
        ),
        0,
      );
    });

    test('ancestor several levels up is silent', () async {
      expect(
        await _count(
          'return MouseRegion(cursor: SystemMouseCursors.click,'
          ' child: FocusableActionDetector('
          'child: GestureDetector(onTap: tap)));',
        ),
        0,
      );
    });

    test('FocusableActionDetector without mouseCursor is reported', () async {
      expect(
        await _count(
          'return FocusableActionDetector('
          'child: GestureDetector(onTap: tap));',
        ),
        1,
      );
    });

    test('plain GestureDetector is still reported', () async {
      expect(await _count('return GestureDetector(onTap: tap);'), 1);
    });
  });
}
