# BUG: Professional tier — 65 rules have an empty `runWithReporter` and can never report

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-03
Rule: 65 rules (table below)
File: `lib/src/rules/**` (per-rule lines below)
Severity: False negative
Rule version: various | Since: batches added 2026-03-02 (`1edba81d2`, `82bc34f81`; per-rule origin not traced for all) | Updated: n/a

---

## Summary

65 rules in the Professional tier are registered and tier-assigned (most are also in rule packs), but their `runWithReporter` body contains no statements. Enabling them produces no diagnostic on any code. A rule should either detect what its message says or not be offered as an active rule.

---

## Attribution Evidence

All rules are defined in this repo. The `name :N` line in the table is the `'rule_name'` literal inside the rule's `LintCode`.

```bash
grep -rn "'<rule_name>'" lib/src/rules/
python scripts/checks/check_report_attribution.py prefer_builder_pattern
# OK    prefer_builder_pattern: defined at lib/src/rules/architecture/architecture_rules.dart:961
```

**Emitter registration:** `lib/saropa_lints.dart` `_allRuleFactories`; tier in `lib/src/tiers.dart` (`professionalOnlyRules`)
**Diagnostic `source` / `owner` as seen in Problems panel:** none, no diagnostic is ever emitted

---

## Verified Rules

Count: **65**. The `file:line` is the empty `runWithReporter`. Line numbers are as of 2026-12-03. The last column is the rule's own problem message (what it claims to detect).

