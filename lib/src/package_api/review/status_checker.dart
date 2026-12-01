/// Component (d): which contract files are missing or stale (plan 4.5).
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../contract/json_read.dart';
import '../contract/review_file.dart';
import '../contract/schema.dart';
import '../contract/status_file.dart';
import '../contract/usage_file.dart';
import '../contract/wire_enums.dart';
import '../diff/api_differ.dart';
import '../io/installed_packages.dart';
import '../io/json_file_io.dart';
import '../io/package_api_paths.dart';
import '../io/project_lock.dart';
import '../surface/source_freshness.dart';
import '../surface/surface_extractor.dart';
import '../usage/usage_counter.dart';
import 'diff_catalog.dart';
import 'review_store.dart';
import 'version_order.dart';

/// Prefix of every fixing command printed to the user.
const String _cli = 'dart run saropa_lints package-api';

/// Signature of component (c)'s `computeUsageInputs`.
typedef UsageInputsReader =
    Future<UsageInputs> Function(String projectRoot, {List<String> roots});

/// Checks every contract file of one project.
class StatusChecker {
  /// Creates a checker. [usageInputs] is replaceable so tests can decide
  /// what the project currently hashes to.
  const StatusChecker({this.usageInputs = computeUsageInputs});

  /// Computes the current staleness inputs of a project.
  final UsageInputsReader usageInputs;

  /// Status of every expected file under [paths].
  ///
  /// Contract: `usage.json` stale when `computeUsageInputs` (component c)
  /// differs; surface and diff files stale only when schema major or
  /// `extractionVersion` (`surfaceExtractionVersion`,
  /// `diffExtractionVersion`) differs; overall `running` when the project
  /// lock is held; every non-ready file names its fixing command (an
  /// unreadable `review.json` has none: it is user state, fixed by hand).
  /// Never starts any analysis itself.
  Future<StatusReport> check(
    PackageApiPaths paths, {
    required Generator generator,
  }) async {
    final installed = await readInstalledPackages(paths.projectRoot);
    final files = <FileStatus>[
      await _usage(paths, hasLock: installed.isNotEmpty),
      ...await _surfaces(paths, installed),
      ...await _diffs(paths, installed, generator),
      ...await _optional(paths),
    ]..sort((a, b) => a.path.compareTo(b.path));
    return _report(files, generator, running: await _lockHeld(paths));
  }

  Future<FileStatus> _usage(
    PackageApiPaths paths, {
    required bool hasLock,
  }) async {
    final path = paths.relative(paths.usage);
    FileStatus status(FileState state, [String? reason, String? command]) =>
        FileStatus(
          kind: ContractFileKind.usage,
          path: path,
          state: state,
          reason: reason,
          command: command,
        );
    // Without a lockfile nothing can be counted; say what comes first.
    if (!hasLock) {
      return status(
        FileState.missing,
        'pubspec.lock is missing or lists no packages',
        'dart pub get',
      );
    }
    if (!await File(paths.usage).exists()) {
      return status(FileState.missing, 'not generated yet', '$_cli usage');
    }
    final UsageFile file;
    try {
      file = UsageFile.fromJson(await readJsonOrNull(paths.usage));
    } on Exception catch (error) {
      return status(FileState.stale, 'unreadable: $error', '$_cli usage');
    }
    final recorded = file.inputs;
    final roots = recorded.roots.isEmpty ? defaultUsageRoots : recorded.roots;
    final current = await usageInputs(paths.projectRoot, roots: roots);
    if (recorded.pubspecLockSha256 != current.pubspecLockSha256) {
      return status(FileState.stale, 'pubspec.lock changed', '$_cli usage');
    }
    if (recorded.sourceDigestSha256 != current.sourceDigestSha256) {
      return status(FileState.stale, 'source files changed', '$_cli usage');
    }
    return status(FileState.ready);
  }

  /// Existing surface files, plus one missing entry per direct dependency
  /// whose installed version has none.
  Future<List<FileStatus>> _surfaces(
    PackageApiPaths paths,
    Map<String, InstalledPackage> installed,
  ) async {
    final out = <FileStatus>[];
    final seen = <String>{};
    final directory = Directory(p.join(paths.dir, 'surface'));
    if (await directory.exists()) {
      await for (final entity in directory.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        final name = p.basenameWithoutExtension(entity.path);
        final at = name.indexOf('@');
        if (at <= 0) continue;
        final package = name.substring(0, at);
        final version = name.substring(at + 1);
        seen.add(paths.surface(package, version));
        final lockEntry = installed[package];
        final isInstalled = lockEntry?.version == version;
        out.add(
          _existing(
            paths,
            ContractFileKind.surface,
            entity.path,
            package: package,
            reason:
                await _outdated(
                  entity.path,
                  PackageApiSchemas.surface,
                  surfaceExtractionVersion,
                ) ??
                await _sourcesChanged(entity.path, isInstalled, lockEntry),
            command:
                '$_cli surface $package'
                '${isInstalled ? '' : ' --version $version'}',
          ),
        );
      }
    }
    for (final package in installed.values) {
      // Unfetched packages have no source to extract from.
      if (!package.isDirect || package.rootDir == null) continue;
      final path = paths.surface(package.name, package.version);
      if (seen.contains(path)) continue;
      out.add(
        FileStatus(
          kind: ContractFileKind.surface,
          path: paths.relative(path),
          state: FileState.missing,
          package: package.name,
          reason: 'not generated yet',
          command: '$_cli surface ${package.name}',
        ),
      );
    }
    return out;
  }

