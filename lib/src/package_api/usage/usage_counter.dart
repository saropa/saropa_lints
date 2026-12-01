/// Component (c): resolved usage counting (plan 3.4).
///
/// Counts references from project code into each direct dependency through
/// the analyzer element model, keyed by the surface API id, with app, test
/// and generated scopes, named arguments and every location. The resolved
/// pass itself lives in `usage_resolution.dart`; this file selects what to
/// count, assembles the result and owns the public signatures.
library;

import '../contract/schema.dart';
import '../contract/surface_file.dart';
import '../contract/usage_file.dart';
import '../io/installed_packages.dart';
import '../io/progress_reporter.dart';
import 'api_resolver.dart';
import 'source_files.dart';
import 'surface_index.dart';
import 'usage_accumulator.dart';
import 'usage_resolution.dart';

// Re-exported so callers (the status checker, component d) reach the
// shared staleness hashing and default roots through the counter's
// library, as the foundation signatures promise.
export 'source_files.dart' show computeUsageInputs, defaultUsageRoots;

/// Version of the counting algorithm, stamped as `generator
/// .extractionVersion` on `usage.json`. Bump when the same project would
/// produce different counts (plan 4.5 staleness).
const int usageExtractionVersion = 1;

/// What to count.
class UsageRequest {
  /// Creates a request.
  const UsageRequest({
    required this.projectRoot,
    this.packages,
    this.roots = defaultUsageRoots,
  });

  /// Absolute project root.
  final String projectRoot;

  /// Restrict to these package names (`usage --package`, decision 9:
  /// after a lockfile change only changed packages); null means every
  /// direct dependency.
  final Set<String>? packages;

  /// Project-relative directories to scan; missing ones are skipped.
  final List<String> roots;
}

/// Looks up the installed surface of a package so `apisAvailable` can be
/// filled; returns null when none exists (then `apisAvailable` is null).
typedef InstalledSurfaceLookup = Future<SurfaceFile?> Function(String package);

/// Counts references from project code into dependencies.
class UsageCounter {
  /// Creates a counter.
  ///
  /// [batchSize] and [maxRssMb] bound memory on large projects (see
  /// `usage_resolution.dart`); the defaults suit a developer machine and
  /// exist as parameters so tests can force several batches.
  const UsageCounter({this.batchSize = 500, this.maxRssMb = 3072});

  /// Files resolved per analysis collection before it is rebuilt.
  final int batchSize;

  /// Floor (MB) of the RSS ceiling that rebuilds the collection early.
  /// The run raises it to the one-context baseline plus headroom, so a
  /// project whose single context is larger than this value (a big
  /// Flutter app) does not rebuild after every file.
  final int maxRssMb;

  /// Counts usage for [request].
  ///
  /// Contract: one resolved pass; references attributed through the
  /// element's library and keyed by the surface API id; generated code in
  /// its own scope and excluded from totals; any unresolved file sets
  /// `complete: false` for every package it could have referenced;
  /// `inputs` filled by `computeUsageInputs` so status agrees on staleness.
  Future<UsageFile> count(
    UsageRequest request, {
    required Generator generator,
    required Map<String, InstalledPackage> installed,
    required InstalledSurfaceLookup surfaces,
    ProgressReporter progress = const SilentProgress(),
  }) async {
    // Inputs are hashed before counting: an edit made during the run then
    // makes the file read stale, never fresh with outdated counts.
    final inputs = await computeUsageInputs(
      request.projectRoot,
      roots: request.roots,
    );
    final selected = _selectPackages(installed, request.packages);
    final targets = <String, UsageTarget>{};
    final apisAvailable = <String, int>{};
    for (final package in selected) {
      final index = await _surfaceIndex(package.name, surfaces, progress);
      if (index != null) apisAvailable[package.name] = index.declarationCount;
      targets[package.name] = UsageTarget(
        name: package.name,
        rootDir: package.rootDir,
        surface: index,
      );
    }
    final accumulator = UsageAccumulator(targets.keys);
    // A package that is not fetched cannot resolve: its zero is unknown.
    for (final target in targets.values) {
      if (target.rootDir == null) accumulator.markIncomplete(target.name);
    }
    final files = await listUsageSourceFiles(
      request.projectRoot,
      request.roots,
    );
    progress.progress('list', done: files.length, total: files.length);
    if (targets.isNotEmpty && files.isNotEmpty) {
      await UsageResolutionRun(
        projectRoot: request.projectRoot,
        roots: request.roots,
        targets: targets,
        packageRoots: {
          for (final entry in installed.entries) entry.key: entry.value.rootDir,
        },
        accumulator: accumulator,
        progress: progress,
        batchSize: batchSize < 1 ? 1 : batchSize,
        maxRssMb: maxRssMb,
      ).run(files);
    }
    return UsageFile(
      generator: generator.withExtraction(usageExtractionVersion),
      generatedAt: DateTime.now().toUtc(),
      inputs: inputs,
      packages: accumulator.build(installed, apisAvailable),
    );
  }

  /// Direct dependencies only (decision 6), narrowed to [only] when given.
  static List<InstalledPackage> _selectPackages(
    Map<String, InstalledPackage> installed,
    Set<String>? only,
  ) => [
    for (final package in installed.values)
      if (package.isDirect && (only == null || only.contains(package.name)))
        package,
  ];

  /// Reads the installed surface, treating any failure as "no surface":
  /// a missing or unreadable surface only loses `apisAvailable` and the
  /// extractor's id choice, never the counts themselves.
  static Future<SurfaceIndex?> _surfaceIndex(
    String package,
    InstalledSurfaceLookup surfaces,
    ProgressReporter progress,
  ) async {
    try {
      final file = await surfaces(package);
      return file == null ? null : SurfaceIndex(file);
    } on Object catch (error) {
      progress.warning('$package: installed surface not read ($error)');
      return null;
    }
  }
}
