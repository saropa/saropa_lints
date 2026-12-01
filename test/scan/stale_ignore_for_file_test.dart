/// Stale-ignore detection for `// ignore_for_file:`, the strict directive
/// parser, rationale-preserving pruning, per-id targeting, hyphenated
/// spellings, and the unknown/alias id audit
/// (bugs/proposal_infra_stale_ignore_for_file_and_unknown_ids.md).
///
/// File-wide cases run the real [ScanRunner] through [runStaleIgnoreScan],
/// so the reporter's own suppression and the probe's coverage gating are
/// part of what is tested, not hand-built diagnostics.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/saropa_lints.dart' show allSaropaRules;
import 'package:saropa_lints/src/scan/ignore_directive_parser.dart';
import 'package:saropa_lints/src/scan/ignore_id_audit.dart';
import 'package:saropa_lints/src/scan/scan_cli_args.dart';
import 'package:saropa_lints/src/scan/scan_runner.dart';
import 'package:saropa_lints/src/scan/stale_ignore_detector.dart';
import 'package:saropa_lints/src/scan/stale_ignore_probe.dart';
import 'package:saropa_lints/src/scan/stale_ignore_scan.dart';
import 'package:test/test.dart';

/// Syntactic rule that reports every bare `print(...)`.
const String _rule = 'prefer_logger_over_print';

