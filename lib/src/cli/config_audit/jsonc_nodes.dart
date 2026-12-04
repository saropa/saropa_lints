/// Syntax tree produced by the config-audit JSONC reader.
///
/// `dart:convert`'s `jsonDecode` cannot serve the config audit: it rejects
/// comments and trailing commas (both legal in VS Code's JSONC files), it
/// silently collapses duplicate keys (the very defect `duplicate_json_keys`
/// reports), and it discards source positions (every finding needs a line,
/// column and offset). These nodes keep all three.
///
/// All offsets are UTF-16 code-unit indexes into the decoded document text
/// (after any leading byte-order mark is removed), which is the same unit VS
/// Code's `TextDocument.positionAt` consumes.
library;

import 'package:collection/collection.dart';

/// Thrown when text is not valid (J)SON; [offset] is where it went wrong.
class JsoncParseException implements Exception {
  /// Creates the exception with a human-readable [message] at [offset].
  JsoncParseException(this.message, this.offset);

  /// What was wrong, in English.
  final String message;

  /// UTF-16 offset of the offending character.
  final int offset;

  @override
  String toString() => 'JsoncParseException($message at $offset)';
}

/// Base of every JSON value node: the half-open source range `[start, end)`.
sealed class JsonNode {
  /// Creates a node spanning `[start, end)` in the document text.
  JsonNode(this.start, this.end);

  /// Offset of the first character of the value.
  final int start;

  /// Offset just past the last character of the value.
  final int end;

  /// Converts to plain Dart values (Map/List/String/num/bool/null).
  ///
  /// Duplicate keys resolve last-wins, matching how VS Code's own JSONC
  /// parser builds the effective settings object, so value comparisons made
  /// on the result describe what the editor actually applies.
  Object? toDart();
}

/// One `"key": value` entry of an object, with every position a fix needs.
class JsonMember {
  /// Creates a member; [commaOffset] is null when no comma follows the value.
  JsonMember({
    required this.key,
    required this.keyStart,
    required this.keyEnd,
    required this.value,
    this.commaOffset,
  });

  /// The decoded key text.
  final String key;

  /// Offset of the opening quote of the key.
  final int keyStart;

  /// Offset just past the closing quote of the key.
  final int keyEnd;

  /// The member's value node.
  final JsonNode value;

  /// Offset of the comma that follows the value, when present. A removal
  /// fix deletes through this comma so the remaining object stays valid.
  int? commaOffset;
}

/// A JSON object; [members] keeps duplicates in source order.
class JsonObject extends JsonNode {
  /// Creates an object node.
  JsonObject(super.start, super.end, this.members);

  /// Every member in source order, duplicates included.
  final List<JsonMember> members;

  /// The last member named [key] (the one VS Code applies), or null.
  JsonMember? lastMember(String key) =>
      members.lastWhereOrNull((JsonMember m) => m.key == key);

  /// How many members are named [key]; above 1 means a duplicate.
  int countOf(String key) =>
      members.where((JsonMember m) => m.key == key).length;

  @override
  Object? toDart() => <String, Object?>{
    for (final JsonMember m in members) m.key: m.value.toDart(),
  };
}

/// A JSON array.
class JsonArray extends JsonNode {
  /// Creates an array node.
  JsonArray(super.start, super.end, this.items);

  /// Elements in source order.
  final List<JsonNode> items;

  @override
  Object? toDart() => <Object?>[for (final JsonNode n in items) n.toDart()];
}

/// A JSON string; [value] is decoded (escapes resolved).
class JsonString extends JsonNode {
  /// Creates a string node.
  JsonString(super.start, super.end, this.value);

  /// The decoded string content.
  final String value;

  @override
  Object? toDart() => value;
}

/// A number, `true`, `false` or `null` literal.
class JsonLiteral extends JsonNode {
  /// Creates a literal node holding its already-converted [value].
  JsonLiteral(super.start, super.end, this.value);

  /// A `num`, `bool` or null.
  final Object? value;

  @override
  Object? toDart() => value;
}

/// Structural equality of two values, ignoring formatting and comments.
///
/// Used to tell a harmless duplicate (same value twice) from one where the
/// shadowed copy disagrees with the effective one.
bool jsonValuesEqual(JsonNode a, JsonNode b) =>
    const DeepCollectionEquality().equals(a.toDart(), b.toDart());
