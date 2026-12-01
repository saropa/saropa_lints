/// Pub cache lookup, download from a local stand-in host, and rejection of
/// hostile archives. No network beyond the loopback interface.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/package_api/diff/archive_extraction.dart';
import 'package:saropa_lints/src/package_api/diff/package_archive_fetcher.dart';
import 'package:saropa_lints/src/package_api/diff/tar_reader.dart';
import 'package:saropa_lints/src/package_api/usage/sha256.dart';
import 'package:test/test.dart';

import 'tar_builder.dart';

void main() {
  late Directory temp;
  late HttpServer server;
  late Map<String, Uint8List> archives;

  /// archive_sha256 per version, published in the listing when set.
  late Map<String, String> digests;

  /// A valid package archive.
  Uint8List good() => tarGz([
    tarFile('pubspec.yaml', 'name: pkg'),
    tarFile('lib/pkg.dart', 'class A {}'),
    tarFile('CHANGELOG.md', '## 1.1.0\n* Adds A.'),
    tarFile('bin/tool.dart', 'void main() {}'),
    (name: 'lib/link', content: '', type: '2'),
  ]);

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('package_api_fetch_');
    archives = {};
    digests = {};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      final response = request.response;
      final base = 'http://127.0.0.1:${server.port}';
      Map<String, Object> release(String v, {bool retracted = false}) => {
        'version': v,
        'archive_url': '$base/archives/$v.tar.gz',
        'retracted': retracted,
        'archive_sha256': ?digests[v],
      };
      if (path == '/api/packages/pkg') {
        response.write(
          jsonEncode({
            'versions': [
              release('1.10.0'),
              release('1.2.0'),
              release('2.0.0-dev.1'),
              release('1.3.0', retracted: true),
            ],
          }),
        );
      } else if (archives[path] case final bytes?) {
        response.add(bytes);
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await temp.delete(recursive: true);
  });

  PackageArchiveFetcher fetcher() => PackageArchiveFetcher(
    cacheDir: p.join(temp.path, 'archives'),
    pubCacheDir: p.join(temp.path, 'pub'),
    hostedUrl: 'http://127.0.0.1:${server.port}',
  );

  test('lists stable, non-retracted versions in semantic order', () async {
    expect(await fetcher().listStableVersions('pkg'), ['1.2.0', '1.10.0']);
  });

  test('an unknown package throws', () async {
    await expectLater(
      fetcher().listStableVersions('other'),
      throwsA(isA<HttpException>()),
    );
  });

  test('downloads, extracts only what is parsed, then reuses it', () async {
    archives['/archives/1.2.0.tar.gz'] = good();
    final dir = (await fetcher().sourceDir('pkg', '1.2.0'))!;
    expect(File(p.join(dir, 'lib', 'pkg.dart')).existsSync(), isTrue);
    expect(Directory(p.join(dir, 'bin')).existsSync(), isFalse);
    expect(File(p.join(dir, 'lib', 'link')).existsSync(), isFalse);
    expect(await fetcher().changelog('pkg', '1.2.0'), contains('Adds A.'));
    // A second lookup needs no host.
    archives.clear();
    expect(await fetcher().sourceDir('pkg', '1.2.0'), dir);
  });

  test('prefers the pub cache', () async {
    final cached = p.join(
      temp.path,
      'pub',
      'hosted',
      '127.0.0.1%58${server.port}',
      'pkg-1.2.0',
    );
    await Directory(p.join(cached, 'lib')).create(recursive: true);
    await File(p.join(cached, 'pubspec.yaml')).writeAsString('name: pkg');
    expect(await fetcher().sourceDir('pkg', '1.2.0'), cached);
  });

  test('a missing archive or version yields null', () async {
    expect(await fetcher().sourceDir('pkg', '1.2.0'), isNull);
    expect(await fetcher().sourceDir('pkg', '9.9.9'), isNull);
  });

  test('a hostile archive is rejected and leaves nothing behind', () async {
    archives['/archives/1.2.0.tar.gz'] = tarGz([
      tarFile('pubspec.yaml', 'name: pkg'),
      tarFile('lib/../../../escape.txt', 'x'),
    ]);
    expect(await fetcher().sourceDir('pkg', '1.2.0'), isNull);
    expect(File(p.join(temp.path, 'escape.txt')).existsSync(), isFalse);
    expect(Directory(p.join(temp.path, 'archives')).listSync(), isEmpty);
  });

  test(
    'an archive whose SHA-256 differs from the listing is refused',
    () async {
      archives['/archives/1.2.0.tar.gz'] = good();
      digests['1.2.0'] = '0' * 64;
      expect(await fetcher().sourceDir('pkg', '1.2.0'), isNull);
      // Refused before extraction, so not even the cache directory exists.
      expect(Directory(p.join(temp.path, 'archives')).existsSync(), isFalse);
    },
  );

  test('an archive matching the listed SHA-256 is accepted', () async {
    final bytes = good();
    archives['/archives/1.2.0.tar.gz'] = bytes;
    // Upper case on purpose: hosts may print either case.
    digests['1.2.0'] = sha256Hex(bytes).toUpperCase();
    expect(await fetcher().sourceDir('pkg', '1.2.0'), isNotNull);
  });

  test('a contiguous-file entry (type 7) is extracted', () async {
    archives['/archives/1.2.0.tar.gz'] = tarGz([
      tarFile('pubspec.yaml', 'name: pkg'),
      (name: 'lib/seven.dart', content: 'class S {}', type: '7'),
    ]);
    final dir = (await fetcher().sourceDir('pkg', '1.2.0'))!;
    expect(File(p.join(dir, 'lib', 'seven.dart')).existsSync(), isTrue);
  });

  test(
    'a duplicate entry is refused instead of silently overwriting',
    () async {
      archives['/archives/1.2.0.tar.gz'] = tarGz([
        tarFile('pubspec.yaml', 'name: pkg'),
        tarFile('lib/a.dart', 'class A {}'),
        // Case-only difference collides on Windows and macOS; on Linux the
        // exact duplicate below still collides.
        if (!Platform.isLinux) tarFile('lib/A.dart', 'class B {}'),
        if (Platform.isLinux) tarFile('lib/a.dart', 'class B {}'),
      ]);
      expect(await fetcher().sourceDir('pkg', '1.2.0'), isNull);
    },
  );

  test('names that could escape the cache are refused', () async {
    await expectLater(
      fetcher().sourceDir('../pkg', '1.0.0'),
      throwsArgumentError,
    );
    await expectLater(
      fetcher().sourceDir('pkg', '../1.0.0'),
      throwsFormatException,
    );
  });

  test('unsafe entry paths are refused', () {
    for (final path in [
      '/etc/x',
      'a/../b',
      r'a\b',
      'C:/x',
      'a/.. /b',
      'lib/nul.dart',
      'lib/CONIN\$.dart',
      'lib/conout\$',
      'lib/com¹.dart',
      'lib/LPT³.txt',
    ]) {
      expect(
        () => safeEntryPath(path),
        throwsA(isA<UnsafeArchiveException>()),
        reason: path,
      );
    }
    expect(safeEntryPath('./lib/a.dart'), 'lib/a.dart');
  });

  test('decompression stops at the limit', () {
    final bomb = gzip.encode(Uint8List(1024 * 1024));
    expect(
      () => gunzipBounded(bomb, limit: 1024),
      throwsA(isA<UnsafeArchiveException>()),
    );
  });
}
