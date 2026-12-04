# Changelog

```text
                                    ....
                             -+shdmNMMMMNmdhs+-
                          -odMMMNyo/-..``.++:+o+/-
                       /dMMMMMM/               `````
                      dMMMMMMMMNdhhhdddmmmNmmddhs+-
                      /MMMMMMMMMMMMMMMMMMMMMMMMMMMMMNh/
                    . :sdmNNNNMMMMMNNNMMMMMMMMMMMMMMMMm+
                    o     ..~~~::~+==+~:/+sdNMMMMMMMMMMMo
                    m                        .+NMMMMMMMMMN
                    m+                         :MMMMMMMMMm
                    /N:                        :MMMMMMMMM/
                     oNs.                    +NMMMMMMMMo
                      :dNy/.              ./smMMMMMMMMm:
                       /dMNmhyso+++oosydNNMMMMMMMMMd/
                          .odMMMMMMMMMMMMMMMMMMMMdo-
                             -+shdNNMMMMNNdhs+-
                                     ``

Made by Saropa. All rights reserved.

Learn more at https://saropa.com, or mailto://dev.tools@saropa.com
```

2350+ custom lint rules with 250+ quick fixes for Flutter and Dart — static analysis for security, accessibility, performance, and library-specific patterns. Includes a VS Code extension with Package Vibrancy scoring.

**Package** — [pub.dev/packages/saropa_lints](https://pub.dev/packages/saropa_lints)

**Releases** — [github.com/saropa/saropa_lints/releases](https://github.com/saropa/saropa_lints/releases)

**VS Code Marketplace** — [marketplace.visualstudio.com/items?itemName=saropa.saropa-lints](https://marketplace.visualstudio.com/items?itemName=saropa.saropa-lints)

**Open VSX Registry** — [open-vsx.org/extension/saropa/saropa-lints](https://open-vsx.org/extension/saropa/saropa-lints)

<!-- MAINTENANCE NOTES -- IMPORTANT --

   Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning: [SemVer](https://semver.org/spec/v2.0.0.html). Omit dates from headers, because [pub.dev](https://pub.dev/packages/saropa_lints/changelog) displays them.

   **Overview** — Every release (and [Unreleased]) opens with a 2–4 sentence user-facing summary that doesn't restate the bullets. Banned: file paths, line numbers, regex snippets, internal flag names, project-specific counts or percentages, and AST or visitor terminology. End with `[log](https://saropa.com/developers/saropa-lints/changelog/<major>.x/#vX-Y-Z)` (no preceding line break), substituting the major version and, in the anchor, the version with every non-alphanumeric run as `-` (`+` as `-build-`).

   **Bullet density (HARD RULE)** — Applies to every bullet under `### Added`, `### Changed`, `### Fixed`, `### Removed`, and their `(Extension)` variants. Write one sentence per bullet, in the order *what changed → why the user cares → what the user must do* ("No action required" when true). A second sentence is allowed only when a required user action doesn't fit in the first. Never write three; split the bullet, or move the detail to the commit message, PR, bug report, or code comment and link out. Concision edits may touch historical sections.

   **Banned inside bullets** (move to commit message, PR, or code comment):
   - **PR archaeology** — prior attempts, rename history, "after X didn't hold". Describe the landed state only.
   - **File-by-file inventories** — that is the git diff.
   - **Test counts** — that is CI output.
   - **Code-internal names** — AST classes, regex flags, function signatures, field or type names, private identifiers.
   - **Bug-report, fixture, or test paths** — commit message footer only.
   - **Decision-making narrative** — one clause of reasoning is fine, not a paragraph.

   **Internal bullets** — Same bans apply (no test counts, no file inventories). The what→why→must-do template is optional for infra-only entries.

   **Internal section** — Changes with no end-user impact (publish/CI tooling, internal refactors, test harness, plan housekeeping, developer scripts) go under `### Internal` at the bottom of the version section, never in `### Added` / `### Changed` / `### Fixed`. NEVER use `<details><summary>Maintenance</summary>`. Test: if a pub.dev or Marketplace user would notice, it's top-level; otherwise Internal.

   **Unreleased convention** — While work is in progress, the top section MUST be headed `## [X.Y.Z] — Unreleased`. Put all new entries in this ONE section: never create a second unreleased section or bump the version. The publish script strips ` — Unreleased` (and typo variants like ` - Unreleased`) via `_strip_unreleased_suffix()`. `pubspec.yaml` and `package.json` stay at the LAST PUBLISHED version until the publish script updates them. After publishing, manually add a new `## [X.Y.Z] — Unreleased` section for the next cycle. A section is published only when its git tag `vX.Y.Z` exists (`git tag -l vX.Y.Z`). If the top section has no tag, it is the unreleased section even when the ` — Unreleased` suffix is missing, so add entries there.

   **Tagged changelog** — Published versions use git tag `vx.y.z`, and each section ends its summary with `[log](url)` pointing to that release on the saropa.com changelog pages. Compare against [current `main`](https://github.com/saropa/saropa_lints/blob/main/CHANGELOG.md).

   **Published version** — `"version": "x.y.z"` in [package.json](./package.json).

   **CI** — [actions](https://github.com/saropa/saropa_lints/actions). **Score** — [pub.dev score](https://pub.dev/packages/saropa_lints/score).

-->

---

## [17.15.1] — Unreleased

Many rules that reported correct code are fixed, across accessibility, widgets, null and collection safety, async and error handling, state management, security and testing. Nine rules that never reported now do, so expect new findings. Findings on ignore comments now point at the right line, and trailing ignore comments are honored in more places. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-15-1)

### Fixed

- `avoid_gesture_only_interactions`, `require_button_semantics`, `require_focus_indicator`, `require_hover_states` and `prefer_cursor_for_buttons` no longer report a detector whose only callbacks are empty tap absorbers.
- `avoid_gesture_only_interactions` and `require_button_semantics` recognize a `Semantics` wrapper applied to a detector held in a local variable.
- `avoid_motion_without_reduce` no longer reports an animation that follows an early return for reduced motion or zero duration.
- `prefer_scalable_text` no longer reports disabled scaling when the font size was already computed with `TextScaler.scale` in the same function.
- `require_ios_accessibility_large_text` accepts an explicit `TextScaler.noScaling` on a `TextPainter`.
- `avoid_manual_date_formatting` no longer reports an ISO-8601 substring used as a key or bucket, judged by the variable or function name.
- `require_rtl_layout_support` no longer reports `EdgeInsets.fromLTRB` with equal left and right values.
- `document_analyzer_ignore_rationale` and `duplicate_ignore_comment` no longer report one line too low or fail on a comment on a file's last line.
- A trailing `// ignore:` comment is now honored when the flagged code sits early on a long line.
- `avoid_future_in_build` skips same-file methods that return a cached `Future`.
- `avoid_assert_in_production` skips an assert comparing a constant with the length of a list built from a list literal in the same file.
- `require_json_decode_try_catch` skips a private or local decoder when every caller chain handles the error.
- `prefer_api_pagination` skips methods whose only `.get()` calls are local Drift queries.
- `require_firebase_error_handling` credits a try-catch reached through a chain of private helpers.
- `always_remove_listener` accepts listeners added through a cascade or local alias and removed through the field.
- `avoid_misnamed_padding` skips padding inside a tappable widget.
- `avoid_opacity_misuse` skips opacity computed from builder data, ternaries in animation builders, and invisible space-reserving placeholders.
- `prefer_layout_builder_for_constraints` skips a screen dimension passed by name to a calculation returning an integer, boolean or enum.
- `avoid_mediaquery_in_build` skips `MediaQuery.of(context)` passed to a `MediaQueryData` parameter.
- `prefer_const_literals_to_create_immutables_widget_scoped` no longer asks for `const` on a list with a null-aware element over a non-const value.
- `require_long_press_callback` no longer treats toast or snackbar widgets, or text containing "Card" or "Item", as list items.
- `avoid_shrink_wrap_expensive` skips a literal children list of up to five fixed entries.
- Overlay-aware list rules such as `require_refresh_indicator_on_lists` recognize project dialog and sheet wrappers such as `showDialogCommon`.
- `avoid_ignoring_return_values` skips a discarded `removeObserver` result.
- `avoid_string_substring` skips literal slices of `toIso8601String()` or of strings filtered by a sufficient `.where` length check.
- `move_variable_closer_to_its_usage` no longer asks to move a state read past `setState`.
- `prefer_late_final` reports only fields assigned once by initializer, constructor or `initState`, so its quick fix no longer causes `LateInitializationError`.
- `avoid_unsafe_collection_methods` recognizes a preceding add, null-or-empty ternaries and fixed literals.
- `avoid_unsafe_collection_methods` no longer treats an `isNotEmpty` early return as proof of non-emptiness, so new warnings can appear.
- `avoid_unsafe_reduce` skips `reduce` on a mapped non-empty literal.
- `avoid_null_assertion` recognizes early-exit guards, `?? true`/`?? false` checks, compound conditions, preceding `.where` null filters, fresh non-null assignments and SDK `lerp` with non-null inputs.
- `no_equal_arguments` skips `Alignment(d, d)` and `AlignmentDirectional(d, d)`.
- `avoid_case_sensitive_path_comparison` skips widget change detection, last-value caches, same-list identity, comparisons with `"/"`, and URL path matching.
- `avoid_screenshot_sensitive` reports account, profile and settings screens only when they also reference sensitive content.
- `require_android_12_splash` skips splash widgets when `values-v31` styles configure the splash screen.
- `require_app_lifecycle_handling` accepts cancellation in a `StreamController` `onCancel`.
- `require_did_update_widget_check` accepts comparing new widget values with cached `State` fields.
- `require_notify_listeners` skips dispose, timer and ticker handling, value-returning lazy loads, private state that listeners cannot read, and methods that notify through a helper.
- `prefer_static_method` skips methods using `Enum.name` or an extension member on the current object.
- `avoid_clip_path_in_animated_builder` skips reveal transitions whose animated clip is removed on completion.
- `avoid_skipped_tests` no longer reports a skip whose value a host check such as `Platform.isWindows` decides, written inline, held in a `final` or `const` (including values such as `Platform.operatingSystem` or a `String.fromEnvironment` compared later), or returned by a helper in the same file, guard clauses included, because the test still runs on other hosts. A skip that only mentions the host, such as a reason string naming the OS or `true || Platform.isWindows`, is still reported.
- `require_test_description_convention` accepts short descriptions built on verbs such as "adds", "removes", "rewrites" or "unwraps", which already state the expected behavior. A description that is only one such word, such as "adds", is still reported.
- `use_closest_build_context` now reports builder callbacks using an outer `BuildContext`, outside dialog and route builders (previously never reported), with a quick fix.
- `require_context_in_build_descendants` now reports `of()`/`maybeOf()` lookups with a context above the looked-up widget.
- `prefer_class_destructuring` now reports three or more final fields of the same object read unconditionally in one block.
- `prefer_firebase_transaction_for_counters` now reports Firestore counter read-modify-write written directly to a `DocumentReference`, with a quick fix for `update` when the value is read from that document.
- `prefer_correct_topics` now reports FCM topic literals `firebase_messaging` rejects, with a quick fix removing `/topics/`.
- `require_firebase_email_enumeration_protection` now reports different user-facing messages for `user-not-found` and `wrong-password`.
- `require_config_validation` now reports `String`/`int.fromEnvironment` values with no `defaultValue` never checked in the file.
- `prefer_connectivity_debounce` now reports direct `onConnectivityChanged` listeners that update state without debouncing.
- `prefer_find_child_index_callback` now reports lazy lists with data-keyed items and no index lookup callback, and drops the unrelated `itemExtent` quick fix.

### Internal

- Language server tests share their session startup through `setUp`.

---

## [17.15.0]

Two rules that reported correct code are fixed, and left/right alignment findings now come with a quick fix. The language server also offers ignore actions and returns quick fixes reliably on Windows. A new config audit checks VS Code settings and launch files and ARB translation files, with positions, localizable messages and safe fixes. Dozens more findings gain quick fixes, and three rules that stayed silent on real code now report, so new warnings can appear. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-15-0)

### Added

- Extension: the new `saropaLints.docPlacement.excludeFolders` setting, also offered as an **Exclude folder** quick fix on the finding, skips chosen folders in the document placement check; no folder is excluded by default.
- Extension: **Fix All** commands (workspace, current file, or one rule) apply saropa_lints quick fixes through VS Code's Refactor Preview, with counts up front, cancellable progress and an offered/skipped report, so many findings can be reviewed and fixed at once; no action required.
- Extension: **Fix All** skips (and lists) fixes for files that changed while the fixes were being collected, and keeps an import shared by several fixes in its own preview entry, so unchecking one fix never breaks another; no action required.
- Extension: **Fix All** warns as soon as a file in an open Refactor Preview is edited by anything else (typing, undo, a checkout), offers to discard the preview, and after an Apply names the affected files for review instead of offering Save All. A run with more than 5,000 fixes says so before the preview opens and lists the held-back fixes for the next run; no action required.
- `dart run saropa_lints fix` applies the same quick fixes from the command line, with `--dry-run`, `--rule`, `--file` and `--tier` options, keeps a file's UTF-8 BOM, and exits 1 when a file cannot be written; no action required.
- Quick fix: `require_rtl_layout_support` now rewrites `TextAlign.left`/`right` to `start`/`end` and physical `Alignment` values to `AlignmentDirectional` (adding `.resolve(Directionality.of(context))` where an `Alignment` is required), so right-to-left layouts can be corrected in one step; `EdgeInsets.fromLTRB` gets no fix.
- Language server: findings now offer "Ignore rule for this line" and "Ignore rule for this file" actions, so they can be suppressed without typing the comment by hand.
- `dart run saropa_lints:config_audit` reports Dart launch configurations using properties the Dart-Code launch schema does not declare, duplicate keys in `.vscode/settings.json` and `.vscode/launch.json`, legacy `saropaLogCapture.*` settings left next to their `saropaCapture.*` replacements, and exclude globs already covered by a broader entry; no action required.
- The same command checks ARB files for invalid UTF-8, invalid JSON, U+FFFD replacement characters, plural or select messages without `other`, plural parts that gen-l10n overrides with a later part, and placeholders that differ from the template in the same folder (as gen-l10n pairs them). Messages are read with the project's `l10n.yaml` `use-escaping` and `relax-syntax` settings, so braces gen-l10n treats as plain text are not reported; no action required.
- `--output json` writes a documented format with 1-based positions, offsets, message keys with arguments, and safe text-edit fixes that name any other file they rely on, plus a fingerprint of each `.vscode` file as it was read; turn individual checks off with `--disable` or `config_audit: disabled_checks:` in `analysis_options_custom.yaml`. Files that cannot be read or parsed are listed as skipped, and a run with no findings but skipped files exits 3 instead of 0.
- Extension: **Check Config Files** (Actions sidebar, the editor title bar of `.vscode/settings.json`, `.vscode/launch.json` and ARB files, and the command palette) runs the config audit and lists findings in the Problems panel in the editor's language, with a light-bulb fix wherever the CLI marks one safe; a fix is refused if the file changed after the audit ran. After the first run, saving an audited file re-checks it (grouped saves, never two runs at once); turn this off with `saropaLints.configAudit.runOnSave`, or the whole feature with `saropaLints.configAudit.enabled`.
- Extension: **Check Config Files** names any file it could not check, audits the project of the clicked or active file in a multi-root workspace, and offers to save unsaved audited files before a run; a request made while a check is running starts when it finishes, and files that saved are checked even if another could not be saved. Re-checks started by a save follow the same FVM lock guard as scan-on-save and say in the status bar when they are skipped.
- Extension: **Check Config Files** keeps results per workspace folder, so checking one folder leaves other folders' findings in place; a package folder nested inside another shows its files' findings once, removing a folder clears only results no open folder still contains, and messages name the folder (with the project path below it, such as `ClientA/app`) when the workspace has several. A clicked or open file is checked with the project that contains it; with several projects and no file pointing at one, or an audited file that is in no project, the command asks which folder to check. Runs that are dropped or discarded (folder removed, feature turned off, an unexpected error) say so instead of ending silently.
- Extension: **Re-check Config Files in All Folders** (command palette, and a **Re-check all folders** row under **Check config files** when the workspace holds two or more Dart projects) runs the config audit for every project one after another, with one save prompt, cancellable "N of M" progress and one summary of findings per folder; a project that fails, is canceled or leaves the workspace is named in the summary and does not stop the others. It is available whenever any open folder holds a Dart project (with a title-bar button on the sidebar's **Saropa Lints** panel when the first folder holds none), Cancel also stops the project being checked, a nested package's findings are counted once, and a second run while one is in progress is refused with a note.
- Quick fixes (widgets): `require_super_init_state_call`, `require_super_dispose_call`, `avoid_unnecessary_overrides_in_state`, `avoid_set_state_in_dispose`, `avoid_unnecessary_setstate`, `avoid_unnecessary_containers_resolved`, `prefer_const_literals_to_create_immutables_widget_scoped`, `avoid_mediaquery_in_build`, `avoid_unused_callback_parameters`, `avoid_border_all`, `prefer_correct_edge_insets_constructor`, `prefer_transform_over_container` and `prefer_static_const_widgets` can now be applied in one step, and no edit is offered where it is not safe.
- Quick fixes (Dart style and correctness): `prefer_add_all`, `prefer_null_aware_elements`, `invalid_literal_annotation`, `invalid_non_virtual_annotation`, `prefer_correct_error_name`, `avoid_unnecessary_else_after_control_flow`, `avoid_catch_all`, `prefer_specifying_future_value_type`, `use_truncating_division_strict`, `annotate_inherited_member_redeclaration`, `prefer_interpolation_to_compose` and `avoid_missing_interpolation` gain fixes; no action required.
- Quick fixes (packages and tests): `require_freezed_private_constructor`, `awesome_notifications_missing_pragma_annotation`, `prefer_bloc_extensions`, `require_provider_generic_type`, `prefer_matcher_over_equals` and `avoid_focused_tests` gain fixes; no action required.
- Quick fixes (SDK migration): `avoid_deprecated_network_interface_list_supported`, `avoid_deprecated_file_system_delete_event_is_directory`, `prefer_never_over_always_throws`, `prefer_pan_axis`, `prefer_type_sync_over_is_link_sync`, `avoid_legacy_jsboolean_return_assumptions`, `prefer_int_for_jsarray_with_length` and `prefer_string_for_typeof_equals` gain fixes; no action required.
- The `prefer_type_sync_over_is_link_sync` fix intentionally changes the result on Windows, where the old call always returned false and the replacement detects links; check any code that relied on the old answer.

### Changed

- Language server: no quick fixes are offered while a file has unsaved edits (including a buffer restored unsaved after a window reload), because the edits could land on the wrong lines; save the file to get them.
- Language server: a file changed on disk outside the editor is re-analyzed before quick fixes are offered, and findings of a closed file stay listed and included in **Fix All**; no action required.

### Fixed

- Extension: `**/` in `saropaLints.docPlacement.archiveGlob` now matches whole folder names only, so `**/plans/history/**` no longer also covers a folder such as `oldplans/history`; no action required.
- Extension: the document placement check no longer reports a finish report whose "Open items" list only points at plan or bug files that exist in the workspace, and rechecks open documents when markdown files are added, renamed or removed; no action required.
- Extension: document placement findings on closed documents are rechecked when settings or trackers change, and a stray `<!--` or an arrow in a code block no longer hides the text after it; no action required.
- Extension: the document placement check reads tracker paths containing spaces or `%20`, ignores headings inside a mid-line multi-line comment, and notices folders removed outside the editor; no action required.
- Extension: the document placement check only checks saved and untitled documents, and rechecks a flagged file that is deleted and recreated; no action required.
- Extension: the document placement finding now highlights and quotes the line that triggered it instead of marking line 1; no action required.
- Extension: a closing status silences the document placement check only in the header area or directly under a `## Status` or `## Finish Report` heading, so a "Status: Fixed" on one section no longer hides the rest; move a custom closing marker there if needed.
- Extension: finish-report pointers may name open trackers in the report's own package, but not trackers that state a closed status, and only relevant file changes trigger a recheck; no action required.
- Extension: the document placement check ignores status and heading text inside HTML comments and fenced code blocks (including quoted ones), applies folder-level `saropaLints.docPlacement.*` settings, and no longer fails or misreports on a setting of the wrong type; no action required.
- `require_field_dispose` no longer reports `MenuController` or `OverlayPortalController` fields, which have no `dispose()` method to call; no action required.
- `prefer_single_container` no longer reports widget pairs that one `Container` cannot reproduce (such as `Align` wrapping `SizedBox`), and highlights only the outer widget name; no action required.
- `avoid_stack_trace_in_production` no longer reports `dart:developer`'s `log()` in scans without type resolution (the default scan), so results match a resolved scan; no action required.
- Language server: quick fixes no longer go missing on Windows for files reported by the startup workspace scan; no action required.
- `cross_file unused-l10n` no longer overflows the stack when `l10n.yaml` names an `arb-dir` that is empty or does not exist, and falls back to `lib/l10n` and `l10n/` instead; a folder or ARB file it cannot read is skipped with a note instead of stopping the run; no action required.
- `awesome_notifications_missing_pragma_annotation` and `awesome_notifications_non_static_listener` never reported anything and now do, so expect new warnings; annotate static handlers and make instance handlers static or top-level.
- `avoid_border_all` now reports in type-resolved analysis, where it previously stayed silent, so expect new findings; apply the quick fix or suppress the rule.
- The `avoid_redundant_else` quick fix no longer deletes the code inside the `else`; it keeps that code after the `if` and offers no edit where moving it is unsafe.
- Extension: **Fix All** no longer skips every fix in a file with mixed CRLF/LF line endings as "changed during the run", and very large runs no longer stall before the preview opens; no action required.
- Language server: quick fixes and **Fix All** now work in a saved file with mixed CRLF/LF line endings, which was always treated as having unsaved edits; no action required.
- Language server: a deleted or renamed file no longer stays in **Fix All** counts and the Problems panel, and **Fix All** counts and the startup scan now re-analyze files changed on disk since their last analysis instead of using old findings; no action required.
- Extension: **Fix All** says how many files could not be analyzed instead of leaving their fixes out silently, skips fixes in a file saved while the fixes were being collected, and no longer warns that a file was "changed by someone else" when applying 1,000 or more fixes to one file; no action required.
- Extension: the **Fix All** "counting quick fixes" step can now be canceled, and it checks file changes on large workspaces faster before counting; no action required.
- Language server: workspace and rule **Fix All** no longer edit generated code or files outside the scanned folders that were only opened, a file with no analysis at collection time is listed as skipped instead of left out, fixes are checked against the exact text they were computed from, a Dart file deleted after it was closed leaves the Problems panel, and a failing request now answers with an error instead of leaving **Fix All** waiting; no action required.
- Extension: **Fix All** treats a deletion or partial edit inside a previewed fix as someone else's change and warns, keeps a file refused by one collection batch refused for the whole run, and still warns when the first warned-about file drops out of the preview; no action required.

### Internal

- The language server answers `saropa/bulkFixSummary` and `saropa/bulkFixCollect` requests for bulk quick fixes.
- The language server's code-action, Fix All and staleness handling moved from `bin/lsp_server.dart` into `lib/src/lsp/` modules; collect now returns `fileTexts` (the exact text) instead of a 32-bit `fileStamps` hash, and a test-only fault-injection seam covers the failed-analysis path end to end.
- Fix All: collect positions edits on the analyzer's text (`BulkFixFileResult.texts`) instead of a fresh disk read, the workspace file set is shared in `lsp_workspace_scope.dart`, the client registers a delete-only `**/*.dart` watcher, and `bulkFixModel.ts`/`bulkFixCommands.ts` were split (`bulkFixGrouping.ts`, `bulkFixCollectRun.ts`) to stay under 200 lines.


---

## [17.14.1]

The stale-ignore scan now covers file-wide ignores and unknown ids; test-suite cleanup. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-14-1)

### Changed

- Stale ignores: `--find-stale-ignores` and `--fix-stale-ignores` now judge `// ignore_for_file:` entries, list ignore ids that name no current rule (config aliases, unknown `saropa_lints/` ids) as a separate never-removed category, and keep the ` -- reason` when pruning a list (this also fixes CRLF line endings being dropped). The new `--only-stale-ignore <line>:<rule>` flag removes a single entry, and the extension uses it for a per-id "Remove stale ignore" quick fix.
- Ignore comments: `// ignore: saropa_lints/<old_name>` and `// ignore_for_file: saropa_lints/<old_name>` now keep suppressing a renamed rule through its `configAliases`, in the analyzer and in the scan CLI. Only the exact `saropa_lints/` prefixed form is honored (an unprefixed alias can be a Dart SDK lint id), a current rule name beats an alias, and an alias claimed by two rules is ignored. The unknown-id report now lists such a comment as an alias that still works and should be updated (`honored` key added to the JSON; format version unchanged).

### Internal

- Extension dev tooling: `cross-spawn` 7.0.6 to 7.1.2 in the lockfile (transitive dev dependency of mocha and npm-run-all2; fixes Windows command-injection advisories GHSA-ghv9-86vm-4v8m, GHSA-m6qr-m48x-3xhh, GHSA-w3gc-668g-rf8f). Not shipped in the VSIX.
- Package API usage and SHA-256 tests now use matchers and descriptions that satisfy the project's own test lints, so the repo analyzes clean against its own rules.

---

## [17.14.0]

Package API 1.0.0 reads each dependency's real public API, compares versions, counts what your project uses and lists only the changes that touch your code, both from the command line and in a new What's New in Packages view. The package changelog reader in the VS Code extension now keeps wrapped bullets and tells breaking, behavior and documentation-only changes apart. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-14-0)

