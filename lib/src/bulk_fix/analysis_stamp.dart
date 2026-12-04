/// Disk-modification stamps for cached per-file analysis results.
///
/// The language server caches each file's diagnostics and later computes
/// quick-fix edits from their offsets. A file changed on disk without a
/// didSave (another tool, a git checkout) makes those offsets stale, so each
/// cached result carries the file's mtime and is re-analyzed when the disk
/// mtime no longer matches.
///
/// Kept out of bin/lsp_server.dart so the ordering that makes the stamp
/// trustworthy is unit-testable: the stamp must be read BEFORE analysis.
/// Read after, a write landing mid-analysis gave old diagnostics the new
/// mtime, and the stale result was never refreshed.
library;

import 'dart:io';

/// An analysis result plus the mtime of its file read before it started.
class StampedAnalysis<T> {
  /// Pairs [result] with [stamp] (null = mtime unreadable).
  const StampedAnalysis(this.result, this.stamp);

  /// What the analysis returned.
  final T result;

  /// Disk mtime read before the analysis began; null when unreadable.
  final DateTime? stamp;
}

/// Disk mtime of [path], or null when the file cannot be stat'ed.
Future<DateTime?> readFileStamp(String path) async {
  try {
    return await File(path).lastModified();
  } on FileSystemException {
    return null;
  }
}

/// How many mtime reads [readFileStamps] keeps in flight at once.
///
/// Why bounded: each async stat may take a thread from the VM's fixed-size
/// blocking-I/O pool, and thousands at once crashed the server with "Could
/// not start thread" (the workspace scan caps its own reads at the same 20).
/// Why parallel at all: measured on 5,000 files (Windows, NTFS, warm cache),
/// one-at-a-time reads took 0.5-1.1 s and 20-wide batches 0.10-0.14 s, and
/// the whole-workspace Fix All summary reads every cached file's mtime.
const int fileStampBatchWidth = 20;

/// Disk mtimes of [paths] in order (null = unreadable), read
/// [fileStampBatchWidth] at a time. [isCanceled] is checked between batches;
/// when it returns true the reads stop and null is returned instead of a
/// partial list, so a caller can never mistake a cut-short list for a full
/// one.
Future<List<DateTime?>?> readFileStamps(
  List<String> paths, {
  bool Function()? isCanceled,
}) async {
  final stamps = <DateTime?>[];
  for (var i = 0; i < paths.length; i += fileStampBatchWidth) {
    if (isCanceled?.call() ?? false) return null;
    final end = (i + fileStampBatchWidth).clamp(0, paths.length);
    // One batch in flight at a time; within it the reads overlap.
    stamps.addAll(await Future.wait(paths.sublist(i, end).map(readFileStamp)));
  }
  return stamps;
}

/// Runs [analyze] with the mtime of [path] read FIRST.
///
/// The early read errs on the safe side: a write that lands while
/// [analyze] runs leaves the result stamped with the older mtime, so the
/// next freshness check sees a mismatch and re-analyzes. The opposite
/// order hid exactly that write.
Future<StampedAnalysis<T>> analyzeWithStamp<T>(
  String path,
  Future<T> Function() analyze,
) async {
  final stamp = await readFileStamp(path);
  return StampedAnalysis(await analyze(), stamp);
}

/// True when a result stamped [stamp] still describes a file whose disk
/// mtime is now [current]. A missing stamp is never current: with no known
/// base, re-analysis is the only safe choice.
bool isAnalysisCurrent({required DateTime? stamp, required DateTime current}) =>
    stamp != null && stamp == current;
