# BUG: `avoid_opacity_misuse` — any ternary opacity is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_opacity_misuse`
File: `lib/src/rules/widget/widget_layout_constraints_rules.dart` (line ~3324)
Severity: False positive
Rule version: avoid_opacity_misuse v6

---

## Summary

One value is driven every frame. One reserves space statically. `AnimatedOpacity` is wrong for both.

---

## Attribution Evidence

```bash
grep -rn "'avoid_opacity_misuse'" lib/src/rules/
# lib/src/rules/widget/widget_layout_constraints_rules.dart:3324
```

---

## Reproducer

```dart
Widget f(bool shown, Widget c) => Opacity(opacity: shown ? 1 : 0, child: c); // OK as a static reservation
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

The ternary shape alone triggers the report.

---

## Suggested Fix

Report only when a state change toggles the value and no animation drives the rebuild.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/splash/spin_and_settle_splash.dart:270
- lib/components/weather/weather_day_view.dart:243

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed for both triggering sites (v7): values computed from builder data, ternaries under `AnimatedBuilder`/`TweenAnimationBuilder`, and `x == null ? 0 : 1` over a child rendering `x ?? fallback`.

Not changed: the reproducer `shown ? 1 : 0` over a plain bool still reports. Nothing in that code distinguishes it from a state toggle.

Tests: `test/rules/widget/widget_downstream_fp_batch_test.dart`.
