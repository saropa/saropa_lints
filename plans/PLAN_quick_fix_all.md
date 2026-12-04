# Plan: Quick Fixes for Everything (Saropa + Native Dart/Flutter) and the Fix Review UI

**Status:** Phase 1 built and pushed, review findings fixed (2026-12-03), UI unverified (no F5), locale catalogs not regenerated. Phases 2-11 not started. This remains the single active quick-fix plan; open Phase 1 items stay here rather than in a split plan.

**Created:** 2026-12-03. This is the ONLY active quick-fix plan. It supersedes and absorbs:

- `plans/history/2026.12/2026.12.03/PLAN_quick_fix.md` (old per-file inventory from the 2026-06-10 baseline, the "EASY" candidate notes, the batch workflow). Its inventory is replaced by Appendix A below; its batch workflow became section 7; its EASY candidates are folded into Phase 4 and Appendix A.
- `plans/history/2026.12/2026.12.03/proposal_fix_prefer_sorted_equatable_props.md` (reorder fix for `prefer_sorted_equatable_props`; folded into Phase 6, family "reorder", with its edge cases kept in section 6.1).

**Goal:** every diagnostic a user sees in a Dart/Flutter project, Saropa or native, either has an honest automated fix that can be reviewed and applied in bulk from one bottom-panel UI and one CLI, or carries a recorded, user-visible reason why no honest fix exists. Nothing is left as an unlisted remainder.

---

## 1. Current state (facts, with evidence level)

### 1.1 Saropa rules

Source: `d:\tmp\quick_fix_survey.csv`, a static parse on 2026-12-03 (one row per rule).

| Bucket | Rules | Read (detection logic inspected) | Unread (bucketed from `correctionMessage` wording only) |
|---|---|---|---|
| Has a fix | 527 | static parse | static parse |
| A: mechanical fix identified | 80 | 80 | 0 |
| B: fix plausible, needs design (guard, argument, choice) | 1291 | 135 | 1156 |
| C: no honest fix, or a detection stub | 490 | 61 | 429 |
| **Total** | **2388** | **276** | **1585** |

- **UNVERIFIED:** the A/B/C bucket for the 1585 unread rules. They were sorted by message wording, not by reading detection code. Phase 3 replaces every one of these guesses with a read classification.
- Per tier (without a fix): essential 267, recommended 543, professional 674, comprehensive 196, pedantic 21, stylistic 160.
- A batch of 39 A rules is being built by another session now (Phase 4, wave A-1). The remaining 41 A rules are wave A-2.
- The survey marks 59 C rules "stub: never reports". `plans/history/2026.12/2026.12.04/infra_professional_tier_empty_rules_never_report.md` counted 65 Professional rules with empty detection. Reconciled in 17.15.1: of the 65, 56 were removed (51 of them survey stubs, struck in Appendix A) and 9 implemented (8 of them survey stubs, now reporting).
- The rule count drifts while other sessions add fixes. Appendix A is a 2026-12-03 snapshot; `python scripts/generators/list_rules_without_fixes.py` is the live audit.

### 1.2 Fix infrastructure (verified by reading the code)

- Base class `SaropaFixProducer` (`lib/src/native/saropa_fix.dart`) extends `ResolvedCorrectionProducer`; default `applicability` is `singleLocation`.
- Rules wire fixes through `List<SaropaFixGenerator> get fixGenerators` (`lib/src/saropa_lint_rule.dart`); `registerSaropaLintRules` in `lib/saropa_lints.dart` calls `registry.registerFixForRule` for each.
- Shared bases in `lib/src/fixes/common/`: `ReplaceNodeFix`, `DeleteNodeFix`, `InsertTextFix`, `RemoveNamedArgumentFix`, plus guard utilities (`fix_source_guards.dart`, `fix_guard_utils_qf3.dart`, `fix_slot_utils_qf2.dart`).
- 335 fix files under `lib/src/fixes/<category>/`.
- Only 3 fixes declare `acrossFiles`; none declares a `multiFixKind`.
- Ignore actions: in analyzer-plugin mode the analysis server adds "Ignore '<plugin>/<code>' for this line", "for the whole file", and "in analysis_options.yaml" for every plugin diagnostic automatically (VERIFIED live, analysis_server_plugin 0.3.26). In LSP mode `lib/src/lsp/ignore_code_actions.dart` offers line and file ignores. `lib/src/ignore_fixes.dart` forbids custom ignore-comment fixes.

### 1.3 Two delivery modes

- **Analyzer-plugin mode:** `lib/main.dart`, fixes served by the Dart analysis server that Dart-Code runs.
- **Saropa LSP mode:** `bin/lsp_server.dart`, client `extension/src/debug/saropaLspClient.ts`, `saropaLints.lspServer.enabled` (default true, BETA). The extension disables the plugin in this mode. Code actions are all `quickfix`; nothing is offered while the buffer has unsaved edits. No `source.fixAll`, no bulk request.

### 1.4 Native Dart/Flutter fixes (verified on Dart 3.14.0 stable at `D:\tools\flutter`, Dart-Code 3.148.0)

| Route | What it returns | Includes analyzer-plugin (Saropa) fixes? |
|---|---|---|
| `dart fix --dry-run` | Human text only: per-file counts per code, no offsets. No `--format=json` (exits 64). | No. `--code=<saropa rule>` exits 3, "not defined by the analyzer". |
| `dart fix --apply [--code=a,b]` | Writes files; prints counts. | No. |
| Analyzer protocol `edit.bulkFixes {included, codes?}` via `dart language-server --protocol=analyzer` | Machine-readable `SourceFileEdit`s with `fileStamp`, plus per-code occurrence details. Does not write files. | No (VERIFIED, even after plugin diagnostics arrived). |
| Analyzer protocol `edit.getFixes {file, offset}` | Per-location `SourceChange`s. | **Yes**, including the plugin's "fix all in file" multi-fix when the fix declares it. |
| LSP `source.fixAll` / `dart.edit.fixAll` | Returned as a command; edits arrive as server-to-client `workspace/applyEdit`. | No. |
| LSP `dart.edit.fixAllInWorkspace` / `.preview` (Dart-Code commands "Apply Fix All in Workspace" / "Preview Fix All in Workspace") | `workspace/applyEdit`; the preview variant sets `needsConfirmation: true`, label "Preview All Fixes in Workspace". | No. |

Consequences:

- Saropa fixes never participate in `dart fix` or any workspace fix-all on this SDK, whatever `applicability` they declare. The Saropa engine must apply its own fixes.
- Edits from Dart-Code's own LSP client arrive as `workspace/applyEdit` inside Dart-Code; this extension cannot intercept them. To show native fixes in a merged Saropa review, the extension needs its own on-demand analyzer-protocol process calling `edit.bulkFixes`.
- **UNVERIFIED:** `edit.bulkFixes` parameters `inTestMode` and the effect of `updatePubspec` (unknown params are silently accepted). Whether a future SDK lets plugin fixes join bulk fixing (no local release note found).
- "Fix all in file" for a plugin fix requires `canBeAppliedAcrossSingleFile`, a non-null `multiFixKind`, at least 2 same-code diagnostics in the file, and more than 1 successful fix (VERIFIED, `analysis_server_plugin-0.3.26/lib/src/correction/fix_in_file_processor.dart`).

### 1.5 VS Code API facts (project types are `@types/vscode ~1.74.0`, `engines.vscode ^1.74.0`; installed VS Code 1.149.0)

- `WorkspaceEditEntryMetadata { needsConfirmation: boolean; label: string; description?; iconPath? }`; "the editor groups edits with equal labels into tree nodes" (VERIFIED, `@types/vscode` 1.74 index.d.ts ~3574-3597). `replace/insert/delete/set/createFile/deleteFile` accept metadata. `workspace.applyEdit(edit, metadata?)`, `WorkspaceEditMetadata { isRefactoring? }`.
- Text-only edits apply all-or-nothing, in the order added (VERIFIED, d.ts ~12319).
- No API was found to open the Refactor Preview directly, nest groups, or order groups. That none exists: UNVERIFIED.
- Refactor Preview panel id, prompt wording, "Group Changes By Type" toggle, Apply/Discard buttons, size limits: UNVERIFIED (local workbench bundle read was blocked). Phase 1 verifies these at F5.
- Multi-file undo after `applyEdit`: UNVERIFIED. Phase 1 verifies at F5.
- TreeView checkboxes (`TreeItem.checkboxState`, `onDidChangeCheckboxState`, `manageCheckboxStateManually`) are absent from the 1.74 types and present in 1.90 types (VERIFIED). Using them requires raising `@types/vscode` and `engines.vscode`.
- `withProgress` shows a cancel button only at `ProgressLocation.Notification` (VERIFIED, d.ts ~11329).
- The manifest has only an `activitybar` view container today; a bottom-panel container uses `contributes.viewsContainers.panel` (example: `saropa.saropa-log-capture-9.10.0/package.json:3272`).

---

## 2. Design

### 2.1 UI recommendation: Refactor Preview for review and apply, plus a bottom-panel summary tree as the launcher

The requested flow ("a prompt, then a list of fixes in a tree in a new tab in the bottom panel") is exactly VS Code's native flow: `applyEdit` with `needsConfirmation: true` opens the Refactor Preview tab in the bottom panel with a checkable tree of files and labeled change groups, Apply and Discard.

| Criterion | Refactor Preview (`needsConfirmation`) | Custom bottom-panel TreeView |
|---|---|---|
| Matches the requested flow | Yes, natively | Only by imitation |
| Per-change checkboxes, diff on click | Built in | Must be built; checkboxes need an engine bump past 1.74 |
| Apply, Discard, undo | Built in (undo scope UNVERIFIED) | Must be built on `applyEdit` anyway |
| Grouping | One level per label, under each file | Any hierarchy: source, rule, file |
| Pre-selection by rule before review | No | Yes |
| Scale to thousands of edits | UNVERIFIED | Lazy children, fully controllable |
| Native Dart fixes alongside Saropa | Yes, as labeled groups | Yes |

**Recommendation:** Refactor Preview is the review-and-apply surface (Phase 1). A Saropa-contributed bottom-panel view "Saropa Fixes" (Phase 10) is the scoping launcher: it counts fixable diagnostics by source and rule, lets the user tick rule groups, and hands the chosen subset to Refactor Preview. It never applies edits itself, so apply, diff and undo stay native. If Phase 1 measures that Refactor Preview fails at scale, the launcher chunks the preview by rule group (see Risks).

Grouping label convention inside Refactor Preview (labels are the grouping key): `"{source} · {rule}"`, for example `Saropa · prefer_const_widgets`, `Dart · unnecessary_new`. `description` carries the fix title. Labels come from `l10n()`.

### 2.2 ASCII mockup: confirmation and preview (Phase 1)

```text
+-------------------------------------------------------------+
| Saropa Lints                                          [x]   |
| 1,284 fixes in 212 files are ready for review.              |
| Changes open in the Refactor Preview before anything is     |
| written.                                                    |
|                         [ Review Fixes ]  [ Cancel ]        |
+-------------------------------------------------------------+

 PROBLEMS  OUTPUT  DEBUG CONSOLE  TERMINAL  REFACTOR PREVIEW
+-------------------------------------------------------------+
| Refactor Preview                       [Apply] [Discard]    |
| [x] lib/home/home_page.dart                                 |
|     [x] Saropa · prefer_const_widgets          (3)          |
|         [x] Add 'const'                                     |
|     [x] Dart · unnecessary_new                 (1)          |
|     [ ] Saropa · require_dispose  (needs a choice: skipped) |
| [x] lib/data/repo.dart                                      |
|     [x] Saropa · avoid_double_slash_imports    (1)          |
+-------------------------------------------------------------+
```

### 2.3 ASCII mockup: "Saropa Fixes" bottom-panel launcher (Phase 10)

```text
 PROBLEMS  OUTPUT  TERMINAL  SAROPA FIXES
+-------------------------------------------------------------+
| SAROPA FIXES     Group: [Source v]  [Refresh] [Review (412)]|
| v [x] Saropa                                   398 in 61    |
|    v [x] prefer_const_widgets                  210 in 40    |
|    > [x] avoid_double_slash_imports             12 in 9     |
|    > [ ] require_dispose   (choice per site)    18 in 11    |
| v [x] Dart (dart fix)                           14 in 6     |
|    > [x] unnecessary_new                        14 in 6     |
| > No automated fix (ignore actions only)        96 in 30    |
+-------------------------------------------------------------+
```

States, each with localized copy:

- **Empty, no analysis yet:** "No analysis results yet." with a "Run Analysis" link.
- **Empty, clean:** "No fixable problems found."
- **Disabled:** "Saropa Lints is disabled for this workspace."
- **Computing:** progress at `ProgressLocation.Notification` with cancel, showing "Computing fixes: {done} of {total} files ({percent}%)". The view shows `message` "Computing fixes...".
- **Error:** the failing step and file, with "Show Output".
- **Stale:** "Files changed since fixes were computed." with "Refresh".

Grouping toggle: Source → Rule (default), Rule → File, File → Rule. Selection: tri-state ticks on source and rule nodes; "choice" fixes (section 2.6) cannot be ticked for bulk and say why.

### 2.4 Entry points (visible UI plus CLI)

| Surface | Entry |
|---|---|
| Command palette | "Saropa Lints: Review Fixes in Workspace", "Saropa Lints: Review Fixes in Current File", "Saropa Lints: Show Fix Panel" |
| Sidebar | Issues tree toolbar button and context menu on rule/file nodes ("Review Fixes for This Rule/File") |
| Status bar | The existing grade item's tooltip link "Review {count} fixes" |
| Problems panel | Not contributable by extensions; covered by the per-diagnostic quick fixes and the native "Fix all in file" (Phase 4 adds `multiFixKind`) |
| Bottom panel | "Saropa Fixes" view (Phase 10) |
| CLI | `dart run saropa_lints:fix` with `--dry-run` (default, JSON or text), `--apply`, `--rules=a,b`, `--include-native`, `--max-passes=N`, `--path=dir` (Phase 8) |

### 2.5 Fix session engine: merge, ordering, overlaps, iteration

One engine contract shared by the extension and the CLI.

1. **Snapshot:** record each file's document version (extension) or content hash (CLI) when fixes are computed. Unsaved buffers: in LSP mode the server offers nothing for dirty buffers, so the session prompts "Save all files first?" and stops if declined.
2. **Collect:** Saropa edits (source per mode, section 2.7) and, when enabled, native edits from `edit.bulkFixes`.
3. **Exclude:** fixes whose applicability is `singleLocation` with more than one alternative (choice fixes) never enter bulk; they stay per-diagnostic quick fixes.
4. **Order and precedence:** per file, native edits first, then Saropa edits by `FixKind` priority, then rule severity, then offset. Reason: native fixes are SDK-maintained and idempotent; Saropa rules that mirror a native lint must not double-edit.
5. **Overlaps:** identical edits (same range, same text) are deduplicated. Any other overlap or adjacency that touches the same token keeps the higher-precedence edit and defers the other to the next pass (it is recomputed against new text, never rebased by offset arithmetic).
6. **Stale check:** before applying, any file whose version changed since the snapshot is dropped from the edit and listed in the result ("{count} files changed and were skipped; run again to include them.").
7. **Iteration until stable:** after apply, wait for diagnostics to settle, recompute. Each further pass is a new confirmed preview in the extension and automatic in CLI `--apply`. Stop when a pass has zero edits, at `--max-passes` (default 3), or on oscillation: an edit set per file whose hash was already seen aborts the session and names the rule pair that ping-pongs (each such pair becomes a bug in `bugs/`).
8. **Result:** every run ends with a visible outcome: "{applied} fixes applied in {files} files; {deferred} deferred to the next pass; {skipped} skipped."

### 2.6 Honest fixes for B rules

- A B fix makes the real code change that resolves the diagnostic: add the missing argument with a type-correct value, add the `dispose()`/`cancel()` call (creating the override when missing), wrap in an `if (mounted)` guard, reorder, add the error handler.
- When more than one reasonable change exists, each becomes a **separate code action** with its own `FixKind` id and title (for example "Add 'semanticLabel' from the tooltip" and "Mark as decorative (excludeFromSemantics: true)"). The user picks; bulk never picks for them.
- Bulk eligibility (`acrossFiles`/`automatically`) only for single-alternative, deterministic, semantics-preserving fixes. Every fix also declares `multiFixKind` when `acrossSingleFile` holds, so the native "Fix all in file" appears.
- A fix whose only possible content is a placeholder (`TODO`, `throw UnimplementedError()`, an empty handler) is not a fix: the rule is C.

### 2.7 Mode matrix

| | Saropa fixes from | Native fixes from |
|---|---|---|
| Analyzer-plugin mode, extension | On-demand fix process `dart language-server --protocol=analyzer`: `edit.getFixes` per diagnostic location (VERIFIED includes plugin fixes), preferring the multi-fix per file and code | Same process, `edit.bulkFixes` |
| Saropa LSP mode, extension | Saropa LSP server: a bulk request returning per-file edits for all fixable diagnostics (Phase 1 builds the LSP-sourced path) | On-demand fix process, `edit.bulkFixes` (plugin disabled in this mode, so native only) |
| CLI | In-process resolved analysis, same producers as the plugin | Spawned fix process, `edit.bulkFixes`; `dart fix --apply` is not used because it gives no edits to preview or merge |

The on-demand fix process starts only for a fix session, follows the one-`dart run`-at-a-time rule (`saropaDashboardsView.ts` header), and is killed when the session ends.

### 2.8 Honest end state for C rules

- A C rule has no fix and declares why, in rule metadata (decision D3), with one of: needs a design decision; project-wide refactor; metric or informational; external file outside Dart edit support; detection stub (blocked on its bug).
- The ignore-line, ignore-file and analysis_options actions already exist in both modes; no Saropa ignore fix is added.
- The audit script counts coverage as `has fix / (total - declared no-fix)` and lists every rule that has neither a fix nor a declaration. Done means that list is empty.
- The "Saropa Fixes" launcher shows these rules under "No automated fix (ignore actions only)" with the reason in the tooltip.

---

## 3. Phases

Two tracks run independently. Track U (UI and engine): Phases 1, 8, 9, 10. Track R (rule coverage): Phases 2-7. Phase 11 closes both.

### Phase 1: Saropa bulk review and apply through Refactor Preview, LSP-sourced (built and pushed, UI unverified: no F5)

Code state (2026-12-03, after the review-fix pass; typechecks and scoped mocha only, nothing rendered):

- [x] Commands built as "Fix All in Workspace / in This File / for a Rule (Saropa Lints)" (`saropaLints.bulkFix.*`), not the "Review Fixes" names first planned: palette, `saropaLints.status` view title, explorer and editor context menus, Problems-panel item menu (rule scope). The Issues tree toolbar entry was not added.
- [x] Saropa fixes obtained from the Saropa LSP server in file batches (`saropa/bulkFixSummary`, `saropa/bulkFixCollect`), first working fix per finding, never ignore actions.
- [x] One `WorkspaceEdit` with `needsConfirmation: true`; label = rule name (not `"Saropa · {rule}"`, so "Group Changes By Type" groups per rule), description = fix title. Edits shared by several fixes (an import) go into one separate "Shared edits" entry so unchecking one fix cannot break another.
- [x] Modal confirmation before the preview opens, with fix, file and rule counts.
- [x] Progress with cancel at Notification location; outcome toast after apply or discard. The toast reports fixes offered and files actually changed (measured against the collection snapshot), not "applied", because VS Code does not report which entries stayed checked.
- [x] Stale-file handling: the server re-analyzes a file whose disk mtime differs from its analysis stamp (bulk collect and codeAction); the extension snapshots each edited file after collection and skips, with reason `changedDuringRun`, any file that changed before apply. Unsaved-buffer prompt before the run; the server also skips buffers it knows are unsaved, including ones restored via didOpen.
- [ ] Known gap, narrowed: a file edited while the Refactor Preview is open is now DETECTED (`PreviewEditGuard`: document changes not matching a planned edit, undo/redo, disk changes of closed files), with an immediate warning offering Discard and a post-apply warning naming the files. It is not PREVENTED: the public API has no versioned `WorkspaceEdit` and cannot block the preview's Apply. Guard wiring, the internal `refactorPreview.discard` command and VS Code's own conflict handling are unverified at F5.
- [x] Strings via `l10n()` under the `bulkFix` namespace (not `fixAll`); command titles via `package.nls.json`. `npm run verify-nls-keys` not run.
- [ ] Locale catalogs not regenerated: every `bulkFix.*` runtime key and the three `command.bulkFix.*` manifest titles are missing from all 24 translated locales, so the locale-parity mocha suite fails until regeneration (needs explicit approval to run).
- [x] Typechecks (`npx tsc --noEmit -p .`, `npx tsc -p tsconfig.test.json`) pass; `out-test/test/bulkFix/**` mocha passes and is registered in both `tsconfig.test.json` and the `npm test` list.
- [ ] F5 verification per `.claude/rules/extension-verification.md`: light and dark; empty, populated, canceled, stale and disabled states; screenshot saved to `bugs/`. NOT DONE: every UI claim above is unverified.
- [ ] Record at F5 (closes the section 1.5 UNVERIFIED items): Refactor Preview grouping as rendered (including the "Shared edits" entry), prompt and buttons, undo behavior across files, and behavior with a synthetic 5,000-edit workspace edit.
- [x] Root `CHANGELOG.md` entries under the current Unreleased section.

### Phase 2: Real-SDK verification harness (Track R prerequisite)

- [ ] Flutter-resolving fixture package (decision D2) with Flutter and the third-party packages rules target (bloc, riverpod, provider, dio, drift, hive, isar, firebase, get_it, go_router, equatable, freezed, url_launcher, shared_preferences), excluded from root analysis.
- [ ] Extend `test/support/qf3_fix_harness.dart` so a fix test can resolve against that package instead of stubs.
- [ ] Per-fix gate, applied to every new fix: exact expected output text; the target diagnostic is gone after re-analysis; zero analyzer errors; no new Saropa diagnostic in the edited range (ping-pong check).
- [ ] Migrate stub-based fix tests whose rules need Flutter types (list produced by grepping stub usage in fix tests).
- [ ] End-to-end check in both modes: one fix applied through `test/lsp/lsp_code_action_test.dart` (LSP) and through `edit.getFixes` (plugin).

### Phase 3: Read and reclassify the 1585 unread rules

Each wave reads every rule's detection code and records: reported node, the minimal code change that resolves it, number of honest alternatives, bucket (A, B-single, B-choice, C with reason), and any rule found not to report at all (filed to the stub bug). Results update Appendix A in place.

