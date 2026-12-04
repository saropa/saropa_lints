# BUG: `avoid_clip_path_in_animated_builder` — a circle reveal whose clip is the animated effect is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_clip_path_in_animated_builder`
File: `lib/src/rules/core/compound_performance_rules.dart` (line ~323)
Severity: False positive
Rule version: avoid_clip_path_in_animated_builder v1

---

## Summary

The animated clip is the effect and is dropped on completion.

---

## Attribution Evidence

```bash
grep -rn "'avoid_clip_path_in_animated_builder'" lib/src/rules/
# lib/src/rules/core/compound_performance_rules.dart:323
```

---

## Reproducer

```dart
Widget f(Animation<double> a, Widget c) => AnimatedBuilder(
  animation: a,
  builder: (_, __) => a.isCompleted ? c : ClipPath(clipper: Reveal(a.value), child: c), // OK
);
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

Neither the completion guard nor a value-dependent clipper is considered.

---

## Suggested Fix

Skip when the clipper depends on the animation value and the clip is removed on completion.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/primitive/dialog/common_dialog_transitions.dart:74

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Rule v2. Silent when the clipper reads the animation value and the clip is removed on completion; the project health gravity score applies the same exemption. The triggering file checked: no diagnostic. Regression tests: `test/rules/code_quality/batch_fp_fixes_2026_12_04_test.dart`.
