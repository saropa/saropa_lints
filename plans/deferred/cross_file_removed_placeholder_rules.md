# Deferred: three cross-file rule ideas removed as empty placeholders

Removed in 17.15.1 together with 53 other placeholder rules that were registered with an empty `runWithReporter` and never reported. The other 53 were removed because they could not be detected soundly or duplicated an existing rule. These three were removed only because they need cross-file analysis, which a per-file rule cannot do. See `plans/deferred/cross_file_analysis.md` for the cross-file infrastructure they would depend on.

Triage record: `plans/history/2026.12/2026.12.04/plan_empty_professional_rules.md` (rows 29, 38, 46).

| Old id | Idea | Cross-file input it needs |
|--------|------|---------------------------|
| `require_auto_route_deep_link_config` | auto_route routes used as deep links are declared in the platform config | `AndroidManifest.xml` intent filters and `Info.plist` URL types / associated domains, matched against the router's route paths |
| `require_sqflite_index_for_queries` | columns used in sqflite `WHERE` / `ORDER BY` have an index | `CREATE INDEX` statements in schema/migration files, matched against query sites in other files. Overlaps `require_database_index` |
| `require_dispose_verification_tests` | classes with `dispose()` have a test that verifies disposal | a source-to-test file mapping, plus which test calls `dispose()` on which class |

Revival needs a new rule id: the old ids are listed in `lib/src/removed_rule_names.dart` and `lib/src/config/rule_renames.json`, and the integrity test rejects re-registering them.
