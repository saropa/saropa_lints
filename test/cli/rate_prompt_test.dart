/// Tests for the CLI rating notice: when it shows, how it is turned off, and
/// that it never touches stdout.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/cli/rate_prompt.dart';
import 'package:saropa_lints/src/init/custom_overrides_core.dart';
import 'package:test/test.dart';

/// Records what is written and pretends to be (or not be) a terminal, which a
/// test runner's real stderr cannot be made to do.
class _FakeStdout implements Stdout {
  _FakeStdout({this.hasTerminal = true});

  @override
  final bool hasTerminal;

  final StringBuffer text = StringBuffer();

  @override
  void writeln([Object? object = '']) => text.writeln(object);

  @override
  void write(Object? object) => text.write(object);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('rate_prompt_');
    File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync('name: sample\n');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// Writes the project's custom options file.
  void writeCustom(String content) => File(
    p.join(dir.path, 'analysis_options_custom.yaml'),
  ).writeAsStringSync(content);

  /// Runs the helper with both streams captured.
  ({String out, String err}) run({
    List<String> args = const [],
    bool quiet = false,
    bool terminal = true,
    String? projectDir,
  }) {
    final out = _FakeStdout();
    final err = _FakeStdout(hasTerminal: terminal);
    IOOverrides.runZoned(
      () => maybeShowRatePrompt(
        args: args,
        projectDir: projectDir ?? dir.path,
        quiet: quiet,
      ),
      stdout: () => out,
      stderr: () => err,
    );
    return (out: out.text.toString(), err: err.text.toString());
  }

  test('shown by default, on stderr only', () {
    final result = run();
    expect(result.err, '$kRatePromptNotice\n');
    expect(result.out, isEmpty);
  });

  test('notice names every link and opt-out within four lines', () {
    expect(kRatePromptNotice.split('\n'), hasLength(lessThanOrEqualTo(4)));
    for (final part in [
      kMarketplaceListingUrl,
      kMarketplaceReviewUrl,
      kOpenVsxReviewUrl,
      kIssuesUrl,
      kNoRatePromptFlag,
      'rate_prompt: false',
    ]) {
      expect(kRatePromptNotice, contains(part));
    }
  });

  test('the flag suppresses it', () {
    expect(run(args: ['.', kNoRatePromptFlag]).err, isEmpty);
  });

  test('--quiet suppresses it', () {
    expect(run(quiet: true).err, isEmpty);
  });

  test('piped stderr (extension, CI) gets nothing', () {
    expect(run(terminal: false).err, isEmpty);
  });

  test('rate_prompt: false suppresses it, also from a subfolder', () {
    writeCustom('max_issues: 5\r\nrate_prompt: false # no thanks\r\n');
    final lib = Directory(p.join(dir.path, 'lib'))..createSync();
    expect(run().err, isEmpty);
    expect(run(projectDir: lib.path).err, isEmpty);
  });

  test('rate_prompt: true and the init template leave it on', () {
    writeCustom('rate_prompt: true\n');
    expect(run().err, isNotEmpty);
    // The generated file only carries the key as a comment.
    final template = buildMinimalConfig({}, {});
    expect(template, contains('# rate_prompt: false'));
    writeCustom(template);
    expect(run().err, isNotEmpty);
  });

  test('URLs match extension/src/ratePrompt.ts', () {
    final ts = File('extension/src/ratePrompt.ts').readAsStringSync();
    // Only the review URLs are shared: the extension has no store listing or
    // issue tracker link in its rating popup.
    for (final url in [kMarketplaceReviewUrl, kOpenVsxReviewUrl]) {
      expect(ts, contains("'$url'"));
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('issue_tracker: $kIssuesUrl'));
  });

  group('real CLI', () {
    /// Runs a command with raw stdout bytes so equality is byte-for-byte.
    Future<ProcessResult> cli(List<String> args) => Process.run(
      'dart',
      ['run', 'saropa_lints', ...args],
      stdoutEncoding: null,
      stderrEncoding: utf8,
    );

    test('scan accepts the flag and stdout is identical', () async {
      Directory(p.join(dir.path, 'lib')).createSync();
      File(
        p.join(dir.path, 'lib', 'a.dart'),
      ).writeAsStringSync('void main() { print(1); }\n');
      final base = [
        'scan',
        dir.path,
        '--tier',
        'essential',
        '--format',
        'json',
      ];
      final plain = await cli(base);
      final flagged = await cli([...base, kNoRatePromptFlag]);
      expect(plain.exitCode, anyOf(0, 1), reason: '${plain.stderr}');
      expect(flagged.exitCode, plain.exitCode, reason: '${flagged.stderr}');
      expect(flagged.stdout, plain.stdout);
      // Process pipes are not terminals, so neither run prints the notice.
      expect(plain.stderr, isNot(contains(kMarketplaceListingUrl)));
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('audit does not reject the flag as unknown', () async {
      // An empty folder stops audit right after argument parsing.
      final empty = Directory(p.join(dir.path, 'empty'))..createSync();
      final result = await cli(['audit', empty.path, kNoRatePromptFlag]);
      expect(result.stderr, isNot(contains('unknown flag')));
      expect(result.stderr, contains('not a Dart project'));
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
