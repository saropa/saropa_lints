/// Component (a): reading and writing surface files, with extraction on a
/// cache miss. The differ and the usage counter get surfaces only through
/// [SurfaceStore], so caching rules live in one place.
library;

import '../contract/index_file.dart';
import '../contract/json_read.dart';
import '../contract/schema.dart';
import '../contract/surface_file.dart';
import '../contract/wire_enums.dart';
import '../io/index_upsert.dart';
import '../io/json_file_io.dart';
import '../io/package_api_paths.dart';
import '../io/progress_reporter.dart';
import 'source_freshness.dart';
import 'surface_extractor.dart';

/// Loads, caches and writes surface files.
class SurfaceStore {
  /// Creates a store for one project's contract directory.
  SurfaceStore(this.paths, {required this.generator});

  /// Contract file locations.
  final PackageApiPaths paths;

  /// Producer record to stamp on extracted files.
  final Generator generator;

  /// Returns the cached surface of [package]@[version] if present and not
  /// stale (same schema major and `surfaceExtractionVersion`), else null.
  ///
  /// Looks in `surface/` (installed versions) then `cache/surfaces/`.
  ///
  /// [mutableRoot] is the source directory of a package whose content can
  /// change without a version change (path, git, SDK); a cached surface
  /// older than those sources is treated as missing. Null for hosted
  /// releases, which never change.
  Future<SurfaceFile?> read(
    String package,
    String version, {
    String? mutableRoot,
  }) async =>
      await _readAt(paths.surface(package, version), mutableRoot) ??
      await _readAt(paths.cachedSurface(package, version), mutableRoot);

  /// Returns the surface of [package]@[version], extracting from
  /// [packageRoot] and writing it on a cache miss.
  ///
  /// [installed] selects the destination: `surface/` for the installed
  /// version of a direct dependency (listed in `index.json`), otherwise
  /// `cache/surfaces/`. [mutable] marks a path, git or SDK package: its
  /// cached surface is reused only while it is newer than [packageRoot]'s
  /// sources (see `source_freshness.dart`).
  Future<SurfaceFile> obtain(
    String package,
    String version, {
    required String packageRoot,
    required bool installed,
    bool mutable = false,
    ProgressReporter progress = const SilentProgress(),
  }) async {
    final target = installed
        ? paths.surface(package, version)
        : paths.cachedSurface(package, version);
    final mutableRoot = mutable ? packageRoot : null;
    final atTarget = await _readAt(target, mutableRoot);
    if (atTarget != null) {
      // The file exists, but an earlier run may have died between writing
      // it and listing it; make sure installed surfaces are indexed.
      if (installed) {
        await _index(package, version, atTarget, target, progress);
      }
      return atTarget;
    }
    // Published versions never change (plan 4.5), so a surface cached for
    // a non-installed run is reused when the version becomes installed
    // instead of parsing the package again.
    final reusable = installed
        ? await _readAt(paths.cachedSurface(package, version), mutableRoot)
        : null;
    final file =
        reusable ??
        await const SurfaceExtractor().extract(
          SurfaceRequest(
            packageName: package,
            version: version,
            packageRoot: packageRoot,
          ),
          generator: generator,
          progress: progress,
        );
    await writeJsonAtomic(target, file.toJson());
    if (installed) await _index(package, version, file, target, progress);
    return file;
  }

  /// Reads the surface at [path], or null when it is missing, corrupt,
  /// of another schema major, or written by another extraction version.
  ///
  /// Every such case means "extract again"; a corrupt cache file must not
  /// fail the diff or usage run that asked for it.
  ///
  /// With [mutableRoot], a file older than that package's sources is also
  /// a miss (the package changed under the same version).
  Future<SurfaceFile?> _readAt(String path, [String? mutableRoot]) async {
    try {
      final decoded = await readJsonOrNull(path);
      if (decoded == null) return null;
      final file = SurfaceFile.fromJson(decoded);
      if (file.generator.extractionVersion != surfaceExtractionVersion) {
        return null;
      }
      if (mutableRoot != null && await sourcesNewerThan(path, mutableRoot)) {
        return null;
      }
      return file;
    } on SchemaVersionException {
      return null;
    } on FormatException {
      return null;
    } on ContractFormatException {
      // Bug fixed: valid JSON of the wrong shape raised this (it is not a
      // FormatException), so one bad cache file failed the whole surface,
      // diff or usage run instead of being re-extracted.
      return null;
    }
  }

  /// Lists [path] in `index.json` through the shared writer: a corrupt
  /// index is rebuilt, a newer-major index only warns (the surface file is
  /// already written, so the command must not fail for the index), and an
  /// entry that is already current is not rewritten.
  Future<void> _index(
    String package,
    String version,
    SurfaceFile file,
    String path,
    ProgressReporter progress,
  ) => upsertIndexEntry(
    paths,
    IndexEntry(
      kind: ContractFileKind.surface,
      path: paths.relativeToDir(path),
      package: package,
      version: version,
      generatedAt: file.generatedAt,
    ),
    generator: _indexGenerator,
    progress: progress,
    skipIfCurrent: true,
  );

  /// The index records the tool, not an extraction algorithm.
  Generator get _indexGenerator =>
      Generator(name: generator.name, version: generator.version);
}
