/// The `diff` command end to end, with stand-in surfaces and a path
/// dependency so no network or extractor is involved.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/package_api/cli/invocation.dart';
import 'package:saropa_lints/src/package_api/contract/contract.dart';
import 'package:saropa_lints/src/package_api/diff/diff_command.dart';
import 'package:saropa_lints/src/package_api/diff/package_archive_fetcher.dart';
import 'package:saropa_lints/src/package_api/io/package_api_paths.dart';
import 'package:saropa_lints/src/package_api/io/progress_reporter.dart';
import 'package:test/test.dart';

import 'surface_builders.dart';

/// Surfaces served from memory.
class _Surfaces implements DiffSurfaces {
  _Surfaces(this.byVersion);

  final Map<String, SurfaceFile> byVersion;

  @override
  Future<SurfaceFile?> read(String package, String version) async =>
      byVersion[version];

  @override
  Future<SurfaceFile> obtain(
    String package,
    String version, {
    required String packageRoot,
    required bool installed,
  }) async => byVersion[version]!;
}

/// A release list without a host.
class _Fetcher extends PackageArchiveFetcher {
  _Fetcher({required super.cacheDir});

  @override
  Future<List<String>> listStableVersions(String package) async => [
    '1.0.0',
    '1.1.0',
    '1.2.0',
  ];

  @override
  Future<String?> sourceDir(
    String package,
    String version, {
    ProgressReporter progress = const SilentProgress(),
  }) async => null;
}

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('package_api_diff_');
  });
  tearDown(() => temp.delete(recursive: true));

  Future<(int, String, String)> run({
    Map<String, List<String>> options = const {},
  }) async {
    final outFile = File(p.join(temp.path, 'out.txt'));
    final errFile = File(p.join(temp.path, 'err.txt'));
    final out = outFile.openWrite();
    final err = errFile.openWrite();
    final api = [decl('A')];
    final code = await runDiff(
      PackageApiInvocation(
        command: 'diff',
        positionals: ['pkg'],
        options: options,
        flags: {},
        format: OutputFormat.json,
        paths: PackageApiPaths(temp.path),
        generator: testGenerator,
        progress: const SilentProgress(),
        out: out,
        err: err,
      ),
      surfaces: _Surfaces({
        '1.0.0': surface('1.0.0', []),
        '1.1.0': surface('1.1.0', api),
        '1.2.0': surface('1.2.0', api),
      }),
      fetcherFor: (_) => _Fetcher(cacheDir: p.join(temp.path, 'cache')),
    );
    await out.close();
    await err.close();
    return (code, await outFile.readAsString(), await errFile.readAsString());
  }

  test('writes the diff and registers it in index.json', () async {
    final (code, out, _) = await run(
      options: {
        'from': ['1.0.0'],
      },
    );
    expect(code, 0);
    final file = DiffFile.fromJson(jsonDecode(out));
    expect((file.from, file.to, file.walked), ('1.0.0', '1.2.0', true));
    expect(file.releases, ['1.0.0', '1.1.0', '1.2.0']);
    expect(file.changes.single.since!.version, '1.1.0');
    expect(file.generator.extractionVersion, 1);
    final paths = PackageApiPaths(temp.path);
    expect(File(paths.diff('pkg', '1.0.0', '1.2.0')).existsSync(), isTrue);
    final index = IndexFile.fromJson(
      jsonDecode(File(paths.index).readAsStringSync()),
    );
    expect(index.files.single.path, 'diff/pkg@1.0.0..1.2.0.json');
  });

  test('without --from and no lock entry it fails with a reason', () async {
    final (code, _, err) = await run();
    expect(code, 2);
    expect(err, contains('--from'));
  });

  test('a reversed range fails', () async {
    final (code, _, _) = await run(
      options: {
        'from': ['1.2.0'],
        'to': ['1.0.0'],
      },
    );
    expect(code, 2);
  });
}
