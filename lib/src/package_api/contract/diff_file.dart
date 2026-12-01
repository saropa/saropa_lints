/// The diff file `diff/<package>@<from>..<to>.json` (plan 3.2, 3.3, 4.3).
///
/// Produced by the differ plus the `since` walk and changelog attachment;
/// read by advice tiering and by `saropa_dart_utils` for "needs upgrade to
/// >= x" from `since`.
library;

import 'json_read.dart';
import 'schema.dart';
import 'type_model.dart';
import 'wire_enums.dart';

/// First release of an API's current continuous presence (plan 3.2).
///
/// Also used for `deprecatedSince`, with the same meaning applied to the
/// deprecation annotation.
class SinceInfo {
  /// Creates a since record.
  const SinceInfo({required this.version, this.after, required this.exact});

  /// Reads a since record; `version` is mandatory.
  factory SinceInfo.fromJson(Map<String, Object?> json) => SinceInfo(
    version: reqString(json, 'version'),
    after: optString(json, 'after'),
    exact: boolOr(json, 'exact', false),
  );

  /// Release in which the API is first present (upper bound when inexact).
  final String version;

  /// Last release known to lack it; null when `version` is the package's
  /// first published release.
  final String? after;

  /// True only when [after] is the release immediately before [version];
  /// false when a release in between was not obtained or `--no-walk` ran.
  final bool exact;

  /// Serializes.
  Map<String, Object?> toJson() => {
    'version': version,
    'after': after,
    'exact': exact,
  };
}

/// One API change between `from` and `to`.
class ApiChange {
  /// Creates a change record.
  const ApiChange({
    required this.id,
    required this.kind,
    required this.libraries,
    required this.breaking,
    this.declarationKind = DeclarationKind.other,
    this.since,
    this.deprecatedSince,
    this.deprecation,
    this.before,
    this.after,
    this.changelog = const [],
  });

  /// Reads a change; `id` is mandatory.
  factory ApiChange.fromJson(Map<String, Object?> json) => ApiChange(
    id: reqString(json, 'id'),
    kind: ApiChangeKind.parse(json['kind']),
    declarationKind: DeclarationKind.parse(json['declarationKind']),
    libraries: stringList(json, 'libraries'),
    breaking: boolOr(json, 'breaking', false),
    since: optParse(json, 'since', SinceInfo.fromJson),
    deprecatedSince: optParse(json, 'deprecatedSince', SinceInfo.fromJson),
    deprecation: optParse(json, 'deprecation', Deprecation.fromJson),
    before: optString(json, 'before'),
    after: optString(json, 'after'),
    changelog: stringList(json, 'changelog'),
  );

  /// API id of the changed declaration or parameter, as in the `to`
  /// surface (or the `from` surface for removals).
  final String id;

  /// What changed.
  final ApiChangeKind kind;

  /// Kind of the declaration the change is about (`parameter` changes
  /// carry the callable's kind).
  final DeclarationKind declarationKind;

  /// Exporting libraries, so consumers can match on any of them.
  final List<String> libraries;

  /// Required parameter added, removal, or narrowed type (plan 3.2).
  final bool breaking;

  /// For additions only; null when the API was already present in `from`.
  final SinceInfo? since;

  /// For deprecations only.
  final SinceInfo? deprecatedSince;

  /// The deprecation annotation for `deprecated` changes.
  final Deprecation? deprecation;

  /// Old signature or default, in source form, for `signatureChanged` and
  /// `defaultChanged`; null otherwise.
  final String? before;

  /// New signature or default, mirroring [before].
  final String? after;

  /// Changelog bullets (verbatim text) that name this change (plan 3.3).
  final List<String> changelog;

  /// Serializes; optional objects are omitted when null to keep the many
  /// `added` entries small.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.wire,
    'declarationKind': declarationKind.wire,
    'libraries': libraries,
    'breaking': breaking,
    if (since != null) 'since': since!.toJson(),
    if (deprecatedSince != null) 'deprecatedSince': deprecatedSince!.toJson(),
    if (deprecation != null) 'deprecation': deprecation!.toJson(),
    if (before != null) 'before': before,
    if (after != null) 'after': after,
    'changelog': changelog,
  };
}

