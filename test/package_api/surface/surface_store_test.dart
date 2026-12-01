/// Tests for [SurfaceStore] caching and index registration, and for the
/// `surface` command handler against a fixture project.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/package_api/cli/exit_codes.dart';
import 'package:saropa_lints/src/package_api/cli/invocation.dart';
import 'package:saropa_lints/src/package_api/contract/index_file.dart';
import 'package:saropa_lints/src/package_api/contract/schema.dart';
import 'package:saropa_lints/src/package_api/contract/surface_file.dart';
import 'package:saropa_lints/src/package_api/contract/wire_enums.dart';
import 'package:saropa_lints/src/package_api/io/package_api_paths.dart';
import 'package:saropa_lints/src/package_api/io/progress_reporter.dart';
import 'package:saropa_lints/src/package_api/surface/surface_command.dart';
import 'package:saropa_lints/src/package_api/surface/surface_store.dart';
import 'package:test/test.dart';

import 'fixture_package.dart';

const _gen = Generator(name: 'saropa_lints', version: '0.0.0-test');

/// Records warnings so a test can assert the index writer only warned.
class _Warnings extends SilentProgress {
  _Warnings(this.messages);

  final List<String> messages;

  @override
  void warning(String message) => messages.add(message);
}

/// Collects bytes written to an [IOSink] so output can be asserted.
class _Capture implements StreamConsumer<List<int>> {
  final List<int> bytes = [];

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      stream.forEach(bytes.addAll);

  @override
  Future<void> close() async {}

  String get text => utf8.decode(bytes);
}

