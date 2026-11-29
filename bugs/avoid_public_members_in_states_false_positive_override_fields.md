# BUG: `avoid_public_members_in_states` — false positive on `@override` fields that implement a mixin contract

**Status: Open**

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
