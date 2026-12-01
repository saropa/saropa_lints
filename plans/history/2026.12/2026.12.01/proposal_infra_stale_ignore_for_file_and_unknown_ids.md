# PROPOSAL: Extend stale-ignore detection to `ignore_for_file`, unknown ids, and per-id quick fixes

**Status: Closed (items 1-3 shipped; item 4 and alias decisions remain open, see end)** (items 1-3 implemented and tested 2026-12-01; extension surface unverified visually; item 4 and two follow-ups need a maintainer decision; see "Status 2026-12-01" at the end)

<!-- Status values: Open → Accepted → In Progress → Closed -->

Created: 2026-12-01
Type: Tooling / Infrastructure
Related rules: none (applies to suppressions of any saropa_lints rule)

---

## Summary

`--find-stale-ignores` / `--fix-stale-ignores` judge line-level `// ignore:` comments only. Three gaps remain: `// ignore_for_file:` entries are never judged, ids that are not current rule names (retired, renamed, aliases) are skipped without a message, and there is no per-id diagnostic and quick fix.

---

## Motivation

A downstream package audited 211 (line, rule) suppressions and found 135 stale. Dead suppressions hide later real findings on the same line or file. The audit figure is not broken down by the three gaps below.

A file-wide suppression has a wider reach than a line-level one: a stale `ignore_for_file` entry silences every future finding of that rule in the file. An entry naming a non-existent id suppresses nothing, while reading as if it does.

Existing work, not to be redone: `plans/history/2026.08/2026.08.28/proposal_detect_stale_ignore_comments.md` and `plans/history/2026.08/2026.08.29/stale_ignore_extension_ui.md`.

---

## Current behavior

Established by reading the source at version 17.13.0. Not confirmed by running it.

### 1. `ignore_for_file`

- `lib/src/scan/stale_ignore_detector.dart`, `_parseIgnoreComments`: any line containing `ignore_for_file` is skipped ("deferred to a future enhancement").
- The same file already parses the directive for suppression (`_ignoreForFilePattern`, used by `filterIgnoredDiagnostics`).

### 2. Retired, renamed, and alias ids

- `_parseIgnoreComments` drops every name not in `allSaropaRuleNames` (`tiers.getAllDefinedRules()`). No message is produced.
- Aliases: `configAliases` is consulted for disabling and severity overrides (`isDisabled`, `effectiveSeverity`, and the severity override lookup in `lib/src/saropa_lint_rule.dart`). Ignore-comment matching receives only `code.lowerCaseName` (`_ruleName` in `SaropaDiagnosticReporter`). So `// ignore: <alias>` does not suppress through the reporter's checks, and stale detection does not report it, even though the same alias works in `analysis_options.yaml`.
- Hyphenated spellings: `IgnoreUtils` accepts `rule-name` as well as `rule_name` when suppressing, but the detector compares against underscore names only, so a stale hyphenated entry is skipped.
- A search of `lib/` found no table of removed or renamed rule ids. `plans/PLAN_rule_id_package_first_rename.md` (not started) would rename package-specific ids and so produce such entries in consumer code.

### 3. Per-id diagnostic and quick fix

What exists: `extension/src/stale-ignore-commands.ts` publishes one VS Code diagnostic per stale entry and offers a quick fix.

What is missing:

- The diagnostics appear only after a find command is run. They are not produced by the analyzer, so `dart analyze` and editors other than VS Code do not show them.
- The quick fix runs `--fix-stale-ignores --files <path>`, which removes every stale entry in the file, not the one selected.
- Not a goal to replace: the CLI already prunes only the stale ids from a multi-id comment.

---

## Detection / Behavior

### Should flag

```dart
// ignore_for_file: avoid_print
// STALE: no avoid_print finding anywhere in this file.

// ignore: some_retired_rule_name
final a = 1; // UNKNOWN ID: no rule has this name.

// ignore: prefer_constructor_field_order
class B {} // ALIAS: not honored in comments; suggest the current id.
```

### Should pass

```dart
// ignore_for_file: avoid_print
void main() {
  print('x'); // OK: the file-wide entry still suppresses a finding.
}

// ignore: unused_local_variable
final c = 1; // OK: Dart SDK diagnostic, not ours to judge.
```

### Requested behavior

