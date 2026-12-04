# BUG: `avoid_string_substring` — substring with a proven length is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_string_substring`
File: `lib/src/rules/code_quality/code_quality_avoid_rules.dart` (line ~1341)
Severity: False positive
Rule version: avoid_string_substring v3

---

## Summary

The length is guaranteed by `toIso8601String()` or an earlier `.where` length filter.

---

## Attribution Evidence

```bash
grep -rn "'avoid_string_substring'" lib/src/rules/
# lib/src/rules/code_quality/code_quality_avoid_rules.dart:1341
```

---

## Reproducer

```dart
String a(DateTime d) => d.toIso8601String().substring(0, 10); // OK
Iterable<String> b(List<String> s) =>
    s.where((x) => x.length >= 3).map((x) => x.substring(0, 3)); // OK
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

A preceding `.where` guard and the minimum ISO 8601 length are not considered.

---

## Suggested Fix

Credit both.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/service/analytics/analytics_activity_parameters.dart:113
- lib/service/app_search/providers/harry_potter_search_provider.dart:114
- lib/service/app_search/providers/public_figure_search_provider.dart:128

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Literal indices are accepted within the 23-character `DateTime.toIso8601String()` minimum, or within the length proven by a preceding `.where((x) => x.length >= N)` (rule v4).
