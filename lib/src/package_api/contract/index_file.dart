/// The index file `index.json`: lists the other contract files so a
/// consumer can discover surfaces and diffs without globbing (plan 4.3).
library;

import 'json_read.dart';
import 'schema.dart';
import 'wire_enums.dart';

/// One listed file.
class IndexEntry {
  /// Creates an index entry.
  const IndexEntry({
    required this.kind,
    required this.path,
    this.package,
    this.version,
    this.from,
    this.to,
    this.generatedAt,
  });

  /// Reads an index entry.
  factory IndexEntry.fromJson(Map<String, Object?> json) => IndexEntry(
    kind: ContractFileKind.parse(json['kind']),
    path: reqString(json, 'path'),
    package: optString(json, 'package'),
    version: optString(json, 'version'),
    from: optString(json, 'from'),
    to: optString(json, 'to'),
    generatedAt: optDate(json, 'generatedAt'),
  );

  /// File kind.
  final ContractFileKind kind;

  /// Path relative to `.saropa/package_api/`, forward slashes.
  final String path;

  /// Package, for surface and diff files.
  final String? package;

  /// Version, for surface files.
  final String? version;

  /// Lower version, for diff files.
  final String? from;

  /// Upper version, for diff files.
  final String? to;

  /// When the listed file was written.
  final DateTime? generatedAt;

  /// Serializes, omitting fields that do not apply to the kind.
  Map<String, Object?> toJson() => {
    'kind': kind.wire,
    'path': path,
    if (package != null) 'package': package,
    if (version != null) 'version': version,
    if (from != null) 'from': from,
    if (to != null) 'to': to,
    if (generatedAt != null) 'generatedAt': isoUtc(generatedAt!),
  };
}

/// The whole index file.
class IndexFile {
  /// Creates an index file model.
  const IndexFile({required this.generator, this.files = const []});

  /// Reads and validates an index file.
  factory IndexFile.fromJson(Object? decoded) {
    final json = asObject(decoded, 'index file');
    checkSchemaHeader(json, PackageApiSchemas.index);
    return IndexFile(
      generator: Generator.fromJson(optObject(json, 'generator')),
      files: objectList(json, 'files', IndexEntry.fromJson),
    );
  }

  /// Producer of the last write.
  final Generator generator;

  /// Listed files.
  final List<IndexEntry> files;

  /// Returns a copy where [entry] replaces any entry with the same path,
  /// so each writer can register its file without rewriting the others.
  IndexFile upsert(IndexEntry entry) {
    final kept = files.where((f) => f.path != entry.path).toList()
      ..add(entry)
      ..sort((a, b) => a.path.compareTo(b.path));
    return IndexFile(generator: generator, files: List.unmodifiable(kept));
  }

  /// Serializes with the shared header first.
  Map<String, Object?> toJson() => {
    ...schemaHeader(PackageApiSchemas.index, generator),
    'files': [for (final f in files) f.toJson()],
  };
}
