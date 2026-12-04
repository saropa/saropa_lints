# BUG: `avoid_ignoring_return_values` — an ignored removeObserver result is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_ignoring_return_values`
File: `lib/src/rules/code_quality/code_quality_avoid_rules.dart` (line ~4505)
Severity: False positive
Rule version: avoid_ignoring_return_values v3

---

## Summary

Ignoring the `removeObserver` result is idiomatic.

---

## Attribution Evidence

```bash
grep -rn "'avoid_ignoring_return_values'" lib/src/rules/
# lib/src/rules/code_quality/code_quality_avoid_rules.dart:4505
```

---

## Reproducer

```dart
void f(State s) { WidgetsBinding.instance.removeObserver(s); } // OK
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

The safe list holds `remove` but not `removeObserver`.

---

## Suggested Fix

Add `removeObserver`.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Must Still Be Flagged

- [avoid_ignoring_return_values_fixture.dart:8-11](../example/lib/code_quality/avoid_ignoring_return_values_fixture.dart#L8): a discarded `list.map(...)` result. `map` is not on the safe list, and adding `removeObserver` does not change that.

Verdicts come from reading the rule source. Not run.

---

## Triggering Sites (downstream app)

- lib/components/system/notification/notification_schedule_settings_section.dart:165
- lib/service/app_badge/circle_check_in_badge_refresher.dart:192

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

`removeObserver` added to the built-in safe-to-ignore list (rule v4).