1. **`ignore_for_file`:** an id is stale when its rule ran, the whole file was covered, and the rule produced no finding anywhere in the file. Prune only that id; delete the line when no id remains.
2. **Unknown ids:** report as a separate category from "stale", with the replacement id when the name is a known alias or a recorded rename. Never auto-delete an unrecognized name: it can belong to the Dart SDK or another plugin. Rewrite alias or renamed ids only where the mapping is exact.
3. **Per-id quick fix:** remove only the selected id from the selected comment. Keep "fix all in file" as a second action.
4. **Analyzer diagnostic (separate decision):** if feasible, report during analysis; otherwise record why it is scan-only.

---

## Proposed Tier

Not a lint rule in the first stage (scan option and extension behavior). If an analyzer diagnostic is added, the tier needs a maintainer decision.

---

## Edge Cases

1. **Fast vs type-resolved scan:** must not call any entry stale without resolution. Keep the current `runStaleIgnoreScan` default and `StaleIgnoreCoverage` gating.
2. **Disabled rule, excluded file, partial scan, rule crash:** keep the entry. For `ignore_for_file`, one uncovered part of the file means "cannot judge".
3. **Hidden finding with no line:** any finding of the rule hidden in the file keeps the file-wide entry.
4. **Line-level and file-wide entries for the same rule:** decide which is redundant; removing both in one pass must not expose a finding.
5. **Multiple ids, mixed categories:** stale, live, unknown, and non-saropa ids on one comment are each handled independently.
6. **Rationale text:** `ignore_for_file` matching in `IgnoreUtils.isIgnoredForFile` matches the rule name anywhere after the colon, including inside a `-- reason`. Judging must not treat prose as an entry. Separately, `_pruneStaleRules` appears to drop the `-- reason` text when the pruned id is the last one in the list; a per-id fix should preserve it.
7. **Alias that is also a current rule name:** the current rule wins.
8. **Doc comments and string literals** containing directive text: not entries.

---

## Alternatives Considered

- **Report every unrecognized name as stale:** rejected, because other analyzers own many ids.
- **Honor aliases in ignore comments:** makes alias entries live instead of reporting them. The Dart analyzer's own ignore handling matches the registered code, so the result could differ between engines. Needs a maintainer decision.

---

## Decision

---

## Implementation Notes

- `lib/src/scan/stale_ignore_detector.dart`: parsing, detection, fixing.
- `lib/src/scan/stale_ignore_probe.dart`: coverage records.
- `bin/scan.dart`: CLI output and JSON (a new category needs a field or version bump).
- `extension/src/stale-ignore-commands.ts`: diagnostics and quick fix.

---

## Commits

---

## Status 2026-12-01

### Claims checked against the code

- Confirmed: `ignore_for_file` lines were skipped by the detector; names outside `allSaropaRuleNames` were dropped silently; comment matching uses `code.lowerCaseName` only (aliases are not honored in comments); the per-file quick fix removed every stale entry in the file; `_pruneStaleRules` dropped `-- reason` when the pruned id was last; `IgnoreUtils.isIgnoredForFile` and `_commentNamesRule` match a name anywhere after the colon, rationale included.
- Not confirmed as a gap: skipping a bare hyphenated id is correct. DCM ids are hyphenated (`avoid-late-keyword`), so a bare `avoid-x` may be another plugin's live suppression. Judging it from saropa findings could delete a live DCM ignore. Hyphenated ids are now judged only with the `saropa_lints/` prefix. Bare ones still count as reporter-honored lines in the coverage check.
- "Rewrite alias ids where the mapping is exact": an unprefixed alias is not an exact mapping. `prefer_foreach` is both an alias here and a Dart SDK lint. Only `saropa_lints/<alias>` is certainly ours.
- Additional bug found and fixed: inline-comment removal used `trimRight()` and dropped the `\r` of CRLF lines.

### Implemented

