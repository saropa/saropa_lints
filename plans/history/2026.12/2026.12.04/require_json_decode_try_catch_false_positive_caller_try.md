# BUG: `require_json_decode_try_catch` — a private decoder whose only caller wraps it in try is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `require_json_decode_try_catch`
File: `lib/src/rules/data/json_datetime_rules.dart` (line ~61)
Severity: False positive
Rule version: require_json_decode_try_catch v2

---

## Summary

The decode is covered by the single caller.

---

## Attribution Evidence

```bash
grep -rn "'require_json_decode_try_catch'" lib/src/rules/
# lib/src/rules/data/json_datetime_rules.dart:61
```

---

## Reproducer

```dart
Object? safe(String s) { try { return _d(s); } on Object { return null; } }
Object? _d(String s) => jsonDecode(s); // OK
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

Only syntactic `try` ancestors are inspected.

---

## Suggested Fix

For a private function, accept when every same-library call site is inside a `try`.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/service/analytics/analytics_activity_parameters.dart:119

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Fixed. A decode in a private or local function is skipped when every caller chain in the library handles the error (`lib/src/guarded_caller_utils.dart`). Tests: `test/rules/caller_and_cache_false_positive_test.dart`.
