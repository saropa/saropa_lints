/// The surface file `surface/<package>@<version>.json`: every public
/// declaration of one package version, members included (plan 4.3.1).
///
/// Produced by the surface extractor, read by the differ, the usage counter
/// (for `apisAvailable`) and by `saropa_dart_utils` to decide whether a
/// utility exists in the installed version.
library;

import 'json_read.dart';
import 'schema.dart';
import 'type_model.dart';
import 'wire_enums.dart';

/// One public declaration.
class SurfaceDeclaration {
  /// Creates a declaration record.
  const SurfaceDeclaration({
    required this.id,
    required this.kind,
    required this.qualifiedName,
    required this.libraries,
    required this.declaredIn,
    this.isStatic,
    this.typeParameters = const [],
    this.parameters = const [],
    this.type,
    this.supertypes = const [],
    this.extensionOn,
    this.deprecation,
    this.docSummary,
  });

  /// Reads a declaration; `id` is mandatory. `qualifiedName` falls back to
  /// the part of the id after `#`, so a file written without it still reads.
  factory SurfaceDeclaration.fromJson(Map<String, Object?> json) {
    final id = reqString(json, 'id');
    final hash = id.indexOf('#');
    return SurfaceDeclaration(
      id: id,
      kind: DeclarationKind.parse(json['kind']),
      qualifiedName:
          optString(json, 'qualifiedName') ??
          (hash < 0 ? id : id.substring(hash + 1)),
      libraries: stringList(json, 'libraries'),
      declaredIn: strOr(json, 'declaredIn', ''),
      isStatic: optBool(json, 'static'),
      typeParameters: objectList(
        json,
        'typeParameters',
        TypeParameterInfo.fromJson,
      ),
      parameters: objectList(json, 'parameters', ApiParameter.fromJson),
      type: optString(json, 'type'),
      supertypes: stringList(json, 'supertypes'),
      extensionOn: optParse(json, 'extensionOn', ExtensionOn.fromJson),
      deprecation: optParse(json, 'deprecation', Deprecation.fromJson),
      docSummary: optString(json, 'doc'),
    );
  }

  /// API id (plan 3.1); never contains the declaring file.
  final String id;

  /// Declaration kind.
  final DeclarationKind kind;

  /// `Name`, `Owner.member` or `Owner.new`.
  final String qualifiedName;

  /// Every public library exporting the declaration, sorted, so a consumer
  /// can match on any of them.
  final List<String> libraries;

  /// Package-relative path of the declaring file (`lib/src/...`). Not part
  /// of the id; provided for consumers that key by file.
  final String declaredIn;

  /// Members only: whether the member is static. Null for top-level
  /// declarations, where the flag has no meaning.
  final bool? isStatic;

  /// The declaration's own type parameters.
  final List<TypeParameterInfo> typeParameters;

  /// Parameters for callables; empty otherwise.
  final List<ApiParameter> parameters;

  /// Return type for callables, declared type for fields and variables,
  /// aliased type for typedefs; null for types (class, enum, ...).
  final String? type;

  /// Supertypes in source form (`extends`, `with`, `implements`, `on`).
  final List<String> supertypes;

  /// Extensions and their members only.
  final ExtensionOn? extensionOn;

  /// Null when not deprecated.
  final Deprecation? deprecation;

  /// First sentence of the doc comment, or null.
  final String? docSummary;

  /// Serializes. `static` is only written for members, matching the plan's
  /// "members only" rule, and optional objects are written as null.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.wire,
    'qualifiedName': qualifiedName,
    'libraries': libraries,
    'declaredIn': declaredIn,
    if (isStatic != null) 'static': isStatic,
    'type': type,
    'typeParameters': [for (final t in typeParameters) t.toJson()],
    'parameters': [for (final p in parameters) p.toJson()],
    'supertypes': supertypes,
    if (extensionOn != null) 'extensionOn': extensionOn!.toJson(),
    'deprecation': deprecation?.toJson(),
    'doc': docSummary,
  };
}

/// The whole surface file.
class SurfaceFile {
  /// Creates a surface file model.
  const SurfaceFile({
    required this.generator,
    required this.package,
    required this.version,
    required this.declarations,
    this.generatedAt,
    this.warnings = const [],
  });

  /// Reads and validates a surface file (throws [SchemaVersionException]
  /// for another schema or an unknown major).
  factory SurfaceFile.fromJson(Object? decoded) {
    final json = asObject(decoded, 'surface file');
    checkSchemaHeader(json, PackageApiSchemas.surface);
    return SurfaceFile(
      generator: Generator.fromJson(optObject(json, 'generator')),
      generatedAt: optDate(json, 'generatedAt'),
      package: reqString(json, 'package'),
      version: reqString(json, 'version'),
      warnings: stringList(json, 'warnings'),
      declarations: objectList(
        json,
        'declarations',
        SurfaceDeclaration.fromJson,
      ),
    );
  }

  /// Producer; `extractionVersion` drives staleness (plan 4.5).
  final Generator generator;

  /// When the file was produced.
  final DateTime? generatedAt;

  /// Package name.
  final String package;

  /// Package version the surface describes.
  final String version;

  /// Extraction notes, e.g. a conditional export branch that was not read
  /// (plan 3.1 asks for these to be recorded rather than dropped).
  final List<String> warnings;

  /// Declarations sorted by id so files diff cleanly.
  final List<SurfaceDeclaration> declarations;

  /// Serializes with the shared header first.
  Map<String, Object?> toJson() => {
    ...schemaHeader(PackageApiSchemas.surface, generator),
    'generatedAt': generatedAt == null ? null : isoUtc(generatedAt!),
    'package': package,
    'version': version,
    'warnings': warnings,
    'declarations': [for (final d in declarations) d.toJson()],
  };
}
