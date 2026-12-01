# Plan: package API diff, usage counts, and a public contract

**Status:** Draft, waiting on the maintainer's decisions (section 8). `saropa_dart_utils` has answered
three rounds (2026-12-01, folded in); no other consumer has been asked. Nothing built.
**Created:** 2026-12-01
**Consumer handover:** [HANDOVER_package_api_diff_and_usage.md](HANDOVER_package_api_diff_and_usage.md)

## 1. Goal

Answer three questions per dependency, from facts rather than changelog wording:

1. What changed between the version the user last reviewed and the version installed or available?
2. How much of the package does the project use, and where?
3. Which of those changes matter to this project?

Publish the answers in a form other Saropa packages can read, starting with `saropa_dart_utils`.

Requirement: package opportunities stay in `saropa_lints`, and the two projects interoperate through
APIs (section 4.7).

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
- Identity (the API id): `<public library URI>#<qualified name>`, never the declaring file, so a file
  move is not reported as a removal and an addition. When several libraries export one declaration,
  the id uses:
  1. `package:<name>/<name>.dart`, if it exports the declaration;
  2. otherwise the exporting library with the fewest path segments, ties broken alphabetically.
- Every exporting library is recorded in `libraries`, so a consumer can match on any of them. Two
  versions hold the same declaration when kind and qualified name match and their `libraries` sets
  intersect; adding a declaration to the main library changes its id, which is then not a removal.
- `declaredIn` (file path) is never part of the id; consumers that key by file read it.
- Parts belong to their parent library. Conditional imports and exports are read for the default and
  `dart.library.io` branches (unverified that this is enough; the prototype notes any it meets).
- Result is immutable per `package@version`; cache it by version and tool version.
- Unresolved parsing may be enough for declarations. The prototype settles this (inferred types and
  re-exports from other packages are the risk).

### 3.2 API diff

Change kinds: `added`, `removed`, `deprecated`, `signatureChanged`, `defaultChanged`,
`parameterAdded`, `parameterRemoved`. A required parameter added, a removal, and a narrowed type are
marked `breaking: true`. Renames are reported as removed plus added unless a deprecation message names
the replacement.

Limit: changes inside method bodies are invisible to this comparison.

#### First version of an API (`since`)

Comparing two versions that are not adjacent cannot say which release added an API. So the diff
extracts every published stable release from `from` to `to` (each cached per version) and records the
first release of the API's current continuous presence.

```json
"since": { "version": "1.12.0", "after": "1.11.1", "exact": true }
```

- `exact: true`: `after` is the release immediately before `version`, and the API is absent from it.
- `exact: false`: a release in between could not be obtained, or walking was switched off
  (`--no-walk`). The API appeared after `after` and no later than `version`.
- An API already present in `from` has no `since`; run the diff from an older version to get it.
- Only published releases count. Unreleased commits and git tags are not read.
- `deprecatedSince` has the same shape. `deprecation.message` is the annotation text verbatim, or
  null for a bare `@deprecated`. A replacement named inside it is not parsed into a field.

Whether an API exists in the installed version does not need `since`: look the id up in that
version's surface file (section 4.3).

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
| `surface <package> [--version V]` | Writes one surface file |
| `diff <package> [--from V] [--to V] [--no-walk]` | Writes one diff file |
| `status` | Says which files are missing or stale, why, and which command fixes it |
| `whats-new` | Prints the tiered list; `--json` for machines |
| `review <package>` | Marks the installed version reviewed |
| `dismiss <item-id>`, `done <item-id>` | Item state |

Every command takes `--format json` and `--progress jsonl` (JSON lines on stderr). Exit codes: 0 done,
2 error, 75 another `package-api` run holds the lock; 1 is reserved and unused, because these
commands report facts, not findings.

The producer runs on the user's Dart through the project's `saropa_lints` dependency, so it needs
Dart `>=3.11.0` (`pubspec.yaml`, `environment.sdk`). Consumers only read files and are not bound by
that.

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

