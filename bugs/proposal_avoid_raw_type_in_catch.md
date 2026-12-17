# PROPOSAL: `avoid_raw_type_in_catch` — Disallow Raw Generic Types in `on` Catch Clauses

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `avoid_raw_type_in_as`, `avoid_raw_type_in_is`, `avoid_raw_type_in_switch_pattern`
Duplicate search: `grep -rl "raw_type" bugs plans` -> pending local repo check

---

## Summary

Flags `on <Type>` catch clauses whose exception type is a generic class or typedef without explicit type arguments (e.g., `on Result catch (e)` or `on Iterable catch (e)`), which implicitly catches `<Type><dynamic>` and binds `e` with `dynamic` type arguments.

---

## Motivation

In Dart, `on SomeGenericError catch (e)` performs a runtime type check equivalent to `e is SomeGenericError<dynamic>` and binds `e` as `SomeGenericError<dynamic>`. Even when `strict-raw-types: true` is enabled in `analysis_options.yaml`, raw generic types in `on` catch clauses can pass silently or introduce `dynamic` into error-handling blocks. Requiring explicit type arguments (`on SomeGenericError<Object?> catch (e)` or `on SomeGenericError<dynamic> catch (e)`) keeps exception handling strictly typed.

---

## Detection / Behavior

Visit `CatchClause` nodes in the resolved AST. Inspect `node.exceptionType` (`TypeAnnotation?`). If `node.exceptionType` is a `NamedType` with `typeArguments == null`, resolve its element: if the underlying `InterfaceElement` or `TypeAliasElement` has `typeParameters.isNotEmpty`, report a lint on `node.exceptionType`.

### Should flag (bad code)

```dart
class ApiError<T> implements Exception {
  final T payload;
  ApiError(this.payload);
}

void run(void Function() fn) {
  try {
    fn();
  } on ApiError catch (e) { // LINT — implicitly ApiError<dynamic>
    print(e.payload);
  }
}
```

### Should pass (good code)

```dart
class ApiError<T> implements Exception {
  final T payload;
  ApiError(this.payload);
}

void run(void Function() fn) {
  try {
    fn();
  } on ApiError<Object?> catch (e) { // OK — explicit type argument
    print(e.payload);
  } on FormatException catch (e) { // OK — non-generic exception
    print(e.message);
  }
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Completes raw-type coverage alongside `as`, `is`, and pattern matching without overlapping Dart's built-in `strict-raw-types` checks on variable/parameter annotations.

---

## Edge Cases

1. **Bare `catch (e)` without an `on` clause** — `node.exceptionType` is `null`; must pass.
2. **`on SomeGenericError` without `catch (e)`** — `node.exceptionType` is still non-null; should flag.
3. **Quick fix safety** — inserting `<dynamic>` is always 100% semantically identical at runtime and should be the default automated fix.

---

## Alternatives Considered

Flagging all `TypeArgumentList` and parameter raw types. Rejected because Dart's built-in `strict-raw-types: true` already covers those positions, whereas `on` catch clauses, `as`, `is`, and switch patterns are the remaining gaps.

---

## Decision

---

## Implementation Notes

- Share the `NamedType` raw-generic inspection helper with `avoid_raw_type_in_as`, `avoid_raw_type_in_is`, and `avoid_raw_type_in_switch_pattern`.

---

## Commits