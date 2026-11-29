# BUG: `avoid_expanded_outside_flex` — Reports Flexible/Expanded inside a custom widget that always builds a Column

**Status: Fixed**

Created: 2026-11-28
Rule: `avoid_expanded_outside_flex`
File: `lib/src/rules/widget/widget_layout_flex_scroll_rules.dart` (line ~2078, walk-up from ~2093)
Severity: False positive (reported as ERROR)
Rule version: v7 | Since: v2.3.10 | Updated: v4.13.0
Seen on: saropa_lints 17.10.2

---

## Summary

An `Expanded` / `Flexible` in the `children` list of a custom widget that forwards those children into a real `Column` is reported. The rule treats only the literal names `Row`, `Column` and `Flex` as flex parents.

---

## Attribution Evidence

```bash
grep -rn "'avoid_expanded_outside_flex'" lib/src/rules/
# lib/src/rules/widget/widget_layout_flex_scroll_rules.dart:2061:    'avoid_expanded_outside_flex',
```

**Rule class:** `AvoidExpandedOutsideFlexRule` — registered at `lib/saropa_lints.dart:1835`

---

## Reproducer

```dart
class MyColumn extends StatelessWidget {
  const MyColumn.centerMin({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: children);
}

class Example extends StatelessWidget {
  const Example({super.key});

  @override
  Widget build(BuildContext context) {
    return MyColumn.centerMin(
      children: <Widget>[
        Flexible(child: Text('a')), // LINT — should NOT lint
      ],
    );
  }
}
```

**Frequency:** Always, when no literal `Row` / `Column` / `Flex` ancestor, variable declaration or builder callback ends the walk first.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic. The `Flexible` is a direct child of a `Column` at runtime. |
| **Actual** | `[avoid_expanded_outside_flex] ...` reported on the `Flexible` constructor name. |

---

## Root Cause

`_flexTypes` is `{'Row', 'Column', 'Flex'}` and is matched against `constructorName.type.name.lexeme` only. A wrapper such as `MyColumn` is not in the set and is not in `_isNonFlexContainer` either, so the walk continues to the enclosing `build` method with `passedThroughWidget == true`, and the node is reported.

---

## Suggested Fix

When the walk reaches an `InstanceCreationExpression` whose `children` argument holds the flex child and whose type is neither a known flex nor a known non-flex widget, do not report unless the widget is provably not a flex. Options:

1. Report only when the first widget ancestor is a known non-flex widget.
2. Resolve the custom widget's `build` and accept it when it passes its `children` to `Row` / `Column` / `Flex`.

Workaround downstream: `// ignore: saropa_lints/avoid_expanded_outside_flex` above the `Flexible` / `Expanded` line.

---

## Fixture Gap

`example/lib/widget_layout/avoid_expanded_outside_flex_fixture.dart` should include:

1. `Flexible` in the `children` of a custom widget that builds a `Column` — expect NO lint
2. The same through a named constructor (`MyColumn.centerMin`) — expect NO lint

---

## Additional Case

`contacts`, `lib/components/connection/group_share_picker.dart:192`: `Flexible` listed in the `children` of `CommonColumn.startMin`, which always builds a real `Column`. Still reported as ERROR `{v7}` with saropa_lints 17.10.2. The rule source in the working tree (`{v8}`, `_mayForwardChildrenToFlex`) exempts this shape by source reading; the change is listed under 17.11.0, Unreleased. No downstream ignore was added at this site.

---

## Changes Made

---

## Tests Added

---

## Commits

---

## Finish Report (2026-11-29)

### Root cause

The rule matched only the literal parent names `Row`, `Column` and `Flex`, so a custom widget forwarding `children` to a flex ended in a report at the enclosing `build`.

### Change

The nearest widget above the flex child exempts it when the child is listed in that widget's `children` argument, separated only by list literals, spreads, collection `if`/`for`, conditionals and parentheses, and the first Flutter SDK class on the widget's superclass chain is `Widget`, `StatelessWidget`, `StatefulWidget`, `Row`, `Column` or `Flex` (or there is none). Subclasses of other SDK widgets such as `class TagWrap extends Wrap`, and children passed through a helper call or extension method, are reported. Rule version v7 to v8.

### Known limits

- A custom widget that builds a non-flex layout from its `children` is no longer reported; the rule does not inspect the widget's `build`.
- Switch expressions, null-aware elements and calls such as `.toList()` between the child and `children` are not exempt.
- Custom subclasses of `RenderObjectWidget` families are reported.
- The sibling rule `avoid_flexible_outside_flex` still reports `Expanded` and `Flexible` inside custom wrappers.
- The example fixture's `expect_lint` lines were not executed against the rule; behavior is covered by the resolved tests with a stub `package:flutter`.

### Tests

`dart test test/integrity test/report/progress_tracker_max_issues_test.dart test/rules/architecture/prefer_static_method_resolved_test.dart test/rules/architecture/structure_rules_test.dart test/rules/code_quality/batch_fp_fixes_2026_10_29_test.dart test/rules/review_findings_resolved_test.dart test/rules/widget/avoid_expanded_outside_flex_custom_wrapper_test.dart test/rules/widget/widget_layout_rules_test.dart test/rules/widget/widget_lifecycle_rules_test.dart test/scan/rule_quick_fix_presence_test.dart`: 3378 passed, 0 failed.

### Analyze

`dart analyze` was not run: free physical RAM was below the 4 GB floor (2.05 GB and 2.67 GB at the two checks).

## Hardening (2026-11-29)

This section supersedes the Analyze section and the note about unexecuted `expect_lint` lines.

- Resolved scan (`--resolve --tier pedantic`) of the example fixture: the single `expect_lint` line matched, with no other `avoid_expanded_outside_flex` diagnostic.
- Resolved scan of a throwaway project against the installed Flutter SDK. Not reported: forwarding `Column` wrapper, SDK `Column`, `Row` subclass, wrapper building a `Wrap`. Reported: `class TagWrap extends Wrap`, `Expanded` passed through a helper inside wrapper `children`, `Wrap`, `Stack`, custom `MultiChildRenderObjectWidget` creating a `RenderFlex`.
- The same project under the previous rule also reported the forwarding wrapper, the `Row` subclass and the `Wrap`-building wrapper.
- `Column(children: [Wrap(children: [Expanded()])])` is reported by neither version: the walk accepts any flex ancestor.
- Against the previous rule code, 5 tests in the custom-wrapper test file failed (all in `not reported`); the `still reported` tests passed.
- Added tests: `Flex` subclass (exempt), custom `RenderObjectWidget` subclass and `InheritedWidget` subclass (reported).
- Wrapper `build` inspection is recorded in `plans/deferred/avoid_expanded_outside_flex_inspect_wrapper_build.md`.

`dart test` over the files listed under Tests above: 3384 passed, 0 failed. `dart analyze --fatal-infos`: no issues (15 GB free RAM at the check).
