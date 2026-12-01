# Plan: package API diff, usage counts, and a public contract

**Status:** Draft, awaiting consumer answers. Nothing built.
**Created:** 2026-12-01
**Consumer handover:** [HANDOVER_package_api_diff_and_usage.md](HANDOVER_package_api_diff_and_usage.md)

## 1. Goal

Answer three questions per dependency, from facts rather than changelog wording:

1. What changed between the version the user last reviewed and the version installed or available?
2. How much of the package does the project use, and where?
3. Which of those changes matter to this project?

Publish the answers in a form other Saropa packages can read, starting with `saropa_dart_utils`.

This takes up two items deferred in
[PACKAGE_FEATURE_INVENTORY_REPORT_PLAN.md](history/2026.08/2026.08.07/PACKAGE_FEATURE_INVENTORY_REPORT_PLAN.md)
section 6: public-API extraction and resolved-reference usage counting.

## 2. Current state

Paths are under `extension/src/vibrancy/`.

| Fact | Where |
|---|---|
| Opportunities are mined from the whole changelog history, with no version bounds | `services/opportunity-scan.ts:34-46` |
| Only `added` and `changed` bullets count | `services/changelog-opportunities.ts:107-109` |
| A constraint that allows the latest version yields `up-to-date` and no delta changelog, even if the lockfile is older | `services/changelog-service.ts:242-249` |
| Usage is textual name matching | `services/import-scanner.ts:119-197` (from survey, not re-checked) |
| Cards show 8 bullets | `views/opportunities-html.ts:189` |
| No seen, dismissed or done state for opportunities | survey of `extension/src/vibrancy/` |

Existing Dart pieces to reuse:

- `lib/src/cli/project_vibrancy_resolved_usage.dart:73` resolves references through the analyzer
  element model, and returns a `fullyResolved` flag so an untrustworthy zero is never reported as zero.
- `bin/saropa_lints.dart:59-81` is the subcommand dispatcher.
- `pubspec.yaml:100` constrains `analyzer` to `>=13.0.0 <15.0.0`.

## 3. Design

### 3.1 Public API extraction

- Input: a package name, version and source directory. The installed version comes from
  `.dart_tool/package_config.json`. Another version comes from the pub cache, or a pub.dev archive
  downloaded into its own empty directory. Downloaded code is parsed, never run.
- Surface: everything exported by the libraries under `lib/`, excluding `lib/src/`, following
  `export` with `show` and `hide`.
- Per declaration: kind, qualified name, parameters (name, type, required, named, default value
  source), return or declared type, supertypes, deprecation message, doc comment summary, exporting
  libraries.
- Identity: public library plus qualified name, never the declaring file, so a file move inside
  `lib/src/` is not reported as a removal and an addition.
- Result is immutable per `package@version`; cache it by version and tool version.
- Unresolved parsing may be enough for declarations. The prototype settles this (inferred types and
  re-exports from other packages are the risk).

### 3.2 API diff

Change kinds: `added`, `removed`, `deprecated`, `signatureChanged`, `defaultChanged`,
`parameterAdded`, `parameterRemoved`. A required parameter added, a removal, and a narrowed type are
marked `breaking: true`. Renames are reported as removed plus added unless a deprecation message names
the replacement.

Limit: changes inside method bodies are invisible to this comparison.

### 3.3 Changelog as explanation

- Bullets in the reviewed-to-target range attach to a diff item when they name it.
- Bullets that match no item are kept. They are the only source for behavior changes and fixes.
- A change in the diff with no bullet is still listed.
- A package with no changelog still gets a diff.

Parser defects to fix:

