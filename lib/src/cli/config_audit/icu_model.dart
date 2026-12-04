/// Result types and the low-level cursor of the ICU message reader
/// (`icu_parser.dart`).
///
/// Kept apart from the parser so the parser file stays within the
/// self-reviewer's file-size limit. `icu_parser.dart` re-exports only the
/// result types, so callers keep importing just the parser.
library;

/// Signals "not in the supported subset"; the parser turns it into null.
class IcuUnsupported implements Exception {
  /// Creates the signal.
  const IcuUnsupported();
}

final RegExp _whitespace = RegExp(r'\s*');

/// Position-tracking reader over one message string: the token primitives
/// the recursive-descent parser is built on. Each primitive either consumes
/// what it expects or throws [IcuUnsupported].
class IcuCursor {
  /// Creates a cursor at the start of [s].
  IcuCursor(this.s);

  /// The message being read.
  final String s;

  /// Index of the next unread character.
  int pos = 0;

  /// Consumes a match of [pattern] at the cursor or fails.
  String read(RegExp pattern) {
    final Match? m = pattern.matchAsPrefix(s, pos);
    if (m == null || m.end == pos) throw const IcuUnsupported();
    pos = m.end;
    return m.group(0)!;
  }

  /// Consumes [char] when it is next; reports whether it did.
  bool eat(String char) {
    if (pos >= s.length || s[pos] != char) return false;
    pos++;
    return true;
  }

  /// Consumes [char] or fails.
  void expect(String char) {
    if (!eat(char)) throw const IcuUnsupported();
  }

  /// End of the whitespace run starting at [from].
  int spaceEnd(int from) => _whitespace.matchAsPrefix(s, from)!.end;

  /// Skips whitespace.
  void skipSpace() => pos = spaceEnd(pos);
}

/// One `selector {body}` part of a plural or select.
class IcuPart {
  /// Creates a part whose selector text starts at [start].
  const IcuPart(this.selector, this.start);

  /// Selector as written (`one`, `=1`, `other`, `male`, ...).
  final String selector;

  /// Index of the selector's first character.
  final int start;
}

/// A `{name, plural|select, ...}` construct.
class IcuChoice {
  /// Creates a choice construct.
  const IcuChoice({
    required this.kind,
    required this.name,
    required this.start,
    required this.parts,
  });

  /// `plural` or `select`.
  final String kind;

  /// The argument the choice switches on.
  final String name;

  /// Index of the argument name.
  final int start;

  /// Parts in source order.
  final List<IcuPart> parts;
}

/// What a parsed message references.
class IcuMessage {
  /// Creates the parse result.
  const IcuMessage(this.placeholders, this.choices);

  /// Every argument name used anywhere, including choice selectors.
  final Set<String> placeholders;

  /// Every plural/select construct, nested ones included.
  final List<IcuChoice> choices;
}