### Added

- `dart run saropa_lints:package_api` (also `saropa_lints package-api`) writes a package's public API, the API diff between two versions with `since` and matching changelog entries, and resolved per-API usage with locations, so you can see what an upgrade changes in the code you call; run `status` to see which commands to run.
- `package_api whats-new` lists the changes that touch APIs you use, capped per package, and `review`, `dismiss` and `done` record what you have handled; no action required.
- Downloaded package archives are checked against the host's published SHA-256 before anything is unpacked, and path, git and SDK packages are never looked up on pub.dev; no action required.
- The package API files under `.saropa/package_api/` use a documented JSON format (`schemaVersion` 1.0.0) that other tools, including Saropa Dart Utils, can read; no action required.

### Added (Extension)

- **Package Vibrancy**: when a pub query is skipped and an installed SDK matching the project exists, "Explain Last Vibrancy Skip" offers "Use this SDK for the workspace". After one confirmation it saves that SDK to the project folder's Dart settings and rescans.
- **Package Vibrancy**: "Use this SDK for the workspace" now also sets `dart.sdkPath` when it is already set for the project folder, because the Dart extension prefers it over `dart.flutterSdkPath`. The single confirmation names both settings.
- **Saropa Lints**: the "Dart SDK is too old" notice for the language server now compares like with like: a Flutter project's Flutter version against Flutter 3.35 and a pure Dart project's Dart version against Dart 3.9. Previously a Flutter version was read as a Dart version, so Flutter 3.9 to 3.34 projects were wrongly judged new enough.
- **Saropa Lints**: the "Scan with latest engine" row now judges whether a project is below Dart 3.11 from the Dart version its packages were resolved with. Previously a Flutter project's Flutter version (for example 3.35) was read as a Dart version, so Flutter projects on older Dart were not offered the row.
- **Saropa Lints**: the Version compatibility card no longer shows a Flutter version for a pure Dart project that has a stray Flutter version file left by running `flutter pub get`.
- **Package Vibrancy**: if "Use this SDK for the workspace" saves the first of its two settings and the second save fails, the first is put back to its previous value and the warning says nothing was changed. If that undo also fails, the warning names the setting that was left changed.
- **Package Vibrancy**: when no installed SDK matches a Flutter project and FVM is on PATH, "Explain Last Vibrancy Skip" offers "Install Flutter <version> with FVM". After one confirmation showing the exact `fvm install` command, it runs in a visible terminal; rescan once it finishes.
- A What's New in Packages row in the Editor dashboards sidebar opens a list of package changes that touch your code, with Mark reviewed, Done, Dismiss, Show where I use this and Write report actions; turn it off with `saropaLints.packageApi.enabled`.
- After `pubspec.lock` changes, a notice offers to open What's New and refreshes only the changed packages in the background; turn that refresh off with `saropaLints.packageApi.refreshAfterLockChange`.
- Other extensions can read package API status, usage, surfaces and diffs through `SaropaLintsApi.packages`, and Saropa Utils findings, when that extension is installed, appear beside the list; no action required.

