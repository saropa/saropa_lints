/// Integrity tests for `lib/src/config/rule_renames.json`, the registry of
/// renamed or removed rules (`new` is null for a removed rule).
library;

import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/saropa_lints.dart';
import 'package:saropa_lints/src/removed_rule_names.dart';
import 'package:test/test.dart';

List<int> _version(String v) =>
    v.split('.').map((p) => int.parse(p.split(RegExp('[-+]')).first)).toList();

int _compare(String a, String b) {
  final x = _version(a), y = _version(b);
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

void main() {
  final decoded =
      jsonDecode(File('lib/src/config/rule_renames.json').readAsStringSync())
          as Map<String, dynamic>;
  final renames = (decoded['renames'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
  final live = getAllDefinedRules();
  // Root changelog only: the version check needs the current release headers,
  // not those of archived releases.
  final changelog = File('CHANGELOG.md').readAsStringSync();

  test('registry has version 1 and entries', () {
    expect(decoded['version'], 1);
    expect(renames, isNotEmpty);
  });

  test('every non-null new name is a live rule', () {
    final bad = [
      for (final r in renames)
        if (r['new'] != null && !live.contains(r['new'])) r['new'],
    ];
    expect(bad, isEmpty, reason: 'renamed-to rules not in tiers.dart');
  });

  test('no old name is a live rule', () {
    final bad = [
      for (final r in renames)
        if (live.contains(r['old'])) r['old'],
    ];
    expect(bad, isEmpty, reason: 'old names must not be registered');
  });

  // The Dart tooling (ignore audit, typo suggester) reads removedRuleNames;
  // the extension migration reads the JSON. Both must name the same set, or
  // one surface would call an id "removed" while the other ignores it.
  test('removed entries match removedRuleNames', () {
    final removedInJson = {
      for (final r in renames)
        if (r['new'] == null) r['old'] as String,
    };
    expect(removedInJson, equals(removedRuleNames));
  });

  // A removed id must not be registered again: the suggester and the ignore
  // audit would then call a live rule "removed".
  test('no removed name is a live rule', () {
    expect(removedRuleNames.where(live.contains), isEmpty);
  });

  test('no rename chain loops', () {
    final next = {for (final r in renames) r['old'] as String: r['new']};
    for (final start in next.keys) {
      final seen = <String>{start};
      var cur = next[start];
      while (cur != null && next.containsKey(cur)) {
        expect(seen.add(cur as String), isTrue, reason: 'loop at $start');
        cur = next[cur];
      }
    }
  });

  test('since is not later than the package version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    var current = RegExp(
      r'^version:\s*(\S+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1)!;
    final unreleased = RegExp(
      r'^## \[(\d+\.\d+\.\d+)\]',
      multiLine: true,
    ).allMatches(changelog).map((m) => m.group(1)!);
    for (final v in unreleased) {
      if (_compare(v, current) > 0) current = v;
    }
    for (final r in renames) {
      expect(
        _compare(r['since'] as String, current) <= 0,
        isTrue,
        reason: '${r['old']} since ${r['since']} > $current',
      );
    }
  });

  test('each old name appears in the changelog or its archives', () {
    // Old release sections get moved to changelog/<major>.x.md, so a rename
    // recorded long enough ago is no longer in the root CHANGELOG.md.
    final archives = Directory(
      'changelog',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.md'));
    final history = [
      changelog,
      for (final f in archives) f.readAsStringSync(),
    ].join('\n');
    final bad = [
      for (final r in renames)
        // Whole-identifier match: a mention of a longer rule name that merely
        // starts or ends with the old name (e.g. `<old>_extended`) must not
        // count as documenting the old one.
        if (!RegExp(
          '(?<![A-Za-z0-9_])'
          '${RegExp.escape(r['old'] as String)}'
          '(?![A-Za-z0-9_])',
        ).hasMatch(history))
          r['old'],
    ];
    expect(bad, isEmpty, reason: 'old names missing from changelog history');
  });
}
