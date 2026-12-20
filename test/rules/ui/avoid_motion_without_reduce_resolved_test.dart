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
class Duration {
  const Duration({int milliseconds = 0});
  static const Duration zero = Duration();
}
class AnimatedSwitcher {
  const AnimatedSwitcher({Object? duration, Object? child});
}
class AlwaysStoppedAnimation<T> {
  const AlwaysStoppedAnimation(T value);
}
const Object kAlwaysCompleteAnimation = Object();
const Object kAlwaysDismissedAnimation = Object();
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

  group('avoid_motion_without_reduce - zero duration via local flag', () {
    test('ternary zero gated by a preference local is silent', () async {
      expect(
        await _count('''
Object f(Object context) {
  final bool isReduced = MediaQuery.disableAnimationsOf(context);
  return AnimatedSwitcher(
    duration: isReduced ? Duration.zero : const Duration(milliseconds: 1400),
  );
}
'''),
        0,
      );
    });

    test('ternary zero with no preference read is reported', () async {
      expect(
        await _count('''
Object f(bool flag) {
  return AnimatedSwitcher(
    duration: flag ? Duration.zero : const Duration(milliseconds: 1400),
  );
}
'''),
        1,
      );
    });

    test(
      'plain duration with the preference read elsewhere is reported',
      () async {
        expect(
          await _count('''
Object f(Object context) {
  final bool isReduced = MediaQuery.disableAnimationsOf(context);
  return AnimatedSwitcher(duration: const Duration(milliseconds: 1400));
}
'''),
          1,
        );
      },
    );
  });

  group('avoid_motion_without_reduce - duration held in a local', () {
    /// Count for a widget animating with a local [declaration] named `fade`.
    Future<int> countLocal(String declaration) => _count('''
Object f(Object context, bool flag) {
  final bool isReduced = MediaQuery.disableAnimationsOf(context);
  $declaration
  return AnimatedSwitcher(duration: fade);
}
''');

    const String gated =
        'isReduced ? Duration.zero : const Duration(milliseconds: 300)';

    test('final local with a gated zero ternary is silent', () async {
      expect(await countLocal('final Duration fade = $gated;'), 0);
    });

    test('const zero local is silent', () async {
      expect(await countLocal('const Duration fade = Duration.zero;'), 0);
    });

    test('final local with a constant duration is reported', () async {
      expect(
        await countLocal(
          'final Duration fade = const Duration(milliseconds: 300);',
        ),
        1,
      );
    });

    // A later assignment could drop the zero branch.
    test('reassignable local is reported', () async {
      expect(await countLocal('Duration fade = $gated;'), 1);
    });

    test('chain of final locals ending in a gated ternary is silent', () async {
      expect(
        await countLocal(
          'final Duration a = $gated; final Duration b = a; '
          'final Duration fade = b;',
        ),
        0,
      );
    });

    test('chain ending in a constant duration is reported', () async {
      expect(
        await countLocal(
          'final Duration a = const Duration(milliseconds: 300); '
          'final Duration fade = a;',
        ),
        1,
      );
    });

    // The restriction on reassignable locals applies to every step.
    test('chain through a reassignable local is reported', () async {
      expect(
        await countLocal('Duration a = $gated; final Duration fade = a;'),
        1,
      );
    });

    // Invalid code, but analyzed while being typed: the walk must terminate.
    test('cyclic chain terminates and is reported', () async {
      expect(
        await countLocal('final Duration a = fade; final Duration fade = a;'),
        1,
      );
    });
  });

  group('avoid_motion_without_reduce - zero branch polarity', () {
    /// Count for a widget whose `duration:` is [duration], in a function that
    /// reads the preference into `isReduced`.
    Future<int> countDuration(String duration, {String locals = ''}) =>
        _count('''
Object f(Object context, bool flag) {
  final bool isReduced = MediaQuery.disableAnimationsOf(context);
  $locals
  return AnimatedSwitcher(duration: $duration);
}
''');

    const String full = 'const Duration(milliseconds: 300)';

    // Zero sits on the reduced-motion path: silent.
    const Map<String, String> gated = <String, String>{
      'plain flag': 'isReduced ? Duration.zero : $full',
      'negated flag': '!isReduced ? $full : Duration.zero',
      'or with another test': 'isReduced || flag ? Duration.zero : $full',
      'and of negations': '!isReduced && flag ? $full : Duration.zero',
      'compared to false': 'isReduced == false ? $full : Duration.zero',
      'direct read':
          'MediaQuery.disableAnimationsOf(context) ? Duration.zero : $full',
    };

    // Motion still plays for a user who asked for none: reported.
    const Map<String, String> ungated = <String, String>{
      'inverted flag': 'isReduced ? $full : Duration.zero',
      'negated flag': '!isReduced ? Duration.zero : $full',
      'unrelated flag': 'flag ? Duration.zero : $full',
      'and with another test': 'isReduced && flag ? Duration.zero : $full',
      'inverted direct read':
          'MediaQuery.disableAnimationsOf(context) ? $full : Duration.zero',
    };

    gated.forEach((String name, String duration) {
      test('$name is silent', () async {
        expect(await countDuration(duration), 0);
      });
    });

    ungated.forEach((String name, String duration) {
      test('$name is reported', () async {
        expect(await countDuration(duration), 1);
      });
    });

    test('negated local chain is silent', () async {
      expect(
        await countDuration(
          'animate ? $full : Duration.zero',
          locals: 'final bool animate = !isReduced;',
        ),
        0,
      );
    });

    test('negated local chain with inverted branches is reported', () async {
      expect(
        await countDuration(
          'animate ? Duration.zero : $full',
          locals: 'final bool animate = !isReduced;',
        ),
        1,
      );
    });

    test('zero held in a const local is silent', () async {
      expect(
        await countDuration(
          'isReduced ? none : $full',
          locals: 'const Duration none = Duration.zero;',
        ),
        0,
      );
    });

    test('field assigned from the preference is silent', () async {
      expect(
        await _count('''
class A {
  bool _off = false;
  void read(Object context) {
    _off = MediaQuery.disableAnimationsOf(context);
  }
  Object build() => AnimatedSwitcher(duration: _off ? Duration.zero : $full);
}
'''),
        0,
      );
    });

    test('helper method returning the preference is silent', () async {
      expect(
        await _count('''
class A {
  bool _off(Object context) {
    return MediaQuery.disableAnimationsOf(context);
  }

  Object build(Object context) =>
      AnimatedSwitcher(duration: _off(context) ? Duration.zero : $full);
}
'''),
        0,
      );
    });

    test('self-referencing definitions terminate and are reported', () async {
      expect(
        await _count('''
class A {
  bool get a => b;
  bool get b => a;
  Object build() => AnimatedSwitcher(duration: a ? Duration.zero : $full);
}
'''),
        1,
      );
    });

    test('getter returning the preference is silent', () async {
      expect(
        await _count('''
class A {
  Object context = Object();
  bool get _off => MediaQuery.disableAnimationsOf(context);
  Object build() => AnimatedSwitcher(duration: _off ? Duration.zero : $full);
}
'''),
        0,
      );
    });
  });

  group('avoid_motion_without_reduce - constant animation', () {
    test('constant animation held in a final local is silent', () async {
      expect(
        await _count(
          'Object f() {\n'
          '  final Object still = const AlwaysStoppedAnimation<double>(1);\n'
          '  return FadeTransition(opacity: still);\n'
          '}\n',
        ),
        0,
      );
    });

    test('AlwaysStoppedAnimation is silent', () async {
      expect(
        await _count(
          'Object f(double o) => '
          'FadeTransition(opacity: AlwaysStoppedAnimation<double>(o));\n',
        ),
        0,
      );
    });

    test('const AlwaysStoppedAnimation is silent', () async {
      expect(
        await _count(
          'Object f() => '
          'FadeTransition(opacity: const AlwaysStoppedAnimation<double>(1));\n',
        ),
        0,
      );
    });

    test(
      'kAlwaysCompleteAnimation and kAlwaysDismissedAnimation are silent',
      () async {
        expect(
          await _count(
            'Object f() => FadeTransition(opacity: kAlwaysCompleteAnimation);\n'
            'Object g() => FadeTransition(opacity: kAlwaysDismissedAnimation);\n',
          ),
          0,
        );
      },
    );

    test('controller-driven transition is still reported', () async {
      expect(
        await _count('Object f(Object c) => FadeTransition(opacity: c);\n'),
        1,
      );
    });
  });
}
