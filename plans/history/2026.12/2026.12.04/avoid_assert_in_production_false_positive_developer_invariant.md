# BUG: `avoid_assert_in_production` — a developer invariant is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_assert_in_production`
File: `lib/src/rules/flow/error_handling_rules.dart` (line ~2722)
Severity: False positive
Rule version: avoid_assert_in_production v2

---

## Summary

The assert checks a fixed action count. It is not input validation.

---

## Attribution Evidence

```bash
grep -rn "'avoid_assert_in_production'" lib/src/rules/
# lib/src/rules/flow/error_handling_rules.dart:2722
```

---

## Reproducer

```dart
Widget f(List<Widget> actions) { assert(actions.length == 4); return Row(children: actions); } // OK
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

Invariants and input validation are not distinguished.

---

## Suggested Fix

Skip asserts over values fixed in the same library.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/youtube/youtube_video_list_widget.dart:178

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Fixed for the downstream shape. The reproducer above is wrong: `actions` there is a parameter, so a caller controls its length, and it still reports. Skipped: a constant compared with the length of a list built by a list literal in the same file, directly or via a private function (`lib/src/library_fixed_length_utils.dart`). Tests: `test/rules/caller_and_cache_false_positive_test.dart`.
