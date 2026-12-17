# PROPOSAL: `avoid_raw_type_in_switch_pattern` — Disallow Raw Generic Types in Pattern Matching

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `avoid_raw_type_in_is`, `avoid_raw_type_in_as`, `avoid_raw_type_in_catch`
Duplicate search: `grep -rl "raw_type" bugs plans` -> pending local repo check

---

## Summary

Flags Dart 3 pattern-matching constructs (`ObjectPattern`, `DeclaredVariablePattern`, `WildcardPattern`, and `CastPattern`) whose matched or cast type is a generic class or typedef without explicit type arguments (e.g., `case List():`, `case Map _:`, `if (x case List l)`), which implicitly match `List<dynamic>` and bind variables with `dynamic` element types.

---

## Motivation

Dart 3 switch expressions, switch statements, and `if-case` statements introduce object patterns (`case List(length: > 0):`), variable patterns (`case Map m:`), and wildcard patterns (`case Set _:`). When generic type arguments are omitted, Dart resolves the pattern against the raw `dynamic`-parameterized type (`List<dynamic>`, `Map<dynamic, dynamic>`), silently introducing `dynamic` bindings into pattern scopes even when `strict-raw-types: true` is enabled. Requiring explicit type arguments (`List<Object?>`, `List<dynamic>`, or `List<String>`) ensures type erasure is never accidental.

---

## Detection / Behavior

Visit `ObjectPattern`, `DeclaredVariablePattern`, `WildcardPattern`, and `CastPattern` nodes in the resolved AST. Inspect `node.type` (`TypeAnnotation?`). When `node.type` is a `NamedType` with `typeArguments == null`, resolve its element: if the underlying `InterfaceElement` or `TypeAliasElement` has `typeParameters.isNotEmpty`, report a lint on `node.type`.

### Should flag (bad code)

```dart
void handle(Object x) {
  switch (x) {
    case List(): // LINT — implicitly List<dynamic>
      break;
    case Map m: // LINT — binds m as Map<dynamic, dynamic>
      print(m.keys);
    case Set _: // LINT — implicitly Set<dynamic>
      break;
  }

  if (x case List l) { // LINT — implicitly List<dynamic>
    print(l.first);
  }
}
```

### Should pass (good code)

```dart
void handle(Object x) {
  switch (x) {
    case List<Object?>(): // OK — explicit safe wildcard
      break;
    case Map<String, Object?> m: // OK — explicit type arguments
      print(m.keys);
    case Set<dynamic> _: // OK — explicit dynamic
      break;
  }

  if (x case List<String> l) { // OK — concrete type arguments
    print(l.first.toUpperCase());
  }
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Closes the pattern-matching counterpart to `avoid_raw_type_in_is` and `avoid_raw_type_in_as` with zero false positives on properly parameterized patterns.

---

## Edge Cases

1. **Inferred patterns without a type annotation** (`case [var a, var b]:` or `case var x:`) — `node.type` is `null`, so these are not raw type annotations and must pass.
2. **Cast patterns (`case (var y as List):`)** — `CastPattern.type` is a `NamedType`; should flag when generic type arguments are omitted.
3. **Quick fix safety** — inserting `<dynamic>` is always 100% semantically identical at runtime and should be the default automated fix. `<Object?>` may be offered as a secondary fix for covariant types.

---

## Alternatives Considered

Relying on Dart's `strict-raw-types` analyzer option. Rejected because `strict-raw-types` does not flag raw types in pattern-matching constructs.

---

## Decision

---

## Implementation Notes

- Share the `NamedType` raw-generic inspection helper with `avoid_raw_type_in_is`, `avoid_raw_type_in_as`, and `avoid_raw_type_in_catch`.

---

## Commits