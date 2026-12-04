/// JSON string-literal scanning for the config-audit JSONC reader.
///
/// Split from the parser to keep each file small. The scanner decodes
/// escapes only when one is present, so the common escape-free string is a
/// single substring copy (ARB files can hold hundreds of thousands).
library;

import 'jsonc_nodes.dart';

const int _quote = 0x22;
const int _backslash = 0x5C;

/// Single-character escapes: escape letter -> decoded code unit.
const Map<int, int> _simpleEscapes = <int, int>{
  0x22: 0x22, // \"
  0x5C: 0x5C, // \\
  0x2F: 0x2F, // \/
  0x62: 0x08, // \b
  0x66: 0x0C, // \f
  0x6E: 0x0A, // \n
  0x72: 0x0D, // \r
  0x74: 0x09, // \t
};

/// Reads the string literal whose opening quote is at [start] in [text].
///
/// Returns the decoded value and the offset just past the closing quote.
/// Throws [JsoncParseException] for unterminated strings, raw control
/// characters (JSON forbids them, newlines included) and bad escapes.
({String value, int end}) readJsonString(String text, int start) {
  StringBuffer? buffer;
  int pos = start + 1;
  int runStart = pos;
  while (true) {
    if (pos >= text.length) {
      throw JsoncParseException('Unterminated string', start);
    }
    final int c = text.codeUnitAt(pos);
    if (c == _quote) break;
    if (c < 0x20) throw JsoncParseException('Control character in string', pos);
    if (c != _backslash) {
      pos++;
      continue;
    }
    buffer ??= StringBuffer();
    buffer.write(text.substring(runStart, pos));
    final ({int unit, int length}) escape = _readEscape(text, pos);
    buffer.writeCharCode(escape.unit);
    pos += escape.length;
    runStart = pos;
  }
  final String tail = text.substring(runStart, pos);
  final String value = buffer == null ? tail : (buffer..write(tail)).toString();
  return (value: value, end: pos + 1);
}

/// Decodes the escape whose backslash is at [pos]: its code unit and
/// source length (2, or 6 for `\uXXXX`).
({int unit, int length}) _readEscape(String text, int pos) {
  if (pos + 1 >= text.length) {
    throw JsoncParseException('Unterminated escape', pos);
  }
  final int kind = text.codeUnitAt(pos + 1);
  final int? simple = _simpleEscapes[kind];
  if (simple != null) return (unit: simple, length: 2);
  // `\uXXXX` is the only other legal escape.
  final int? unit = kind == 0x75 && pos + 6 <= text.length
      ? int.tryParse(text.substring(pos + 2, pos + 6), radix: 16)
      : null;
  // `int.tryParse` accepts a sign, so reject the negative it can produce.
  if (unit == null || unit < 0) {
    throw JsoncParseException('Invalid escape', pos);
  }
  return (unit: unit, length: 6);
}