### Changed

- `require_ignore_comment_plugin_prefix` now reports at info severity instead of warning, since a missing `saropa_lints/` prefix is a one-click hygiene fix; no action required.

### Changed (Extension)

- The package changelog reader keeps wrapped and numbered bullets, labels breaking, behavior and documentation-only changes separately, and matches named parameters to their owner's calls, so opportunity cards no longer present breaking or documentation changes as features to adopt; no action required.
- Changelog lists that are shortened now say how many changes or releases are left out, and the changelog is shown when `pubspec.lock` is older than a release your constraint already allows; no action required.

### Fixed (Extension)

- **Package Vibrancy**: Flutter projects are no longer skipped on every pub query because their Flutter version was compared with a Dart SDK version. Flutter projects now match on the Flutter version and pure Dart projects on the Dart version pub recorded, both in the guard and in the installed-SDK search.
- **Package Vibrancy**: the installed-SDK search now also checks the `FVM_CACHE_PATH` and `FVM_HOME` locations and the Windows default FVM folder, and an SDK found through the Flutter on PATH is labeled "flutter on PATH" instead of "FVM pin". Prerelease Dart versions still match only an identical prerelease.
- **Package Vibrancy**: a pub query skipped because the selected SDK differs from the project's SDK now looks for an installed matching SDK (the Flutter on PATH or the FVM cache) and uses it for that run. When none exists, "Explain Last Vibrancy Skip" offers "Open SDK settings" instead of running pub get with the mismatched SDK.
- A skipped Package Vibrancy pub query no longer adds a second item to the footer; it shows as a problem row in the Saropa status bar item, with an Explain link that opens Explain Last Vibrancy Skip.

