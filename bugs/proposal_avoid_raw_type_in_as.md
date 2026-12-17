# PROPOSAL: `avoid_raw_type_in_as` — Disallow Raw Generic Types in `as` Casts

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `avoid_raw_type_in_is`, `avoid_raw_type_in_switch_pattern`, `avoid_raw_type_in_catch`
Duplicate search: `grep -rl "raw_type" bugs plans` -> pending local repo check

---

## Summary

Flags `as` cast expressions whose target type is a generic class or typedef instantiated without explicit type arguments (e.g., `x as List`), which implicitly casts to `List<dynamic>` and bypasses static type safety.

---

## Motivation

In Dart, casting with a raw generic type such as `x as List` or `x as Map` silently resolves to `List<dynamic>` or `Map<dynamic, dynamic>`. Even when `strict-raw-types: true` is enabled in `analysis_options.yaml`, the Dart analyzer allows raw generic types inside `as` expressions without warning. This frequently introduces hidden `dynamic` types into strictly typed codebases—especially in AI-generated code or JSON deserialization logic—deferring type failures to runtime.

---

## Detection / Behavior

Visit `AsExpression` nodes in the resolved AST. Inspect `node.type` (`TypeAnnotation`). If `node.type` is a `NamedType` with `typeArguments == null`, resolve its element: if the underlying `InterfaceElement` or `TypeAliasElement` declares `typeParameters.isNotEmpty`, report a lint on `node.type`.

### Should flag (bad code)

```dart
void parse(Object x) {
  final list = x as List; // LINT — implicitly List<dynamic>
  final map = x as Map; // LINT — implicitly Map<dynamic, dynamic>
  final set = x as Set; // LINT — implicitly Set<dynamic>
}
```

### Should pass (good code)

```dart
void parse(Object x) {
  final list = x as List<dynamic>; // OK — explicit dynamic type argument
  final strings = x as List<String>; // OK — explicit concrete type argument
  final map = x as Map<String, Object?>; // OK
  final numVal = x as int; // OK — non-generic type
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Catches accidental `dynamic` leakage that `strict-raw-types` misses, with zero false positives on properly parameterized casts.

---

## Edge Cases

1. **Generic `typedef` without type arguments** (e.g., `typedef JsonMap<T> = Map<String, T>;` used as `x as JsonMap`) — should flag if the `TypeAliasElement` has non-empty `typeParameters`.
2. **Explicit `dynamic` type argument** (`x as List<dynamic>`) — should pass, as the developer explicitly opted into `dynamic`.
3. **Quick fix safety** — inserting `<dynamic>` (matching the type parameter count) is always 100% semantically identical at runtime and should be the default automated fix. `<Object?>` is safer for covariant collections (`List`, `Set`, `Map`) but is *not* equivalent for invariant or contravariant generic types (e.g., `void Function(T)`), so `<Object?>` should only be offered as an optional secondary fix or restricted to known covariant types.

---

## Alternatives Considered

Relying on Dart's built-in `strict-raw-types` language mode. Rejected because `strict-raw-types` does not flag `as List` expressions in Dart.

---

## Decision

---

## Implementation Notes

- Share the `NamedType` raw-generic inspection helper across `avoid_raw_type_in_as`, `avoid_raw_type_in_is`, `avoid_raw_type_in_switch_pattern`, and `avoid_raw_type_in_catch`.
- Skip generated files (`.g.dart`, `.freezed.dart`) if standard for type-strictness rules in this repo.

---

## Commits