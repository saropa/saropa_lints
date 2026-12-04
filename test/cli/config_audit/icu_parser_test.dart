/// Tests for the ICU message reader behind `arb_icu_and_encoding_health`:
/// placeholder collection, the supported subset, `use-escaping` quoting and
/// gen-l10n's relax-syntax. Split from `arb_health_test.dart` to keep each
/// test file under the 200-line limit.
library;

import 'package:saropa_lints/src/cli/config_audit/icu_parser.dart';
import 'package:test/test.dart';

void main() {
  group('parseIcuMessage', () {
    test('collects placeholders and nested choices', () {
      final IcuMessage m = parseIcuMessage(
        'Hi {name}, {count, plural, =0{none} one{{count} item} other{{n} x}}',
      )!;
      expect(m.placeholders, <String>{'name', 'count', 'n'});
      expect(m.choices.single.parts.map((IcuPart x) => x.selector), <String>[
        '=0',
        'one',
        'other',
      ]);
    });

    test('returns null outside the supported subset', () {
      expect(parseIcuMessage('unbalanced {name'), isNull);
      expect(parseIcuMessage('stray } brace'), isNull);
      expect(parseIcuMessage('{n, selectordinal, other{x}}'), isNull);
    });

    test('quotes hide braces only with use-escaping', () {
      expect(
        parseIcuMessage("a '{literal}' b", useEscaping: true)!.placeholders,
        isEmpty,
      );
      expect(parseIcuMessage("a '{literal}' b")!.placeholders, <String>{
        'literal',
      });
    });

    // Bug fix: an unmatched quote hid the rest of the message (false
    // "missing placeholder"); gen-l10n rejects it, so it is skipped now.
    test('unmatched quote under use-escaping is skipped', () {
      expect(parseIcuMessage("it's {name}", useEscaping: true), isNull);
      expect(
        parseIcuMessage("it''s {name}", useEscaping: true)!.placeholders,
        <String>{'name'},
      );
    });

    // relax-syntax mirrors flutter_tools Parser.lexIntoTokens: a `{` is an
    // argument only before a declared placeholder; a `}` closing nothing is
    // text.
    test('relax-syntax reads undeclared braces as text', () {
      final Set<String> declared = <String>{'name', 'count'};
      IcuMessage? relaxed(String s) =>
          parseIcuMessage(s, relaxedPlaceholders: declared);
      expect(relaxed('{x} and {name}')!.placeholders, <String>{'name'});
      expect(relaxed('a } b { c')!.placeholders, isEmpty);
      expect(relaxed('{ name }')!.placeholders, <String>{'name'});
      // An undeclared plural argument makes the whole construct text.
      expect(relaxed('{n, plural, one{x}}')!.choices, isEmpty);
      expect(relaxed('{count, plural, one{x}}')!.choices, hasLength(1));
      // gen-l10n's depth stays above 0 after a plural, so a later `}` is not
      // text there (it ends the message); such messages are skipped.
      expect(relaxed('{count, plural, other{x}} }'), isNull);
      expect(relaxed('{name} }')!.placeholders, <String>{'name'});
      // Strict mode keeps rejecting what relax-syntax accepts.
      expect(parseIcuMessage('a } b'), isNull);
    });
  });
}
