/// Minimal ICU message reader for the ARB health check.
///
/// Covers the subset gen-l10n accepts: text, `{name}` placeholders, and
/// `{name, plural|select, ...}` with `=N` or keyword selectors whose bodies
/// are nested messages. Two `l10n.yaml` options change how text is read,
/// mirroring flutter_tools `message_parser.dart` (`Parser.lexIntoTokens`):
/// * `use-escaping`: `'...'` quotes literal text, `''` is one quote, and an
///   unmatched quote is a lexing error;
/// * `relax-syntax`: a `{` not followed by one of the template's declared
///   placeholder names, and a `}` that closes nothing, are literal text.
///
/// Any other shape (unbalanced braces, `selectordinal`, `offset:`, argument
/// formats) returns null and the message is skipped: a disagreement with
/// gen-l10n must never become a false finding. Indexes are into the decoded
/// message string.
library;

import 'icu_model.dart';

export 'icu_model.dart' show IcuChoice, IcuMessage, IcuPart;

/// Parses [message]; null when it is outside the supported subset.
/// [relaxedPlaceholders] non-null turns on `relax-syntax`: the names the
/// TEMPLATE declares in `@key.placeholders` (gen-l10n uses the template's
/// names for every locale, translations included).
IcuMessage? parseIcuMessage(
  String message, {
  bool useEscaping = false,
  Set<String>? relaxedPlaceholders,
}) => _IcuParser(message, useEscaping, relaxedPlaceholders).run();

final RegExp _identifier = RegExp('[A-Za-z_][A-Za-z0-9_]*');
final RegExp _exactSelector = RegExp('=[0-9]+');

/// gen-l10n's `alphanumeric` token for its relaxed `{` look-ahead; wider than
/// `_identifier` on purpose so the literal-or-not decision matches exactly.
final RegExp _relaxedName = RegExp('[a-zA-Z0-9|_]+');

/// Recursive-descent reader over one message string.
class _IcuParser extends IcuCursor {
  _IcuParser(super.s, this._escaping, this._relaxed);

  final bool _escaping;

  /// Template-declared names when `relax-syntax` is on; null when strict.
  final Set<String>? _relaxed;

  /// gen-l10n's lexer `depth`, quirks included: it rises on every brace met
  /// in text mode (`{` and `}` alike) and on `{` in argument mode, and falls
  /// only on `}` in argument mode. Relaxed mode reads `}` as text only at 0,
  /// so this must match gen-l10n's count (after a plural it stays above 0).
  int _depth = 0;
  final Set<String> _placeholders = <String>{};
  final List<IcuChoice> _choices = <IcuChoice>[];

  /// Parses the whole string as a top-level message.
  IcuMessage? run() {
    try {
      _message(nested: false);
      return IcuMessage(_placeholders, _choices);
    } on IcuUnsupported {
      return null;
    }
  }

  /// Reads text and arguments; a nested message stops before its `}`.
  void _message({required bool nested}) {
    while (pos < s.length) {
      final String c = s[pos];
      if (c == '{') {
        _openInText();
      } else if (c == '}') {
        if (_closeInText(nested: nested)) return;
      } else if (_escaping && c == "'") {
        _quoted();
      } else {
        pos++;
      }
    }
    if (nested) throw const IcuUnsupported();
  }

  /// A `{` in text: literal under relax-syntax when no declared placeholder
  /// name follows it, otherwise the start of an argument.
  void _openInText() {
    if (_isLiteralOpen()) {
      pos++;
      return;
    }
    _depth++;
    _argument();
  }

  /// True when relax-syntax makes the `{` at the cursor text: gen-l10n skips
  /// whitespace and requires the next token to be a declared placeholder.
  bool _isLiteralOpen() {
    final Set<String>? names = _relaxed;
    if (names == null) return false;
    final Match? name = _relaxedName.matchAsPrefix(s, spaceEnd(pos + 1));
    return name == null || !names.contains(name.group(0));
  }

  /// A `}` in text. Returns true when it ends the nested message (the caller
  /// consumes it); false when relax-syntax made it literal text.
  bool _closeInText({required bool nested}) {
    // Relaxed: a `}` that closes nothing (gen-l10n depth 0) is text.
    if (_relaxed != null && _depth == 0) {
      pos++;
      return false;
    }
    // A top-level `}` that is not text: gen-l10n ends the message there and
    // silently drops the rest (its grammar's empty rule), which is not
    // modeled, so the message is skipped.
    if (!nested) throw const IcuUnsupported();
    return true;
  }

  /// Skips `''` or a `'...'` literal run (escaping mode only).
  void _quoted() {
    if (pos + 1 < s.length && s[pos + 1] == "'") {
      pos += 2;
      return;
    }
    final int close = s.indexOf("'", pos + 1);
    // Bug fix: an unmatched quote was read as quoting the rest of the
    // message, hiding its placeholders (a false "missing placeholder").
    // gen-l10n rejects it ("Unmatched single quotes"), so now it is skipped.
    if (close < 0) throw const IcuUnsupported();
    pos = close + 1;
  }

  /// Reads `{name}` or `{name, plural|select, parts}` at the `{`.
  void _argument() {
    pos++;
    skipSpace();
    final int nameStart = pos;
    final String name = read(_identifier);
    _placeholders.add(name);
    skipSpace();
    if (_closeArgument()) return;
    expect(',');
    skipSpace();
    final String kind = read(_identifier);
    if (kind != 'plural' && kind != 'select') throw const IcuUnsupported();
    skipSpace();
    expect(',');
    final List<IcuPart> parts = <IcuPart>[];
    skipSpace();
    while (!_closeArgument()) {
      parts.add(_part());
      skipSpace();
    }
    _choices.add(
      IcuChoice(kind: kind, name: name, start: nameStart, parts: parts),
    );
  }

  /// Consumes a `}` in argument mode, which lowers gen-l10n's depth.
  bool _closeArgument() {
    if (!eat('}')) return false;
    _depth--;
    return true;
  }

  /// Reads `selector {message}`.
  IcuPart _part() {
    final int start = pos;
    final String selector = pos < s.length && s[pos] == '='
        ? read(_exactSelector)
        : read(_identifier);
    skipSpace();
    // Argument-mode `{` and the body's text-mode `}` both raise [_depth].
    expect('{');
    _depth++;
    _message(nested: true);
    expect('}');
    _depth++;
    return IcuPart(selector, start);
  }
}
