# BUG: `avoid_gesture_only_interactions` — an empty onTap that only absorbs taps is treated as a button

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_gesture_only_interactions`, `require_focus_indicator`, `require_hover_states`, `prefer_cursor_for_buttons`
File: `lib/src/rules/ui/accessibility_rules.dart` (line ~750)
Severity: False positive
Rule version: avoid_gesture_only_interactions v6, require_focus_indicator v4, require_hover_states v6, prefer_cursor_for_buttons v6

---

## Summary

Four accessibility and desktop rules report a detector whose empty `onTap` only stops taps passing through.

---

## Attribution Evidence

```bash
grep -rn "'avoid_gesture_only_interactions'" lib/src/rules/
# lib/src/rules/ui/accessibility_rules.dart:750
grep -rn "'require_focus_indicator'" lib/src/rules/
# lib/src/rules/ui/accessibility_rules.dart:3212
grep -rn "'require_hover_states'" lib/src/rules/
# lib/src/rules/widget/widget_patterns_require_rules.dart:541
grep -rn "'prefer_cursor_for_buttons'" lib/src/rules/
# lib/src/rules/widget/widget_patterns_avoid_prefer_rules.dart:4165
```

---

## Reproducer

```dart
Widget f(Widget child) => GestureDetector(onTap: () {}, child: child); // OK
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

The rules do not check for an empty callback body.

---

## Suggested Fix

Skip a detector whose only callback is an empty function literal. One shared helper covers all four.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/tools/conversion/conversion_panel_widget.dart:368 (all four rules)

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Shared helper `isTapAbsorberOnly` (`lib/src/widget_ancestor_utils.dart`) skips detectors whose callbacks are all empty. Applied to the four listed rules and `require_button_semantics`. Tests: `test/rules/ui/accessibility_layout_false_positive_resolved_test.dart`.
