/// Tests for review state, the git baseline, status and the command
/// handlers, against a temporary project.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/package_api/cli/exit_codes.dart';
import 'package:saropa_lints/src/package_api/cli/package_api_cli.dart';
import 'package:saropa_lints/src/package_api/contract/contract.dart';
import 'package:saropa_lints/src/package_api/diff/api_differ.dart';
import 'package:saropa_lints/src/package_api/io/json_file_io.dart';
import 'package:saropa_lints/src/package_api/io/package_api_paths.dart';
import 'package:saropa_lints/src/package_api/review/review_store.dart';
import 'package:saropa_lints/src/package_api/review/status_checker.dart';
import 'package:saropa_lints/src/package_api/review/whats_new_builder.dart';
import 'package:test/test.dart';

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

const _generator = Generator(name: 'saropa_lints', version: '0');

/// Current inputs the fake usage hasher reports.
const _inputs = UsageInputs(pubspecLockSha256: 'a', sourceDigestSha256: 'b');

Future<UsageInputs> _fakeInputs(
  String root, {
  List<String> roots = const [],
}) async => _inputs;

void main() {
  late Directory root;
  late PackageApiPaths paths;

  void write(String name, String text) =>
      File(p.join(root.path, name)).writeAsStringSync(text);

  /// Locks the single dependency `ui` at [version].
  void lock(String version) => write('pubspec.lock', '''
packages:
  ui:
    dependency: "direct main"
    source: hosted
    version: "$version"
''');

  void git(List<String> args) {
    final result = Process.runSync('git', args, workingDirectory: root.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  /// Commits the current lockfile with a throwaway identity.
  void commit() {
    git(['add', 'pubspec.lock']);
    git([
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@example.com',
      '-c',
      'commit.gpgsign=false',
      '-c',
      'core.hooksPath=no-hooks',
      'commit',
      '-q',
      '-m',
      'test: lock',
    ]);
  }

  Future<(int, String)> run(List<String> args) async {
    final out = _Capture();
    final outSink = IOSink(out);
    final errSink = IOSink(_Capture());
    final code = await runPackageApi(
      args,
      toolVersion: '0',
      out: outSink,
      err: errSink,
      defaultRoot: root.path,
    );
    await outSink.close();
    await errSink.close();
    return (code, out.text);
  }

  ReviewStore store() => ReviewStore(paths, generator: _generator);

  setUp(() {
    root = Directory.systemTemp.createTempSync('package_api_review_');
    paths = PackageApiPaths(root.path);
    write('pubspec.yaml', 'name: app\n');
    lock('2.0.0');
  });

  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows keeps git objects read-only; the temp directory can stay.
    }
  });

  test('baseline is the previous locked version in git history', () async {
    git(['init', '-q']);
    lock('1.0.0');
    commit();
    lock('2.0.0');
    final state = await store().stateFor('ui', installedVersion: '2.0.0');
    expect(state.reviewedVersion, '1.0.0');
    expect(state.baselineSource, BaselineSource.gitHistory);
  });

  test('without history the baseline is the installed version', () async {
    final state = await store().stateFor('ui', installedVersion: '2.0.0');
    expect(state.reviewedVersion, '2.0.0');
    expect(state.baselineSource, BaselineSource.installed);
    expect(File(paths.review).existsSync(), isFalse);
  });

  test('review, dismiss and done persist and are indexed', () async {
    const item = 'added:package:ui/ui.dart#Fresh';
    expect((await run(['review', 'ui'])).$1, packageApiExitOk);
    expect((await run(['dismiss', item])).$1, packageApiExitOk);
    expect((await run(['dismiss', item])).$1, packageApiExitOk);
    expect((await run(['done', item])).$1, packageApiExitOk);
    final state = (await store().load()).packages['ui']!;
    expect(state.reviewedVersion, '2.0.0');
    expect(state.baselineSource, BaselineSource.user);
    expect(state.dismissed, [item]);
    expect(state.done, [item]);
    expect(state.stateOf(item), ItemState.dismissed);
    final index = IndexFile.fromJson(await readJsonOrNull(paths.index));
    expect(index.files.single.kind, ContractFileKind.review);
  });

  test('unknown package or malformed item id exits 2', () async {
    expect((await run(['review', 'nope'])).$1, packageApiExitError);
    expect((await run(['dismiss', 'garbage'])).$1, packageApiExitError);
    expect(
      (await run(['done', 'added:package:nope/a.dart#A'])).$1,
      packageApiExitError,
    );
  });

  test('a corrupt review file is not overwritten', () async {
    Directory(paths.dir).createSync(recursive: true);
    File(paths.review).writeAsStringSync('{not json');
    expect((await run(['review', 'ui'])).$1, packageApiExitError);
    expect(File(paths.review).readAsStringSync(), '{not json');
  });

  test('status reports missing, stale, ready and running', () async {
    const checker = StatusChecker(usageInputs: _fakeInputs);
    var report = await checker.check(paths, generator: _generator);
    expect(report.state, DataState.missing);
    expect(report.command, 'dart run saropa_lints package-api usage');

    Future<void> usage(String lockHash) => writeJsonAtomic(
      paths.usage,
      UsageFile(
        generator: _generator,
        inputs: UsageInputs(
          pubspecLockSha256: lockHash,
          sourceDigestSha256: 'b',
        ),
        packages: const [],
      ).toJson(),
    );

    await usage('old');
    report = await checker.check(paths, generator: _generator);
    expect(report.state, DataState.stale);
    expect(report.reason, contains('pubspec.lock changed'));

    await usage('a');
    report = await checker.check(paths, generator: _generator);
    expect(report.state, DataState.ready);

    File(paths.lock).writeAsStringSync('{}');
    report = await checker.check(paths, generator: _generator);
    expect(report.state, DataState.running);
  });

  test('whats-new reads diffs, flags stale inputs, writes nothing', () async {
    final diff = DiffFile(
      generator: _generator.withExtraction(diffExtractionVersion),
      package: 'ui',
      from: '2.0.0',
      to: '2.1.0',
      walked: true,
      changes: const [
        ApiChange(
          id: 'package:ui/ui.dart#Fresh',
          kind: ApiChangeKind.added,
          libraries: ['package:ui/ui.dart'],
          breaking: false,
        ),
      ],
    );
    await writeJsonAtomic(paths.diff('ui', '2.0.0', '2.1.0'), diff.toJson());

    // usage.json is absent, so no hashing (component c) is needed.
    final report = await WhatsNewBuilder(paths, generator: _generator).build();
    expect(report.stale, isTrue);
    expect(report.staleReasons.single, contains('usage.json'));
    expect(report.packages.single.latestVersion, '2.1.0');
    expect(report.packages.single.ranges.single.range, ReleaseRange.available);

    final (code, out) = await run(['whats-new', '--json']);
    expect(code, packageApiExitOk);
    expect(WhatsNewReport.fromJson(jsonDecode(out)).packages, hasLength(1));
    expect(File(paths.review).existsSync(), isFalse);
  });

  test('status expects the diff of an upgrade since review', () async {
    await store().save(
      const ReviewFile(
        generator: _generator,
        packages: {
          'ui': PackageReviewState(
            reviewedVersion: '1.0.0',
            baselineSource: BaselineSource.user,
          ),
        },
      ),
    );
    final (code, out) = await run(['status', '--format', 'json']);
    expect(code, packageApiExitOk);
    final report = StatusReport.fromJson(jsonDecode(out));
    final diff = report.files.singleWhere(
      (f) => f.kind == ContractFileKind.diff,
    );
    expect(diff.state, FileState.missing);
    expect(diff.command, endsWith('diff ui --from 1.0.0 --to 2.0.0'));
  });

  test('status and whats-new outside a Dart project exit 2', () async {
    File(p.join(root.path, 'pubspec.yaml')).deleteSync();
    expect((await run(['status'])).$1, packageApiExitError);
    expect((await run(['whats-new'])).$1, packageApiExitError);
  });
}
