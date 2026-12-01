/// Tests for `package-api usage`: file writing, index registration,
/// partial-run merging, and the error exits.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/src/package_api/cli/exit_codes.dart';
import 'package:saropa_lints/src/package_api/cli/invocation.dart';
import 'package:saropa_lints/src/package_api/contract/index_file.dart';
import 'package:saropa_lints/src/package_api/contract/schema.dart';
import 'package:saropa_lints/src/package_api/contract/usage_file.dart';
import 'package:saropa_lints/src/package_api/contract/wire_enums.dart';
import 'package:saropa_lints/src/package_api/io/package_api_paths.dart';
import 'package:saropa_lints/src/package_api/io/progress_reporter.dart';
import 'package:saropa_lints/src/package_api/usage/usage_command.dart';
import 'package:saropa_lints/src/package_api/usage/usage_output.dart';
import 'package:test/test.dart';

import 'usage_fixture.dart';

const Generator _generator = Generator(name: 'saropa_lints', version: '0');

/// Collects bytes written to an [IOSink].
class _Capture implements StreamConsumer<List<int>> {
  final List<int> bytes = [];

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      stream.forEach(bytes.addAll);

  @override
  Future<void> close() async {}

  String get text => utf8.decode(bytes);
}

/// Runs the handler directly with captured output.
Future<({int code, String out, String err})> _run(
  String root, {
  List<String> packages = const [],
  OutputFormat format = OutputFormat.text,
}) async {
  final out = _Capture();
  final err = _Capture();
  final outSink = IOSink(out);
  final errSink = IOSink(err);
  final code = await runUsageCommand(
    PackageApiInvocation(
      command: 'usage',
      positionals: const [],
      options: {if (packages.isNotEmpty) 'package': packages},
      flags: const {},
      format: format,
      paths: PackageApiPaths(root),
      generator: _generator,
      progress: const SilentProgress(),
      out: outSink,
      err: errSink,
    ),
  );
  await outSink.close();
  await errSink.close();
  return (code: code, out: out.text, err: err.text);
}

PackageUsage _usage(String name, {int references = 0}) => PackageUsage(
  name: name,
  version: '1.0.0',
  dependency: DependencyKind.direct,
  complete: true,
  references: references,
);

UsageFile _file(List<PackageUsage> packages, String digest) => UsageFile(
  generator: _generator,
  inputs: UsageInputs(
    pubspecLockSha256: 'lock-$digest',
    sourceDigestSha256: digest,
    roots: const ['lib'],
  ),
  packages: packages,
);

void main() {
  group('command on a fixture project', () {
    late UsageFixture fixture;

    setUpAll(() => fixture = UsageFixture.create());
    tearDownAll(() => fixture.dispose());

    test('writes usage.json, registers it, prints JSON', () async {
      final run = await _run(fixture.projectRoot, format: OutputFormat.json);
      expect(run.code, packageApiExitOk, reason: run.err);
      final paths = PackageApiPaths(fixture.projectRoot);
      final written = UsageFile.fromJson(
        jsonDecode(File(paths.usage).readAsStringSync()),
      );
      expect(written.packages.map((p) => p.name), ['pkg_a', 'pkg_c']);
      // stdout carries the same document that was written. hasLength() is
      // used instead of comparing `.length` to a raw literal: it reports the
      // actual collection contents on failure, not just a bare number.
      expect(UsageFile.fromJson(jsonDecode(run.out)).packages, hasLength(2));
      final index = IndexFile.fromJson(
        jsonDecode(File(paths.index).readAsStringSync()),
      );
      final entry = index.files.single;
      expect(entry.kind, ContractFileKind.usage);
      expect(entry.path, 'usage.json');
    });

    test('--package counts one package and keeps the others', () async {
      final run = await _run(fixture.projectRoot, packages: const ['pkg_c']);
      expect(run.code, packageApiExitOk, reason: run.err);
      expect(run.out, contains('pkg_c 0.1.0'));
      expect(run.out, isNot(contains('pkg_a 1.2.0')));
      final written = UsageFile.fromJson(
        jsonDecode(
          File(PackageApiPaths(fixture.projectRoot).usage).readAsStringSync(),
        ),
      );
      expect(written.packages.map((p) => p.name), ['pkg_a', 'pkg_c']);
      expect(written.package('pkg_a')!.references, greaterThan(0));
    });

    test('a package that is not a direct dependency is exit 2', () async {
      final run = await _run(fixture.projectRoot, packages: const ['pkg_b']);
      expect(run.code, packageApiExitError);
      expect(run.err, contains('pkg_b'));
    });
  });

  test('no pubspec.lock is exit 2 naming the fix', () async {
    final empty = Directory.systemTemp.createTempSync('usage_empty_');
    try {
      final run = await _run(empty.path);
      expect(run.code, packageApiExitError);
      expect(run.err, contains('dart pub get'));
      expect(File(PackageApiPaths(empty.path).usage).existsSync(), isFalse);
    } finally {
      empty.deleteSync(recursive: true);
    }
  });

  group('mergeUsage', () {
    test('replaces counted packages, keeps others, drops removed', () {
      final merged = mergeUsage(
        existing: _file([
          _usage('a', references: 1),
          _usage('b', references: 2),
          _usage('gone', references: 3),
        ], 'd1'),
        fresh: _file([_usage('a', references: 9)], 'd1'),
        counted: const {'a'},
        direct: const {'a', 'b'},
      );
      expect(merged.packages.map((p) => p.name), ['a', 'b']);
      expect(merged.package('a')!.references, 9);
      expect(merged.package('b')!.references, 2);
      expect(merged.inputs.sourceDigestSha256, 'd1');
    });

    test('changed sources keep the old digest so the file reads stale', () {
      final merged = mergeUsage(
        existing: _file([_usage('b')], 'old'),
        fresh: _file([_usage('a')], 'new'),
        counted: const {'a'},
        direct: const {'a', 'b'},
      );
      expect(merged.inputs.sourceDigestSha256, 'old');
      expect(merged.inputs.pubspecLockSha256, 'lock-new');
    });

    test('a kept package whose locked version moved keeps the old lock '
        'hash, so the file reads stale', () {
      // b was counted at 1.0.0 and is now locked at 2.0.0, but this run
      // recounted only a.
      final merged = mergeUsage(
        existing: _file([_usage('a'), _usage('b')], 'old'),
        fresh: _file([_usage('a')], 'new'),
        counted: const {'a'},
        direct: const {'a', 'b'},
        installedVersions: const {'a': '1.0.0', 'b': '2.0.0'},
      );
      expect(merged.inputs.pubspecLockSha256, 'lock-old');
    });

    test('kept packages at their locked version take the fresh lock hash', () {
      final merged = mergeUsage(
        existing: _file([_usage('a'), _usage('b')], 'old'),
        fresh: _file([_usage('a')], 'new'),
        counted: const {'a'},
        direct: const {'a', 'b'},
        installedVersions: const {'a': '1.0.0', 'b': '1.0.0'},
      );
      expect(merged.inputs.pubspecLockSha256, 'lock-new');
    });

    test('no existing file: the fresh file as-is', () {
      final fresh = _file([_usage('a')], 'd');
      expect(
        mergeUsage(
          existing: null,
          fresh: fresh,
          counted: const {'a'},
          direct: const {'a'},
        ),
        same(fresh),
      );
    });
  });
}
