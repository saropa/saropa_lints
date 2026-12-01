/// Installed dependency facts every component needs: version and kind from
/// `pubspec.lock`, source directory from `.dart_tool/package_config.json`
/// (plan 3.1: the installed version comes from the package config).
///
/// Shared so the extractor, differ and counter agree on what "installed"
/// and "direct" mean instead of each parsing the lockfile its own way.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../contract/wire_enums.dart';

/// One locked package.
class InstalledPackage {
  /// Creates an installed package record.
  const InstalledPackage({
    required this.name,
    required this.version,
    required this.dependency,
    required this.source,
    this.rootDir,
  });

  /// Package name.
  final String name;

  /// Locked version.
  final String version;

  /// Direct, dev, overridden or transitive.
  final DependencyKind dependency;

  /// Lock `source` (`hosted`, `path`, `git`, `sdk`). Only `hosted`
  /// packages have pub.dev archives for other versions.
  final String source;

  /// Absolute package root (the directory holding `lib/`), or null when
  /// `package_config.json` is missing or lacks the package (not fetched).
  final String? rootDir;

  /// Direct dependencies only are counted in version 1.0.0 (decision 6);
  /// dev dependencies are direct too, since tests import them.
  bool get isDirect =>
      dependency == DependencyKind.direct ||
      dependency == DependencyKind.dev ||
      dependency == DependencyKind.overridden;
}

/// Reads the project's locked packages, keyed by name.
///
/// Returns an empty map when `pubspec.lock` is absent (dependencies never
/// resolved); callers report that as "run `dart pub get`", not as zero use.
Future<Map<String, InstalledPackage>> readInstalledPackages(
  String projectRoot,
) async {
  final lockFile = File(p.join(projectRoot, 'pubspec.lock'));
  if (!await lockFile.exists()) return const {};
  final roots = await _readPackageRoots(projectRoot);
  final lock = loadYaml(await lockFile.readAsString());
  final packages = lock is YamlMap ? lock['packages'] : null;
  if (packages is! YamlMap) return const {};
  final out = <String, InstalledPackage>{};
  for (final entry in packages.entries) {
    final name = entry.key.toString();
    final info = entry.value;
    // A malformed entry is skipped rather than failing every package.
    if (info is! YamlMap) continue;
    out[name] = InstalledPackage(
      name: name,
      version: info['version']?.toString() ?? '',
      dependency: DependencyKind.fromLock(info['dependency']?.toString()),
      source: info['source']?.toString() ?? '',
      rootDir: roots[name],
    );
  }
  return out;
}

/// Maps package name to absolute root from `package_config.json`.
///
/// `rootUri` is either an absolute `file:` URI or relative to the
/// `.dart_tool/` directory that holds the config; both are handled.
Future<Map<String, String>> _readPackageRoots(String projectRoot) async {
  final configDir = p.join(projectRoot, '.dart_tool');
  final file = File(p.join(configDir, 'package_config.json'));
  if (!await file.exists()) return const {};
  final Object? decoded;
  try {
    decoded = jsonDecode(await file.readAsString());
  } on FormatException {
    // A corrupt config is treated as missing; readers then say "not fetched".
    return const {};
  }
  final list = decoded is Map ? decoded['packages'] : null;
  if (list is! List) return const {};
  final base = Uri.directory(p.absolute(configDir));
  final out = <String, String>{};
  for (final entry in list) {
    if (entry is! Map) continue;
    final name = entry['name'];
    final rootUri = entry['rootUri'];
    if (name is! String || rootUri is! String) continue;
    // Resolving against the config directory handles both relative and
    // absolute `file:` URIs; non-file schemes are not local and skipped.
    final resolved = base.resolve(rootUri);
    if (resolved.scheme != 'file') continue;
    out[name] = p.normalize(resolved.toFilePath());
  }
  return out;
}
