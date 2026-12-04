# Config audit (`dart run saropa_lints:config_audit` + extension "Check Config Files")

Spec: `plans/history/2026.12/2026.12.04/saropa_lints_configuration_handover.md` section 6.3.

## What was built

- CLI `bin/config_audit.dart` with code in `lib/src/cli/config_audit/`: position-preserving JSONC reader (comments, trailing commas, duplicate keys kept), text/JSON output (schema 1.0.0 documented in `audit_finding.dart`), `--disable` and `config_audit: disabled_checks:` in `analysis_options_custom.yaml`, exit codes 0/1/2.
- Checks:
  1. `misplaced_dart_launch_setting` — four properties in `"type": "dart"` launch configurations; absent from the Dart-Code 3.148.0 launch schema (confirmed against the installed extension's `package.json`). Removal fix only when nothing is lost.
  2. `duplicate_json_keys` — every object of `settings.json` / `launch.json`; removal fix for the shadowed copy.
  3. `conflicting_extension_setting_namespaces` — `saropaLogCapture.*` next to `saropaCapture.*`; removal fix only for equal values.
  5. `redundant_exclude_glob` — entries provably covered by a broader `true` entry in `files.watcherExclude` / `files.exclude` / `search.exclude`.
  6. `arb_icu_and_encoding_health` — invalid UTF-8, invalid JSON, U+FFFD, plural/select without `other`, plural parts overridden by a later part, placeholders differing from the template.
- `cross_file unused-l10n`: ARB discovery shared (`discoverArbPaths`); a missing `arb-dir` no longer recurses forever.
- Extension `extension/src/configAudit/`: command, Actions sidebar row, editor-title button, Problems diagnostics with localized messages, quick fixes behind a fingerprint stale guard, debounced run-on-save, no overlapping runs; settings `saropaLints.configAudit.enabled` / `.runOnSave`.

## Checks dropped

- 4 `json_key_and_array_sort_consistency`: no single correct comparator exists (the spec itself lists conflicting orders and priority-ordered arrays); a rule would need a per-project policy before it could report anything without noise.
- 7 Pre-flight debug transport advisor: depends on runtime state (device mirroring, startup exceptions) that a static file audit cannot observe.

## Review (stage 3) findings and fixes

- Claim verified: gen-l10n processes plural parts in reverse (`flutter_tools/lib/src/localizations/gen_l10n.dart:1308`), keeps the first category it sees (`:1325`) and warns on each earlier duplicate (`:1342-1346`); `=0/=1/=2` fold to `zero/one/two` (`:244-254`). The later part wins; the message and warning severity are accurate. Missing `other` is a hard error (`message_parser.dart:616-644`).
- Claim verified: VS Code `glob.ts` `parseRegExp` (`*` / `?` never cross separators, no dotfile exception, `**` zero or more segments) run against the contacts findings: all 28 narrow globs are matched by their broad entry. `false` entries only disable a pattern (`parseExpressionPattern`), so the check's skip-on-overlap is conservative. Search walkers use `trimForExclusions`; coverage there relies on folder pruning (documented in `glob_cover.dart`).
- Fixed: ENOENT shell retry sent the unquoted project path through cmd.exe (space split, `&`/`|` injection); now shell-quoted or retry refused.
- Fixed: disabling the feature mid-run republished findings after the run finished.
- Fixed: member removal deleted a comment between key and value; now no fix (regression test added).
- Fixed: literal invisible BOM in `configAuditText.ts` replaced by `\uFEFF`.

## Verification status

- `dart test test/cli/config_audit test/cli/cross_file_unused_l10n_test.dart`: 51 passing.
- Extension: both typechecks pass; scoped mocha (`configAudit/**`, `views/overviewTreeFlat`) 51 passing; `npm run compile` passes (fresh `dist/extension.js`).
- `dart analyze` not run in review: free RAM 2.8 GB (< 4 GB).
- Contacts run (read-only): 552 findings (515 overridden `=1`/`one`, 4 U+FFFD, 28 redundant globs, 5 legacy namespaces).
- Extension UI **unverified** until an F5 screenshot: Actions sidebar row, editor-title button on settings/launch/ARB files, Problems panel messages, quick-fix lightbulb and the stale "re-run" action, toasts and status-bar messages, light and dark themes.
- Locale files not regenerated (publish-time gate); new `en.json` / `package.nls.json` keys are English-only in other locales.

## Finish Report (2026-12-03)

### Scope

The config audit consists of a read-only CLI (`dart run saropa_lints:config_audit`, code under `lib/src/cli/config_audit/`) covering five checks over `.vscode/settings.json`, `.vscode/launch.json` and ARB files, and an extension integration (`extension/src/configAudit/`) that runs it, shows findings in the Problems panel, offers safe quick fixes behind a stale guard, and re-runs on save. ARB discovery is shared with `cross_file unused-l10n`.

### Code-review findings resolved in this pass

1. `--path ../my_app` (the documented example) threw `ArgumentError`. The path is now made absolute and normalized (`resolveAuditPath`) before `sanitizePath`; a remaining rejection is a usage error (exit 2).
2. After a quick fix, the file's other diagnostics were republished at pre-edit ranges. They are now shifted by the applied edits (`shiftSpecsAfterEdits`); ones inside a replaced span are dropped and shifted findings lose their stale fixes. A manual run with unsaved audited files offers "Save and Run" first, because the CLI reads disk.
3. An unparsable `settings.json` / `launch.json` only reached `skippedFiles`; the toast said "no problems found" and the CLI exited 0. The CLI now exits 3 (no findings, files skipped) and prints the skipped count in its summary; the extension names skipped files in a warning (manual) or the status bar (save).
4. Save-triggered runs now spawn through `autoProjectToolSpawn` like scan-on-save; a skip shows its reason in the status bar and the Output channel.
5. Placeholders declared in the template's `@key.placeholders` metadata count as allowed; "missing" compares only against names the template text uses. Checked against flutter_tools `gen_l10n_types.dart` (`_placeholders`, `_inferPlaceholders`): declared and inferred names both become method parameters, and no translation is required to use any of them.
6. Member removal refuses a fix when the removed value (object or array) contains a comment; the scan skips string literals, so `"lib/**"` does not block a fix.
7. Fixes carry `dependsOn`; the launch.json removal of a movable property declares `.vscode/settings.json`. The extension fingerprints dependency files after each run and refuses the fix if one changed (open buffer text preferred over disk). Schema documented in `audit_finding.dart` and `doc/guides/cli.md`.
8. `arb-dir: ""` recursed forever (joined to the existing project folder); empty and missing values now fall back to `lib/l10n` and `l10n/`.
9. Unreadable files no longer abort a run: ARB and JSONC reads go through `readOrSkip` into `skippedFiles`; the recursive listing is a per-folder walk (`listArbFilesUnder`) that reports unlistable folders and follows each resolved folder once. Any other I/O error reaching the CLI exits 2. `cross_file unused-l10n` skips unreadable ARB files with a stderr note.
10. In multi-root workspaces, runs target the project of the clicked resource or active editor's workspace folder, falling back to `getProjectRoot()`; save runs target the saved file's project.

Also corrected: `configAuditText.ts` held a literal invisible BOM although the earlier review recorded it as escaped; it is now `\uFEFF`.

### Verification

- `dart test test/cli/config_audit test/cli/cross_file_unused_l10n_test.dart`: 59 passing (51 before this pass), including regression tests for findings 1, 3, 5, 6, 7, 8 and 9.
- `dart analyze --fatal-infos` on the 29 touched/feature Dart files: no issues (free RAM 10.1 GB at the time).
- Extension: `tsc --noEmit -p .` and `tsc -p tsconfig.test.json` clean; scoped mocha (config audit, sidebar, command catalog, manifest NLS, overview tree, project-tool spawn) 130 passing, config audit alone 24 passing; `npm run compile` produced a fresh bundle.
- Regression tests exist for the pure parts of findings 2 and 7 (`shiftSpecsAfterEdits`, `firstChangedDependency`, `dependsOn` parsing). Findings 4 and 10 and the save-before-run prompt live in VS Code-bound modules and have no unit test; the spawn guard itself is covered by `projectToolSpawn.test.ts`.
- `localeParity.test.ts` fails on missing keys in every translated catalog because locales were not regenerated.
- Contacts smoke (read-only, `--path D:\src\contacts` and `--path ../contacts`): exit 1, 552 findings in 26 files (515 overridden plural parts, 4 U+FFFD, 28 redundant globs, 5 legacy namespaces), 0 skipped, 33 fixable, 0 fixes with `dependsOn`; unchanged from the earlier run.

### Not verified

- Extension UI is **unverified**: no Extension Development Host session and no F5 screenshot. Surfaces needing eyes in light and dark themes: Actions sidebar row, editor-title button, Problems messages, quick-fix lightbulb, stale and dependency-stale warnings, "Save and Run" prompt, skipped-files warning, save-run status-bar messages (including the guard skip), and diagnostics moving after a fix.
- Locales not regenerated; all new `en.json` and `package.nls.json` keys are English-only elsewhere.
- Multi-root targeting and the FVM-pinned save-run skip were not exercised in a real workspace.

## Hardening pass (four weak spots)

### Changes

1. **`relax-syntax` honored; `use-escaping` re-checked.** Checked against flutter_tools `message_parser.dart` (`Parser.lexIntoTokens`) and `gen_l10n_types.dart` (`Message`): with `relax-syntax`, gen-l10n passes the template's declared `@key.placeholders` names (for every locale) and reads a `{` as text unless whitespace then a declared name follows, and a `}` as text while its lexer `depth` is 0. `depth` rises on every text-mode brace and on argument-mode `{`, and falls only on argument-mode `}`, so it stays above 0 after a plural. `icu_parser.dart` now reproduces that count and the look-ahead (`[a-zA-Z0-9|_]+`). `L10nOptions` reads `relax-syntax`; translations whose template declared names are unknown are skipped under relaxed syntax. `use-escaping` was already applied; one divergence was fixed: an unmatched quote was read as quoting the rest of the message (hiding placeholders, a false "missing" finding), and gen-l10n rejects it ("Unmatched single quotes"), so the message is now skipped. Not modeled (messages skipped, never reported): a top-level `}` that gen-l10n uses to end the message while silently dropping the rest. Result types and the cursor primitives moved to the new `icu_model.dart` to keep the parser under 200 lines.
2. **Testable save/targeting decisions.** New vscode-free `extension/src/configAudit/configAuditDecisions.ts`: `chooseAuditRoot` (multi-root), `rootForSave` (save-hook gates), `isUnattended` and `planUnattendedSpawn` (the `autoProjectToolSpawn` skip, shell quoting, unsafe-path skip). The controller and runner now only gather VS Code facts and call these.
3. **"Save and Run" cannot start a second run.** `OwnSaves` holds a one-shot token per document Save and Run saves, added before `save()` and consumed by that document's own `onDidSaveTextDocument` event first in `rootForSave`, so the event is ignored whether it arrives before `save()` resolves, during the manual run, or after it. Tokens of saves that returned false are dropped; all are cleared when the feature is turned off.
4. **Dependency fingerprint from the CLI.** Schema 1.1.0 adds `fileFingerprints`: each parsed `.vscode` file -> `utf16-fnv1a32:<length>:<hex>` (FNV-1a 32-bit over UTF-16 code units of the BOM-stripped text, `textFingerprint` in `source_text.dart`, `cliTextFingerprint` in `configAuditText.ts`; no new dependency). The store no longer reads dependency files after the run; `firstChangedDependency` compares current text with the CLI value, and a payload without the field leaves dependent fixes refused. The same value also gates a file's own fixes: a disk text that differs from the CLI's marks positions as not matching.

### Self-review findings

- The first relaxed-syntax draft treated a top-level `}` as a gen-l10n syntax error; the grammar's empty `message` rule instead ends the message and drops the remaining tokens. The comment and test were corrected; behavior (skip) is unchanged.
- `ownValue` guards `fileFingerprints` lookups against inherited `Object.prototype` members.
- The first Save-and-Run test awaited the manual run, which would hang instead of fail if a follow-up run were queued; it now advances with `setImmediate` ticks.

### Verification

- `dart test test/cli/config_audit test/cli/cross_file_unused_l10n_test.dart`: 66 passing (59 before this pass).
- `dart analyze --fatal-infos` on the 10 changed Dart files: no issues (free RAM 5.8 GB).
- Extension: both typechecks clean; `npm run compile` produced a fresh bundle; scoped mocha (config audit, sidebar, command catalog, manifest NLS, overview tree) 134 passing, 3 failing, none in config audit.
- Shared fingerprint vectors asserted on both sides; on the contacts `.vscode` files the Dart CLI and the compiled TypeScript function produced identical values.
- Contacts smoke (read-only, `--path D:\src\contacts`): exit 1, schema 1.1.0, 552 findings in 26 files, 0 skipped, 33 fixable, 0 fixes with `dependsOn`, 2 `fileFingerprints`; finding counts unchanged (contacts sets neither `use-escaping` nor `relax-syntax`).

### Not verified

- No real project with `relax-syntax: true` or `use-escaping: true` was audited; the behavior rests on reading flutter_tools source and on unit tests.
- Extension behavior remains unverified in an Extension Development Host; the Save-and-Run ordering test drives the real scheduler and save hook with simulated event timings, not VS Code's.
- Debounced saves in two workspace folders within 1.5 s still collapse into one run of the last folder (the store holds one root's results).

## Review pass 4 (ten findings)

### Design change: run scheduling

The shared "target root", the follow-up flag, refusal of manual requests while a run was active, and the `OwnSaves` token set are gone. `configAuditScheduler.ts` now holds two sets of roots and one timer: `debounced` (saves waiting for the quiet period) and `pending` (roots waiting to run, manual outranking save). Every request carries its root; nothing is refused; a root waiting twice runs once; `requestManual(root)` drops that root's debounced save, which is how "Save and Run" still costs one run without tokens. `cancelAll()` clears both sets. Assumption: VS Code delivers `onDidSaveTextDocument` before `save()` resolves (same RPC channel); if not, the cost is one extra save-triggered run, never a missed one.

### Findings

1. Save and Run during an active audit queues a manual follow-up for its root (`queued` status note).
2. The dirty list is read again after the prompt (`configAuditSaveFlow.ts`, pure); rejected or thrown saves count as failed and show `saveFailed`; no tokens exist to leak.
3. A partial save failure still runs and shows `savePartial` with counts.
4. `applyConfigAuditFix` refuses unless `currentFinding` finds the requested finding (by value: check, file, offset, length, message key, edits, dependsOn) in the latest entry, and then uses the store's copy.
5. ARB files are compared only with the template in their own directory. Checked against the local Flutter SDK: `templateArbFileFromFileName` uses `inputDirectory.childFile(name)` (`gen_l10n.dart:810-811`) and `AppResourceBundleCollection` lists the directory non-recursively (`gen_l10n_types.dart:756`).
6. Multi-root: covered by the scheduler redesign (root per request, pending set, no refusal path).
7. `isConfigAuditTarget` rejects absolute relative paths (`D:\...`, `d:/...`, UNC, `/...`).
8. Disabling clears queued and debounced runs (`cancelAll`).
9. The `BOM` constant was again a literal U+FEFF (EF BB BF on disk), as was the test input and the line in this record above. Replaced by a script building the escape from code points; byte check over all feature files: 0 occurrences of EF BB BF.
10. Split: controller -> `configAuditController.ts` + `configAuditManualRun.ts` (+ pure `configAuditSaveFlow.ts`); `arb_health_test.dart` -> + `icu_parser_test.dart`, `arb_files_test.dart`; `vscode_checks_test.dart` -> + `member_removal_test.dart`; `config_audit_runner_test.dart` -> + `config_audit_cli_test.dart` (shared fixture `kSampleProject` and `writeProjectFiles` in `audit_test_support.dart`). Every feature file is at or under 200 lines.

### Verification

- `dart test test/cli/config_audit test/cli/cross_file_unused_l10n_test.dart`: 67 passing.
- `dart analyze --fatal-infos` on the 9 changed Dart files: no issues (free RAM 4.9 GB).
- Extension: both typechecks clean; config audit mocha 47 passing (new suites `configAuditScheduler.test.ts`, `configAuditSaveFlow.test.ts`); `npm run compile` stopped in its type-check step on files outside this feature, so the bundle was built with `node esbuild.js` (fresh `dist/extension.js`, contains the new `queued` key).
- Contacts smoke (read-only): exit 1, 26 files, 0 skipped, 552 findings (519 ARB, 28 redundant globs, 5 namespaces), 33 fixable; unchanged (contacts has one ARB folder).

### Not verified

- Extension UI unverified (no F5 screenshot): queued note, save-failed and save-partial errors, stale-action refusal.
- Save-event ordering relative to `save()` resolving is assumed, not observed.
- A second manual click on the same root during its own run now queues one extra run instead of being refused.
- The store still holds one root's results; a queued run of another root replaces them.
- New `en.json` keys (`queued`, `savePartial`) and the changed `saveFailed` text are English-only until locale regeneration.

## Multi-folder results

### Design

The store held one root's results, so a run of a second workspace folder replaced the first folder's squiggles. Results are now kept per project root in `configAuditRootIndex.ts` (pure); `configAuditStore.ts` only renders what the index answers into the one diagnostic collection.

- A run replaces only its own root's entries. Each mutation returns the files whose shown findings may change (every file any root reported under that root, plus the new run's files), and only those are re-rendered.
- Nested roots: an outer project's ARB discovery also finds a nested project's files. A file shows the findings of the deepest root with results that contains it, never both; a nested root that found the file clean hides the outer copy. Removing the nested root re-renders those files from the outer root.
- Per-file entries carry their root (`configAuditSnapshot.ts`, pure, holding the disk snapshot formerly in the store). Fix application resolves `dependsOn` paths and CLI fingerprints against the entry's root; `currentFinding` compares the root-relative `file`, so a lightbulb built from another root's copy of the file is refused as stale.
- `removeFinding` takes the entry captured before the edit and changes nothing when a newer run of that root replaced it during `applyEdit` (identity check in `updateEntry`).
- Run-on-save re-runs the deepest root with results that contains the saved file, and only when the file is an audit target for it (`rootForSave`); a root never audited this session is not re-run because another root was.
- Workspace folder removal: a root is dropped when the folder that owned it (deepest containing folder before the change) is gone (`shouldDropRoot`, `configAuditPaths.ts`). Its results and its queued or debounced runs (`ConfigAuditScheduler.cancelWhere`) go; roots of folders still open, nested or outer, stay. A run whose owning folder changed between start and finish is discarded with a status-bar note instead of published.
- Disabling the feature clears every root and resets the code-action freshness cache.
- Manual command target: the clicked or active file's folder project when it has one; otherwise the only project in the workspace; with several projects, a quick pick of folders (dismissal leaves a status-bar note); none, the existing error. The first-folder fallback was removed. Re-run actions from stale lightbulbs and refused fixes pass the document URI, so they re-audit that file's project.
- Outcome toasts, status-bar texts and the Output header are prefixed with the folder name (`configAudit.notify.inFolder`, a `{folder}: {message}` template) when more than one workspace folder is open.
- Workspace adapter split into `configAuditWorkspace.ts`. New `en.json` keys: `configAudit.notify.inFolder`, `configAudit.notify.notRunNoFolder`, `configAudit.notify.discardedRemoved`, `configAudit.pick.placeholder`.

### Self-review findings (fixed)

1. An applied fix awaiting `applyEdit` could remove its finding from, and shift by its edits, a newer run's entries for the file; guarded by entry identity.
2. Stale-lightbulb re-run and the refused-fix "Run Config Audit" button ran the command without a target, which in a multi-root workspace could audit another folder or prompt; both now pass the document URI.
3. Freshness cache was not reset when the feature was disabled or folders were removed; it is now.
4. `publishIfCurrent` took four parameters; folded into a `RunOrigin` object.

### Verification

- Extension: both typechecks clean. Config audit mocha 65 passing (new `configAuditRootIndex.test.ts`; added cases in decisions and scheduler suites). Sidebar, command catalog and manifest suites run alongside: 159 passing, 3 failing on commands and manifest strings outside this feature.
- `node esbuild.js` and `npm run compile` both built a fresh `dist/extension.js`.
- No Dart changes.

### Not verified

- No Extension Development Host run: folder pick, folder-name prefixes, discard note and per-folder squiggles are unseen in both themes.
- VS Code's `getWorkspaceFolder` returning the innermost of nested folders is assumed.
- Whether VS Code fires removal plus addition (rather than nothing) for a folder rename in a `.code-workspace` file is not observed; a same-path removal and addition keeps results.
- With nested roots, a save inside the nested root re-runs only it; the outer root's hidden entries for that file go stale and would show stale positions if the nested root were later removed (fixes stay guarded by fingerprints).
- A root that resolves to different spellings of one path is keyed once in the store but could queue twice in the scheduler.
- The four new `en.json` keys are English-only until locale regeneration; locale parity tests report them missing.

## Multi-folder review fixes

### Design change

The per-case ownership rules were replaced by three pure rules in `configAuditPaths.ts`, each used everywhere its question arises:

- `isRootOpen(root, folders)`: a root belongs to the workspace while any open folder contains it. It decides whether a finished run is published, whether a root's results and waiting runs survive a folder removal, and whether a manual run is requested after its prompts. The before/after owning-folder comparison (`shouldDropRoot`, `owningFolderKey`) was removed. Because a folder containing a root contains every root nested in it, a nested root is never dropped while a root containing it is kept.
- `projectOf(file, folders, isProject)`: the nearest directory at or above the file that has `pubspec.yaml` (or owns the results shown now), searched only inside open folders. It replaces the `getWorkspaceFolder` + `findProjectRootIn` lookup for manual runs, so the chosen project always contains the file.
- `deepestContaining` still decides which root's findings a file shows (unchanged).

`ConfigAuditRootIndex.remove` drops a root together with every root containing it and returns both the files to re-render and the roots dropped; the controller re-runs any dropped root still open (unreachable under `isRootOpen`, kept as the guarantee if the drop rule changes). `runDisposition(enabled, rootOpen)` in `configAuditDecisions.ts` decides "show", "disabled" or "removed" for a finished run and for a manual run about to be requested.

### Review findings (fixed)

1. A nested folder added mid-run changed the root's deepest owning folder, and the run was discarded as if its folder had left. Discard now requires that no open folder contains the root.
2. A manual run on a file used the project of the file's workspace folder, which could be a project one level down that does not contain the file. The run now goes to the project containing the file; an audited file type (`.vscode/settings.json`, `.vscode/launch.json`, `.arb`) in no project gets a folder pick whose placeholder says the file is in no project (`configAudit.pick.outsideProject`).
3. Removing a nested root re-rendered the outer root's hidden entries for its files, which could be stale (saves there re-ran only the nested root). Containing roots are removed with it; with `isRootOpen` that case only arises when they are removed anyway.
4. A run finishing after the feature was turned off published nothing but still showed its findings toast. It now shows `configAudit.notify.discardedDisabled`.
5. A file in a nested workspace folder without `pubspec.yaml` fell back to the only project or a pick. `projectOf` walks up through the containing folders, deepest to outermost, and also accepts a root with current results.
6. Removing a nested folder dropped a root an outer open folder still contained. Roots stay while any open folder contains them.
7. A queued manual run dropped by a folder removal vanished silently, and a manual run was requested even when its folder left during the pick or save prompt. `ConfigAuditScheduler.cancelWhere` / `cancelAll` return the roots of dropped manual runs and the controller notes each (`configAudit.notify.notRunRemoved`, `configAudit.notify.notRunDisabled`); `runManual` re-checks `runDisposition` before `requestManual`.
8. A run that threw ended the drain loop, stranding queued roots, and the save path's un-awaited drain rejected unhandled. Each run is now caught; `onError` reports it (Output with stack, error toast `configAudit.error.runError`) and the queue continues. A reporter that throws is contained too.
9. A project inside its folder was labeled by its directory name, so `ClientA/app` and `ClientB/app` both read "app". Labels are now the folder name plus the path below it; a root outside every open folder, or under a folder whose display name another open folder shares, is labeled by its full path.

### Self-review findings (fixed)

1. The scheduler keyed waiting runs by the raw root string, so two spellings of one folder could queue and run twice; it now keys by `pathKey`, as the store does.
2. Turning the feature off dropped waiting manual runs without a note; it now shows `configAudit.notify.notRunDisabled`.
3. Turning the feature off while the save prompt was open still requested the run; `runManual` now re-checks the setting with the folder.
4. Discard and dropped-run notes for a root that has left the workspace now name it by full path (its folder label no longer exists).

### Verification

- Both typechecks: no errors in config audit files. Config audit mocha 80 passing (new `configAuditPaths.test.ts`, shared `configAuditSchedulerHarness.ts`; added cases in decisions, root index and scheduler suites). Sidebar, command catalog and manifest suites: no failures attributable to this feature.
- `node esbuild.js` did not complete, so no fresh `dist/extension.js` exists for this change.

### Not verified

- No Extension Development Host run: the outside-project pick placeholder, the new status-bar notes and the error toast are unseen in both themes.
- `projectOf` calls `fs.existsSync` once per ancestor directory on each manual run; not measured on network drives.
- Folder-removal re-run of containing roots (`requeue`) is unreachable under the current drop rule and untested end to end.
- Behavior when VS Code reports a removed folder whose path differs only in case from a root is covered only by `pathKey` unit behavior.
- Five new `en.json` keys (`discardedDisabled`, `notRunDisabled`, `notRunRemoved`, `error.runError`, `pick.outsideProject`) are English-only until locale regeneration.

## Re-check all folders

A "Re-check all folders" action runs the config audit for every Dart project of the workspace. It adds no second run path: each project is a `batch` request to the existing `ConfigAuditScheduler`, so a batch never overlaps another run and waits behind a busy one.

- Command `saropaLints.runConfigAuditAllFolders` (palette title `%command.runConfigAuditAllFolders.title%`: "Saropa Lints: Re-check Config Files in All Folders"), command catalog entry "Re-check Config Files in All Folders", and an Actions sidebar row "Re-check all folders" ("Config files in {count} projects") directly under "Check config files", shown only when the workspace holds two or more projects. With one project the command still works and checks that project.
- Projects are found by `discoverBatchRoots` (`configAuditBatchCore.ts`) with the same `findProjectRootIn` one-level rule and `uniqueRoots` dedupe as the folder pick. A nested folder inside a project found is not reported; a folder with no project is listed in Output. No project at all shows `configAudit.error.noWorkspace`.
- One save prompt covers the unsaved audited files of every project (`saveBeforeRun`, deduped documents). The `enabled` setting is checked before the prompt and again after it; a folder that left during the prompt is reported as not checked and never requested.
- Progress is one cancellable notification, "{done} of {total} projects checked". Cancel drops the batch's own requests still waiting (`cancelWhere` now receives the trigger) and lets the running project finish; requests from clicks or saves stay queued.
- `BatchWaiters` settles one promise per project from the next clicked run of that root (a "Check Config Files" click that replaced the batch request answers it; a save run does not), from `onError` (failed, no per-project toast), from turning the feature off (`cancelAll` + settle all as turned off) and from folder removal (settle roots no open folder contains).
- The end is one toast: checked count, total findings, each project's count, then failed and not-checked projects, with "Show Problems" (when there are findings) and "Show Output". Output gets one line per project and per folder without a project. A `batch` run writes its per-check counts to Output but shows no toast of its own.
- Scheduler changes: `requestManual(root, trigger)` accepts `batch`, never downgrades a waiting manual request, and shows the "queued" note only for manual requests; dropped batch requests are not returned as dropped manual runs. `runWithProgress` moved from the controller to `configAuditRunner.ts` to keep the controller under 200 lines; `showRunError` was split into `logRunError` and `showRunError(message, folder)`.

### Self-review (scenarios)

| Scenario | Behavior |
|---|---|
| Busy scheduler | Batch requests queue behind the active run, no "queued" note per project; progress shows 0 of M until the first project ends. |
| Cancel | Waiting batch requests dropped and reported "canceled"; the running project finishes and is counted. |
| Feature turned off | Waiting runs dropped; every waiting project reported "config audit turned off"; the active run's result is discarded with the existing note. |
| Folder removed | Waiting runs of roots no open folder contains dropped and reported "folder left the workspace", labeled by full path. |
| Manual run during batch | A click on a waiting project takes its place (own toast) and answers the batch; a click on a project already checked runs again normally. |
| Saves during batch | Save runs never answer the batch and never downgrade a waiting batch request. |
| Run that throws | Stack to Output, project reported as failed, the rest continue. |
| Zero projects | "No Dart/Flutter workspace found" error, nothing queued. |

Findings fixed during review: project discovery looked up each folder twice (disk access on every sidebar rebuild); it now looks up once. Known limits, not changed: two batches running at once share queue entries, so cancelling one reports the shared waiting projects as canceled in both.

### Verification

- Both typechecks clean. Config audit mocha 95 passing (new `configAuditBatchCore.test.ts`, `configAuditSchedulerBatch.test.ts`); sidebar suite 31 passing (new row test); command catalog 28 passing with 1 failure on `saropaLints.bulkFix.*` (outside this feature); manifest suite 2 failures: `package.nls.zh-tw.json` is out of sync with the English manifest, which now includes the new command title (needs `generate_locales.py --sync-english`, not run).
- `node esbuild.js` produced a fresh `dist/extension.js`.

### Not verified

- No Extension Development Host run: the sidebar row, progress notification, cancel behavior of the notification and the summary toast are unseen in both themes and at narrow width.
- Whether VS Code keeps the cancelled progress notification visible until the running project ends.
- Toast length with many projects (capped at 8 names; Output has all).
- Cost of `findProjectRootIn` per folder on every Actions sidebar rebuild, on network drives.
- New `en.json` keys (`configAudit.batch.*`, `configAudit.sidebar.allFolders*`) are English-only until locale regeneration.
## Re-check all folders: review fixes

### Findings fixed

1. **Absorbed save lost on cancel.** A batch request replaced a debounced or queued save run of the same root; cancelling the batch dropped both. The scheduler now marks such a request (`absorbedSave`, internal `PendingRun`), and `cancelWhere` queues the save again unless the same predicate also drops saves of that root (so turning the feature off and folder removal still drop it).
2. **First-folder gating.** The command's `enablement` was `saropaLints.isDartProject`, which `getProjectRoot()` computes from the first folder. A new context key `saropaLints.configAudit.hasProject` (`HAS_PROJECT_CONTEXT`) is set by `updateProjectsContext()` from every open folder at registration and on every folder change. The command uses it, and a `view/title` button on the `saropaLints.banner` view (shown when `!saropaLints.isDartProject`) gives a visible entry point; the Actions view and other features keep their gating.
3. **Hung batch run could not be stopped.** The scheduler passes each run an `AbortSignal` and exposes `stopActive(match)`. Batch cancel stops the active run when it is one of that batch's `batch` requests; `runWithProgress` links the signal to the cancellation token handed to the existing spawn helpers, which kill the process tree as for a cancelled manual run. A save absorbed by the stopped run is queued again. `runConfigAuditCli` returns `cancelled` without spawning when the token is already cancelled. No timeout was added.
4. **Nested projects counted twice.** Checked settlements carry each finding's absolute file path; `ownFindingsOnly` recounts each project after the batch ends, keeping only files whose deepest containing root (among roots with results and checked roots) is that project, the rule the Problems panel uses.
5. **Concurrent batches.** `BatchWaiters.begin()` / `end()` allow one batch at a time; a second request shows `configAudit.batch.alreadyRunning` and does nothing.

Also: `package.nls.zh-tw.json` received the English `command.runConfigAuditAllFolders.title` (plain copy). The `configAudit.batch.cancelling` text now says the running project is stopped. Scheduler types moved to `configAuditSchedulerTypes.ts` (re-exported) to keep the scheduler under 200 lines.

### Self-review

- The give-back appends the save run at the end of the queue rather than its old position; acceptable because the save run is a background refresh.
- A "Check Config Files" click that took a batch request's place is not stopped by batch cancel (it has its own cancel button); the batch waits for it as before.
- The stop signal's cancellation subscription on the progress token is not disposed separately; it ends with the progress token.

### Verification

- Both typechecks clean.
- Config audit mocha: 102 passing (regression tests: absorbed save given back on batch cancel and dropped on `cancelAll`; `stopActive` matching, abort and give-back; `ownFindingsOnly` nested counts with and without earlier results; one-batch gate; manifest enablement and banner button).
- Sidebar, command catalog and manifest suites: 63 passing, 3 failing, none from this feature (bulk-fix commands missing from the catalog; bulk-fix and doc-placement strings in `package.nls.zh-tw.json`).
- `node esbuild.js` produced a fresh `dist/extension.js`.

### Not verified

- No Extension Development Host run: banner title button, refusal note, cancel stopping a running project, summary counts with nested projects.
- That VS Code activates and fires `onDidChangeWorkspaceFolders` for a workspace whose first folder holds no project (activation relies on `workspaceContains:*/pubspec.yaml`).
- Stopping a real hung `dart run` was not observed; it relies on the shared spawn helper's token handling (`killProcessTree`, `taskkill /T /F` on Windows), which batch runs reach through `runProjectToolAsync`.
- The context key is not refreshed when a `pubspec.yaml` is created or deleted without a folder change.
- New and changed `en.json` keys are English-only until locale regeneration.
