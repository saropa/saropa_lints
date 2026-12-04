# BUG: `avoid_motion_without_reduce` — early return, pass-through wrapper and gesture-driven size are reported

**Status: Closed: partly fixed, remainder declined**

Created: 2026-12-04
Rule: `avoid_motion_without_reduce`
File: `lib/src/rules/ui/accessibility_rules.dart` (line ~3565)
Severity: False positive
Rule version: avoid_motion_without_reduce v3

---

## Summary

Three sites already respect Reduce Motion or have no timed motion.

---

## Attribution Evidence

```bash
grep -rn "'avoid_motion_without_reduce'" lib/src/rules/
# lib/src/rules/ui/accessibility_rules.dart:3565
```

---

## Reproducer

```dart
Widget f(bool reduce, Duration d, Widget child) {
  if (reduce) return child;
  return AnimatedSize(duration: d, child: child); // OK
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

A preceding early return is not credited. A wrapper that returns the child for zero duration is not recognized. A pull-controller-driven size has no autonomous motion.

---

## Suggested Fix

Credit an early return under a reduce-motion test, caller-supplied durations with a zero pass-through, and controller-driven values.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/main_layout/grid_menu/grid_menu_all_destinations.dart:75
- lib/components/primitive/animation/common_animated_size.dart:29
- lib/components/primitive/refresh/src/positioned_indicator_container.dart:85

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed: a preceding early return under a positive reduce-motion name test, and `if (duration == Duration.zero) return child;` for the same duration. A condition named only `reduce` (as in the reproducer) is not recognized.

Open: the pull-controller-driven `SlideTransition` (positioned_indicator_container.dart). The source of an `Animation` cannot be established from the syntax tree, and the controller also animates on its own after release. Tests: `test/rules/ui/accessibility_layout_false_positive_resolved_test.dart`.

---

## Closing note (2026-12-04)

Fixed: an early return under a `bool` read named exactly `reduce` (variable or property). The Iterable `reduce` method, non-bool members and negated or `&&` forms still report. This supersedes the "not recognized" sentence above.

Declined: the pull-controller-driven `SlideTransition`. The source of an `Animation` cannot be established from the syntax tree and the controller animates on its own after release, so the case keeps reporting.