It has a scanner package, `tool/scanner` (`saropa_scan` 0.1.0, not published), and a VS Code
extension, on branch `claude/dart-utils-code-scanner-xlqe4r`, not on main. It finds hand-written
code that a `saropa_dart_utils` call replaces, and repeated code. It writes its own output
(`.saropa_scan/last_run.json`; `scan --format json|sarif|md|html`) and confirms receiver types with
its own analyzer layer (`scan --resolve`).

It pins `analyzer ^7.0.0` and `_fe_analyzer_shared 85.0.0` (`tool/scanner/pubspec.yaml`). This
repository requires `analyzer >=13 <15`, so the two cannot share a Dart dependency graph: a Dart
library API would not work for this consumer.

Our files are an **optional input**. The scanner must work without them.

They key members by `declaredIn` plus qualified name and match extension members by their `on` type.

Confirmed in their second response (2026-12-01):

- The id rule is accepted.
- To decide whether a utility exists they read the installed version's surface file. Their own
  heuristic `since` is only a marked fallback; our exact `since` feeds "needs upgrade to >= x".
- They need the installed-to-latest diff only: no surfaces or `since` for releases older than the
  installed one.
- Their example of what better data fixes: `list.orDefault` firing on `String` receivers, and no
  knowledge of which version added a utility.
- Envelope for their findings: source `saropa_dart_utils`, file `saropa_dart_utils.json` (nothing
  writes it yet).
- Their scanner returns exit 75 itself (`governor/options.dart`, usage table in `cli.dart`).

| Need | Supplied by |
|---|---|
| Which of its utilities the project uses: count, named arguments, file, line, column, app or test | `usage.json` `apis[]` |
| Whether a utility exists in the installed version | surface file for the installed version |
| First version and deprecation of a utility | diff file `since`, `deprecatedSince`, `deprecation.message` |
| Installed version of `saropa_dart_utils` | its own `pubspec.lock` read; also in `usage.json` |

Not needed from this contract: `dart:` usage (it detects those idioms itself), static types of user
expressions, and the table of which utility replaces which pattern, which it owns.

Facts about its public libraries, checked on its main branch:

- `lib/saropa_dart_utils.dart` does **not** export every public declaration. It hides `median`
  (`stats/robust_stats_utils.dart`), `percentile` (`stats/percentile_rank_utils.dart`),
  `extractFirstCodeBlock` (`string/markdown_snippet_utils.dart`), `termFrequencies`
  (`string/keyphrase_utils.dart`) and `VoidCallback` (`async/throttle_utils.dart`). A different
  declaration with each of those names is exported from another file.
- Some files outside `lib/src/` are only imported, never exported: `html/html_entity_data.dart` and
  the `base64/gzip_codec_*` files. They are public libraries by path.
- Under the id rule in 3.1, the hidden declarations get their own file library, for example
  `package:saropa_dart_utils/stats/robust_stats_utils.dart#median`.

Showing its findings inside the Saropa Lints extension is later work, outside this plan. The
extension currently reads only `advisor.json` and `log-capture.json`
(`extension/src/suite/siblingEnvelopes.ts:28-33`) and types its own envelope source as `'lints'`
(`extension/src/suite/envelope.ts:69`), so a new source needs a change here.

### 4.3 Files

Under the project's `.saropa/package_api/`:

- `index.json`: lists the other files.
- `usage.json`: usage counts.
- `surface/<package>@<version>.json`: every public declaration of one version (section 4.3.1).
  Written for installed versions of direct dependencies.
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
            { "path": "lib/a.dart", "line": 12, "column": 5, "scope": "app", "namedArguments": ["message"] },
            { "path": "lib/b.dart", "line": 40, "column": 9, "scope": "app", "namedArguments": ["message"] }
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
      "libraries": ["package:material_ui/material_ui.dart"],
      "breaking": false,
      "since": { "version": "1.12.0", "after": "1.11.1", "exact": true },
      "changelog": ["Adds Tooltip.showOnFocus and TooltipThemeData.showOnFocus …"]
    }
  ],
  "unmatchedChangelog": [
    { "version": "1.12.0", "category": "behavior", "text": "Uses ColorScheme.scrim …" }
  ]
}
```

#### 4.3.1 Surface file

One entry per public declaration, members included:

| Field | Content |
|---|---|
| `id`, `libraries` | Section 3.1 |
| `kind` | `class`, `mixin`, `enum`, `extension`, `extensionType`, `typedef`, `function`, `getter`, `setter`, `method`, `constructor`, `field`, `variable` |
| `declaredIn` | Package-relative file path of the declaration |
| `static` | Members only. A static extension member is called on the extension name and has no receiver |
| `typeParameters` | `name` and `bound` (null if none), for the declaration itself |
| `parameters`, `type` | Parameters as in 3.1; return or declared type |
| `extensionOn` | Extensions and their members only: the extension's type parameters and its `on` type |
| `deprecation` | `message` verbatim, or the field is null |

A type reference (`extensionOn.type`) carries `display` (source form), `element` (`<library>#<name>`,
null for a type parameter, function type or record), `nullable` and `typeArguments` (same shape).
Unnamed extensions are not visible outside their library and are not listed. `element` needs
resolved types; if unresolved parsing cannot supply it, the extractor resolves.

```json
{
  "id": "package:example/example.dart#NumListExtensions.total",
  "kind": "getter",
  "libraries": ["package:example/example.dart"],
  "declaredIn": "lib/list/num_list_extensions.dart",
  "static": false,
  "type": "T",
  "typeParameters": [],
  "parameters": [],
  "extensionOn": {
    "typeParameters": [{ "name": "T", "bound": "num" }],
    "type": {
      "display": "List<T>?",
      "element": "dart:core#List",
      "nullable": true,
      "typeArguments": [
        { "display": "T", "element": null, "nullable": false, "typeArguments": [] }
      ]
    }
  },
  "deprecation": null
}
```

The file has the same `schema` (`saropa.package-api-surface`), `schemaVersion`, `generator`,
`package` and `version` header as the others.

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
- Surface and diff files are stale only when the generator's schema or extraction version changes;
  published versions do not change. A diff with `exact: false` entries may be regenerated.
- `whats-new --json` reports `stale: true` rather than silently returning old results.
- A consumer that finds a missing or stale file names the command to run. It does not start the
  analysis itself.
- Every file is optional to a consumer: absence reduces what it can say, never whether it runs.

### 4.6 Machine slot shared with `saropa_scan` (proposed, open decision 11)

Purpose: one heavy analysis at a time across both tools. `saropa_lints` has no cross-process scan
lock today (no file lock found in `bin/`, `lib/` or `extension/src/`); the extension only serializes
within one window (`extension/src/accepted-findings-commands.ts:44`,
`extension/src/scanOnSave/scanOnSaveController.ts:755-756`).

The protocol copies theirs (`tool/scanner/lib/src/governor/lease.dart` and `platform.dart`, commit
`71e0801` on their scanner branch), with a neutral directory they would have to adopt.

| Item | Rule |
|---|---|
| Directory | Windows `%LOCALAPPDATA%\saropa\slots`; macOS `~/Library/Caches/saropa/slots`; Linux `$XDG_CACHE_HOME/saropa/slots`, else `~/.cache/saropa/slots`. `SAROPA_SLOTS_DIR` overrides, honored by both |
| Slot | `slot-0.lock`, created exclusively; `slot-0.lock.hb` heartbeat; `slot-0.lock.guard` while recovering |
| Lock content | JSON: `pid`, `startedAt` (UTC ISO 8601), `command`, `token`, optional `procStart` (Linux), `fingerprint`, `root` |
| Heartbeat | Rewrite `.hb` every 3 s, from an isolate so a busy main isolate does not look dead |
| Stale | pid not running; pid reused (Linux start time); `.hb` modified over 30 s ago; or unreadable lock over 5 s old |
| Recovery | Create the guard exclusively, re-read, delete only if still stale with the same token, create, delete guard. A guard over 10 s old is abandoned |
| Release | Delete only if `token` is still ours |
| Waiting | Poll every 500 ms; default 60 s, then exit 75. `--lock wait` (default), `fail` (75 at once), `off` |
| Order | Own project lock (`.saropa/package_api/.lock`) first, then the slot; release the project lock if the slot is not obtained |