| Wave | Rule directories | Unread rules |
|---|---|---|
| [ ] RC-1 | `packages/` files a-h | half of 399 |
| [ ] RC-2 | `packages/` files i-z | rest of 399 |
| [ ] RC-3 | `widget/` first half of files | half of 232 |
| [ ] RC-4 | `widget/` second half | rest of 232 |
| [ ] RC-5 | `core/` | 164 |
| [ ] RC-6 | `ui/` | 125 |
| [ ] RC-7 | `architecture/`, `data/` | 164 |
| [ ] RC-8 | `testing/`, `code_quality/` | 135 |
| [ ] RC-9 | `stylistic/`, `platforms/`, `resources/` | 162 |
| [ ] RC-10 | `network/`, `security/`, `config/`, `flow/` | 154 |
| [ ] RC-11 | `media/`, `hardware/`, `codegen/`, `commerce/` | 50 |

- [ ] After RC-11: recount buckets, rewrite section 1.1 with read counts only, and re-plan Phase 6 wave counts from the result.
- [ ] Rules that report in non-Dart files (pubspec, plist, manifests): confirm whether a plugin fix can edit them (UNVERIFIED); if not, they are C with reason "external file".

### Phase 4: A rules (80)

- [ ] Wave A-1: 39 rules (IN PROGRESS, separate session).
- [ ] Wave A-2: the remaining 41 A rules plus every rule Phase 3 moves into A, in waves of at most 40.
- [ ] Old-plan EASY candidates, verified against current code before work: `avoid_double_slash_imports`, `avoid_duplicate_exports`, `avoid_duplicate_named_imports`, `prefer_trailing_underscore_for_unused`, `avoid_bloc_event_in_constructor`, `prefer_const_widgets`, `prefer_capitalized_comment_start` (reuse `CapitalizeCommentFix`), `prefer_const_declarations`, `prefer_final_locals`, `avoid_synchronous_file_io` (two separate actions).
- [ ] Every A fix declares `multiFixKind` and bulk applicability where deterministic.
- [ ] Backfill: add `multiFixKind` and correct applicability to the existing 527 fixes (audit list from the fix files; no behavior change otherwise).

### Phase 5: Shared generic fixes

Each is one class in `lib/src/fixes/common/`, with its own resolved test, before Phase 6 consumes it. Table-driven ones keep their mapping in one table file (single source of truth).

- [ ] `AddNamedArgumentFix` (argument name plus a value-provider callback; serves "add argument/member", 277 rules in the survey).
- [ ] `ApiSwapFix` (table of old member/constructor to new, arguments mapped 1:1; serves constructor/API swaps).
- [ ] `AddDisposeCallFix` (adds `field.dispose()` / `.cancel()` / `.close()` to the right lifecycle method, creating the override and `super` call when missing; serves "dispose/cancel", 80 rules).
- [ ] `WrapInGuardFix` (`if (mounted)`, `if (context.mounted)`, null check; serves "wrap/guard", 103 rules).
- [ ] `ReorderElementsFix` (stable reorder of list literal elements or members by a key; serves "reorder", 37 rules, including `prefer_sorted_equatable_props`).
- [ ] `AddKeywordOrAnnotationFix` (`const`, `final`, `@override`, `@immutable` and similar).
- [ ] `DeleteStatementFix` and `ReplaceImportUriFix`.
- [ ] Add each new shared class to `CODEBASE_INDEX.md` (local file).

### Phase 6: B rules (1291 in the survey, recounted after Phase 3)

Waves of at most 40 rules, grouped by fix family so each wave reuses one shared fix. Provisional counts from the survey (replaced after RC-11):

| Wave group | Family | Rules | Waves of up to 40 |
|---|---|---|---|
| [ ] B-ARG | add argument/member | 277 | 7 |
| [ ] B-GUARD | wrap/guard | 103 | 3 |
| [ ] B-DISP | dispose/cancel | 80 | 2 |
| [ ] B-ORD | reorder | 37 | 1 |
| [ ] B-ERR | error handling | 31 | 1 |
| [ ] B-OTHER | "other" (must be re-familied by Phase 3) | 763 | 20 |

- [ ] Choice rules ship one code action per alternative; none of them is bulk-eligible.
- [ ] A B rule whose only "fix" turns out to be a placeholder is moved to C with a reason, not shipped.
- [ ] Per wave: section 7 workflow, audit delta recorded in this plan's progress log (section 8).

### Phase 7: C rules and detection stubs (490 in the survey)

- [x] Reconcile the 59 survey stubs with the 65 rules in `plans/history/2026.12/2026.12.04/infra_professional_tier_empty_rules_never_report.md`: 51 removed, 8 implemented (see section 1).
- [ ] Each stub rule, once it reports, re-enters Phase 3 classification.
- [ ] Implement the no-fix declaration (decision D3) and declare it on every remaining C rule with one of the section 2.8 reasons.
- [ ] Extend `scripts/generators/list_rules_without_fixes.py` to report: has fix, declared no-fix (by reason), undeclared. Target: undeclared = 0.
- [ ] Surface the reason in rule docs (`correctionMessage` unchanged; the reason goes in rule documentation and the launcher tooltip).

### Phase 8: Fix session engine and CLI

- [ ] Engine implementing section 2.5 (snapshot, collect, exclude, order, overlap, stale check, iterate, result), with unit tests for overlap, dedupe, deferral and oscillation detection.
- [ ] `bin/fix.dart` (`dart run saropa_lints:fix`), flags per section 2.4; `--dry-run` JSON shape documented in `doc/README.md`.
- [ ] Exit codes: 0 nothing left, 1 fixes remain or were deferred, 2 oscillation, 3 error.
- [ ] Extension switches Phase 1 to the shared engine contract so CLI and UI give identical results on the same tree.

### Phase 9: Native Dart/Flutter fixes

- [ ] On-demand fix process (`dart language-server --protocol=analyzer`), started per session, serialized with other `dart run` work, killed at session end; RSS logged.
- [ ] `edit.bulkFixes` with `included` = workspace packages; optional `codes` filter from the launcher selection.
- [ ] Map `SourceFileEdit` to `WorkspaceEdit` entries labeled `"Dart · {code}"`, verifying `fileStamp` against the snapshot.
- [ ] Analyzer-plugin mode: same process supplies Saropa fixes through `edit.getFixes` (section 2.7).
- [ ] Setting `saropaLints.fixes.includeNative` (default true) plus the CLI flag `--include-native`.
- [ ] Verify `updatePubspec` and `inTestMode` behavior on the installed SDK; record or drop.
- [ ] Measure the process's memory on a large Flutter project before default-on (decision D4).

### Phase 10: "Saropa Fixes" bottom-panel launcher

- [ ] `contributes.viewsContainers.panel` entry and a tree view, title and icon via `package.nls.json`.
- [ ] Engine bump for checkboxes (decision D1).
- [ ] Grouping toggle, tri-state selection, counts, "Review ({count})" handing the selection to Refactor Preview.
- [ ] All section 2.3 states, localized; keyboard navigation and focus order.
- [ ] Refresh on diagnostics change (debounced); stale banner when files change after computation.
- [ ] F5 verification per `.claude/rules/extension-verification.md`, both themes, narrow panel height and width, screenshot in `bugs/`.

### Phase 11: Close-out

- [ ] Audit shows undeclared = 0 and every has-fix rule passes the section 7 gate.
- [ ] README and `doc/` claims updated only from measured counts (fix count, coverage).
- [ ] CHANGELOG entries per phase; this plan archived to `plans/history/` with a finish report.

---

## 4. Files to touch

| Area | Files |
|---|---|
| Fix producers | `lib/src/fixes/<category>/*.dart`, new shared classes in `lib/src/fixes/common/` |
| Rule wiring | `lib/src/rules/**/*_rules.dart` (`fixGenerators`, no-fix declaration) |
| Base classes | `lib/src/native/saropa_fix.dart` (`multiFixKind` defaults/helpers), `lib/src/saropa_lint_rule.dart` (no-fix declaration, D3) |
| LSP | `bin/lsp_server.dart`, new bulk-fix handler under `lib/src/lsp/` |
| CLI | new `bin/fix.dart`, engine under `lib/src/fix_session/` |
| Audit | `scripts/generators/list_rules_without_fixes.py` |
| Tests | `test/support/qf3_fix_harness.dart`, `test/support/resolved_rule_harness.dart`, `test/scan/*fix*`, `test/lsp/*`, new fixture package (D2) |
| Extension | `extension/src/views/issuesTreeCommands.ts`, new `extension/src/fixes/` (session client, preview builder, launcher tree), `extension/src/extension.ts` (registration), `extension/src/debug/saropaLspClient.ts`, `extension/package.json`, `extension/package.nls.json`, `extension/src/i18n/locales/en.json`, `extension/tsconfig.test.json` |
| Docs | `CHANGELOG.md`, `doc/README.md` (CLI), README feature section after measurement |

