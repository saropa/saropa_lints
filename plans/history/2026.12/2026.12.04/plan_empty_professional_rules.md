# PLAN: Triage of the 65 empty Professional-tier rules

Source bug: [infra_professional_tier_empty_rules_never_report.md](infra_professional_tier_empty_rules_never_report.md)

Created: 2026-12-04.

## Status

- Implemented (9): `require_config_validation`, `require_context_in_build_descendants`, `use_closest_build_context`, `prefer_class_destructuring`, `prefer_connectivity_debounce`, `prefer_firebase_transaction_for_counters`, `prefer_correct_topics`, `require_firebase_email_enumeration_protection`, `prefer_find_child_index_callback` (batches A-D).
- Not run against the real Flutter or Firebase SDKs: verified only with unit tests, mocks and fixtures.
- Removed (56): done in 17.15.1, with the empty-body guard test (`test/integrity/empty_rule_body_guard_test.dart`) and a removed-rules list (`lib/src/removed_rule_names.dart`, mirrored in `lib/src/config/rule_renames.json`). Cross-file ideas parked in `plans/deferred/cross_file_removed_placeholder_rules.md`.

The table below records the triage verdicts as written before implementation.

## Summary

| Verdict | Count | Action |
|---------|------:|--------|
| Implement with syntax only | 1 | Implement |
| Implement with type resolution | 8 | Implement |
| Needs cross-file analysis | 3 | Remove (park idea in `plans/deferred/`) |
| Not soundly detectable | 25 | Remove |
| Duplicates an existing rule or core lint | 28 | Remove |
| **Total** | **65** | **Implement 9, remove 56** |

**Recommendation:** remove the 56 in one change, then implement the 9 in four small batches. Since none of the 65 has ever reported anything, removing a rule loses nothing a user had. Ship the removal first, because it alone ends the false advertising. Add the integrity guard from the bug report (no registered rule may have an empty `runWithReporter`) in the same change as the removal. Without it, the next stub batch repeats this bug.

Two of the 9 matter more than the rest: `use_closest_build_context` and `prefer_class_destructuring`. `doc/guides/migration_guides/migration_from_dcm.md` (lines 413, 578), `migration_from_many_lints.md` and `migration_from_solid_lints.md` list them as `HAVE`, and `lib/src/config/rule_pack_migration_codes.dart` maps users onto them. DCM migrants are told they have a rule that does nothing. Implement these first.

## Why the bodies are empty (git history)

- `1edba81d2` (2026-03-02, "feat: implement 26 REMAINING_ROADMAP rules") added 26 classes, 26 of the 65 among them, all with empty bodies. Its record, `plans/history/2026.03/20260302/remaining_roadmap_26_rules_implemented.md`, calls them "implemented".
- `82bc34f81` (2026-03-02, "feat: add batch 3 and 4 roadmap rules (39 rules)") added 39 more. Its review, `plans/history/2026.03/20260302/BATCH_3_4_REVIEW.md`, states "All new rules are stubs", "No detection logic yet", and calls the empty body "the existing project convention for placeholder rules".
- These are roadmap checklist items registered as placeholders, not lost logic. No revert or refactor emptied a working body. Some fixtures written for them are placeholders too. `prefer_compile_time_config_fixture.dart` and `prefer_flavor_configuration_fixture.dart` declare the same top-level `const` twice, and several BAD examples are comment-only (`/* doc.update(...) */`).

## Table

Verdict codes: **S** = implement with syntax only, **T** = implement with type resolution, **X** = needs cross-file analysis, **N** = not soundly detectable, **D** = duplicates (named). Size and FP risk apply to the implementation. For removals, size is the removal and FP is n/a.

