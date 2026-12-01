# BUG: `prefer_wildcard_for_unused_param` — False positive on parameters of abstract (body-less) methods

**Status: Closed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `prefer_wildcard_for_unused_param`
File: `lib/src/rules/core/naming_style_rules.dart` (line ~2699)
Severity: False positive — High (fires on every positional parameter of every abstract/interface method, forcing an `// ignore_for_file:` on interface files)
Rule version: v5 | Since: v1.3.0 | Updated: v4.13.0

---

## Summary

Abstract and external method declarations have no body (`EmptyFunctionBody`, `;`), so the usage visitor never finds a reference and every positional parameter is reported as unused. The suggested fix (`V? get(K _);`) throws away the parameter names that document the interface contract and that dartdoc `[key]` references point to.

`avoid_unused_parameters` fixed the same flaw (#319) by checking only `BlockFunctionBody` / `ExpressionFunctionBody` (`lib/src/rules/code_quality/code_quality_avoid_rules.dart:1897-1904`; history `plans/history/2026.08/2026.08.30/fix-avoid-unused-parameters-abstract-fp.md`). `prefer_wildcard_for_unused_param` never got that guard.

Found by reading the source only. The plugin was not run.

---

## Attribution Evidence

```bash
grep -rn "'prefer_wildcard_for_unused_param'" lib/src/rules/
# lib/src/rules/core/naming_style_rules.dart:2728:    'prefer_wildcard_for_unused_param',
```

**Emitter registration:** `lib/src/rules/core/naming_style_rules.dart:2728`
**Rule class:** `PreferWildcardForUnusedParamRule` (`naming_style_rules.dart:2699`), registered at `lib/saropa_lints.dart:617`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
abstract interface class Cache<K, V> {
  /// Returns the value stored for [key].
  V? get(K key); // LINT on `key`, but should NOT lint

  /// Stores [value] under [key].
  void set(K key, V value); // LINT on `key` and `value`, but should NOT lint
}

abstract class Shape {
  double scaled(double factor); // LINT, but should NOT lint
}

class Native {
  external int call(int code); // LINT, but should NOT lint
}

// Must keep linting:
class Impl {
  void handle(int index) {
    print('x'); // `index` unused in a real body: LINT, correct
  }
}

final f = <int>[1].map((int item) => 42); // LINT on `item`, correct
```

**Frequency:** Always, for every positional parameter of a method with an empty or external body.

Seen in a downstream utilities package (a generic cache interface).

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic on parameters of body-less methods; unused params in real bodies still lint |
| **Actual** | `[prefer_wildcard_for_unused_param] Unused positional parameter obscures intent ...` on `key`, `value`, `factor`, `code` |

---

## AST Context

```
ClassDeclaration (Cache)
  └─ MethodDeclaration (get)
      ├─ FormalParameterList
      │   └─ RegularFormalParameter (key)  ← reported (atToken name)
      └─ EmptyFunctionBody (;)
```

---

## Root Cause

- `addMethodDeclaration` (`naming_style_rules.dart:2750-2755`) calls `_checkUnusedParams(params.parameters, node.body, reporter)` on every method body type.
- `_checkUnusedParams` (lines 2769-2803) skips only wildcards, `this.`/`super.` params and named params, then calls `_isIdentifierUsedInBody` (line 2805), which runs `_IdentifierUsageVisitor` (line 2904) over the body.
- An `EmptyFunctionBody` has no child identifiers, so `isUsed` stays false and line 2800 reports the parameter.
- The same applies to `external` declarations (also an `EmptyFunctionBody`) and `NativeFunctionBody`.

---

## Suggested Fix

At the top of `_checkUnusedParams` (or in each registration callback), add the same guard `avoid_unused_parameters` uses:

```dart
// Abstract/external/native declarations have no implementation, so no
// parameter can be "used"; flagging them is a false positive.
if (body is! BlockFunctionBody && body is! ExpressionFunctionBody) return;
```

---

## Fixture Gap

`example/lib/naming_style/prefer_wildcard_for_unused_param_fixture.dart` should add:

1. Abstract method `V? get(K key);` in an `abstract interface class`: expect NO lint
2. Abstract method with two positional params: expect NO lint
3. `external int call(int code);`: expect NO lint
4. Concrete method with an unused positional param: expect LINT (keep)
5. Lambda with an unused param: expect LINT (keep)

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

Verdict: confirmed, fixed (rule v6). `_checkUnusedParams` now returns unless the body is a `BlockFunctionBody` or `ExpressionFunctionBody` (same guard as `avoid_unused_parameters`), which covers abstract, `external` and `native` declarations. Unused params in real bodies and lambdas still fire. The quick fix needed no change.

- Tests: `test/rules/core/naming_style_rules_test.dart` (`prefer_wildcard_for_unused_param behavior`).
- Fixture: `example/lib/naming_style/prefer_wildcard_for_unused_param_fixture.dart`.
