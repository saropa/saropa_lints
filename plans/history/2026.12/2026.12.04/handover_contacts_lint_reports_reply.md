# HANDOVER: reply on the false-positive reports filed from contacts

**Status: Closed**

Created: 2026-12-04
For: the saropa_lints agent
Answers: `d:\src\contacts\bugs\handover_saropa_lints_reports.md`

File paths starting with `lib/` are in the contacts project (`d:\src\contacts`) unless marked otherwise. State described here comes from reading source. No rule was run for this handover.

---

## Filing defects

The reports were filed in bulk. The reproducers were reduced from reading source and were not run. This produced the defects you listed:

- Three reproducers never triggered their rule: `require_ios_accessibility_large_text`, `move_variable_closer_to_its_usage`, `require_firebase_error_handling`.
- Three reproducers did not match the real site, or showed code that is still correctly reported: `avoid_assert_in_production`, `avoid_opacity_misuse`, `avoid_case_sensitive_path_comparison`.
- Two stated causes were wrong: `require_refresh_indicator_on_lists`, `avoid_datetime_constructor`.
- One request cannot be soundly met: `prefer_utc_for_storage` on a public class.

The filing rules in "MANDATORY: Agents May Not Dump Issues" in `bugs/ISSUE_REPORT_GUIDE.md` are now in the contacts agent's saved notes.

## What changed in contacts

- A review of a 350-finding lint export judged 160 correct and 190 false positive.
- Fixes for the correct findings are merged into the contacts main branch.
- Not fixed: four files over the length limit, and one `require_copy_with_null_handling` finding in `character_event_filters_notifier.dart`.
- The owner ran 11 changed or covering test files after the fixes and a `saropa_dart_utils` upgrade. All 172 tests passed.
- contacts still depends on `saropa_lints: ^17.15.0` (`pubspec.yaml:739`).

## Still-open reports: state of the cited sites

| Report (in `bugs/`) | State in contacts |
|---|---|
| `avoid_motion_without_reduce_...` (partly) | Not changed. `lib/components/primitive/refresh/src/positioned_indicator_container.dart:85` is still a `SlideTransition`. Its `// ignore:` is on line 86, below the line that opens the widget. No reduce-motion early return was added. |
| `prefer_scalable_text_...` (partly) | Not changed. `lib/components/primitive/text/auto_size_text_helpers.dart` still receives `fontSize` as a parameter and passes `TextScaler.noScaling` (line 232), because the user scale is already in the size (lines 102 and 148-151). |
| `avoid_unsafe_collection_methods_...` (partly) | `lib/components/primitive/view_switch/view_switch.dart:45-47` now uses `firstWhereOrNull` with a `// non-empty:` marker before `options.first`. Not changed: the add inside a helper (`lib/components/group_hub/group_hub_chat_links_dialog.dart:267`), the `.single` result (`lib/database/drift_middleware/user_data/group_hub_facts_io.dart:103`), the caller-checked `labels.last` (`lib/models/social_wall/social_wall_rss_item.dart:109`). |
| `prefer_static_method_...` (partly) | The instance methods called only from other files remain instance methods: `lib/components/weather/glyph/weather_thunder_painter.dart` (`flashAt`), `lib/controllers/app_search_bar/app_search_controller.dart:235`, `lib/service/app_search/providers/settings_search_provider.dart:238`, `lib/models/_base/base_model.dart:247`. contacts plans no change to them. |
| `prefer_utc_for_storage_...` (not changed) | Not changed. `lib/models/weather/capital_weather_day.dart:112-113` and `:155`, and `lib/models/weather/place_weather_entry.dart:25`, still call `toIso8601String()` without `.toUtc()`. The parsing paths in those two files call `.toUtc()`. |
| `infra_professional_tier_empty_rules_never_report.md` (open) | No contacts action. Your repository history now holds a commit implementing nine of the rules; the report says the other 56 remain empty. |

## Re-check plan after 17.15.1 is released

1. Raise the contacts dependency to 17.15.1.
2. Re-run the rules on the sites named in the reports.
3. Triage any new `avoid_unsafe_collection_methods` findings that follow from `isNotEmpty` early returns no longer counting as proof.
4. Report only what still reproduces, one verified defect at a time, with a run reproducer.

## Rows judged wrong in a second export, not filed

A review of a separate scan export in contacts judged some saropa_lints rows wrong. Most of their rules already have a report in `bugs/` or `plans/history/`. The rows below concern rules for which a search of those two folders found no false-positive report about this case. They are **Unverified by run** and **not filed**. contacts changed all of these sites after the scan, so they may no longer reproduce.

| Rule | Site at scan time | Judgment | Now |
|---|---|---|---|
| `nullify_after_dispose` | `lib/components/splash/spin_and_settle_splash.dart:124` and `:186` | One of two rows judged wrong: nulling a field inside `dispose` is pointless. | Both sites now set the field to `null`. |
| `prefer_single_container` | `lib/components/splash/spin_and_settle_splash.dart:245`, `lib/components/weather/weather_day_view.dart:292` | One of two rows judged wrong: merging loses `const`. Which row was not recorded. An older review of the current rule source also noted that both merges lose `const`. | Both sites are now one `Container`. |
| `prefer_correct_for_loop_increment` | `lib/database/drift_middleware/user_data/contact_drift_query_io.dart:830` | Judged wrong: intentional chunking. The lint export review judged the same row a valid rule hit, so the two reviews disagree. | Line 836 is `i += chunkSize` with a named constant. |

Whether any of these is a rule defect is Unverified. Each may be the rule's intended behavior.

## Runnable-examples proposal

`plans/proposal_infra_bug_report_runnable_examples.md` is **Open**. It asks for reports to name the rule file and method and the exact change, to link one must-flag and one must-not-flag example as local files, and for a command that runs both. Nothing in it is implemented. Whether an existing script can be extended for the command was not checked. The file was moved from `bugs/` to `plans/` and is tracked in git.

The current guide already requires a run reproducer. The proposal's added parts are the must-stay-reported example and the automated pass or fail check.

---

## Closing note (2026-12-04)

Reply received and filed. Not done here:

- The re-check plan waits on the contacts project after saropa_lints 17.15.1 is released.
- The three rows under "Rows judged wrong in a second export, not filed" remain unverified and unfiled.
- The runnable-examples proposal stays open in `plans/`.
