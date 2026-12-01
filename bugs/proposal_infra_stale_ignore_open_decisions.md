# PROPOSAL: Stale-ignore follow-ups needing a maintainer decision

**Status: Open**

Created: 2026-12-01
Type: Tooling / Infrastructure
Source: `plans/history/2026.12/2026.12.01/proposal_infra_stale_ignore_for_file_and_unknown_ids.md` (items 1-3 shipped in `7488e076b`)

---

## Open decisions

1. **Analyzer diagnostic for stale ignores.** Scan-only today. In the editor, rules can be shed by tier, the runtime tier cap or memory pressure, and the native plugin API has no ordered post-unit hook. A rule judging other rules' output would report live comments as stale whenever a rule is shed. Needs an engine design decision and a tier.
2. **Aliases in ignore comments.** Choose one: (a) honor `configAliases` in `// ignore:` comments, or (b) auto-rewrite `saropa_lints/<alias>`. Either starts hiding findings that are visible today. Both are only reported now. Blocks `plans/PLAN_rule_id_package_first_rename.md`.
3. **Retired/renamed id table.** None exists. Every rename must carry a `configAliases` entry (rename plan, Back-compat section).

## Open verification

- Extension diagnostics and quick fixes not yet rendered in an Extension Development Host (both themes): stale `ignore_for_file` (Warning), unknown id (Information, no fix), stale `// ignore:` (per-id fix first).
- Six `staleIgnores.*` keys in `extension/src/i18n/locales/en.json` need the publish-time locale regeneration.
- Directive text inside string literals is still not detected; the coverage gate keeps such lines.

## Decision

