# Lint false positives and empty rule removal

## Defect summary

Downstream false-positive reports showed several rules flagging correct code, and 56 Professional-tier rules were registered with an empty `runWithReporter`, so they never reported anything while appearing in tiers, packs and docs. A review of the first fixes then found proofs that were too trusting or too strict in twelve places, including an extension migration that could turn ignore-comment reason text into code.

## What changed

### Review fixes to commits 097705561 and ec7671346

1. **Extension rule migration** (`extension/src/ruleMigration/rewriters.ts`): when every id in an `// ignore:` comment is removed, the whole comment tail goes, reason text included (`(see ticket)`, `. Legacy API.`, `— why`, `: why`). Previously the `//` and ids were deleted and the reason was left behind as code. A ` -- reason` suffix is now parsed off the id list instead of being swallowed into the last id, and `///` doc comment lines are never edited.
2. **Final fields** (`lib/src/guard_proof_utils.dart`): a null guard on a `final` field (bare or `this.`) is trusted across later calls, because no code can reassign it after construction. A local or parameter that shadows the field is still judged as the local.
3. **`userIDs` key names** (`internationalization_rules.dart`): the all-caps word pattern keeps a trailing plural `s`, so `userIDs` is again recognized as a key name by `avoid_manual_date_formatting`.
4. **Connectivity de-duplication** (`connectivity_rules.dart`): comparing a value with a field and then storing that value in the same field counts as de-duplication for `prefer_connectivity_debounce`, even when the value is re-queried (`await checkConnectivity()`) instead of read from the event.
5. **Keyed cache refill** (`cached_future_utils.dart`): `avoid_future_in_build` accepts `if (key != _lastKey) { _lastKey = key; _f = load(); }` when the same branch stores the compared key. A guard that never updates the key, stores a different value, or updates it only inside a closure is still reported.
6. **Library-fixed lengths** (`library_fixed_length_utils.dart`): only known read-only list properties count as harmless; a method tear-off such as `reg(_q.add)` disqualifies the list for `avoid_assert_in_production`.
7. **Constructor calls** (`guard_proof_utils.dart`): a non-const instance creation runs a constructor body and now counts as a call in both effect finders; `const` creation does not.
8. **Field aliases** (`guard_proof_utils.dart`): a local counts as private only when it holds a freshly built collection (literal, constructor, `List.of`-style factory, `toList`/`toSet`), at its declaration and at every plain or `??=` assignment; `final xs = _items;` no longer bypasses the call check.
9. **List method tear-offs** (`guard_proof_utils.dart`): `xs.add` or `xs.clear` used without a call marks the local as escaped; only known read-only properties keep it private.
10. **CHANGELOG**: the [17.15.1] Removed entry states what **Saropa Lints: Migrate Renamed Rules** does to ignore comments naming removed rules (ids deleted, whole comment removed with its reason when none remain, unprefixed ids and doc comments untouched, config and baseline keys removed). The affected rule bullets in the same section were updated for items 2-9.
11. **Rename quick fix** (`require_ignore_comment_plugin_prefix_fix.dart`): when the first unknown prefixed id is a removed rule, no rename is offered. Previously the fix skipped the removed id and offered to rename a later typo while the diagnostic named the removed id.
12. **`avoid_misnamed_padding` comment** (`widget_layout_constraints_rules.dart`): the doc comments now match the loop, which allows at most two single-child wrappers between the Padding and the tap target. Behavior is unchanged and already pinned by the two-wrapper and three-wrapper tests.

### Report closures

The 45 report, plan and handover files archived in this folder all carry resolution notes. Five were closed as partly fixed with the remainder declined, and one was declined by design, because the remaining case needs information a per-file rule cannot see:

- `avoid_motion_without_reduce`: a pull-controller-driven `SlideTransition` keeps reporting.
- `avoid_unsafe_collection_methods`: one-in one-out results (`decodeChunk([x]).single`) and public or cross-file helpers keep reporting.
- `prefer_scalable_text`: a `fontSize` parameter computed in another file keeps reporting.
- `prefer_static_method`: methods called through an instance only from other files keep reporting.
- `prefer_utc_for_storage`: declined; no single-file change can prove every construction path of a public class.

### avoid_unguarded_debug

`avoid_unguarded_debug` (v4) skips debug calls that release builds cannot reach, such as those after an early return on `kReleaseMode`.

### Removal of 56 empty rules

