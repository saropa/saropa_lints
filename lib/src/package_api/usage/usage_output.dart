/// Writing `usage.json`: merging a partial run into the existing file and
/// registering the file in `index.json` (plan 4.3).
library;

import '../contract/index_file.dart';
import '../contract/schema.dart';
import '../contract/usage_file.dart';
import '../contract/wire_enums.dart';
import '../io/index_upsert.dart';
import '../io/json_file_io.dart';
import '../io/package_api_paths.dart';
import '../io/progress_reporter.dart';

/// Merges [fresh] (counted for [counted] only) into [existing].
///
/// Decision 9 recounts only changed packages after a lockfile change, so a
/// `--package` run must keep every other package's record. Packages that
/// are no longer direct dependencies ([direct]) are dropped so a removed
/// dependency does not linger.
///
/// Inputs: the lock hash and roots come from the fresh run. The source
/// digest is taken from the fresh run only when it equals the previous
/// one; otherwise the previous digest is kept, so the merged file reads
/// stale. Kept records were counted from the old sources, and claiming the
/// new digest would hide that.
///
/// The lock hash follows the same rule per package. Bug fixed: it was
/// always taken from the fresh run, so when the lock change also moved a
/// package that this run did not recount, its kept record carried the old
/// version while the file read fresh (status compares only the lock hash).
/// With [installedVersions] (name to locked version), any kept record
/// whose version differs keeps the previous lock hash, so the file reads
/// stale until that package is recounted.
UsageFile mergeUsage({
  required UsageFile? existing,
  required UsageFile fresh,
  required Set<String> counted,
  required Set<String> direct,
  Map<String, String>? installedVersions,
}) {
  if (existing == null) return fresh;
  final byName = <String, PackageUsage>{
    for (final p in existing.packages)
      if (direct.contains(p.name) && !counted.contains(p.name)) p.name: p,
    for (final p in fresh.packages) p.name: p,
  };
  final names = byName.keys.toList()..sort();
  final sameSources =
      existing.inputs.sourceDigestSha256 == fresh.inputs.sourceDigestSha256;
  // A kept (not recounted) record counted against another version than
  // the one locked now is outdated, whatever the fresh run says.
  final keptDrifted =
      installedVersions != null &&
      byName.values.any(
        (p) =>
            !counted.contains(p.name) &&
            installedVersions[p.name] != null &&
            installedVersions[p.name] != p.version,
      );
  return UsageFile(
    generator: fresh.generator,
    generatedAt: fresh.generatedAt,
    inputs: UsageInputs(
      pubspecLockSha256: keptDrifted
          ? existing.inputs.pubspecLockSha256
          : fresh.inputs.pubspecLockSha256,
      sourceDigestSha256: sameSources
          ? fresh.inputs.sourceDigestSha256
          : existing.inputs.sourceDigestSha256,
      roots: fresh.inputs.roots,
    ),
    packages: [for (final n in names) byName[n]!],
  );
}

/// Reads the current `usage.json`, or null when it is absent or cannot be
/// read (corrupt JSON, another schema major). An unreadable file is
/// replaced rather than merged: there is nothing trustworthy to keep.
Future<UsageFile?> readExistingUsage(
  PackageApiPaths paths,
  ProgressReporter progress,
) async {
  try {
    final decoded = await readJsonOrNull(paths.usage);
    return decoded == null ? null : UsageFile.fromJson(decoded);
  } on Object catch (error) {
    progress.warning('existing usage.json not merged ($error)');
    return null;
  }
}

/// Writes `usage.json` atomically, then registers it in `index.json`.
Future<void> writeUsage(
  PackageApiPaths paths,
  UsageFile file,
  Generator generator,
  ProgressReporter progress,
) async {
  await writeJsonAtomic(paths.usage, file.toJson());
  await _upsertIndex(paths, file, generator, progress);
}

/// Adds or replaces the `usage.json` entry of `index.json` through the
/// shared writer (same handling of a corrupt or newer index as surface
/// and diff).
Future<void> _upsertIndex(
  PackageApiPaths paths,
  UsageFile file,
  Generator generator,
  ProgressReporter progress,
) => upsertIndexEntry(
  paths,
  IndexEntry(
    kind: ContractFileKind.usage,
    path: paths.relativeToDir(paths.usage),
    generatedAt: file.generatedAt,
  ),
  generator: generator,
  progress: progress,
);
