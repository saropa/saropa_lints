/// Registering a written diff file in `index.json` (plan 4.3).
library;

import '../cli/invocation.dart';
import '../contract/diff_file.dart';
import '../contract/index_file.dart';
import '../contract/wire_enums.dart';
import '../io/index_upsert.dart';

/// Upserts the entry for [file], written at [path], through the shared
/// writer: an unreadable index only warns, because the diff file is
/// already written and the command must not report failure for it.
Future<void> registerDiff(
  PackageApiInvocation inv,
  DiffFile file,
  String path,
) => upsertIndexEntry(
  inv.paths,
  IndexEntry(
    kind: ContractFileKind.diff,
    path: inv.paths.relativeToDir(path),
    package: file.package,
    from: file.from,
    to: file.to,
    generatedAt: file.generatedAt,
  ),
  generator: inv.generator,
  progress: inv.progress,
);
