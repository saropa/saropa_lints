/// Comparing types and default values that exist only as source text.
///
/// Surfaces record types as written, so the differ has no resolved type
/// system. These helpers decide two things from text: whether two spellings
/// are the same, and whether a type change is provably safe for callers.
library;

/// Quoted string literal (single or double quoted, with escapes), captured so
/// normalization can leave its content byte-for-byte intact.
final RegExp _stringLiteral = RegExp(
  r"""('(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")""",
);

/// Canonical form of source text: formatting differences (line wrapping,
/// spacing, trailing commas, a redundant `const`) must not read as changes.
String normalizeSource(String text) {
  final out = StringBuffer();
  var last = 0;
  for (final match in _stringLiteral.allMatches(text)) {
    out.write(_normalizeCode(text.substring(last, match.start)));
    // Whitespace inside a string literal is part of the value.
    out.write(match.group(0));
    last = match.end;
  }
  out.write(_normalizeCode(text.substring(last)));
  return out.toString();
}

/// Normalizes a stretch of code that contains no string literal.
String _normalizeCode(String code) => code
    // Default values are implicitly const, so the keyword changes nothing.
    .replaceAll(RegExp(r'\bconst\s+'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    // Keep a space only between two identifier characters, where removing
    // it would join words (`required String`).
    .replaceAll(RegExp(r'(?<![\w$]) | (?![\w$])'), '')
    .replaceAll(RegExp(r',(?=[)\]}>])'), '');

/// Replaces each name in [typeParameters] with its position, so renaming a
/// type parameter (`T` to `E`) is not reported as a type change.
String canonicalType(String type, List<String> typeParameters) {
  var out = normalizeSource(type);
  for (var i = 0; i < typeParameters.length; i++) {
    final name = RegExp.escape(typeParameters[i]);
    // `#` cannot occur in a type, so placeholders never collide.
    out = out.replaceAll(RegExp('(?<![\\w\$.#])$name(?![\\w\$])'), '#$i');
  }
  return out;
}

/// Supertype relations of `dart:core` that a text comparison can rely on.
const Map<String, Set<String>> _coreSupertypes = {
  'int': {'num'},
  'double': {'num'},
  'String': {'Pattern'},
  'List': {'Iterable'},
  'Set': {'Iterable'},
};

/// Whether every value of type [narrow] is provably also a value of [wide].
///
/// Deliberately conservative: false means "not provable from text", which
/// callers treat as possibly breaking rather than as safe.
bool isProvablyWithin(String narrow, String wide) {
  if (narrow == wide) return true;
  if (wide == 'dynamic' || wide == 'Object?') return true;
  if (narrow == 'dynamic') return false;
  final narrowNullable = narrow.endsWith('?');
  final wideNullable = wide.endsWith('?');
  // A nullable value never fits a non-nullable type.
  if (narrowNullable && !wideNullable) return false;
  final a = narrowNullable ? narrow.substring(0, narrow.length - 1) : narrow;
  final b = wideNullable ? wide.substring(0, wide.length - 1) : wide;
  if (a == b || b == 'Object') return true;
  if (b == 'FutureOr<$a>' ||
      a.startsWith('Future<') && b == 'FutureOr<${a.substring(7)}') {
    return true;
  }
  return _coreWithin(a, b);
}

/// Applies [_coreSupertypes], requiring identical type arguments.
bool _coreWithin(String narrow, String wide) {
  final a = _splitGeneric(narrow);
  final b = _splitGeneric(wide);
  return a.arguments == b.arguments &&
      (_coreSupertypes[a.name]?.contains(b.name) ?? false);
}

/// Splits `List<int>` into `List` and `<int>`.
({String name, String arguments}) _splitGeneric(String type) {
  final at = type.indexOf('<');
  return at < 0
      ? (name: type, arguments: '')
      : (name: type.substring(0, at), arguments: type.substring(at));
}

/// Which way values flow through a typed position; it decides what kind of
/// type change can break existing code.
enum TypePosition {
  /// Parameters and extension `on` types: callers supply the value.
  input,

  /// Return and getter types: callers receive the value.
  output,

  /// Fields, variables and typedefs: used in both directions.
  both,
}

/// Whether changing [before] to [after] at [position] can break callers.
bool isBreakingTypeChange(String before, String after, TypePosition position) =>
    switch (position) {
      // An input that no longer accepts every old value has narrowed.
      TypePosition.input => !isProvablyWithin(before, after),
      // An output that can produce values the old type excluded breaks
      // code that consumed the old type.
      TypePosition.output => !isProvablyWithin(after, before),
      TypePosition.both => before != after,
    };
