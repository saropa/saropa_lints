/// Tests for glob coverage and `redundant_exclude_glob`.
///
/// The check promises zero false positives over coverage, so most negative
/// cases here are the guards: re-includes, conditions, unsupported syntax,
/// non-`true` values and mutually covering entries.
library;

import 'package:saropa_lints/src/cli/config_audit/audit_finding.dart';
import 'package:saropa_lints/src/cli/config_audit/check_redundant_globs.dart';
import 'package:saropa_lints/src/cli/config_audit/glob_cover.dart';
import 'package:saropa_lints/src/cli/config_audit/jsonc_parser.dart';
import 'package:test/test.dart';

import 'audit_test_support.dart';

/// True when [broad] provably covers [narrow] (both must be supported).
bool _covers(String broad, String narrow) =>
    globCovers(globSegments(broad)!, globSegments(narrow)!);

/// Issues for a `files.watcherExclude` map with [body] as its members.
List<AuditIssue> _watcher(String body) =>
    checkRedundantExcludeGlobs(jsoncDoc('{"files.watcherExclude": {$body}}'));

void main() {
  group('globCovers', () {
    test('proves common shapes', () {
      expect(_covers('**/build/**', '**/android/build/**'), isTrue);
      expect(_covers('**/build/**', '**/a/**/build/**'), isTrue);
      expect(_covers('shots/**', 'shots/x/y.gif'), isTrue);
      expect(_covers('**/.gradle/**', 'android/.gradle/8.0/file.bin'), isTrue);
      expect(_covers('**/*.arb', 'lib/l10n/app_en.arb'), isTrue);
      expect(_covers('a/*/c', 'a/b?/c'), isTrue);
    });

    test('refuses unproven or false claims', () {
      expect(_covers('**/build/**', '**/build'), isFalse);
      expect(_covers('build', 'build/x'), isFalse);
      // `**` must absorb at least one segment, so root-level is not claimed.
      expect(_covers('**/build', 'build'), isFalse);
      expect(_covers('a/*.dart', 'a/*.g.dart'), isFalse);
      expect(_covers('a/b/**', 'a/**'), isFalse);
      expect(_covers('lib/**', 'test/x.dart'), isFalse);
    });

    test('unsupported syntax yields no segments', () {
      for (final String g in <String>[
        '{a,b}/**',
        'a/[bc]',
        '!a',
        './a',
        'a/',
        'a**b',
      ]) {
        expect(globSegments(g), isNull, reason: g);
      }
    });

    test('disjointness needs differing literal prefixes', () {
      expect(globsProvablyDisjoint('lib/**', 'test/**'), isTrue);
      expect(globsProvablyDisjoint('**/x', 'test/**'), isFalse);
      expect(globsProvablyDisjoint('C:/p/lib/**', 'test/**'), isFalse);
    });
  });

  group('redundant_exclude_glob', () {
    test('flags a true entry covered by a broader true entry', () {
      const String text =
          '{"search.exclude": {\n  "**/build/**": true,\n  "**/ios/build/**": true\n}}';
      final AuditIssue issue = checkRedundantExcludeGlobs(
        jsoncDoc(text),
      ).single;
      expect(issue.args, <String, String>{
        'glob': '**/ios/build/**',
        'coveredBy': '**/build/**',
        'setting': 'search.exclude',
      });
      final String fixed = applyFix(text, issue.fix!);
      expect(parseJsonc(fixed).toDart(), <String, Object?>{
        'search.exclude': <String, Object?>{'**/build/**': true},
      });
    });

    test('a false re-include that may overlap blocks the claim', () {
      expect(_watcher('"a/**": true, "a/b/c": true, "a/b/**": false'), isEmpty);
    });

    test('a provably disjoint false entry does not block it', () {
      expect(
        _watcher('"a/**": true, "a/b/c": true, "z/**": false'),
        hasLength(1),
      );
    });

    test('conditional and non-true values are never reported or used', () {
      expect(
        _watcher('"**/*.js": {"when": "\$(basename).ts"}, "src/a.js": true'),
        isEmpty,
      );
      expect(_watcher('"a/**": false, "a/b": true'), isEmpty);
      expect(_watcher('"a/**": true, "a/b": {"when": "x"}'), isEmpty);
    });

    test('unrelated globs and other settings are clean', () {
      expect(_watcher('"lib/**": true, "test/**": true'), isEmpty);
      expect(
        checkRedundantExcludeGlobs(
          jsoncDoc('{"other.exclude": {"a/**": true, "a/b": true}}'),
        ),
        isEmpty,
      );
    });

    test('a covered coverer is not used as proof (chains stay safe)', () {
      // `a/**` is maximal; both narrower entries are reported against it.
      final List<AuditIssue> issues = _watcher(
        '"a/**": true, "a/b/**": true, "a/b/c": true',
      );
      expect(
        issues.map((AuditIssue i) => i.args['coveredBy']).toSet(),
        <String>{'a/**'},
      );
      expect(issues, hasLength(2));
    });
  });
}
