# BUG: `require_did_update_widget_check` — comparing new widget values with cached fields is not recognized

**Status: Fixed**

Created: 2026-12-04
Rule: `require_did_update_widget_check`
File: `lib/src/rules/architecture/lifecycle_rules.dart` (line ~318)
Severity: False positive
Rule version: require_did_update_widget_check v3

---

## Summary

`didUpdateWidget` compares `widget.x` with a cached state field.

---

## Attribution Evidence

```bash
grep -rn "'require_did_update_widget_check'" lib/src/rules/
# lib/src/rules/architecture/lifecycle_rules.dart:318
```

---

## Reproducer

```dart
void didUpdateWidget(W old) {
  super.didUpdateWidget(old);
  if (widget.value != _cached) _cached = widget.value; // OK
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

The rule looks for the old-widget parameter in the body.

---

## Suggested Fix

Accept a comparison of a `widget.` property against a field.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/tools/conversion/conversion_panel_widget.dart:693

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Rule v4. Comparing a `widget.` property with a mutable instance field (operator, `identical`, `listEquals`, `setEquals`, `mapEquals`) counts as a change check. The triggering file checked: no diagnostic. Regression tests: `test/rules/code_quality/batch_fp_fixes_2026_12_04_test.dart`.
