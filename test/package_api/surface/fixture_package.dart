/// Builds small throwaway Dart packages on disk for surface tests.
///
/// Fixtures are written to a temp directory at test time instead of
/// being checked in, because a checked-in fixture under `test/` would be
/// analyzed as part of this repository and its `package:` imports of a
/// package that does not exist would fail `dart analyze`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// Writes [files] (package-relative path to content) under a new temp
/// directory with a `pubspec.yaml` for [name]; returns the package root.
Directory writeFixturePackage(String name, Map<String, String> files) {
  final root = Directory.systemTemp.createTempSync('surface_fixture_');
  File(
    p.join(root.path, 'pubspec.yaml'),
  ).writeAsStringSync('name: $name\nversion: 1.0.0\n');
  for (final entry in files.entries) {
    final file = File(p.joinAll([root.path, ...entry.key.split('/')]));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(entry.value);
  }
  return root;
}
