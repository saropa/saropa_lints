# PROPOSAL: Stale-ignore follow-ups needing a maintainer decision

**Status: Open**

Created: 2026-12-01
Type: Tooling / Infrastructure
Source: `plans/history/2026.12/2026.12.01/proposal_infra_stale_ignore_for_file_and_unknown_ids.md` (items 1-3 shipped in `7488e076b`)

---

## Open decisions

1. **Analyzer diagnostic for stale ignores.** DECIDED: stays scan-only. Rules can be shed in the editor (tier, runtime cap, memory) and the plugin API has no ordered post-unit hook, so a judging rule would flag live comments as stale.
2. **Aliases in ignore comments.** DECIDED and IMPLEMENTED: option (a), restricted. `// ignore:` and `// ignore_for_file:` honor a rule's `configAliases` only in the exact form `saropa_lints/<alias>`. Unprefixed aliases are never honored (they can be Dart SDK lint ids). A current rule name beats an alias; an alias claimed by two rules is ignored. Reporter (`IgnoreUtils`) and scan (`filterIgnoredDiagnostics`, stale coverage) share one alias map (`buildIgnoreAliasMapFrom`, published to `IgnoreAliasRegistry`). The unknown-id audit reports such a comment as an alias that still works and should be updated (`honored` key in JSON). Unblocks `plans/PLAN_rule_id_package_first_rename.md`.
3. **Retired/renamed id table.** DECIDED: no separate table. `configAliases` is the single source.

## Open verification

- Extension diagnostics and quick fixes not yet rendered in an Extension Development Host (both themes): stale `ignore_for_file` (Warning), unknown id (Information, no fix), stale `// ignore:` (per-id fix first).
- Six `staleIgnores.*` keys in `extension/src/i18n/locales/en.json` need the publish-time locale regeneration.
- Directive text inside string literals is still not detected; the coverage gate keeps such lines.

## Decision

