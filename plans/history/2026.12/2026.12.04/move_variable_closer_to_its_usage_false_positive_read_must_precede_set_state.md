# BUG: `move_variable_closer_to_its_usage` — a value that must be read before setState is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `move_variable_closer_to_its_usage`
File: `lib/src/rules/code_quality/code_quality_variables_rules.dart` (line ~2637)
Severity: False positive
Rule version: move_variable_closer_to_its_usage v9

---

## Summary

Focus state must be captured before `setState` changes it.

---

## Attribution Evidence

```bash
grep -rn "'move_variable_closer_to_its_usage'" lib/src/rules/
# lib/src/rules/code_quality/code_quality_variables_rules.dart:2637
```

---

## Reproducer

```dart
void f() {
  final had = node.hasFocus; // OK
  setState(_collapse);
  if (had) other.requestFocus();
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

An intervening mutating call is not treated as an ordering barrier.

---

## Suggested Fix

Skip when `setState` lies between declaration and use.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/primitive/speed_dial/speed_dial_fab_widget.dart:236

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

A direct `setState` call between a state-reading declaration and its use now suppresses the report (rule v10). The reproducer as written has only one intervening statement, below the rule's threshold of three; tests use three.
