/// The usage file `usage.json`: how much of each direct dependency the
/// project uses, and where (plan 3.4, 4.3).
///
/// Produced by the usage counter; read by advice tiering (ordering and
/// auto-done), the extension, and `saropa_dart_utils`.
library;

import 'json_read.dart';
import 'schema.dart';
import 'wire_enums.dart';

/// Hashes and roots the counts were computed from; staleness compares
/// these against the current project (plan 4.5).
class UsageInputs {
  /// Creates an inputs record.
  const UsageInputs({
    this.pubspecLockSha256,
    this.sourceDigestSha256,
    this.roots = const [],
  });

  /// Reads inputs; missing hashes make the file read as stale, not broken.
  factory UsageInputs.fromJson(Map<String, Object?>? json) {
    if (json == null) return const UsageInputs();
    return UsageInputs(
      pubspecLockSha256: optString(json, 'pubspecLockSha256'),
      sourceDigestSha256: optString(json, 'sourceDigestSha256'),
      roots: stringList(json, 'roots'),
    );
  }

  /// SHA-256 (hex) of `pubspec.lock` bytes.
  final String? pubspecLockSha256;

  /// SHA-256 (hex) digest over the counted source files.
  final String? sourceDigestSha256;

  /// Project-relative directories scanned (e.g. `lib`, `bin`, `test`).
  final List<String> roots;

  /// Serializes.
  Map<String, Object?> toJson() => {
    'pubspecLockSha256': pubspecLockSha256,
    'sourceDigestSha256': sourceDigestSha256,
    'roots': roots,
  };
}

/// One reference site.
class UsageLocation {
  /// Creates a location.
  const UsageLocation({
    required this.path,
    required this.line,
    required this.column,
    required this.scope,
    this.namedArguments = const [],
  });

  /// Reads a location; `path` is mandatory.
  factory UsageLocation.fromJson(Map<String, Object?> json) => UsageLocation(
    path: reqString(json, 'path'),
    line: intOr(json, 'line', 0),
    column: intOr(json, 'column', 0),
    scope: UsageScope.parse(json['scope']),
    namedArguments: stringList(json, 'namedArguments'),
  );

  /// Project-relative path with forward slashes (plan 4.4).
  final String path;

  /// 1-based line.
  final int line;

  /// 1-based column.
  final int column;

  /// App, test or generated.
  final UsageScope scope;

  /// Named arguments passed at this site (for callables).
  final List<String> namedArguments;

  /// Serializes.
  Map<String, Object?> toJson() => {
    'path': path,
    'line': line,
    'column': column,
    'scope': scope.wire,
    'namedArguments': namedArguments,
  };
}

/// Usage of one API of a package.
class ApiUsage {
  /// Creates an API usage record.
  const ApiUsage({
    required this.id,
    required this.kind,
    this.declaringPackage,
    this.references = const {},
    this.namedArguments = const {},
    this.locations = const [],
  });

  /// Reads an API usage record.
  factory ApiUsage.fromJson(Map<String, Object?> json) => ApiUsage(
    id: reqString(json, 'id'),
    kind: DeclarationKind.parse(json['kind']),
    declaringPackage: optString(json, 'declaringPackage'),
    references: intMap(json, 'references'),
    namedArguments: intMap(json, 'namedArguments'),
    locations: objectList(json, 'locations', UsageLocation.fromJson),
  );

  /// API id (plan 3.1), matching the surface file's id.
  final String id;

  /// Declaration kind.
  final DeclarationKind kind;

  /// When the API is re-exported from another package, that package's
  /// name; credit stays with the imported package (plan 3.4).
  final String? declaringPackage;

  /// Reference counts keyed by [UsageScope.wire] (`app`, `test`,
  /// `generated`).
  final Map<String, int> references;

  /// Count of sites passing each named argument.
  final Map<String, int> namedArguments;

  /// Every reference site (decision 8: no cap).
  final List<UsageLocation> locations;

  /// References excluding generated code, which plan 3.4 keeps out of
  /// totals.
  int get totalReferences =>
      (references[UsageScope.app.wire] ?? 0) +
      (references[UsageScope.test.wire] ?? 0);

