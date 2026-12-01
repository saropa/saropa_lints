/// Safe extraction of a downloaded `.tar.gz` pub archive.
///
/// The archive is untrusted: sizes are bounded, paths are validated, links
/// are never created, and only the files the diff reads are written.
/// Nothing is executed.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'tar_reader.dart';

/// Largest uncompressed archive accepted, a guard against gzip bombs.
const int maxUnpackedBytes = 256 * 1024 * 1024;

/// Root files worth keeping besides `lib/`.
const Set<String> _rootFiles = {
  'pubspec.yaml',
  'changelog.md',
  'changelog',
  'changelog.txt',
};

/// Decompresses [compressed], failing as soon as [limit] is passed rather
/// than after the whole stream has been inflated.
Uint8List gunzipBounded(List<int> compressed, {int limit = maxUnpackedBytes}) {
  final sink = _BoundedSink(limit);
  final input = gzip.decoder.startChunkedConversion(sink);
  // Small slices bound how much one decoder step can emit.
  const step = 64 * 1024;
  for (var at = 0; at < compressed.length; at += step) {
    input.add(compressed.sublist(at, min(at + step, compressed.length)));
  }
  input.close();
  return sink.bytes.takeBytes();
}

/// Collects decompressed bytes up to a limit.
class _BoundedSink implements Sink<List<int>> {
  _BoundedSink(this.limit);

  final int limit;
  final BytesBuilder bytes = BytesBuilder();

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > limit) {
      throw const UnsafeArchiveException('archive unpacks too large');
    }
    bytes.add(data);
  }

  @override
  void close() {}
}

/// Extracts [compressed] into [destination], which must not hold anything
/// yet. Throws [UnsafeArchiveException] and leaves the partial directory for
/// the caller to delete.
Future<void> extractPackageArchive(
  List<int> compressed,
  String destination,
) async {
  final root = p.normalize(p.absolute(destination));
  final Uint8List tar;
  try {
    tar = gunzipBounded(compressed);
  } on FormatException {
    throw const UnsafeArchiveException('not a gzip stream');
  }
  // Lower-cased paths already written. On a case-insensitive file system
  // (Windows, default macOS) lib/Foo.dart and lib/foo.dart are one file,
  // so a second entry used to overwrite the first silently and the surface
  // was built from whichever came last. Such an archive is refused.
  final written = <String>{};
  for (final entry in readTar(tar)) {
    // Only what parsing needs is written, shrinking what hostile content
    // can place on disk.
    if (!entry.path.startsWith('lib/') &&
        !_rootFiles.contains(entry.path.toLowerCase())) {
      continue;
    }
    // Linux file systems are case-sensitive, so there only an exact
    // duplicate collides.
    final key = Platform.isLinux ? entry.path : entry.path.toLowerCase();
    if (!written.add(key)) {
      throw UnsafeArchiveException(
        'entries differ only in case: ${entry.path}',
      );
    }
    final target = p.normalize(p.join(root, entry.path));
    // Second line of defense after path validation.
    if (!p.isWithin(root, target)) {
      throw UnsafeArchiveException('entry escapes: ${entry.path}');
    }
    final file = File(target);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(entry.bytes);
  }
}

/// Reads the changelog of the package at [packageDir], or null.
Future<String?> readChangelogFile(String packageDir) async {
  for (final name in const [
    'CHANGELOG.md',
    'changelog.md',
    'CHANGELOG',
    'CHANGELOG.txt',
  ]) {
    final file = File(p.join(packageDir, name));
    // A huge file is not a changelog worth loading into memory.
    if (await file.exists() && await file.length() <= 5 * 1024 * 1024) {
      return utf8.decode(await file.readAsBytes(), allowMalformed: true);
    }
  }
  return null;
}
