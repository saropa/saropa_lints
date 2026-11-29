// Resolved-analyzer regression tests for the `*Transition` reduced-motion
// search in `avoid_motion_without_reduce`. The search used to look only at an
// enclosing class, so gated transitions in extensions, mixins and top-level
// functions were reported.
//
// Flutter does not resolve in the harness, so the preamble declares minimal
// local stand-ins; the rule matches on the type name, which these satisfy.
library;

import 'package:saropa_lints/src/rules/ui/accessibility_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _preamble = '''
class FadeTransition {
  const FadeTransition({Object? opacity, Object? child});
}
class MediaQuery {
  static bool disableAnimationsOf(Object context) => false;
}
class Host {}
''';

/// A gated transition body shared by every "silent" case.
const String _gatedBody = '''
    final bool off = MediaQuery.disableAnimationsOf(context);
    return FadeTransition(opacity: off ? 1 : 0);
''';

/// An ungated transition body shared by every "reported" case.
const String _ungatedBody = '''
    return FadeTransition(opacity: 0);
''';

/// Number of diagnostics the rule reports for [body] after the preamble.
Future<int> _count(String body) async => (await runRuleResolved(
  AvoidMotionWithoutReduceRule(),
  '$_preamble\n$body',
)).length;

/// Wraps [body] in a method inside the declaration opened by [header].
String _member(String header, String body) =>
    '$header {\n  Object build(Object context) {\n$body  }\n}\n';

void main() {
  group('avoid_motion_without_reduce - Transition enclosing declaration', () {
    // Every declaration kind that can hold a widget-building body. The enum
    // header carries its mandatory constant before the member.
    const Map<String, String> headers = <String, String>{
      'class': 'class A',
      'extension': 'extension FadeView on Host',
      'mixin': 'mixin FadeMixin',
      'enum': 'enum Kind {\n  one;\n',
      'extension type': 'extension type Wrapped(Host host)',
    };

    // The enum header already opens its brace, so it is assembled by hand.
    String declare(String kind, String body) => kind == 'enum'
        ? '${headers[kind]}\n  Object build(Object context) {\n$body  }\n}\n'
        : _member(headers[kind]!, body);

    for (final String kind in headers.keys) {
      test('gated transition in $kind is silent', () async {
        expect(await _count(declare(kind, _gatedBody)), 0);
      });

      test('ungated transition in $kind is reported', () async {
        expect(await _count(declare(kind, _ungatedBody)), 1);
      });
    }

    test('gated transition in a top-level function is silent', () async {
      expect(await _count('Object f(Object context) {\n$_gatedBody}\n'), 0);
    });

    test('ungated transition in a top-level function is reported', () async {
      expect(await _count('Object f(Object context) {\n$_ungatedBody}\n'), 1);
    });

    // The search must stop at the enclosing declaration: a guard in a sibling
    // top-level declaration says nothing about this transition.
    test('guard in a sibling declaration does not excuse', () async {
      expect(
        await _count(
          'Object gated(Object context) {\n$_gatedBody}\n'
          'extension Other on Host {\n'
          '  Object build() {\n$_ungatedBody  }\n}\n',
        ),
        1,
      );
    });
  });
}