- [ ] Wrapped bullets lose every line after the first (`services/changelog-opportunities.ts:131-152, 181-186`).
- [ ] Behavior changes worded "Uses", "Exposes", "Extends", "Makes" fall to `other` (`:79-88`). Add a `behavior` category.
- [ ] No `breaking` category; a "Breaking changes" heading matches `chang` and reads as adoptable (`:63-70`).
- [ ] An inline bold label such as `**BREAKING**:` is stripped before classification (`:185`).
- [ ] Documentation-only bullets ("Moves the localization instructions") count as `changed` (`:87`).
- [ ] Numbered lists are ignored (`:182`).
- [ ] The pub.dev fallback strips `<code>` and `<h3>`, losing names and sections (`services/pubdev-changelog.ts`; from survey, not re-checked).
- [ ] Repository names containing a dot are cut at the dot (`services/github-api.ts:39-43`; from survey, not re-checked).
- [ ] The 8-bullet card limit gives no "more" count (`views/opportunities-html.ts:189`).

### 3.4 Usage counts

One resolved pass over the project; each reference is attributed through its element's library.

| Count | Meaning |
|---|---|
| Importing files | Spread |
| APIs used of APIs available | Breadth |
| References | Weight |
| References per API, with locations | Drill-down |

Rules:

- Units are classes, top-level declarations and members. Named parameters are counted separately.
- Application, test and generated code are counted separately; generated code is excluded from totals.
- A re-export is credited to the package imported, with the declaring package recorded.
- Subclassing, overriding, implicit constructors and extension members count as use.
- Only direct dependencies in the first version.
- Counts are shown as counts. A low percentage is not a warning.
- If any file fails to resolve, the package result carries `complete: false` and zero is displayed as
  unknown.

Limits: dependencies must be fetched; packages used only by code generation, assets or native setup
can show zero; resolving a large project costs far more time and memory than the text search. Run in
the background with progress, cache per file content hash, and follow the existing memory guards.

### 3.5 Last-reviewed version

- Stored per project and package: `reviewedVersion`, plus dismissed and done item ids.
- First run baseline: the package's previous version in the git history of `pubspec.lock`. Without
  one, the installed version (nothing reported as just installed).
- "Mark reviewed" sets `reviewedVersion` to the installed version.
- Two ranges are always separate: **Just installed** (reviewed to installed) and **Available**
  (installed to latest).

### 3.6 How users are advised

Unused APIs are never listed as a set. Only changes after `reviewedVersion` are candidates, so a
package with 1,700 unused APIs contributes nothing for the ones that were there before.

| Tier | Content | Shown |
|---|---|---|
| 1. Check | Removed, deprecated or changed APIs the project uses; behavior and breaking bullets of used packages | All, never capped |
| 2. New on what you use | New members and parameters on classes the project references, ordered by reference count | Capped |
| 3. Replacements | New APIs a deprecation message or changelog bullet names as the replacement for something used | Capped, shares the tier 2 cap |
| 4. Also new | New types the project has no tie to | Count only; expand to see |

- Cap: 5 items per package across tiers 2 and 3, with an exact "N more" count.
- New parameters and members are grouped by class.
- Each item: Done, Dismiss, Show where I use this, Write report.
- Done is set automatically when the usage pass finds the new API in use, including a named argument
  such as `Tooltip(showOnFocus: true)`.
- Dismissed items stay dismissed across rescans.
- Fixes are collapsed under a count.

### 3.7 Surfaces

Extension:

- A **What's New** sidebar entry with an unreviewed count.
- After a lockfile change, one notification with an **Open** button.
- A reading list grouped by package, not a table. States: not scanned, scanning with progress,
  nothing new, partial resolution, feature disabled.
- All strings through `l10n()`.

CLI (`dart run saropa_lints package-api <command>`):

| Command | Does |
|---|---|
| `usage` | Writes `usage.json` |
| `diff <package> [--from V] [--to V]` | Writes one diff file |
| `whats-new` | Prints the tiered list; `--json` for machines |
| `review <package>` | Marks the installed version reviewed |
| `dismiss <item-id>`, `done <item-id>` | Item state |

The extension runs the CLI and renders its files. It does not compute results itself.

## 4. Public contract for other Saropa packages