### Fixed

- `avoid_future_ignore` no longer reports `ignore()` on a future that is awaited or returned later in the same function (e.g. `completer.future.ignore()` then `await completer.future`). Fresh call results, reassigned variables and hand-written getters still report.
- `prefer_await_over_then` no longer reports `.then` chains passed to `unawaited(...)` or ended with `.ignore()`; awaited, returned and bare chains still lint.
- `avoid_passing_self_as_argument` no longer reports when the receiver is an immutable `dart:core` value (`DateTime`, `Duration`, `String`, `int`, `num`, `Uri` and similar); mutable receivers such as lists and `StringBuffer` still report.
- `avoid_ignoring_return_values` no longer reports `Queue.removeFirst()` used as a statement; it is exempt like `removeLast`.
- `is_future` (v3) no longer reports `is Future<T>` checks on a value already typed `Future<X>` or `Future<X>?`; `dynamic`, `Object` and `Object?` still report.
- `avoid_public_late_final_without_initializer` no longer reports a `late final` field its own class assigns in its constructors (private class: one assigning constructor; public class: every generative constructor). Unassigned fields still report.
- `avoid_unnecessary_nullable_fields` no longer reports a nullable field initialized by a `this.x` parameter that can receive null; an explicitly non-nullable `String this.x` still reports.
- `no_equal_arguments` no longer reports equal arguments filling the lower and upper bound of an ordered range (`rangeSum(i, i)`, `startIndex`/`endIndex`); same-value `from`/`to` on Strings or non-ordered types still report.
- `prefer_correct_callback_field_name` no longer flags Flutter's `ComputeCallback` work-function fields and parameters.
- `prefer_wildcard_for_unused_param` no longer flags parameters of abstract, external and native methods.
- `avoid_stack_without_positioned` (v3) no longer reports the sole non-positioned child of a `Stack` whose other children are all `Positioned`, and now recognizes `AnimatedPositionedDirectional`, `PositionedTransition` and `RelativePositionedTransition`.
- `avoid_money_arithmetic_on_double`: a bare `amount` identifier no longer reports unless the other operand or the name receiving the result also looks financial; `amount + fee` and `amount * taxRate` still report.
- `prefer_asmap_over_indexed_iteration` (v2) no longer reports non-List receivers such as `String`, loops that advance the index or read `x[i±n]`, non-unit strides, or an index that addresses a parallel list the body writes.
- `require_catch_logging`: a narrow typed catch no longer reports when it has no exception variable, but is exempt only when its body does nothing but return/continue/break plus assignments of non-call values (`on FormatException { return s; }`); catches that also call something, at any depth (`_timer?.cancel(); return null;`, `setState(...); return;`, `final x = audit();`, `s = audit();`), now report; catch-all `Object`/`dynamic`/`Error`, `Exception` and broad IO/network types (`SocketException`, `HandshakeException`, `IOException`, `HttpException`, `TlsException`, `OSError`, `FileSystemException`), untyped `catch (e)` and empty catches still report.
- `avoid_datetime_constructor` no longer reports calls that cannot roll over: day omitted, int day offsets, month-plus-k onto day 1, year-only variation, in-range consts, implicit-this getters in `extension on DateTime`, `DateTime(y, m + 1, 0).day`, and values range-checked by an earlier exiting guard. `DateTime(d.year, d.month + 1, d.day)` and raw unvalidated ints still report.
- `avoid_datetime_constructor_unvalidated` no longer reports `local = DateTime(...)` or a ternary stored into a local, and shares the primary rule's safe-component check. Fields, properties and `??=` still report.
- `prefer_spread_over_addall` no longer flags `addAll` into fields, parameters, top-level variables or aliases of existing collections, or into a local work list a loop also drains or reads; fresh-collection and straight-line cases still report.


---

## [17.13.0]

The warning about cache stampedes now appears only where a shared cache is really looked up and then filled after waiting, so code that just builds a result map is left alone, and it also catches more ways of filling a cache. Your own parsing methods are no longer treated as cheap because of what they return, so some new warnings can appear. A date field that a class asserts is in universal time can now be saved without a warning. Dates returned by block-bodied serialization methods are now checked, so some new warnings can appear. Projects without a Flutter dependency are no longer told to move work off a user interface they do not have. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-13-0)

### Fixed

- `prefer_utc_for_storage` now accepts a final date field that its constructors assert is UTC (a check that runs only when asserts are enabled, not in release builds), so such a field no longer needs a suppression. A caller's `.toUtc()` still warns until you add `assert(field.isUtc)`, or `assert(field == null || field.isUtc)` for a nullable field, to the initializer list of every non-redirecting generative constructor, removing `const` if the constructor is const.
- `prefer_utc_for_storage` now reports local dates returned from `toJson`/`toMap` methods written with a block body, and no longer reports display-only text because an unrelated save or update exists elsewhere in the file, so review any new warnings and add `.toUtc()` where the value is stored.
- `prefer_utc_for_storage` no longer reports a ternary, `??` or `!` expression whose every result is a UTC value or `null`, so workarounds added for it can be removed.
- `prefer_utc_for_storage` now reports a final date field whose getter is overridden by a subclass or implementer in the same file, because the value read can be local; add `.toUtc()` where it is stored.
- `prefer_utc_for_storage` no longer treats names such as `encodedLabel` or `serializerName` as serializers, and now also checks private ones such as `_encode` and arrow getters such as `get toJson =>`; review any new warnings.
- `prefer_utc_for_storage` documentation no longer claims to check `millisecondsSinceEpoch` or `microsecondsSinceEpoch`, which were not reported and are the same in every time zone; no action required.
- The `prefer_utc_for_storage` quick fix now adds `.toUtc()` to the date instead of after `toIso8601String()`, which produced code that did not compile; no action required.
- `avoid_cache_stampede` no longer reports async methods that have no cache, such as ones that only assemble a local result map, so its warnings point at real duplicate fetches; no action required.
- `require_isolate_for_heavy` and `avoid_json_in_main` no longer warn in projects without a Flutter dependency (unless the file imports Flutter or `pubspec.yaml` cannot be read), so those projects can drop the ignore comments added for them; no action required.
- `require_isolate_for_heavy` and `avoid_expensive_build` now skip `parse` calls only when they come from `dart:core` or `intl` (and `require_isolate_for_heavy` also skips `Object.hash`), so your own parsers are reported whatever they return; review any new warnings.
- `avoid_cache_stampede` now reports caches filled through `??=`, `addAll`, `update`, `await for` or a local alias, and classes with an unrelated pending field, and no longer counts waits inside closures, in another `if`, `switch` or ternary branch, or in branches that return or throw before the write. It also skips maps on local or parameter objects and `bool` busy flags, and catches nullable maps and fallback writes in `catch`; review any new warnings.
- `prefer_binary_format` no longer warns in projects without a Flutter dependency unless the file imports Flutter or `pubspec.yaml` cannot be read; no action required.
- `prefer_clip_behavior` now reports only a `Stack` whose `children` directly include a positioned widget that can reach outside it (generated children, such as from `map` or `List.generate`, are not checked), and no longer reports `Container` or clip widgets. Ignore comments added for the dropped cases can be removed, but remove a `clipBehavior` argument only if it equals the widget's default or sits on a `Stack` with no positioned child, including inside custom widgets.
- `avoid_listview_without_item_extent` no longer reports lists whose self-sizing rows (such as `ListTile`) come from a helper method or function, a local variable, or a named constructor like `SwitchListTile.adaptive`, so ignore comments added for them can be removed.

### Internal

- The publish script now requires the CI `analyze` and `test` jobs to pass on the current `origin/main` commit, waiting with progress output while they are queued or running; unpushed commits are refused. A gate failure, or Ctrl+C during the wait, offers Retry, Ignore (publish without CI confirmation, repeated in the final summary) or Abort.
- The release commit is no longer rebased on a rejected push, and push and tag refuse commits added after the CI gate (such as by a manual pull); the gate before the commit also refuses a local main that is behind or has unresolved conflicts.
- With `--output-level silent`, the Retry / Ignore / Abort menu and CI gate errors stay visible, and an ignored gate is also reported when the publish fails later.

---

## [17.12.0]

Findings from the localization rules now reach Saropa Translate, the translation tool in the Saropa Suite, so it can list hardcoded text that belongs in a translation catalog. Lint rules behave as before. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-12-0)

### Added (Extension)

- Findings from the Localization rules (hardcoded UI text, locale-blind formatting, joined message strings) are marked as translation findings in the file the extension shares with the other Saropa tools, so Saropa Translate can show them as text not yet in a catalog; no action required.

### Changed (Extension)

- The request to rate the extension now appears at most once, with only the Marketplace and Open VSX buttons and not at all for anyone who already saw the earlier one, so it no longer keeps coming back (its new wording shows in English until translations are updated); no action required.

### Fixed (Extension)

