/// Process-wide record of which `saropa_lints/<alias>` ignore ids a rule
/// honors, so the reporter (live analysis) and the scan code (stale-ignore
/// coverage, post-scan filtering) agree on what suppresses.
///
/// The map itself is built once, from every rule's `configAliases`, by
/// `buildIgnoreAliasMapFrom` in `scan/ignore_id_audit.dart` (the single source
/// of the alias rules: a current rule name beats an alias, an alias claimed by
/// two rules is dropped). This file only stores the result. It deliberately
/// has no imports so `ignore_utils.dart` (hot path, imported everywhere) can
/// depend on it without creating an import cycle with the rule base class.
///
/// Only the exact form `saropa_lints/<alias>` is ever honored. An unprefixed
/// alias can be a Dart SDK or other-plugin lint id (e.g. `prefer_foreach`), and
/// honoring it would silence findings that comment was written for another
/// tool, so callers must never consult this registry for unprefixed ids.
library;

/// Registry of honored ignore aliases. Empty until [publish] is called, which
/// keeps behavior identical to "aliases are not honored" for any code path
/// (unit tests of the bare matcher, tools) that never builds the rule registry.
class IgnoreAliasRegistry {
  IgnoreAliasRegistry._();

  /// alias -> current rule name.
  static Map<String, String> _aliasToRule = const <String, String>{};

  /// current rule name -> its honored aliases (inverse of [_aliasToRule]).
  static Map<String, List<String>> _ruleToAliases =
      const <String, List<String>>{};

  /// Replaces the registry with [aliasToRule] (already filtered for current
  /// names and ambiguity by the caller). Rebuilds the inverse index so the
  /// per-diagnostic lookup in [aliasesOf] is a single map read.
  static void publish(Map<String, String> aliasToRule) {
    final inverse = <String, List<String>>{};
    aliasToRule.forEach((alias, rule) {
      inverse.putIfAbsent(rule, () => <String>[]).add(alias);
    });
    _aliasToRule = Map<String, String>.unmodifiable(aliasToRule);
    _ruleToAliases = inverse;
  }

  /// The current rule that honors `saropa_lints/[alias]`, or null.
  static String? ruleForAlias(String alias) => _aliasToRule[alias];

  /// Aliases whose `saropa_lints/`-prefixed form suppresses [rule].
  static List<String> aliasesOf(String rule) =>
      _ruleToAliases[rule] ?? const <String>[];
}
