# BUG: `prefer_correct_callback_field_name` — False positive on `ComputeCallback` work-function fields

**Status: Closed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `prefer_correct_callback_field_name`
File: `lib/src/rules/core/naming_style_rules.dart` (line ~1349)
Severity: False positive — Low (stylistic opt-in rule; forces an `// ignore:` or a misleading `on` name)
Rule version: v6 | Since: v0.1.4 | Updated: v4.13.0

---

## Summary

The rule treats any field or constructor parameter whose type contains the substring `Callback` as an event handler. Flutter's `ComputeCallback<M, R>` (`typedef ComputeCallback<M, R> = FutureOr<R> Function(M message)`, from `package:flutter/foundation.dart`) is the work function passed to `compute()`, not an event callback, so it gets flagged. Renaming it to `onCompute` would make the name wrong.

The v6 narrowing (`plans/history/2026.06/2026.06.10/prefer_correct_callback_field_name_false_positive_non_callback_function_fields.md`) fixed bare `Function` types. It did not cover typedefs that have `Callback` in their name but do not describe events.

Found by reading the source only. The plugin was not run.

---

## Attribution Evidence

```bash
grep -rn "'prefer_correct_callback_field_name'" lib/src/rules/
# lib/src/rules/core/naming_style_rules.dart:1421:    'prefer_correct_callback_field_name',
```

**Emitter registration:** `lib/src/rules/core/naming_style_rules.dart:1421`
**Rule class:** `PreferCorrectCallbackFieldNameRule` (`naming_style_rules.dart:1349`), registered at `lib/saropa_lints.dart:549`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
import 'package:flutter/foundation.dart';

class Worker<I, O> {
  Worker(this.computeFunction);

  // LINT, but should NOT lint: a work function for compute(), not an event handler.
  final ComputeCallback<I, O> computeFunction;
}

// Must keep linting:
class Button {
  Button(this.tap);
  final VoidCallback tap; // LINT (event callback without `on`), correct
}

class Field {
  Field(this.changed);
  final ValueChanged<String> changed; // LINT, correct
}
```

**Frequency:** Always, for a field or constructor parameter typed `ComputeCallback<...>` whose name lacks an `on` prefix and a role suffix.

Seen in a downstream utilities package (a stream transformer that runs each event through `compute()`).

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic on `ComputeCallback` fields/params; `VoidCallback`/`ValueChanged` fields without `on` still lint |
| **Actual** | `[prefer_correct_callback_field_name] Using onXxx naming for callback fields is a Dart API convention. ...` on `computeFunction` |

---

## AST Context

```
ClassDeclaration (Worker)
  └─ FieldDeclaration
      └─ VariableDeclarationList (type: NamedType ComputeCallback<I, O>)
          └─ VariableDeclaration (computeFunction)  ← reported (atToken name)
```

---

## Root Cause

- `_isEventCallbackType` (`naming_style_rules.dart:1383-1387`) returns `typeStr.contains('Callback') || ...` on the type's source text. `ComputeCallback<I, O>` contains `Callback`, so it counts as an event type.
- `_hasNonCallbackNameRole` (`naming_style_rules.dart:1391-1397`) exempts only the role suffixes in `_nonCallbackNameRoles` (lines 1358-1368: builder, validator, getter, setter, factory, provider, predicate, comparator, selector). `computeFunction` matches none of them.
- The field path (line 1441) and the constructor-parameter path (line 1474) share the same predicate, so both report.

The same substring match also catches other non-event typedefs, e.g. `ErrorCallback` / `ZoneCallback`. This report is limited to `ComputeCallback`, which is confirmed.

---

## Suggested Fix

In `_isEventCallbackType`, exclude known non-event typedefs before the substring test. At minimum, add a denylist containing `ComputeCallback`. A sturdier option is to resolve the type alias element (`NamedType.element`) and match an allowlist of event-callback typedefs (`VoidCallback`, `GestureTapCallback`, `AsyncCallback`, `ValueChanged`, `ValueSetter`, ...) by name and library instead of by substring.

---

## Fixture Gap

`example/lib/naming_style/prefer_correct_callback_field_name_fixture.dart` should add:

1. `final ComputeCallback<int, int> computeFunction;`: expect NO lint
2. Constructor parameter `ComputeCallback<int, int> work`: expect NO lint
3. Existing `VoidCallback tap;` (line 113): expect LINT (keep)
4. `final ValueChanged<String> changed;`: expect LINT

---

## Changes Made

_Not yet. Open report._

---

## Tests Added

_Not yet. Open report._

---

## Commits

_Not yet. Open report._

---

## Environment

- saropa_lints version: 17.9.0. Local source at 17.13.0 is unchanged for this rule: `git diff v17.9.0 HEAD -- lib/src/rules/core/naming_style_rules.dart` is empty.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package
- Found by reading the rule source only. The plugin was not run against the reproducer.

---

## Resolution (2026-12-01)

Verdict: confirmed, fixed (rule v7). `ComputeCallback` is stripped (word-boundary regex) from the type text before the `Callback`/`ValueChanged`/`ValueSetter` substring test in `_isEventCallbackType`, so prefixed, nullable and `List<...>` spellings are also exempt. The suggested element/allowlist resolution was not adopted: it would stop flagging user-defined callback typedefs and the rule runs on unresolved ASTs. `ErrorCallback`/`ZoneCallback` were not confirmed in this report and were left unchanged.

- Tests: `test/rules/core/naming_style_rules_test.dart` (`prefer_correct_callback_field_name behavior`): ComputeCallback field/param silent; `VoidCallback tap`, `ValueChanged changed`, `OnComputeCallback finished` still flagged.
- Fixture: `example/lib/naming_style/prefer_correct_callback_field_name_fixture.dart`.