1. `ignore_for_file` judging (`lib/src/scan/stale_ignore_detector.dart`, `StaleIgnoreCoverage.canJudgeFile` in `stale_ignore_probe.dart`). An entry is stale only when the rule ran, the file was walked to the end, the rule did not throw in the file, no finding of the rule had an unknown position, and the rule reported nothing in the file. The probe already skips `ignore_for_file` suppression, so every finding reaches the list. `StaleIgnore.fileWide` and JSON `scope` mark these entries. The fixer prunes only stale ids and deletes the line when none remain. Line-level and file-wide entries for one rule cannot clash: both require zero findings at their scope.
2. Strict directive parser (`lib/src/scan/ignore_directive_parser.dart`) used for judging and rewriting. It stops at ` --` rationale, skips `type=lint` and prose, skips `///` doc comments, and keeps everything after the id list (rationale, CRLF) verbatim on rewrite.
3. Unknown-id audit (`lib/src/scan/ignore_id_audit.dart`). It is a category separate from stale. It reports `alias` (exact replacement from `configAliases`; current rule names win; aliases claimed by two rules are dropped) and `unknown` (`saropa_lints/<name>` matching no rule, with a closest-name hint). Unprefixed unknown names are not reported (SDK and other plugins). Unprefixed aliases are reported with hedged wording. These ids are never removed and never change the exit code. Output goes to CLI text and the JSON `unknownIgnores` section; the format stays `version: 1` because the change is additive.
4. Per-id fix. The CLI takes `--only-stale-ignore <line>:<rule>`, used with `--files`. In the extension, `saropaLints.fixStaleIgnoreEntry` is the preferred quick fix and "Fix stale ignores in this file" is the second action. Unknown ids appear as Information diagnostics with no fix. File-wide entries have their own message.

Tests: `test/scan/stale_ignore_for_file_test.dart` (new, 22 tests). The existing `stale_ignore_live_test.dart`, `stale_ignore_filter_test.dart`, `scan_cli_args_test.dart` and extension `staleIgnoreCommands.test.ts` all pass. An end-to-end CLI run on a temp project reported the stale file-wide id, the alias and the unknown id, and the targeted fix removed only the picked id while keeping `-- generated`.

### Open

- **Unverified visually:** the extension diagnostics and quick fixes were not rendered in an Extension Development Host. Check both themes: a stale `ignore_for_file` entry (Warning, file-wide wording), an unknown id (Information, no lightbulb fix), and a stale `// ignore:` (two actions, per-id preferred).
- **Locale catalogs:** six new `en.json` keys (`staleIgnores.diagnostic.fileMessage|alias|aliasUnprefixed|unknown|unknownWithSuggestion`, `staleIgnores.quickFix.titleOne`) need the publish-time locale regeneration.
- **Decision: analyzer diagnostic (item 4).** This remains scan-only. Judging needs every rule's findings for the file, including suppressed ones, and positive proof that each rule ran. In the editor, rules can be gated off by tier, runtime tier cap or memory shedding, and the native plugin API offers no ordered post-unit hook. A rule judging other rules' output would therefore report live comments as stale whenever a rule is shed. Adding it needs an engine design decision and a tier.
- **Decision: honor aliases in comments, or auto-rewrite `saropa_lints/<alias>`.** Either change starts hiding findings that are visible today. Both are reported only for now.
- **Not done:** no table of retired or renamed ids exists. A rename with no `configAliases` entry shows only as `unknown` (when prefixed). `plans/PLAN_rule_id_package_first_rename.md` should add aliases for every renamed id. Directive text inside string literals is still not detected; the coverage gate keeps such lines.
- **Reporter over-match (not changed):** `IgnoreUtils` still honors a rule name mentioned in rationale prose. The judging side treats that as an unplaceable hidden finding, so it never deletes a comment because of it. Narrowing the reporter changes suppression behavior and is out of scope here.

---

## Finish Report (2026-12-01)

Items 1-3 (`ignore_for_file` judging, unknown/alias id audit, per-entry removal) shipped in commit `7488e076b`. This document was archived to history with items 4 (analyzer diagnostic) and the alias-honoring decision still open; both are recorded in the "Status 2026-12-01" section above.

- The confirmed gap that renamed rule ids are not honored in ignore comments, and the requirement that every rename carry a `configAliases` entry, are tracked in `plans/PLAN_rule_id_package_first_rename.md` (Back-compat section).
- The changelog entry for this work lives under `## [17.14.1] — Unreleased` (17.14.0 was already published).
- Not verified: the extension diagnostics and quick fixes were never rendered in an Extension Development Host. Six new `en.json` keys await the publish-time locale regeneration.
