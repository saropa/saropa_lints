/// Component (a): `package-api surface <package> [--version V]`.
///
/// Writes one surface file; `--version` defaults to the installed
/// version, and another version is obtained through
/// `PackageArchiveFetcher.sourceDir` (component b).
library;

import '../cli/exit_codes.dart';
import '../cli/invocation.dart';
import 'package:pub_semver/pub_semver.dart';

import '../diff/package_archive_fetcher.dart';
import '../diff/package_origin.dart';
import '../io/json_file_io.dart';
import 'source_freshness.dart';
import 'surface_store.dart';

/// Handles `surface`. Arguments are pre-validated by the dispatcher:
/// positional 0 is the package; option `version` is optional. Runs under
/// the project lock. Returns a `package_api` exit code.
Future<int> runSurfaceCommand(PackageApiInvocation inv) async {
  final package = inv.positional(0);
  // Validated here, not only inside the fetcher, so a typo gets a one-line
  // message instead of an exception with a stack trace (exit 2 either way).
  if (!RegExp(r'^[A-Za-z_]\w*$').hasMatch(package)) {
    inv.err.writeln('package-api surface: "$package" is not a package name');
    return packageApiExitError;
  }
  final requested = inv.option('version');
  if (requested != null && !_isVersion(requested)) {
    inv.err.writeln('package-api surface: "$requested" is not a version');
    return packageApiExitError;
  }
  // The lock source decides where another version may come from, exactly
  // as in `diff` (bug fixed: surface always asked pub.dev, so for a path,
  // git, SDK or private-host package it fetched an unrelated pub.dev
  // package that merely shared the name).
  final origin = await readPackageOrigin(inv.paths.projectRoot, package);
  final installed = origin.installed;
  final version = requested ?? installed?.version;
  if (version == null || version.isEmpty) {
    // Without --version the installed version is the only source of one.
    inv.err.writeln(
      'package-api surface: "$package" is not in pubspec.lock; run '
      '`dart pub get`, or pass --version to read a published release',
    );
    return packageApiExitError;
  }
  final isInstalledVersion = installed != null && installed.version == version;
  final hosted = origin.hostedUrl;
  if (!isInstalledVersion && hosted == null) {
    // Path, git and SDK packages have no host to list other versions on.
    inv.err.writeln(
      'package-api surface: $package comes from ${installed?.source}, not '
      'a package host; only its installed version (${installed?.version}) '
      'can be read',
    );
    return packageApiExitError;
  }
  final root = isInstalledVersion
      ? installed.rootDir
      : await PackageArchiveFetcher(
          cacheDir: inv.paths.archiveCache,
          hostedUrl: hosted!,
        ).sourceDir(package, version, progress: inv.progress);
  if (root == null) {
    inv.err.writeln(
      isInstalledVersion
          ? 'package-api surface: $package $version is locked but not '
                'fetched; run `dart pub get`'
          : 'package-api surface: could not obtain $package $version '
                '(not published, or offline)',
    );
    return packageApiExitError;
  }
  final store = SurfaceStore(inv.paths, generator: inv.generator);
  final file = await store.obtain(
    package,
    version,
    packageRoot: root,
    // surface/ holds installed versions of direct dependencies only
    // (plan 4.3); anything else goes to the cache.
    installed: isInstalledVersion && installed.isDirect,
    // Path, git and SDK sources change under the same version.
    mutable: isInstalledVersion && isMutableSource(installed.source),
    progress: inv.progress,
  );
  if (inv.format == OutputFormat.json) {
    inv.out.writeln(encodeContractJson(file.toJson()));
    return packageApiExitOk;
  }
  final written = isInstalledVersion && installed.isDirect
      ? inv.paths.surface(package, version)
      : inv.paths.cachedSurface(package, version);
  inv.out.writeln(
    '$package $version: ${file.declarations.length} declarations, '
    '${file.warnings.length} warnings -> ${inv.paths.relative(written)}',
  );
  for (final w in file.warnings) {
    inv.out.writeln('  warning: $w');
  }
  return packageApiExitOk;
}

/// True when [text] is a semantic version (what the fetcher accepts).
bool _isVersion(String text) {
  try {
    Version.parse(text);
    return true;
  } on FormatException {
    return false;
  }
}
