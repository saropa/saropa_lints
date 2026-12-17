# PROPOSAL: `avoid_raw_type_in_is` — Disallow Raw Generic Types in `is` Type Checks

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `avoid_raw_type_in_as`, `avoid_raw_type_in_switch_pattern`, `avoid_raw_type_in_catch`
Duplicate search: `grep -rl "raw_type" bugs plans` -> pending local repo check

---

## Summary

Flags `is` and `is!` type-test expressions whose target type is a generic class or typedef without explicit type arguments (e.g., `x is List`), which implicitly tests against `List<dynamic>` and promotes `x` to a raw dynamic collection.

---

## Motivation

In Dart, writing `if (x is List)` checks whether `x` is `List<dynamic>` and flow-promotes `x` to `List<dynamic>` inside the branch. Because every `List<T>` in Dart is a subtype of `List<dynamic>`, `x is List` succeeds at runtime for `List<int>`, `List<String>`, etc., while silently erasing the element type to `dynamic` upon promotion. Even with `strict-raw-types: true` enabled in `analysis_options.yaml`, `x is List` passes without a diagnostic. Requiring explicit type arguments (`x is List<dynamic>`, `x is List<Object?>`, or `x is List<String>`) makes the intent and resulting type promotion explicit.

---

## Detection / Behavior

Visit `IsExpression` nodes in the resolved AST. Inspect `node.type` (`TypeAnnotation`). If `node.type` is a `NamedType` with `typeArguments == null`, resolve its element: if the underlying `InterfaceElement` or `TypeAliasElement` declares `typeParameters.isNotEmpty`, report a lint on `node.type`.

### Should flag (bad code)

```dart
void inspect(Object x) {
  if (x is List) { // LINT — implicitly List<dynamic>
    print(x.first);
  }
  if (x is! Map) { // LINT — implicitly Map<dynamic, dynamic>
    return;
  }
}
```

### Should pass (good code)

```dart
void inspect(Object x) {
  if (x is List<dynamic>) { // OK — explicit dynamic
    print(x.first);
  }
  if (x is List<Object?>) { // OK — explicit safe wildcard
    print(x.length);
  }
  if (x is List<String>) { // OK — concrete type check
    print(x.first.toUpperCase());
  }
  if (x is String) { // OK — non-generic type
    print(x.length);
  }
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Prevents silent `dynamic` type promotion in `if (x is List)` checks that bypasses Dart's `strict-raw-types` analyzer flag.

---

## Edge Cases

1. **Negated type checks (`x is! List`)** — `IsExpression` covers both `is` and `is!` (`node.notOperator != null`); both should be flagged.
2. **Generic `typedef` without type arguments** — should flag when `TypeAliasElement.typeParameters.isNotEmpty`.
3. **Quick fix safety** — inserting `<dynamic>` is always 100% semantically identical at runtime and should be the default automated fix. `<Object?>` is safer for covariant collections (`List`, `Set`, `Map`) but not equivalent for invariant/contravariant generic types, so it should be a secondary option.

---

## Alternatives Considered

Relying on Dart's `strict-raw-types` analyzer option. Rejected because `strict-raw-types` does not flag `is` expressions.

---

## Decision

---

## Implementation Notes

- Share the `NamedType` raw-generic inspection helper with `avoid_raw_type_in_as`, `avoid_raw_type_in_switch_pattern`, and `avoid_raw_type_in_catch`.

---

## Commits