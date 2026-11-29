# BUG: `avoid_motion_without_reduce` — false positive on a gated Transition inside an extension

**Status: Fixed**

Created: 2026-11-29
Rule: `avoid_motion_without_reduce`
File: `lib/src/rules/ui/accessibility_rules.dart` (line ~3616)
Severity: False positive
Rule version: v2

---

## Summary

A `*Transition` widget built in an extension method is reported even when the same method reads the reduced-motion preference. The same code inside a class is not reported.

---

## Attribution Evidence

```
$ python scripts/checks/check_report_attribution.py avoid_motion_without_reduce
OK    avoid_motion_without_reduce: defined at lib/src/rules/ui/accessibility_rules.dart:3565
```

**Rule class:** `AvoidMotionWithoutReduceRule`

---

## Reproducer

```dart
extension FadeView on MyWidget {
  Widget buildFade(BuildContext context, Animation<double> progress) {
    final double t = MediaQuery.disableAnimationsOf(context) ? 1.0 : progress.value;
    return FadeTransition( // LINT today, should be OK
      opacity: AlwaysStoppedAnimation<double>(t),
      child: const SizedBox(),
    );
  }
}
```

**Frequency:** Always, for extensions. By the same code path, also mixins and top-level functions (read from source, not run).

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | `[avoid_motion_without_reduce] Animation should respect disableAnimations preference.` |

---

## AST Context

```
ExtensionDeclaration (FadeView)
  └─ MethodDeclaration (buildFade)
      └─ Block
          └─ ReturnStatement
              └─ InstanceCreationExpression (FadeTransition)  <- reported here
```

---

## Root Cause

The `Transition` branch searches for a reduced-motion identifier only in `node.thisOrAncestorOfType<ClassDeclaration>()`. Inside an extension that is null, so the search is skipped and the node is reported.

---

## Suggested Fix

Search the nearest enclosing declaration: class, mixin, extension, enum, or top-level function.

---

## Fixture Gap

1. Gated `FadeTransition` in an extension method: expect NO lint
2. Gated `FadeTransition` in a mixin method: expect NO lint
3. Ungated `FadeTransition` in an extension method: expect LINT

---

## Environment

- saropa_lints version: 17.10.2
- Dart SDK version: 3.14.0
- Triggering project/file: `lib/components/chart/people_graph/people_graph_canvas_focus.dart`

---

## Finish Report (2026-11-29)

**Root cause.** The `*Transition` branch of `AvoidMotionWithoutReduceRule` searched for a reduced-motion identifier only inside `thisOrAncestorOfType<ClassDeclaration>()`. In an extension, mixin, enum, extension type or top-level function that is null, so the search was skipped.

**Change.** `lib/src/rules/ui/accessibility_rules.dart` searches the enclosing top-level declaration (the ancestor whose parent is the compilation unit). Rule version v3.

**Tests.** `test/rules/ui/avoid_motion_without_reduce_resolved_test.dart` and extension, mixin and top-level cases in `example/lib/accessibility/avoid_motion_without_reduce_fixture.dart`. Both pass in the targeted run (2928 tests including `test/integrity`). A resolved scan of the fixture confirms the new cases.

**Known limits.** The search covers the whole declaration, so a guard in one method excuses ungated transitions in other methods of the same declaration. A resolved scan reports the pre-existing `_bad24` case one line below its `expect_lint` expectation.

**Analyze.** `dart analyze --fatal-infos`: no issues.