void main() {
  late Directory project;
  late Directory package;
  late PackageApiPaths paths;

  setUp(() {
    project = Directory.systemTemp.createTempSync('surface_project_');
    package = writeFixturePackage('fx', {
      'lib/fx.dart': '/// A widget.\nclass Widget {}',
    });
    paths = PackageApiPaths(project.path);
  });

  tearDown(() {
    project.deleteSync(recursive: true);
    if (package.existsSync()) package.deleteSync(recursive: true);
  });

  test('installed: writes surface/ and lists it in index.json', () async {
    final store = SurfaceStore(paths, generator: _gen);
    final file = await store.obtain(
      'fx',
      '1.0.0',
      packageRoot: package.path,
      installed: true,
    );
    expect(File(paths.surface('fx', '1.0.0')).existsSync(), isTrue);
    expect(File(paths.cachedSurface('fx', '1.0.0')).existsSync(), isFalse);
    final index = IndexFile.fromJson(
      jsonDecode(File(paths.index).readAsStringSync()),
    );
    final entry = index.files.single;
    expect(entry.kind, ContractFileKind.surface);
    expect(entry.path, 'surface/fx@1.0.0.json');
    expect(entry.version, '1.0.0');
    expect(entry.generatedAt, file.generatedAt);
    expect(index.generator.extractionVersion, isNull);
  });

  test('a hit is served from disk without re-reading the package', () async {
    final store = SurfaceStore(paths, generator: _gen);
    final first = await store.obtain(
      'fx',
      '1.0.0',
      packageRoot: package.path,
      installed: false,
    );
    package.deleteSync(recursive: true);
    // The package source is gone, so this can only come from the cache.
    final second = await store.obtain(
      'fx',
      '1.0.0',
      packageRoot: package.path,
      installed: false,
    );
    expect(second.generatedAt, first.generatedAt);
    expect((await store.read('fx', '1.0.0'))!.declarations, isNotEmpty);
    // Non-installed surfaces are never listed in the index (plan 4.3).
    expect(File(paths.index).existsSync(), isFalse);
  });

  test('another extraction version or a corrupt file is a miss', () async {
    final store = SurfaceStore(paths, generator: _gen);
    final path = paths.cachedSurface('fx', '1.0.0');
    final stale = SurfaceFile(
      generator: _gen.withExtraction(999),
      package: 'fx',
      version: '1.0.0',
      declarations: const [],
    );
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(stale.toJson()));
    expect(await store.read('fx', '1.0.0'), isNull);
    File(path).writeAsStringSync('{not json');
    expect(await store.read('fx', '1.0.0'), isNull);
    final fresh = await store.obtain(
      'fx',
      '1.0.0',
      packageRoot: package.path,
      installed: false,
    );
    expect(fresh.declarations.map((d) => d.qualifiedName), contains('Widget'));
  });

  test('valid JSON of the wrong shape is a miss, not a failure', () async {
    // Regression: SurfaceFile.fromJson raises ContractFormatException for
    // this, which _readAt did not catch, so the whole run failed.
    final store = SurfaceStore(paths, generator: _gen);
    final path = paths.cachedSurface('fx', '1.0.0');
    // A JSON array where an object is required: asObject throws
    // ContractFormatException (field-level oddities are tolerated by
    // design, so the root shape is what can fail).
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('[1, 2]');
    expect(await store.read('fx', '1.0.0'), isNull);
    final fresh = await store.obtain(
      'fx',
      '1.0.0',
      packageRoot: package.path,
      installed: false,
    );
    expect(fresh.declarations, isNotEmpty);
  });

  test('a newer-major index.json only warns; the surface is written', () {
    // Regression: the index writer threw after the surface was written,
    // so the command exited 2 although its output existed.
    final newer = {
      'schema': PackageApiSchemas.index,
      'schemaVersion': '9.0.0',
      'files': <Object>[],
    };
    File(paths.index)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(newer));
    final warnings = <String>[];
    return SurfaceStore(paths, generator: _gen)
        .obtain(
          'fx',
          '1.0.0',
          packageRoot: package.path,
          installed: true,
          progress: _Warnings(warnings),
        )
        .then((_) {
          expect(File(paths.surface('fx', '1.0.0')).existsSync(), isTrue);
          // Left untouched for the newer tool that wrote it.
          expect(jsonDecode(File(paths.index).readAsStringSync()), newer);
          expect(warnings.single, contains('index.json not updated'));
        });
  });

  test('a mutable (path/git/SDK) package is re-extracted after its sources '
      'change under the same version', () async {
    final store = SurfaceStore(paths, generator: _gen);
    await store.obtain(
      'fx',
      '1.0.0',
      packageRoot: package.path,
      installed: true,
      mutable: true,
    );
    final source = File(p.join(package.path, 'lib', 'fx.dart'))
      ..writeAsStringSync('class Widget {}\nclass Added {}');
    // A later mtime than the surface file, without sleeping.
    source.setLastModifiedSync(DateTime.now().add(const Duration(hours: 1)));
    final again = await store.obtain(
      'fx',
      '1.0.0',
      packageRoot: package.path,
      installed: true,
      mutable: true,
    );
    expect(again.declarations.map((d) => d.qualifiedName), contains('Added'));
    // A hosted release (mutable false) keeps the cache: it never changes.
    source.writeAsStringSync('class Other {}');
    source.setLastModifiedSync(DateTime.now().add(const Duration(hours: 2)));
    final hosted = await store.obtain(
      'fx',
      '1.0.0',
      packageRoot: package.path,
      installed: true,
    );
    expect(hosted.generatedAt, again.generatedAt);
  });

  group('surface command', () {
    late _Capture outBytes;
    late _Capture errBytes;
    late IOSink out;
    late IOSink err;

    setUp(() {
      outBytes = _Capture();
      errBytes = _Capture();
      out = IOSink(outBytes);
      err = IOSink(errBytes);
    });

    /// Writes a lockfile and package config naming the fixture package.
    void lockFixture() {
      File(p.join(project.path, 'pubspec.lock')).writeAsStringSync('''
packages:
  fx:
    dependency: "direct main"
    description:
      path: "../fx"
      relative: true
    source: path
    version: "1.0.0"
''');
      File(p.join(project.path, '.dart_tool', 'package_config.json'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'configVersion': 2,
            'packages': [
              {
                'name': 'fx',
                'rootUri': Uri.directory(package.path).toString(),
                'packageUri': 'lib/',
              },
            ],
          }),
        );
    }

    Future<int> run(List<String> positionals, OutputFormat format) async {
      final code = await runSurfaceCommand(
        PackageApiInvocation(
          command: 'surface',
          positionals: positionals,
          options: const {},
          flags: const {},
          format: format,
          paths: paths,
          generator: _gen,
          progress: const SilentProgress(),
          out: out,
          err: err,
        ),
      );
      await out.flush();
      await err.flush();
      return code;
    }

    test('installed direct dependency: exit 0, file written', () async {
      lockFixture();
      expect(await run(['fx'], OutputFormat.text), packageApiExitOk);
      // The class plus its implicit constructor.
      expect(outBytes.text, contains('2 declarations'));
      expect(File(paths.surface('fx', '1.0.0')).existsSync(), isTrue);
    });

    test('--format json prints the surface file', () async {
      lockFixture();
      expect(await run(['fx'], OutputFormat.json), packageApiExitOk);
      final printed = SurfaceFile.fromJson(jsonDecode(outBytes.text));
      final widget = printed.declarations.firstWhere(
        (d) => d.qualifiedName == 'Widget',
      );
      expect(widget.docSummary, 'A widget.');
    });

    test('another version of a path package is refused, never fetched '
        'from pub.dev', () async {
      lockFixture();
      final code = await runSurfaceCommand(
        PackageApiInvocation(
          command: 'surface',
          positionals: const ['fx'],
          options: const {
            'version': ['2.0.0'],
          },
          flags: const {},
          format: OutputFormat.text,
          paths: paths,
          generator: _gen,
          progress: const SilentProgress(),
          out: out,
          err: err,
        ),
      );
      await err.flush();
      expect(code, packageApiExitError);
      expect(errBytes.text, contains('only its installed version'));
      expect(Directory(paths.archiveCache).existsSync(), isFalse);
    });

    test('a malformed --version is one line, no stack trace', () async {
      final code = await runSurfaceCommand(
        PackageApiInvocation(
          command: 'surface',
          positionals: const ['fx'],
          options: const {
            'version': ['not-a-version'],
          },
          flags: const {},
          format: OutputFormat.text,
          paths: paths,
          generator: _gen,
          progress: const SilentProgress(),
          out: out,
          err: err,
        ),
      );
      await err.flush();
      expect(code, packageApiExitError);
      expect(errBytes.text.trim().split('\n'), hasLength(1));
      expect(errBytes.text, contains('is not a version'));
    });

    test('a package not in pubspec.lock is exit 2 with a reason', () async {
      expect(await run(['fx'], OutputFormat.text), packageApiExitError);
      expect(errBytes.text, contains('pubspec.lock'));
    });
  });
}
