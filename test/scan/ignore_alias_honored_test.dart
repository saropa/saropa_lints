/// `saropa_lints/<alias>` in an ignore comment keeps suppressing a renamed
/// rule (plans/proposal_infra_stale_ignore_open_decisions.md, decision 2).
///
/// Rules pinned here:
/// - ONLY the exact `saropa_lints/<alias>` spelling is honored. An unprefixed
///   alias can be a Dart SDK lint id (`prefer_foreach`), so it never is.
/// - A current rule name beats an alias with the same spelling.
/// - An alias claimed by two rules is ignored.
/// - The reporter side (`IgnoreUtils`) and the scan side
///   (`filterIgnoredDiagnostics`, stale coverage) agree.
///
/// The registry is published by hand with names that exist in the saropa
/// registry, so these tests do not depend on which rules currently carry
/// `configAliases`.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart' show parseString;
import 'package:analyzer/dart/ast/token.dart' show Token;
import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/ignore_alias_registry.dart';
import 'package:saropa_lints/src/ignore_utils.dart';
import 'package:saropa_lints/src/scan/ignore_id_audit.dart';
import 'package:saropa_lints/src/scan/scan_diagnostic.dart';
import 'package:saropa_lints/src/scan/scan_runner.dart';
import 'package:saropa_lints/src/scan/stale_ignore_detector.dart';
import 'package:saropa_lints/src/scan/stale_ignore_probe.dart';
import 'package:saropa_lints/src/scan/stale_ignore_scan.dart';
import 'package:test/test.dart';

/// Syntactic rule reporting every bare `print(...)`: used for the end-to-end
/// case so a real finding is hidden by an alias comment.
const String _rule = 'prefer_logger_over_print';

/// A second real rule, used as the "other rule" and as a current name that an
/// alias must lose to.
const String _other = 'avoid_print_error';

