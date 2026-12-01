/// Component (b): `package-api diff <package> [--from V] [--to V]
/// [--no-walk]`.
///
/// Defaults: `from` is the installed version, `to` the latest stable
/// release (plan 4.7 defaults). Writes `diff/<package>@<from>..<to>.json`
/// and registers it in `index.json`.
library;

import 'package:pub_semver/pub_semver.dart';

import '../cli/exit_codes.dart';
import '../cli/invocation.dart';
import '../contract/diff_file.dart';
import '../contract/surface_file.dart';
import '../io/installed_packages.dart';
import '../io/json_file_io.dart';
import '../surface/source_freshness.dart';
import '../surface/surface_store.dart';
import 'api_differ.dart';
import 'archive_extraction.dart';
import 'changelog_attacher.dart';
import 'diff_index.dart';
import 'package_archive_fetcher.dart';
import 'package_origin.dart';
import 'since_walker.dart';

/// Handles `diff`. Pre-validated: positional 0 is the package; options
/// `from`, `to`; flag `no-walk`. Runs under the project lock.
Future<int> runDiffCommand(PackageApiInvocation inv) => runDiff(inv);

/// Surfaces of a version, from the cache or from a source directory. An
/// interface seam so the command can be tested without the extractor.
abstract interface class DiffSurfaces {
  /// The cached surface, or null.
  Future<SurfaceFile?> read(String package, String version);

  /// The surface, extracted from [packageRoot] when not cached.
  Future<SurfaceFile> obtain(
    String package,
    String version, {
    required String packageRoot,
    required bool installed,
  });
}

/// The production implementation, over component (a)'s store.
///
/// Holds the package's origin so the installed version of a path, git or
/// SDK package is re-extracted when its sources changed under the same
/// version (only the installed version of such a package is reachable:
/// it has no host to fetch others from).
class _StoreSurfaces implements DiffSurfaces {
  _StoreSurfaces(PackageApiInvocation inv, this._origin)
    : _store = SurfaceStore(inv.paths, generator: inv.generator),
      _inv = inv;

  final SurfaceStore _store;
  final PackageApiInvocation _inv;
  final PackageOrigin _origin;

  /// Source root to check for changes, or null when [version] is an
  /// immutable hosted release (or not the installed one).
  String? _mutableRoot(String version) {
    final installed = _origin.installed;
    if (installed == null || installed.version != version) return null;
    return isMutableSource(installed.source) ? installed.rootDir : null;
  }

  @override
  Future<SurfaceFile?> read(String package, String version) =>
      _store.read(package, version, mutableRoot: _mutableRoot(version));

  @override
  Future<SurfaceFile> obtain(
    String package,
    String version, {
    required String packageRoot,
    required bool installed,
  }) => _store.obtain(
    package,
    version,
    packageRoot: packageRoot,
    installed: installed,
    mutable: _mutableRoot(version) != null,
    progress: _inv.progress,
  );
}

/// Where one run gets versions and sources from.
class _Sources {
  _Sources(this.inv, this.package, this.origin, this.surfaces, this.fetcher);

  final PackageApiInvocation inv;
  final String package;
  final PackageOrigin origin;
  final DiffSurfaces surfaces;

  /// Null for path, git and SDK packages: asking a package host for them
  /// could return an unrelated package of the same name.
  final PackageArchiveFetcher? fetcher;

  InstalledPackage? get installed => origin.installed;

  /// Source directory of [version], or null.
  Future<String?> directory(String version) async {
    if (version == installed?.version && installed?.rootDir != null) {
      return installed!.rootDir;
    }
    return fetcher?.sourceDir(package, version, progress: inv.progress);
  }

  /// Surface of [version], or null when it cannot be obtained.
  Future<SurfaceFile?> surface(String version) async {
    final isInstalled = version == installed?.version;
    // The installed version of a direct dependency belongs in `surface/`,
    // so it goes through `obtain` even when a cached copy exists.
    final listed = isInstalled && (installed?.isDirect ?? false);
    try {
      if (!listed) {
        final cached = await surfaces.read(package, version);
        if (cached != null) return cached;
      }
      final root = await directory(version);
      if (root == null) return null;
      return await surfaces.obtain(
        package,
        version,
        packageRoot: root,
        installed: listed,
      );
    } on Exception catch (error) {
      // One unreadable release only makes `since` inexact.
      inv.progress.warning('$package $version: $error');
      return null;
    }
  }
}

