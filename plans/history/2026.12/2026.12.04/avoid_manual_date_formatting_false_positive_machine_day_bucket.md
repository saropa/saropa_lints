# BUG: `avoid_manual_date_formatting` — a machine day bucket for analytics is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_manual_date_formatting`
File: `lib/src/rules/ui/internationalization_rules.dart` (line ~1631)
Severity: False positive
Rule version: avoid_manual_date_formatting v3

---

## Summary

The string is a data key, never displayed.

---

## Attribution Evidence

```bash
grep -rn "'avoid_manual_date_formatting'" lib/src/rules/
# lib/src/rules/ui/internationalization_rules.dart:1631
```

---

## Reproducer

```dart
String bucket(DateTime d) => d.toIso8601String().substring(0, 10); // OK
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

Display use is not required for a report.

---

## Suggested Fix

Skip values that do not reach a UI sink.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/service/analytics/analytics_activity_parameters.dart:113

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

The existing key/cache/bucket name exemption now also covers `toIso8601String().substring(...)`. A UI-sink requirement was not adopted; an ISO slice with no key-like name is still reported. Tests: `test/rules/ui/accessibility_layout_false_positive_resolved_test.dart`.
