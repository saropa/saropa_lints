# Finish Report (2026-12-03): quick fixes, LSP code actions and Fix All

Fix All and the language server could place edits on stale or edited text, drop shared imports when a fix was unchecked, omit closed files, and over-report what was applied; the `fix` CLI exited 0 on write failures and stripped UTF-8 BOMs. Two new quick fixes (`prefer_correct_error_name`, `avoid_unused_callback_parameters`) could produce wrong code when Fix All applied several instances computed against the same source.

Scope: commits 6b12698f7, 1cb2905e7, 762447432 plus the follow-up review fixes listed below.

## Fixes

| # | Defect | Resolution | Regression test |
|---|---|---|---|
| 1 | Two unused callback parameters both renamed to `_` (duplicate definition below Dart 3.7) | Pre-wildcard names assigned per position across all unused positional parameters (`_`, `__`, ...) so every fix instance derives the same collision-free assignment | `test/rules/quick_fix_batch2_test.dart` "two unused parameters get distinct names under Fix All" |
| 2 | Edits made during collection misplaced fixes | Extension snapshots each edited file after its batch; before apply, files whose text changed (or were dirty/unreadable) are dropped and reported as `changedDuringRun` | `extension/src/test/bulkFix/bulkFixModel.test.ts` (changedKeys, dropChangedCandidates) |
| 3 | Deduplicated shared edit owned by the first candidate only | Planner and accumulator keep full edit lists; the preview puts shared edits in one "Shared edits" entry; CLI writer dedupes | `test/lsp/bulk_fix_planner_test.dart`, `bulkFixModel.test.ts` (partitionSharedEdits) |
| 4 | didClose deleted cached diagnostics, so workspace Fix All omitted closed files | Cache, stamp and published diagnostics kept on close; staleness handled by mtime | `test/lsp/lsp_bulk_fix_test.dart` "a closed file stays in the workspace Fix All summary" |
| 5 | Code actions used stale offsets after an on-disk change; didOpen text not recorded | codeAction refreshes stale cached entries; didOpen text recorded for the unsaved check | `lsp_bulk_fix_test.dart` codeAction re-analysis and didOpen-unsaved tests |
| 6 | mtime read after analysis; failed refresh kept stale cache | Stamp read before analysis; stale entry dropped before re-analysis and on analysis failure | Covered indirectly by the codeAction re-analysis test; the mid-analysis race itself is untested |
| 7 | Nested catches both renamed to `e`, rebinding outer references | Fix declines when the clause reads an enclosing catch's exception parameter | `test/scan/quick_fix_batch1_misc_test.dart` nested-catch tests |
| 8 | "Applied" count overstated when entries were unchecked | Toast reports fixes offered and files actually changed (measured against the snapshot) | `changedKeys` test; toast wording unrendered |
| 9 | CLI exited 0 on write failure and stripped the BOM | New writer keeps the BOM; CLI exits 1 when any file fails | `test/lsp/bulk_fix_writer_test.dart`, `test/bin/fix_cli_test.dart` (BOM and read-only exit 1) |
| 10 | Hardcoded English "server not running" errors | `l10n('bulkFix.serverNotRunning')` in both sites | `bulkFixModel.test.ts` "a missing server fails with the localized message" |

## Verification

- `dart analyze --fatal-infos` on changed Dart files: no issues.
- Dart tests (planner, writer, quick-fix batches 1-3, fix smoke): 168 passed. LSP and CLI end-to-end (`lsp_bulk_fix_test`, `lsp_code_action_test`, `fix_cli_test`): 19 passed.
- Extension: `tsc --noEmit -p .` and `tsc -p tsconfig.test.json` clean; `npm run compile` succeeded; `out-test/test/bulkFix/**` mocha 18 passed.
- Not done: F5 / Extension Development Host rendering (Refactor Preview "Shared edits" entry, result toast, skip report), locale regeneration (all `bulkFix.*` keys missing from 24 locales; locale-parity mocha fails until then), full test suite.

## Hardening follow-up