- The language picker no longer shows a language as 100% translated while some of its strings are missing, so its percentage can be trusted; no action required.
- Fixed 65 extension strings that translated or dropped a product or technical name, so names read correctly (16 are corrected in place and 49 show English until retranslated); no action required.
- Removed leaked translation instructions and mixed-script characters from 27 extension strings, so they no longer show garbled text (all 27 show English until retranslated); no action required.

### Internal

- Each release's `[log]` link in the changelogs now opens that release on the saropa.com developer changelog pages instead of a GitHub file snapshot, and the publish check requires that exact link.
- The extension package file is now always named after the extension version rather than the package version, and publishing an existing package reads its version and pre-release channel from inside the file.
- Regenerating the locale catalogs no longer restores a shipped value that is defective or breaks the do-not-translate list when the correct result is English.
- Saving the translation cache or provenance is refused if another process changed the file after it was loaded, and backup rotation also keeps older backups that hold entries the newer ones lack.
- A refused translation cache save now writes rescue files instead of crashing.
- Translation cache and provenance loads and saves now hold an inter-process file lock, so two concurrent runs cannot interleave a save; a lock not freed within two minutes refuses the save and writes rescue files.
- A blank shipped translation value no longer aborts regeneration of its locale.

---

## [17.11.1]

This release makes the VS Code extension smaller, handles Traditional Chinese better and improves the reliability of the release tooling. Lint rules behave as before. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-11-1)

### Fixed (Extension)

- The extension download no longer includes development test files, so it is much smaller; no action required.
- A Traditional Chinese display language now shows the extension's panels, command titles and setting descriptions in English instead of Simplified Chinese; no action required.
- Several command titles and setting descriptions can now be translated, and show in English until translations are added; no action required.
- In a project pinned with FVM, the Version compatibility card now reads the Dart and Flutter versions from the pinned SDK instead of `.dart_tool/`, which records whichever SDK last ran `pub get`. When the pinned SDK is not installed, or packages were resolved with a different Flutter, the card warns, gives no upgrade advice and keeps Apply disabled.
- The card no longer says a release "works with this project" when the lowest Dart allowed by `pubspec.yaml` cannot run it; it names the newest release that fits instead.
- Apply, Enable, Initialize config, Set tier, Create baseline, the version check and the Welcome panel's rule count now run `pub get` and `dart run` with the project's SDK (Dart-Code settings, `.fvm/flutter_sdk` or the FVM cache) instead of the Dart on PATH, so they no longer rewrite `pubspec.lock` for a different SDK. They refuse to run when the FVM-pinned SDK is not installed, and the rule count is skipped when running it could change the lock.
- In a pinned project whose FVM SDK is not installed, the Version compatibility card no longer fills in Flutter package pins from the Flutter on PATH; no action required.
- On Windows, FVM's global folder in the home directory is no longer mistaken for a project pin; no action required.
- Suspending or shutting down scan on save while a scan is starting no longer leaves a background scan process running; no action required.
- In an FVM-pinned project, the commands that still ran `dart run` with the Dart on PATH (cross-file reports, Find and Fix stale ignores, Check Accepted Findings, Explain Baseline, Audit, Project Health, the Project Map report cards, Code Health and the composite plugin scaffold) and the Package Vibrancy `pub get` now use the pinned SDK, and show the reason instead of running when it is not installed. Scan on save, its scan daemon and the background baseline scan also skip with a warning when running would rewrite `pubspec.lock`; unpinned projects run as before.
- The Hebrew label of the Version compatibility card's Re-check button no longer reads "copy again"; no action required.

### Internal

- The publish script rejects an extension package that contains any file outside the expected runtime set.
- The manifest check now also fails on literal user-facing text and on English manifest keys that nothing uses.
- New Portuguese machine translations are requested as Brazilian Portuguese, matching the existing text.
- The publish script sets test concurrency from the CPU count, capped at 8 and lowered when free memory is short, so tests start without a tuning step. Set `SAROPA_TEST_MAX_J` to override it.
- A publish test run may take up to two hours before it is stopped, so a slow but progressing run can finish.
- A test retry after a compiler crash uses half the concurrency, which relieves the pressure behind the crash.
- The publish script now runs the full test suite when git fails or times out while listing changes, instead of treating that as nothing to test.
- New files that git does not track yet now select their tests, and a test run stopped at its time limit is always reported as a failure.
- Retrying a publish test run that did not finish now reruns the full test list; only a completed run narrows the retry to its failed files.
- The translation cache and provenance loads now stop with an error naming the file when it exists but cannot be read, instead of continuing empty and overwriting it on the next save. Saves refuse to replace a file the run never loaded or to shrink it by more than half, and keep five timestamped backups of each file under `.cache/backups/`.
- Every translation stage now reads one do-not-translate list (`extension/scripts/i18n/do_not_translate.json`). `JSON`, `Ollama`, `Markdown` and `Saropa Log Capture` are now kept verbatim, and the bad-translation detector fails any dropped term, not only the two product names.
- The translation scripts read the Ollama address from `OLLAMA_HOST`, the Qwen context size and temperature from `SAROPA_QWEN_NUM_CTX` and `SAROPA_QWEN_TEMPERATURE`, and write their default reports under `extension/reports/` instead of a fixed `D:\tmp` path.
- CI (release commits included) and the publish script, including publishing an existing `.vsix`, now report problems in the committed locale catalogs (`extension/scripts/i18n/catalog_gate.py`) as warnings that never block; the manifest key check still blocks.
- Locale coverage is rounded down, so 100% means nothing is missing, and a string is no longer counted twice.
- The translation checks now flag letters from a foreign script in every locale, keep the identical-to-English and short-label exemptions separate, and list exempt keys by exact name instead of wildcards.
- The i18n README describes the current engines, checks and settings.
- A manual translation override outranks dictionary entries and is written as set, English included; one that is blank or has the wrong `{tokens}` is not written, and `--set` and every run say so.
- A cache save is refused if it lost any entry other than a deliberate removal (`--mode upgrade` or `all`, `--purge`, `--unset`), and `--unset` removes the entry from every engine keyspace.
- Every extension store upload applies the packaging content allowlist; a rejected `.vsix` is reported and left on disk, and removing old packages before packaging is announced.
- `OLLAMA_HOST` accepts a bare IPv6 address and keeps a path prefix.
- The identical-to-English and wrong-language checks remove do-not-translate terms as whole words only, and coverage no longer counts a defective skipped string twice.
- CI runs the manifest verifier and locale resolution tests, and the Ollama process tests pass on Linux.
- The Traditional Chinese manifest file is an English copy that is never machine translated; the manifest check fails when it differs from the English source, and `generate_locales.py --sync-english` updates it.

---

## [17.11.0]

The command-line reports and the VS Code extension now invite a rating with links to the store page and issue tracker, and the command-line request can be turned off. The release tooling is also more reliable. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-11-0)

### Added

- The scan, audit, severity, baseline, cross-file, project health and project vibrancy commands now end a run in a terminal with a short request to rate Saropa Lints, printed to stderr; pass `--no-rate-prompt` or set `rate_prompt: false` in `analysis_options_custom.yaml` to turn it off.

### Fixed

- `avoid_public_members_in_states` no longer reports an `@override` field that implements a getter or setter declared by a mixin or SDK type. Fields overriding members of an app-defined `State` base class are still reported.
- `avoid_expanded_outside_flex` no longer reports `Expanded`, `Flexible` or `Spacer` listed in the `children` of a custom widget that can forward them to a `Row`, `Column` or `Flex`, so an `// ignore:` for this rule in that case can be removed. `avoid_flexible_outside_flex` still reports `Expanded` and `Flexible` there.
- `prefer_static_method` no longer reports methods that use `State` members (`widget`, `context`, `mounted`, `setState`), `ref` on a `ConsumerState`, or members declared on the mixin, enum or a same-file supertype. In scans without type resolution, other members inherited from another file are still not recognized.
- `avoid_motion_without_reduce` (v3) no longer reports a `*Transition` gated on reduced motion inside an extension, mixin, enum, extension type or top-level function.
- `require_subscription_status_check` no longer reports a build that decides on state read from an app-defined entitlement or subscription service, or listens to one through `valueListenable`.

### Added (Extension)

- Process Health and the sidebar Engines row now show a warning icon beside both Live Analysis and LSP Server when both are on, because findings can appear twice and the project is analyzed twice. Turn one of them off to clear it.
- The Version compatibility card in Process Health now links each value to the file and line behind it, so you can check or edit it directly; no action required.

### Changed (Extension)

- The rating request has more encouraging wording, with links to the store page and to report an issue. No action required.

### Fixed (Extension)

- A scan that finishes while the rating request is still open no longer shows a second one. No action required.
- The Version compatibility card no longer enables Apply or Preview diff when it says no action is needed, so a working version constraint is not rewritten. No action required.

### Internal

- The publish script no longer reports a CI watch timeout as a failure: it watches in 60-minute windows, and its retry, abort and local-publish prompts are safer.
- The publish script runs independent build and test steps in parallel and retries only the failed steps; set `SAROPA_SERIAL_STEPS=1` to run them one at a time.
- Publishing now keeps advertised rule counts, including the GitHub About text, in step with the code and warns when an expected one cannot be found; stale counts in docs and comments are corrected.
- The parallel translation prefetch tests now write only to a temporary directory; they previously overwrote the real translation provenance cache.

---

## [17.10.2]

`require_error_widget` stops asking for an error branch that can never run, and the VS Code extension can now explain which baseline settings hide findings in a file. Accepted findings are now counted wherever suppressions are broken down by kind. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-10-2)

### Fixed