/// A changelog bullet from the range that matched no change (plan 3.3).
/// These are the only source for behavior changes and fixes.
class ChangelogBullet {
  /// Creates a bullet record.
  const ChangelogBullet({
    required this.version,
    required this.category,
    required this.text,
  });

  /// Reads a bullet.
  factory ChangelogBullet.fromJson(Map<String, Object?> json) =>
      ChangelogBullet(
        version: reqString(json, 'version'),
        category: ChangelogCategory.parse(json['category']),
        text: strOr(json, 'text', ''),
      );

  /// Release section the bullet came from.
  final String version;

  /// Classified category.
  final ChangelogCategory category;

  /// Full bullet text, wrapped lines joined.
  final String text;

  /// Serializes.
  Map<String, Object?> toJson() => {
    'version': version,
    'category': category.wire,
    'text': text,
  };
}

/// The whole diff file.
class DiffFile {
  /// Creates a diff file model.
  const DiffFile({
    required this.generator,
    required this.package,
    required this.from,
    required this.to,
    required this.changes,
    required this.walked,
    this.generatedAt,
    this.releases = const [],
    this.unmatchedChangelog = const [],
    this.changelogFound = false,
  });

  /// Reads and validates a diff file.
  factory DiffFile.fromJson(Object? decoded) {
    final json = asObject(decoded, 'diff file');
    checkSchemaHeader(json, PackageApiSchemas.diff);
    return DiffFile(
      generator: Generator.fromJson(optObject(json, 'generator')),
      generatedAt: optDate(json, 'generatedAt'),
      package: reqString(json, 'package'),
      from: reqString(json, 'from'),
      to: reqString(json, 'to'),
      walked: boolOr(json, 'walked', false),
      releases: stringList(json, 'releases'),
      changelogFound: boolOr(json, 'changelogFound', false),
      changes: objectList(json, 'changes', ApiChange.fromJson),
      unmatchedChangelog: objectList(
        json,
        'unmatchedChangelog',
        ChangelogBullet.fromJson,
      ),
    );
  }

  /// Producer; `extractionVersion` is the differ's algorithm version.
  final Generator generator;

  /// When the file was produced.
  final DateTime? generatedAt;

  /// Package name.
  final String package;

  /// Lower version (exclusive for changes).
  final String from;

  /// Upper version.
  final String to;

  /// False when `--no-walk` ran; then every `since` is inexact.
  final bool walked;

  /// Stable releases from `from` to `to` inclusive that were extracted,
  /// in ascending order. A gap explains an `exact: false`.
  final List<String> releases;

  /// Whether a changelog was found for the range. False is not an error:
  /// a package with no changelog still gets a diff (plan 3.3).
  final bool changelogFound;

  /// API changes, sorted by id then kind.
  final List<ApiChange> changes;

  /// Bullets that matched no change.
  final List<ChangelogBullet> unmatchedChangelog;

  /// True when any `since` or `deprecatedSince` is inexact, which makes the
  /// file eligible for regeneration (plan 4.5).
  bool get hasInexactSince => changes.any(
    (c) => (c.since?.exact == false) || (c.deprecatedSince?.exact == false),
  );

  /// Serializes with the shared header first.
  Map<String, Object?> toJson() => {
    ...schemaHeader(PackageApiSchemas.diff, generator),
    'generatedAt': generatedAt == null ? null : isoUtc(generatedAt!),
    'package': package,
    'from': from,
    'to': to,
    'walked': walked,
    'releases': releases,
    'changelogFound': changelogFound,
    'changes': [for (final c in changes) c.toJson()],
    'unmatchedChangelog': [for (final b in unmatchedChangelog) b.toJson()],
  };
}