| # | Rule | file:line | Tier | Claims to detect |
|---|------|-----------|------|------------------|
| 1 | `prefer_builder_pattern` | `lib/src/rules/architecture/architecture_rules.dart:970` (name :961) | Professional | Prefer builder pattern for complex or optional construction to improve readability and flexibility. |
| 2 | `require_interface_for_dependency` | `lib/src/rules/architecture/dependency_injection_rules.dart:1659` (name :1652) | Professional | Depend on abstractions (interfaces), not concrete classes. |
| 3 | `prefer_deactivate_for_cleanup` | `lib/src/rules/architecture/disposal_rules.dart:2851` (name :2841) | Professional | Prefer deactivate() for cleanup that must run when the widget is removed from the tree (e.g. cancel subscriptions) when dispose is too late. |
| 4 | `prefer_deferred_imports` | `lib/src/rules/architecture/structure_rules.dart:4916` (name :4908) | Professional | Use deferred imports for large optional libraries. |
| 5 | `prefer_part_over_import` | `lib/src/rules/architecture/structure_rules.dart:4953` (name :4945) | Professional | Prefer part/part of for same-package splits over import. |
| 6 | `use_specific_deprecation` | `lib/src/rules/code_quality/code_quality_avoid_rules.dart:5040` (name :5033) | Professional | Prefer `@Deprecated` with a specific replacement and expiry. |
| 7 | `prefer_compile_time_config` | `lib/src/rules/config/config_rules.dart:908` (name :898) | Professional | Prefer compile-time configuration (String.fromEnvironment, --dart-define) for environment-specific values so they can be tree-shaken and validated at build time. |
| 8 | `prefer_flavor_configuration` | `lib/src/rules/config/config_rules.dart:947` (name :938) | Professional | Prefer flavor-based configuration (dev/staging/prod) for environment-specific builds. |
| 9 | `require_config_validation` | `lib/src/rules/config/config_rules.dart:984` (name :977) | Professional | Config value used without validation. |
| 10 | `prefer_cancellation_token_pattern` | `lib/src/rules/core/async_rules.dart:6341` (name :6331) | Professional | Prefer passing a cancellation token (e.g. Dio CancelToken) to async operations so they can be canceled when the caller is disposed. |
| 11 | `require_cancellable_operations` | `lib/src/rules/core/async_rules.dart:6467` (name :6459) | Professional | Long-running async operation. Consider supporting cancellation. |
| 12 | `require_stream_cancel_on_error` | `lib/src/rules/core/async_rules.dart:6502` (name :6495) | Professional | Cancel stream subscriptions on error to avoid leaks. |
| 13 | `require_subscription_composite` | `lib/src/rules/core/async_rules.dart:6538` (name :6530) | Professional | Multiple stream subscriptions should be combined (e.g. Rx.combineLatest) for single cancel. |
| 14 | `prefer_closest_context` | `lib/src/rules/core/context_rules.dart:1506` (name :1497) | Professional | Prefer the closest BuildContext to the widget that needs it to avoid using a context that may be unmounted. |
| 15 | `require_context_in_build_descendants` | `lib/src/rules/core/context_rules.dart:1540` (name :1533) | Professional | Descendant may need BuildContext. Pass context or use Builder. |
| 16 | `use_closest_build_context` | `lib/src/rules/core/context_rules.dart:1574` (name :1566) | Professional | Prefer the closest BuildContext to avoid inheriting from wrong scope. |
| 17 | `prefer_disk_cache_for_persistence` | `lib/src/rules/core/performance_rules.dart:6346` (name :6337) | Professional | Use disk-backed cache for data that must persist across app restarts; in-memory cache is lost on kill. |
| 18 | `require_json_date_format_consistency` | `lib/src/rules/data/json_datetime_rules.dart:2968` (name :2960) | Professional | Use consistent date format (ISO 8601) in JSON. |
| 19 | `prefer_class_destructuring` | `lib/src/rules/data/record_pattern_rules.dart:1396` (name :1387) | Professional | Prefer record patterns or destructuring to extract multiple fields from an object in one place. |
| 20 | `require_error_context_in_logs` | `lib/src/rules/flow/error_handling_rules.dart:2938` (name :2930) | Professional | Error logged without context. Include user/request id for debugging. |
| 21 | `require_error_message_clarity` | `lib/src/rules/flow/error_handling_rules.dart:2976` (name :2968) | Professional | Use clear, user-facing error messages. |
| 22 | `require_error_recovery` | `lib/src/rules/flow/error_handling_rules.dart:3013` (name :3006) | Professional | Provide a recovery path when errors occur (retry, fallback). |
| 23 | `prefer_zone_error_handler` | `lib/src/rules/flow/error_handling_rules.dart:3050` (name :3042) | Professional | Use runZonedGuarded or Zone.handleUncaughtError for top-level errors. |
| 24 | `require_image_memory_cache_limit` | `lib/src/rules/media/image_rules.dart:2097` (name :2090) | Professional | Set PaintingBinding.instance.imageCache.maximumSize. |
| 25 | `prefer_stale_while_revalidate` | `lib/src/rules/network/api_network_rules.dart:4677` (name :4669) | Professional | Consider stale-while-revalidate for cached API data. |
| 26 | `require_api_version_handling` | `lib/src/rules/network/api_network_rules.dart:4919` (name :4911) | Professional | Consider API version in URL or headers. |
| 27 | `prefer_connectivity_debounce` | `lib/src/rules/network/connectivity_rules.dart:354` (name :345) | Professional | Connectivity stream can emit rapidly. Debounce or distinct() the stream before rebuilding UI. |
| 28 | `require_connectivity_resume_check` | `lib/src/rules/network/connectivity_rules.dart:443` (name :435) | Professional | Re-check connectivity when app resumes. Android 8+ stops background updates. |
| 29 | `require_auto_route_deep_link_config` | `lib/src/rules/packages/auto_route_rules.dart:622` (name :615) | Professional | Configure deep links for auto_route routes. |
| 30 | `prefer_firebase_transaction_for_counters` | `lib/src/rules/packages/firebase_rules.dart:3699` (name :3690) | Professional | Use Firestore runTransaction for counter or numeric field updates to avoid race conditions. |
| 31 | `prefer_correct_topics` | `lib/src/rules/packages/firebase_rules.dart:3737` (name :3729) | Professional | Use valid FCM topic format (e.g. /topics/name) and subscribe/unsubscribe in pairs to avoid leaks. |
| 32 | `prefer_deep_link_auth` | `lib/src/rules/packages/firebase_rules.dart:3776` (name :3767) | Professional | Validate deep link data and require authentication for protected routes opened via deep links. |
| 33 | `require_firebase_email_enumeration_protection` | `lib/src/rules/packages/firebase_rules.dart:3815` (name :3808) | Professional | Use same message for invalid email and wrong password. |
| 34 | `require_firebase_offline_persistence` | `lib/src/rules/packages/firebase_rules.dart:3854` (name :3847) | Professional | Consider Firestore offline persistence. |
| 35 | `require_getit_dispose_registration` | `lib/src/rules/packages/get_it_rules.dart:520` (name :513) | Professional | Dispose GetIt in tests or on shutdown to avoid leaks. |
| 36 | `prefer_isar_for_complex_queries` | `lib/src/rules/packages/isar_rules.dart:1979` (name :1971) | Professional | Prefer Isar for complex local queries over raw SQL. |
| 37 | `require_provider_update_should_notify` | `lib/src/rules/packages/provider_rules.dart:2941` (name :2933) | Professional | ChangeNotifier should call notifyListeners() when state changes. |
| 38 | `require_sqflite_index_for_queries` | `lib/src/rules/packages/sqflite_rules.dart:369` (name :362) | Professional | Add indexes for frequently queried columns. |
| 39 | `require_backup_exclusion` | `lib/src/rules/platforms/android_rules.dart:1021` (name :1013) | Professional | Sensitive data may be included in Android backup. Consider android:allowBackup or fullBackupContent. |
| 40 | `prefer_weak_references` | `lib/src/rules/resources/memory_management_rules.dart:2642` (name :2634) | Professional | Prefer WeakReference for caches to avoid retaining objects. |
| 41 | `require_permission_lifecycle_observer` | `lib/src/rules/security/permission_rules.dart:922` (name :914) | Professional | Handle permission changes when app resumes. |
| 42 | `prefer_whitelist_validation` | `lib/src/rules/security/security_auth_storage_rules.dart:3665` (name :3658) | Professional | Prefer allowlist over blocklist for input validation. |
| 43 | `require_keychain_access` | `lib/src/rules/security/security_auth_storage_rules.dart:3709` (name :3701) | Professional | On iOS, use Keychain for sensitive data (e.g. flutter_secure_storage). |
| 44 | `require_webview_user_agent` | `lib/src/rules/security/security_auth_storage_rules.dart:3754` (name :3746) | Professional | Set a custom user agent on WebView when needed for compatibility. |
| 45 | `require_multi_factor` | `lib/src/rules/security/security_auth_storage_rules.dart:3798` (name :3790) | Professional | Consider MFA for sensitive auth flows. |
| 46 | `require_dispose_verification_tests` | `lib/src/rules/testing/test_rules.dart:3763` (name :3756) | Professional | Add tests that verify dispose is called on controllers/subscriptions. |
| 47 | `require_performance_test` | `lib/src/rules/testing/test_rules.dart:3802` (name :3795) | Professional | Consider performance tests for critical paths. |
| 48 | `avoid_screenshot_in_ci` | `lib/src/rules/testing/test_rules.dart:3841` (name :3834) | Professional | Avoid screenshot tests in CI unless stable and fast. |
| 49 | `prefer_test_report` | `lib/src/rules/testing/test_rules.dart:3878` (name :3870) | Professional | Prefer test reporters (e.g. JSON) for CI integration. |
| 50 | `require_focus_order` | `lib/src/rules/ui/accessibility_rules.dart:5268` (name :5260) | Professional | Consider focusOrder for keyboard and screen reader navigation. |
| 51 | `require_heading_hierarchy` | `lib/src/rules/ui/accessibility_rules.dart:5304` (name :5297) | Professional | Use semantic heading levels for screen readers. |
| 52 | `require_reduced_motion_support` | `lib/src/rules/ui/accessibility_rules.dart:5341` (name :5333) | Professional | Respect MediaQuery.reducedMotion. |
| 53 | `avoid_semantics_in_animation` | `lib/src/rules/ui/accessibility_rules.dart:5378` (name :5370) | Professional | Avoid semantics that change during animation; can confuse screen readers. |
| 54 | `prefer_announce_for_changes` | `lib/src/rules/ui/accessibility_rules.dart:5415` (name :5407) | Professional | Announce live region changes for screen readers. |
| 55 | `prefer_show_hide` | `lib/src/rules/ui/accessibility_rules.dart:5452` (name :5444) | Professional | Prefer semantics show/hide for conditional content for screen readers. |
| 56 | `require_link_distinction` | `lib/src/rules/ui/accessibility_rules.dart:5489` (name :5481) | Professional | Links should be distinguishable (e.g. underline, role). |
| 57 | `require_switch_control` | `lib/src/rules/ui/accessibility_rules.dart:5526` (name :5518) | Professional | Support switch control / external input for key actions. |
| 58 | `prefer_external_keyboard` | `lib/src/rules/ui/accessibility_rules.dart:5562` (name :5555) | Professional | Support external keyboard navigation and shortcuts. |
| 59 | `require_rtl_support` | `lib/src/rules/ui/internationalization_rules.dart:3047` (name :3039) | Professional | Support RTL layouts for Arabic/Hebrew locales. |
| 60 | `prefer_branch_io_or_firebase_links` | `lib/src/rules/ui/navigation_rules.dart:4075` (name :4066) | Professional | Prefer Branch.io or Firebase Dynamic Links for deferred deep linking and attribution. |
| 61 | `require_will_pop_scope` | `lib/src/rules/ui/navigation_rules.dart:4272` (name :4264) | Professional | Use WillPopScope/PopScope to handle back button when needed. |
| 62 | `prefer_high_contrast_mode` | `lib/src/rules/widget/theming_rules.dart:535` (name :525) | Professional | Consider high-contrast mode for accessibility. Use MediaQuery.highContrastOf(context) or semantic contrast when styling critical UI. |
| 63 | `prefer_outlined_icons` | `lib/src/rules/widget/ui_ux_rules.dart:2120` (name :2112) | Professional | Prefer outlined icons for consistency and clarity. |
| 64 | `prefer_flex_for_complex_layout` | `lib/src/rules/widget/widget_layout_flex_scroll_rules.dart:3177` (name :3168) | Professional | Prefer Row/Column (Flex) with Expanded/Flexible for complex layouts instead of deep nesting. |
| 65 | `prefer_find_child_index_callback` | `lib/src/rules/widget/widget_layout_flex_scroll_rules.dart:3220` (name :3211) | Professional | Use findChildIndexCallback in ListView.builder when item order can change (e.g. reordering) for correct scroll-to-index behavior. |

