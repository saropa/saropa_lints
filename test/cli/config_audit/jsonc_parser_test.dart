/// Tests for the config-audit JSONC reader, string scanner and positions.
///
/// The reader replaces `jsonDecode` because VS Code files carry comments and
/// trailing commas and the audit needs duplicates and offsets, so each of
/// those behaviors gets a positive case and the strict (ARB) mode gets the
/// negative ones.
library;

import 'package:saropa_lints/src/cli/config_audit/jsonc_nodes.dart';
import 'package:saropa_lints/src/cli/config_audit/jsonc_parser.dart';
import 'package:saropa_lints/src/cli/config_audit/source_text.dart';
import 'package:test/test.dart';

void main() {
  group('lenient JSONC', () {
    test('accepts line/block comments and trailing commas', () {
      const String text = '''
{
  // line comment
  "a": 1, /* block */
  "b": [true, false, null,],
}''';
      final JsonObject root = parseJsonc(text) as JsonObject;
      expect(root.toDart(), <String, Object?>{
        'a': 1,
        'b': <Object?>[true, false, null],
      });
    });

    test('keeps // and /* inside strings as text', () {
      const String text = '{"url": "https://x.test/a", "glob": "a/*.dart"}';
      final Object? value = parseJsonc(text).toDart();
      expect(value, <String, Object?>{
        'url': 'https://x.test/a',
        'glob': 'a/*.dart',
      });
    });

    test('keeps duplicate keys in order with offsets', () {
      const String text = '{"k": 1, "k": 2}';
      final JsonObject root = parseJsonc(text) as JsonObject;
      expect(root.members.map((JsonMember m) => m.key), <String>['k', 'k']);
      expect(root.countOf('k'), 2);
      expect(root.members[0].keyStart, 1);
      expect(root.members[1].keyStart, 9);
      expect(root.members[0].commaOffset, 7);
      expect(root.members[1].commaOffset, isNull);
      // Last copy wins, as in VS Code.
      expect(root.toDart(), <String, Object?>{'k': 2});
    });

    test('decodes escapes and maps decoded index back to source', () {
      const String text = r'{"m": "a\nb\u00e9c"}';
      final JsonObject root = parseJsonc(text) as JsonObject;
      final JsonString s = root.members.single.value as JsonString;
      expect(s.value, 'a\nb${String.fromCharCode(0xE9)}c');
      // 'c' is decoded index 4; source: quote at 6, a=7, \n=8..9, b=10,
      // \u00e9=11..16, c=17.
      expect(sourceOffsetInString(text, s, 4), 17);
    });

    test('rejects unterminated input and bad tokens', () {
      expect(() => parseJsonc('{"a": 1'), throwsA(isA<JsoncParseException>()));
      expect(() => parseJsonc('{"a" 1}'), throwsA(isA<JsoncParseException>()));
      expect(
        () => parseJsonc('{"a": tru}'),
        throwsA(isA<JsoncParseException>()),
      );
      expect(
        () => parseJsonc('{"a": "x\ny"}'),
        throwsA(isA<JsoncParseException>()),
      );
    });
  });

  group('strict JSON (ARB)', () {
    test('rejects comments with the comment offset', () {
      expect(
        () => parseJsonc('{\n// c\n"a": 1}', strict: true),
        throwsA(
          isA<JsoncParseException>().having(
            (JsoncParseException e) => e.offset,
            'offset',
            2,
          ),
        ),
      );
    });

    test('rejects trailing commas', () {
      expect(
        () => parseJsonc('{"a": 1,}', strict: true),
        throwsA(isA<JsoncParseException>()),
      );
    });

    test('accepts plain JSON', () {
      expect(
        parseJsonc('{"a": [1, 2.5e3]}', strict: true).toDart(),
        <String, Object?>{
          'a': <Object?>[1, 2500.0],
        },
      );
    });
  });

  group('positions', () {
    test('LineIndex gives 1-based line/column across CRLF', () {
      final LineIndex index = LineIndex('ab\r\ncd\nef');
      expect(index.at(0), (line: 1, column: 1));
      expect(index.at(4), (line: 2, column: 1));
      expect(index.at(8), (line: 3, column: 2));
    });

    test('stripBom removes only a leading byte-order mark', () {
      expect(stripBom('${String.fromCharCode(0xFEFF)}{}'), '{}');
      expect(stripBom('{}'), '{}');
    });

    test('jsonValuesEqual ignores formatting', () {
      final JsonObject a = parseJsonc('{"x": [1, {"y": true}]}') as JsonObject;
      final JsonObject b =
          parseJsonc('{ "x" : [ 1 , { "y" : true } ] }') as JsonObject;
      expect(jsonValuesEqual(a, b), isTrue);
      final JsonObject c = parseJsonc('{"x": [1, {"y": false}]}') as JsonObject;
      expect(jsonValuesEqual(a, c), isFalse);
    });
  });
}