  /// Serializes.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.wire,
    if (declaringPackage != null) 'declaringPackage': declaringPackage,
    'references': references,
    'namedArguments': namedArguments,
    'locations': [for (final l in locations) l.toJson()],
  };
}

/// Usage of one package.
class PackageUsage {
  /// Creates a package usage record.
  const PackageUsage({
    required this.name,
    required this.version,
    required this.dependency,
    required this.complete,
    this.unresolvedFiles = 0,
    this.importingFiles = 0,
    this.apisAvailable,
    this.apisUsed = 0,
    this.references = 0,
    this.apis = const [],
  });

  /// Reads a package usage record. `complete` defaults to false so a file
  /// that omits it never presents a zero as trustworthy.
  factory PackageUsage.fromJson(Map<String, Object?> json) => PackageUsage(
    name: reqString(json, 'name'),
    version: strOr(json, 'version', ''),
    dependency: DependencyKind.parse(json['dependency']),
    complete: boolOr(json, 'complete', false),
    unresolvedFiles: intOr(json, 'unresolvedFiles', 0),
    importingFiles: intOr(json, 'importingFiles', 0),
    apisAvailable: optInt(json, 'apisAvailable'),
    apisUsed: intOr(json, 'apisUsed', 0),
    references: intOr(json, 'references', 0),
    apis: objectList(json, 'apis', ApiUsage.fromJson),
  );

  /// Package name.
  final String name;

  /// Installed version.
  final String version;

  /// Dependency kind from `pubspec.lock`.
  final DependencyKind dependency;

  /// False when any file failed to resolve; consumers then display zero
  /// as unknown (plan 3.4).
  final bool complete;

  /// Number of project files that failed to resolve.
  final int unresolvedFiles;

  /// Files importing the package (spread).
  final int importingFiles;

  /// Public APIs in the installed surface; null when no surface was read.
  final int? apisAvailable;

  /// Distinct APIs referenced (breadth).
  final int apisUsed;

  /// Total references excluding generated code (weight).
  final int references;

  /// Per-API drill-down.
  final List<ApiUsage> apis;

  /// Serializes.
  Map<String, Object?> toJson() => {
    'name': name,
    'version': version,
    'dependency': dependency.wire,
    'complete': complete,
    'unresolvedFiles': unresolvedFiles,
    'importingFiles': importingFiles,
    'apisAvailable': apisAvailable,
    'apisUsed': apisUsed,
    'references': references,
    'apis': [for (final a in apis) a.toJson()],
  };
}

/// The whole usage file.
class UsageFile {
  /// Creates a usage file model.
  const UsageFile({
    required this.generator,
    required this.inputs,
    required this.packages,
    this.generatedAt,
  });

  /// Reads and validates a usage file.
  factory UsageFile.fromJson(Object? decoded) {
    final json = asObject(decoded, 'usage file');
    checkSchemaHeader(json, PackageApiSchemas.usage);
    return UsageFile(
      generator: Generator.fromJson(optObject(json, 'generator')),
      generatedAt: optDate(json, 'generatedAt'),
      inputs: UsageInputs.fromJson(optObject(json, 'inputs')),
      packages: objectList(json, 'packages', PackageUsage.fromJson),
    );
  }

  /// Producer.
  final Generator generator;

  /// When the file was produced.
  final DateTime? generatedAt;

  /// Inputs the counts depend on.
  final UsageInputs inputs;

  /// Packages sorted by name.
  final List<PackageUsage> packages;

  /// Finds one package's usage, or null when it was not counted.
  PackageUsage? package(String name) {
    for (final p in packages) {
      if (p.name == name) return p;
    }
    return null;
  }

  /// Serializes with the shared header first.
  Map<String, Object?> toJson() => {
    ...schemaHeader(PackageApiSchemas.usage, generator),
    'generatedAt': generatedAt == null ? null : isoUtc(generatedAt!),
    'inputs': inputs.toJson(),
    'packages': [for (final p in packages) p.toJson()],
  };
}