| # | Assumption | Outcome | Regression test |
|---|---|---|---|
| H1 | Edits made while the Refactor Preview is open | Detected, not prevented. The installed `@types/vscode` has no versioned `WorkspaceEdit` (no member takes a version; `WorkspaceEditMetadata` has only `isRefactoring`) and no API to block Apply. `PreviewEditGuard` watches document changes (foreign = undo/redo or a change not contained in a planned edit) and disk changes of closed files, warns at once with a Discard button (internal `refactorPreview.discard`, fallback message), and after Apply replaces the result toast with a warning naming the files. | `bulkFixHardening.test.ts` (isOwnChange, isForeignChange); guard wiring untested |
| H2 | Mixed CRLF/LF files skipped as `changedDuringRun` | Comparison ignores `\r\n` vs `\n`; a lone `\r` is still a change (server breaks lines on `\n` only) | `bulkFixHardening.test.ts` line-ending tests |
| H3 | Mid-analysis write (mtime race) untested | Stamp ordering extracted to `lib/src/bulk_fix/analysis_stamp.dart`, used by `lsp_server.dart` | `test/lsp/analysis_stamp_test.dart` |
| H4 | Very large runs | Preview capped at 5,000 fixes by whole file, modal notice first, held-back fixes listed as `previewLimit`; quadratic dedupe/grouping replaced with keyed maps | 25,000-fix model test (about 0.8 s); 5,000-fix planner/apply test |
| H5 | BOM offsets; nested-catch report order; read-only test as root | CLI BOM run must match the no-BOM run byte for byte; nested-catch tests select by offset, plus an outer-clause test; read-only test skipped as root | `fix_cli_test.dart`, `quick_fix_batch1_misc_test.dart` |

Verification: bulkFix mocha 29 passed; Dart stamp/planner/writer 25 passed; batch1, fix CLI, LSP bulk-fix and code-action end-to-end 48 passed; both typechecks clean for bulkFix; esbuild bundle built; `dart analyze --fatal-infos` on changed Dart files clean. Not done: F5 rendering of the guard warnings and the cap notice, locale regeneration for the new `bulkFix.*` keys.

## Review follow-up

| # | Finding | Outcome | Regression test |
|---|---|---|---|
| R1 | Unsaved-buffer check compared bytes; mixed CRLF/LF read as unsaved | Server compares with `\r\n` normalized (lone `\r` still differs) | E2E: mixed-break file collects fixes |
| R2 | Deleted/renamed files kept cache and squiggles | `didClose` and the freshness check forget a missing file and publish empty diagnostics | E2E: with and without `didClose` |
| R3 | Summary and startup scan skipped cached files without a freshness check | Summary refreshes every file in scope (workspace scope included); scan skips only when the stamp matches the mtime | E2E: listed and workspace summary; deferred-scan test |
| R4 | Snapshot read after the batch missed changes during collection | Server returns `fileStamps` (FNV-1a over EOL-normalized text); a snapshot whose stamp differs is left out, so its fixes are skipped | Dart and mocha tests pin identical stamp values; E2E stamp check |
| R5 | Failed re-analysis dropped the file silently | Ledger keeps a failure marker, clears squiggles; summary retries and returns `failedFiles`; prompt and empty state say so | `lsp_analysis_ledger_test.dart` (failure not triggerable end to end) |
| R6 | 1,000+ edits merged into one change read as foreign | Verified in VS Code `pieceTreeTextBuffer.ts` (`_reduceOperations`, no trimming); merged change rebuilt from the snapshot, unchecked entries allowed | mocha: 1,200-edit merged change, partial, CRLF, foreign |
| R7 | Open-document match ignored scheme | `isSameFileDocument` requires `file` | mocha |
| R8 | Quadratic dedup in `applyBulkFixEdits` | Record-keyed set | 60,000-edit test (old code 3.6 s, bound 2 s) |
| R9 | Size and parameter limits | `bulkFixCommands.ts` split into `bulkFixOutcome.ts` and `bulkFixResultMessages.ts`; `bulkFixApplyPlan.ts` into `bulkFixTextCompare.ts` and `bulkFixOwnChange.ts`; `reportOutcome` takes 2 parameters | existing suites |

Verification: Dart 75 passed (stamp, ledger, planner, writer, LSP bulk-fix and code-action end to end, fix CLI); bulkFix mocha 36 passed; both typechecks clean; `npm run compile` succeeded; `dart analyze --fatal-infos` on changed Dart files clean. Not done: F5 rendering of the new failed-files lines, locale regeneration for `bulkFix.confirm.failedFiles` and `bulkFix.empty.failedFiles`, and running the new end-to-end tests against the old code.

## Hardening round 2

