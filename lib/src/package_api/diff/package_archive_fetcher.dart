/// Component (b): obtaining the source of a package version that is not the
/// installed one (plan 3.1), and listing published releases for the
/// `since` walk (plan 3.2).
///
/// Rules: pub cache first; otherwise download the archive into its own new,
/// empty directory under `PackageApiPaths.archiveCache`; the code is parsed,
/// never run; only published stable releases count. Transport is HTTPS, and
/// the archive's SHA-256 is checked against the host's `archive_sha256`
/// when the listing provides one (pub.dev does). The digest uses the
/// hand-written `usage/sha256.dart`, so no new dependency is needed; the
/// earlier claim that checking it required one was wrong.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';

import '../io/progress_reporter.dart';
import '../usage/sha256.dart';
import 'archive_extraction.dart';
import 'tar_reader.dart';

/// Largest compressed download accepted (pub.dev's own upload limit).
const int _maxDownloadBytes = 100 * 1024 * 1024;

/// How long a silent connection is waited on.
const Duration _networkTimeout = Duration(seconds: 60);

/// A published release as listed by the package host.
/// [sha256] is the host's lowercase hex digest of the archive, or null
/// when the host does not publish one.
typedef _Release = ({
  Version version,
  Uri? archive,
  String? sha256,
  bool retracted,
});

/// Fetches package sources and release lists.
class PackageArchiveFetcher {
  /// Creates a fetcher.
  ///
  /// [cacheDir] is where archives are extracted (one empty directory per
  /// `package@version`). [pubCacheDir] overrides the pub cache location
  /// (default: `PUB_CACHE`, else the platform default). [hostedUrl]
  /// overrides `https://pub.dev` (tests point it at a local server).
  PackageArchiveFetcher({
    required this.cacheDir,
    this.pubCacheDir,
    this.hostedUrl = 'https://pub.dev',
  });

  /// Archive extraction cache directory.
  final String cacheDir;

  /// Pub cache override, or null for the default.
  final String? pubCacheDir;

  /// Package host base URL.
  final String hostedUrl;

  /// One listing per package per run: the walk asks for many versions.
  final Map<String, List<_Release>> _listings = {};

  /// Published stable (non-prerelease, non-retracted) versions of
  /// [package], ascending by semantic version. Throws on network failure so
  /// the caller can fall back to an inexact `since`.
  Future<List<String>> listStableVersions(String package) async {
    final releases = await _listing(package);
    final stable = [
      for (final r in releases)
        if (!r.retracted && !r.version.isPreRelease) r.version,
    ]..sort();
    return [for (final v in stable) v.toString()];
  }

  /// Absolute directory holding [package]@[version]'s `pubspec.yaml` and
  /// `lib/`, or null when it cannot be obtained (offline, not published).
  Future<String?> sourceDir(
    String package,
    String version, {
    ProgressReporter progress = const SilentProgress(),
  }) async {
    _checkNames(package, version);
    final pubCache = pubCacheDir ?? _defaultPubCache();
    if (pubCache != null) {
      final installed = p.join(
        pubCache,
        'hosted',
        _hostDirectory(),
        '$package-$version',
      );
      if (await _isPackageDir(installed)) return p.absolute(installed);
    }
    final cached = p.absolute(cacheDir, '$package@$version');
    // The directory only appears by rename after a complete extraction.
    if (await _isPackageDir(cached)) return cached;
    try {
      progress.progress('download', done: 0, detail: '$package $version');
      return await _download(package, version, cached);
    } on Exception catch (error) {
      // Offline, missing and unsafe archives all mean "cannot be obtained";
      // the warning keeps the reason visible.
      progress.warning('$package $version unavailable: $error');
      return null;
    }
  }

  /// Changelog text of [package]@[version] (from its source directory),
  /// or null when the package has none.
  Future<String?> changelog(String package, String version) async {
    final dir = await sourceDir(package, version);
    return dir == null ? null : readChangelogFile(dir);
  }