56 Professional-tier placeholder rules were removed: 28 duplicated an existing rule and 28 could not be detected from Dart source or needed cross-file analysis. Their ids are recorded in `lib/src/config/rule_renames.json` with `new: null`, so `require_ignore_comment_plugin_prefix` and `--find-stale-ignores` call them removed instead of suggesting an unrelated rule, and the extension migration can clean them out of ignore comments, analysis options and baselines. Nine other previously empty rules were implemented in commit ec7671346. An integrity test now fails when a registered rule has an empty `runWithReporter`.

## Verification

All runs were scoped to the touched test files.

| Check | Result |
|-------|--------|
| `npx tsc --noEmit -p .` (extension) | exit 0 |
| `npx tsc -p tsconfig.test.json` (extension) | exit 0 |
| mocha `out-test/test/ruleMigration/rewriters.test.js` | 19 passing |
| `test/rules/data/guard_proof_false_positive_test.dart` | 106 passed |
| `test/rules/ui/accessibility_layout_false_positive_resolved_test.dart` | 70 passed |
| `test/rules/network/prefer_connectivity_debounce_test.dart` | 21 passed |
| `test/rules/caller_and_cache_false_positive_test.dart` | 59 passed |
| `test/rules/stylistic/formatting_rules_test.dart` | 90 passed |
| `dart format` on the 13 changed Dart files | applied |
| `dart analyze --fatal-infos` on the 13 changed Dart files, one at a time | 13 of 13 clean |

The Dart runs total 346 passing tests and the mocha run adds 19, with 0 failures.

## Hardening pass

A follow-up pass re-ran the touched tests, ran the nine new rules against real packages, probed the extension migration and the guard proofs, and fixed what it found.

### Real-package smoke run

A throwaway Flutter package in `d:\tmp\saropa_smoke\` depended on Flutter 3.50.1, provider 6.1.5+1, cloud_firestore, firebase_auth, firebase_messaging, connectivity_plus and saropa_lints by path (none added to the repo). One BAD and one GOOD file per rule were scanned with `scan --resolve --tier pedantic`.

| Rule | BAD | GOOD |
|------|-----|------|
| `use_closest_build_context` | fires (1) | silent |
| `require_context_in_build_descendants` | fires (2: `Scaffold.of`, `Provider.of` under `ChangeNotifierProvider`) | silent |
| `prefer_class_destructuring` | fires (1) | silent |
| `prefer_firebase_transaction_for_counters` | fires (2) | silent |
| `prefer_correct_topics` | fires (2) | silent |
| `require_firebase_email_enumeration_protection` | fires (if chain and switch expression) | silent |
| `require_config_validation` | fires (1) | silent |
| `prefer_connectivity_debounce` | fires (1) | silent |
| `prefer_find_child_index_callback` | fires (builder, separated, `SliverChildBuilderDelegate`) | silent (incl. `findItemIndexCallback`) |

Quick fixes were applied through the real analyzer: `prefer_correct_topics` turned `'/topics/news'` into `'news'` and offered no edit for `'breaking news'`; `prefer_firebase_transaction_for_counters` rewrote `snap.get('likes') + 1` to `FieldValue.increment(1)` and offered no edit for a plain local `likes + 1`; `use_closest_build_context` swapped in `innerContext`. All three results analyze with no errors; the counter fix leaves the `snap` read unused (an `unused_local_variable` warning).

### Extension migration probe

The compiled rewriter, with the real `rule_renames.json`, was run on sample files covering reason text, several ids, mixed removed and kept ids, `ignore_for_file`, `///` lines and CRLF. Those all came out correct with line endings preserved, but ignore-like text inside string literals and block comments was corrupted: `'x // ignore: saropa_lints/prefer_closest_context'` lost its closing quote, a `/* ... */` lost its end, and a line inside a `'''` string was deleted. `rewriteDartIgnores` now tracks strings (raw, triple-quoted, interpolated) and nested block comments across lines and edits only real `//` comments. Two regression tests fail against the previous compiled rewriter and pass now; the migrated probe files analyze with no errors.

### Final fields overridden by a getter

A public `final` field of an extensible class was trusted across calls, although a subclass getter can return null on the next read. The guard now trusts a final field across calls only for enums and extension types, or when the field or class is private or the class is `final`/`sealed`/`interface`, with no overriding subtype or mixin in the same file and no `part` files. This deliberately reverses the earlier review fix for public final fields of open classes: `class C { final String? u; ... if (u == null) return; g(); u!; }` is reported again. No downstream report covered that case; the original `avoid_null_assertion` report contained only locals and parameters. The shared override check (`future_override_utils.dart`, also used by `require_error_widget`) now also sees a same-file mixin applied to a subtype, or any mixin from another file for a public name.