- Taken by `usage`, `surface` and `diff` only. Lint scans do not take it.
- `saropa_lints` uses `slot-0` only. Their `--max-concurrent-scans` above 1 adds slots and opts out of
  one-at-a-time.
- Known gaps in the copied design: after a machine sleeps, a live holder can look stale for one
  heartbeat; and a holder whose slot was recovered keeps rewriting `.hb`, because the writer does not
  check the token (ours must; see below). `procStart` guards pid reuse on Linux only.
- Unverified: behavior on Windows and macOS, and two real processes contending end to end.

Their third response (2026-12-01):

- They would move to this directory and `SAROPA_SLOTS_DIR`, keep the lease format and stale rules, and
  take `slot-0` for a whole scan, **only if decision 11 is approved**. They will not build before that.
- Heartbeat bug (writer does not check the token): fixed. Verified at `b317d62`: both writers call
  `_lockTokenMatches` (`tool/scanner/lib/src/governor/lease.dart`), and
  `tool/scanner/test/governor/heartbeat_token_test.dart` exists. Our writer must do the same.
- Wait message: verified at `b317d62` to name the holder's pid, command and start time
  (`governor_core.dart`). Ours does the same.
- The lease JSON fields are the same at `71e0801` and `b317d62`.
- Their analyzer detector treats `package-api` as a busy analyzer on purpose. With the slot approved
  they would exclude it, so one run is not counted twice. Not changed.
- Test results are reported by them; none were run here.

### 4.7 Interoperability (requirement)

Package opportunities stay in `saropa_lints`. The two projects interoperate through APIs, both
directions, by two routes. A Dart library API is ruled out (analyzer version conflict).

| Route | `saropa_lints` to `saropa_dart_utils` | `saropa_dart_utils` to `saropa_lints` |
|---|---|---|
| Outside VS Code | JSON files and `package-api` CLI (4.1-4.5) | `saropa_scan scan --format json` and `.saropa_scan/last_run.json` |
| Inside VS Code | `packages` API on the `saropa.saropa-lints` extension | their `ScannerApi` on `saropa.saropa-utils` |

#### Exposed: `SaropaLintsApi.packages`

`activate()` already returns `SaropaLintsApi` with `apiVersion: 1` (`extension/src/api.ts:62-68`,
`extension/src/extension.ts:3542`). Add one member; adding a member does not change that number.

```ts
interface SaropaPackagesApi {
  readonly apiVersion: 1;
  getStatus(root?: string): Promise<PackageDataStatus>;
  getUsage(options?: { root?: string; package?: string }): Promise<PackageUsageFile | undefined>;
  getSurface(pkg: string, options?: { root?: string; version?: string }): Promise<PackageSurfaceFile | undefined>;
  getDiff(pkg: string, options?: { root?: string; from?: string; to?: string }): Promise<PackageDiffFile | undefined>;
  refresh(options?: { root?: string; packages?: string[] }): Promise<boolean>;
  readonly onDidChange: vscode.Event<PackageDataChange>;
}

interface PackageDataStatus {
  state: 'ready' | 'stale' | 'missing' | 'running' | 'unsupported';
  /** Why, and the command that fixes it, when not ready. */
  reason?: string;
  command?: string;
}

interface PackageDataChange {
  root: string;
  kind: 'usage' | 'surface' | 'diff';
  package?: string;
}
```

- The file types are the JSON schemas of 4.3 as plain data, with their `schemaVersion`.
- `root` is a workspace folder path; omitted means the folder the extension is already using.
- Defaults: `version` is the installed one; `from` installed, `to` latest.
- `get*` only reads files and returns `undefined` when there is none. `refresh` runs the CLI; a
  consumer calls it only from an explicit user action. It resolves false on failure, a held lock or an
  untrusted workspace.
- `onDidChange` fires after the files change, whoever ran the command.
- `unsupported`: the project's `saropa_lints` dependency has no `package-api` command.

#### Consumed: their `ScannerApi`