/// A real rule that never fires on these fixtures: always the stale half.
const String _otherRule = 'avoid_print_error';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('stale_ignore_for_file_');
  });

  tearDown(() {
    // The probe is process-wide; never let one test leak it into the next.
    StaleIgnoreProbe.stop();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// Writes [content] as `lib/<name>` under the temp project.
  String writeFile(String name, String content) {
    final file = File(p.join(tempDir.path, 'lib', name))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    return file.path;
  }

  /// Runs the CLI's stale scan over [files] and returns the stale entries.
  Future<List<StaleIgnore>> findStale(
    List<String> files, {
    Set<String>? rules,
  }) async {
    final run = await runStaleIgnoreScan(
      ScanRunner(
        targetPath: tempDir.path,
        dartFiles: files,
        enabledRuleNames: rules ?? {_rule, _otherRule},
        maxIssues: 0,
        messageSink: (_) {},
      ),
      resolve: false,
    );
    expect(run, isNotNull, reason: 'scan must produce a result');
    return detectStaleIgnores(
      diagnostics: run!.diagnostics,
      files: files,
      coverage: run.coverage,
    );
  }

  group('parseIgnoreIdList', () {
    test('reads a comma list and stops at the rationale', () {
      final r = parseIgnoreIdList('a, saropa_lints/b -- why, c');
      // `c` is inside the rationale, so it is prose, not an entry.
      expect(r.ids, ['a', 'saropa_lints/b']);
      expect('a, saropa_lints/b -- why, c'.substring(r.listEnd), ' -- why, c');
    });

    test('type=lint yields no id', () {
      expect(parseIgnoreIdList('type=lint').ids, isEmpty);
    });

    test('keeps a CRLF carriage return out of the list', () {
      final r = parseIgnoreIdList('a, b\r');
      expect(r.ids, ['a', 'b']);
      expect('a, b\r'.substring(r.listEnd), '\r');
    });
  });

  group('parseIgnoreDirectives', () {
    test('classifies scope and target line, skips doc comments', () {
      final d = parseIgnoreDirectives(
        '// ignore_for_file: a\n'
        '/// // ignore: doc_example\n'
        '// ignore: b\n'
        'x(); // ignore: c\n',
      );
      expect(d.map((e) => e.scope), [
        IgnoreScope.file,
        IgnoreScope.line,
        IgnoreScope.line,
      ]);
      expect(d.map((e) => e.targetLine), [0, 4, 4]);
      expect(d.expand((e) => e.ids), ['a', 'b', 'c']);
    });
  });

  group('ignore_for_file judging', () {
    test('stale when the rule fires nowhere in the file', () async {
      final path = writeFile('a.dart', '''
// ignore_for_file: $_rule
void f() {
  int x = 1;
}
''');
      final stale = await findStale([path]);
      expect(stale, hasLength(1));
      expect(stale.single.fileWide, isTrue);
      expect(stale.single.ruleName, _rule);
      expect(stale.single.commentLine, 1);
    });

    test('live when the rule still fires in the file', () async {
      final path = writeFile('a.dart', '''
// ignore_for_file: $_rule
void f() {
  print('x');
}
''');
      expect(await findStale([path]), isEmpty);
    });

    test('kept when the rule did not run', () async {
      final path = writeFile('a.dart', '// ignore_for_file: $_rule\n');
      expect(await findStale([path], rules: {_otherRule}), isEmpty);
    });

    test('kept when the file was not walked', () async {
      final scanned = writeFile('a.dart', 'void f() {}\n');
      final unscanned = writeFile('b.dart', '// ignore_for_file: $_rule\n');
      final run = (await runStaleIgnoreScan(
        ScanRunner(
          targetPath: tempDir.path,
          dartFiles: [scanned],
          enabledRuleNames: {_rule},
          maxIssues: 0,
          messageSink: (_) {},
        ),
        resolve: false,
      ))!;
      expect(
        detectStaleIgnores(
          diagnostics: run.diagnostics,
          files: [scanned, unscanned],
          coverage: run.coverage,
        ),
        isEmpty,
      );
    });

    test('a rule named only in the rationale is not an entry', () async {
      final path = writeFile('a.dart', '''
// ignore_for_file: $_otherRule -- unrelated to $_rule
void f() {}
''');
      final stale = await findStale([path]);
      expect(stale.map((s) => s.ruleName), [_otherRule]);
    });
  });

  group('hyphenated spellings', () {
    test('bare hyphenated id is never judged (may be DCM)', () async {
      final path = writeFile('a.dart', '''
void f() {
  // ignore: ${_rule.replaceAll('_', '-')}
  int x = 1;
}
''');
      expect(await findStale([path]), isEmpty);
    });

    test('prefixed hyphenated id is judged', () async {
      final path = writeFile('a.dart', '''
void f() {
  // ignore: saropa_lints/${_rule.replaceAll('_', '-')}
  int x = 1;
}
''');
      final stale = await findStale([path]);
      expect(stale.map((s) => s.ruleName), [_rule]);
    });
  });

  group('fixStaleIgnores', () {
    test('prunes a file-wide id and keeps the rationale', () async {
      final path = writeFile('a.dart', '''
// ignore_for_file: $_rule, $_otherRule -- generated code
void f() {
  print('x');
}
''');
      fixStaleIgnores(await findStale([path]));
      expect(
        File(path).readAsStringSync(),
        startsWith('// ignore_for_file: $_rule -- generated code\n'),
      );
    });

    test('deletes the ignore_for_file line when no id remains', () async {
      final path = writeFile('a.dart', '''
// ignore_for_file: $_otherRule
void f() {}
''');
      fixStaleIgnores(await findStale([path]));
      expect(File(path).readAsStringSync(), 'void f() {}\n');
    });

    test('keeps the rationale when the last id is the stale one', () async {
      // Regression: the old pruner split on commas and lost ` -- reason`.
      final path = writeFile('a.dart', '''
void f() {
  // ignore: $_rule, $_otherRule -- logging is intentional
  print('x');
}
''');
      fixStaleIgnores(await findStale([path]));
      expect(
        File(path).readAsStringSync(),
        contains('// ignore: $_rule -- logging is intentional\n'),
      );
    });

    test('inline removal keeps the CRLF line ending', () async {
      final path = writeFile(
        'a.dart',
        'void f() {\r\n  int x = 1; // ignore: $_rule\r\n}\r\n',
      );
      fixStaleIgnores(await findStale([path]));
      expect(
        File(path).readAsStringSync(),
        'void f() {\r\n  int x = 1;\r\n}\r\n',
      );
    });

    test('a subset removes only the picked id (per-id fix)', () async {
      final path = writeFile('a.dart', '''
void f() {
  // ignore: $_rule, $_otherRule
  int x = 1;
}
''');
      final stale = await findStale([path]);
      expect(stale, hasLength(2));
      final target = parseStaleIgnoreTarget('2:$_otherRule')!;
      fixStaleIgnores([
        for (final s in stale)
          if (s.commentLine == target.line && s.ruleName == target.rule) s,
      ]);
      expect(File(path).readAsStringSync(), contains('// ignore: $_rule\n'));
    });
  });

  group('parseStaleIgnoreTarget', () {
    test('accepts line:rule and canonicalizes the id', () {
      final t = parseStaleIgnoreTarget('12:saropa_lints/avoid-print');
      expect(t?.line, 12);
      expect(t?.rule, 'avoid_print');
    });

    test('rejects malformed values', () {
      expect(parseStaleIgnoreTarget('avoid_print'), isNull);
      expect(parseStaleIgnoreTarget('0:avoid_print'), isNull);
      expect(parseStaleIgnoreTarget('x:avoid_print'), isNull);
    });

    test('the CLI flag parses into ScanCliArgs', () {
      final r = parseScanArgs([
        '.',
        '--fix-stale-ignores',
        '--only-stale-ignore',
        '3:$_rule',
      ]);
      expect(r, isA<ScanParseOk>());
      expect((r as ScanParseOk).args.onlyStaleIgnore?.line, 3);
      expect(
        parseScanArgs(['.', '--only-stale-ignore']),
        isA<ScanParseInvalid>(),
      );
    });
  });

  group('auditIgnoreIds', () {
    const alias = 'prefer_constructor_field_order';
    const canonical =
        'constructor_parameters_and_fields_should_have_the_same_order';

    test('alias map holds real aliases and no current rule names', () {
      final map = buildIgnoreAliasMap(allSaropaRules);
      expect(map[alias], canonical);
      expect(map.containsKey(_rule), isFalse);
    });

    test('classifies alias, unknown, foreign and current ids', () {
      final path = writeFile('a.dart', '''
// ignore_for_file: saropa_lints/$alias
// ignore: $alias, saropa_lints/no_such_rule_xyz, some_sdk_lint, $_rule
int x = 1;
''');
      final found = auditIgnoreIds(
        files: [path],
        aliases: const {alias: canonical},
      );
      expect(found.map((u) => u.id), [
        'saropa_lints/$alias',
        alias,
        'saropa_lints/no_such_rule_xyz',
      ]);
      expect(found[0].kind, UnknownIgnoreKind.alias);
      expect(found[0].fileWide, isTrue);
      expect(found[0].prefixed, isTrue);
      expect(found[0].replacement, canonical);
      expect(found[1].prefixed, isFalse);
      expect(found[2].kind, UnknownIgnoreKind.unknown);
      expect(unknownIgnoresToJson(found), hasLength(3));
    });

    test('unknown ids are never reported as stale', () async {
      final path = writeFile('a.dart', '''
void f() {
  // ignore: saropa_lints/no_such_rule_xyz
  int x = 1;
}
''');
      expect(await findStale([path]), isEmpty);
    });
  });
}