  /// Existing diff files, plus the reviewed-to-installed diff of any hosted
  /// direct dependency upgraded since review. The installed-to-latest diff
  /// is not expected: knowing "latest" would need the network.
  Future<List<FileStatus>> _diffs(
    PackageApiPaths paths,
    Map<String, InstalledPackage> installed,
    Generator generator,
  ) async {
    final out = <FileStatus>[];
    final seen = <String>{};
    for (final diff in await listDiffFiles(paths)) {
      seen.add(paths.diff(diff.package, diff.from, diff.to));
      out.add(
        _existing(
          paths,
          ContractFileKind.diff,
          diff.path,
          package: diff.package,
          reason: await _outdated(
            diff.path,
            PackageApiSchemas.diff,
            diffExtractionVersion,
          ),
          command:
              '$_cli diff ${diff.package} --from ${diff.from} --to ${diff.to}',
        ),
      );
    }
    final store = ReviewStore(paths, generator: generator);
    final ReviewFile review;
    try {
      review = await store.load();
    } on Exception {
      // Reported on its own line by _optional.
      return out;
    }
    for (final package in installed.values) {
      // Only hosted packages have archives of other versions to diff.
      if (!package.isDirect || package.source != 'hosted') continue;
      final state = await store.stateFor(
        package.name,
        installedVersion: package.version,
        file: review,
      );
      final from = state.reviewedVersion;
      final order = compareVersions(from, package.version);
      if (order == null || order >= 0) continue;
      final path = paths.diff(package.name, from, package.version);
      if (seen.contains(path)) continue;
      out.add(
        FileStatus(
          kind: ContractFileKind.diff,
          path: paths.relative(path),
          state: FileState.missing,
          package: package.name,
          reason: 'upgraded since last review; diff not generated yet',
          command:
              '$_cli diff ${package.name} --from $from '
              '--to ${package.version}',
        ),
      );
    }
    return out;
  }

  /// `review.json` and `index.json`: listed only when present, because a
  /// project with no review actions yet is not missing anything.
  Future<List<FileStatus>> _optional(PackageApiPaths paths) async {
    final out = <FileStatus>[];
    if (await File(paths.review).exists()) {
      final reason = await _outdated(
        paths.review,
        PackageApiSchemas.review,
        null,
      );
      out.add(
        _existing(
          paths,
          ContractFileKind.review,
          paths.review,
          // No command can rebuild user state, so say what to do instead.
          reason: reason == null ? null : '$reason; fix or delete the file',
          command: null,
        ),
      );
    }
    if (await File(paths.index).exists()) {
      out.add(
        _existing(
          paths,
          ContractFileKind.indexFile,
          paths.index,
          reason: await _outdated(paths.index, PackageApiSchemas.index, null),
          // Any writing command rewrites the index.
          command: '$_cli usage',
        ),
      );
    }
    return out;
  }

  /// Why the file at [path] cannot be trusted, or null when it is current.
  /// [extraction] is null for files no algorithm version applies to.
  Future<String?> _outdated(String path, String schema, int? extraction) async {
    try {
      final json = asObject(await readJsonOrNull(path), 'file');
      checkSchemaHeader(json, schema);
      if (extraction == null) return null;
      final generator = Generator.fromJson(optObject(json, 'generator'));
      return generator.extractionVersion == extraction
          ? null
          : 'generated by a different extraction version';
    } on Exception catch (error) {
      return 'unreadable: $error';
    }
  }

  /// Status of a file that exists: ready unless [reason] says otherwise.
  FileStatus _existing(
    PackageApiPaths paths,
    ContractFileKind kind,
    String path, {
    required String? reason,
    required String? command,
    String? package,
  }) => FileStatus(
    kind: kind,
    path: paths.relative(path),
    state: reason == null ? FileState.ready : FileState.stale,
    package: package,
    reason: reason,
    command: reason == null ? null : command,
  );

  /// Reason a surface of a path, git or SDK package is stale although its
  /// version is unchanged (its sources were edited or the SDK upgraded),
  /// or null. Hosted releases never change, so they are never checked.
  Future<String?> _sourcesChanged(
    String surfacePath,
    bool isInstalled,
    InstalledPackage? lockEntry,
  ) async {
    final root = lockEntry?.rootDir;
    if (!isInstalled || lockEntry == null || root == null) return null;
    if (!isMutableSource(lockEntry.source)) return null;
    return await sourcesNewerThan(surfacePath, root)
        ? 'package sources changed since extraction'
        : null;
  }

  /// Looks at the lock without taking it, so `status` never blocks a run.
  /// A lock past [lockStaleAfter] belongs to a crashed process.
  Future<bool> _lockHeld(PackageApiPaths paths) async {
    try {
      final modified = await File(paths.lock).lastModified();
      return DateTime.now().difference(modified) <= lockStaleAfter;
    } on FileSystemException {
      return false;
    }
  }

  /// Rolls the files up into the overall state, reason and command.
  StatusReport _report(
    List<FileStatus> files,
    Generator generator, {
    required bool running,
  }) {
    final notReady = files.where((f) => f.state != FileState.ready).toList();
    final missing = notReady.any((f) => f.state == FileState.missing);
    final state = running
        ? DataState.running
        : notReady.isEmpty
        ? DataState.ready
        : missing
        ? DataState.missing
        : DataState.stale;
    // `usage` is what most advice depends on, so it leads when not ready.
    final lead =
        notReady.where((f) => f.kind == ContractFileKind.usage).firstOrNull ??
        notReady.where((f) => f.command != null).firstOrNull ??
        notReady.firstOrNull;
    final more = notReady.length > 1
        ? ' (and ${notReady.length - 1} more)'
        : '';
    return StatusReport(
      generator: generator,
      generatedAt: DateTime.now().toUtc(),
      state: state,
      reason: running
          ? 'another package-api run is in progress'
          : lead == null
          ? null
          : '${lead.path}: ${lead.reason}$more',
      command: running ? null : lead?.command,
      files: files,
    );
  }
}
