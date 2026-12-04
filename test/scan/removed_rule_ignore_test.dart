/// Ignore ids naming a rule saropa_lints removed (`removedRuleNames`) are
/// reported as "removed", never as a typo of the nearest live rule.
///
/// Why: the nearest live name to a removed rule is an unrelated rule (e.g.
/// `prefer_builder_pattern` -> `prefer_wildcard_pattern`). Suggesting it
/// would move the user's suppression onto a different rule.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/rule_name_utils.dart';
import 'package:saropa_lints/src/scan/ignore_id_audit.dart';
import 'package:test/test.dart';

/// A removed rule whose edit distance to a live rule is small enough that
/// the suggester would otherwise propose that live rule.
const String _removed = 'prefer_builder_pattern';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('removed_rule_ignore_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  String writeFile(String name, String content) {
    final file = File(p.join(tempDir.path, 'lib', name))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    return file.path;
  }

  test('isRemovedRuleName knows removed ids and not live ones', () {
    expect(isRemovedRuleName(_removed), isTrue);
    expect(isRemovedRuleName('use_closest_build_context'), isFalse);
  });

  test('closestRuleName offers no rename for a removed id', () {
    expect(closestRuleName(_removed), isNull);
  });

  test('closestRuleName still suggests for a real typo', () {
    // Positive control: the removed-id guard must not disable suggestions.
    expect(
      closestRuleName('use_closest_build_contxt'),
      'use_closest_build_context',
    );
  });

  test('audit reports removed ids in both spellings as removed', () {
    final path = writeFile('a.dart', '''
// ignore: saropa_lints/$_removed, $_removed
int x = 1;
''');
    final found = auditIgnoreIds(files: [path], aliases: const {});
    expect(found.map((u) => u.id), ['saropa_lints/$_removed', _removed]);
    expect(found.map((u) => u.kind), everyElement(UnknownIgnoreKind.removed));
    expect(found.map((u) => u.suggestion), everyElement(isNull));

    final json = unknownIgnoresToJson(found);
    expect(json[0]['kind'], 'removed');
    expect(json[0].containsKey('suggestion'), isFalse);

    final text = unknownIgnoresToText(found, (path) => path).join('\n');
    expect(text, contains('rule removed from saropa_lints'));
  });
}