### Difference from the earlier survey count of 59

The survey excluded rules that declare `fixGenerators`. These 6 also have an empty body and are included above: `prefer_whitelist_validation`, `require_keychain_access`, `require_webview_user_agent`, `require_multi_factor`, `prefer_flex_for_complex_layout`, `prefer_find_child_index_callback`. Their quick fixes are unreachable, because a fix is only offered on a reported diagnostic:

| Rule | Unreachable fix |
|------|-----------------|
| `prefer_whitelist_validation` | `ReplaceWithHttpsFix` |
| `require_keychain_access` | `ReplaceWithHttpsFix` |
| `require_webview_user_agent` | `ReplaceWithHttpsFix` |
| `require_multi_factor` | `ReplaceWithHttpsFix` |
| `prefer_flex_for_complex_layout` | `AddClampingScrollPhysicsFix` |
| `prefer_find_child_index_callback` | `AddItemExtentPlaceholderFix` |

---

## Reproducer

```dart
// Any input. Example for require_keychain_access:
Future<void> save(SharedPreferences prefs, String token) async {
  await prefs.setString('auth_token', token); // expected by the rule message: LINT; actual: nothing
}
```

**Frequency:** Always. This follows from the source; no scan was run for this report.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | Diagnostic on code matching the rule's message |
| **Actual** | No diagnostic from any of the 65 rules |

