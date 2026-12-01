# PROPOSAL: Extend stale-ignore detection to `ignore_for_file`, unknown ids, and per-id quick fixes

**Status: Open**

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
