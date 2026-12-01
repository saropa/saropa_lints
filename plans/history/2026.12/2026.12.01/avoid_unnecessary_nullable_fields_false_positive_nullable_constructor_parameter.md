# BUG: `avoid_unnecessary_nullable_fields` — False positive when a nullable field is set from a `this.x` constructor parameter

**Status: Closed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `avoid_unnecessary_nullable_fields`
File: `lib/src/rules/code_quality/code_quality_variables_rules.dart` (line ~2048)
Severity: False positive — High (fires on the standard `const C(this.x); final T? x;` pattern, even when callers pass null)
Rule version: v4 | Since: v0.1.4 | Updated: v4.13.0

---

## Summary

A field initialized by a field-formal parameter (`this.remaining`) is recorded as "constructor-initialized" but never as "may be null". The rule therefore reports it as always non-null, although the parameter's type is the field's nullable type and callers can (and do) pass `null`. The message's claim "always assigned a non-null value across all constructors" is never checked for this path.

Related, closed, and not covering this path: `plans/history/2026.11/2026.11.20/avoid_unnecessary_nullable_fields_false_positive_conditional_null_initializer.md`. That fix added `_initializerMayBeNull` for `ConstructorFieldInitializer` only.

Found by reading the source only. The plugin was not run.

---

## Attribution Evidence

```bash
grep -rn "'avoid_unnecessary_nullable_fields'" lib/src/rules/
# lib/src/rules/code_quality/code_quality_variables_rules.dart:2068:    'avoid_unnecessary_nullable_fields',
```

**Emitter registration:** `lib/src/rules/code_quality/code_quality_variables_rules.dart:2068`
**Rule class:** `AvoidUnnecessaryNullableFieldsRule` (`code_quality_variables_rules.dart:2048`), registered at `lib/saropa_lints.dart:691`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
class Result {
  const Result(this.content, this.remaining);

  final String content;

  final String? remaining; // LINT, but should NOT lint
}

final Result a = Result('x', null); // null is passed
final Result b = Result('x', 'rest');

class Named {
  Named({this.label});
  final String? label; // LINT, but should NOT lint (optional, defaults to null)
}

// Must keep linting:
class AlwaysSet {
  AlwaysSet(String n) : name = n; // non-null initializer expression
  String? name; // LINT, correct (existing fixture _bad203_Foo)
}

class ExplicitNonNullFormal {
  ExplicitNonNullFormal(String this.name); // formal explicitly non-nullable
  final String? name; // LINT, correct
}
```

**Frequency:** Always, for a nullable field whose only constructor initialization is an untyped (or nullable-typed) `this.x` parameter and that has no `x = null` in a method.

Seen in a downstream utilities package (a small value class returned by a string-between helper that builds `Result(content, null)` when nothing remains).

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic when the field-formal parameter's type is nullable or it is an optional parameter without a non-null default |
| **Actual** | `[avoid_unnecessary_nullable_fields] Nullable field is always assigned a non-null value across all constructors and assignment sites. ...` on `remaining` / `label` |

---

## AST Context

```
ClassDeclaration (Result)
  ├─ ConstructorDeclaration (Result)
  │   └─ FormalParameterList
  │       └─ FieldFormalParameter (this.remaining)  ← adds to constructorInitializedFields only
  └─ FieldDeclaration
      └─ VariableDeclaration (remaining, String?)  ← reported (atToken name)
```

---

## Root Cause

- `runWithReporter` (`code_quality_variables_rules.dart:2076-2145`), constructor loop at lines 2107-2128:
  - For `FieldFormalParameter` (lines 2109-2113) it only does `constructorInitializedFields.add(param.name.lexeme)`. It never checks whether the parameter can be null.
  - For `ConstructorFieldInitializer` (lines 2114-2125) it does call `_initializerMayBeNull` (line 2154) and adds to `assignedNullFields`.
- The report condition (lines 2139-2142) is `constructorInitializedFields.contains && !assignedNullFields.contains`, so a `this.x` field with a nullable type is always reported unless some method assigns literal `null`.
- Optional field formals (`{this.label}` / `[this.label]`) have an implicit null default and are not considered either.
- Comments in another rule in this file (lines 1668-1673) say `param is FieldFormalParameter` matches `required this.x` named params in the AST version in use, so named field formals reach line 2110 too. Not verified by running the plugin.

---

## Suggested Fix

In the constructor-parameter loop, for a `FieldFormalParameter`, add the field to `assignedNullFields` when any of these holds:

1. `param.declaredFragment?.element.type.nullabilitySuffix == NullabilitySuffix.question`. With no explicit type the parameter inherits the field's nullable type.
2. The parameter is optional and has no default value, or its default is a `NullLiteral`.

Keep reporting when the field formal has an explicit non-nullable type (`String this.name`).

---

## Fixture Gap

`example/lib/code_quality/avoid_unnecessary_nullable_fields_fixture.dart` should add:

1. `const R(this.x); final String? x;`: expect NO lint
2. `R({this.x}); final String? x;`: expect NO lint
3. `R([this.x]); final String? x;`: expect NO lint
4. `R(String this.x); final String? x;`: expect LINT
5. Existing `_bad203_Foo` (`name = n` with non-null `n`): expect LINT (keep)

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

- saropa_lints version: 17.9.0. Local source at 17.13.0 is unchanged for this rule: `git diff v17.9.0 HEAD -- lib/src/rules/code_quality/code_quality_variables_rules.dart` is empty.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package
- Found by reading the rule source only. The plugin was not run against the reproducer.

---

## Resolution (2026-12-01) - fixed

Claim confirmed by reading the code and by the new tests. Fix (rule v5): a `this.x` formal whose resolved type is nullable (untyped formals inherit the field's type) now counts as possibly null. Suggested condition 2 (optional without default) is subsumed: an optional formal without a default must already have a nullable type. Explicit `String this.x` still fires; unresolved element is treated as nullable.

Not covered, separate issue: a class with one constructor initializing the field non-null and another constructor not initializing it is still reported although the field is null on the second path.

Tests: `test/rules/code_quality/late_final_and_nullable_field_constructor_fp_test.dart`; fixture `example/lib/code_quality/avoid_unnecessary_nullable_fields_fixture.dart`.