---

## AST Context

Not applicable: no node visitor is registered.

---

## Root Cause

`SaropaLintRule.registerNodeProcessors` (`lib/src/saropa_lint_rule.dart`, around line 3344) builds the context and reporter, calls `runWithReporter`, then registers only the accepted-list flush. An empty `runWithReporter` registers no callbacks, so the reporter is never invoked.

Checks for another reporting path, per rule:

- Each class extends `SaropaLintRule` directly, with no mixin or intermediate base class.
- No class overrides `registerNodeProcessors` or any other analysis hook. The overrides present are metadata and gating members (`impact`, `ruleType`, `tags`, `cost`, `usesTypeResolution`, `requiredPatterns`, `applicableFileTypes`, `cweIds`, `accuracyTarget`) and, for 6 rules, `fixGenerators`.
- Rule-name references elsewhere under `lib/` and `extension/src/` are in tier, category-map, rule-pack and migration-code lists, plus a leftover section comment for `prefer_flex_for_complex_layout` in `lib/src/rules/widget/widget_layout_constraints_rules.dart` (around line 6180). None of the name lists emits a diagnostic for these rules.

Intent: these are placeholders. `plans/history/2026.03/20260302/BATCH_3_4_REVIEW.md` states for batches 3 and 4 that "All new rules are stubs" and "No detection logic yet". `plans/history/2026.03/20260302/remaining_roadmap_26_rules_implemented.md` records an earlier batch of 26 as "implemented", and that list includes rules in the table above. Comment-only bodies: `prefer_high_contrast_mode` contains only the comment `// INFO-only suggestion; no automatic detection to avoid false positives`. No class found here carries a deprecation or placeholder marker that a user would see: the messages and `INFO` severity read as working rules.

