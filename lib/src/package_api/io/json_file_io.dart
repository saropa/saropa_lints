/// Atomic JSON writes and tolerant JSON reads for contract files.
///
/// Plan 4.4: writes are atomic (temporary file, then rename) so a consumer
/// polling the directory never reads half a file, and a crash mid-write
/// leaves the previous version intact.
library;

import 'dart:convert';
import 'dart:io';

/// Encoder shared by every writer: two-space indent so checked-in sample
/// files and committed `review.json` diff readably.
const JsonEncoder _encoder = JsonEncoder.withIndent('  ');

/// Writes [json] to [path] atomically, creating parent directories.
///
/// The temporary name carries the pid so two processes (which the project
/// lock should prevent anyway) never share a temp file.
Future<void> writeJsonAtomic(String path, Map<String, Object?> json) async {
  final target = File(path);
  await target.parent.create(recursive: true);
  final temp = File('$path.tmp-$pid');
  await temp.writeAsString('${_encoder.convert(json)}\n', flush: true);
  try {
    // Dart's rename replaces an existing target on every platform
    // (MoveFileEx with replace on Windows), which is what makes it atomic.
    await temp.rename(path);
  } on FileSystemException {
    // Leave no stray temp file behind when the rename fails (e.g. target
    // locked by a virus scanner on Windows); the caller sees the error.
    if (await temp.exists()) await temp.delete();
    rethrow;
  }
}

/// Reads and decodes [path], or returns null when the file does not exist.
///
/// Every contract file is optional (plan 4.5), so absence is a normal
/// result, not an error. Malformed JSON throws [FormatException] so the
/// caller can report the file as corrupt and name the command to rebuild.
Future<Object?> readJsonOrNull(String path) async {
  final file = File(path);
  if (!await file.exists()) return null;
  return jsonDecode(await file.readAsString());
}

/// Encodes [json] the same way files are written, for `--format json`
/// output on stdout so printed and stored forms are byte-identical.
String encodeContractJson(Map<String, Object?> json) => _encoder.convert(json);