- `require_error_widget` no longer reports a `FutureBuilder` whose future comes from a same-file async method that catches every error and only logs and returns a fallback, since its error state is unreachable; futures from other files, overridable methods and handlers that can still throw are still reported. No action required.
- The scan CLI, scan daemon and language server now apply each package's own baseline when one run covers a folder with several packages; before, only the first analyzed package's baseline was used for every file. No action required.
- On Windows the plugin no longer starts a PowerShell process to read total RAM at startup, so each plugin isolate is ready about 0.4 s sooner and `dart analyze` on a folder holding several packages no longer drops the second package's findings in the tested two-package case. No action required.
- The GitHub Action no longer prefixes an absolute Windows `sarif-file` path with the working directory, which broke the SARIF upload on Windows runners. No action required.
- `scan --check-accepted` now also scans files that accepted entries name in places a normal scan skips (such as `example/` and `bin/`), so their stale entries are reported, and "Check Accepted Findings" no longer counts unchecked entries as checked. A check that passed before can now report stale entries.

### Added (Extension)

- New "Explain Baseline for This File" command in the editor and Explorer context menus for Dart files shows which baseline settings hide findings in that file, in the Output panel. On Windows, if the file path holds a character the shell cannot pass safely, the error message says so. No action required.

### Changed (Extension)

- The exported OWASP report now lists findings hidden by `saropa_accepted.yaml` next to the ignore and baseline counts, so the kinds add up to the total. No action required.

### Fixed (Extension)

- Urdu text that had been written with Arabic words or letters, or with Sindhi-only letters, is corrected. No action required.
- "Package Vibrancy" and "Code Health" now appear in English in every language, and warning icons that showed as translated text appear as icons again. No action required.
- The word "Total" in the Rule Packs "Suppressions (export)" strip is now translated. No action required.

### Internal

- A translation guard and the locale parity test now fail when an Urdu value contains a Sindhi-only letter.
- New process-level tests run the scan daemon and the language server on a temporary package to check that `max:` in `saropa_accepted.yaml` hides only the first findings and that ignored findings do not count toward it.
- A new CI job runs the date-baseline and accepted `max:` process tests on macOS.
- Fixed the CI Python tests: the GitHub Action tests now cover the `jobs` and `max-memory-mb` inputs, and the coverage metrics now find the `prefer_generated_data_classes` tests.
- Fixed the release script on Windows not moving the major version tag (such as `v17`) that GitHub Action users reference.
- Diagnosed why `dart analyze` on a folder holding two packages reports plugin findings for only one: the analysis server tracks one shared "plugin analyzing" flag for all plugin isolates, so it reports idle once the first isolate finishes, before a slower second isolate starts. Upstream; the limit is documented in the configuration guide.

---

## [17.10.0]

> **Upgrade note:** A plain `dart run saropa_lints scan` no longer skips when the plugin block in `analysis_options.yaml` is commented out, which the language server does by default and `init` can leave behind, so git hooks and CI that passed by skipping can now report findings and fail. To keep skipping, set `"saropaLints.enabled": false` in `.vscode/settings.json` and commit that file; a switch in user settings or a `.code-workspace` file is not seen by the scan.

Many lint rules report fewer false positives, covering paths, caches, async guards, parsing, secrets, long tasks, HTTP responses, and Firebase calls. The adaptive widget rule now targets different code than before. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-10-0)

### Added

- A `saropa_accepted.yaml` beside a package's `pubspec.yaml` (rule, file and reason, no line numbers) hides reviewed findings from Problems, scan, audit and violations exports; each file uses the list of its nearest `pubspec.yaml`. An optional `max:` count hides only the first findings by source position and reports the rest. `scan --check-accepted` checks every list under the target and fails on stale or invalid entries. The VS Code extension adds "Accept {rule} in this file" and "Check Accepted Findings".

### Changed

- `prefer_platform_widget_adaptive` no longer reports `MaterialApp`; it now reports Material controls that leave an available `.adaptive` constructor unused and are not already branched by platform, in resolved analysis such as the editor. Review any new reports.
- The homepage link of the package and the VS Code extension now opens the product page at [saropa.com/developers/saropa-lints](https://saropa.com/developers/saropa-lints/). No action required.

### Fixed

- `avoid_case_sensitive_path_comparison` no longer flags a comparison against a MIME type, so content type checks are not treated as file path checks (a named constant is recognized only in resolved analysis such as the editor). No action required.
- `require_file_path_sanitization` now reports only when the path actually uses a parameter, not when a property or literal text merely shares its name. No action required.
- `avoid_path_traversal` now reports only when the path actually uses a parameter, not when a property or literal text merely shares its name. It also no longer stays silent when a literal-only parameter precedes a user-supplied one in the same path. No action required.
- `avoid_unbounded_cache_growth` no longer flags a private cache map that is only ever replaced whole by a freshly built map, since old entries cannot accumulate. No action required.
- `require_cache_expiration` no longer asks for expiration on a private cache map that is only ever replaced whole, since each replacement already refreshes it. No action required.
- `no_equal_nested_conditions` no longer flags a condition checked again after `await` or `yield` when its value can change during the suspension, such as a getter, mutable field, or method call. The same applies to a check repeated inside a closure that may run later, and to a check after a call when a closure in the same declaration writes the condition's variable or field. No action required.
- `prefer_try_parse_for_dynamic_data` no longer flags, in the unresolved scan, `Uri.parse` of an interpolation of constants declared in the same file, including static class fields. No action required.
- `prefer_try_parse_for_dynamic_data` now recognizes digit-only regex checks declared in an outer block or seen by the unresolved scan, and reports guarded parses that can still receive empty or non-digit text (such as an unanchored pattern or an open-ended `substring`). A pattern variable or local function that reuses a checked name no longer counts as checked. Review any new reports.
- `require_envied_obfuscation` no longer reports `bool` fields, which cannot hold a secret and lose `static const` when obfuscated. No action required.
- `require_notification_for_long_tasks` no longer reports a `syncAll`, `processAll`, `exportAll`, or `importAll` call whose same-file function provably does only short work, in resolved analysis such as the editor. No action required.
- `require_http_status_check` no longer reports a private send helper that returns the HTTP response unread when all its callers in the file are methods, which now carry the status check requirement (assigning to a local before returning is still reported). Add a status check to any newly reported caller.
- `require_refresh_indicator` and `require_refresh_indicator_on_lists` no longer report a list in a private widget that its file only shows in a dialog, popup, menu or bottom sheet (including `show...Dialog` wrappers), or a list whose `itemCount` is the length of a constant list. A screen pushed from a dialog button, and a list name shadowed by a local or by a member of the same class, are still reported. No action required.
- `require_firebase_error_handling` no longer reports a Firebase call in a private async helper when every reference in the library is an awaited call inside try-catch, directly or through a private or `@visibleForTesting` function field. No action required.
- `dart run saropa_lints:baseline` now activates the baseline as a top-level `baseline:` section in `analysis_options_custom.yaml`, where it is read; it previously wrote it into `analysis_options.yaml`, where it never took effect. The baseline file now resolves against the project root instead of the analysis server's working directory. Re-run the command once if you created a baseline before; an old nested `baseline:` entry in `analysis_options.yaml` can be removed.
- `dart run saropa_lints:baseline` (including `--update`) no longer drops entries that are still present when a baseline is already active, because its analysis run now ignores the current baseline JSON (`date:` and `paths:` still apply). A relative output path now lands in the analyzed project when a project path is given. No action required.
- `dart run saropa_lints:baseline ./my_project` now analyzes the named project instead of the current directory. When a `baseline:` section already exists, the command adds or updates its `file:` line (keeping the other keys) and prints the change. No action required.
- The `baseline:` section now accepts trailing `# comments` and inline lists such as `only_impacts: [info]`, which were previously misread; legacy impact names (`low`, `medium`, `high`, `critical`) map to the current severities. Check that the filtered baseline hides what you expect.
- In the editor, each project in a multi-root workspace now uses its own `baseline:` section, so one project's entries and paths no longer hide findings in another. No action required.
- `baseline: date:` now hides findings on lines committed before the date in the editor, `dart analyze`, the language server and `scan`; it previously hid nothing. Uncommitted, unsaved and untracked code still reports. It runs `git blame` once for each file with findings (about 0.1 to 0.3 seconds each), so expect a slower first analysis on large projects and fewer reported findings.
- `dart run saropa_lints:baseline --explain <file>` shows which baseline settings (`paths:`, JSON entries, `date:`, `only_impacts:`) hide findings in that file, without running analysis. No action required.
- "Check Accepted Findings" in the VS Code extension now also checks a workspace folder whose `pubspec.yaml` sits one folder down, and a folder that uses saropa_lints without listing it in `pubspec.yaml`. A package nested inside a folder that is not checked is no longer skipped. No action required.
- "Migrate Renamed Rules" in the VS Code extension now also renames rules in `saropa_accepted.yaml`, so renamed rules keep their reviewed entries. Entries for removed rules are kept and reported by `--check-accepted` for you to delete.
- The Hebrew VS Code extension no longer shows Arabic or Japanese characters and garbled words in six accepted-findings and stale-override messages, and the language picker title no longer carries extra trailing words. No action required.
- Translated VS Code extension text no longer falls back to English in the status bar's install-route labels and a few other strings, keeps the command links and code samples that several walkthrough steps and settings had lost, and shows a clean language picker title in 17 languages. The Hebrew accepted-findings messages use consistent wording. No action required.
- Translated VS Code extension text no longer shows the translator's own instructions ("Strict rules: 1. Return only the translated string…"), labels repeated three or four times ("Linea Linea Linea Linea"), or sentences that run on far past the English, in walkthrough steps, settings, column headers and messages across all 24 languages. No action required.
- Translated VS Code extension text no longer contains sentences the translator invented (such as "Es el nombre de la persona que tiene…" after "Saropa Lints:") or nonsense labels such as "El mensaje es el mensaje." for "Message", and buttons and column headers no longer end in a stray full stop, in all 24 languages. No action required.
- `scan` and other command-line scans given a relative folder such as `.` now apply that project's baselines, configuration and `// ignore:` matching as they do for a full path. No action required.
- "Check Accepted Findings" and `scan --check-accepted` now run when the VS Code extension has commented out the plugin block (its default with the language server on) instead of skipping without a result. No action required.
- Scans run by the language server, scan-on-save and `--tier` now keep the rule settings in a plugin block the extension commented out, so rules turned off there stay off. No action required.
- A plain `scan` now runs with the commented-out rule settings, instead of printing "scan skipped", when the plugin block is commented out because the language server is on or `init` left it that way, so hooks and CI that passed this way can now report findings. To keep skipping, set `"saropaLints.enabled": false` in `.vscode/settings.json` and commit it; a switch set only in a `.code-workspace` file or user settings is not seen.
- `scan --find-stale-ignores` no longer reports a live `// ignore:` as stale, and `--fix-stale-ignores` no longer deletes it. A comment is reported only when its rule ran on a fully scanned file and did not fire there; comments for rules that did not run, files that could not be scanned, and comments the check cannot place are kept. Both modes now use a resolved, single-process scan (slower on large projects) and also run when the VS Code extension has commented out the plugin block. Re-check any ignore an earlier `--fix-stale-ignores` run removed.

### Internal

- The locale parity test and `bad_translations.py` now fail on a leaked numbered translator prompt, a word or phrase repeated three times in a row, or a long value more than 2.5 times the English length; flagged entries are also pruned from the translation cache.
- The same guards now also fail on 85 known invented phrases (`extension/scripts/i18n/invented_phrases.json`, each excused when the English justifies it) and on Chinese, Japanese or Korean text repeated back to back; the hand repairs live in `extension/scripts/i18n/invented_repairs/`.
- Added behavioral tests for `require_copy_with_null_handling` and documented that it judges the `copyWith` declaration only, not callers or clear-by-empty conventions; detection is unchanged.

---

## [17.9.1]

Package Vibrancy is more accurate about which `dependency_overrides` entries are still needed, and now records in its log why a check was skipped instead of failing silently. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-9-1)