Read at commit `9eab7ff` on their branch, optional fields re-read at `b317d62`,
`extension/src/api/api-types.ts`: `apiVersion: 1`, `getVersion`, `getFindings(filter?)`, `getSummary`,
`runScan(options?)`, `getUtilsVersionInfo`, `onDidChange`. `ScannerFinding` carries `id`, `kind`,
`ruleId`, workspace-relative `file`, 1-based range, `severity`, `message`, `confidence`, `fixable`,
`fixSafety`, `clusterId`, optional `needsUpgrade`, optional `root`.

- Found with `vscode.extensions.getExtension('saropa.saropa-utils')`; activated only when our package
  view needs it. No `extensionDependencies`; the types are copied structurally.
- Used for: findings beside `saropa_dart_utils` in the package view, opened through their
  `saropaUtils.revealFinding` and `saropaUtils.fixFinding` commands with `{ id }`. `runScan` is called
  only from an explicit user action. We refresh on `onDidChange`.

Agreed in their third response (2026-12-01): they consume `exports.packages` only if present, with no
hard dependency, and call `refresh` only from a user action. Verified at `b317d62`:

- `ScannerFinding` has optional `needsUpgrade?: { minVersion: string }`; `apiVersion` stays 1
  (`extension/src/api/api-types.ts`, `scanner-api.ts`).
- CLI findings carry `needsUpgrade: {minVersion}` plus `fix.requiresUpgrade: true`
  (`tool/scanner/lib/src/pipeline.dart:206-212`), and the summary carries a `needsUpgrade` count
  (`report/report.dart`).
- Findings carry an optional absolute `root`. With no `root`, `file` is relative to the first workspace
  folder (their statement).
- `getUtilsVersionInfo()` stays an optional addition.

Their CLI document carries `version: 1` (`tool/scanner/lib/src/report/report.dart:88`) with additive
changes only. They plan to add `schemaVersion: 1` beside it (not done): accept either key. That
`.saropa_scan/last_run.json` is the same document as `scan --format json` is unverified, so the reader
checks the version key and ignores a file without it.

Unverified by their account and ours: any of this against real surface or usage files; the slot on
Windows and macOS; the compiled `scan` returning 75 under real contention.

#### Version negotiation and absence

| Case | Behavior, both sides |
|---|---|
| Other extension not installed or disabled | Hide the section; no notification; everything else works |
| Activation throws, or no exports | Treat as absent; one line in the output channel |
| Exports without the member (older `saropa_lints` has no `packages`) | Treat as absent |
| Optional member missing (older `ScannerApi` without `getUtilsVersionInfo`) | Check `typeof` before calling; omit that detail |
| `apiVersion` higher than known | Do not call; say once that the other extension is newer |
| Unknown `schemaVersion` major in a payload | Refuse it and say so (4.4) |
| Installed or enabled later | Re-check on `vscode.extensions.onDidChange` |

Additive changes keep `apiVersion`; removing a member or changing a meaning raises it.

## 5. Work items

### Prototype (gate for everything after)