### 4.1 Recommendation

**Versioned JSON files plus the CLI.** Not a Dart library API in the first version.

| | JSON files and CLI | Dart library |
|---|---|---|
| Consumer dependency | None; `dart:convert` | `saropa_lints`, with `analyzer`, `analyzer_plugin` and their version bounds |
| Non-Dart consumers (extensions) | Yes | No |
| Cost of reading | Read a file | Runs analysis in the consumer's process |
| Compatibility | One schema version | Every exported Dart type |
| Weakness | Can be stale; no static types | Version conflicts |

If a Dart consumer later needs types, add a model-only package with no analyzer dependency.

### 4.2 What `saropa_dart_utils` has and needs

Its scanner (`tool/suggest_saropa_utils.dart`, logic in `tool/suggest_saropa_utils_lib.dart`) reads
files as text, matches regular expressions, and prints `{path, line, snippet, message}`. It is run
from that repository, not published as an executable. No written plan for further scanning work was
found there; the needs below are derived from the existing scanner and are unconfirmed.

| Need | Supplied by |
|---|---|
| Does this project depend on `saropa_dart_utils`, and which version | `usage.json` package entry |
| Which of its utilities are already used, how often and where | `usage.json` `apis[]` |
| Utilities new since the reviewed version | its diff file |
| Not suggesting what is deprecated or absent in the installed version | diff and installed version |
| One output shape the extension can show beside other findings | open decision 5 |

Not supplied: the static types of arbitrary expressions in the user's code, which type-aware pattern
detection needs. That is the lint rule pack route its integration guide calls R5
(`plans/guides/SAROPA_SUITE_INTEGRATION.md` there), not this contract.

### 4.3 Files

Under the project's `.saropa/package_api/`:

- `index.json`: lists the other files.
- `usage.json`: usage counts.
- `diff/<package>@<from>..<to>.json`: one per version pair.
- `review.json`: reviewed versions and item state. Written only through the CLI.

`usage.json` (illustrative values):

```json
{
  "schema": "saropa.package-usage",
  "schemaVersion": "1.0",
  "generator": { "name": "saropa_lints", "version": "x.y.z" },
  "generatedAt": "2026-12-01T15:04:05Z",
  "inputs": {
    "pubspecLockSha256": "…",
    "sourceDigestSha256": "…",
    "roots": ["lib", "bin", "test"]
  },
  "packages": [
    {
      "name": "material_ui",
      "version": "1.12.0",
      "dependency": "direct",
      "complete": true,
      "importingFiles": 3,
      "apisAvailable": 4,
      "apisUsed": 1,
      "references": 2,
      "apis": [
        {
          "id": "package:material_ui/material_ui.dart#Tooltip",
          "kind": "class",
          "references": { "app": 2, "test": 0 },
          "namedArguments": { "message": 2 },
          "locations": [
            { "path": "lib/a.dart", "line": 12, "column": 5 },
            { "path": "lib/b.dart", "line": 40, "column": 9 }
          ]
        }
      ]
    }
  ]
}
```

Diff file (illustrative):

```json
{
  "schema": "saropa.package-api-diff",
  "schemaVersion": "1.0",
  "generator": { "name": "saropa_lints", "version": "x.y.z" },
  "package": "material_ui",
  "from": "1.11.0",
  "to": "1.12.0",
  "changes": [
    {
      "id": "package:material_ui/material_ui.dart#Tooltip(showOnFocus:)",
      "kind": "parameterAdded",
      "breaking": false,
      "changelog": ["Adds Tooltip.showOnFocus and TooltipThemeData.showOnFocus …"]
    }
  ],
  "unmatchedChangelog": [
    { "version": "1.12.0", "category": "behavior", "text": "Uses ColorScheme.scrim …" }
  ]
}
```

### 4.4 Versioning rules

- `schemaVersion` is `major.minor`, independent of the package version.
- Minor adds fields or enum values. Consumers ignore unknown fields and treat unknown enum values as
  other.
