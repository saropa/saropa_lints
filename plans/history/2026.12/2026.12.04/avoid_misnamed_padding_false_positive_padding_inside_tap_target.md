# BUG: `avoid_misnamed_padding` — padding inside a tap target is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_misnamed_padding`
File: `lib/src/rules/widget/widget_layout_constraints_rules.dart` (line ~57)
Severity: False positive
Rule version: avoid_misnamed_padding v2

---

## Summary

The padding sits inside the ink well, so it enlarges the hit area and is real padding.

---

## Attribution Evidence

```bash
grep -rn "'avoid_misnamed_padding'" lib/src/rules/
# lib/src/rules/widget/widget_layout_constraints_rules.dart:57
```

---

## Reproducer

```dart
Widget f(EdgeInsets padding, Widget c) =>
    InkWell(onTap: () {}, child: Padding(padding: padding, child: c)); // OK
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

The enclosing tap target is not considered.

---

## Suggested Fix

Skip when the padding is applied inside an interactive widget.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/user/user_settings/preference_pro_locked_switch.dart:18

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed (v3). Padding built inside the `child:` of a widget with a non-null tap callback is skipped.

Tests: `test/rules/widget/widget_downstream_fp_batch_test.dart`.
