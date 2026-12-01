/// Where every package API contract file lives (plan 4.3).
///
/// All components resolve paths through this class so the layout under
/// `.saropa/package_api/` is defined once, and the status checker and the
/// extension agree with the writers.
library;

import 'package:path/path.dart' as p;

/// Directory, relative to the project root, holding every contract file.
const String packageApiDirName = '.saropa/package_api';

/// Absolute paths of contract files for one project root.
class PackageApiPaths {
  /// Creates paths for the project at [projectRoot] (absolute or relative;
  /// normalized here so callers need not).
  PackageApiPaths(String projectRoot)
    : projectRoot = p.normalize(p.absolute(projectRoot));

  /// Absolute, normalized project root.
  final String projectRoot;

  /// `.saropa/package_api/` under the root.
  String get dir => p.join(projectRoot, '.saropa', 'package_api');

  /// `index.json`.
  String get index => p.join(dir, 'index.json');

  /// `usage.json`.
  String get usage => p.join(dir, 'usage.json');

  /// `review.json`.
  String get review => p.join(dir, 'review.json');

  /// Project lock held for the whole of a writing command; another
  /// `package-api` run that finds it exits 75.
  String get lock => p.join(dir, '.lock');

  /// Download and extraction cache for pub.dev archives of non-installed
  /// versions; each archive gets its own empty directory beneath it.
  String get archiveCache => p.join(dir, 'cache', 'archives');

  /// `surface/<package>@<version>.json`.
  String surface(String package, String version) =>
      p.join(dir, 'surface', surfaceFileName(package, version));

  /// Surface of a version that is not installed (an intermediate release
  /// read by the `since` walk, or a diff target). Kept out of `surface/`
  /// because plan 4.3 reserves that directory for installed versions of
  /// direct dependencies, which consumers enumerate.
  String cachedSurface(String package, String version) =>
      p.join(dir, 'cache', 'surfaces', surfaceFileName(package, version));

  /// `diff/<package>@<from>..<to>.json`.
  String diff(String package, String from, String to) =>
      p.join(dir, 'diff', diffFileName(package, from, to));

  /// Converts an absolute path to project-relative with forward slashes,
  /// the only path form written into contract files (plan 4.4).
  String relative(String absolutePath) =>
      p.relative(absolutePath, from: projectRoot).replaceAll(r'\', '/');

  /// Converts an absolute contract path to the form `index.json` lists:
  /// relative to [dir], forward slashes.
  String relativeToDir(String absolutePath) =>
      p.relative(absolutePath, from: dir).replaceAll(r'\', '/');
}

/// File name of a surface file, shared with readers that only have names.
String surfaceFileName(String package, String version) =>
    '$package@$version.json';

/// File name of a diff file.
String diffFileName(String package, String from, String to) =>
    '$package@$from..$to.json';