- Major removes or changes meaning. Consumers refuse an unknown major and say so.
- The schema is documented in `doc/`, with sample files checked in and a test that the producer's
  output matches them.
- Paths are project-relative with forward slashes.
- Writes are atomic: temporary file, then rename.

### 4.5 Staleness rules

- `usage.json` is stale when the `pubspec.lock` hash or the source digest differs.
- A diff file is stale only when the generator's schema or extraction version changes; published
  versions do not change.
- `whats-new --json` reports `stale: true` rather than silently returning old results.
- A consumer that finds a missing or stale file names the command to run. It does not start the
  analysis itself.

## 5. Work items

### Prototype (gate for everything after)

Throwaway code in `d:\tmp\`. `D:\src\contacts` is read only: no `pub get`, no files written there.
Ask before the run if it takes more than a few minutes, and check free memory first.

- [ ] Obtain `material_ui` 1.11.0 and 1.12.0 sources (presence in the local pub cache is unverified).
- [ ] Extract both surfaces and diff them.
- [ ] Attach the 1.11.1 and 1.12.0 changelog bullets.
- [ ] Count `material_ui` usage in contacts.
- [ ] Record time, peak memory and unresolved file count.

Pass criteria, all required:

- [ ] The diff lists `showOnFocus` on `Tooltip` and `TooltipThemeData`, and `hoverDuration` on `TableRowInkWell`.
- [ ] Every item in the diff is confirmed as a real change by reading both sources; zero false items.
- [ ] The scrim default change appears, from the diff or from the changelog as `behavior`.
- [ ] The documentation-move bullet produces no API item.
- [ ] Resolved counts for `Tooltip`, `TooltipThemeData` and `DataTable` match a hand check, with every difference explained.
- [ ] Time and memory are recorded and accepted by the maintainer.

### Build, in order

- [ ] Surface model and extractor, with fixture packages as tests.
- [ ] Differ, one test per change kind, plus a file-move case that reports nothing.
- [ ] Changelog parser fixes (section 3.3), one test each.
- [ ] Resolved usage counter with the counting rules.
- [ ] JSON contract, sample files, schema document, contract test.
- [ ] `package-api` CLI commands.
- [ ] Review state and first-run baseline.
- [ ] Tiering and caps.
- [ ] What's New view, notification, localization keys.
- [ ] Retire the full-history opportunity cards and the score they feed.
- [ ] Confirm the contract with `saropa_dart_utils` (file the request in its `bugs/`).
- [ ] CHANGELOG, README and CODEBASE_INDEX entries.

## 6. Verification

- Scoped `dart test` for extractor, differ, counter, contract and CLI.
- Scoped mocha and both TypeScript typechecks for the extension.
- A real run on contacts and on `saropa_dart_utils`, with memory recorded.
- The extension view is unverified until `npm run compile`, an Extension Development Host reload, and
  a screenshot in `bugs/`, in light and dark themes and at about 380px width.

## 7. Open decisions

| # | Question | Recommendation |
|---|---|---|
| 1 | Contract form | JSON files plus CLI |
| 2 | Is `review.json` committed or per machine? | Per machine by default; document how to commit it |
| 3 | Cap per package for tiers 2 and 3 | 5 |
| 4 | Build the extractor, or depend on `dart_apitool` (not evaluated)? | Build; revisit if the prototype shows the extractor is the hard part. A dependency needs approval |
| 5 | Should suggestion output share the Saropa Diagnostic Envelope? | Not for usage and diff data, which are not diagnostics. Revisit for suggestions |
| 6 | Count transitive dependencies? | No in the first version |
| 7 | Count `dart:` and Flutter SDK libraries? | Flutter yes (it ships breaking changes); `dart:` later |
| 8 | Record every usage location, or cap? | Every location; file size is measured in the prototype |
| 9 | Run usage analysis automatically? | After a lockfile change only for changed packages; full recount on request |