### Fixed (Extension)

- Package Vibrancy no longer flags a needed override as stale when the parent package's constraint line carries a trailing comment; skipped constraint reads are now logged. No action required.
- The Package Vibrancy stale-override warning can now be dismissed for a deliberate override with a quick fix, "Suppress (override is intentional)", which adds `# saropa_lints:ignore stale-override` to the line. No action required.
- Overrides whose check could not complete (dependency graph failed, or a parent package's pubspec was unreadable) now show as "Unverified" instead of "Stale", so they are never presented as safe to remove. Re-run the scan once the cause (named in the tooltip and log) is fixed.

---

## [17.9.0]

Package Vibrancy no longer rewrites `pubspec.lock` in FVM-pinned projects, now uses the project's pinned SDK and respects `saropaLints.enabled`; `avoid_screenshot_sensitive` reports fewer false positives and catches more real authentication and verification screens; and `prefer_test_find_by_key` is now opt-in. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-9-0)

### Added

- **Explain Last Vibrancy Skip**: when Package Vibrancy skips a pub query to protect `pubspec.lock`, a status-bar item now appears; clicking it (or running the command) shows which SDK was selected, where it came from, the project SDK version, and the rule that caused the skip, with a button to run `pub get` using the project SDK (`dart pub get` for pure-Dart projects, `flutter pub get` for Flutter projects, with an extra confirmation when the SDK would come from PATH). Multi-root workspaces list each skipped folder.

### Fixed

- Package Vibrancy no longer rewrites `pubspec.lock` with the wrong SDK. Its `dart pub outdated` / `dart pub deps` / `flutter` calls now use the workspace SDK (`dart.sdkPath`, `dart.flutterSdkPath`, or the FVM pin) instead of whatever is first on PATH, and a pub query is skipped when the SDK differs from the one that last resolved the project. The startup scan and the new-version watcher also respect `saropaLints.enabled: false`.
- `avoid_screenshot_sensitive` matched sensitive words as substrings of class names (`pin` inside "mapping" or "shipping"); it now matches whole camelCase words, so only classes that name a screen, page, view or widget for payment, login, PIN and similar flows are reported. The debug/tooling exclusion is also whole-word now, so `viewer` no longer hides `ReviewerPaymentScreen`. State, ViewModel and controller classes are skipped, and a StatefulWidget is cleared when its `State` class applies `FLAG_SECURE`. It also now catches authentication, authorization, verification and passcode screens (for example `AuthenticationScreen`, `VerificationScreen`), which were missed before; no action required.

### Changed

- **`prefer_test_find_by_key` is now opt-in**: it moved from the Recommended tier to the stylistic (opt-in) set and left the `testing` rule pack, because it flagged every `find.byType()` and fixing it meant adding Keys to production widgets. Enable it explicitly in `diagnostics:` if the project wants key-based finders.

### Internal

- Vibrancy pub-guard strings are hand-translated in all 24 locales, and the stale `pubGuard.skipped` key (leaked machine-translation prompt text) is removed. No action required.
- The locale audit (`generate_locales.py --fail-on-missing`, the publish gate) now reads the shipped catalogs: keys absent from a locale, leaked MT prompt text, repeat loops and wrong-script characters fail the gate, and coverage badges count them. About 340 corrupted catalog values across 20+ locales were hand-retranslated so the gate passes; new standalone `extension/scripts/i18n/check_locale_garbage.py`.

---

## [17.8.0]

Fewer false positives: over 20 rules no longer flag code that was already correct (cached notifiers, loop-disposed controllers, `InkWell` hover/focus, button busy spinners, projects without an `ios/` folder and more), the VS Code LSP server stops rewriting `pubspec.lock` in FVM-pinned projects, and published rule counts and the Vietnamese comparison label are fixed. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-8-0)

### Changed

- Rule-count claims in the README, extension README, extension manifest strings, translated catalogs, welcome panel fallback, About pages, Professional Services page and every migration guide now say "2350+" instead of a mix of 1400+, 1500+, 2100+ and 2300+; no action required.

### Internal

- New `scripts/checks/check_report_attribution.py` proves a reported diagnostic is a saropa_lints rule before a bug is filed or fixed; `bugs/ISSUE_REPORT_GUIDE.md` now routes Dart SDK diagnostics upstream and asks reporters to retest on the latest release.

### Added

- New rule `prefer_generated_data_classes` (Professional, INFO): in projects that depend on dart_mappable, freezed or json_serializable, flags a class that hand-writes `copyWith`, `==` together with `hashCode`, or `toJson`/`fromJson` using two or more string keys. Classes annotated `@MappableClass`, `@freezed`, `@unfreezed` or `@JsonSerializable`, classes using a generated mixin, and abstract classes are skipped; `toString` alone does not trigger it. Reported in #415.
- VS Code: **Saropa Lints: Scan with Latest Engine (Older Dart Projects)** runs the newest scan engine under a newer Dart SDK (PATH `dart`, or `saropaLints.externalEngine.dartSdkPath`) against a project pinned below Dart 3.11, and lists the findings in the Problems panel. It also appears as a **Scan with latest engine** row in the sidebar Actions list, shown only when the project's Dart SDK is below 3.11. The first run asks before installing the engine globally; the project's `pubspec.yaml` and SDK pin are untouched. New guide: `doc/guides/older_dart_sdks.md`.

### Fixed

- VS Code: the LSP server never started because the extension passed `--no-pub` to `dart run`, an option Dart 3.8 and 3.14 both reject. It now launches `bin/lsp_server.dart` directly against the project's `package_config.json`, which also avoids any implicit `pub get`.
- VS Code: the LSP server no longer crash-loops five times when the project's locked `saropa_lints` is older than 15.2.10 (no `bin/lsp_server.dart`, e.g. 4.15.1); the extension skips the spawn and shows one warning naming the installed version, the minimum, the exact `pubspec.yaml` edit (or the Dart SDK upgrade needed first when the project is below Dart 3.9), and an **Open pubspec.yaml** button.
- `avoid_skipped_tests` no longer flags a `skip:` driven by `bool.fromEnvironment` / `String.fromEnvironment` / `Platform.environment` (directly or via a variable initialized from one), since that is an opt-in gate; `skip: true` and string reasons are still reported; no action required.
- VS Code: **Run analysis** in the sidebar now restarts the Dart analysis server, shows scan progress with a Cancel button, and refreshes the views and status bar with the issue count; previously it only re-copied existing diagnostics and showed nothing when issues were found.
- VS Code: the LSP server now launches with the workspace's pinned Dart SDK (`dart.sdkPath`, `dart.flutterSdkPath`, or `.fvm/flutter_sdk`, falling back to PATH) and runs with `--no-pub`, so it no longer rewrites `pubspec.lock` or `package_config.json` in FVM-pinned projects.
- VS Code: the Package Vibrancy `sdk-constraint` warning on `pubspec.yaml` can now be silenced with `# saropa_lints:ignore sdk-constraint` on the `sdk:`/`flutter:` line or the line above, or via the new "Suppress (intentional old SDK)" quick fix, for projects that deliberately pin an old SDK. A `# saropa_lints:ignore-file` comment (optionally followed by codes) now silences those codes for a whole `pubspec.yaml`.
- `avoid_change_notifier_in_widget` no longer flags a notifier created with `_field ??= Notifier()` inside `build()`, since it is cached in a State field; no action required.
- `avoid_ios_hardcoded_status_bar` no longer flags `SizedBox(height: 20/44/47/59)` used as spacing or a fixed row height inside a `children` list; no action required.
- `avoid_keyboard_overlap` no longer flags a TextField inside a widget that returns a bare Column/Row with no Scaffold of its own, because the scroll view is owned by the hosting page; no action required.
- `avoid_undisposed_instances` no longer flags controllers disposed by a `for (final c in [_a, _b]) c.dispose();` loop in `dispose()`; no action required.
- Hover, focus, cursor, refresh-indicator, scroll-controller, intrinsic-dimensions and gesture-behavior lints no longer fire on map-marker or `Semantics(button: true)` tap targets, non-scrolling or dialog/popup lists, or stretch Columns whose width is already bounded; no action required.
- `prefer_abstraction_injection` no longer flags factory-function parameters such as `Dio Function()? dioFactory`, since the closure is the injection seam; no action required.
- `prefer_number_format` no longer flags `DateTime` day/hour/minute/month/weekday values in text, since they never need locale grouping; no action required.
- `prefer_positioned_directional` no longer flags `Positioned` whose `left`/`right` derive from Offset `.dx`/`.dy` geometry (absolute canvas layouts); no action required.
- `prefer_scalable_text` no longer flags a literal `TextStyle(fontSize:)`, since Flutter scales it by default; it now reports only `Text` or `RichText` that disables scaling (`TextScaler.noScaling` or `textScaleFactor: 1`); no action required.
- `prefer_skeleton_over_spinner` no longer flags a progress indicator used as a button's busy icon (`icon:`, `child:` or `label:` of a `*Button` widget); spinners outside buttons are still reported; no action required.
- `prefer_static_method` no longer flags instance methods that read only bare `final` instance fields (for example immutable value classes); no action required.
- `require_copy_with_null_handling` no longer flags a `copyWith` that clears a nullable field through a boolean flag such as `noExtra` or `clearExtra`; no action required.
- `require_hover_states`, `prefer_cursor_for_buttons` and `require_focus_indicator` no longer flag `InkWell`/`InkResponse`, which already provide hover, focus and click cursor; only `GestureDetector` is reported; no action required.
- `require_ios_multitasking_support` no longer fires in projects with no `ios/` directory (for example Android/Windows-only apps); no action required.
- `require_semantic_label_icons` no longer flags decorative icons passed as `icon:`, `prefixIcon:`, `suffixIcon:` or `leading:` to a widget that already has a text label (`ButtonSegment`, `FilledButton.icon`, `InputDecoration.labelText`); no action required.
- `require_text_overflow_handling` no longer flags dynamic `Text` used as the `title`/`subtitle` of ListTile-family widgets or as the direct child of `Expanded`/`Flexible`, since those slots already wrap and bound width; no action required.
- The Vietnamese label under the package count in the comparison view no longer reads "so sánh trong khi so sánh." and now reads "đang so sánh"; no action required.

