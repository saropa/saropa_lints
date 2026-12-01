/// The review state file `review.json`: reviewed version and item state per
/// package (plan 3.5). Written only through the CLI (`review`, `dismiss`,
/// `done`). Per machine by default (decision 2); a team that wants shared
/// state commits the file.
library;

import 'json_read.dart';
import 'schema.dart';
import 'wire_enums.dart';

/// Review state of one package.
class PackageReviewState {
  /// Creates a package review state.
  const PackageReviewState({
    required this.reviewedVersion,
    required this.baselineSource,
    this.reviewedAt,
    this.dismissed = const [],
    this.done = const [],
  });

  /// Reads a package review state.
  factory PackageReviewState.fromJson(Map<String, Object?> json) =>
      PackageReviewState(
        reviewedVersion: reqString(json, 'reviewedVersion'),
        baselineSource: BaselineSource.parse(json['baselineSource']),
        reviewedAt: optDate(json, 'reviewedAt'),
        dismissed: stringList(json, 'dismissed'),
        done: stringList(json, 'done'),
      );

  /// Last version the user reviewed; only changes after it are advice
  /// candidates (plan 3.6).
  final String reviewedVersion;

  /// Where [reviewedVersion] came from.
  final BaselineSource baselineSource;

  /// When the user last marked the package reviewed; null for baselines.
  final DateTime? reviewedAt;

  /// Advice item ids the user dismissed; they survive rescans.
  final List<String> dismissed;

  /// Advice item ids marked done, by the user or automatically when the
  /// usage pass finds the new API in use (plan 3.6).
  final List<String> done;

  /// State of one item id; dismissal wins over done because it is the
  /// stronger statement of intent.
  ItemState stateOf(String itemId) {
    if (dismissed.contains(itemId)) return ItemState.dismissed;
    if (done.contains(itemId)) return ItemState.done;
    return ItemState.open;
  }

  /// Returns a copy with selected fields replaced, used by the CLI writers
  /// because the model is immutable.
  PackageReviewState copyWith({
    String? reviewedVersion,
    BaselineSource? baselineSource,
    DateTime? reviewedAt,
    List<String>? dismissed,
    List<String>? done,
  }) => PackageReviewState(
    reviewedVersion: reviewedVersion ?? this.reviewedVersion,
    baselineSource: baselineSource ?? this.baselineSource,
    reviewedAt: reviewedAt ?? this.reviewedAt,
    dismissed: dismissed ?? this.dismissed,
    done: done ?? this.done,
  );

  /// Serializes; id lists are sorted so the file is stable when committed.
  Map<String, Object?> toJson() => {
    'reviewedVersion': reviewedVersion,
    'baselineSource': baselineSource.wire,
    'reviewedAt': reviewedAt == null ? null : isoUtc(reviewedAt!),
    'dismissed': [...dismissed]..sort(),
    'done': [...done]..sort(),
  };
}

/// The whole review file.
class ReviewFile {
  /// Creates a review file model.
  const ReviewFile({required this.generator, this.packages = const {}});

  /// Reads and validates a review file.
  factory ReviewFile.fromJson(Object? decoded) {
    final json = asObject(decoded, 'review file');
    checkSchemaHeader(json, PackageApiSchemas.review);
    final raw = optObject(json, 'packages') ?? const {};
    final packages = <String, PackageReviewState>{};
    for (final entry in raw.entries) {
      final value = entry.value;
      // Skip malformed package entries rather than losing every other
      // package's dismissals because one entry was hand-edited badly.
      if (value is! Map) continue;
      try {
        packages[entry.key] = PackageReviewState.fromJson(
          asObject(value, entry.key),
        );
      } on ContractFormatException {
        continue;
      }
    }
    return ReviewFile(
      generator: Generator.fromJson(optObject(json, 'generator')),
      packages: Map.unmodifiable(packages),
    );
  }

  /// Producer of the last write.
  final Generator generator;

  /// State keyed by package name.
  final Map<String, PackageReviewState> packages;

  /// Returns a copy with [name]'s state replaced.
  ReviewFile withPackage(String name, PackageReviewState state) => ReviewFile(
    generator: generator,
    packages: Map.unmodifiable({...packages, name: state}),
  );

  /// Serializes with packages sorted by name for stable committed files.
  Map<String, Object?> toJson() {
    final names = packages.keys.toList()..sort();
    return {
      ...schemaHeader(PackageApiSchemas.review, generator),
      'packages': {for (final n in names) n: packages[n]!.toJson()},
    };
  }
}