/// The command body, with its collaborators injectable for tests.
Future<int> runDiff(
  PackageApiInvocation inv, {
  DiffSurfaces? surfaces,
  PackageArchiveFetcher Function(String hostedUrl)? fetcherFor,
}) async {
  final package = inv.positional(0);
  if (!RegExp(r'^[A-Za-z_]\w*$').hasMatch(package)) {
    return _fail(inv, '"$package" is not a package name');
  }
  final origin = await readPackageOrigin(inv.paths.projectRoot, package);
  final hosted = origin.hostedUrl;
  final sources = _Sources(
    inv,
    package,
    origin,
    surfaces ?? _StoreSurfaces(inv, origin),
    hosted == null
        ? null
        : fetcherFor?.call(hosted) ??
              PackageArchiveFetcher(
                cacheDir: inv.paths.archiveCache,
                hostedUrl: hosted,
              ),
  );
  final from = inv.option('from') ?? origin.installed?.version;
  // Checked before anything touches the network: no listing can supply it.
  if (from == null) {
    return _fail(inv, '$package is not in pubspec.lock; pass --from');
  }
  // The release list is only needed to walk or to find the latest version.
  final published = inv.flag('no-walk') && inv.option('to') != null
      ? null
      : await _published(sources);
  final to = inv.option('to') ?? published?.lastOrNull;
  if (to == null) {
    return _fail(inv, 'latest version of $package unknown; pass --to');
  }
  final Version low;
  final Version high;
  try {
    low = Version.parse(from);
    high = Version.parse(to);
  } on FormatException catch (error) {
    return _fail(inv, error.message);
  }
  if (low > high) return _fail(inv, '--from $from is newer than --to $to');
  return _produce(sources, (from: from, to: to), published);
}

/// The published releases, or null when they cannot be listed.
Future<List<String>?> _published(_Sources sources) async {
  try {
    return await sources.fetcher?.listStableVersions(sources.package);
  } on Exception catch (error) {
    sources.inv.progress.warning('cannot list releases: $error');
    return null;
  }
}

/// The stable releases from `from` to `to`, endpoints always included.
List<String> releasesBetween(List<String> published, String from, String to) {
  final low = Version.parse(from);
  final high = Version.parse(to);
  final between = published
      .map(Version.parse)
      .where((v) => v > low && v < high);
  return [
    from,
    for (final v in between.toList()..sort()) v.toString(),
    // Equal endpoints must not be listed twice.
    if (low != high) to,
  ];
}

/// Builds, writes and prints the diff.
Future<int> _produce(
  _Sources sources,
  ({String from, String to}) range,
  List<String>? published,
) async {
  final inv = sources.inv;
  final older = await sources.surface(range.from);
  final newer = await sources.surface(range.to);
  if (older == null || newer == null) {
    final missing = older == null ? range.from : range.to;
    return _fail(inv, 'cannot obtain ${sources.package} $missing');
  }
  // Without a release list, adjacency is unknown, so `since` cannot be
  // claimed exact even though walking was asked for.
  final walked = !inv.flag('no-walk') && published != null;
  final walk = await const SinceWalker().annotate(
    changes: const ApiDiffer().compare(older, newer),
    releases: releasesBetween(published ?? const [], range.from, range.to),
    walk: walked,
    progress: inv.progress,
    load: (v) async => v == range.from
        ? older
        : v == range.to
        ? newer
        : await sources.surface(v),
  );
  final directory = await sources.directory(range.to);
  final changelog = directory == null
      ? null
      : await readChangelogFile(directory);
  final attached = const ChangelogAttacher().attach(
    changes: walk.changes,
    changelogText: changelog,
    from: range.from,
    to: range.to,
  );
  final file = DiffFile(
    generator: inv.generator.withExtraction(diffExtractionVersion),
    generatedAt: DateTime.now().toUtc(),
    package: sources.package,
    from: range.from,
    to: range.to,
    walked: walked,
    releases: walk.releasesRead,
    changelogFound: changelog != null && changelog.trim().isNotEmpty,
    changes: attached.changes,
    unmatchedChangelog: attached.unmatched,
  );
  await _write(inv, file);
  return packageApiExitOk;
}

/// Writes the file, registers it and prints the result.
Future<void> _write(PackageApiInvocation inv, DiffFile file) async {
  final path = inv.paths.diff(file.package, file.from, file.to);
  await writeJsonAtomic(path, file.toJson());
  await registerDiff(inv, file, path);
  if (inv.format == OutputFormat.json) {
    inv.out.writeln(encodeContractJson(file.toJson()));
    return;
  }
  final breaking = file.changes.where((c) => c.breaking).length;
  inv.out.writeln(
    '${file.package} ${file.from} -> ${file.to}: '
    '${file.changes.length} changes ($breaking breaking), '
    '${file.unmatchedChangelog.length} other changelog entries',
  );
  inv.out.writeln('Wrote ${inv.paths.relative(path)}');
}

/// Reports a failure the way every command does.
int _fail(PackageApiInvocation inv, String message) {
  inv.err.writeln('package-api diff: $message');
  return packageApiExitError;
}