  /// Downloads and extracts into a fresh staging directory, then renames.
  Future<String?> _download(
    String package,
    String version,
    String target,
  ) async {
    final wanted = Version.parse(version);
    final releases = await _listing(package);
    final release = releases.where((r) => r.version == wanted).firstOrNull;
    final url = release?.archive;
    if (url == null) return null;
    final bytes = await _get(url, _maxDownloadBytes);
    // Downloaded archives are untrusted input: a digest mismatch (corrupt
    // transfer, tampered mirror) refuses the archive before extraction.
    final expected = release?.sha256;
    if (expected != null && sha256Hex(bytes) != expected) {
      throw const UnsafeArchiveException('archive SHA-256 does not match');
    }
    await Directory(cacheDir).create(recursive: true);
    final staging = await Directory(cacheDir).createTemp('.staging-');
    try {
      await extractPackageArchive(bytes, staging.path);
      if (!await _isPackageDir(staging.path)) {
        throw const UnsafeArchiveException('no pubspec.yaml and lib/');
      }
      // A leftover without pubspec.yaml and lib/ is our own stale entry.
      final stale = Directory(target);
      if (await stale.exists()) await stale.delete(recursive: true);
      await staging.rename(target);
      return target;
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  /// Reads and memoizes the host's version listing.
  Future<List<_Release>> _listing(String package) async {
    _checkNames(package, null);
    final known = _listings[package];
    if (known != null) return known;
    final base = hostedUrl.endsWith('/') ? hostedUrl : '$hostedUrl/';
    final url = Uri.parse(base).resolve('api/packages/$package');
    final body = await _get(url, 32 * 1024 * 1024);
    final json = jsonDecode(utf8.decode(body));
    final versions = json is Map ? json['versions'] : null;
    if (versions is! List) {
      throw const FormatException('unexpected package listing');
    }
    return _listings[package] = [
      for (final entry in versions)
        if (entry is Map) ?_release(entry),
    ];
  }

  /// One listing entry; an unparseable version is skipped.
  _Release? _release(Map<Object?, Object?> entry) {
    final Version version;
    try {
      version = Version.parse('${entry['version']}');
    } on FormatException {
      return null;
    }
    final archive = entry['archive_url'];
    final digest = entry['archive_sha256'];
    return (
      version: version,
      archive: archive is String ? Uri.tryParse(archive) : null,
      // Lowercased so a host that prints upper-case hex still matches.
      sha256: digest is String && digest.isNotEmpty
          ? digest.toLowerCase()
          : null,
      retracted: entry['retracted'] == true,
    );
  }

  /// GET with a size cap, following redirects by hand so that a redirect
  /// can never downgrade an HTTPS host to plain HTTP.
  Future<Uint8List> _get(Uri url, int limit) async {
    final client = HttpClient()..connectionTimeout = _networkTimeout;
    try {
      var current = url;
      for (var hop = 0; hop < 5; hop++) {
        _checkScheme(current);
        final request = await client.getUrl(current).timeout(_networkTimeout);
        request.followRedirects = false;
        request.headers.set('accept', 'application/vnd.pub.v2+json');
        final response = await request.close().timeout(_networkTimeout);
        final location = response.headers.value('location');
        if (response.isRedirect && location != null) {
          await response.drain<void>();
          current = current.resolve(location);
          continue;
        }
        if (response.statusCode != 200) {
          throw HttpException('HTTP ${response.statusCode}', uri: current);
        }
        return await _readBody(response, limit);
      }
      throw HttpException('too many redirects', uri: url);
    } finally {
      client.close(force: true);
    }
  }

  /// Collects the response, aborting past [limit].
  Future<Uint8List> _readBody(Stream<List<int>> response, int limit) async {
    final out = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(_networkTimeout)) {
      if (out.length + chunk.length > limit) {
        throw const UnsafeArchiveException('download too large');
      }
      out.add(chunk);
    }
    return out.takeBytes();
  }

  /// HTTPS always; plain HTTP only when the configured host itself is HTTP
  /// (local test servers, self-hosted mirrors).
  void _checkScheme(Uri url) {
    final allowed =
        url.scheme == 'https' ||
        (url.scheme == 'http' && Uri.parse(hostedUrl).scheme == 'http');
    if (!allowed) throw HttpException('refusing ${url.scheme} URL', uri: url);
  }

  /// Both values become path segments and URL parts, so anything that is
  /// not a package name or a version is refused outright.
  void _checkNames(String package, String? version) {
    if (!RegExp(r'^[A-Za-z_]\w*$').hasMatch(package)) {
      throw ArgumentError.value(package, 'package', 'not a package name');
    }
    // Version.parse accepts only digits, letters, '.', '+' and '-'.
    if (version != null) Version.parse(version);
  }

  /// Pub's directory name for a host: `pub.dev`, or host plus `%58port`.
  String _hostDirectory() {
    final uri = Uri.parse(hostedUrl);
    final port = uri.hasPort ? '%58${uri.port}' : '';
    final path = uri.path.replaceAll(RegExp(r'/+$'), '').replaceAll('/', '%47');
    return '${uri.host}$port$path';
  }

  /// `PUB_CACHE`, else the platform default.
  String? _defaultPubCache() {
    final env = Platform.environment;
    final explicit = env['PUB_CACHE'];
    if (explicit != null && explicit.isNotEmpty) return explicit;
    if (Platform.isWindows) {
      final local = env['LOCALAPPDATA'];
      return local == null ? null : p.join(local, 'Pub', 'Cache');
    }
    final home = env['HOME'];
    return home == null ? null : p.join(home, '.pub-cache');
  }

  Future<bool> _isPackageDir(String dir) async =>
      await File(p.join(dir, 'pubspec.yaml')).exists() &&
      await Directory(p.join(dir, 'lib')).exists();
}
