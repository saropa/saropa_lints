# BUG: `prefer_const_literals_to_create_immutables_widget_scoped` — a list with null-aware elements over locals is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `prefer_const_literals_to_create_immutables_widget_scoped`
File: `lib/src/rules/widget/widget_patterns_avoid_prefer_rules.dart` (line ~5532)
Severity: False positive
Rule version: prefer_const_literals_to_create_immutables_widget_scoped (no version tag)

---

## Summary

The list cannot be const.

---

## Attribution Evidence

```bash
grep -rn "'prefer_const_literals_to_create_immutables_widget_scoped'" lib/src/rules/
# lib/src/rules/widget/widget_patterns_avoid_prefer_rules.dart:5532
```

---

## Reproducer

```dart
Widget f(Widget? x) => Column(children: [?x]); // OK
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

`_allElementsConst` lets `NullAwareElement` through without checking its value.

---

## Suggested Fix

Check the const-ness of the `NullAwareElement` value.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Must Still Be Flagged

- [prefer_const_literals_to_create_immutables_fixture.dart:8-10](../example/lib/widget_patterns/prefer_const_literals_to_create_immutables_fixture.dart#L8): a non-const list of const widgets.

No local fixture covers a null-aware element. A null-aware element over a const value must stay reported:

```dart
// expect_lint: prefer_const_literals_to_create_immutables_widget_scoped
Widget badNullAware() => Column(children: [?const Text('a')]);
```

Verdicts come from reading the rule source. Not run.

---

## Triggering Sites (downstream app)

- lib/components/system/about/about_section_device_details.dart:375

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed. A null-aware element now counts as const only when its value is.

Tests: `test/rules/widget/widget_downstream_fp_batch_test.dart`.
