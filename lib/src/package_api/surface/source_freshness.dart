/// Whether a cached surface is older than the package sources it came from.
///
/// Bug fixed: surfaces are cached by `name@version`, and a published
/// release never changes, so for hosted packages the version is a complete
/// cache key. Path and git packages change without a version change, and
/// SDK packages always lock as 0.0.0 (flutter is always `flutter@0.0.0`),
/// so after a local edit or a Flutter upgrade the old surface was reused
/// and `status` called it ready. For those packages the cache entry is now
/// also compared with the modification times of the package's sources.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// True when `pubspec.yaml` or any file under `lib/` of [packageRoot] was
/// modified after the file at [surfacePath] was written.
///
/// Errors count as "newer" (re-extract) except a missing surface file,
/// which callers treat as a cache miss anyway. Stops at the first newer
/// file, so an unchanged package costs one directory walk.
Future<bool> sourcesNewerThan(String surfacePath, String packageRoot) async {
  final DateTime written;
  try {
    written = await File(surfacePath).lastModified();
  } on FileSystemException {
    return false;
  }
  try {
    final pubspec = File(p.join(packageRoot, 'pubspec.yaml'));
    if (await pubspec.exists() &&
        (await pubspec.lastModified()).isAfter(written)) {
      return true;
    }
    final lib = Directory(p.join(packageRoot, 'lib'));
    if (!await lib.exists()) return false;
    // Links are not followed: the surface extractor does not follow them
    // either, and a link cycle must not hang the check.
    await for (final entity in lib.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      if ((await entity.lastModified()).isAfter(written)) return true;
    }
    return false;
  } on FileSystemException {
    // Sources unreadable right now: re-extracting is the safe answer,
    // because reusing a surface that may be outdated is the bug above.
    return true;
  }
}

/// Lock sources whose content can change while the version stays the
/// same. Only `hosted` releases are immutable.
bool isMutableSource(String source) => source != 'hosted';
