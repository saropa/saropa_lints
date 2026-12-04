/// Small position-preserving JSONC reader for the config audit.
///
/// Accepts `//` line comments, `/* */` block comments and trailing commas
/// (VS Code's JSONC dialect) unless `strict` is set, in which case it is a
/// plain JSON reader (ARB files are read by gen-l10n with `json.decode`, so a
/// comment there is a real error). Duplicate keys are kept, not merged.
library;

import 'jsonc_nodes.dart';
import 'jsonc_string.dart';

export 'jsonc_nodes.dart' show JsoncParseException;

/// Parses [text] into a node tree; throws [JsoncParseException] on bad input.
JsonNode parseJsonc(String text, {bool strict = false}) =>
    _JsoncParser(text, strict).parseDocument();

// Code units the parser branches on, named so the switch reads as grammar.
const int _quote = 0x22;
const int _slash = 0x2F;
const int _star = 0x2A;
const int _comma = 0x2C;
const int _colon = 0x3A;
const int _openBrace = 0x7B;
const int _closeBrace = 0x7D;
const int _openBracket = 0x5B;
const int _closeBracket = 0x5D;
const int _newline = 0x0A;

/// JSON number grammar, matched in place so numbers keep their offsets.
final RegExp _numberPattern = RegExp(
  r'-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?',
);

/// Recursive-descent parser over UTF-16 code units of one document.
class _JsoncParser {
  _JsoncParser(this._text, this._strict);

  final String _text;
  final bool _strict;
  int _pos = 0;

  /// Parses exactly one top-level value surrounded by optional trivia.
  JsonNode parseDocument() {
    _skipTrivia();
    final JsonNode value = _parseValue();
    _skipTrivia();
    if (_pos < _text.length) _fail('Unexpected content after the value');
    return value;
  }

  /// Never returns: raises a parse error at the current position.
  Never _fail(String message) => throw JsoncParseException(message, _pos);

  /// True when the next code unit is [unit] (false at end of input).
  bool _peekIs(int unit) =>
      _pos < _text.length && _text.codeUnitAt(_pos) == unit;

  /// Skips whitespace and, unless strict, comments.
  void _skipTrivia() {
    while (_pos < _text.length) {
      final int c = _text.codeUnitAt(_pos);
      // Space, tab, CR, LF are the only JSON whitespace characters.
      if (c == 0x20 || c == 0x09 || c == 0x0D || c == _newline) {
        _pos++;
        continue;
      }
      if (c != _slash || _pos + 1 >= _text.length) return;
      final int next = _text.codeUnitAt(_pos + 1);
      if (next != _slash && next != _star) return;
      if (_strict) _fail('Comments are not allowed in JSON');
      _skipComment(next == _slash);
    }
  }

  /// Skips one comment starting at `_pos`; a line comment ends at LF.
  void _skipComment(bool isLine) {
    if (isLine) {
      final int nl = _text.indexOf('\n', _pos);
      _pos = nl < 0 ? _text.length : nl;
      return;
    }
    final int close = _text.indexOf('*/', _pos + 2);
    if (close < 0) _fail('Unterminated block comment');
    _pos = close + 2;
  }

  /// Dispatches on the first character of a value.
  JsonNode _parseValue() {
    if (_pos >= _text.length) _fail('Unexpected end of input');
    final int c = _text.codeUnitAt(_pos);
    if (c == _openBrace) return _parseObject();
    if (c == _openBracket) return _parseArray();
    if (c == _quote) return _parseString();
    return _parseLiteral();
  }

  /// Parses `{ ... }`, recording each member's trailing comma position.
  JsonObject _parseObject() {
    final int start = _pos++;
    final List<JsonMember> members = <JsonMember>[];
    _skipTrivia();
    while (!_peekIs(_closeBrace)) {
      final JsonMember member = _parseMember();
      members.add(member);
      member.commaOffset = _parseSeparator(_closeBrace);
    }
    _pos++;
    return JsonObject(start, _pos, members);
  }

  /// Parses `"key": value` with the cursor on the key's opening quote.
  JsonMember _parseMember() {
    if (!_peekIs(_quote)) _fail('Expected a quoted property name');
    final JsonString key = _parseString();
    _skipTrivia();
    if (!_peekIs(_colon)) _fail("Expected ':' after the property name");
    _pos++;
    _skipTrivia();
    return JsonMember(
      key: key.value,
      keyStart: key.start,
      keyEnd: key.end,
      value: _parseValue(),
    );
  }

  /// Parses `[ ... ]`.
  JsonArray _parseArray() {
    final int start = _pos++;
    final List<JsonNode> items = <JsonNode>[];
    _skipTrivia();
    while (!_peekIs(_closeBracket)) {
      items.add(_parseValue());
      _parseSeparator(_closeBracket);
    }
    _pos++;
    return JsonArray(start, _pos, items);
  }

  /// After an element, consumes a comma (returning its offset) or checks
  /// that [closer] follows. Trailing commas are JSONC-only.
  int? _parseSeparator(int closer) {
    _skipTrivia();
    if (_peekIs(_comma)) {
      final int comma = _pos++;
      _skipTrivia();
      if (_strict && _peekIs(closer)) _fail('Trailing comma is not allowed');
      return comma;
    }
    if (!_peekIs(closer)) _fail("Expected ',' or a closing bracket");
    return null;
  }

  /// Parses a quoted string at the opening quote (see `jsonc_string.dart`).
  JsonString _parseString() {
    final int start = _pos;
    final ({String value, int end}) read = readJsonString(_text, start);
    _pos = read.end;
    return JsonString(start, _pos, read.value);
  }

  /// Parses `true`, `false`, `null` or a number.
  JsonLiteral _parseLiteral() {
    final int start = _pos;
    for (final MapEntry<String, Object?> word in _words.entries) {
      if (_text.startsWith(word.key, _pos)) {
        _pos += word.key.length;
        return JsonLiteral(start, _pos, word.value);
      }
    }
    final Match? number = _numberPattern.matchAsPrefix(_text, _pos);
    if (number == null) _fail('Unexpected character');
    _pos = number.end;
    return JsonLiteral(start, _pos, num.parse(number.group(0)!));
  }

  static const Map<String, Object?> _words = <String, Object?>{
    'true': true,
    'false': false,
    'null': null,
  };
}