---

## [17.7.0]

Scanning now uses your computer's cores while staying careful with its memory: large projects scan several times faster, the VS Code whole-project scan finishes in about a minute instead of tens of minutes, and a scan that would strain your machine slows itself down — and tells you how to fix it — instead of freezing it. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-7-0)

### Added

- `scan` runs in parallel by default (`--jobs <n|auto|off>`), sized from your CPUs, free memory and container limits, so large scans finish sooner on CI and desktops alike — use `--jobs 1` for the old serial behavior.
- `scan` watches its own memory (`--max-memory-mb`), sheds workers under pressure, and stops early with exit code 3 rather than risk the machine — a gate can no longer pass on a partial scan.
- `scan` recovers from a file that hangs a worker (`--chunk-timeout`), skips and names it, and reports slow files (`--slow-file-ms`) so you can see what makes a scan slow.
- `scan --progress plain` prints a status line every 15 seconds, which is readable in CI logs; the GitHub Action gained `jobs` and `max-memory-mb` inputs.
- VS Code: **Scan Whole Project for Issues** now defaults to a fast parallel scan (`saropaLints.scanOnSave.baselineMode`) and offers the type-aware deep scan afterwards with a time and memory estimate; no action required.
- VS Code: **Saropa Lints: Scan Performance and Memory Settings…** shows what each profile (`gentle`, `balanced`, `fast`) would do on your machine and recommends one; fine-tune with `saropaLints.scan.maxWorkers` and `saropaLints.scan.maxMemoryMb`.
- `scan --max-issues <n>` (also `SAROPA_LINTS_MAX`) sets how many non-error issues are reported; the default is now unlimited so reports and `--fail-on-count` thresholds are complete, and errors are never capped — pass `--max-issues 500` to restore the old cutoff.
- A new `max_rss_mb` key in `analysis_options_custom.yaml` sets the live analyzer plugin's hard memory cap without needing an environment variable; `SAROPA_LINTS_MAX_RSS_MB` still overrides it.
- VS Code: choosing the gentle profile (or opening a project on a small computer with no limits set) offers a one-click, machine-sized memory limit and graceful rule shedding for live analysis, then offers to restart the analysis server.
- VS Code: `saropaLints.scan.maxIssues` controls the issue cap for whole-project and on-save scans (default unlimited).
- VS Code: when free memory is low, the multi-GB type-aware scan is skipped or paused with a notification offering one-click fixes (use the fast scan, turn off type resolution, resume, or open settings) instead of starting on a struggling computer.

### Changed

- The scan CLI and VS Code scan daemon no longer silently drop non-error issues beyond 500, which previously made reports and count-based CI thresholds incomplete; the analyzer plugin keeps its 500-issue Problems-tab default.
- VS Code scan processes now run at reduced CPU priority (`saropaLints.scan.lowPriority`, on by default) so typing stays smooth during a scan; no action required.
- A fast whole-project scan no longer overwrites findings from files that were already scanned with type resolution; no action required.

### Internal

- New locale strings (`scanResources.*`) ship in English in every locale until the translation pipeline is run; they are allowlisted in `english_allowed.json`.

---

## [17.6.0]

The extension's rating prompts, welcome panel, scan progress message and several other strings now read natively in all 24 supported languages instead of falling back to English. Eleven false positives are also fixed. [log](https://saropa.com/developers/saropa-lints/changelog/17.x/#v17-6-0)

### Fixed

- `avoid_context_after_navigation` no longer reports the awaited navigator call itself (e.g. `await Navigator.maybePop(context)`). The `context` argument is evaluated before the await, so only uses after the await are checked.
- `avoid_gesture_only_interactions` no longer flags a GestureDetector when an ancestor `Semantics` supplies `onTap`/`onLongPress`, or when it is an opaque `SizedBox`/`ColoredBox` hit region with nothing to focus.
- `avoid_variable_shadowing` no longer reports Dart 3 wildcard `_` locals, loop variables or parameters.
- `require_ios_accessibility_large_text` no longer flags a literal `TextStyle(fontSize:)` consumed by `Text`/`RichText` (ambient `TextScaler`) or a `TextPainter` with a `textScaler:`. It still reports bare styles and consumers that pin scaling off (`TextScaler.noScaling`, `textScaleFactor: 1`).
- `invalid_field_name` no longer reports contextual keywords (e.g. `when`) used as record field names; only reserved words are flagged.
- `prefer_static_method` no longer flags a state-free method that other code in the library calls through an instance receiver (`widget.button.buildTile()`). Making it static would break those callers.
- `avoid_motion_without_reduce` no longer reports animated widgets whose duration (or enclosing class) is gated through a project reduce-motion helper such as `isMotionReduced`, or that use `Duration.zero`.
- `avoid_public_members_in_states` no longer flags `@override` members that implement a user-defined mixin or base-class contract.
- `prefer_stream_distinct` no longer fires when the `listen` callback ignores its event parameter (`(_) => ...` or an unused parameter).
- `require_permission_manifest_android` now reads the project's AndroidManifest.xml. It no longer reports `permission_handler` imports when the manifest already declares permissions or when there is no manifest to check.
- `avoid_implicitly_nullable_extension_types` now reports only extension types with a nullable or bare-type-parameter representation. Non-nullable representations (`int`, `List<T>`) are no longer flagged.
- `avoid_public_members_in_states` now exempts an `@override` only when it comes from a mixin or an SDK/Flutter type, and again reports overrides of app-defined State base classes. It also now checks transitive State subclasses.
- `avoid_gesture_only_interactions` ignores `Semantics(onTap: null)` and no longer accepts a distant page-level `Semantics`; only a near ancestor counts.
- `avoid_motion_without_reduce` matches reduce-motion helper names on identifier boundaries, so `unreducedMotionDuration` no longer counts as a guard.
- `require_ios_accessibility_large_text` treats `TextScaler.linear(1)` and `textScaleFactor: 1.0` as pinned scaling.
- `avoid_implicitly_nullable_extension_types` also flags `dynamic` and `Null` representation types.
- `require_permission_manifest_android` also reads debug/profile manifests, ignores commented-out `<uses-permission>` entries, and looks up the manifest only once a `permission_handler` import is seen. Flutter's default debug manifest declares INTERNET, so the reminder is now silent for default projects.
- `prefer_static_method` now also treats cascade calls, tear-offs and `this.m()` as instance use, with one pass per file instead of one per method.

### Changed

- Added hand-written translations for the rate-and-feedback prompts, "What's New" panel, workspace scan progress and roughly 100 smaller strings across the translated locales. They have not had native-speaker review.

### Internal

- Scan tests (`git_changed_files_test`, `scan_analyzer_exclude_test`) now compare separator-neutral paths on Windows; the anti-pattern `.contains()` guard is satisfied by the iOS large-text rule.
- Fixed `ScanRunner.runResolved` silently skipping explicitly requested files that the project's `analyzer: exclude:` removes, which broke the resolved-superset-of-syntactic invariant. Also normalized the path in `_createContextUnit` so mixed-separator targets no longer throw "Path must be normalized" on Windows, and made the git-changed-files and analyzer-exclude tests separator-neutral.
- i18n dictionaries: technical labels (pubspec/plugin-route version sources, RSS/heap readout, `WASM`, `GitHub Actions CI`, `N/A`, `UPDATE`) are now passthroughs in every locale, and `dev` is a cognate in the nine locales that kept it. Hand translations live in `extension/scripts/i18n/manual_translations.py` and `manual_translations_gaps.py`.

---

## Historical Changelog Archive

> **Looking for older changes?**
> See [CHANGELOG_ARCHIVE.md](https://github.com/saropa/saropa_lints/blob/main/CHANGELOG_ARCHIVE.md) for older versions.
