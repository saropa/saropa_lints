/// Schema identity, the contract version, and the shared file header for
/// package API version 1.0.0 (plan `PLAN_package_api_diff_and_usage.md`,
/// sections 4.3-4.4).
///
/// Every contract file starts with the same header (`schema`,
/// `schemaVersion`, `generator`). Keeping the names and the version check
/// here means a consumer-facing rule such as "refuse an unknown major" is
/// enforced identically by every reader.
library;

import 'json_read.dart';

/// The contract version every file in this release writes.
///
/// Semantic version `major.minor.patch`: minor adds fields or enum values,
/// major removes or changes meaning, patch is documentation-only and never
/// changes the bytes a producer writes. This is the feature contract
/// version, independent of the `saropa_lints` package version.
const String packageApiSchemaVersion = '1.0.0';

/// The major this build understands; files with another major are refused.
const int packageApiSchemaMajor = 1;

/// The `schema` discriminator values, one per file kind.
///
/// A reader checks `schema` before `schemaVersion` so a usage file handed to
/// the surface reader fails with a clear message instead of an empty model.
abstract final class PackageApiSchemas {
  /// `usage.json`.
  static const String usage = 'saropa.package-usage';

  /// `surface/<package>@<version>.json`.
  static const String surface = 'saropa.package-api-surface';

  /// `diff/<package>@<from>..<to>.json`.
  static const String diff = 'saropa.package-api-diff';

  /// `review.json` (reviewed versions and item state).
  static const String review = 'saropa.package-api-review';

  /// Output of `package-api status --format json` (not written to disk).
  static const String status = 'saropa.package-api-status';

  /// Output of `package-api whats-new --json` (not written to disk).
  static const String whatsNew = 'saropa.package-api-whats-new';

  /// `index.json`.
  static const String index = 'saropa.package-api-index';
}

/// Raised when a file's `schemaVersion` major is not one this build knows,
/// or its `schema` names a different file kind (plan 4.4: refuse and say so).
class SchemaVersionException implements Exception {
  /// Creates the exception with a message naming what was found.
  const SchemaVersionException(this.message);

  /// Human-readable reason, suitable for printing to the user as-is.
  final String message;

  @override
  String toString() => 'SchemaVersionException: $message';
}

/// Parses the major from a `schemaVersion` string.
///
/// Accepts `1`, `1.0` and `1.0.0` so a hand-written or early `major.minor`
/// file still reads; returns null when the string has no numeric major.
int? schemaMajorOf(String version) {
  final head = version.split('.').first.trim();
  return int.tryParse(head);
}

/// Validates [json]'s `schema` and `schemaVersion` against [expectedSchema].
///
/// Throws [SchemaVersionException] on a wrong schema or an unknown major;
/// returns the version string found so callers can record it.
String checkSchemaHeader(Map<String, Object?> json, String expectedSchema) {
  final schema = optString(json, 'schema');
  if (schema != expectedSchema) {
    throw SchemaVersionException(
      'expected schema "$expectedSchema" but found "${schema ?? 'none'}"',
    );
  }
  final version = optString(json, 'schemaVersion');
  final major = version == null ? null : schemaMajorOf(version);
  // Unknown major means fields may have changed meaning: refuse rather than
  // misread (plan 4.4). A missing version is treated the same way.
  if (major != packageApiSchemaMajor) {
    throw SchemaVersionException(
      '$expectedSchema schemaVersion "${version ?? 'missing'}" is not '
      'supported; this build reads major $packageApiSchemaMajor',
    );
  }
  return version!;
}

/// The tool that produced a file, recorded so staleness (plan 4.5) can be
/// judged when the extraction logic changes even though inputs did not.
class Generator {
  /// Creates a generator record.
  const Generator({
    required this.name,
    required this.version,
    this.extractionVersion,
  });

  /// Reads the `generator` object; a missing object yields `unknown` values
  /// so an old file is reported stale rather than unreadable.
  factory Generator.fromJson(Map<String, Object?>? json) {
    if (json == null) return const Generator(name: 'unknown', version: '0');
    return Generator(
      name: strOr(json, 'name', 'unknown'),
      version: strOr(json, 'version', '0'),
      extractionVersion: optInt(json, 'extractionVersion'),
    );
  }

  /// Producer name; `saropa_lints` for files this package writes.
  final String name;

  /// Producer package version (e.g. `17.13.0`).
  final String version;

  /// Version of the extraction or diff algorithm, bumped by the component
  /// that owns it when output for the same inputs would change. Null for
  /// files whose content does not depend on such an algorithm.
  final int? extractionVersion;

  /// Serializes the generator; `extractionVersion` is omitted when null so
  /// files that do not use it stay minimal.
  Map<String, Object?> toJson() => {
    'name': name,
    'version': version,
    if (extractionVersion != null) 'extractionVersion': extractionVersion,
  };

  /// Returns a copy carrying [extraction], used by components that stamp
  /// their algorithm version onto the shared CLI generator record.
  Generator withExtraction(int extraction) =>
      Generator(name: name, version: version, extractionVersion: extraction);
}

/// Builds the header map every file starts with, so key order is uniform
/// across files and diffs of checked-in samples stay readable.
Map<String, Object?> schemaHeader(String schema, Generator generator) => {
  'schema': schema,
  'schemaVersion': packageApiSchemaVersion,
  'generator': generator.toJson(),
};
