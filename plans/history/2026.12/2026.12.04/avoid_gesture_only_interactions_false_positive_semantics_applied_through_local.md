# BUG: `avoid_gesture_only_interactions` — a Semantics wrapper applied through a local variable is not followed

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_gesture_only_interactions`, `require_button_semantics`
File: `lib/src/rules/ui/accessibility_rules.dart` (line ~750)
Severity: False positive
Rule version: avoid_gesture_only_interactions v6, require_button_semantics v2

---

## Summary

The detector sets `excludeFromSemantics: true` on purpose. An outer `Semantics` exposes the long press.

---

## Attribution Evidence

```bash
grep -rn "'avoid_gesture_only_interactions'" lib/src/rules/
# lib/src/rules/ui/accessibility_rules.dart:750
grep -rn "'require_button_semantics'" lib/src/rules/
# lib/src/rules/ui/accessibility_rules.dart:1980
```

---

## Reproducer

```dart
Widget f(Widget child, VoidCallback onLong) {
  final Widget detector = GestureDetector(
    excludeFromSemantics: true,
    onLongPress: onLong,
    child: child,
  ); // OK, reported today
  return Semantics(onLongPress: onLong, child: detector);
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

Only syntactic ancestors are inspected.

---

## Suggested Fix

Skip detectors with `excludeFromSemantics: true`, or follow the local into the `Semantics` child.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/primitive/animation/common_drag_event.dart:164

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Both rules follow a local (including through further locals) into the wrapping `Semantics`; every read must be wrapped. `require_button_semantics` also accepts an `excludeFromSemantics: true`, long-press-only detector under `Semantics(onLongPress:)`. `excludeFromSemantics: true` alone is not skipped. Tests: `test/rules/ui/accessibility_layout_false_positive_resolved_test.dart`.