| # | Item | Outcome | Regression test |
|---|---|---|---|
| S1 | Summary stat'ed every cached file one at a time | Measured on 5,000 files (Windows, warm cache): sequential 0.5-1.1 s, 20-wide batches 0.10-0.14 s. `LspFileFreshness.refreshAll` reads mtimes in batches of 20, then re-analyzes stale files in order; the summary honors `$/cancelRequest` between steps (queued cancels included) and answers -32800; the "counting" notification is cancellable. No progress counter was added (the stat phase is about 0.1 s at the 5,000-file scan cap). | `lsp_file_freshness_test.dart`; E2E canceled summary; mocha token forwarding |
| S2 | Failed re-analysis only unit-tested | `SAROPA_LSP_TEST_HOOKS=1` makes the analysis of a file containing `saropa-lsp-test:fail-analysis` throw (`lsp_test_hooks.dart`) | E2E: break the file, summary reports `failedFiles: 1`, squiggles cleared, repair, retry counts it |
| S3 | Hash duplicated in Dart and TypeScript; 32-bit | R4 superseded: collect returns `fileTexts` (exact text of each edited file); only the extension compares (CRLF and leading BOM ignored). `content_stamp.dart` and its test deleted | E2E `fileTexts` equals disk; mocha same-length change, BOM, lone CR |
| S4 | `bin/lsp_server.dart` over size limit | Code actions, Fix All, staleness, unsaved buffers moved to `lib/src/lsp/` (1,737 lines at commit 762447432, 1,434 after round 3; every new module under 200) | existing E2E suites |

Verification: Dart LSP, freshness, ledger, stamp, planner, writer and fix CLI tests (including every end-to-end test) 89 passed; bulkFix mocha 38 passed; both typechecks clean for bulkFix; `npm run compile` succeeded; `dart analyze --fatal-infos` on changed Dart files clean. Not done: F5 check of the cancellable counting notification.

## Hardening round 3

| # | Finding | Outcome | Regression test |
|---|---|---|---|
| T1 | Collect silently omitted a requested file with no analysis (failed, deleted, excluded) | Reported as a whole-file `unresolved` skip (line 0, rule filter or empty); the report prints the path without a line | E2E: deleted file appears in `skipped` |
| T2 | didClose kept generated/out-of-scope files, so workspace Fix All edited them | Scan patterns moved to `lsp_workspace_scope.dart`; workspace/rule summary scope filtered to the scan's file set; didClose forgets out-of-scope entries and clears their squiggles | Unit `lsp_workspace_scope_test.dart`; E2E file under `extra/` (bin/ and build/ produced no finding of the fixture rule, so they could not carry the check) |
| T3 | `fileTexts` was a fresh disk read, edits came from the analyzer | Collector returns the analyzer text per edited file (resolved unit content; cross-file targets via the same session's `getFile`); no disk fallback; a target seen with two texts in one batch is skipped | E2E: disk rewritten with the mtime restored, `fileTexts` equals the analyzed text. Cross-file and conflict paths have no test |
| T4 | A refused snapshot could be accepted by a later batch | `SnapshotStore` keeps refusals sticky and refuses an accepted file whose later server text differs | mocha `bulkFixRunState.test.ts` |
| T5 | Substring/deletion counted as the apply's own change | Single-edit match requires the exact range and text (EOL-normalized); merged-apply path unchanged | mocha (deletion, partial text, other range) |
| T6 | Problems entries lingered for files deleted after close | Client registers a delete-only `**/*.dart` watcher; server handles `workspace/didChangeWatchedFiles`; config reload forgets deleted files first | E2E watcher event clears squiggles |
| T7 | Warning consumed by a file later restricted out | `ForeignTracker` frees the warning and gives it to a remaining flagged file | mocha |
| T8 | A throwing request handler sent no response | codeAction, summary and collect run through `_answer`: -32603 on throw, cancel record cleared in `finally` | E2E: non-file URI codeAction gets -32603, server keeps answering |
| T9 | `bulkFixModel.ts` 232 and `bulkFixCommands.ts` 201 lines | Split into `bulkFixGrouping.ts` and `bulkFixCollectRun.ts` (180 and 150 lines) | existing suites |
| T10 | Unformatted Dart | `dart format` on the Fix All Dart files | n/a |

Verification: Dart LSP and fix CLI tests (every end-to-end test included) 98 passed; bulkFix mocha 47 passed; both typechecks clean; `npm run compile` succeeded; `dart analyze --fatal-infos` on changed Dart files clean. The new end-to-end tests were not run against the old code. Not done: F5 check of the report line for whole-file skips and of the preview-guard warning hand-over; the watcher misses a deleted folder (glob matches files only).

## Open items

- Plan `plans/PLAN_quick_fix_all.md` stays the single active quick-fix plan; Phase 1 open items (F5, locales, preview-open edit race) remain there.
- `bugs/infra_professional_tier_empty_rules_never_report.md` remains open.
