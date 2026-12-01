/// Tolerant JSON field readers shared by every package API contract model.
///
/// The contract (plan section 4.4) says readers ignore unknown fields and
/// treat unknown enum values as `other`. These helpers centralize the
/// "wrong type or missing means default" policy so each model's `fromJson`
/// stays short and no model throws on a field a newer minor version added
/// or a hand-edited file mangled.
library;

/// Raised when a file is structurally unusable (not a JSON object, or a
/// required identity field such as `id` is missing).
///
/// Kept distinct from `SchemaVersionException` so callers can tell
/// "file from a newer major" (say so, suggest upgrading) apart from
/// "file corrupted" (suggest regenerating).
class ContractFormatException implements Exception {
  /// Creates the exception with a human-readable [message].
  const ContractFormatException(this.message);

  /// What was wrong, naming the field when one is known.
  final String message;

  @override
  String toString() => 'ContractFormatException: $message';
}

/// Casts [value] to a JSON object, or throws [ContractFormatException].
///
/// Used at the root of each file and for nested objects that are mandatory;
/// optional nested objects use [optObject] instead.
Map<String, Object?> asObject(Object? value, String what) {
  // A JSON decoder yields Map<String, dynamic>; accept any string-keyed map.
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  throw ContractFormatException('$what is not a JSON object');
}

/// Returns the nested object at [key], or null when absent or not an object.
Map<String, Object?>? optObject(Map<String, Object?> json, String key) {
  final value = json[key];
  // Wrong-typed optional data is treated as absent rather than fatal.
  if (value is Map) return asObject(value, key);
  return null;
}

/// Reads a mandatory string; throws when missing so identity fields such as
/// `id` can never silently become empty and collide.
String reqString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw ContractFormatException('missing string field "$key"');
}

/// Reads an optional string, returning null for absent or non-string values.
String? optString(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is String ? value : null;
}

/// Reads a string with a fallback, for descriptive fields that must exist
/// in memory but whose absence in a file is not worth rejecting it over.
String strOr(Map<String, Object?> json, String key, String fallback) =>
    optString(json, key) ?? fallback;

/// Reads an int; JSON numbers that arrive as doubles (e.g. `2.0`) are
/// truncated because some JSON writers do not preserve integer-ness.
int intOr(Map<String, Object?> json, String key, int fallback) {
  final value = json[key];
  if (value is int) return value;
  if (value is double) return value.toInt();
  return fallback;
}

/// Reads an optional int (null when absent), used where null means
/// "unknown" and must not be confused with zero (plan 3.4 `complete`).
int? optInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  if (value is double) return value.toInt();
  return null;
}

/// Reads a bool with a fallback.
bool boolOr(Map<String, Object?> json, String key, bool fallback) {
  final value = json[key];
  return value is bool ? value : fallback;
}

/// Reads an optional bool; null is meaningful for tri-state fields such as
/// `static`, which only members carry.
bool? optBool(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is bool ? value : null;
}

/// Reads a list of strings, dropping non-string entries rather than failing.
List<String> stringList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! List) return const [];
  return List.unmodifiable(value.whereType<String>());
}

/// Reads a list of objects and maps each through [parse].
///
/// Entries that are not objects are skipped; entries whose [parse] throws
/// [ContractFormatException] propagate, because a declaration without an id
/// means the file is corrupt and partial results would mislead.
List<T> objectList<T>(
  Map<String, Object?> json,
  String key,
  T Function(Map<String, Object?>) parse,
) {
  final value = json[key];
  if (value is! List) return const [];
  return List.unmodifiable(
    // Explicit type arguments keep strict-raw-types quiet; asObject still
    // checks that every key is a String.
    value.whereType<Map<Object?, Object?>>().map(
      (e) => parse(asObject(e, key)),
    ),
  );
}

/// Parses the optional nested object at [key] with [parse], or returns null
/// when it is absent or not an object (null is meaningful: e.g. a null
/// `deprecation` means "not deprecated").
T? optParse<T>(
  Map<String, Object?> json,
  String key,
  T Function(Map<String, Object?>) parse,
) {
  final obj = optObject(json, key);
  return obj == null ? null : parse(obj);
}

/// Reads a string-to-int map (e.g. `namedArguments` counts).
Map<String, int> intMap(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! Map) return const {};
  final out = <String, int>{};
  for (final entry in value.entries) {
    final v = entry.value;
    // Only numeric counts survive; anything else is malformed and dropped.
    if (v is num) out[entry.key.toString()] = v.toInt();
  }
  return Map.unmodifiable(out);
}

/// Reads an ISO 8601 timestamp; unparseable values become null so a bad
/// clock string never blocks reading the rest of the file.
DateTime? optDate(Map<String, Object?> json, String key) {
  final value = optString(json, key);
  return value == null ? null : DateTime.tryParse(value);
}

/// Formats a timestamp as UTC ISO 8601, the only form the contract writes.
String isoUtc(DateTime time) => time.toUtc().toIso8601String();