### Adversarial guard probes

21 probes in `test/rules/data/guard_proof_adversarial_test.dart` covered aliasing, closures, tear-offs, cascades, extension methods, getters, setters and operators; 12 were proof holes and all 12 are fixed:

- Calls or `await`s inside an `if (x != null)` branch, after the check in an `&&` chain, or in a ternary branch were not checked; the rule's own ancestor checks and the shared proof now both require no effect between the first mention of the value in the condition and the `!`.
- A cascade write (`c..u = null`) and a write through another receiver (`d.u = null` with `final d = c`) were missed.
- Hand-written getters, setters and user operators (`a + b`, `a[i]`) declared in the same library now count as code that can run between the guard and the use, for both the null and the collection proofs. SDK and package members such as `length`, `mounted` or `widget` do not, so existing proofs on them stay.

### Removed rule names in config

`dart run saropa_lints:init` now prints a warning listing removed rules still configured in `analysis_options.yaml` or `analysis_options_custom.yaml`; a dry run in the smoke package showed both warnings. The live analyzer plugin still ignores such keys without a message.

### Verification

| Check | Result |
|-------|--------|
| Item-1 reruns: guard proof 106, caller and cache 59, formatting 90, internationalization 52, accessibility resolved 70 | all passed before changes |
| `guard_proof_false_positive_test.dart` | 112 passed |
| `guard_proof_adversarial_test.dart` | 21 passed (12 failed before the fixes) |
| `type_rules_test`, `avoid_unsafe_collection_methods_ws2_test`, `avoid_string_substring_guard_test`, `collection_rules_test` | 79, 18, 16, 70 passed |
| `require_error_widget_future_cannot_error_test`, `require_error_widget_extension_method_test` | 44, 11 passed |
| `removed_rule_keys_test`, `rule_renames_test`, `removed_rule_ignore_test` | 2, 8, 4 passed |
| caller and cache, formatting, internationalization, accessibility resolved (after final format) | 59, 90, 52, 70 passed |
| mocha `rewriters.test.js` | 21 passing |
| `npx tsc --noEmit -p .` and `npx tsc -p tsconfig.test.json` | exit 0 |
| `dart analyze --fatal-infos` on the 9 changed Dart files, one at a time | 9 of 9 clean |

New regression tests were confirmed to fail without their fix by temporarily editing the working copy from a backup: the 3 final-field override tests, the mixin test, the 2 rewriter tests (against the saved pre-fix compiled rewriter) and the 12 adversarial probes.

### Hardening review

A medium code review of the hardening changes found three defects in `isEnclosingGuardUndisturbed` and the effect window, all fixed with regression tests that failed before the fix:

- `if (_m != null) use(_m!)` was reported when `_m`'s class declares its own `operator ==` in the same library, because the null check itself counted as a user operator call. Comparisons with the `null` literal no longer count.
- The window started at the innermost condition that merely mentioned the value, so a call between the real outer guard and that condition was missed. It now starts at the condition that proves the value non-null, falling back to the innermost mention.
- A `!` inside a local function declared under a guard was exempt, while the equivalent closure was reported. The walk now passes local function declarations.

Noted, not fixed: a guarded `!` used as a receiver inside a loop (`for (...) { _c!.add(e); }`) is reported because the previous iteration's call runs before the next `!`, which matches the straight-line rule; `consume(reset(), _u!)` after `_u = 'x'` is still exempt (predates this work); `init` warns about removed rules in the generated `analysis_options.yaml`, which it then drops itself, so the "can be deleted" wording is slightly off there; the extension rewriter drops a second `// ignore:` on the same line when all ids in the first are removed (the analyzer does not honor that second ignore anyway); `guard_proof_utils.dart` exceeds the project's file-size guideline.

## Unverified

- The nine new rules were run against real packages in one smoke package only; no real app has been scanned.
- The stricter guard proofs (getters, setters, operators and enclosing conditions) have not been measured on a real codebase, so the number of new `avoid_null_assertion` and `avoid_unsafe_collection_methods` findings is unknown.
- The extension migration was exercised through the compiled rewriter only, not through the command in the Extension Development Host.
- Extension rule counts and rule packs after the removal have not been checked visually in the Extension Development Host.
- The downstream app that filed the reports has not been re-scanned with these fixes.
- A re-check of 17.15.1 in the contacts project is pending.
- The runnable-examples proposal (`plans/proposal_infra_bug_report_runnable_examples.md`) and the three cross-file rule ideas in `plans/deferred/cross_file_removed_placeholder_rules.md` remain open.