`extension/src/views/issuesFixes.ts` duplicates the per-violation fix logic in `issuesTreeCommands.ts` and has no importer; the Phase 1 session decides whether to consolidate (no deletion without the user's say-so).

---

## 5. Risks

- **Second analysis server memory:** the on-demand fix process is a full analysis server and, in plugin mode, loads the Saropa plugin. Mitigation: start per session only, serialize, kill on finish, measure (D4).
- **Refactor Preview scale:** behavior with thousands of edits is unmeasured. Mitigation: Phase 1 measurement; launcher chunks previews by rule group if needed.
- **Fix ping-pong:** two rules (or a Saropa rule and a native lint) rewriting each other's output. Mitigation: oscillation detection and the Phase 2 per-fix gate.
- **Stale snapshots:** edits computed against old text. Mitigation: version check before apply; drop and report stale files.
- **Wrong bulk fixes at scale:** one bad deterministic fix multiplied across a workspace. Mitigation: bulk only for single-alternative fixes with the real-SDK gate; Refactor Preview review is mandatory in the extension (no silent apply path).
- **Unread classification wrong:** 1585 buckets are message-based guesses. Mitigation: Phase 3 before Phase 6 counts are trusted.
- **Concurrent fix work:** other sessions add fixes while this plan runs. Mitigation: Appendix A is regenerated from the audit script at each wave start.
- **Engine bump:** raising `engines.vscode` drops users on older VS Code builds (D1).

---

## 6. Decisions

- **D1** Raise the minimum VS Code version: approved.
- **D2** Add the `example_flutter/` test package with new dependencies: approved.
- **D3** The no-fix reason is declared on the rule class.
- **D4** Native fixes are included by default if the memory measurement passes.
- **D5** Native wins overlaps: accepted.

### 6.1 Folded proposal: `prefer_sorted_equatable_props` reorder fix (Phase 6, B-ORD)

Rewrite the `props` list into declared field order. Edge cases from the proposal: non-field entries (method calls, `DeepCollectionEquality` wrappers, `...super.props`, computed expressions) keep their positions; missing fields are not inserted (`list_all_equatable_fields` owns completeness); duplicates or non-identifier entries stay in place; multi-variable declarations (`final String a, b;`) order by source declaration.

---

## 7. Per-fix workflow (carried from the old plan, extended)

- [ ] Producer under `lib/src/fixes/**`, preferring the shared bases.
- [ ] `fixGenerators` on the rule; `multiFixKind` and applicability set honestly.
- [ ] Fixture in `example*/` with `// LINT` only when the rule fires on the bad example.
- [ ] Resolved test (Phase 2 harness): fix offered, exact output, diagnostic gone, no analyzer errors, no new Saropa diagnostic in range.
- [ ] `dart format` on touched files; `dart analyze --fatal-infos` on touched files (free-RAM check first); tests scoped to touched files.
- [ ] Re-run `python scripts/generators/list_rules_without_fixes.py`; record the delta in section 8.
- [ ] CHANGELOG bullet under the current Unreleased section.

## 8. Progress log

| Date | Wave | Rules fixed | Moved to C | Audit: without fix |
|---|---|---|---|---|
| 2026-12-03 | baseline (survey) | 0 | 0 | 1861 |

---

## Appendix A: Rules without a fix (snapshot 2026-12-03)

Format: `rule | bucket | tier | family | read/unread`. "unread" means the bucket is a message-wording guess (UNVERIFIED) until Phase 3 reads it. Regenerate from `python scripts/generators/list_rules_without_fixes.py` plus the Phase 3 classification at each wave start. Paths are relative to `lib/src/rules/`. 1861 rules in 170 files.

#### architecture/architecture_rules.dart (A 0, B 2, C 8)

- [ ] `avoid_touch_only_gestures` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_ui_in_domain_layer` | B | professional | other | unread
- [ ] `avoid_business_logic_in_ui` | C | professional | - | unread
- [ ] `avoid_circular_dependencies` | C | essential | - | unread
- [ ] `avoid_circular_imports` | C | professional | - | unread
- [ ] `avoid_cross_feature_dependencies` | C | professional | - | unread
- [ ] `avoid_direct_data_access_in_ui` | C | professional | - | unread
- [ ] `avoid_god_class` | C | professional | - | unread
- [ ] `avoid_singleton_pattern` | C | professional | - | unread
- ~~`prefer_builder_pattern`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### architecture/avoid_disposing_late_fields_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_disposing_late_fields` | B | recommended | dispose/cancel insertion | unread

#### architecture/compile_time_syntax_rules.dart (A 2, B 5, C 2)

- [ ] `invalid_literal_annotation` | A | essential | remove-node (annotation/argument/token/initializer) | read
- [ ] `invalid_non_virtual_annotation` | A | essential | remove-node (annotation/argument/token/initializer) | read
- [ ] `abstract_field_initializer` | B | essential | other | unread
- [ ] `duplicate_constructor_declarations` | B | essential | other | unread
- [ ] `field_initializer_redirecting_constructor` | B | essential | other | unread
- [ ] `illegal_concrete_enum_member` | B | essential | other | unread
- [ ] `undefined_enum_constructor` | B | essential | other | unread
- [ ] `conflicting_constructor_and_static_member` | C | essential | - | unread
- [ ] `invalid_super_formal_parameter_location` | C | essential | - | unread

#### architecture/dependency_injection_rules.dart (A 0, B 8, C 5)

- [ ] `avoid_di_in_widgets` | B | recommended | other | unread
- [ ] `avoid_internal_dependency_creation` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_service_locator_in_widgets` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_abstract_dependencies` | B | professional | other | unread
- [ ] `prefer_constructor_injection` | B | comprehensive | other | unread
- [ ] `require_default_config` | B | essential | other | unread
- [ ] `require_di_scope_awareness` | B | professional | other | unread
- [ ] `require_typed_di_registration` | B | professional | add argument/member (value choice) | read
- [ ] `avoid_circular_di_dependencies` | C | professional | - | unread
- [ ] `avoid_too_many_dependencies` | C | professional | - | unread
- [ ] `prefer_abstraction_injection` | C | recommended | - | unread
- [ ] `prefer_null_object_pattern` | C | professional | - | unread
- ~~`require_interface_for_dependency`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### architecture/disposal_rules.dart (A 0, B 16, C 2)

- [ ] `avoid_websocket_memory_leak` | B | recommended | dispose/cancel insertion | unread
- [ ] `dispose_class_fields` | B | essential | dispose/cancel insertion | unread
- [ ] `prefer_dispose_before_new_instance` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_change_notifier_dispose` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_debouncer_cancel` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_dispose_implementation` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_file_handle_close` | B | professional | dispose/cancel insertion | unread
- [ ] `require_interval_timer_cancel` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_media_player_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_page_controller_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_receive_port_close` | B | recommended | other | unread
- [ ] `require_socket_close` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_stream_subscription_cancel` | B | essential | dispose/cancel insertion | unread
- [ ] `require_tab_controller_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_text_editing_controller_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_video_player_controller_dispose` | B | recommended | dispose/cancel insertion | unread
- ~~`prefer_deactivate_for_cleanup`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_lifecycle_observer` | C | essential | - | unread

#### architecture/lifecycle_rules.dart (A 0, B 2, C 4)

- [ ] `avoid_work_in_paused_state` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_late_initialization_in_init_state` | B | essential | other | unread
- [ ] `require_app_lifecycle_handling` | C | recommended | - | unread
- [ ] `require_conflict_resolution_strategy` | C | professional | - | unread
- [ ] `require_did_update_widget_check` | C | recommended | - | unread
- [ ] `require_resume_state_refresh` | C | recommended | - | unread

#### architecture/structure_rules.dart (A 0, B 20, C 25)

- [ ] `avoid_barrel_files` | B | professional | other | unread
- [ ] `avoid_global_state` | B | recommended | other | unread
- [ ] `avoid_hardcoded_colors` | B | professional | other | unread
- [ ] `avoid_reexports` | B | comprehensive | other | unread
- [ ] `avoid_setters_without_getters_local` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_unused_generics` | B | recommended | other | unread
- [ ] `illegal_enum_values` | B | comprehensive | other | read
- [ ] `prefer_constructors_first` | B | professional | reorder | read
- [ ] `prefer_constructors_over_static_methods_strict` | B | stylistic | other | unread
- [ ] `prefer_factory_before_named` | B | comprehensive | reorder | read
- [ ] `prefer_getters_before_setters` | B | professional | reorder | read
- [ ] `prefer_mixin_over_abstract` | B | professional | other | unread
- [ ] `prefer_named_imports` | B | stylistic | other | unread
- [ ] `prefer_named_parameters` | B | professional | other | unread
- [ ] `prefer_overrides_last` | B | stylistic | reorder | read
- [ ] `prefer_sealed_classes` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_sealed_for_state` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_static_before_instance` | B | professional | reorder | read
- [ ] `prefer_static_class` | B | professional | other | unread
- [ ] `prefer_static_method` | B | recommended | other | unread
- [ ] `avoid_importing_entrypoint_exports` | C | professional | - | unread
- [ ] `avoid_local_functions` | C | professional | - | unread
- [ ] `avoid_long_functions` | C | professional | - | unread
- [ ] `avoid_long_length_files` | C | professional | - | unread
- [ ] `avoid_long_length_test_files` | C | professional | - | unread
- [ ] `avoid_long_parameter_list` | C | professional | - | unread
- [ ] `avoid_medium_length_files` | C | professional | - | unread
- [ ] `avoid_medium_length_test_files` | C | professional | - | unread
- [ ] `avoid_very_long_length_files` | C | recommended | - | unread
- [ ] `avoid_very_long_length_test_files` | C | recommended | - | unread
- [ ] `constructor_parameters_and_fields_should_have_the_same_order` | C | comprehensive | - | unread
- [ ] `limit_max_imports` | C | professional | - | unread
- ~~`prefer_deferred_imports`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `prefer_extension_methods` | C | professional | - | unread
- [ ] `prefer_extension_over_utility_class` | C | professional | - | unread
- [ ] `prefer_extension_type_for_wrapper` | C | professional | - | unread
- [ ] `prefer_function_over_static_method` | C | stylistic | - | unread
- [ ] `prefer_import_over_part` | C | stylistic | - | unread
- ~~`prefer_part_over_import`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `prefer_record_over_tuple_class` | C | professional | - | unread
- [ ] `prefer_small_length_files` | C | pedantic | - | unread
- [ ] `prefer_small_length_test_files` | C | pedantic | - | unread
- [ ] `prefer_static_method_over_function` | C | stylistic | - | unread
- [ ] `uri_does_not_exist` | C | essential | - | unread
- [ ] `wrong_number_of_parameters_for_setter` | C | comprehensive | - | read

#### code_quality/always_specify_parameter_names_rule.dart (A 0, B 0, C 1)

- [ ] `always_specify_parameter_names` | C | professional | - | unread

#### code_quality/code_quality_avoid_rules.dart (A 1, B 11, C 12)

- [ ] `avoid_missing_interpolation` | A | recommended | string concat to interpolation | read
- [ ] `avoid_accessing_collections_by_constant_index` | B | recommended | other | unread
- [ ] `avoid_deprecated_usage` | B | recommended | other | unread
- [ ] `avoid_enum_values_by_index` | B | recommended | other | unread
- [ ] `avoid_expensive_log_string_construction` | B | professional | wrap/guard | unread
- [ ] `avoid_ignoring_return_values` | B | recommended | other | unread
- [ ] `avoid_missed_calls` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_missing_completer_stack_trace` | B | recommended | other | read
- [ ] `avoid_recursive_calls` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_recursive_tostring` | B | professional | other | read
- [ ] `avoid_slow_collection_methods` | B | professional | other | read
- [ ] `banned_identifier_usage` | B | professional | other | unread
- [ ] `avoid_contradictory_expressions` | C | recommended | - | unread
- [ ] `avoid_duplicate_constant_values` | C | professional | - | unread
- [ ] `avoid_duplicate_string_literals` | C | professional | - | unread
- [ ] `avoid_duplicate_string_literals_pair` | C | professional | - | unread
- [ ] `avoid_identical_exception_handling_blocks` | C | professional | - | unread
- [ ] `avoid_incorrect_uri` | C | recommended | - | unread
- [ ] `avoid_nested_extension_types` | C | professional | - | unread
- [ ] `avoid_passing_self_as_argument` | C | professional | - | unread
- [ ] `avoid_referencing_discarded_variables` | C | recommended | - | unread
- [ ] `avoid_shadowed_extension_methods` | C | recommended | - | unread
- [ ] `avoid_similar_names` | C | professional | - | unread
- ~~`use_specific_deprecation`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### code_quality/code_quality_control_flow_rules.dart (A 0, B 3, C 2)

- [ ] `prefer_switch_expression` | B | professional | other | unread
- [ ] `prefer_switch_with_enums` | B | professional | other | unread
- [ ] `prefer_switch_with_sealed_classes` | B | professional | other | unread
- [ ] `avoid_complex_loop_conditions` | C | professional | - | unread
- [ ] `prefer_specific_cases_first` | C | recommended | - | unread

#### code_quality/code_quality_prefer_rules.dart (A 0, B 13, C 3)

- [ ] `pass_correct_accepted_type` | B | recommended | other | unread
- [ ] `pass_optional_argument` | B | professional | other | unread
- [ ] `prefer_bytes_builder` | B | professional | other | unread
- [ ] `prefer_for_in` | B | stylistic | other | read
- [ ] `prefer_named_bool_params` | B | pedantic | other | unread
- [ ] `prefer_overriding_parent_equality` | B | recommended | other | unread
- [ ] `prefer_pushing_conditional_expressions` | B | stylistic | other | read
- [ ] `prefer_redirecting_superclass_constructor` | B | comprehensive | other | read
- [ ] `prefer_shorthands_with_constructors` | B | professional | other | read
- [ ] `prefer_shorthands_with_enums` | B | professional | other | read
- [ ] `prefer_shorthands_with_static_fields` | B | professional | other | unread
- [ ] `prefer_unwrapping_future_or` | B | professional | other | unread
- [ ] `prefer_visible_for_testing_on_members` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_extracting_function_callbacks` | C | professional | - | unread
- [ ] `prefer_single_declaration_per_file` | C | professional | - | unread
- [ ] `prefer_typedefs_for_callbacks` | C | comprehensive | - | unread

#### code_quality/code_quality_variables_rules.dart (A 0, B 15, C 4)

- [ ] `avoid_missing_enum_constant_in_map` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_public_late_final_without_initializer` | B | recommended | other | unread
- [ ] `avoid_unassigned_fields` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_unassigned_late_fields` | B | recommended | other | unread
- [ ] `avoid_unnecessary_nullable_fields` | B | professional | other | unread
- [ ] `avoid_unnecessary_nullable_parameters` | B | professional | other | unread
- [ ] `avoid_unnecessary_patterns` | B | professional | other | unread
- [ ] `avoid_unused_after_null_check` | B | professional | wrap/guard | unread
- [ ] `avoid_unused_instances` | B | recommended | other | unread
- [ ] `function_always_returns_null` | B | recommended | other | unread
- [ ] `function_always_returns_same_value` | B | professional | other | unread
- [ ] `match_base_class_default_value` | B | professional | other | unread
- [ ] `move_variable_outside_iteration` | B | professional | reorder | unread
- [ ] `prefer_late_lazy_initialization` | B | professional | other | unread
- [ ] `use_existing_destructuring` | B | professional | other | unread
- [ ] `avoid_late_final_reassignment` | C | essential | - | unread
- [ ] `avoid_parameter_mutation` | C | essential | - | unread
- [ ] `avoid_parameter_reassignment` | C | stylistic | - | unread
- [ ] `use_existing_variable` | C | professional | - | unread

#### code_quality/complexity_rules.dart (A 0, B 2, C 8)

- [ ] `avoid_cascade_shuffle` | B | recommended | other | read
- [ ] `avoid_multi_assignment` | B | professional | other | read
- [ ] `avoid_complex_arithmetic_expressions` | C | professional | - | unread
- [ ] `avoid_complex_conditions` | C | professional | - | unread
- [ ] `avoid_deep_nesting` | C | professional | - | unread
- [ ] `avoid_excessive_expressions` | C | professional | - | unread
- [ ] `avoid_high_cyclomatic_complexity` | C | professional | - | unread
- [ ] `avoid_immediately_invoked_functions` | C | professional | - | unread
- [ ] `avoid_nested_shorthands` | C | professional | - | unread
- [ ] `prefer_moving_to_variable` | C | professional | - | unread

#### code_quality/getters_in_member_list_rules.dart (A 0, B 1, C 0)

- [ ] `getters_in_member_list` | B | pedantic | reorder | read

#### code_quality/initializers_ordering_rules.dart (A 0, B 1, C 0)

- [ ] `initializers_ordering` | B | pedantic | reorder | read

#### code_quality/mutable_tearoff_rules.dart (A 0, B 1, C 0)

- [ ] `mutable_tearoff` | B | professional | other | unread

#### code_quality/unnecessary_code_rules.dart (A 1, B 1, C 0)

- [ ] `avoid_unnecessary_parentheses` | A | comprehensive | remove-node (annotation/argument/token/initializer) | read
- [ ] `avoid_unnecessary_factory_constructor` | B | professional | other | read

#### codegen/freezed_rules.dart (A 1, B 7, C 3)

- [ ] `require_freezed_private_constructor` | A | recommended | insert argument/type/member | read
- [ ] `avoid_freezed_any_map_issue` | B | professional | add argument/member (value choice) | read
- [ ] `avoid_freezed_for_logic_classes` | B | professional | other | unread
- [ ] `avoid_freezed_invalid_annotation_target` | B | recommended | other | unread
- [ ] `prefer_freezed_default_values` | B | comprehensive | other | unread
- [ ] `prefer_freezed_for_data_classes` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_freezed_arrow_syntax` | B | recommended | other | read
- [ ] `require_freezed_lint_package` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_freezed_union_types` | C | professional | - | unread
- [ ] `require_freezed_explicit_json` | C | comprehensive | - | unread
- [ ] `require_freezed_json_converter` | C | professional | - | unread

#### codegen/generated_data_class_rules.dart (A 0, B 1, C 0)

- [ ] `prefer_generated_data_classes` | B | professional | other | unread

#### codegen/specify_unknown_enum_value_rules.dart (A 0, B 1, C 0)

- [ ] `specify_unknown_enum_value` | B | comprehensive | add argument/member (value choice) | unread

#### commerce/iap_rules.dart (A 0, B 2, C 2)

- [ ] `avoid_purchase_in_sandbox_production` | B | essential | other | unread
- [ ] `require_price_localization` | B | recommended | other | unread
- [ ] `avoid_entitlement_without_server` | C | professional | - | unread
- [ ] `prefer_grace_period_handling` | C | professional | - | unread

#### config/config_rules.dart (A 0, B 6, C 7)

- [ ] `avoid_hardcoded_config` | B | essential | other | unread
- [ ] `avoid_mixed_environments` | B | essential | other | unread
- [ ] `avoid_platform_specific_imports` | B | recommended | other | unread
- [ ] `avoid_string_env_parsing` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_semver_version` | B | recommended | other | unread
- [ ] `secure_pubspec_urls_strict` | B | recommended | other | unread
- [ ] `avoid_hardcoded_config_test` | C | professional | - | unread
- ~~`prefer_compile_time_config`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`prefer_flavor_configuration`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `pubspec_package_name_convention` | C | recommended | - | unread
- [ ] `require_config_validation` | C | professional | stub: never reports | read
- [ ] `require_feature_flag_type_safety` | C | recommended | - | unread
- [ ] `sort_pub_dependencies_extended` | C | comprehensive | - | unread

#### config/dart_sdk_34_deprecation_rules.dart (A 1, B 0, C 0)

- [ ] `avoid_deprecated_file_system_delete_event_is_directory` | A | recommended | replace with constant literal | read

#### config/dart_sdk_3_removal_rules.dart (A 1, B 4, C 4)

- [ ] `avoid_deprecated_network_interface_list_supported` | A | recommended | replace with constant literal | read
- [ ] `avoid_removed_abstract_class_instantiation_error` | B | recommended | error handling insertion | unread
- [ ] `avoid_removed_bidirectional_iterator` | B | recommended | other | unread
- [ ] `avoid_removed_cyclic_initialization_error` | B | recommended | error handling insertion | unread
- [ ] `avoid_removed_deferred_library` | B | recommended | other | unread
- [ ] `avoid_deprecated_has_next_iterator` | C | recommended | - | unread
- [ ] `avoid_removed_dart_developer_metrics` | C | recommended | - | unread
- [ ] `avoid_removed_fall_through_error` | C | recommended | - | unread
- [ ] `avoid_removed_nosuchmethoderror_default_constructor` | C | recommended | - | read

#### config/dart_sdk_migration_rules.dart (A 0, B 0, C 1)

- [ ] `prefer_primary_constructor` | C | professional | - | unread

#### config/flutter_sdk_migration_rules.dart (A 4, B 1, C 0)

- [ ] `avoid_legacy_jsboolean_return_assumptions` | A | recommended | remove-node (annotation/argument/token/initializer) | read
- [ ] `prefer_int_for_jsarray_with_length` | A | recommended | unwrap .toJS to Dart value | read
- [ ] `prefer_string_for_typeof_equals` | A | recommended | unwrap .toJS to Dart value | read
- [ ] `prefer_type_sync_over_is_link_sync` | A | recommended | constructor/API swap (args mapped 1:1) | read
- [ ] `avoid_removed_js_number_to_dart` | B | recommended | other | unread

#### config/migration_rules.dart (A 1, B 3, C 1)

- [ ] `prefer_pan_axis` | A | recommended | constructor/API swap (args mapped 1:1) | read
- [ ] `prefer_button_style_icon_alignment` | B | recommended | other | read
- [ ] `prefer_context_menu_builder` | B | recommended | other | read
- [ ] `prefer_key_event` | B | recommended | other | unread
- [ ] `avoid_deprecated_flutter_test_window` | C | recommended | - | unread

#### config/platform_rules.dart (A 0, B 1, C 2)

- [ ] `require_platform_check` | B | professional | wrap/guard | unread
- [ ] `prefer_platform_widget_adaptive` | C | recommended | - | unread
- [ ] `require_desktop_window_setup` | C | professional | - | unread

#### config/pubspec_constraint_rules.dart (A 0, B 0, C 10)

- [ ] `avoid_dependency_overrides` | C | recommended | - | unread
- [ ] `avoid_overly_wide_app_constraint` | C | comprehensive | - | unread
- [ ] `avoid_unbounded_dependency` | C | recommended | - | unread
- [ ] `flag_missing_workspace_member` | C | recommended | - | unread
- [ ] `prefer_caret_constraint_in_app` | C | professional | - | unread
- [ ] `prefer_pinned_version_syntax` | C | stylistic | - | unread
- [ ] `require_dependency_lower_bound` | C | professional | - | unread
- [ ] `require_sdk_upper_bound` | C | recommended | - | unread
- [ ] `workspace_dependency_version_sync` | C | recommended | - | unread
- [ ] `workspace_member_order` | C | recommended | - | unread

#### config/repo_integrity_rules.dart (A 0, B 0, C 1)

- [ ] `require_env_file_gitignore` | C | essential | - | unread

#### config/sdk_migration_batch2_rules.dart (A 1, B 4, C 1)

- [ ] `prefer_never_over_always_throws` | A | recommended | insert keyword/annotation | read
- [ ] `avoid_extending_html_native_class` | B | recommended | other | unread
- [ ] `avoid_extending_security_context` | B | recommended | other | unread
- [ ] `avoid_platform_constructor` | B | recommended | other | read
- [ ] `prefer_visibility_over_opacity_zero` | B | recommended | other | read
- [ ] `prefer_extracting_repeated_map_lookup` | C | recommended | - | unread

#### core/async_rules.dart (A 1, B 30, C 12)

- [ ] `prefer_specifying_future_value_type` | A | professional | insert argument/type/member | read
- [ ] `avoid_async_in_build` | B | essential | other | unread
- [ ] `avoid_dialog_context_after_async` | B | essential | wrap/guard | unread
- [ ] `avoid_future_then_in_async` | B | recommended | other | unread
- [ ] `avoid_multiple_stream_listeners` | B | recommended | other | unread
- [ ] `avoid_passing_async_when_sync_expected` | B | recommended | other | unread
- [ ] `avoid_sequential_awaits` | B | professional | other | unread
- [ ] `avoid_stream_subscription_in_field` | B | recommended | dispose/cancel insertion | unread
- [ ] `avoid_stream_sync_events` | B | professional | other | unread
- [ ] `avoid_stream_tostring` | B | recommended | other | unread
- [ ] `avoid_unassigned_stream_subscriptions` | B | essential | dispose/cancel insertion | unread
- [ ] `check_mounted_after_async` | B | essential | wrap/guard | unread
- [ ] `prefer_broadcast_stream` | B | recommended | other | unread
- [ ] `prefer_commenting_future_delayed` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_correct_future_return_type` | B | professional | add argument/member (value choice) | read
- [ ] `prefer_correct_stream_return_type` | B | professional | add argument/member (value choice) | read
- [ ] `prefer_future_wait` | B | comprehensive | other | unread
- [ ] `prefer_stream_distinct` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_stream_transformer` | B | professional | other | unread
- [ ] `require_completer_error_handling` | B | professional | other | unread
- [ ] `require_feature_flag_default` | B | essential | other | unread
- [ ] `require_future_timeout` | B | professional | other | unread
- [ ] `require_future_wait_error_handling` | B | professional | add argument/member (value choice) | unread
- [ ] `require_location_timeout` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_mounted_check_after_await` | B | essential | wrap/guard | unread
- [ ] `require_network_status_check` | B | recommended | other | unread
- [ ] `require_pending_changes_indicator` | B | professional | other | unread
- [ ] `require_stream_controller_close` | B | essential | dispose/cancel insertion | unread
- [ ] `require_stream_error_handling` | B | recommended | error handling insertion | unread
- [ ] `require_stream_on_done` | B | professional | add argument/member (value choice) | unread
- [ ] `require_websocket_message_validation` | B | essential | error handling insertion | unread
- [ ] `avoid_future_in_build` | C | essential | - | unread
- [ ] `avoid_nested_futures` | C | professional | - | unread
- [ ] `avoid_nested_streams_and_futures` | C | professional | - | unread
- [ ] `avoid_sync_on_every_change` | C | recommended | - | unread
- [ ] `prefer_assigning_await_expressions` | C | professional | - | unread
- [ ] `prefer_async_await` | C | professional | - | unread
- [ ] `prefer_async_init_state` | C | recommended | - | unread
- ~~`prefer_cancellation_token_pattern`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `prefer_streams_over_polling` | C | professional | - | unread
- ~~`require_cancellable_operations`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`require_stream_cancel_on_error`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`require_subscription_composite`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### core/avoid_equals_and_hash_code_on_mutable_classes_extended_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_equals_and_hash_code_on_mutable_classes_extended` | B | essential | other | unread

#### core/avoid_futureor_return_type_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_futureor_return_type` | B | recommended | other | unread

#### core/class_constructor_rules.dart (A 0, B 13, C 6)

- [ ] `avoid_accessing_other_classes_private_members` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_declaring_call_method` | B | professional | other | unread
- [ ] `avoid_field_initializers_in_const_classes_relaxed` | B | professional | other | read
- [ ] `avoid_incomplete_copy_with` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_non_empty_constructor_bodies` | B | professional | other | unread
- [ ] `avoid_unmarked_public_class` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_unused_constructor_parameters_skip_private` | B | recommended | other | unread
- [ ] `prefer_asserts_in_initializer_lists_safe` | B | professional | reorder | read
- [ ] `prefer_base_class` | B | professional | other | unread
- [ ] `prefer_factory_constructor` | B | stylistic | other | unread
- [ ] `prefer_interface_class` | B | professional | other | unread
- [ ] `prefer_non_const_constructors` | B | stylistic | other | read
- [ ] `proper_super_calls` | B | professional | dispose/cancel insertion | read
- [ ] `avoid_generics_shadowing` | C | professional | - | unread
- [ ] `avoid_referencing_subclasses` | C | professional | - | unread
- [ ] `avoid_renaming_representation_getters` | C | professional | - | unread
- [ ] `avoid_variable_shadowing` | C | recommended | - | unread
- [ ] `prefer_private_extension_type_field` | C | professional | - | unread
- [ ] `require_late_access_check` | C | professional | - | unread

#### core/compound_performance_rules.dart (A 0, B 4, C 3)

- [ ] `avoid_clip_path_in_animated_builder` | B | recommended | other | unread
- [ ] `avoid_opacity_in_animated_builder` | B | recommended | other | unread
- [ ] `avoid_opacity_in_scrollable` | B | recommended | other | unread
- [ ] `prefer_static_final_for_session_constant` | B | professional | other | unread
- [ ] `avoid_backdrop_filter_in_scrollable` | C | recommended | - | unread
- [ ] `avoid_image_filter_in_scrollable` | C | recommended | - | unread
- [ ] `avoid_shader_mask_in_scrollable` | C | recommended | - | unread

#### core/context_rules.dart (A 0, B 6, C 3)

- [ ] `avoid_context_across_async` | B | essential | wrap/guard | unread
- [ ] `avoid_context_after_await_in_static` | B | essential | other | unread
- [ ] `avoid_context_dependency_in_callback` | B | essential | other | unread
- [ ] `avoid_context_in_async_static` | B | recommended | other | unread
- [ ] `avoid_context_in_static_methods` | B | professional | other | unread
- [ ] `avoid_storing_context` | B | essential | other | unread
- ~~`prefer_closest_context`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_context_in_build_descendants` | C | professional | stub: never reports | read
- [ ] `use_closest_build_context` | C | professional | stub: never reports | read

#### core/document_enum_rules.dart (A 0, B 1, C 0)

- [ ] `document_enum` | B | pedantic | add argument/member (value choice) | unread

#### core/documentation_rules.dart (A 1, B 10, C 1)

- [ ] `unintended_html_in_doc_comment_strict` | A | comprehensive | whitespace/comment text | read
- [ ] `prefer_correct_throws` | B | professional | add argument/member (value choice) | unread
- [ ] `require_complex_logic_comments` | B | professional | add argument/member (value choice) | unread
- [ ] `require_deprecation_message` | B | recommended | other | unread
- [ ] `require_example_in_documentation` | B | professional | add argument/member (value choice) | unread
- [ ] `require_exception_documentation` | B | professional | add argument/member (value choice) | unread
- [ ] `require_parameter_documentation` | B | professional | add argument/member (value choice) | unread
- [ ] `require_public_api_documentation` | B | professional | add argument/member (value choice) | unread
- [ ] `require_return_documentation` | B | professional | add argument/member (value choice) | unread
- [ ] `uri_does_not_exist_in_doc_import` | B | comprehensive | other | unread
- [ ] `verify_documented_parameters_exist` | B | professional | other | unread
- [ ] `avoid_misleading_documentation` | C | professional | - | unread

#### core/is_future_rules.dart (A 0, B 1, C 0)

- [ ] `is_future` | B | recommended | other | unread

#### core/naming_style_rules.dart (A 2, B 9, C 21)

- [ ] `prefer_correct_error_name` | A | professional | local rename | read
- [ ] `prefer_correct_setter_parameter_name` | A | stylistic | local rename | read
- [ ] `avoid_non_ascii_symbols` | B | professional | other | unread
- [ ] `match_lib_folder_structure` | B | professional | other | unread
- [ ] `prefer_correct_identifier_length` | B | professional | other | unread
- [ ] `prefer_enhanced_enums` | B | professional | other | unread
- [ ] `prefer_explicit_parameter_names` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_kebab_tag_name` | B | stylistic | other | unread
- [ ] `prefer_named_extensions` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_no_getter_prefix` | B | stylistic | other | unread
- [ ] `prefer_prefixed_global_constants` | B | professional | other | unread
- [ ] `match_class_name_pattern` | C | recommended | - | unread
- [ ] `match_getter_setter_field_names` | C | professional | - | unread
- [ ] `match_positional_field_names_on_assignment` | C | professional | - | unread
- [ ] `prefer_adjective_bool_getters` | C | professional | - | unread
- [ ] `prefer_base_prefix` | C | stylistic | - | unread
- [ ] `prefer_boolean_prefixes` | C | stylistic | - | unread
- [ ] `prefer_boolean_prefixes_for_locals` | C | stylistic | - | unread
- [ ] `prefer_boolean_prefixes_for_params` | C | stylistic | - | unread
- [ ] `prefer_correct_callback_field_name` | C | stylistic | - | unread
- [ ] `prefer_correct_handler_name` | C | stylistic | - | unread
- [ ] `prefer_correct_package_name` | C | recommended | - | unread
- [ ] `prefer_extension_suffix` | C | stylistic | - | unread
- [ ] `prefer_i_prefix_interfaces` | C | stylistic | - | unread
- [ ] `prefer_impl_suffix` | C | stylistic | - | unread
- [ ] `prefer_lowercase_constants` | C | recommended | - | unread
- [ ] `prefer_match_file_name` | C | professional | - | unread
- [ ] `prefer_mixin_prefix` | C | stylistic | - | unread
- [ ] `prefer_no_i_prefix_interfaces` | C | stylistic | - | unread
- [ ] `prefer_noun_class_names` | C | professional | - | unread
- [ ] `prefer_typedef_for_callbacks` | C | professional | - | unread
- [ ] `prefer_verb_method_names` | C | professional | - | unread

#### core/performance_rules.dart (A 1, B 36, C 11)

- [ ] `prefer_static_const_widgets` | A | professional | insert keyword/annotation | read
- [ ] `avoid_animation_in_large_list` | B | professional | other | unread
- [ ] `avoid_blocking_database_ui` | B | recommended | other | unread
- [ ] `avoid_cache_stampede` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_controller_in_build` | B | recommended | dispose/cancel insertion | unread
- [ ] `avoid_expensive_build` | B | recommended | other | unread
- [ ] `avoid_expensive_computation_in_build` | B | professional | other | unread
- [ ] `avoid_finalizer_misuse` | B | comprehensive | dispose/cancel insertion | unread
- [ ] `avoid_full_sync_on_every_launch` | B | professional | other | unread
- [ ] `avoid_global_key_misuse` | B | professional | other | unread
- [ ] `avoid_json_in_main` | B | professional | other | unread
- [ ] `avoid_large_list_copy` | B | recommended | other | unread
- [ ] `avoid_memory_intensive_operations` | B | recommended | other | unread
- [ ] `avoid_money_arithmetic_on_double` | B | recommended | other | unread
- [ ] `avoid_object_creation_in_hot_loops` | B | pedantic | other | unread
- [ ] `avoid_rebuild_on_scroll` | B | recommended | dispose/cancel insertion | unread
- [ ] `avoid_scroll_listener_in_build` | B | essential | dispose/cancel insertion | read
- [ ] `avoid_setstate_in_build` | B | essential | reorder | unread
- [ ] `avoid_string_concatenation_loop` | B | recommended | other | unread
- [ ] `avoid_widget_creation_in_loop` | B | professional | other | unread
- [ ] `prefer_binary_format` | B | comprehensive | other | unread
- [ ] `prefer_builder_for_conditional` | B | professional | wrap/guard | unread
- [ ] `prefer_compute_for_heavy_work` | B | professional | other | unread
- [ ] `prefer_element_rebuild` | B | comprehensive | other | unread
- [ ] `prefer_image_precache` | B | comprehensive | other | unread
- [ ] `prefer_layout_builder_over_media_query` | B | comprehensive | other | unread
- [ ] `prefer_lazy_loading_images` | B | essential | other | unread
- [ ] `prefer_native_file_dialogs` | B | professional | other | unread
- [ ] `prefer_value_listenable_builder` | B | recommended | other | unread
- [ ] `require_dispose_pattern` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_image_cache_management` | B | professional | dispose/cancel insertion | unread
- [ ] `require_isolate_for_heavy` | B | professional | other | unread
- [ ] `require_item_extent_for_large_lists` | B | professional | add argument/member (value choice) | unread
- [ ] `require_keys_in_animated_lists` | B | professional | add argument/member (value choice) | unread
- [ ] `require_list_preallocate` | B | comprehensive | other | unread
- [ ] `require_menu_bar_for_desktop` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_repaint_boundary` | B | comprehensive | wrap/guard | unread
- [ ] `avoid_blocking_main_thread` | C | essential | - | unread
- [ ] `avoid_calling_of_in_build` | C | professional | - | unread
- [ ] `avoid_closure_memory_leak` | C | recommended | - | unread
- [ ] `avoid_excessive_widget_depth` | C | comprehensive | - | unread
- [ ] `avoid_text_span_in_build` | C | professional | - | unread
- [ ] `prefer_cached_getter` | C | professional | - | unread
- ~~`prefer_disk_cache_for_persistence`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `prefer_inherited_widget_cache` | C | comprehensive | - | unread
- [ ] `prefer_pool_pattern` | C | comprehensive | - | unread
- [ ] `require_widget_key_strategy` | C | professional | - | unread
- [ ] `require_window_close_confirmation` | C | recommended | - | unread

#### core/state_management_rules.dart (A 0, B 7, C 3)

- [ ] `avoid_collection_mutating_methods` | B | professional | other | unread
- [ ] `avoid_stateful_without_state` | B | professional | other | unread
- [ ] `avoid_static_state` | B | professional | other | unread
- [ ] `prefer_immutable_selector_value` | B | comprehensive | other | unread
- [ ] `prefer_optimistic_updates` | B | professional | error handling insertion | unread
- [ ] `require_notify_listeners` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_value_notifier_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `avoid_global_key_in_build` | C | essential | - | unread
- [ ] `avoid_setstate_in_large_state_class` | C | professional | - | unread
- [ ] `require_stream_controller_dispose` | C | essential | - | unread

#### data/avoid_dynamic_calls_extended_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_dynamic_calls_extended` | B | recommended | other | unread

#### data/collection_rules.dart (A 2, B 14, C 3)

- [ ] `prefer_add_all` | A | professional | expression rewrite | read
- [ ] `prefer_null_aware_elements` | A | professional | expression rewrite | read
- [ ] `avoid_collection_equality_checks` | B | recommended | other | unread
- [ ] `avoid_function_literals_in_foreach_calls_no_maps` | B | stylistic | other | read
- [ ] `avoid_unsafe_collection_methods` | B | essential | wrap/guard | unread
- [ ] `avoid_unsafe_reduce` | B | essential | wrap/guard | unread
- [ ] `non_constant_map_element` | B | essential | other | read
- [ ] `prefer_constructor_over_literals` | B | stylistic | other | read
- [ ] `prefer_fold_over_reduce` | B | stylistic | other | unread
- [ ] `prefer_for_elements_to_map_from_iterable` | B | professional | other | read
- [ ] `prefer_for_in_over_foreach` | B | stylistic | other | read
- [ ] `prefer_foreach_over_map_entries` | B | stylistic | other | read
- [ ] `prefer_inlined_adds_strict` | B | recommended | other | read
- [ ] `prefer_iterable_operations` | B | professional | other | read
- [ ] `prefer_set_for_lookup` | B | professional | other | unread
- [ ] `require_key_for_collection` | B | recommended | reorder | unread
- [ ] `avoid_unreachable_for_loop` | C | essential | - | unread
- [ ] `map_keys_ordering` | C | stylistic | - | unread
- [ ] `prefer_asmap_over_indexed_iteration` | C | recommended | - | unread

#### data/equality_rules.dart (A 0, B 1, C 1)

- [ ] `avoid_null_checks_in_equality_operators_extended` | B | recommended | other | read
- [ ] `no_equal_arguments` | C | recommended | - | unread

#### data/json_datetime_rules.dart (A 1, B 8, C 3)

- [ ] `prefer_duration_constants` | A | stylistic | expression rewrite | read
- [ ] `avoid_datetime_now_in_tests` | B | essential | other | unread
- [ ] `avoid_not_encodable_in_to_json` | B | recommended | other | unread
- [ ] `prefer_correct_json_casts` | B | professional | other | unread
- [ ] `prefer_explicit_json_keys` | B | recommended | other | unread
- [ ] `prefer_iso8601_dates` | B | professional | other | unread
- [ ] `prefer_json_codegen` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_json_serializable` | B | recommended | other | unread
- [ ] `require_timezone_display` | B | recommended | add argument/member (value choice) | unread
- ~~`require_json_date_format_consistency`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_json_decode_try_catch` | C | recommended | - | unread
- [ ] `require_json_schema_validation` | C | professional | - | unread

#### data/money_rules.dart (A 0, B 1, C 1)

- [ ] `require_currency_code_with_amount` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_double_for_money` | C | essential | - | unread

#### data/no_direct_iterable_access_rules.dart (A 0, B 1, C 0)

- [ ] `no_direct_iterable_access` | B | professional | wrap/guard | unread

#### data/numeric_literal_rules.dart (A 0, B 0, C 4)

- [ ] `no_magic_number` | C | professional | - | unread
- [ ] `no_magic_number_in_tests` | C | comprehensive | - | unread
- [ ] `no_magic_string` | C | professional | - | unread
- [ ] `no_magic_string_in_tests` | C | comprehensive | - | unread

#### data/record_pattern_rules.dart (A 2, B 9, C 6)

- [ ] `prefer_sorted_pattern_fields` | A | stylistic | misc single-rule | read
- [ ] `prefer_sorted_record_fields` | A | stylistic | misc single-rule | read
- [ ] `avoid_bottom_type_in_patterns` | B | recommended | other | unread
- [ ] `avoid_bottom_type_in_records` | B | recommended | other | unread
- [ ] `avoid_mixing_named_and_positional_fields` | B | professional | other | unread
- [ ] `avoid_nested_records` | B | professional | other | unread
- [ ] `avoid_one_field_records` | B | professional | other | unread
- [ ] `avoid_positional_record_field_access` | B | professional | reorder | unread
- [ ] `avoid_single_field_destructuring` | B | professional | other | unread
- [ ] `prefer_pattern_destructuring` | B | professional | other | unread
- [ ] `prefer_simpler_patterns_null_check` | B | professional | other | unread
- [ ] `avoid_extensions_on_records` | C | professional | - | unread
- [ ] `avoid_function_type_in_records` | C | professional | - | unread
- [ ] `avoid_keywords_in_wildcard_pattern` | C | recommended | - | unread
- [ ] `avoid_long_records` | C | professional | - | unread
- [ ] `move_records_to_typedefs` | C | professional | - | unread
- [ ] `prefer_class_destructuring` | C | professional | stub: never reports | read

#### data/type_rules.dart (A 2, B 14, C 6)

- [ ] `external_with_initializer` | A | comprehensive | remove-node (annotation/argument/token/initializer) | read
- [ ] `type_check_with_null` | A | comprehensive | expression rewrite | read
- [ ] `argument_must_be_native` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `avoid_collection_methods_with_unrelated_types` | B | recommended | other | unread
- [ ] `avoid_dynamic_type` | B | professional | other | unread
- [ ] `avoid_implicitly_nullable_extension_types` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_nullable_interpolation` | B | recommended | add argument/member (value choice) | read
- [ ] `avoid_nullable_tostring` | B | professional | other | unread
- [ ] `avoid_unrelated_type_assertions` | B | recommended | other | unread
- [ ] `duplicate_field_name` | B | essential | other | unread
- [ ] `invalid_extension_argument_count` | B | essential | other | unread
- [ ] `invalid_runtime_check_with_js_interop_types` | B | comprehensive | error handling insertion | unread
- [ ] `invalid_visible_outside_template_annotation` | B | comprehensive | other | unread
- [ ] `prefer_explicit_function_type` | B | professional | other | unread
- [ ] `prefer_result_type` | B | professional | add argument/member (value choice) | unread
- [ ] `subtype_of_disallowed_type` | B | essential | other | unread
- [ ] `abi_specific_integer_invalid` | C | essential | - | unread
- [ ] `avoid_casting_to_extension_type` | C | recommended | - | unread
- [ ] `avoid_shadowing_type_parameters_class_methods` | C | recommended | - | unread
- [ ] `invalid_field_name` | C | essential | - | unread
- [ ] `prefer_correct_type_name` | C | recommended | - | unread
- [ ] `prefer_inline_function_types` | C | stylistic | - | unread

#### data/type_safety_rules.dart (A 0, B 13, C 2)

- [ ] `avoid_dynamic_json_access` | B | professional | other | unread
- [ ] `avoid_type_casts` | B | comprehensive | other | unread
- [ ] `avoid_unrelated_type_casts` | B | recommended | other | unread
- [ ] `avoid_unsafe_cast` | B | recommended | other | unread
- [ ] `prefer_constrained_generics` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_explicit_type_arguments` | B | stylistic | add argument/member (value choice) | unread
- [ ] `prefer_specific_numeric_types` | B | pedantic | other | unread
- [ ] `require_covariant_documentation` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_enum_unknown_value` | B | professional | add argument/member (value choice) | unread
- [ ] `require_futureor_documentation` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_null_safe_extensions` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_null_safe_json_access` | B | recommended | other | unread
- [ ] `require_safe_json_parsing` | B | recommended | other | unread
- [ ] `avoid_dynamic_json_chains` | C | recommended | - | unread
- [ ] `require_validator_return_null` | C | recommended | - | unread

#### data/use_compare_without_case_rules.dart (A 0, B 1, C 0)

- [ ] `use_compare_without_case` | B | pedantic | other | unread

#### flow/control_flow_rules.dart (A 2, B 10, C 7)

- [ ] `avoid_unnecessary_else_after_control_flow` | A | recommended | reuse existing fix class | read
- [ ] `prefer_conditional_expressions` | A | stylistic | reuse existing fix class | read
- [ ] `avoid_constant_switches` | B | recommended | other | read
- [ ] `avoid_exit_outside_entrypoint` | B | recommended | other | unread
- [ ] `avoid_unnecessary_conditionals` | B | recommended | other | read
- [ ] `no_equal_conditions` | B | recommended | other | unread
- [ ] `prefer_correct_switch_length` | B | professional | other | unread
- [ ] `prefer_if_elements_to_conditional_expressions_null_branch` | B | recommended | wrap/guard | read
- [ ] `prefer_no_continue_statement` | B | stylistic | other | unread
- [ ] `prefer_when_guard_over_if` | B | professional | wrap/guard | read
- [ ] `return_in_generator` | B | essential | other | unread
- [ ] `yield_in_non_generator` | B | essential | other | unread
- [ ] `avoid_if_with_many_branches` | C | professional | - | unread
- [ ] `avoid_labeled_statements` | C | comprehensive | - | unread
- [ ] `avoid_nested_assignments` | C | recommended | - | unread
- [ ] `avoid_nested_conditional_expressions` | C | professional | - | unread
- [ ] `avoid_nested_switch_expressions` | C | professional | - | unread
- [ ] `avoid_nested_switches` | C | professional | - | unread
- [ ] `avoid_nested_try` | C | professional | - | unread

#### flow/duplicate_value_rules.dart (A 0, B 1, C 0)

- [ ] `duplicate_value` | B | recommended | other | unread

#### flow/error_handling_rules.dart (A 1, B 11, C 11)

- [ ] `avoid_catch_all` | A | essential | insert keyword/annotation | read
- [ ] `avoid_assert_in_production` | B | essential | wrap/guard | unread
- [ ] `avoid_losing_stack_trace` | B | essential | other | unread
- [ ] `avoid_uncaught_future_errors` | B | essential | error handling insertion | unread
- [ ] `handle_throwing_invocations` | B | professional | wrap/guard | unread
- [ ] `require_app_startup_error_handling` | B | essential | error handling insertion | unread
- [ ] `require_async_error_documentation` | B | comprehensive | error handling insertion | unread
- [ ] `require_cache_key_determinism` | B | essential | other | unread
- [ ] `require_error_boundary` | B | professional | add argument/member (value choice) | unread
- [ ] `require_finally_cleanup` | B | professional | dispose/cancel insertion | unread
- [ ] `require_notification_action_handling` | B | professional | wrap/guard | unread
- [ ] `require_permission_permanent_denial_handling` | B | recommended | wrap/guard | unread
- [ ] `avoid_exception_in_constructor` | C | recommended | - | unread
- [ ] `avoid_generic_exceptions` | C | recommended | - | unread
- [ ] `avoid_nested_try_statements` | C | comprehensive | - | unread
- [ ] `avoid_print_error` | C | essential | - | unread
- [ ] `prefer_result_pattern` | C | professional | - | unread
- ~~`prefer_zone_error_handler`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_error_context` | C | professional | - | unread
- ~~`require_error_context_in_logs`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_error_handling_graceful` | C | essential | - | unread
- ~~`require_error_message_clarity`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`require_error_recovery`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### flow/exception_rules.dart (A 0, B 1, C 1)

- [ ] `avoid_non_final_exception_class_fields` | B | recommended | other | read
- [ ] `avoid_throw_objects_without_tostring` | C | professional | - | unread

#### flow/prefer_typed_exceptions_rules.dart (A 0, B 0, C 1)

- [ ] `prefer_typed_exceptions` | C | comprehensive | - | unread

#### hardware/bluetooth_hardware_rules.dart (A 0, B 8, C 2)

- [ ] `avoid_bluetooth_scan_without_timeout` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_ble_mtu_negotiation` | B | comprehensive | other | unread
- [ ] `require_audio_focus_handling` | B | professional | other | unread
- [ ] `require_ble_disconnect_handling` | B | recommended | other | unread
- [ ] `require_bluetooth_state_check` | B | recommended | other | unread
- [ ] `require_geolocator_error_handling` | B | professional | error handling insertion | unread
- [ ] `require_geolocator_permission_check` | B | essential | other | unread
- [ ] `require_geolocator_service_enabled` | B | professional | other | unread
- [ ] `require_geolocator_stream_cancel` | C | professional | - | unread
- [ ] `require_qr_permission_check` | C | essential | - | unread

#### media/image_rules.dart (A 0, B 22, C 2)

- [ ] `avoid_cached_image_unbounded_list` | B | essential | add argument/member (value choice) | unread
- [ ] `avoid_cached_image_web` | B | recommended | other | unread
- [ ] `avoid_image_picker_large_files` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_image_rebuild_on_scroll` | B | comprehensive | other | unread
- [ ] `avoid_unbounded_image_in_full_bleed_container` | B | professional | other | unread
- [ ] `prefer_cached_image_cache_manager` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_cached_image_fade_animation` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_clipboard_feedback` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_image_picker_request_full_metadata` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_image_size_constraints` | B | professional | other | unread
- [ ] `prefer_video_loading_placeholder` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_cached_image_device_pixel_ratio` | B | professional | other | unread
- [ ] `require_cached_image_dimensions` | B | essential | add argument/member (value choice) | unread
- [ ] `require_cached_image_error_widget` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_cached_image_placeholder` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_exif_handling` | B | professional | other | unread
- [ ] `require_image_cache_dimensions` | B | essential | add argument/member (value choice) | unread
- [ ] `require_image_error_fallback` | B | professional | add argument/member (value choice) | unread
- [ ] `require_image_loading_placeholder` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_image_stream_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_media_loading_state` | B | essential | wrap/guard | unread
- [ ] `require_pdf_loading_indicator` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_avatar_fallback` | C | recommended | - | unread
- ~~`require_image_memory_cache_limit`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### media/media_rules.dart (A 0, B 1, C 2)

- [ ] `prefer_camera_resolution_selection` | B | professional | other | unread
- [ ] `avoid_audio_in_background_without_config` | C | essential | - | unread
- [ ] `prefer_audio_session_config` | C | professional | - | unread

#### network/api_network_rules.dart (A 0, B 26, C 13)

- [ ] `avoid_over_fetching` | B | professional | other | unread
- [ ] `avoid_redundant_requests` | B | comprehensive | other | unread
- [ ] `avoid_websocket_without_heartbeat` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_api_pagination` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_streaming_response` | B | professional | other | unread
- [ ] `require_accept_encoding_header` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_api_response_validation` | B | professional | other | unread
- [ ] `require_cancel_token` | B | professional | dispose/cancel insertion | unread
- [ ] `require_connectivity_check` | B | professional | other | unread
- [ ] `require_connectivity_subscription_cancel` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_content_type_check` | B | professional | other | unread
- [ ] `require_content_type_validation` | B | professional | other | unread
- [ ] `require_geolocator_timeout` | B | professional | other | unread
- [ ] `require_http_status_check` | B | recommended | wrap/guard | unread
- [ ] `require_image_picker_error_handling` | B | professional | dispose/cancel insertion | unread
- [ ] `require_image_picker_result_handling` | B | professional | wrap/guard | unread
- [ ] `require_notification_handler_top_level` | B | recommended | other | unread
- [ ] `require_notification_permission_android13` | B | professional | other | unread
- [ ] `require_permission_denied_handling` | B | professional | other | unread
- [ ] `require_permission_rationale` | B | comprehensive | other | unread
- [ ] `require_permission_status_check` | B | professional | other | unread
- [ ] `require_response_caching` | B | professional | add argument/member (value choice) | unread
- [ ] `require_retry_logic` | B | professional | wrap/guard | unread
- [ ] `require_sqflite_migration` | B | professional | other | unread
- [ ] `require_sse_subscription_cancel` | B | essential | dispose/cancel insertion | unread
- [ ] `require_url_launcher_error_handling` | B | professional | error handling insertion | unread
- [ ] `avoid_cached_image_in_build` | C | comprehensive | - | unread
- [ ] `avoid_hardcoded_api_urls` | C | recommended | - | unread
- [ ] `prefer_batch_requests` | C | professional | - | unread
- [ ] `prefer_http_connection_reuse` | C | comprehensive | - | unread
- ~~`prefer_stale_while_revalidate`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_analytics_event_naming` | C | professional | - | unread
- [ ] `require_api_error_mapping` | C | professional | - | unread
- ~~`require_api_version_handling`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_image_picker_source_choice` | C | comprehensive | - | unread
- [ ] `require_offline_indicator` | C | professional | - | unread
- [ ] `require_ssl_pinning_sensitive` | C | professional | - | unread
- [ ] `require_typed_api_response` | C | professional | - | unread
- [ ] `require_websocket_reconnection` | C | essential | - | unread

#### network/connectivity_rules.dart (A 0, B 4, C 2)

- [ ] `avoid_connectivity_equals_internet` | B | essential | other | unread
- [ ] `prefer_internet_connection_checker` | B | professional | other | unread
- [ ] `require_connectivity_error_handling` | B | recommended | error handling insertion | unread
- [ ] `require_connectivity_timeout` | B | essential | add argument/member (value choice) | unread
- [ ] `prefer_connectivity_debounce` | C | professional | stub: never reports | read
- ~~`require_connectivity_resume_check`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### packages/app_links_rules.dart (A 0, B 3, C 0)

- [ ] `app_links_listen_in_build` | B | recommended | dispose/cancel insertion | unread
- [ ] `app_links_uncaught_stream_error` | B | comprehensive | error handling insertion | unread
- [ ] `avoid_app_links_sensitive_params` | B | essential | other | unread

#### packages/audioplayers_rules.dart (A 0, B 5, C 0)

- [ ] `audioplayers_hardcoded_volume_above_one` | B | recommended | other | unread
- [ ] `audioplayers_low_latency_with_seek` | B | recommended | other | unread
- [ ] `audioplayers_low_latency_with_stream_listen` | B | recommended | other | unread
- [ ] `audioplayers_pool_not_disposed` | B | comprehensive | dispose/cancel insertion | unread
- [ ] `audioplayers_release_mode_loop_with_complete_listener` | B | professional | other | unread

#### packages/auto_route_rules.dart (A 0, B 6, C 1)

- [ ] `avoid_auto_route_context_navigation` | B | professional | other | unread
- [ ] `avoid_auto_route_keep_history_misuse` | B | professional | other | unread
- [ ] `prefer_auto_route_path_params_simple` | B | professional | other | unread
- [ ] `prefer_auto_route_typed_args` | B | professional | other | unread
- [ ] `require_auto_route_full_hierarchy` | B | essential | other | unread
- [ ] `require_auto_route_guard_resume` | B | essential | add argument/member (value choice) | unread
- ~~`require_auto_route_deep_link_config`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### packages/avoid_implementing_value_types_extended_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_implementing_value_types_extended` | B | comprehensive | other | read

#### packages/awesome_notifications_rules.dart (A 1, B 5, C 0)

- [ ] `awesome_notifications_missing_pragma_annotation` | A | recommended | insert keyword/annotation | read
- [ ] `awesome_notifications_create_without_permission_check` | B | recommended | wrap/guard | unread
- [ ] `awesome_notifications_handler_wrong_parameter_type` | B | essential | other | unread
- [ ] `awesome_notifications_listeners_before_display` | B | professional | reorder | unread
- [ ] `awesome_notifications_non_static_listener` | B | essential | other | unread
- [ ] `awesome_notifications_undeclared_channel_key` | B | recommended | add argument/member (value choice) | unread

#### packages/bloc_rules.dart (A 1, B 43, C 10)

- [ ] `prefer_bloc_extensions` | A | professional | constructor/API swap (args mapped 1:1) | read
- [ ] `avoid_bloc_business_logic_in_ui` | B | recommended | other | unread
- [ ] `avoid_bloc_emit_after_close` | B | recommended | wrap/guard | unread
- [ ] `avoid_bloc_event_mutation` | B | essential | other | unread
- [ ] `avoid_bloc_listen_in_build` | B | recommended | other | unread
- [ ] `avoid_bloc_map_event_to_state` | B | comprehensive | other | unread
- [ ] `avoid_bloc_public_fields` | B | recommended | other | unread
- [ ] `avoid_bloc_public_methods` | B | professional | other | unread
- [ ] `avoid_bloc_state_mutation` | B | recommended | other | unread
- [ ] `avoid_duplicate_bloc_event_handlers` | B | essential | other | unread
- [ ] `avoid_existing_instances_in_bloc_provider` | B | essential | other | unread
- [ ] `avoid_instantiating_in_bloc_value_provider` | B | essential | other | unread
- [ ] `avoid_long_event_handlers` | B | professional | other | unread
- [ ] `avoid_passing_bloc_to_bloc` | B | recommended | other | unread
- [ ] `avoid_passing_build_context_to_blocs` | B | recommended | reorder | unread
- [ ] `avoid_returning_value_from_cubit_methods` | B | recommended | other | unread
- [ ] `avoid_yield_in_on_event` | B | essential | other | read
- [ ] `check_is_not_closed_after_async_gap` | B | essential | wrap/guard | read
- [ ] `emit_new_bloc_state_instances` | B | essential | other | unread
- [ ] `prefer_bloc_listener_for_side_effects` | B | professional | other | unread
- [ ] `prefer_bloc_transform` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_copy_with_for_state` | B | essential | other | unread
- [ ] `prefer_correct_bloc_provider` | B | recommended | other | unread
- [ ] `prefer_cubit_for_simple` | B | professional | other | unread
- [ ] `prefer_cubit_for_simple_state` | B | comprehensive | other | unread
- [ ] `prefer_immutable_bloc_events` | B | comprehensive | other | read
- [ ] `prefer_immutable_bloc_state` | B | comprehensive | other | read
- [ ] `prefer_multi_bloc_provider` | B | recommended | other | unread
- [ ] `prefer_sealed_bloc_events` | B | comprehensive | other | unread
- [ ] `prefer_sealed_bloc_state` | B | comprehensive | other | unread
- [ ] `prefer_sealed_events` | B | professional | other | read
- [ ] `require_bloc_close` | B | essential | dispose/cancel insertion | unread
- [ ] `require_bloc_consumer_when_both` | B | comprehensive | other | unread
- [ ] `require_bloc_error_state` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_bloc_event_sealed` | B | comprehensive | other | read
- [ ] `require_bloc_initial_state` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_bloc_loading_state` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_bloc_manual_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_bloc_observer` | B | professional | add argument/member (value choice) | unread
- [ ] `require_bloc_selector` | B | professional | other | unread
- [ ] `require_bloc_transformer` | B | professional | add argument/member (value choice) | unread
- [ ] `require_error_state` | B | essential | add argument/member (value choice) | unread
- [ ] `require_immutable_bloc_state` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_initial_state` | B | essential | other | unread
- [ ] `avoid_bloc_context_dependency` | C | essential | - | unread
- [ ] `avoid_bloc_in_bloc` | C | recommended | - | unread
- [ ] `avoid_cubit_usage` | C | stylistic | - | unread
- [ ] `avoid_large_bloc` | C | professional | - | unread
- [ ] `avoid_overengineered_bloc_states` | C | professional | - | unread
- [ ] `prefer_bloc_event_suffix` | C | stylistic | - | unread
- [ ] `prefer_bloc_hydration` | C | recommended | - | unread
- [ ] `prefer_bloc_state_suffix` | C | stylistic | - | unread
- [ ] `require_bloc_repository_abstraction` | C | comprehensive | - | unread
- [ ] `require_bloc_repository_injection` | C | professional | - | unread

#### packages/cached_network_image_rules.dart (A 0, B 2, C 1)

- [ ] `require_cached_image_provider_dimensions` | B | professional | add argument/member (value choice) | unread
- [ ] `require_cached_image_provider_error_listener` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `avoid_inline_cache_manager_construction` | C | professional | - | unread

#### packages/connectivity_plus_rules.dart (A 0, B 1, C 0)

- [ ] `connectivity_satellite_missing` | B | comprehensive | wrap/guard | unread

#### packages/device_calendar_plus_rules.dart (A 0, B 3, C 0)

- [ ] `device_calendar_plus_all_day_event_utc_conversion` | B | comprehensive | other | unread
- [ ] `device_calendar_plus_empty_update_event` | B | comprehensive | other | unread
- [ ] `device_calendar_plus_missing_permission_check` | B | comprehensive | other | unread

#### packages/device_calendar_rules.dart (A 0, B 8, C 0)

- [ ] `device_calendar_event_missing_calendar_id` | B | comprehensive | other | unread
- [ ] `device_calendar_event_utc_timezone` | B | comprehensive | other | unread
- [ ] `device_calendar_missing_permission_check` | B | comprehensive | other | unread
- [ ] `device_calendar_result_data_before_success_check` | B | comprehensive | wrap/guard | unread
- [ ] `device_calendar_retrieve_events_empty_params` | B | comprehensive | other | unread
- [ ] `device_calendar_retrieve_events_missing_end_date` | B | comprehensive | other | unread
- [ ] `device_calendar_unchecked_result` | B | comprehensive | other | unread
- [ ] `require_calendar_timezone_handling` | B | recommended | add argument/member (value choice) | unread

#### packages/dio_rules.dart (A 0, B 14, C 0)

- [ ] `avoid_dio_debug_print_production` | B | professional | wrap/guard | unread
- [ ] `avoid_dio_form_data_leak` | B | professional | other | unread
- [ ] `avoid_dio_without_base_url` | B | comprehensive | other | unread
- [ ] `prefer_dio_base_options` | B | comprehensive | other | unread
- [ ] `prefer_dio_cancel_token` | B | professional | dispose/cancel insertion | unread
- [ ] `prefer_dio_over_http` | B | professional | dispose/cancel insertion | unread
- [ ] `prefer_dio_transformer` | B | professional | other | unread
- [ ] `require_dio_error_handling` | B | essential | error handling insertion | unread
- [ ] `require_dio_factory` | B | comprehensive | other | unread
- [ ] `require_dio_interceptor_error_handler` | B | professional | error handling insertion | unread
- [ ] `require_dio_response_type` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_dio_retry_interceptor` | B | professional | add argument/member (value choice) | unread
- [ ] `require_dio_ssl_pinning` | B | professional | other | unread
- [ ] `require_dio_timeout` | B | essential | other | unread

#### packages/drift_rules.dart (A 0, B 30, C 2)

- [ ] `avoid_drift_close_streams_in_tests` | B | comprehensive | wrap/guard | unread
- [ ] `avoid_drift_database_on_main_isolate` | B | professional | other | unread
- [ ] `avoid_drift_foreign_key_in_migration` | B | comprehensive | reorder | unread
- [ ] `avoid_drift_get_single_without_unique` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_drift_insert_missing_conflict_target` | B | essential | other | unread
- [ ] `avoid_drift_lazy_database` | B | professional | other | unread
- [ ] `avoid_drift_log_statements_production` | B | professional | other | read
- [ ] `avoid_drift_missing_updates_param` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_drift_nullable_converter_mismatch` | B | comprehensive | other | unread
- [ ] `avoid_drift_query_in_migration` | B | comprehensive | other | unread
- [ ] `avoid_drift_raw_sql_interpolation` | B | essential | other | unread
- [ ] `avoid_drift_replace_without_all_columns` | B | professional | other | unread
- [ ] `avoid_drift_unsafe_web_storage` | B | comprehensive | other | unread
- [ ] `avoid_drift_update_without_where` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_drift_validate_schema_production` | B | professional | wrap/guard | read
- [ ] `avoid_drift_value_null_vs_absent` | B | recommended | other | unread
- [ ] `avoid_isar_import_with_drift` | B | recommended | other | unread
- [ ] `prefer_drift_batch_operations` | B | recommended | other | unread
- [ ] `prefer_drift_foreign_key_declaration` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_drift_use_columns_false` | B | professional | add argument/member (value choice) | read
- [ ] `require_await_in_drift_transaction` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_drift_create_all_in_oncreate` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_drift_database_close` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_drift_equals_value` | B | recommended | other | read
- [ ] `require_drift_foreign_key_pragma` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_drift_onupgrade_handler` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_drift_read_table_or_null` | B | recommended | other | unread
- [ ] `require_drift_reads_from` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_drift_schema_version_bump` | B | comprehensive | other | unread
- [ ] `require_named_for_acronym_drift_columns` | B | professional | add argument/member (value choice) | read
- [ ] `prefer_drift_isolate_sharing` | C | professional | - | unread
- [ ] `require_drift_stream_cancel` | C | recommended | - | unread

#### packages/envied_rules.dart (A 0, B 1, C 0)

- [ ] `require_envied_obfuscation` | B | recommended | add argument/member (value choice) | read

#### packages/equatable_rules.dart (A 1, B 13, C 1)

- [ ] `prefer_immutable_annotation` | A | comprehensive | insert keyword/annotation | read
- [ ] `avoid_equatable_datetime` | B | professional | other | unread
- [ ] `avoid_equatable_nested_equality` | B | professional | wrap/guard | unread
- [ ] `avoid_mutable_field_in_equatable` | B | essential | other | unread
- [ ] `list_all_equatable_fields` | B | essential | add argument/member (value choice) | unread
- [ ] `prefer_equatable_mixin` | B | comprehensive | other | unread
- [ ] `prefer_equatable_stringify` | B | comprehensive | other | read
- [ ] `prefer_record_over_equatable` | B | stylistic | other | unread
- [ ] `prefer_sorted_equatable_props` | B | comprehensive | reorder | read
- [ ] `prefer_unmodifiable_collections` | B | professional | wrap/guard | unread
- [ ] `require_deep_equality_collections` | B | professional | other | unread
- [ ] `require_equatable_copy_with` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_equatable_props_override` | B | recommended | other | unread
- [ ] `require_extend_equatable` | B | professional | other | unread
- [ ] `require_copy_with_null_handling` | C | recommended | - | unread

#### packages/file_picker_rules.dart (A 1, B 6, C 1)

- [ ] `file_picker_extensions_without_custom_type` | A | comprehensive | insert argument/type/member | read
- [ ] `file_picker_custom_type_missing_extensions` | B | comprehensive | other | unread
- [ ] `file_picker_deprecated_allow_multiple` | B | comprehensive | other | read
- [ ] `file_picker_deprecated_with_data` | B | comprehensive | reorder | read
- [ ] `file_picker_deprecated_with_read_stream` | B | comprehensive | reorder | read
- [ ] `file_picker_path_on_web` | B | comprehensive | wrap/guard | unread
- [ ] `file_picker_unchecked_null_result` | B | comprehensive | wrap/guard | unread
- [ ] `file_picker_with_data_large_files` | C | comprehensive | - | unread

#### packages/firebase_rules.dart (A 0, B 21, C 13)

- [ ] `avoid_database_in_build` | B | recommended | other | unread
- [ ] `avoid_firebase_user_data_in_auth` | B | professional | other | unread
- [ ] `avoid_map_markers_in_build` | B | recommended | other | unread
- [ ] `avoid_secure_storage_on_web` | B | recommended | other | unread
- [ ] `incorrect_firebase_event_name` | B | essential | other | unread
- [ ] `prefer_firebase_auth_persistence` | B | recommended | other | unread
- [ ] `prefer_firebase_remote_config_defaults` | B | essential | other | unread
- [ ] `prefer_firestore_batch_write` | B | professional | other | unread
- [ ] `prefer_marker_clustering` | B | recommended | other | unread
- [ ] `prefer_transaction_for_batch` | B | recommended | wrap/guard | unread
- [ ] `require_analytics_error_handling` | B | recommended | error handling insertion | unread
- [ ] `require_background_message_handler` | B | essential | add argument/member (value choice) | unread
- [ ] `require_crashlytics_user_id` | B | professional | add argument/member (value choice) | unread
- [ ] `require_database_index` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_firebase_app_check` | B | professional | add argument/member (value choice) | unread
- [ ] `require_firebase_app_check_production` | B | professional | add argument/member (value choice) | unread
- [ ] `require_firebase_error_handling` | B | recommended | error handling insertion | unread
- [ ] `require_firebase_reauthentication` | B | essential | other | unread
- [ ] `require_firebase_token_refresh` | B | essential | other | unread
- [ ] `require_firestore_security_rules` | B | essential | add argument/member (value choice) | unread
- [ ] `require_map_idle_callback` | B | essential | reorder | read
- [ ] `avoid_firebase_realtime_in_build` | C | professional | - | unread
- [ ] `avoid_firestore_in_widget_build` | C | recommended | - | unread
- [ ] `avoid_storing_user_data_in_auth` | C | recommended | - | unread
- [ ] `prefer_correct_topics` | C | professional | stub: never reports | read
- ~~`prefer_deep_link_auth`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `prefer_firebase_transaction_for_counters` | C | professional | stub: never reports | read
- [ ] `require_database_migration` | C | essential | - | unread
- [ ] `require_fcm_token_refresh_handler` | C | essential | - | unread
- [ ] `require_firebase_composite_index` | C | essential | - | unread
- [ ] `require_firebase_email_enumeration_protection` | C | professional | stub: never reports | read
- [ ] `require_firebase_init_before_use` | C | essential | - | unread
- ~~`require_firebase_offline_persistence`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_firestore_index` | C | essential | - | unread

#### packages/flame_rules.dart (A 0, B 0, C 1)

- [ ] `avoid_creating_vector_in_update` | C | recommended | - | unread

#### packages/flutter_animate_rules.dart (A 0, B 6, C 0)

- [ ] `flutter_animate_auto_play_false_no_driver` | B | professional | add argument/member (value choice) | unread
- [ ] `flutter_animate_empty_animate_list` | B | recommended | other | read
- [ ] `flutter_animate_fixed_target_literal` | B | professional | other | unread
- [ ] `flutter_animate_no_key_in_list` | B | recommended | add argument/member (value choice) | unread
- [ ] `flutter_animate_restart_on_hot_reload_in_release` | B | recommended | wrap/guard | read
- [ ] `flutter_animate_unconditional_repeat_in_on_play` | B | recommended | wrap/guard | unread

#### packages/flutter_hooks_rules.dart (A 0, B 4, C 1)

- [ ] `avoid_conditional_hooks` | B | essential | other | unread
- [ ] `avoid_hooks_outside_build` | B | essential | other | unread
- [ ] `avoid_misused_hooks` | B | essential | reorder | unread
- [ ] `avoid_unnecessary_hook_widgets` | B | recommended | other | unread
- [ ] `prefer_use_callback` | C | professional | - | unread

#### packages/flutter_keyboard_visibility_rules.dart (A 0, B 0, C 1)

- [ ] `require_keyboard_visibility_dispose` | C | recommended | - | unread

#### packages/flutter_map_rules.dart (A 0, B 4, C 0)

- [ ] `flutter_map_deprecated_polygon_label_placement` | B | comprehensive | other | unread
- [ ] `flutter_map_fallback_url_disables_cache` | B | professional | other | unread
- [ ] `flutter_map_missing_error_tile_callback` | B | pedantic | add argument/member (value choice) | unread
- [ ] `flutter_map_missing_user_agent` | B | recommended | add argument/member (value choice) | unread

#### packages/flutter_svg_rules.dart (A 0, B 5, C 0)

- [ ] `require_svg_error_handler` | B | recommended | add argument/member (value choice) | unread
- [ ] `svg_missing_semantics_label` | B | comprehensive | other | unread
- [ ] `svg_network_missing_error_builder` | B | recommended | add argument/member (value choice) | unread
- [ ] `svg_network_missing_placeholder` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `svg_string_missing_error_builder` | B | recommended | add argument/member (value choice) | unread

#### packages/geocoding_rules.dart (A 0, B 5, C 3)

- [ ] `geocoding_deprecated_locale_param` | B | recommended | reorder | unread
- [ ] `geocoding_locale_set_before_call` | B | comprehensive | other | unread
- [ ] `geocoding_missing_exception_handler` | B | comprehensive | error handling insertion | unread
- [ ] `geocoding_missing_is_present_check` | B | comprehensive | other | unread
- [ ] `geocoding_prefer_no_result_found_catch` | B | comprehensive | error handling insertion | unread
- [ ] `geocoding_call_in_text_field_listener` | C | comprehensive | - | unread
- [ ] `geocoding_concurrent_locale_race` | C | comprehensive | - | unread
- [ ] `geocoding_unchecked_first` | C | recommended | - | unread

#### packages/geolocator_rules.dart (A 0, B 4, C 2)

- [ ] `avoid_continuous_location_updates` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_geolocation_coarse_location` | B | professional | other | unread
- [ ] `prefer_geolocator_distance_filter` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_geolocator_battery_awareness` | B | professional | other | unread
- [ ] `avoid_geolocator_background_without_config` | C | essential | - | unread
- [ ] `prefer_geocoding_cache` | C | professional | - | unread

#### packages/get_it_rules.dart (A 0, B 3, C 2)

- [ ] `prefer_injectable_package` | B | professional | add argument/member (value choice) | unread
- [ ] `require_getit_registration_order` | B | essential | other | unread
- [ ] `require_getit_reset_in_tests` | B | professional | other | unread
- [ ] `avoid_getit_in_build` | C | professional | - | unread
- ~~`require_getit_dispose_registration`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### packages/go_router_6_rules.dart (A 1, B 0, C 0)

- [ ] `avoid_go_router_legacy_redirect` | A | comprehensive | insert argument/type/member | read

#### packages/google_fonts_rules.dart (A 0, B 1, C 0)

- [ ] `require_google_fonts_fallback` | B | recommended | add argument/member (value choice) | unread

#### packages/google_maps_flutter_rules.dart (A 0, B 4, C 1)

- [ ] `google_maps_animate_camera_in_build` | B | recommended | other | unread
- [ ] `google_maps_markers_rebuilt_in_build` | B | professional | other | unread
- [ ] `google_maps_set_map_style_deprecated` | B | professional | other | read
- [ ] `google_maps_unknown_map_id_error_unchecked` | B | comprehensive | wrap/guard | unread
- [ ] `google_maps_bitmap_descriptor_in_build` | C | professional | - | unread

#### packages/google_sign_in_rules.dart (A 0, B 7, C 0)

- [ ] `avoid_pre_v7_google_sign_in` | B | comprehensive | other | unread
- [ ] `google_sign_in_auth_token_from_authenticate` | B | recommended | other | unread
- [ ] `google_sign_in_authenticate_before_initialize` | B | recommended | add argument/member (value choice) | unread
- [ ] `google_sign_in_canceled_not_handled` | B | professional | dispose/cancel insertion | unread
- [ ] `google_sign_in_missing_exception_handler` | B | recommended | dispose/cancel insertion | unread
- [ ] `google_sign_in_unchecked_supports_authenticate` | B | comprehensive | wrap/guard | unread
- [ ] `require_google_signin_error_handling` | B | recommended | error handling insertion | unread

#### packages/graphql_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_graphql_string_queries` | B | professional | other | unread

#### packages/hive_rules.dart (A 0, B 13, C 11)

- [ ] `avoid_hive_datetime_local` | B | professional | other | read
- [ ] `avoid_hive_synchronous_in_ui` | B | essential | other | unread
- [ ] `avoid_hive_type_modification` | B | professional | other | unread
- [ ] `prefer_hive_compact` | B | professional | other | unread
- [ ] `prefer_hive_compact_periodically` | B | professional | other | unread
- [ ] `prefer_hive_encryption` | B | professional | other | unread
- [ ] `prefer_hive_value_listenable` | B | recommended | other | unread
- [ ] `prefer_hive_web_aware` | B | recommended | other | unread
- [ ] `prefer_lazy_box_for_large` | B | comprehensive | other | unread
- [ ] `require_hive_initialization` | B | essential | other | unread
- [ ] `require_hive_nested_object_adapter` | B | essential | add argument/member (value choice) | unread
- [ ] `require_hive_type_adapter` | B | essential | add argument/member (value choice) | unread
- [ ] `require_type_adapter_registration` | B | essential | other | unread
- [ ] `avoid_hive_binary_storage` | C | recommended | - | unread
- [ ] `avoid_hive_box_name_collision` | C | recommended | - | unread
- [ ] `avoid_hive_field_index_reuse` | C | essential | - | unread
- [ ] `avoid_hive_large_single_entry` | C | professional | - | unread
- [ ] `require_hive_adapter_registration_order` | C | essential | - | unread
- [ ] `require_hive_box_close` | C | professional | - | unread
- [ ] `require_hive_database_close` | C | professional | - | unread
- [ ] `require_hive_encryption_key_secure` | C | essential | - | unread
- [ ] `require_hive_field_default_value` | C | recommended | - | unread
- [ ] `require_hive_migration_strategy` | C | professional | - | unread
- [ ] `require_hive_type_id_management` | C | comprehensive | - | unread

#### packages/home_widget_rules.dart (A 1, B 4, C 1)

- [ ] `home_widget_callback_missing_pragma` | A | comprehensive | insert keyword/annotation | read
- [ ] `home_widget_ios_missing_app_group` | B | comprehensive | other | unread
- [ ] `home_widget_save_without_update` | B | comprehensive | other | unread
- [ ] `home_widget_update_no_name` | B | comprehensive | other | unread
- [ ] `home_widget_widget_clicked_without_initial_launch` | B | comprehensive | other | unread
- [ ] `home_widget_callback_not_top_level` | C | comprehensive | - | unread

#### packages/http_rules.dart (A 0, B 1, C 1)

- [ ] `require_http_package_client_close` | B | recommended | dispose/cancel insertion | unread
- [ ] `avoid_http_top_level_in_loop` | C | professional | - | unread

#### packages/image_picker_rules.dart (A 0, B 6, C 0)

- [ ] `avoid_image_picker_quick_succession` | B | professional | wrap/guard | unread
- [ ] `image_picker_camera_source_without_support_check` | B | professional | other | unread
- [ ] `image_picker_lost_data_empty_check_missing` | B | professional | wrap/guard | unread
- [ ] `image_picker_missing_retrieve_lost_data` | B | professional | other | unread
- [ ] `image_picker_multi_result_unchecked_empty` | B | recommended | wrap/guard | unread
- [ ] `prefer_image_picker_max_dimensions` | B | essential | add argument/member (value choice) | unread

#### packages/in_app_review_rules.dart (A 0, B 5, C 0)

- [ ] `in_app_review_button_callback_request` | B | comprehensive | other | unread
- [ ] `in_app_review_ios_store_listing_missing_app_id` | B | comprehensive | other | unread
- [ ] `in_app_review_missing_availability_check` | B | comprehensive | wrap/guard | unread
- [ ] `in_app_review_missing_store_listing_fallback` | B | comprehensive | other | unread
- [ ] `in_app_review_request_in_init_state` | B | comprehensive | reorder | unread

#### packages/isar_rules.dart (A 0, B 18, C 3)

- [ ] `avoid_cached_isar_stream` | B | professional | other | unread
- [ ] `avoid_isar_clear_in_production` | B | recommended | wrap/guard | read
- [ ] `avoid_isar_embedded_large_objects` | B | comprehensive | other | unread
- [ ] `avoid_isar_float_equality_queries` | B | comprehensive | other | unread
- [ ] `avoid_isar_schema_breaking_changes` | B | professional | other | unread
- [ ] `avoid_isar_string_contains_without_index` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `avoid_isar_web_limitations` | B | comprehensive | other | unread
- [ ] `prefer_isar_async_writes` | B | comprehensive | other | unread
- [ ] `prefer_isar_batch_operations` | B | comprehensive | other | unread
- [ ] `prefer_isar_composite_index` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_isar_index_for_queries` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_isar_lazy_links` | B | comprehensive | other | unread
- [ ] `prefer_isar_query_stream` | B | comprehensive | other | unread
- [ ] `require_isar_close_on_dispose` | B | professional | dispose/cancel insertion | unread
- [ ] `require_isar_collection_annotation` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_isar_id_field` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_isar_inspector_debug_only` | B | professional | other | read
- [ ] `require_isar_links_load` | B | professional | other | unread
- [ ] `avoid_isar_enum_field` | C | essential | - | unread
- [ ] `avoid_isar_transaction_nesting` | C | recommended | - | unread
- ~~`prefer_isar_for_complex_queries`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### packages/local_auth_rules.dart (A 1, B 4, C 1)

- [ ] `local_auth_use_error_dialogs_removed` | A | comprehensive | remove-node (annotation/argument/token/initializer) | read
- [ ] `local_auth_deprecated_options_class` | B | comprehensive | other | read
- [ ] `local_auth_missing_capability_check` | B | recommended | wrap/guard | unread
- [ ] `local_auth_unchecked_result` | B | recommended | wrap/guard | unread
- [ ] `local_auth_unhandled_exception` | B | recommended | error handling insertion | unread
- [ ] `local_auth_missing_lockout_handling` | C | professional | - | unread

#### packages/lottie_rules.dart (A 0, B 4, C 1)

- [ ] `lottie_controller_missing_on_loaded` | B | recommended | add argument/member (value choice) | read
- [ ] `lottie_frame_rate_max_without_render_cache` | B | professional | add argument/member (value choice) | unread
- [ ] `lottie_network_missing_background_loading` | B | comprehensive | add argument/member (value choice) | read
- [ ] `lottie_network_missing_error_builder` | B | recommended | add argument/member (value choice) | unread
- [ ] `lottie_render_cache_raster_large_risk` | C | professional | - | unread

#### packages/openai_rules.dart (A 0, B 2, C 0)

- [ ] `avoid_openai_key_in_code` | B | essential | other | unread
- [ ] `require_openai_error_handling` | B | recommended | error handling insertion | unread

#### packages/permission_handler_rules.dart (A 0, B 1, C 3)

- [ ] `permission_handler_batched_request_preferred` | B | comprehensive | other | unread
- [ ] `permission_handler_location_always_before_when_in_use` | C | professional | - | unread
- [ ] `permission_handler_request_in_build` | C | recommended | - | unread
- [ ] `permission_handler_status_without_request` | C | comprehensive | - | unread

#### packages/provider_rules.dart (A 1, B 22, C 4)

- [ ] `require_provider_generic_type` | A | recommended | insert argument/type/member | read
- [ ] `avoid_instantiating_in_value_provider` | B | essential | other | unread
- [ ] `avoid_nested_providers` | B | recommended | other | unread
- [ ] `avoid_provider_in_init_state` | B | professional | other | unread
- [ ] `avoid_provider_in_widget` | B | recommended | other | unread
- [ ] `avoid_provider_of_in_build` | B | professional | other | unread
- [ ] `avoid_provider_recreate` | B | recommended | other | unread
- [ ] `avoid_watch_in_callbacks` | B | professional | other | read
- [ ] `dispose_provided_instances` | B | essential | dispose/cancel insertion | unread
- [ ] `dispose_provider_instances` | B | recommended | dispose/cancel insertion | unread
- [ ] `prefer_change_notifier_proxy` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_change_notifier_proxy_provider` | B | recommended | other | unread
- [ ] `prefer_consumer_over_provider_of` | B | recommended | other | unread
- [ ] `prefer_context_read_in_callbacks` | B | comprehensive | other | unread
- [ ] `prefer_multi_provider` | B | recommended | other | unread
- [ ] `prefer_nullable_provider_types` | B | professional | other | unread
- [ ] `prefer_provider_extensions` | B | comprehensive | other | unread
- [ ] `prefer_proxy_provider` | B | professional | other | unread
- [ ] `prefer_selector_over_consumer` | B | comprehensive | other | unread
- [ ] `prefer_selector_widget` | B | comprehensive | other | unread
- [ ] `require_multi_provider` | B | professional | other | unread
- [ ] `require_provider_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_update_callback` | B | professional | dispose/cancel insertion | unread
- [ ] `avoid_change_notifier_in_widget` | C | recommended | - | unread
- [ ] `avoid_provider_value_rebuild` | C | essential | - | unread
- ~~`require_provider_update_should_notify`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_update_should_notify` | C | professional | - | unread

#### packages/qr_scanner_rules.dart (A 0, B 2, C 1)

- [ ] `avoid_qr_scanner_always_active` | B | professional | add argument/member (value choice) | unread
- [ ] `require_qr_scan_feedback` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_qr_content_validation` | C | essential | - | unread

#### packages/quick_actions_rules.dart (A 0, B 3, C 1)

- [ ] `quick_actions_empty_localized_title` | B | professional | other | unread
- [ ] `quick_actions_missing_initialize` | B | professional | other | unread
- [ ] `quick_actions_set_before_initialize` | B | professional | other | unread
- [ ] `quick_actions_flutter_asset_icon` | C | professional | - | unread

#### packages/receive_sharing_intent_rules.dart (A 0, B 3, C 0)

- [ ] `rsi_missing_initial_media` | B | essential | add argument/member (value choice) | unread
- [ ] `rsi_missing_reset_after_initial_media` | B | recommended | add argument/member (value choice) | unread
- [ ] `rsi_unfiltered_shared_media_type` | B | comprehensive | wrap/guard | unread

#### packages/riverpod_rules.dart (A 0, B 32, C 6)

- [ ] `avoid_listen_in_async` | B | essential | other | unread
- [ ] `avoid_notifier_constructors` | B | professional | other | unread
- [ ] `avoid_nullable_async_value_pattern` | B | recommended | other | unread
- [ ] `avoid_ref_in_build_body` | B | essential | other | unread
- [ ] `avoid_ref_in_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `avoid_ref_read_inside_build` | B | essential | other | read
- [ ] `avoid_ref_watch_outside_build` | B | essential | other | unread
- [ ] `avoid_riverpod_for_network_only` | B | professional | other | unread
- [ ] `avoid_riverpod_navigation` | B | professional | other | unread
- [ ] `avoid_riverpod_state_mutation` | B | essential | other | unread
- [ ] `avoid_riverpod_state_notifier` | B | comprehensive | other | unread
- [ ] `avoid_unnecessary_consumer_widgets` | B | recommended | other | unread
- [ ] `prefer_context_selector` | B | professional | other | read
- [ ] `prefer_family_for_params` | B | professional | other | unread
- [ ] `prefer_immutable_provider_arguments` | B | comprehensive | other | unread
- [ ] `prefer_notifier_over_state` | B | comprehensive | other | unread
- [ ] `prefer_riverpod_auto_dispose` | B | professional | dispose/cancel insertion | read
- [ ] `prefer_riverpod_code_gen` | B | professional | other | unread
- [ ] `prefer_riverpod_family_for_params` | B | recommended | other | unread
- [ ] `prefer_riverpod_keep_alive` | B | professional | other | unread
- [ ] `prefer_riverpod_select` | B | professional | other | unread
- [ ] `prefer_select_for_partial` | B | professional | other | unread
- [ ] `require_async_value_order` | B | recommended | other | unread
- [ ] `require_auto_dispose` | B | recommended | dispose/cancel insertion | read
- [ ] `require_error_handling_in_async` | B | essential | error handling insertion | unread
- [ ] `require_flutter_riverpod_not_riverpod` | B | recommended | other | read
- [ ] `require_flutter_riverpod_package` | B | recommended | other | read
- [ ] `require_provider_scope` | B | essential | wrap/guard | unread
- [ ] `require_riverpod_async_value_guard` | B | recommended | error handling insertion | unread
- [ ] `require_riverpod_error_handling` | B | essential | other | unread
- [ ] `require_riverpod_lint` | B | recommended | add argument/member (value choice) | unread
- [ ] `use_ref_and_state_synchronously` | B | essential | other | unread
- [ ] `avoid_circular_provider_deps` | C | essential | - | unread
- [ ] `avoid_global_riverpod_providers` | C | professional | - | unread
- [ ] `avoid_ref_inside_state_dispose` | C | essential | - | unread
- [ ] `avoid_riverpod_notifier_in_build` | C | recommended | - | unread
- [ ] `prefer_consumer_widget` | C | professional | - | unread
- [ ] `use_ref_read_synchronously` | C | essential | - | unread

#### packages/rxdart_rules.dart (A 0, B 2, C 0)

- [ ] `avoid_behavior_subject_last_value` | B | professional | wrap/guard | unread
- [ ] `prefer_rxdart_for_complex_streams` | B | professional | add argument/member (value choice) | unread

#### packages/sensors_plus_rules.dart (A 0, B 1, C 0)

- [ ] `sensors_plus_missing_on_error` | B | comprehensive | dispose/cancel insertion | unread

#### packages/share_plus_rules.dart (A 0, B 4, C 0)

- [ ] `share_plus_empty_share_params` | B | recommended | other | unread
- [ ] `share_plus_missing_position_origin` | B | recommended | add argument/member (value choice) | unread
- [ ] `share_plus_unchecked_result` | B | comprehensive | other | unread
- [ ] `share_plus_uri_and_text_conflict` | B | recommended | other | unread

#### packages/shared_preferences_rules.dart (A 0, B 7, C 5)

- [ ] `avoid_auth_state_in_prefs` | B | recommended | other | unread
- [ ] `avoid_shared_prefs_in_isolate` | B | essential | other | unread
- [ ] `avoid_shared_prefs_sensitive_data` | B | essential | other | unread
- [ ] `avoid_shared_prefs_sync_race` | B | recommended | add argument/member (value choice) | read
- [ ] `prefer_encrypted_prefs` | B | professional | other | unread
- [ ] `prefer_shared_prefs_async_api` | B | recommended | other | unread
- [ ] `require_shared_prefs_prefix` | B | recommended | other | unread
- [ ] `avoid_prefs_for_large_data` | C | recommended | - | unread
- [ ] `avoid_shared_prefs_large_data` | C | professional | - | unread
- [ ] `prefer_typed_prefs_wrapper` | C | professional | - | unread
- [ ] `require_shared_prefs_key_constants` | C | recommended | - | unread
- [ ] `require_shared_prefs_null_handling` | C | recommended | - | unread

#### packages/sign_in_with_apple_rules.dart (A 0, B 7, C 0)

- [ ] `apple_sign_in_null_identity_token` | B | professional | other | unread
- [ ] `apple_sign_in_relying_on_name_email` | B | recommended | other | unread
- [ ] `apple_sign_in_unchecked_availability` | B | comprehensive | other | unread
- [ ] `apple_sign_in_unchecked_credential_state` | B | comprehensive | other | unread
- [ ] `apple_sign_in_unhandled_authorization_exception` | B | recommended | wrap/guard | unread
- [ ] `apple_sign_in_unhandled_cancel` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_apple_signin_nonce` | B | essential | other | unread

#### packages/speech_to_text_rules.dart (A 0, B 1, C 0)

- [ ] `require_speech_stop_on_dispose` | B | essential | dispose/cancel insertion | unread

#### packages/sqflite_rules.dart (A 0, B 2, C 1)

- [ ] `avoid_sqflite_type_mismatch` | B | essential | other | unread
- [ ] `prefer_sqflite_encryption` | B | professional | add argument/member (value choice) | unread
- ~~`require_sqflite_index_for_queries`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### packages/supabase_rules.dart (A 0, B 3, C 0)

- [ ] `avoid_supabase_anon_key_in_code` | B | essential | other | unread
- [ ] `require_supabase_error_handling` | B | recommended | error handling insertion | unread
- [ ] `require_supabase_realtime_unsubscribe` | B | essential | dispose/cancel insertion | unread

#### packages/url_launcher_rules.dart (A 0, B 4, C 0)

- [ ] `avoid_url_launcher_simulator_tests` | B | recommended | other | unread
- [ ] `prefer_url_launcher_fallback` | B | recommended | wrap/guard | unread
- [ ] `require_url_launcher_can_launch_check` | B | recommended | wrap/guard | unread
- [ ] `require_url_launcher_mode` | B | comprehensive | add argument/member (value choice) | unread

#### packages/webview_flutter_rules.dart (A 0, B 2, C 1)

- [ ] `avoid_pre_v4_webview_widget` | B | comprehensive | other | unread
- [ ] `avoid_webview_file_access` | B | recommended | other | read
- [ ] `require_webview_ssl_error_handling` | C | essential | - | unread

#### packages/workmanager_rules.dart (A 0, B 2, C 1)

- [ ] `require_workmanager_constraints` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_workmanager_for_background` | B | recommended | other | unread
- [ ] `require_workmanager_result_return` | C | essential | - | unread

#### packages/youtube_player_flutter_rules.dart (A 0, B 5, C 0)

- [ ] `youtube_player_auto_fullscreen_without_portrait_guard` | B | pedantic | other | unread
- [ ] `youtube_player_controller_not_closed` | B | recommended | dispose/cancel insertion | unread
- [ ] `youtube_player_convert_url_unchecked` | B | recommended | wrap/guard | unread
- [ ] `youtube_player_mute_not_respected_in_params` | B | recommended | other | unread
- [ ] `youtube_player_scaffold_deprecated` | B | professional | other | read

#### platforms/android_rules.dart (A 0, B 7, C 5)

- [ ] `avoid_android_cleartext_traffic` | B | essential | other | unread
- [ ] `avoid_android_task_affinity_default` | B | professional | other | unread
- [ ] `prefer_foreground_service_android` | B | professional | other | unread
- [ ] `prefer_pending_intent_flags` | B | essential | other | unread
- [ ] `require_android_backup_rules` | B | professional | other | unread
- [ ] `require_android_permission_request` | B | essential | other | unread
- [ ] `require_notification_icon_kept` | B | essential | wrap/guard | unread
- [ ] `require_android_12_splash` | C | recommended | - | unread
- [ ] `require_android_exact_alarm_permission` | C | essential | - | unread
- [ ] `require_android_manifest_entries` | C | essential | - | unread
- [ ] `require_android_partial_media_permission` | C | professional | - | unread
- ~~`require_backup_exclusion`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### platforms/ios_ui_security_rules.dart (A 0, B 7, C 2)

- [ ] `avoid_ios_hardcoded_status_bar` | B | recommended | other | read
- [ ] `prefer_cupertino_for_ios` | B | professional | other | unread
- [ ] `prefer_ios_haptic_feedback` | B | professional | other | unread
- [ ] `prefer_ios_safe_area` | B | recommended | wrap/guard | unread
- [ ] `require_apple_sign_in` | B | essential | add argument/member (value choice) | unread
- [ ] `require_ios_certificate_pinning` | B | professional | other | unread
- [ ] `require_ios_keychain_accessibility` | B | professional | other | unread
- [ ] `require_ios_ats_exception_documentation` | C | professional | - | unread
- [ ] `require_ios_universal_links_domain_matching` | C | professional | - | unread

#### platforms/linux_rules.dart (A 0, B 5, C 0)

- [ ] `avoid_hardcoded_unix_paths` | B | recommended | other | unread
- [ ] `avoid_sudo_shell_commands` | B | essential | other | unread
- [ ] `avoid_x11_only_assumptions` | B | recommended | other | unread
- [ ] `prefer_xdg_directory_convention` | B | professional | other | unread
- [ ] `require_linux_font_fallback` | B | professional | add argument/member (value choice) | unread

#### platforms/macos_rules.dart (A 0, B 6, C 9)

- [ ] `avoid_macos_catalyst_unsupported_apis` | B | essential | wrap/guard | unread
- [ ] `avoid_macos_deprecated_security_apis` | B | professional | other | unread
- [ ] `avoid_macos_full_disk_access` | B | recommended | other | unread
- [ ] `prefer_macos_keyboard_shortcuts` | B | professional | other | unread
- [ ] `prefer_macos_menu_bar_integration` | B | professional | add argument/member (value choice) | unread
- [ ] `require_macos_window_size_constraints` | B | recommended | other | unread
- [ ] `avoid_macos_hardened_runtime_violations` | C | recommended | - | unread
- [ ] `require_macos_app_transport_security` | C | recommended | - | unread
- [ ] `require_macos_entitlements` | C | professional | - | unread
- [ ] `require_macos_file_access_intent` | C | professional | - | unread
- [ ] `require_macos_hardened_runtime` | C | professional | - | unread
- [ ] `require_macos_notarization_ready` | C | recommended | - | unread
- [ ] `require_macos_sandbox_entitlements` | C | recommended | - | unread
- [ ] `require_macos_sandbox_exceptions` | C | recommended | - | unread
- [ ] `require_macos_window_restoration` | C | professional | - | unread

#### platforms/method_channel_rules.dart (A 0, B 1, C 0)

- [ ] `prefer_method_channel_note_if_slow` | B | comprehensive | wrap/guard | unread

#### platforms/plugin_platform_support_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_platform_incompatible_dependency` | B | comprehensive | wrap/guard | unread

#### platforms/web_rules.dart (A 0, B 10, C 1)

- [ ] `avoid_js_rounded_ints_extended` | B | comprehensive | other | unread
- [ ] `avoid_package_js_for_wasm` | B | comprehensive | other | unread
- [ ] `avoid_platform_channel_on_web` | B | essential | wrap/guard | unread
- [ ] `avoid_web_only_dependencies` | B | essential | other | unread
- [ ] `prefer_csrf_protection` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_deferred_loading_web` | B | recommended | other | unread
- [ ] `prefer_js_interop_over_dart_js` | B | professional | other | unread
- [ ] `prefer_schedule_microtask_over_window_postmessage` | B | professional | other | read
- [ ] `prefer_url_strategy_for_web` | B | professional | other | unread
- [ ] `require_web_renderer_awareness` | B | professional | other | unread
- [ ] `require_cors_handling` | C | essential | - | unread

#### platforms/windows_rules.dart (A 0, B 3, C 1)

- [ ] `avoid_forward_slash_path_assumption` | B | recommended | other | unread
- [ ] `avoid_hardcoded_drive_letters` | B | recommended | other | unread
- [ ] `require_windows_single_instance_check` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_max_path_risk` | C | professional | - | unread

#### resources/db_yield_rules.dart (A 0, B 2, C 1)

- [ ] `avoid_return_await_db` | B | recommended | other | unread
- [ ] `require_yield_after_db_write` | B | recommended | other | read
- [ ] `suggest_yield_after_db_read` | C | recommended | - | unread

#### resources/file_handling_rules.dart (A 0, B 12, C 3)

- [ ] `avoid_loading_full_pdf_in_memory` | B | essential | other | unread
- [ ] `avoid_sqflite_read_all_columns` | B | comprehensive | other | unread
- [ ] `prefer_sqflite_batch` | B | professional | other | unread
- [ ] `prefer_streaming_for_large_files` | B | professional | other | unread
- [ ] `require_file_exists_check` | B | recommended | error handling insertion | unread
- [ ] `require_file_path_sanitization` | B | essential | other | unread
- [ ] `require_graphql_error_handling` | B | recommended | other | unread
- [ ] `require_pdf_error_handling` | B | recommended | error handling insertion | unread
- [ ] `require_sqflite_close` | B | professional | dispose/cancel insertion | unread
- [ ] `require_sqflite_error_handling` | B | professional | error handling insertion | unread
- [ ] `require_sqflite_transaction` | B | professional | wrap/guard | unread
- [ ] `require_sqflite_whereargs` | B | essential | other | unread
- [ ] `avoid_sqflite_reserved_words` | C | professional | - | unread
- [ ] `prefer_sqflite_column_constants` | C | recommended | - | unread
- [ ] `prefer_sqflite_singleton` | C | professional | - | unread

#### resources/memory_management_rules.dart (A 0, B 8, C 6)

- [ ] `avoid_large_isolate_communication` | B | professional | other | unread
- [ ] `avoid_large_objects_in_state` | B | professional | other | unread
- [ ] `prefer_lru_cache` | B | professional | other | unread
- [ ] `prefer_weak_references_for_cache` | B | professional | other | unread
- [ ] `require_cache_expiration` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_cache_key_uniqueness` | B | professional | other | unread
- [ ] `require_expando_cleanup` | B | comprehensive | dispose/cancel insertion | unread
- [ ] `require_image_disposal` | B | professional | dispose/cancel insertion | unread
- [ ] `avoid_capturing_this_in_callbacks` | C | professional | - | unread
- [ ] `avoid_expando_circular_references` | C | professional | - | unread
- [ ] `avoid_retaining_disposed_widgets` | C | essential | - | unread
- [ ] `avoid_unbounded_cache_growth` | C | essential | - | unread
- ~~`prefer_weak_references`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_cache_eviction_policy` | C | professional | - | unread

#### resources/resource_management_rules.dart (A 0, B 15, C 0)

- [ ] `avoid_image_picker_without_source` | B | professional | other | unread
- [ ] `prefer_coarse_location_when_sufficient` | B | comprehensive | other | unread
- [ ] `prefer_geolocator_accuracy_appropriate` | B | professional | other | unread
- [ ] `prefer_geolocator_last_known` | B | professional | other | unread
- [ ] `prefer_image_picker_multi_selection` | B | recommended | other | unread
- [ ] `prefer_using_for_temp_resources` | B | professional | wrap/guard | unread
- [ ] `require_camera_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_database_close` | B | recommended | other | unread
- [ ] `require_file_close_in_finally` | B | essential | other | unread
- [ ] `require_http_client_close` | B | professional | dispose/cancel insertion | unread
- [ ] `require_image_compression` | B | professional | add argument/member (value choice) | unread
- [ ] `require_isolate_kill` | B | professional | dispose/cancel insertion | unread
- [ ] `require_native_resource_cleanup` | B | essential | other | unread
- [ ] `require_platform_channel_cleanup` | B | professional | dispose/cancel insertion | unread
- [ ] `require_websocket_close` | B | essential | dispose/cancel insertion | unread

#### security/crypto_rules.dart (A 0, B 2, C 1)

- [ ] `avoid_deprecated_crypto_algorithms` | B | essential | other | unread
- [ ] `require_secure_key_generation` | B | essential | other | unread
- [ ] `avoid_hardcoded_encryption_keys` | C | essential | - | unread

#### security/permission_rules.dart (A 0, B 5, C 3)

- [ ] `avoid_permission_handler_null_safety` | B | essential | other | unread
- [ ] `avoid_permission_request_loop` | B | professional | other | unread
- [ ] `prefer_image_cropping` | B | recommended | other | unread
- [ ] `prefer_permission_minimal_request` | B | professional | other | unread
- [ ] `prefer_permission_request_in_context` | B | professional | other | unread
- [ ] `require_camera_permission_check` | C | essential | - | unread
- [ ] `require_location_permission_rationale` | C | essential | - | unread
- ~~`require_permission_lifecycle_observer`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### security/security_network_input_rules.dart (A 0, B 23, C 11)

- [ ] `avoid_api_key_in_code` | B | essential | other | unread
- [ ] `avoid_dynamic_code_loading` | B | essential | other | unread
- [ ] `avoid_dynamic_sql` | B | essential | other | unread
- [ ] `avoid_eval_like_patterns` | B | essential | other | unread
- [ ] `avoid_external_storage_sensitive` | B | essential | other | unread
- [ ] `avoid_generic_key_in_url` | B | recommended | other | unread
- [ ] `avoid_ignoring_ssl_errors` | B | essential | other | unread
- [ ] `avoid_logging_sensitive_data` | B | essential | reorder | unread
- [ ] `avoid_path_traversal` | B | essential | other | unread
- [ ] `avoid_screenshot_sensitive` | B | recommended | other | unread
- [ ] `avoid_stack_trace_in_production` | B | recommended | wrap/guard | unread
- [ ] `avoid_token_in_url` | B | essential | other | unread
- [ ] `avoid_unnecessary_to_list` | B | professional | other | read
- [ ] `avoid_unverified_native_library` | B | essential | other | unread
- [ ] `avoid_webview_cors_issues` | B | professional | other | unread
- [ ] `avoid_webview_insecure_content` | B | recommended | other | unread
- [ ] `prefer_html_escape` | B | essential | other | unread
- [ ] `prefer_typed_data` | B | comprehensive | other | unread
- [ ] `prefer_webview_javascript_disabled` | B | professional | other | read
- [ ] `require_certificate_pinning` | B | professional | other | unread
- [ ] `require_deep_link_validation` | B | essential | add argument/member (value choice) | unread
- [ ] `require_https_only_test` | B | professional | other | read
- [ ] `require_webview_error_handling` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_clipboard_sensitive` | C | essential | - | unread
- [ ] `avoid_hardcoded_signing_config` | C | recommended | - | unread
- [ ] `avoid_redirect_injection` | C | essential | - | unread
- [ ] `avoid_unsafe_deserialization` | C | essential | - | unread
- [ ] `avoid_user_controlled_urls` | C | essential | - | unread
- [ ] `avoid_webview_javascript_enabled` | C | professional | - | unread
- [ ] `prefer_data_masking` | C | recommended | - | unread
- [ ] `require_catch_logging` | C | essential | - | unread
- [ ] `require_input_sanitization` | C | professional | - | unread
- [ ] `require_input_validation` | C | essential | - | unread
- [ ] `require_url_validation` | C | essential | - | unread

#### stylistic/formatting_rules.dart (A 0, B 2, C 2)

- [ ] `enforce_parameters_ordering` | B | stylistic | other | unread
- [ ] `enum_constants_ordering` | B | stylistic | other | unread
- [ ] `prefer_member_ordering` | C | stylistic | - | unread
- [ ] `prefer_readable_line_length` | C | stylistic | - | unread

#### stylistic/named_parameters_ordering_rules.dart (A 0, B 1, C 0)

- [ ] `named_parameters_ordering` | B | pedantic | reorder | read

#### stylistic/new_instance_cascade_rules.dart (A 0, B 1, C 0)

- [ ] `new_instance_cascade` | B | pedantic | other | read

#### stylistic/prefer_us_english_spelling_rule.dart (A 0, B 1, C 0)

- [ ] `prefer_us_english_spelling` | B | stylistic | other | read

#### stylistic/stylistic_additional_rules.dart (A 7, B 9, C 4)

- [ ] `prefer_absolute_imports` | A | stylistic | import URI rewrite | read
- [ ] `prefer_explicit_boolean_comparison` | A | stylistic | expression rewrite | read
- [ ] `prefer_flat_imports` | A | stylistic | whitespace/comment text | read
- [ ] `prefer_grouped_imports` | A | stylistic | reuse existing fix class | read
- [ ] `prefer_implicit_boolean_comparison` | A | stylistic | reuse existing fix class | read
- [ ] `prefer_interpolation_over_concatenation` | A | stylistic | string concat to interpolation | read
- [ ] `start_comments_with_space` | A | pedantic | whitespace/comment text | read
- [ ] `prefer_concatenation_over_interpolation` | B | stylistic | other | read
- [ ] `prefer_explicit_this` | B | stylistic | add argument/member (value choice) | read
- [ ] `prefer_fields_before_methods` | B | stylistic | reorder | read
- [ ] `prefer_instance_members_first` | B | stylistic | reorder | unread
- [ ] `prefer_methods_before_fields` | B | stylistic | reorder | unread
- [ ] `prefer_private_members_first` | B | stylistic | reorder | unread
- [ ] `prefer_public_members_first` | B | stylistic | reorder | read
- [ ] `prefer_static_members_first` | B | stylistic | reorder | read
- [ ] `prefer_var_over_explicit_type` | B | stylistic | other | read
- [ ] `prefer_camel_case_method_names` | C | stylistic | - | unread
- [ ] `prefer_concise_variable_names` | C | stylistic | - | unread
- [ ] `prefer_descriptive_variable_names` | C | stylistic | - | unread
- [ ] `prefer_lower_camel_case_constants` | C | stylistic | - | unread

#### stylistic/stylistic_control_flow_rules.dart (A 0, B 12, C 7)

- [ ] `avoid_cascade_notation` | B | stylistic | other | read
- [ ] `prefer_await_over_then` | B | stylistic | other | read
- [ ] `prefer_chained_over_cascade` | B | stylistic | other | read
- [ ] `prefer_default_enum_case` | B | stylistic | add argument/member (value choice) | unread
- [ ] `prefer_exhaustive_enums` | B | stylistic | reorder | read
- [ ] `prefer_fire_and_forget` | B | stylistic | other | unread
- [ ] `prefer_positive_conditions` | B | stylistic | other | read
- [ ] `prefer_positive_conditions_first` | B | stylistic | other | unread
- [ ] `prefer_separate_assignments` | B | stylistic | other | read
- [ ] `prefer_switch_statement` | B | stylistic | other | unread
- [ ] `prefer_sync_over_async_where_possible` | B | stylistic | other | read
- [ ] `prefer_then_over_await` | B | stylistic | other | unread
- [ ] `prefer_cascade_assignments` | C | stylistic | - | unread
- [ ] `prefer_cascade_over_chained` | C | stylistic | - | unread
- [ ] `prefer_early_return` | C | stylistic | - | unread
- [ ] `prefer_guard_clauses` | C | stylistic | - | unread
- [ ] `prefer_if_else_over_guards` | C | stylistic | - | unread
- [ ] `prefer_single_exit_point` | C | stylistic | - | unread
- [ ] `prefer_then_catcherror` | C | stylistic | - | unread

#### stylistic/stylistic_error_testing_rules.dart (A 0, B 7, C 6)

- [ ] `prefer_expect_over_assert_in_tests` | B | stylistic | other | unread
- [ ] `prefer_generic_exception` | B | stylistic | other | unread
- [ ] `prefer_given_when_then_comments` | B | stylistic | add argument/member (value choice) | unread
- [ ] `prefer_on_over_catch` | B | stylistic | add argument/member (value choice) | unread
- [ ] `prefer_self_documenting_tests` | B | stylistic | other | unread
- [ ] `prefer_test_name_descriptive` | B | stylistic | other | unread
- [ ] `todo_with_story_links` | B | professional | reorder | unread
- [ ] `prefer_error_suffix` | C | stylistic | - | unread
- [ ] `prefer_exception_suffix` | C | stylistic | - | unread
- [ ] `prefer_grouped_expectations` | C | stylistic | - | unread
- [ ] `prefer_single_expectation_per_test` | C | stylistic | - | unread
- [ ] `prefer_specific_exceptions` | C | stylistic | - | unread
- [ ] `prefer_test_name_should_when` | C | stylistic | - | unread

#### stylistic/stylistic_null_collection_rules.dart (A 2, B 7, C 2)

- [ ] `prefer_collection_if_over_ternary` | A | stylistic | expression rewrite | read
- [ ] `prefer_null_aware_assignment` | A | stylistic | expression rewrite | read
- [ ] `prefer_addall_over_spread` | B | stylistic | other | read
- [ ] `prefer_explicit_null_assignment` | B | stylistic | wrap/guard | read
- [ ] `prefer_late_over_nullable` | B | stylistic | error handling insertion | unread
- [ ] `prefer_map_entries_iteration` | B | stylistic | other | read
- [ ] `prefer_mutable_collections` | B | stylistic | other | unread
- [ ] `prefer_spread_over_addall` | B | stylistic | other | read
- [ ] `prefer_ternary_over_collection_if` | B | stylistic | other | read
- [ ] `prefer_keys_with_lookup` | C | stylistic | - | unread
- [ ] `prefer_nullable_over_late` | C | stylistic | - | unread

#### stylistic/stylistic_rules.dart (A 9, B 10, C 8)

- [ ] `annotate_inherited_member_redeclaration` | A | essential | insert keyword/annotation | read
- [ ] `duplicate_ignore_comment` | A | comprehensive | remove-node (annotation/argument/token/initializer) | read
- [ ] `prefer_block_body_setters` | A | stylistic | misc single-rule | read
- [ ] `prefer_doc_curly_apostrophe` | A | stylistic | reuse existing fix class | read
- [ ] `prefer_doc_straight_apostrophe` | A | stylistic | reuse existing fix class | read
- [ ] `prefer_explicit_types` | A | stylistic | reuse existing fix class | read
- [ ] `prefer_interpolation_to_compose` | A | recommended | string concat to interpolation | read
- [ ] `prefer_relative_imports_enforced` | A | stylistic | import URI rewrite | read
- [ ] `use_truncating_division_strict` | A | recommended | expression rewrite | read
- [ ] `no_runtimetype_tostring` | B | recommended | other | read
- [ ] `prefer_all_named_parameters` | B | stylistic | other | unread
- [ ] `prefer_fixme_format` | B | stylistic | add argument/member (value choice) | unread
- [ ] `prefer_hack_format` | B | recommended | other | unread
- [ ] `prefer_inline_callbacks` | B | stylistic | other | unread
- [ ] `prefer_one_widget_per_file` | B | stylistic | other | unread
- [ ] `prefer_optional_named_params` | B | stylistic | other | read
- [ ] `prefer_private_underscore_prefix` | B | stylistic | other | read
- [ ] `prefer_todo_format` | B | stylistic | add argument/member (value choice) | unread
- [ ] `prefer_widget_methods_over_classes` | B | stylistic | other | unread
- [ ] `document_analyzer_ignore_rationale` | C | essential | - | unread
- [ ] `prefer_class_over_record_return` | C | stylistic | - | unread
- [ ] `prefer_descriptive_bool_names` | C | stylistic | - | unread
- [ ] `prefer_descriptive_bool_names_strict` | C | stylistic | - | unread
- [ ] `prefer_explicit_null_checks` | C | stylistic | - | unread
- [ ] `prefer_optional_positional_params` | C | stylistic | - | unread
- [ ] `prefer_positional_bool_params` | C | stylistic | - | unread
- [ ] `prefer_snake_case_files` | C | stylistic | - | unread

#### stylistic/stylistic_whitespace_constructor_rules.dart (A 6, B 3, C 3)

- [ ] `prefer_compact_class_members` | A | stylistic | whitespace/comment text | read
- [ ] `prefer_compact_declarations` | A | stylistic | whitespace/comment text | read
- [ ] `prefer_no_blank_line_before_return` | A | stylistic | whitespace/comment text | read
- [ ] `prefer_no_blank_line_inside_blocks` | A | stylistic | whitespace/comment text | read
- [ ] `prefer_single_blank_line_max` | A | stylistic | whitespace/comment text | read
- [ ] `prefer_super_parameters` | A | stylistic | misc single-rule | read
- [ ] `prefer_constructor_body_assignment` | B | stylistic | other | unread
- [ ] `prefer_initializing_formals_extended` | B | comprehensive | other | read
- [ ] `prefer_required_before_optional` | B | stylistic | reorder | read
- [ ] `prefer_constructor_assertion` | C | stylistic | - | unread
- [ ] `prefer_factory_for_validation` | C | stylistic | - | unread
- [ ] `prefer_grouped_by_purpose` | C | stylistic | - | unread

#### stylistic/stylistic_widget_rules.dart (A 5, B 5, C 1)

- [ ] `prefer_container_over_sizedbox` | A | stylistic | constructor/API swap (args mapped 1:1) | read
- [ ] `prefer_edgeinsets_only` | A | stylistic | constructor/API swap (args mapped 1:1) | read
- [ ] `prefer_edgeinsets_symmetric` | A | stylistic | constructor/API swap (args mapped 1:1) | read
- [ ] `prefer_expanded_over_flexible` | A | stylistic | constructor/API swap (args mapped 1:1) | read
- [ ] `prefer_flexible_over_expanded` | A | stylistic | constructor/API swap (args mapped 1:1) | read
- [ ] `prefer_clip_r_superellipse` | B | stylistic | other | read
- [ ] `prefer_explicit_colors` | B | stylistic | other | unread
- [ ] `prefer_material_theme_colors` | B | stylistic | other | unread
- [ ] `prefer_richtext_over_text_rich` | B | stylistic | other | read
- [ ] `prefer_text_rich_over_richtext` | B | stylistic | other | read
- [ ] `prefer_clip_r_superellipse_clipper` | C | stylistic | - | unread

#### testing/debug_rules.dart (A 0, B 8, C 1)

- [ ] `avoid_unguarded_debug` | B | recommended | wrap/guard | unread
- [ ] `guard_debugger_against_test_environment` | B | essential | wrap/guard | unread
- [ ] `prefer_commenting_analyzer_ignores` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_conditional_logging` | B | professional | wrap/guard | unread
- [ ] `prefer_fail_test_case` | B | stylistic | other | unread
- [ ] `prefer_log_levels` | B | professional | other | unread
- [ ] `require_log_level_for_production` | B | professional | wrap/guard | unread
- [ ] `require_structured_logging` | B | professional | other | unread
- [ ] `prefer_log_timestamp` | C | professional | - | unread

#### testing/test_rules.dart (A 1, B 24, C 12)

- [ ] `avoid_focused_tests` | A | essential | remove-node (annotation/argument/token/initializer) | read
- [ ] `avoid_async_callback_in_fake_async` | B | essential | other | unread
- [ ] `avoid_duplicate_test_assertions` | B | pedantic | other | unread
- [ ] `avoid_empty_test_groups` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_real_dependencies_in_tests` | B | recommended | other | unread
- [ ] `avoid_skipped_tests` | B | recommended | other | read
- [ ] `avoid_test_coupling` | B | recommended | other | unread
- [ ] `avoid_test_implementation_details` | B | professional | other | unread
- [ ] `avoid_test_print_statements` | B | recommended | other | unread
- [ ] `avoid_top_level_members_in_tests` | B | professional | other | unread
- [ ] `format_test_name` | B | stylistic | other | read
- [ ] `missing_test_assertion` | B | essential | add argument/member (value choice) | unread
- [ ] `no_optional_operators_in_tests` | B | comprehensive | other | unread
- [ ] `prefer_correct_test_file_name` | B | professional | other | unread
- [ ] `prefer_test_structure` | B | professional | wrap/guard | unread
- [ ] `prefer_test_variant` | B | comprehensive | other | unread
- [ ] `require_accessibility_tests` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_animation_tests` | B | comprehensive | other | unread
- [ ] `require_integration_test_timeout` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_scroll_tests` | B | professional | add argument/member (value choice) | unread
- [ ] `require_test_cleanup` | B | professional | add argument/member (value choice) | unread
- [ ] `require_test_groups` | B | professional | other | unread
- [ ] `require_test_isolation` | B | recommended | other | unread
- [ ] `require_test_widget_pump` | B | essential | other | unread
- [ ] `require_text_input_tests` | B | professional | add argument/member (value choice) | unread
- ~~`avoid_screenshot_in_ci`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `avoid_test_on_real_device` | C | professional | - | unread
- [ ] `prefer_descriptive_test_name` | C | professional | - | unread
- [ ] `prefer_fake_over_mock` | C | stylistic | - | unread
- [ ] `prefer_symbol_over_key` | C | comprehensive | - | unread
- [ ] `prefer_test_data_builder` | C | stylistic | - | unread
- ~~`prefer_test_report`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `prefer_unique_test_names` | C | professional | - | unread
- ~~`require_dispose_verification_tests`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_edge_case_tests` | C | professional | - | unread
- [ ] `require_mock_http_client` | C | essential | - | unread
- ~~`require_performance_test`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### testing/testing_best_practices_rules.dart (A 1, B 29, C 3)

- [ ] `prefer_matcher_over_equals` | A | recommended | expression rewrite | read
- [ ] `avoid_find_all` | B | professional | other | unread
- [ ] `avoid_find_by_text` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_flaky_tests` | B | recommended | other | unread
- [ ] `avoid_hardcoded_delays` | B | professional | other | unread
- [ ] `avoid_hardcoded_test_delays` | B | recommended | other | unread
- [ ] `avoid_production_config_in_tests` | B | professional | other | unread
- [ ] `avoid_real_timer_in_widget_test` | B | recommended | other | unread
- [ ] `avoid_test_sleep` | B | essential | other | unread
- [ ] `avoid_vague_test_descriptions` | B | professional | other | unread
- [ ] `prefer_bloc_test_package` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_fake_platform` | B | comprehensive | other | unread
- [ ] `prefer_mock_http` | B | recommended | other | unread
- [ ] `prefer_mock_navigator` | B | professional | other | unread
- [ ] `prefer_mock_verify` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_pump_and_settle` | B | professional | other | unread
- [ ] `prefer_setup_teardown` | B | recommended | other | unread
- [ ] `prefer_test_find_by_key` | B | stylistic | add argument/member (value choice) | unread
- [ ] `require_arrange_act_assert` | B | professional | add argument/member (value choice) | unread
- [ ] `require_dialog_tests` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_error_case_tests` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_golden_test` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_integration_test_setup` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_mock_verification` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_pump_after_interaction` | B | professional | other | unread
- [ ] `require_screen_size_tests` | B | recommended | other | unread
- [ ] `require_test_assertions` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_test_documentation` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_test_keys` | B | professional | add argument/member (value choice) | unread
- [ ] `require_test_setup_teardown` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_real_network_calls_in_tests` | C | recommended | - | unread
- [ ] `avoid_stateful_test_setup` | C | recommended | - | unread
- [ ] `prefer_single_assertion` | C | professional | - | unread

#### ui/accessibility_rules.dart (A 0, B 38, C 10)

- [ ] `avoid_auto_play_media` | B | recommended | other | unread
- [ ] `avoid_color_only_indicators` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_color_only_meaning` | B | essential | add argument/member (value choice) | unread
- [ ] `avoid_gesture_only_interactions` | B | recommended | wrap/guard | unread
- [ ] `avoid_hidden_interactive` | B | essential | other | unread
- [ ] `avoid_hover_only` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_icon_buttons_without_tooltip` | B | recommended | other | unread
- [ ] `avoid_image_buttons_without_tooltip` | B | recommended | other | unread
- [ ] `avoid_merged_semantics_hiding_info` | B | professional | other | unread
- [ ] `avoid_motion_without_reduce` | B | recommended | other | unread
- [ ] `avoid_semantics_exclusion` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_small_touch_targets` | B | recommended | wrap/guard | unread
- [ ] `avoid_text_scale_factor_ignore` | B | recommended | other | unread
- [ ] `avoid_time_limits` | B | recommended | other | unread
- [ ] `prefer_adequate_spacing` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_explicit_semantics` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_focus_traversal_order` | B | professional | wrap/guard | unread
- [ ] `prefer_large_touch_targets` | B | recommended | other | unread
- [ ] `prefer_merge_semantics` | B | recommended | wrap/guard | unread
- [ ] `prefer_scalable_text` | B | recommended | other | unread
- [ ] `prefer_semantics_container` | B | professional | add argument/member (value choice) | read
- [ ] `prefer_semantics_sort` | B | professional | add argument/member (value choice) | unread
- [ ] `require_accessible_images` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_avatar_alt_text` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_badge_count_limit` | B | recommended | other | unread
- [ ] `require_badge_semantics` | B | recommended | wrap/guard | unread
- [ ] `require_button_semantics` | B | recommended | wrap/guard | unread
- [ ] `require_drag_alternatives` | B | professional | other | unread
- [ ] `require_error_identification` | B | essential | add argument/member (value choice) | unread
- [ ] `require_exclude_semantics_justification` | B | professional | add argument/member (value choice) | unread
- [ ] `require_focus_indicator` | B | recommended | wrap/guard | unread
- [ ] `require_heading_semantics` | B | professional | wrap/guard | unread
- [ ] `require_image_description` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_image_semantics` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_live_region` | B | professional | wrap/guard | unread
- [ ] `require_semantic_label_icons` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_semantics_label` | B | recommended | other | unread
- [ ] `require_text_scale_factor_awareness` | B | recommended | other | unread
- ~~`avoid_semantics_in_animation`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`prefer_announce_for_changes`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`prefer_external_keyboard`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`prefer_show_hide`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`require_focus_order`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`require_heading_hierarchy`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`require_link_distinction`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_minimum_contrast` | C | essential | - | unread
- ~~`require_reduced_motion_support`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- ~~`require_switch_control`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### ui/animation_rules.dart (A 0, B 15, C 5)

- [ ] `avoid_animation_in_build` | B | recommended | dispose/cancel insertion | unread
- [ ] `avoid_animation_rebuild_waste` | B | recommended | other | unread
- [ ] `avoid_clip_during_animation` | B | professional | other | unread
- [ ] `avoid_inert_animation_value_in_build` | B | recommended | other | unread
- [ ] `avoid_layout_passes` | B | professional | other | unread
- [ ] `prefer_implicit_animations` | B | professional | dispose/cancel insertion | unread
- [ ] `prefer_physics_simulation` | B | professional | other | unread
- [ ] `prefer_tween_sequence` | B | recommended | other | unread
- [ ] `require_animation_controller_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_animation_curve` | B | professional | wrap/guard | unread
- [ ] `require_animation_status_listener` | B | professional | add argument/member (value choice) | unread
- [ ] `require_animation_ticker_disposal` | B | essential | dispose/cancel insertion | unread
- [ ] `require_hero_tag_uniqueness` | B | recommended | other | unread
- [ ] `require_staggered_animation_delays` | B | comprehensive | other | unread
- [ ] `require_vsync_mixin` | B | essential | add argument/member (value choice) | unread
- [ ] `avoid_excessive_rebuilds_animation` | C | essential | - | unread
- [ ] `avoid_hardcoded_duration` | C | professional | - | unread
- [ ] `avoid_multiple_animation_controllers` | C | professional | - | unread
- [ ] `avoid_overlapping_animations` | C | essential | - | unread
- [ ] `prefer_spring_animation` | C | recommended | - | unread

#### ui/internationalization_rules.dart (A 0, B 20, C 5)

- [ ] `avoid_hardcoded_locale` | B | professional | other | unread
- [ ] `avoid_hardcoded_locale_strings` | B | professional | other | unread
- [ ] `avoid_hardcoded_strings_in_ui` | B | professional | other | unread
- [ ] `avoid_string_concatenation_for_l10n` | B | recommended | other | unread
- [ ] `avoid_string_concatenation_in_ui` | B | professional | other | unread
- [ ] `avoid_string_concatenation_l10n` | B | recommended | other | unread
- [ ] `avoid_text_in_images` | B | professional | other | unread
- [ ] `prefer_date_format` | B | professional | other | unread
- [ ] `prefer_intl_message_description` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_intl_name` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_number_format` | B | recommended | other | unread
- [ ] `prefer_providing_intl_description` | B | pedantic | add argument/member (value choice) | unread
- [ ] `prefer_providing_intl_examples` | B | pedantic | add argument/member (value choice) | unread
- [ ] `require_intl_args_match` | B | essential | other | unread
- [ ] `require_intl_currency_format` | B | recommended | other | unread
- [ ] `require_intl_date_format_locale` | B | recommended | other | unread
- [ ] `require_intl_plural_rules` | B | essential | other | unread
- [ ] `require_locale_aware_formatting` | B | professional | other | unread
- [ ] `require_number_format_locale` | B | recommended | other | unread
- [ ] `require_plural_handling` | B | professional | other | unread
- [ ] `avoid_hardcoded_app_name` | C | professional | - | unread
- [ ] `avoid_manual_date_formatting` | C | recommended | - | unread
- [ ] `provide_correct_intl_args` | C | essential | - | unread
- [ ] `require_intl_locale_initialization` | C | comprehensive | - | unread
- ~~`require_rtl_support`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### ui/navigation_rules.dart (A 0, B 29, C 9)

- [ ] `avoid_deep_link_sensitive_params` | B | essential | other | unread
- [ ] `avoid_go_router_push_replacement_confusion` | B | recommended | other | unread
- [ ] `avoid_go_router_string_paths` | B | professional | other | unread
- [ ] `avoid_navigator_context_issue` | B | recommended | other | read
- [ ] `avoid_nested_navigators_misuse` | B | professional | wrap/guard | unread
- [ ] `avoid_nested_routes_without_parent` | B | recommended | other | unread
- [ ] `avoid_pop_without_result` | B | professional | other | unread
- [ ] `avoid_push_replacement_misuse` | B | recommended | other | unread
- [ ] `prefer_go_router_builder` | B | professional | other | unread
- [ ] `prefer_go_router_redirect` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_go_router_redirect_auth` | B | comprehensive | reorder | unread
- [ ] `prefer_route_settings_name` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_shell_route_for_persistent_ui` | B | professional | wrap/guard | unread
- [ ] `prefer_shell_route_shared_layout` | B | professional | other | unread
- [ ] `prefer_typed_route_params` | B | recommended | other | unread
- [ ] `prefer_url_launcher_uri_over_string` | B | professional | other | read
- [ ] `require_deep_link_fallback` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_deep_link_testing` | B | professional | other | unread
- [ ] `require_go_router_error_handler` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_go_router_fallback_route` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_go_router_refresh_listenable` | B | professional | add argument/member (value choice) | unread
- [ ] `require_go_router_typed_params` | B | comprehensive | other | unread
- [ ] `require_pop_result_type` | B | professional | add argument/member (value choice) | unread
- [ ] `require_route_guards` | B | essential | add argument/member (value choice) | unread
- [ ] `require_stateful_shell_route_tabs` | B | professional | other | unread
- [ ] `require_step_count_indicator` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_stepper_validation` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_unknown_route_handler` | B | essential | add argument/member (value choice) | unread
- [ ] `require_url_launcher_encoding` | B | recommended | other | unread
- [ ] `avoid_circular_redirects` | C | essential | - | unread
- [ ] `avoid_go_router_inline_creation` | C | essential | - | unread
- [ ] `avoid_navigator_push_unnamed` | C | recommended | - | unread
- ~~`prefer_branch_io_or_firebase_links`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `prefer_go_router_extra_typed` | C | recommended | - | unread
- [ ] `prefer_named_routes_for_deep_links` | C | professional | - | unread
- [ ] `require_auto_route_page_suffix` | C | stylistic | - | unread
- [ ] `require_route_transition_consistency` | C | professional | - | unread
- ~~`require_will_pop_scope`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed

#### ui/notification_rules.dart (A 0, B 8, C 1)

- [ ] `avoid_notification_payload_sensitive` | B | recommended | other | unread
- [ ] `avoid_notification_silent_failure` | B | essential | error handling insertion | unread
- [ ] `prefer_local_notification_for_immediate` | B | recommended | other | unread
- [ ] `prefer_notification_custom_sound` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_notification_grouping` | B | professional | add argument/member (value choice) | unread
- [ ] `require_notification_channel_android` | B | essential | add argument/member (value choice) | unread
- [ ] `require_notification_initialize_per_platform` | B | professional | add argument/member (value choice) | unread
- [ ] `require_notification_timezone_awareness` | B | comprehensive | other | unread
- [ ] `avoid_notification_same_id` | C | essential | - | unread

#### widget/avoid_mounted_check_in_finally_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_mounted_check_in_finally` | B | recommended | wrap/guard | unread

#### widget/build_method_rules.dart (A 0, B 8, C 3)

- [ ] `avoid_analytics_in_build` | B | recommended | other | unread
- [ ] `avoid_dialog_in_build` | B | essential | other | unread
- [ ] `avoid_json_encode_in_build` | B | recommended | other | unread
- [ ] `avoid_snackbar_in_build` | B | recommended | other | unread
- [ ] `prefer_compute_over_isolate_run` | B | comprehensive | other | unread
- [ ] `prefer_for_loop_in_children` | B | professional | other | unread
- [ ] `prefer_single_container` | B | recommended | other | unread
- [ ] `prefer_single_setstate` | B | recommended | other | unread
- [ ] `avoid_canvas_operations_in_build` | C | recommended | - | unread
- [ ] `avoid_gradient_in_build` | C | recommended | - | unread
- [ ] `avoid_hardcoded_feature_flags` | C | professional | - | unread

#### widget/dialog_snackbar_rules.dart (A 0, B 5, C 0)

- [ ] `avoid_snackbar_queue_buildup` | B | professional | other | unread
- [ ] `require_dialog_barrier_dismissible` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_dialog_result_handling` | B | professional | other | unread
- [ ] `require_snackbar_action_for_undo` | B | professional | add argument/member (value choice) | unread
- [ ] `require_snackbar_duration` | B | recommended | add argument/member (value choice) | unread

#### widget/flutter_migration_widget_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_chip_delete_inkwell_circle_border` | B | stylistic | other | unread

#### widget/forms_rules.dart (A 0, B 21, C 4)

- [ ] `avoid_form_validation_on_change` | B | professional | other | unread
- [ ] `avoid_form_without_unfocus` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_keyboard_overlap` | B | essential | wrap/guard | unread
- [ ] `avoid_validation_in_build` | B | recommended | other | unread
- [ ] `prefer_input_formatters` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_on_field_submitted` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_regex_validation` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_text_input_action` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_autofill_hints` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_error_message_context` | B | professional | other | unread
- [ ] `require_form_auto_validate_mode` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_form_field_controller` | B | professional | add argument/member (value choice) | unread
- [ ] `require_form_key` | B | essential | add argument/member (value choice) | unread
- [ ] `require_form_restoration` | B | professional | add argument/member (value choice) | unread
- [ ] `require_keyboard_action_type` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_keyboard_dismiss_on_scroll` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_keyboard_type` | B | professional | add argument/member (value choice) | unread
- [ ] `require_secure_keyboard` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_stepper_state_management` | B | professional | wrap/guard | unread
- [ ] `require_submit_button_state` | B | professional | add argument/member (value choice) | unread
- [ ] `require_text_input_type` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_clearing_form_on_error` | C | essential | - | unread
- [ ] `avoid_form_in_alert_dialog` | C | professional | - | unread
- [ ] `prefer_form_bloc_for_complex` | C | professional | - | unread
- [ ] `require_form_key_in_stateful_widget` | C | essential | - | unread

#### widget/never_discard_build_context_rules.dart (A 0, B 0, C 1)

- [ ] `never_discard_build_context` | C | recommended | - | unread

#### widget/scroll_rules.dart (A 0, B 15, C 3)

- [ ] `avoid_excessive_bottom_nav_items` | B | professional | other | unread
- [ ] `avoid_infinite_scroll_duplicate_requests` | B | professional | wrap/guard | unread
- [ ] `avoid_listview_children_for_large_lists` | B | recommended | other | unread
- [ ] `avoid_multiple_autofocus` | B | recommended | other | unread
- [ ] `avoid_nested_scrollables_conflict` | B | recommended | other | unread
- [ ] `avoid_refresh_without_await` | B | recommended | other | unread
- [ ] `avoid_shrinkwrap_in_scrollview` | B | recommended | other | unread
- [ ] `prefer_cache_extent` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_item_extent` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_prototype_item` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `prefer_sliver_for_mixed_scroll` | B | professional | other | unread
- [ ] `require_add_automatic_keep_alives_off` | B | comprehensive | add argument/member (value choice) | unread
- [ ] `require_key_for_reorderable` | B | essential | add argument/member (value choice) | unread
- [ ] `require_pagination_for_large_lists` | B | essential | other | unread
- [ ] `require_refresh_indicator_on_lists` | B | recommended | wrap/guard | unread
- [ ] `avoid_shrink_wrap_expensive` | C | essential | - | unread
- [ ] `prefer_infinite_scroll_preload` | C | professional | - | unread
- [ ] `require_tab_controller_length_sync` | C | essential | - | unread

#### widget/theming_rules.dart (A 0, B 3, C 3)

- [ ] `avoid_elevation_opacity_in_dark` | B | professional | other | unread
- [ ] `prefer_dark_mode_colors` | B | professional | other | unread
- [ ] `require_dark_mode_testing` | B | recommended | add argument/member (value choice) | unread
- ~~`prefer_high_contrast_mode`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `prefer_theme_extensions` | C | professional | - | unread
- [ ] `require_semantic_colors` | C | professional | - | unread

#### widget/ui_ux_rules.dart (A 0, B 19, C 2)

- [ ] `avoid_badge_without_meaning` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_loading_flash` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_adaptive_icons` | B | recommended | other | unread
- [ ] `prefer_avatar_loading_placeholder` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_cached_paint_objects` | B | comprehensive | other | unread
- [ ] `prefer_itemextent_when_known` | B | comprehensive | other | unread
- [ ] `prefer_master_detail_for_large` | B | professional | other | unread
- [ ] `prefer_skeleton_over_spinner` | B | recommended | other | unread
- [ ] `require_currency_formatting_locale` | B | recommended | other | unread
- [ ] `require_custom_painter_shouldrepaint` | B | professional | other | unread
- [ ] `require_empty_results_state` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_graphql_operation_names` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_number_formatting_locale` | B | professional | other | unread
- [ ] `require_pagination_error_recovery` | B | recommended | error handling insertion | unread
- [ ] `require_pagination_loading_state` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_search_debounce` | B | essential | wrap/guard | unread
- [ ] `require_search_loading_indicator` | B | recommended | other | unread
- [ ] `require_tab_state_preservation` | B | professional | other | unread
- [ ] `require_webview_progress_indicator` | B | comprehensive | add argument/member (value choice) | unread
- ~~`prefer_outlined_icons`~~ | removed in 17.15.1 (empty placeholder, never reported); no fix needed
- [ ] `require_responsive_breakpoints` | C | recommended | - | unread

#### widget/widget_layout_constraints_rules.dart (A 3, B 25, C 12)

- [ ] `avoid_border_all` | A | professional | constructor/API swap (args mapped 1:1) | read
- [ ] `prefer_correct_edge_insets_constructor` | A | professional | constructor/API swap (args mapped 1:1) | read
- [ ] `prefer_transform_over_container` | A | recommended | constructor/API swap (args mapped 1:1) | read
- [ ] `avoid_absorb_pointer_misuse` | B | professional | other | unread
- [ ] `avoid_fixed_dimensions` | B | professional | other | unread
- [ ] `avoid_fixed_size_in_scaffold_body` | B | essential | wrap/guard | unread
- [ ] `avoid_gesture_detector_in_scrollview` | B | professional | other | unread
- [ ] `avoid_nested_scaffolds` | B | essential | other | unread
- [ ] `avoid_opacity_misuse` | B | recommended | other | unread
- [ ] `avoid_repaint_boundary_misuse` | B | professional | other | unread
- [ ] `avoid_sized_box_expand` | B | professional | other | unread
- [ ] `avoid_stack_without_positioned` | B | recommended | wrap/guard | unread
- [ ] `avoid_textfield_in_row` | B | essential | wrap/guard | unread
- [ ] `avoid_unbounded_constraints` | B | recommended | wrap/guard | unread
- [ ] `avoid_unconstrained_box_misuse` | B | recommended | other | unread
- [ ] `avoid_unconstrained_images` | B | professional | add argument/member (value choice) | unread
- [ ] `check_for_equals_in_render_object_setters` | B | professional | wrap/guard | unread
- [ ] `prefer_clip_behavior` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_custom_single_child_layout` | B | pedantic | other | unread
- [ ] `prefer_fractional_sizing` | B | recommended | other | unread
- [ ] `prefer_ignore_pointer` | B | recommended | other | unread
- [ ] `prefer_intrinsic_dimensions` | B | recommended | wrap/guard | unread
- [ ] `prefer_page_storage_key` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_positioned_directional` | B | recommended | other | read
- [ ] `prefer_safe_area_aware` | B | recommended | wrap/guard | unread
- [ ] `prefer_sliver_app_bar` | B | recommended | other | unread
- [ ] `prefer_spacing_over_sizedbox` | B | stylistic | other | read
- [ ] `require_overflow_box_rationale` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_builder_index_out_of_bounds` | C | essential | - | unread
- [ ] `avoid_deep_widget_nesting` | C | recommended | - | unread
- [ ] `avoid_deeply_nested_widgets` | C | recommended | - | unread
- [ ] `avoid_hardcoded_layout_values` | C | recommended | - | unread
- [ ] `avoid_layout_builder_misuse` | C | professional | - | unread
- [ ] `avoid_misnamed_padding` | C | recommended | - | unread
- [ ] `avoid_positioned_outside_stack` | C | essential | - | unread
- [ ] `avoid_table_cell_outside_table` | C | essential | - | unread
- [ ] `avoid_wrapping_in_padding` | C | professional | - | unread
- [ ] `consistent_update_render_object` | C | professional | - | unread
- [ ] `prefer_layout_builder_for_constraints` | C | recommended | - | unread
- [ ] `prefer_opacity_widget` | C | professional | - | unread

#### widget/widget_layout_flex_scroll_rules.dart (A 0, B 1, C 0)

- [ ] `avoid_animated_size_in_wrap` | B | essential | other | unread

#### widget/widget_lifecycle_rules.dart (A 5, B 26, C 4)

- [ ] `avoid_set_state_in_dispose` | A | recommended | unwrap setState | read
- [ ] `avoid_unnecessary_overrides_in_state` | A | professional | reuse existing fix class | read
- [ ] `avoid_unnecessary_setstate` | A | recommended | unwrap setState | read
- [ ] `require_super_dispose_call` | A | recommended | insert argument/type/member | read
- [ ] `require_super_init_state_call` | A | recommended | insert argument/type/member | read
- [ ] `always_remove_listener` | B | essential | dispose/cancel insertion | unread
- [ ] `avoid_build_context_in_providers` | B | recommended | other | unread
- [ ] `avoid_context_in_initstate_dispose` | B | recommended | dispose/cancel insertion | unread
- [ ] `avoid_expensive_did_change_dependencies` | B | professional | wrap/guard | unread
- [ ] `avoid_global_keys_in_state` | B | recommended | other | unread
- [ ] `avoid_inherited_widget_in_initstate` | B | essential | reorder | unread
- [ ] `avoid_late_context` | B | recommended | other | unread
- [ ] `avoid_mounted_in_setstate` | B | essential | other | read
- [ ] `avoid_public_members_in_states` | B | recommended | other | unread
- [ ] `avoid_state_constructors` | B | recommended | other | unread
- [ ] `avoid_stateless_widget_initialized_fields` | B | recommended | other | unread
- [ ] `avoid_undisposed_instances` | B | essential | dispose/cancel insertion | unread
- [ ] `avoid_unnecessary_stateful_widgets` | B | professional | other | unread
- [ ] `avoid_unsafe_setstate` | B | comprehensive | wrap/guard | unread
- [ ] `dispose_widget_fields` | B | recommended | dispose/cancel insertion | unread
- [ ] `nullify_after_dispose` | B | recommended | add argument/member (value choice) | read
- [ ] `pass_existing_future_to_future_builder` | B | essential | other | unread
- [ ] `prefer_widget_state_mixin` | B | professional | other | unread
- [ ] `require_animation_disposal` | B | essential | dispose/cancel insertion | unread
- [ ] `require_field_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_focus_node_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_init_state_idempotent` | B | essential | dispose/cancel insertion | unread
- [ ] `require_scroll_controller_dispose` | B | essential | dispose/cancel insertion | unread
- [ ] `require_should_rebuild` | B | professional | other | unread
- [ ] `require_timer_cancellation` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_widgets_binding_callback` | B | recommended | wrap/guard | unread
- [ ] `avoid_recursive_widget_calls` | C | essential | - | unread
- [ ] `avoid_scaffold_messenger_after_await` | C | recommended | - | unread
- [ ] `avoid_unremovable_callbacks_in_listeners` | C | comprehensive | - | unread
- [ ] `pass_existing_stream_to_stream_builder` | C | essential | - | unread

#### widget/widget_patterns_avoid_prefer_rules.dart (A 4, B 38, C 13)

- [ ] `avoid_mediaquery_in_build` | A | recommended | reuse existing fix class | read
- [ ] `avoid_unnecessary_containers_resolved` | A | recommended | constructor/API swap (args mapped 1:1) | read
- [ ] `avoid_unused_callback_parameters` | A | professional | reuse existing fix class | read
- [ ] `prefer_const_literals_to_create_immutables_widget_scoped` | A | recommended | insert keyword/annotation | read
- [ ] `avoid_bool_in_widget_constructors` | B | professional | other | unread
- [ ] `avoid_double_tap_submit` | B | recommended | other | unread
- [ ] `avoid_duplicate_widget_keys` | B | essential | other | unread
- [ ] `avoid_fitted_box_for_text` | B | professional | other | unread
- [ ] `avoid_gesture_conflict` | B | recommended | other | unread
- [ ] `avoid_gesture_without_behavior` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_hardcoded_text_styles` | B | recommended | other | unread
- [ ] `avoid_image_repeat` | B | professional | other | unread
- [ ] `avoid_image_without_cache` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_incorrect_image_opacity` | B | recommended | other | unread
- [ ] `avoid_large_images_in_memory` | B | recommended | add argument/member (value choice) | unread
- [ ] `avoid_missing_image_alt` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_multiple_material_apps` | B | essential | other | unread
- [ ] `avoid_navigation_in_build` | B | recommended | other | unread
- [ ] `avoid_navigator_push_without_route_name` | B | professional | other | unread
- [ ] `avoid_nullable_widget_methods` | B | pedantic | wrap/guard | unread
- [ ] `avoid_parenthesized_button_caption` | B | comprehensive | other | unread
- [ ] `avoid_service_locator_overuse` | B | professional | other | unread
- [ ] `avoid_stateful_widget_in_list` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_text_scale_factor` | B | recommended | other | read
- [ ] `avoid_unnecessary_gesture_detector` | B | professional | add argument/member (value choice) | unread
- [ ] `avoid_unrestricted_text_field_length` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_actions_and_shortcuts` | B | recommended | other | unread
- [ ] `prefer_asset_image_for_local` | B | recommended | other | unread
- [ ] `prefer_cached_network_image` | B | professional | other | unread
- [ ] `prefer_carousel_view` | B | professional | other | unread
- [ ] `prefer_cursor_for_buttons` | B | recommended | add argument/member (value choice) | read
- [ ] `prefer_define_hero_tag` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_fit_cover_for_background` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_getter_over_method` | B | stylistic | other | unread
- [ ] `prefer_safe_area_consumer` | B | professional | other | unread
- [ ] `prefer_scaffold_messenger_maybeof` | B | professional | other | read
- [ ] `prefer_search_anchor` | B | professional | other | unread
- [ ] `prefer_single_widget_per_file` | B | professional | reorder | unread
- [ ] `prefer_tap_region_for_dismiss` | B | professional | wrap/guard | unread
- [ ] `prefer_text_rich` | B | professional | other | read
- [ ] `prefer_utc_datetimes` | B | professional | other | unread
- [ ] `prefer_widget_private_members` | B | professional | other | unread
- [ ] `avoid_catching_generic_exception` | C | recommended | - | unread
- [ ] `avoid_find_child_in_build` | C | recommended | - | unread
- [ ] `avoid_form_without_key` | C | recommended | - | unread
- [ ] `avoid_hardcoded_asset_paths` | C | professional | - | unread
- [ ] `avoid_late_without_guarantee` | C | comprehensive | - | unread
- [ ] `avoid_regex_in_loop` | C | recommended | - | unread
- [ ] `avoid_returning_widgets` | C | pedantic | - | unread
- [ ] `avoid_static_route_config` | C | professional | - | unread
- [ ] `avoid_uncontrolled_text_field` | C | recommended | - | unread
- [ ] `prefer_extracting_callbacks` | C | professional | - | unread
- [ ] `prefer_feature_folder_structure` | C | pedantic | - | unread
- [ ] `prefer_overlay_portal` | C | professional | - | unread
- [ ] `prefer_split_widget_const` | C | professional | - | unread

#### widget/widget_patterns_require_rules.dart (A 1, B 19, C 6)

- [ ] `require_rethrow_preserve_stack` | A | comprehensive | reuse existing fix class | read
- [ ] `prefer_overlay_portal_layout_builder` | B | professional | other | unread
- [ ] `require_animated_builder_child` | B | comprehensive | other | unread
- [ ] `require_button_loading_state` | B | recommended | other | unread
- [ ] `require_default_text_style` | B | recommended | wrap/guard | unread
- [ ] `require_dialog_barrier_consideration` | B | recommended | dispose/cancel insertion | unread
- [ ] `require_disabled_state` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_drag_feedback` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_error_widget` | B | essential | wrap/guard | unread
- [ ] `require_form_validation` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_hover_states` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_image_picker_permission_android` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_locale_for_text` | B | professional | other | unread
- [ ] `require_long_press_callback` | B | recommended | add argument/member (value choice) | unread
- [ ] `require_orientation_handling` | B | recommended | other | unread
- [ ] `require_refresh_indicator` | B | recommended | wrap/guard | unread
- [ ] `require_safe_area_handling` | B | recommended | wrap/guard | unread
- [ ] `require_text_form_field_in_form` | B | comprehensive | wrap/guard | unread
- [ ] `require_theme_color_from_scheme` | B | professional | other | unread
- [ ] `require_webview_navigation_delegate` | B | professional | add argument/member (value choice) | unread
- [ ] `require_image_picker_permission_ios` | C | recommended | - | unread
- [ ] `require_permission_manifest_android` | C | recommended | - | unread
- [ ] `require_permission_plist_ios` | C | recommended | - | unread
- [ ] `require_url_launcher_queries_android` | C | recommended | - | unread
- [ ] `require_url_launcher_schemes_ios` | C | recommended | - | unread
- [ ] `require_window_size_constraints` | C | professional | - | unread

#### widget/widget_patterns_ux_rules.dart (A 0, B 9, C 1)

- [ ] `avoid_brightness_check_for_theme` | B | professional | other | unread
- [ ] `prefer_action_button_tooltip` | B | recommended | add argument/member (value choice) | unread
- [ ] `prefer_color_scheme_from_seed` | B | professional | other | unread
- [ ] `prefer_keyboard_shortcuts` | B | professional | add argument/member (value choice) | unread
- [ ] `prefer_rich_text_for_complex` | B | professional | other | unread
- [ ] `prefer_semantic_widget_names` | B | professional | other | unread
- [ ] `prefer_state_class_below_widget` | B | professional | reorder | read
- [ ] `prefer_system_theme_default` | B | recommended | other | unread
- [ ] `prefer_text_theme` | B | professional | other | unread
- [ ] `prefer_cupertino_for_ios_feel` | C | professional | - | unread
