# BUG: `avoid_stack_without_positioned` — Flags the only non-positioned child that sizes the Stack

**Status: Fixed (rule v3)**

Created: 2026-11-30
Rule: `avoid_stack_without_positioned`
File: `lib/src/rules/widget/widget_layout_constraints_rules.dart` (line ~4899)
Severity: False positive
Rule version: v2

---

## Summary

A Stack whose first child is `Positioned.fill` (a painted background) and whose only non-positioned child comes second is reported. That second child is what gives the Stack its size. It cannot be wrapped in `Positioned`.

---

## Attribution Evidence

```
$ python scripts/checks/check_report_attribution.py avoid_stack_without_positioned
OK    avoid_stack_without_positioned: defined at lib/src/rules/widget/widget_layout_constraints_rules.dart:4899
```

---

## Reproducer

```dart
Stack(
  children: <Widget>[
    const Positioned.fill(child: ColoredBox(color: Color(0xFF000000))),
    Builder(builder: (_) => const Text('sizes the stack')), // LINT, should be OK
  ],
)

Stack(
  children: <Widget>[
    const Text('base'),
    const Text('overlay'), // LINT: two non-positioned children
  ],
)
```

## Expected vs Actual

Expected: no diagnostic when exactly one child is non-positioned and every other child is `Positioned`. Actual: the sole non-positioned child is reported because it is not at index 0.

## AST Context

`InstanceCreationExpression(Stack) > NamedArgument(children) > ListLiteral > InstanceCreationExpression(child at index 1)`

## Root Cause

`runWithReporter` assumes the sizing child is at index 0 and checks every later element. Paint order forces a background to be first, so the sizing child is later.

## Suggested Fix

Skip reporting when every other element of the list is a `Positioned` / `PositionedDirectional` / `AnimatedPositioned` construction.

## Fixture Gap

No fixture with a `Positioned.fill` first child followed by one non-positioned child.

## Environment

saropa_lints 17.13.0, Flutter widget file, Windows.

---

## Resolution

Verified: the loop checked every child from index 1, so a sole non-positioned child after a `Positioned.fill` background was reported. Wrapping it in `Positioned` would leave the Stack with no sizing child.

Fix (rule v3): the rule now returns when fewer than two list entries can be non-positioned. An entry counts as positioned only when it is visibly a `Positioned`-family construction, including through `if`/`else`, `for` and ternary branches. Variables, helper calls and spreads count as non-positioned, so they never hide a report. Two non-positioned children still fire.

Corrections to the report:
- Suggested set omitted `AnimatedPositionedDirectional`, `PositionedTransition` and `RelativePositionedTransition`; all are positioned parent data and are now included (shared top-level `_stackPositionedTypes`, also used by the clip-behavior rule).
- `Align`/`Center` stay exempt from reporting but do not count as positioned for the sizing check.
- The class doc comment above the rule was IconButton's; replaced with the correct Stack doc.

Tests: `test/rules/widget/widget_layout_fp_test.dart` (2 silent, 3 still-firing cases). Fixture: `example/lib/widget_layout/avoid_stack_without_positioned_fixture.dart`.
Limit: a positioned widget returned from a helper method is not recognized.