Throwaway code in `d:\tmp\`. `D:\src\contacts` is read only: no `pub get`, no files written there.
Ask before the run if it takes more than a few minutes, and check free memory first.

- [ ] Obtain `material_ui` 1.11.0 and 1.12.0 sources (presence in the local pub cache is unverified).
- [ ] Extract both surfaces and diff them.
- [ ] Attach the 1.11.1 and 1.12.0 changelog bullets.
- [ ] Count `material_ui` usage in contacts.
- [ ] Record time, peak memory and unresolved file count.
- [ ] Record the download size and time of walking the intermediate releases.

Pass criteria, all required:

- [ ] The diff lists `showOnFocus` on `Tooltip` and `TooltipThemeData`, and `hoverDuration` on `TableRowInkWell`.
- [ ] Every item in the diff is confirmed as a real change by reading both sources; zero false items.
- [ ] The scrim default change appears, from the diff or from the changelog as `behavior`.
- [ ] The documentation-move bullet produces no API item.
- [ ] `showOnFocus` and `hoverDuration` report `since` 1.12.0 with `exact: true`, after walking 1.11.1.
- [ ] Resolved counts for `Tooltip`, `TooltipThemeData` and `DataTable` match a hand check, with every difference explained.
- [ ] Time and memory are recorded and accepted by the maintainer.

### Build, in order

- [ ] Surface model and extractor, with fixture packages as tests.
- [ ] Differ, one test per change kind, plus a file-move case that reports nothing.
- [ ] API id rule: tests for multiple exporting libraries, `hide`, and a declaration later added to the main library.
- [ ] `since` walk: exact, bounded, and removed-then-re-added cases.
- [ ] Changelog parser fixes (section 3.3), one test each.
- [ ] Resolved usage counter with the counting rules.
- [ ] JSON contract, sample files, schema document, contract test.
- [ ] `package-api` CLI commands.
- [ ] Surface `extensionOn`, `static` and type parameters, tested with generic, nullable and static extension members.
- [ ] Machine slot (section 4.6), if decision 11 is approved, with a two-process contention test.
- [ ] `SaropaLintsApi.packages` with its types, `onDidChange` and extension README entry.
- [ ] `ScannerApi` consumer: findings in the package view, reveal and fix, refresh on change.
- [ ] Interop tests for every row of the negotiation table (4.7), with stand-in APIs.
- [ ] Read their findings outside VS Code (`last_run.json`), keyed on `version` or `schemaVersion`, after
      checking it matches `scan --format json`.
- [ ] Review state and first-run baseline.
- [ ] Tiering and caps.
- [ ] What's New view, notification, localization keys.
- [ ] Retire the full-history opportunity cards and the score they feed.
- [ ] Send `saropa_dart_utils` the reply in the handover; tell them the outcome of decision 11.
- [ ] CHANGELOG, README and CODEBASE_INDEX entries.

## 6. Verification

- Scoped `dart test` for extractor, differ, counter, contract and CLI.
- Scoped mocha and both TypeScript typechecks for the extension.
- A real run on contacts and on `saropa_dart_utils`, with memory recorded.
- A surface of `saropa_dart_utils` checked against its hidden declarations (section 4.2).
- The extension view is unverified until `npm run compile`, an Extension Development Host reload, and
  a screenshot in `bugs/`, in light and dark themes and at about 380px width.

## 7. Open decisions

| # | Question | Recommendation |
|---|---|---|
| 1 | Contract form | JSON files plus CLI |
| 2 | Is `review.json` committed or per machine? | Per machine by default; document how to commit it |
| 3 | Cap per package for tiers 2 and 3 | 5 |
| 4 | Build the extractor, or depend on `dart_apitool` (not evaluated)? | Build; revisit if the prototype shows the extractor is the hard part. A dependency needs approval |
| 5 | Should suggestion output share the Saropa Diagnostic Envelope? | Not for usage and diff data, which are not diagnostics. Yes for `saropa_dart_utils` findings (it proposes this too), as later work outside this plan |
| 6 | Count transitive dependencies? | No in the first version |
| 7 | Count `dart:` and Flutter SDK libraries? | Flutter yes (it ships breaking changes); `dart:` later |
| 8 | Record every usage location, or cap? | Every location; file size is measured in the prototype |
| 9 | Run usage analysis automatically? | After a lockfile change only for changed packages; full recount on request |
| 10 | Walk intermediate releases for exact `since` (downloads each one)? | Yes by default, cached; `--no-walk` gives a bounded range. Confirm after the prototype measures it |
| 11 | Share a machine-wide analysis slot with `saropa_scan` (section 4.6)? Shared infrastructure | Yes, for `package-api` only, in a neutral `saropa/slots` directory. Lint scans taking it is a separate later decision |

## 8. Before this leaves draft

1. The maintainer rules on the decisions in section 7. Decision 11 comes first: `saropa_dart_utils`
   is waiting on it. Decision 10 may be confirmed after the prototype measures it.
2. Nothing further is needed from `saropa_dart_utils`. They have no questions; they are owed the
   outcome of decision 11.

Next work item: the `material_ui` prototype (section 5). It gates all build work.
