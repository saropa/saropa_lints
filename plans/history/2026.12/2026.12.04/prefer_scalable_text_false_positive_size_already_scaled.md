# BUG: `prefer_scalable_text` — a font size that already includes the user text scale is reported

**Status: Closed: partly fixed, remainder declined**

Created: 2026-12-04
Rule: `prefer_scalable_text`
File: `lib/src/rules/ui/accessibility_rules.dart` (line ~1878)
Severity: False positive
Rule version: prefer_scalable_text v2

---

## Summary

Scaling again would double the user setting.

---

## Attribution Evidence

```bash
grep -rn "'prefer_scalable_text'" lib/src/rules/
# lib/src/rules/ui/accessibility_rules.dart:1878
```

---

## Reproducer

```dart
Widget f(BuildContext c) {
  final px = MediaQuery.textScalerOf(c).scale(14);
  return Text('a', style: TextStyle(fontSize: px), textScaler: TextScaler.noScaling); // OK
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

The origin of the font size is not traced.

---

## Suggested Fix

Skip when the size derives from a `TextScaler.scale` call.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/primitive/text/auto_size_text_helpers.dart:232

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed: a `fontSize` traced to `TextScaler.scale` through `final` locals, arithmetic, conditionals and numeric methods.

Open: the triggering site (auto_size_text_helpers.dart) receives `fontSize` as a method parameter computed in another file, which the rule does not trace. Tests: `test/rules/ui/accessibility_layout_false_positive_resolved_test.dart`.

---

## Closing note (2026-12-04)

Declined: a `fontSize` received as a parameter computed in another file. The rule cannot see the callers, and trusting any parameter would silence real fixed sizes, so the case keeps reporting.