/// Alias spellings that are not current rule names.
const String _alias = 'old_print_rule_name';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ignore_alias_honored_');
    // Same construction the registry build uses: alias rules live in one place.
    IgnoreAliasRegistry.publish(
      buildIgnoreAliasMapFrom({
        _rule: [_alias],
      }),
    );
  });

  tearDown(() {
    // Process-wide state: never leak aliases or the probe into another test.
    IgnoreAliasRegistry.publish(const <String, String>{});
    StaleIgnoreProbe.stop();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  String writeFile(String name, String content) {
    final file = File(p.join(tempDir.path, 'lib', name))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    return file.path;
  }

  ScanDiagnostic diag(String rule, String path, int line) => ScanDiagnostic(
    ruleName: rule,
    filePath: path,
    line: line,
    column: 1,
    offset: 0,
    length: 1,
    endLine: line,
    endColumn: 2,
    severity: 'WARNING',
    problemMessage: 'test diagnostic',
  );

  group('reporter matching (IgnoreUtils)', () {
    test('ignore_for_file honors the prefixed alias', () {
      expect(
        IgnoreUtils.isIgnoredForFile(
          '// ignore_for_file: saropa_lints/$_alias\n',
          _rule,
        ),
        isTrue,
      );
    });

    test('ignore_for_file does NOT honor the unprefixed alias', () {
      // The same text without the plugin prefix may be another tool's id.
      expect(
        IgnoreUtils.isIgnoredForFile('// ignore_for_file: $_alias\n', _rule),
        isFalse,
      );
    });

    test('a hyphenated prefixed alias is not honored (exact form only)', () {
      expect(
        IgnoreUtils.isIgnoredForFile(
          '// ignore_for_file: saropa_lints/${_alias.replaceAll('_', '-')}\n',
          _rule,
        ),
        isFalse,
      );
    });

    test('the alias suppresses only the rule that owns it', () {
      expect(
        IgnoreUtils.isIgnoredForFile(
          '// ignore_for_file: saropa_lints/$_alias\n',
          _other,
        ),
        isFalse,
      );
    });

    test('line-level: prefixed alias suppresses, unprefixed does not', () {
      // The first token's precedingComments holds the leading directive, which
      // is what the reporter inspects for a node starting at that token.
      Token tokenFor(String directive) =>
          parseString(content: '$directive\nint x = 1;\n').unit.beginToken;

      expect(
        IgnoreUtils.hasIgnoreCommentOnToken(
          tokenFor('// ignore: saropa_lints/$_alias'),
          _rule,
        ),
        isTrue,
      );
      expect(
        IgnoreUtils.hasIgnoreCommentOnToken(
          tokenFor('// ignore: $_alias'),
          _rule,
        ),
        isFalse,
      );
    });

    test('a current rule name beats an alias spelled the same', () {
      // `_other` is a current rule, so declaring it as an alias of `_rule`
      // must be dropped: the comment keeps meaning `_other` only.
      IgnoreAliasRegistry.publish(
        buildIgnoreAliasMapFrom({
          _rule: [_other],
        }),
      );
      const content = '// ignore_for_file: saropa_lints/avoid_print_error\n';
      expect(IgnoreUtils.isIgnoredForFile(content, _other), isTrue);
      expect(IgnoreUtils.isIgnoredForFile(content, _rule), isFalse);
    });

    test('an alias claimed by two rules is ignored', () {
      IgnoreAliasRegistry.publish(
        buildIgnoreAliasMapFrom({
          _rule: [_alias],
          _other: [_alias],
        }),
      );
      const content = '// ignore_for_file: saropa_lints/$_alias\n';
      expect(IgnoreUtils.isIgnoredForFile(content, _rule), isFalse);
      expect(IgnoreUtils.isIgnoredForFile(content, _other), isFalse);
    });
  });

  group('scan filtering (filterIgnoredDiagnostics)', () {
    test('line-level prefixed alias suppresses the next line only', () {
      final path = writeFile('a.dart', '''
// ignore: saropa_lints/$_alias
final x = 1;
final y = 2;
''');
      final result = filterIgnoredDiagnostics(
        diagnostics: [diag(_rule, path, 2), diag(_rule, path, 3)],
        files: [path],
      );
      expect(result.map((d) => d.line), [3]);
    });

    test('ignore_for_file prefixed alias suppresses the rule file-wide', () {
      final path = writeFile('b.dart', '''
// ignore_for_file: saropa_lints/$_alias
final x = 1;
''');
      final result = filterIgnoredDiagnostics(
        diagnostics: [diag(_rule, path, 2), diag(_other, path, 2)],
        files: [path],
      );
      // The other rule is not covered by the alias.
      expect(result.map((d) => d.ruleName), [_other]);
    });

    test('unprefixed alias suppresses nothing', () {
      final path = writeFile('c.dart', '''
// ignore: $_alias
final x = 1;
''');
      final result = filterIgnoredDiagnostics(
        diagnostics: [diag(_rule, path, 2)],
        files: [path],
      );
      expect(result, hasLength(1));
    });
  });

  group('audit wording', () {
    test('prefixed alias is honored, unprefixed is not', () {
      final path = writeFile('d.dart', '''
// ignore: saropa_lints/$_alias, $_alias
int x = 1;
''');
      final found = auditIgnoreIds(
        files: [path],
        aliases: const {_alias: _rule},
      );
      expect(found.map((u) => u.id), ['saropa_lints/$_alias', _alias]);
      expect(found[0].kind, UnknownIgnoreKind.alias);
      expect(found[0].honored, isTrue);
      expect(found[1].honored, isFalse);

      final json = unknownIgnoresToJson(found);
      expect(json[0]['honored'], isTrue);
      expect(json[1]['honored'], isFalse);

      final text = unknownIgnoresToText(found, (path) => path).join('\n');
      expect(text, contains('still works; update to $_rule'));
    });
  });

  group('stale coverage agrees with the reporter', () {
    test('a hidden finding behind an alias comment is accounted for', () async {
      // Line 3 holds a real print hidden by the alias comment. Line 5 has a
      // current-id comment with nothing to hide, so it is stale. That verdict
      // needs the coverage gate to know the alias comment explains the hidden
      // line 3; without that it would keep both comments.
      final path = writeFile('e.dart', '''
void f() {
  // ignore: saropa_lints/$_alias
  print('x');
  // ignore: $_rule
  int y = 1;
}
''');
      final run = await runStaleIgnoreScan(
        ScanRunner(
          targetPath: tempDir.path,
          dartFiles: [path],
          enabledRuleNames: {_rule},
          maxIssues: 0,
          messageSink: (_) {},
        ),
        resolve: false,
      );
      expect(run, isNotNull);
      final stale = detectStaleIgnores(
        diagnostics: run!.diagnostics,
        files: [path],
        coverage: run.coverage,
      );
      // Only the line-4 comment is stale; the alias comment is live (and is
      // never judged, the audit reports it instead).
      expect(stale.map((s) => s.commentLine), [4]);
    });
  });
}
