/// Tests for the `package-api` dispatcher: argument validation, exit codes
/// (0 / 2 / 75, never 1), the project lock, and command wiring.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/src/package_api/cli/command_specs.dart';
import 'package:saropa_lints/src/package_api/cli/exit_codes.dart';
import 'package:saropa_lints/src/package_api/cli/invocation.dart';
import 'package:saropa_lints/src/package_api/cli/package_api_cli.dart';
import 'package:saropa_lints/src/package_api/io/package_api_paths.dart';
import 'package:saropa_lints/src/package_api/io/project_lock.dart';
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

void main() {
  late Directory root;
  late _Capture outBytes;
  late _Capture errBytes;
  late IOSink out;
  late IOSink err;

  setUp(() {
    root = Directory.systemTemp.createTempSync('package_api_cli_');
    outBytes = _Capture();
    errBytes = _Capture();
    out = IOSink(outBytes);
    err = IOSink(errBytes);
  });

  tearDown(() async {
    await out.close();
    await err.close();
    root.deleteSync(recursive: true);
  });

  Future<int> run(List<String> args, {List<CommandSpec>? commands}) =>
      runPackageApi(
        args,
        toolVersion: '0.0.0-test',
        commands: commands,
        out: out,
        err: err,
        defaultRoot: root.path,
      );

  /// Flushes sinks so captured text is complete before asserting.
  Future<void> flush() async {
    await out.flush();
    await err.flush();
  }

  test('every plan 3.7 command is registered', () {
    expect(packageApiCommands.map((c) => c.name), [
      'usage',
      'surface',
      'diff',
      'status',
      'whats-new',
      'review',
      'dismiss',
      'done',
    ]);
  });

  test('bare invocation is exit 2; --help is exit 0', () async {
    expect(await run(const []), packageApiExitError);
    expect(await run(const ['--help']), packageApiExitOk);
    expect(await run(const ['diff', '--help']), packageApiExitOk);
  });

  test(
    'unknown command, unknown option, missing or extra positional: 2',
    () async {
      expect(await run(const ['nope']), packageApiExitError);
      expect(await run(const ['status', '--bogus']), packageApiExitError);
      expect(await run(const ['surface']), packageApiExitError);
      expect(await run(const ['review', 'a', 'b']), packageApiExitError);
      expect(
        await run(const ['status', '--format', 'xml']),
        packageApiExitError,
      );
    },
  );

  // Every command, run in an empty root (no pubspec.yaml or pubspec.lock),
  // must refuse with exit 2 and a visible reason instead of writing files or
  // crashing. The stubs that used to print "not built yet" are all replaced,
  // so the check is now "some reason was printed", not the stub wording.
  test('commands in an empty root fail visibly with exit 2', () async {
    for (final args in [
      ['usage'],
      ['surface', 'p'],
      ['diff', 'p', '--no-walk'],
      ['status'],
      ['whats-new', '--json'],
      ['review', 'p'],
      ['dismiss', 'x'],
      ['done', 'x'],
    ]) {
      expect(await run(args), packageApiExitError, reason: args.join(' '));
    }
    await flush();
    // A reason reached stderr, and no command still reports itself unbuilt.
    expect(errBytes.text.trim(), isNotEmpty);
    expect(errBytes.text, isNot(contains('not built yet')));
    // Locked stubs must release the lock on the way out.
    expect(File(PackageApiPaths(root.path).lock).existsSync(), isFalse);
  });

  test('handler gets validated options; reserved exit 1 becomes 2', () async {
    PackageApiInvocation? seen;
    final specs = [
      CommandSpec(
        name: 'diff',
        summary: 's',
        positionals: const ['package'],
        valueOptions: const {'from'},
        flags: const {'no-walk'},
        handler: (inv) async {
          seen = inv;
          return packageApiExitReserved;
        },
      ),
    ];
    final code = await run(const [
      'diff',
      'ui',
      '--from=1.0.0',
      '--no-walk',
      '--format',
      'json',
    ], commands: specs);
    expect(code, packageApiExitError);
    expect(seen!.positional(0), 'ui');
    expect(seen!.option('from'), '1.0.0');
    expect(seen!.flag('no-walk'), isTrue);
    expect(seen!.format, OutputFormat.json);
    expect(seen!.generator.version, '0.0.0-test');
  });

  test('a held project lock gives exit 75 and names the holder', () async {
    final paths = PackageApiPaths(root.path);
    final held = await ProjectLock.tryAcquire(paths.lock, 'usage');
    expect(held.lock, isNotNull);
    try {
      expect(await run(const ['review', 'ui']), packageApiExitBusy);
      // Lock-free commands still run (here: reach the stub, exit 2).
      expect(await run(const ['status']), packageApiExitError);
      await flush();
      expect(errBytes.text, contains('pid $pid'));
    } finally {
      await held.lock!.release();
    }
    expect(File(paths.lock).existsSync(), isFalse);
  });

  test('two runs taking over one stale lock: exactly one wins', () async {
    // Regression: both runs deleted the lock they judged stale, so the
    // second deleted the first one's fresh lock and both held it.
    final paths = PackageApiPaths(root.path);
    File(paths.lock)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'pid': 1, 'token': 'dead'}))
      ..setLastModifiedSync(
        DateTime.now().subtract(lockStaleAfter + const Duration(minutes: 1)),
      );
    final results = await Future.wait([
      ProjectLock.tryAcquire(paths.lock, 'usage'),
      ProjectLock.tryAcquire(paths.lock, 'diff'),
    ]);
    final winners = [
      for (final r in results)
        if (r.lock != null) r.lock!,
    ];
    try {
      expect(winners, hasLength(1));
      // The takeover guard never outlives the takeover.
      expect(File('${paths.lock}.takeover').existsSync(), isFalse);
    } finally {
      for (final lock in winners) {
        await lock.release();
      }
    }
  });

  test('a lock that cannot be created is exit 2, not an unhandled '
      'exception', () async {
    // --root pointing at a file: .saropa/package_api cannot be created.
    final file = File('${root.path}${Platform.pathSeparator}not_a_dir')
      ..writeAsStringSync('x');
    expect(
      await run(['review', 'ui', '--root', file.path]),
      packageApiExitError,
    );
    await flush();
    expect(errBytes.text, contains('cannot create the project lock'));
  });

  test(
    '--progress jsonl hands the handler a reporter writing JSON lines',
    () async {
      final specs = [
        CommandSpec(
          name: 'usage',
          summary: 's',
          handler: (inv) async {
            inv.progress.progress('resolve', done: 1, total: 2);
            return packageApiExitOk;
          },
        ),
      ];
      expect(
        await run(const ['usage', '--progress', 'jsonl'], commands: specs),
        packageApiExitOk,
      );
      await flush();
      final event = jsonDecode(errBytes.text.trim()) as Map;
      expect(event['event'], 'progress');
      expect(event['done'], 1);
      expect(event['total'], 2);
    },
  );
}
