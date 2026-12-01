/// Reports ignore-comment ids that look like saropa_lints ids but name no
/// current rule, as a category separate from "stale".
///
/// Such an id suppresses nothing: the reporter matches comments against the
/// rule's registered name only, never its config aliases. It is reported,
/// never deleted, because an unprefixed name may belong to the Dart SDK or
/// another plugin (several aliases are also real SDK lint names, e.g.
/// `prefer_foreach`). Only the `saropa_lints/` prefix proves ownership.
library;

import 'dart:io';

import 'package:saropa_lints/src/rule_name_utils.dart'
    show allSaropaRuleNames, closestRuleName;
import 'package:saropa_lints/src/saropa_lint_rule.dart' show SaropaLintRule;

import 'ignore_directive_parser.dart';

/// Why an id was reported.
enum UnknownIgnoreKind {
  /// A config alias of a current rule ([UnknownIgnoreId.replacement]).
  alias,

  /// `saropa_lints/<name>` where no rule or alias has that name: retired,
  /// renamed without an alias, or a typo.
  unknown,
}

/// One ignore id that names no current saropa_lints rule.
class UnknownIgnoreId {
  const UnknownIgnoreId({
    required this.filePath,
    required this.commentLine,
    required this.fileWide,
    required this.id,
    required this.kind,
    required this.prefixed,
    this.replacement,
    this.suggestion,
  });

  final String filePath;

  /// 1-based line of the comment.
  final int commentLine;

  /// True when the id is in a `// ignore_for_file:` directive.
  final bool fileWide;

  /// The id exactly as written.
  final String id;

  final UnknownIgnoreKind kind;

  /// True when written with `saropa_lints/`. Only then is the id certainly
  /// ours; an unprefixed alias may be another analyzer's live id.
  final bool prefixed;

  /// The current rule id, when the mapping is exact (a known alias).
  final String? replacement;

  /// Closest current rule name by edit distance, for an [UnknownIgnoreKind.
  /// unknown] id. A hint only: never applied automatically.
  final String? suggestion;
}

/// Alias -> current rule id, from every rule's `configAliases`.
///
/// A current rule name never maps (the current rule wins over an alias with
/// the same spelling), and an alias claimed by two rules is dropped because
/// it has no exact replacement.
Map<String, String> buildIgnoreAliasMap(Iterable<SaropaLintRule> rules) {
  final map = <String, String>{};
  final ambiguous = <String>{};
  for (final rule in rules) {
    final name = rule.code.lowerCaseName;
    for (final alias in rule.configAliases) {
      if (alias == name || allSaropaRuleNames.contains(alias)) continue;
      final previous = map[alias];
      if (previous != null && previous != name) ambiguous.add(alias);
      map[alias] = name;
    }
  }
  return map..removeWhere((alias, _) => ambiguous.contains(alias));
}

/// Every unknown or alias id in the directives of [files].
List<UnknownIgnoreId> auditIgnoreIds({
  required List<String> files,
  required Map<String, String> aliases,
}) {
  final found = <UnknownIgnoreId>[];
  for (final filePath in files) {
    final file = File(filePath);
    if (!file.existsSync()) continue;
    for (final d in parseIgnoreDirectives(file.readAsStringSync())) {
      for (final id in d.ids) {
        final entry = _classify(id, aliases);
        if (entry == null) continue;
        found.add(
          UnknownIgnoreId(
            filePath: filePath,
            commentLine: d.commentLine,
            fileWide: d.scope == IgnoreScope.file,
            id: id,
            kind: entry.kind,
            prefixed: id.startsWith(saropaIgnorePrefix),
            replacement: entry.replacement,
            suggestion: entry.suggestion,
          ),
        );
      }
    }
  }
  return found;
}

/// Classifies one id; null when it is a current rule or not ours to judge.
({UnknownIgnoreKind kind, String? replacement, String? suggestion})? _classify(
  String id,
  Map<String, String> aliases,
) {
  final canonical = canonicalIgnoreId(id);
  // A current rule in any spelling: judged by the stale check, not here.
  if (allSaropaRuleNames.contains(canonical)) return null;
  final prefixed = id.startsWith(saropaIgnorePrefix);
  final replacement = aliases[canonical];
  if (replacement != null) {
    // A bare hyphenated spelling is DCM's naming style; leave it alone.
    if (!prefixed && bareIgnoreId(id).contains('-')) return null;
    return (
      kind: UnknownIgnoreKind.alias,
      replacement: replacement,
      suggestion: null,
    );
  }
  // An unprefixed unknown name is most likely an SDK or other plugin id.
  if (!prefixed) return null;
  return (
    kind: UnknownIgnoreKind.unknown,
    replacement: null,
    suggestion: closestRuleName(canonical),
  );
}

/// JSON rows for the `unknownIgnores` section of `--find-stale-ignores
/// --format json`.
List<Map<String, Object>> unknownIgnoresToJson(List<UnknownIgnoreId> ids) => [
  for (final u in ids)
    <String, Object>{
      'filePath': u.filePath,
      'commentLine': u.commentLine,
      'scope': u.fileWide ? 'file' : 'line',
      'id': u.id,
      'kind': u.kind.name,
      'prefixed': u.prefixed,
      if (u.replacement != null) 'replacement': u.replacement!,
      if (u.suggestion != null) 'suggestion': u.suggestion!,
    },
];

/// Human-readable lines for the CLI's text output. [relative] shortens
/// paths the same way the stale list does.
List<String> unknownIgnoresToText(
  List<UnknownIgnoreId> ids,
  String Function(String path) relative,
) {
  if (ids.isEmpty) return const [];
  final lines = <String>[
    '${ids.length} ignore id(s) name no current saropa_lints rule '
        '(they suppress nothing; reported only, never removed):',
  ];
  for (final u in ids) {
    final where = '${relative(u.filePath)}:${u.commentLine}';
    final hint = switch (u.kind) {
      UnknownIgnoreKind.alias =>
        u.prefixed
            ? 'alias; use ${u.replacement}'
            : 'alias of ${u.replacement} (if meant for saropa_lints)',
      UnknownIgnoreKind.unknown =>
        u.suggestion == null
            ? 'no such rule'
            : 'no such rule; closest is ${u.suggestion}',
    };
    lines.add('  $where  ${u.id}  ($hint)');
  }
  return lines;
}
