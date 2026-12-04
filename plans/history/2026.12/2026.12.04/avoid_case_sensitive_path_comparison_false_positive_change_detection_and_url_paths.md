# BUG: `avoid_case_sensitive_path_comparison` — change detection and URL path comparisons are treated as file system lookups

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_case_sensitive_path_comparison`
File: `lib/src/rules/platforms/windows_rules.dart` (line ~506)
Severity: False positive
Rule version: avoid_case_sensitive_path_comparison v4

---

## Summary

None of 11 sites is a case-insensitive file system lookup.

---

## Attribution Evidence

```bash
grep -rn "'avoid_case_sensitive_path_comparison'" lib/src/rules/
# lib/src/rules/platforms/windows_rules.dart:506
```

---

## Reproducer

```dart
bool a(W old, W w) => old.filePath != w.filePath; // OK, change detection
bool b(Uri u) => u.path == '/'; // OK, URL path
```

Reduced from source reading. Not run.

**Frequency:** Always, for these patterns.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | Diagnostic reported |

---

## Root Cause

Path-like names trigger the rule whatever the comparison means.

---

## Suggested Fix

Skip `oldWidget` comparisons, same-collection identity checks, asset names and `Uri.path`.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/primitive/image/common_image.dart:296
- lib/components/user/backup_restore/file_restore_list.dart:136,137
- lib/components/user/backup_restore/file_restore_panel.dart:108
- lib/components/user/backup_restore/restore_panel/file_restore_contents_section.dart:44,184
- lib/components/user/backup_restore/restore_panel/file_restore_integrity_row.dart:74 (two)
- lib/models/web/web_search_type_query_uri.dart:62
- lib/models/web/website_item_display.dart:25,67

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Rule v5. No diagnostic for: `didUpdateWidget` old/new comparisons of the same property; a value compared with the private field later assigned from it; identity checks within one collection; comparisons with a string that has no letters; two `Uri.path` values when `.host` of one is read in the same body. A blanket `Uri.path` exemption was not applied (`File(...).uri.path` is a file path). The first reproducer written as a free function outside `didUpdateWidget` still reports. Regression tests: `test/rules/code_quality/batch_fp_fixes_2026_12_04_test.dart`.
