/// The one `index.json` writer shared by surface, diff and usage (plan 4.3).
///
/// Bug fixed: three writers handled an unreadable index three ways. The
/// diff and surface writers threw on a newer-major or wrong-shape index
/// AFTER their own file was written, so the command exited 2 although its
/// output existed; usage warned and skipped. Every writer now behaves like
/// usage did: the output file stands, the index problem is a warning.
library;

import '../contract/index_file.dart';
import '../contract/json_read.dart';
import '../contract/schema.dart';
import 'json_file_io.dart';
import 'package_api_paths.dart';
import 'progress_reporter.dart';

/// Adds or replaces [entry] in `index.json`, keeping other entries.
///
/// - Missing index: created with this entry.
/// - Not JSON, or JSON of the wrong shape: rebuilt from this entry (the
///   index is only a listing every writer re-registers into).
/// - Newer schema major: left untouched with a warning, because a newer
///   tool wrote it and overwriting would destroy fields this build cannot
///   read.
/// - [skipIfCurrent]: no write when an entry with the same path, kind and
///   `generatedAt` already exists, so re-reading a cached file does not
///   rewrite the index each time.
///
/// Runs under the project lock, so the read-modify-write is safe.
Future<void> upsertIndexEntry(
  PackageApiPaths paths,
  IndexEntry entry, {
  required Generator generator,
  required ProgressReporter progress,
  bool skipIfCurrent = false,
}) async {
  IndexFile index;
  try {
    final decoded = await readJsonOrNull(paths.index);
    index = decoded == null
        ? IndexFile(generator: generator)
        : IndexFile.fromJson(decoded);
  } on SchemaVersionException catch (error) {
    progress.warning('index.json not updated (${error.message})');
    return;
  } on FormatException catch (error) {
    // Not JSON at all.
    progress.warning('index.json was corrupt and is rebuilt ($error)');
    index = IndexFile(generator: generator);
  } on ContractFormatException catch (error) {
    // JSON, but not the index shape: equally unusable.
    progress.warning('index.json was corrupt and is rebuilt ($error)');
    index = IndexFile(generator: generator);
  }
  if (skipIfCurrent) {
    final existing = index.files.where((f) => f.path == entry.path).firstOrNull;
    if (existing != null &&
        existing.kind == entry.kind &&
        existing.generatedAt == entry.generatedAt) {
      return;
    }
  }
  final updated = index.upsert(entry);
  // The index's generator records the last writer, so it is replaced with
  // this run's producer rather than kept from the previous write.
  await writeJsonAtomic(
    paths.index,
    IndexFile(generator: generator, files: updated.files).toJson(),
  );
}