Related defect: the DartDoc on `PreferFlexForComplexLayoutRule` describes `TextField` inside a `Row` without width constraints, which does not match its message about deep nesting.

---

## Suggested Fix

Decide per rule:

1. Implement detection, with a fixture proving it fires.
2. Or remove from active tiers (deprecate, or move the idea to `plans/deferred/`), including registration, tier, rule-pack and category-map entries.

Add an integrity test that fails when a registered rule has an empty `runWithReporter`. For the 6 rules with fixes, check that each fix matches the rule before reusing it (for example, `ReplaceWithHttpsFix` is attached to keychain, MFA, user-agent and allowlist rules).

---

## Fixture Gap

11 of these rules have fixtures with `expect_lint` markers that cannot be satisfied:

- `prefer_class_destructuring`: `example/lib/record_pattern/prefer_class_destructuring_fixture.dart`
- `prefer_compile_time_config`: `example/lib/config/prefer_compile_time_config_fixture.dart`
- `prefer_connectivity_debounce`: `example/lib/connectivity/prefer_connectivity_debounce_fixture.dart`
- `prefer_correct_topics`: `example_packages/lib/firebase/prefer_correct_topics_fixture.dart`
- `prefer_deep_link_auth`: `example_packages/lib/firebase/prefer_deep_link_auth_fixture.dart`
- `prefer_disk_cache_for_persistence`: `example/lib/performance/prefer_disk_cache_for_persistence_fixture.dart`
- `prefer_find_child_index_callback`: `example/lib/widget_layout/prefer_find_child_index_callback_fixture.dart`
- `prefer_firebase_transaction_for_counters`: `example_packages/lib/firebase/prefer_firebase_transaction_for_counters_fixture.dart`
- `prefer_flavor_configuration`: `example/lib/config/prefer_flavor_configuration_fixture.dart`
- `prefer_flex_for_complex_layout`: `example/lib/widget_layout/prefer_flex_for_complex_layout_fixture.dart`
- `prefer_high_contrast_mode`: `example/lib/theming/prefer_high_contrast_mode_fixture.dart`

`test/scan/fixture_lint_integration_test.dart` (around lines 180-182) also lists `prefer_compile_time_config`, `prefer_flavor_configuration` and `prefer_connectivity_debounce` in `expectedFromFixtures`.

---

## Triage Plan

Per-rule verdicts and the removal/implementation plan: [plan_empty_professional_rules.md](plan_empty_professional_rules.md). The plan implements 9 rules and removes 56.

---

## Changes Made

9 of the 65 rules are implemented (see the Status section of the triage plan). They have not been run against the real Flutter or Firebase SDKs.

The other 56 are removed (17.15.1): rule classes, factory registration, Professional tier, category map, rule packs (Dart and extension), extension tier list, bundled rule catalog, and the 10 placeholder fixtures and their test cases. Each removed class was confirmed to have a statement-free `runWithReporter` at HEAD before deletion. The removed ids are listed in `lib/src/removed_rule_names.dart` and as `"new": null` entries in `lib/src/config/rule_renames.json`, so `require_ignore_comment_plugin_prefix` and `--find-stale-ignores` report them as removed instead of suggesting an unrelated rule, and the extension's rule migration drops them from ignore comments. The three cross-file ideas are parked in `plans/deferred/cross_file_removed_placeholder_rules.md`. The sections above describe the state before this change.

---

## Tests Added

Unit tests and fixtures for the 9 implemented rules under `test/rules/` and `example*/lib/`.

- `test/integrity/empty_rule_body_guard_test.dart`: fails when any registered rule has an empty `runWithReporter`.
- `test/integrity/rule_renames_test.dart`: the removed-rule list and the rename registry agree, and no removed id is registered.
- `test/scan/removed_rule_ignore_test.dart`: removed ids are reported as removed, with no typo suggestion.

---

## Commits

None.

---

## Environment

- saropa_lints version: 17.14.1 (pubspec.yaml)
- Dart SDK version: not recorded (source inspection only)
- Triggering project/file: repo source

---

## Resolution

Fixed in 17.15.1. 9 rules implemented, 56 removed, and an integrity test now blocks registering a rule with an empty body. The 9 implemented rules are verified only with unit tests, mocks and fixtures, not against the real Flutter or Firebase SDKs.
