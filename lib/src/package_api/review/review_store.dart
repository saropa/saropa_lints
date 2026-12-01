/// Component (d): `review.json` persistence and the first-run baseline
/// (plan 3.5).
library;

import '../contract/index_file.dart';
import '../contract/json_read.dart';
import '../contract/review_file.dart';
import '../contract/schema.dart';
import '../contract/wire_enums.dart';
import '../io/json_file_io.dart';
import '../io/package_api_paths.dart';
import 'lock_history.dart';

/// Reads and writes `review.json`.
class ReviewStore {
  /// Creates a store for one project.
  ReviewStore(this.paths, {required this.generator});

  /// Contract file locations.
  final PackageApiPaths paths;

  /// Producer record stamped on writes.
  final Generator generator;

  // Shared across stateFor calls so each lockfile revision is read once.
  late final LockHistory _history = LockHistory(paths.projectRoot);

  /// Loads the review file; a missing file yields an empty model (no
  /// packages), not an error. Throws `SchemaVersionException` for an
  /// unknown major, and `FormatException` for malformed JSON so a damaged
  /// file is never silently replaced by an empty one on the next save.
  Future<ReviewFile> load() async {
    final decoded = await readJsonOrNull(paths.review);
    if (decoded == null) return ReviewFile(generator: generator);
    return ReviewFile.fromJson(decoded);
  }

  /// Writes [file] atomically (`writeJsonAtomic`) and lists it in
  /// `index.json`.
  Future<void> save(ReviewFile file) async {
    // The index is read first so an index from a newer major aborts before
    // anything is written.
    final index = await _loadIndex();
    // The current tool is the producer of this write, whoever wrote last.
    final stamped = ReviewFile(generator: generator, packages: file.packages);
    await writeJsonAtomic(paths.review, stamped.toJson());
    final entry = IndexEntry(
      kind: ContractFileKind.review,
      path: paths.relativeToDir(paths.review),
      generatedAt: DateTime.now().toUtc(),
    );
    await writeJsonAtomic(paths.index, index.upsert(entry).toJson());
  }

  /// The current index, or an empty one when absent or corrupt (the index
  /// only lists files, so rebuilding it loses no user data).
  Future<IndexFile> _loadIndex() async {
    final empty = IndexFile(generator: generator);
    try {
      final decoded = await readJsonOrNull(paths.index);
      if (decoded == null) return empty;
      final read = IndexFile.fromJson(decoded);
      return IndexFile(generator: generator, files: read.files);
    } on FormatException {
      return empty;
    } on ContractFormatException {
      return empty;
    }
  }

  /// State of [package], creating the first-run baseline when absent:
  /// the previous version of [package] in the git history of
  /// `pubspec.lock` (as [baselineFromLockHistory] reads it), else
  /// [installedVersion] so nothing reads as just installed.
  ///
  /// A created baseline is returned, not written: read-only commands call
  /// this, and only `review`, `dismiss` and `done` persist state. Pass
  /// [file] to avoid reloading `review.json` for each package.
  Future<PackageReviewState> stateFor(
    String package, {
    required String installedVersion,
    ReviewFile? file,
  }) async {
    final stored = (file ?? await load()).packages[package];
    if (stored != null) return stored;
    final previous = await _history.previousVersion(package, installedVersion);
    return PackageReviewState(
      reviewedVersion: previous ?? installedVersion,
      baselineSource: previous == null
          ? BaselineSource.installed
          : BaselineSource.gitHistory,
    );
  }
}

/// The version of [package] locked before the current one, from the git
/// history of `<projectRoot>/pubspec.lock`, or null when there is no git
/// repository, no earlier lockfile, or the package is new.
Future<String?> baselineFromLockHistory(
  String projectRoot,
  String package, {
  required String installedVersion,
}) => LockHistory(projectRoot).previousVersion(package, installedVersion);
