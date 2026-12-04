# BUG: `prefer_late_final` — a late field assigned at one site inside a repeated method is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `prefer_late_final`
File: `lib/src/rules/code_quality/code_quality_variables_rules.dart` (line ~3628)
Severity: False positive (the quick fix causes a crash)
Rule version: prefer_late_final v3

---

## Summary

The single assignment site runs again on every size change. Applying the quick fix crashes at run time with a LateInitializationError.

---

## Attribution Evidence

```bash
grep -rn "'prefer_late_final'" lib/src/rules/
# lib/src/rules/code_quality/code_quality_variables_rules.dart:3628
```

---

## Reproducer

```dart
class P {
  late int _bar; // OK
  int? _size;
  void paint(int size) {
    if (size != _size) { _size = size; _bar = size; }
  }
}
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

Assignment sites are counted, not executions.

---

## Suggested Fix

Report only when the sole assignment is in an initializer, a constructor or `initState`.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/weather/glyph/weather_cloud_precip_painters.dart:37

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Reported only when the single assignment is an inline initializer or sits in a constructor or `initState`, outside any loop or closure (rule v4). The old BAD fixture and tear-off test that assigned in `init()` / `load()` now use `initState`.