| # | Rule | File (`lib/src/rules/`) | Claims to detect | Verdict | Action | Size | FP risk |
|---|------|------|------------------|---------|--------|------|---------|
| 1 | `prefer_builder_pattern` | architecture/architecture_rules.dart | Complex/optional construction should use a builder | N: style opinion, no defined threshold; named optional params are the Dart idiom | Remove | small | n/a |
| 2 | `require_interface_for_dependency` | architecture/dependency_injection_rules.dart | Depend on abstractions | D: `prefer_abstract_dependencies`, `prefer_abstraction_injection` | Remove | small | n/a |
| 3 | `prefer_deactivate_for_cleanup` | architecture/disposal_rules.dart | Cleanup in `deactivate()` | N: wrong advice; `deactivate` can be followed by reactivation (GlobalKey reparenting), Flutter docs put cleanup in `dispose` | Remove | small | n/a |
| 4 | `prefer_deferred_imports` | architecture/structure_rules.dart | Deferred imports for large libraries | D: `prefer_deferred_loading_web` (deferred loading only splits code on web) | Remove | small | n/a |
| 5 | `prefer_part_over_import` | architecture/structure_rules.dart | `part` over `import` for same-package splits | N: contradicts Effective Dart, which discourages `part` outside codegen | Remove | small | n/a |
| 6 | `use_specific_deprecation` | code_quality/code_quality_avoid_rules.dart | `@Deprecated` with replacement and expiry | D: `require_deprecation_message`; core `provide_deprecation_message` | Remove | small | n/a |
| 7 | `prefer_compile_time_config` | config/config_rules.dart | Use `String.fromEnvironment` for env values | D: `avoid_hardcoded_config` (its fixture BAD case is a hardcoded URL const) | Remove | small | n/a |
| 8 | `prefer_flavor_configuration` | config/config_rules.dart | Flavor-based config | D: `avoid_hardcoded_config` (fixture BAD case `const isProduction = true` is a hardcoded flag) | Remove | small | n/a |
| 9 | `require_config_validation` | config/config_rules.dart | Config value used without validation | S: `String/int/bool.fromEnvironment(...)` with no `defaultValue`, whose variable is never checked (`isEmpty`/`isNotEmpty`/`assert`/`bool.hasEnvironment`) in the same file | Implement | small | medium |
| 10 | `prefer_cancellation_token_pattern` | core/async_rules.dart | Pass a CancelToken to async ops | D: `prefer_dio_cancel_token`, `require_cancel_token` | Remove | small | n/a |
| 11 | `require_cancellable_operations` | core/async_rules.dart | Long-running op should support cancellation | D: `require_cancel_token`; "long-running" has no static definition | Remove | small | n/a |
| 12 | `require_stream_cancel_on_error` | core/async_rules.dart | Cancel subscriptions on error | N: `cancelOnError` is a design choice, an error does not leak a subscription | Remove | small | n/a |
| 13 | `require_subscription_composite` | core/async_rules.dart | Combine subscriptions (Rx.combineLatest) | N: `combineLatest` merges values, not cancellation; leaks already covered by `require_stream_subscription_cancel` | Remove | small | n/a |
| 14 | `prefer_closest_context` | core/context_rules.dart | Use the closest BuildContext | D: `use_closest_build_context` (#16, same claim) | Remove | small | n/a |
| 15 | `require_context_in_build_descendants` | core/context_rules.dart | Descendant needs its own context (Builder) | T: in one `build`, `X.of(context)` / `X.maybeOf(context)` using the build's own `context` when the same method constructs `X` (Scaffold, Theme, provider) above it; classic "of() called with a context that does not contain X". Not covered by any existing rule | Implement | medium | low |
| 16 | `use_closest_build_context` | core/context_rules.dart | Outer context used where a closer one exists | T: inside a builder callback that receives a `BuildContext` parameter (Builder, LayoutBuilder, StatefulBuilder, showDialog builder), a reference to an outer `BuildContext`. DCM `use-closest-build-context` semantics; migration guides claim it | Implement | small | low |
| 17 | `prefer_disk_cache_for_persistence` | core/performance_rules.dart | In-memory cache for data that must persist | N: persistence intent is not in the code; the fixture flags any `Map` field | Remove | small | n/a |
| 18 | `require_json_date_format_consistency` | data/json_datetime_rules.dart | ISO 8601 in JSON | D: `prefer_iso8601_dates` | Remove | small | n/a |
| 19 | `prefer_class_destructuring` | data/record_pattern_rules.dart | Multiple field reads from one object | T: 3+ getter reads on the same final local/parameter of a non-record class type in one block, no writes between; suggest an object pattern. DCM `prefer-class-destructuring`; migration guides claim it | Implement | medium | medium |
| 20 | `require_error_context_in_logs` | flow/error_handling_rules.dart | Error logged without context | D: `require_error_context` | Remove | small | n/a |
| 21 | `require_error_message_clarity` | flow/error_handling_rules.dart | Clear user-facing error messages | D: `require_error_message_context`; "clarity" is subjective | Remove | small | n/a |
| 22 | `require_error_recovery` | flow/error_handling_rules.dart | Recovery path (retry/fallback) | D: `require_retry_logic` | Remove | small | n/a |
| 23 | `prefer_zone_error_handler` | flow/error_handling_rules.dart | `runZonedGuarded` for top-level errors | D: `require_app_startup_error_handling` | Remove | small | n/a |
| 24 | `require_image_memory_cache_limit` | media/image_rules.dart | Set `imageCache.maximumSize` | D: `require_image_cache_management` (its correction names `maximumSize`); app-wide setting would also need cross-file | Remove | small | n/a |
| 25 | `prefer_stale_while_revalidate` | network/api_network_rules.dart | Stale-while-revalidate caching | N: caching strategy is architectural | Remove | small | n/a |
| 26 | `require_api_version_handling` | network/api_network_rules.dart | API version in URL/headers | N: only a URL-string heuristic; versioning may live in a base client | Remove | small | n/a |
| 27 | `prefer_connectivity_debounce` | network/connectivity_rules.dart | Debounce connectivity stream before UI rebuild | T: `.listen` directly on `Connectivity().onConnectivityChanged` (type-checked) whose callback calls `setState`/`emit`/`notifyListeners`, with no `distinct`/`debounce*` in the chain | Implement | small | medium |
| 28 | `require_connectivity_resume_check` | network/connectivity_rules.dart | Re-check connectivity on resume | N: need depends on app; a class-scoped "no lifecycle observer" heuristic would fire on most correct code | Remove | small | n/a |
| 29 | `require_auto_route_deep_link_config` | packages/auto_route_rules.dart | Deep links configured for auto_route | X: needs AndroidManifest/Info.plist plus router config | Remove | small | n/a |
| 30 | `prefer_firebase_transaction_for_counters` | packages/firebase_rules.dart | Counter update without transaction | T: `DocumentReference.update/set` map value of the form `<expr> + n` / `- n` outside a `runTransaction` callback; suggest `FieldValue.increment` | Implement | medium | medium |
| 31 | `prefer_correct_topics` | packages/firebase_rules.dart | Valid FCM topic format | T: string-literal arg to `FirebaseMessaging.subscribeToTopic/unsubscribeFromTopic` not matching `[a-zA-Z0-9-_.~%]{1,900}`. Drop the "pairs" half (cross-file). Rewrite the message: verify its `/topics/name` claim against firebase_messaging docs first | Implement | small | low |
| 32 | `prefer_deep_link_auth` | packages/firebase_rules.dart | Auth check on deep-link routes | D: `require_deep_link_validation`; the auth half needs cross-file route-guard knowledge | Remove | small | n/a |
| 33 | `require_firebase_email_enumeration_protection` | packages/firebase_rules.dart | Same message for bad email and wrong password | T: in a `catch` on `FirebaseAuthException`, separate branches for `'user-not-found'` and `'wrong-password'` that produce different user-visible strings | Implement | medium | low |
| 34 | `require_firebase_offline_persistence` | packages/firebase_rules.dart | Enable Firestore offline persistence | N: persistence is on by default on Android/iOS; message is obsolete | Remove | small | n/a |
| 35 | `require_getit_dispose_registration` | packages/get_it_rules.dart | Dispose GetIt in tests/shutdown | D: `require_getit_reset_in_tests` | Remove | small | n/a |
| 36 | `prefer_isar_for_complex_queries` | packages/isar_rules.dart | Isar over raw SQL | N: package recommendation, not a defect | Remove | small | n/a |
| 37 | `require_provider_update_should_notify` | packages/provider_rules.dart | ChangeNotifier must call `notifyListeners()` | D: `require_notify_listeners` (same claim; name also collides in meaning with `require_update_should_notify`) | Remove | small | n/a |
| 38 | `require_sqflite_index_for_queries` | packages/sqflite_rules.dart | Index queried columns | X: needs schema (CREATE INDEX) vs query sites; overlaps `require_database_index` | Remove | small | n/a |
| 39 | `require_backup_exclusion` | platforms/android_rules.dart | Sensitive data in Android backup | D: `require_android_backup_rules` | Remove | small | n/a |
| 40 | `prefer_weak_references` | resources/memory_management_rules.dart | WeakReference for caches | D: `prefer_weak_references_for_cache` | Remove | small | n/a |
| 41 | `require_permission_lifecycle_observer` | security/permission_rules.dart | Handle permission changes on resume | N: need depends on app; class-scoped heuristic fires on correct one-shot checks | Remove | small | n/a |
| 42 | `prefer_whitelist_validation` | security/security_auth_storage_rules.dart | Allowlist over blocklist | N: intent of a validation set is not in the code; attached `ReplaceWithHttpsFix` is unrelated | Remove | small | n/a |
| 43 | `require_keychain_access` | security/security_auth_storage_rules.dart | iOS Keychain for sensitive data | D: `require_ios_keychain_for_credentials`, `avoid_shared_prefs_sensitive_data`; attached `ReplaceWithHttpsFix` is unrelated | Remove | small | n/a |
| 44 | `require_webview_user_agent` | security/security_auth_storage_rules.dart | Custom WebView user agent "when needed" | N: "when needed" has no static signal; attached `ReplaceWithHttpsFix` is unrelated | Remove | small | n/a |
| 45 | `require_multi_factor` | security/security_auth_storage_rules.dart | MFA for sensitive flows | N: product decision; attached `ReplaceWithHttpsFix` is unrelated | Remove | small | n/a |
| 46 | `require_dispose_verification_tests` | testing/test_rules.dart | Tests that verify dispose | X: needs source-to-test mapping | Remove | small | n/a |
| 47 | `require_performance_test` | testing/test_rules.dart | Performance tests for critical paths | N: "critical path" undefined | Remove | small | n/a |
| 48 | `avoid_screenshot_in_ci` | testing/test_rules.dart | Screenshot tests in CI | N: CI setup is not in Dart source | Remove | small | n/a |
| 49 | `prefer_test_report` | testing/test_rules.dart | JSON test reporters for CI | N: reporter is a CLI flag, not Dart source | Remove | small | n/a |
| 50 | `require_focus_order` | ui/accessibility_rules.dart | focusOrder for keyboard/reader | D: `prefer_focus_traversal_order` | Remove | small | n/a |
| 51 | `require_heading_hierarchy` | ui/accessibility_rules.dart | Semantic heading levels | D: `require_heading_semantics` | Remove | small | n/a |
| 52 | `require_reduced_motion_support` | ui/accessibility_rules.dart | Respect reduced motion | D: `avoid_motion_without_reduce` | Remove | small | n/a |
| 53 | `avoid_semantics_in_animation` | ui/accessibility_rules.dart | Semantics changing during animation | N: runtime behavior | Remove | small | n/a |
| 54 | `prefer_announce_for_changes` | ui/accessibility_rules.dart | Announce live-region changes | D: `require_live_region` | Remove | small | n/a |
| 55 | `prefer_show_hide` | ui/accessibility_rules.dart | "Semantics show/hide" for conditional content | N: names no real Flutter API | Remove | small | n/a |
| 56 | `require_link_distinction` | ui/accessibility_rules.dart | Links visually distinct | N: "is a link" is not a static property of a tappable Text | Remove | small | n/a |
| 57 | `require_switch_control` | ui/accessibility_rules.dart | Switch control / external input | N: no static signal | Remove | small | n/a |
| 58 | `prefer_external_keyboard` | ui/accessibility_rules.dart | External keyboard navigation | D: `prefer_keyboard_shortcuts` | Remove | small | n/a |
| 59 | `require_rtl_support` | ui/internationalization_rules.dart | RTL layouts | D: `require_rtl_layout_support`, `require_directional_widgets` | Remove | small | n/a |
| 60 | `prefer_branch_io_or_firebase_links` | ui/navigation_rules.dart | Branch.io or Firebase Dynamic Links | N: package recommendation; Firebase Dynamic Links was shut down on 2025-08-25, so the advice is harmful | Remove | small | n/a |
| 61 | `require_will_pop_scope` | ui/navigation_rules.dart | WillPopScope/PopScope "when needed" | D: `avoid_nested_navigators_misuse`; also recommends deprecated `WillPopScope` | Remove | small | n/a |
| 62 | `prefer_high_contrast_mode` | widget/theming_rules.dart | Use high-contrast mode | N: app-level concern; body's own comment says detection was skipped to avoid false positives | Remove | small | n/a |
| 63 | `prefer_outlined_icons` | widget/ui_ux_rules.dart | Outlined icons | N: style preference, not a defect | Remove | small | n/a |
| 64 | `prefer_flex_for_complex_layout` | widget/widget_layout_flex_scroll_rules.dart | Flex instead of deep nesting | D: `avoid_deep_widget_nesting`, `avoid_deeply_nested_widgets`; DartDoc describes an unrelated TextField-in-Row case | Remove | small | n/a |
| 65 | `prefer_find_child_index_callback` | widget/widget_layout_flex_scroll_rules.dart | `findChildIndexCallback` when order can change | T: `ListView.builder`/`ListView.separated`/`SliverChildBuilderDelegate` whose `itemBuilder` returns a widget with an explicit `ValueKey`/`ObjectKey` and no `findChildIndexCallback` argument | Implement | small | medium |

## Implementation batches (9 rules, by source file)

Each rule needs: a real BAD/GOOD fixture with `// expect_lint` (replace the placeholder fixture where one exists), a unit test, a CHANGELOG entry under the current Unreleased section, and `Skill(lint-rules)` validation. Fix each rule's DartDoc and message to match what it actually detects.

| Batch | File | Rules | Notes |
|-------|------|-------|-------|
| A | `core/context_rules.dart` | `use_closest_build_context`, `require_context_in_build_descendants` | Ship first: closes the DCM migration-guide claim. Both share a "walk up to the enclosing BuildContext-parameter function" helper. |
| B | `data/record_pattern_rules.dart` | `prefer_class_destructuring` | Ship with A: second migration-guide claim. Rewrite `example/lib/record_pattern/prefer_class_destructuring_fixture.dart`. |
| C | `packages/firebase_rules.dart` | `prefer_firebase_transaction_for_counters`, `prefer_correct_topics`, `require_firebase_email_enumeration_protection` | Fixtures in `example_packages/lib/firebase/`; the existing two are comment-only and must be rewritten. |
| D | `config/config_rules.dart`, `network/connectivity_rules.dart`, `widget/widget_layout_flex_scroll_rules.dart` | `require_config_validation`, `prefer_connectivity_debounce`, `prefer_find_child_index_callback` | `prefer_find_child_index_callback`: replace the unrelated `AddItemExtentPlaceholderFix` (drop it, or write a real fix). Rewrite the connectivity fixture so it uses `Connectivity`, not a bare `Stream<int>`. |

## What removal touches (56 rules)

Per rule, unless noted:

1. **Rule class**: delete the class and its `// ====` section header in its `*_rules.dart` file (19 files). Also delete the leftover `prefer_flex_for_complex_layout` section comment in `lib/src/rules/widget/widget_layout_constraints_rules.dart` (around line 6180).
2. **Registration**: the `<Class>.new` entry in `_allRuleFactories` in `lib/saropa_lints.dart`.
3. **Tier**: the name in `professionalOnlyRules` in `lib/src/tiers.dart` (all 65 are listed there). `lib/tiers/*.yaml` do not list these names.
4. **Category map**: `lib/src/scan/rule_category_map.dart` (all 65 are listed).
5. **Rule packs**: `lib/src/config/rule_pack_codes_generated.dart` (59 of 65), which is regenerated by `tool/generate_rule_pack_registry.dart`. `rule_pack_migration_codes.dart` lists only `prefer_class_destructuring` and `use_closest_build_context`, both kept.
6. **Extension**: `extension/src/rulePacks/rulePackDefinitions.ts` (64), `extension/src/rulePacks/ruleTierDefinitions.ts` (65), `extension/media/rules_catalog.json` (65, generated by `bin/generate_rule_catalog.dart`). Typecheck the extension after editing.
7. **Fixtures to delete** (for removed rules): `example/lib/async/prefer_cancellation_token_pattern_fixture.dart`, `example/lib/config/prefer_compile_time_config_fixture.dart`, `example/lib/config/prefer_flavor_configuration_fixture.dart`, `example/lib/context/prefer_closest_context_fixture.dart`, `example/lib/disposal/prefer_deactivate_for_cleanup_fixture.dart`, `example/lib/navigation/prefer_branch_io_or_firebase_links_fixture.dart`, `example/lib/performance/prefer_disk_cache_for_persistence_fixture.dart`, `example/lib/theming/prefer_high_contrast_mode_fixture.dart`, `example/lib/widget_layout/prefer_flex_for_complex_layout_fixture.dart`, `example_packages/lib/firebase/prefer_deep_link_auth_fixture.dart`.
8. **Tests**: drop removed-rule cases from `test/rules/config/config_rules_test.dart` (2), `test/rules/core/performance_rules_test.dart` (1), `test/rules/packages/firebase_rules_test.dart` (`prefer_deep_link_auth`), `test/rules/widget/theming_rules_test.dart` (1), `test/rules/widget/widget_layout_rules_test.dart` (`prefer_flex_for_complex_layout`). Remove `prefer_compile_time_config` and `prefer_flavor_configuration` from `expectedFromFixtures` in `test/scan/fixture_lint_integration_test.dart` (around lines 180-182). Keep `prefer_connectivity_debounce` there, since it is implemented in batch D. Run only these test files.
9. **Docs**: ROADMAP.md lists none of the 65, so there is nothing to change there. `doc/api/**` is generated dartdoc and updates on the next build. Add a CHANGELOG `### Removed` bullet to the existing Unreleased section. Rule counts in README/badges are recalculated by the publish script. Do not hand-edit them.
10. **Guard test**: add `test/integrity/` coverage that fails when any registered rule's `runWithReporter` has no statements, modeled on `test/integrity/no_op_stub_registration_guard_test.dart`.
11. **Ideas worth keeping**: the 3 cross-file rules (29, 38, 46) go to one note in `plans/deferred/` that references `plans/deferred/cross_file_analysis.md`.

## Effect on users who name removed rules in config

- **`diagnostics: <name>: true|false`** in `analysis_options.yaml`: `lib/src/native/config_loader.dart` (lines 561-579) adds any matching name to the enabled/disabled set with no registry check, so a stale entry is silently ignored. No error, and no lost behavior, since these rules never reported. Whether the Dart analysis server itself warns on an unknown plugin diagnostic name is unverified.
- **`// ignore: <name>` / `// ignore_for_file:`**: these were never needed, because the rules never fired. After removal, `--find-stale-ignores` lists them in the unknown-id category (CHANGELOG 17.x stale-ignore entry). `require_ignore_comment_plugin_prefix` uses `closestRuleName` (`lib/src/rule_name_utils.dart`) to suggest a "correction" for an unknown id. A throwaway run of the same algorithm over the 56 removed names (against the remaining registry) finds a suggestion for 3. All 3 are wrong: `prefer_builder_pattern` -> `prefer_wildcard_pattern`, `prefer_deferred_imports` -> `prefer_sorted_imports`, `require_error_recovery` -> `require_sync_error_recovery`. Consider a removed-rules list that the suggestion and stale-ignore tooling consult, so these ids get "removed" rather than a wrong rename.
- **Rule packs and tiers**: packs and the Professional tier shrink by 56 names. Users need no action. Diagnostic output does not change, because nothing was emitted.
- **Accepted-findings / baseline files**: these cannot contain the 56, because no finding was ever produced.
- **Recommended CHANGELOG wording**: one `### Removed` bullet naming the 56 rules, stating that they never reported, and giving the replacement rule for each duplicate (the D rows above).
