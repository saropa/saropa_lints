# BUG: `avoid_public_members_in_states` — false positive on `@override` fields that implement a mixin contract

**Status: Fixed**

Created: 2026-11-28
Rule: `avoid_public_members_in_states`
File: `lib/src/rules/widget/widget_lifecycle_rules.dart` (`_checkField`, line ~5285)
Severity: False positive
Rule version: v1

---

## Summary

A public `@override` field on a `State` subclass that implements an abstract getter declared by a mixin is reported. The field cannot be private: the mixin lives in another library. `_checkMethod` already exempts such overrides; `_checkField` does not.

---

## Attribution Evidence

```
python scripts/checks/check_report_attribution.py avoid_public_members_in_states
OK    avoid_public_members_in_states: defined at lib/src/rules/widget/widget_lifecycle_rules.dart:5151
```

**Rule class:** `AvoidPublicMembersInStatesRule`
**Diagnostic `source` / `owner` as seen in Problems panel:** `saropa_lints`

---

## Reproducer

```dart
// panels.dart
mixin Panels<T extends StatefulWidget> on State<T> {
  ScrollController get scrollController;
}

// screen.dart
class _ScreenState extends State<Screen> with Panels<Screen> {
  @override
  final ScrollController scrollController = ScrollController(); // LINT — should be OK

  int counter = 0; // LINT — correct

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
```

**Frequency:** Always

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic on the `@override` field |
| **Actual** | `[avoid_public_members_in_states]` reported on the field name |

---

## AST Context

```
ClassDeclaration (_ScreenState)
  └─ FieldDeclaration (metadata: @override)
      └─ VariableDeclarationList
          └─ VariableDeclaration (scrollController)  ← name token reported
```

---

## Root Cause

`_checkField` skips only static and underscore-prefixed fields. It never looks at `@override` or at where the overridden accessor is declared. `_checkMethod` has that logic (`_overridesUserStateBase`), so getters are exempt and the equivalent fields are not.

---

## Suggested Fix

In `_checkField`, for a field annotated `@override`, apply the same declarer test as `_checkMethod` to the field's induced getter: exempt when a mixin or SDK type declares it, report when only an app-defined `State` base class does.

---

## Fixture Gap

1. `@override` field implementing a mixin getter — expect NO lint
2. `@override` non-final field implementing a mixin getter and setter pair — expect NO lint
3. `@override` field overriding a member of an app-defined `State` base class — expect LINT

---

## Environment

- saropa_lints version: 17.9.1 (consumer pin); same `_checkField` logic in 17.10.2 source
- Triggering project/file: Flutter app, an event list screen composed from several `State` mixins

---

## Finish Report (2026-11-29)

### Root cause

`_checkField` skipped only static and underscore-prefixed fields. The `@override` origin test existed for methods and explicit getters but not for fields.

### Change

`_checkField` applies the same declarer test to the field's induced getter and setter (`_fieldOverridesUserStateBase`). A mixin or SDK declarer exempts the field; a member declared only by an app-defined `State` base class is still reported. Rule version v1 to v2.

### Known limits

- Overrides of members from an `implements` interface are still reported when only app-defined classes declare them (pre-existing, same as for methods).
- An `@override` whose origin cannot be resolved stays exempt.
- The example fixture's `expect_lint` lines were not executed against the rule; behavior is covered by the resolved tests.

### Tests

`dart test test/integrity test/report/progress_tracker_max_issues_test.dart test/rules/architecture/prefer_static_method_resolved_test.dart test/rules/architecture/structure_rules_test.dart test/rules/code_quality/batch_fp_fixes_2026_10_29_test.dart test/rules/review_findings_resolved_test.dart test/rules/widget/avoid_expanded_outside_flex_custom_wrapper_test.dart test/rules/widget/widget_layout_rules_test.dart test/rules/widget/widget_lifecycle_rules_test.dart test/scan/rule_quick_fix_presence_test.dart`: 3378 passed, 0 failed.

### Analyze

`dart analyze` was not run: free physical RAM was below the 4 GB floor (2.05 GB and 2.67 GB at the two checks).

## Hardening (2026-11-29)

This section supersedes the Analyze section and the note about unexecuted `expect_lint` lines.

- Resolved scan of the example fixture: all seven `expect_lint` lines matched, with no extra diagnostic.
- Resolved scan of a throwaway project against the installed Flutter SDK: the `@override` field implementing a mixin getter was not reported, the plain public field was. The previous rule reported both.
- Against the previous rule code, 4 tests in the override-origin group failed (three field-override cases and the plain-field-beside-override case).

`dart test` over the files listed under Tests above: 3384 passed, 0 failed. `dart analyze --fatal-infos`: no issues (15 GB free RAM at the check).
