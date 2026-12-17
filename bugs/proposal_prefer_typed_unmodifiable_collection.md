# PROPOSAL: `prefer_typed_unmodifiable_collection` — Avoid Untyped Inference and Impossible Casts in `.unmodifiable()` Constructors

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `prefer_collection_of_constructor`
Duplicate search: `grep -rl "unmodifiable" bugs plans` -> pending local repo check

---

## Summary

Flags calls to `List.unmodifiable(elements)`, `Set.unmodifiable(elements)`, and `Map.unmodifiable(other)` when omitted target type arguments cause silent inference to `dynamic`, or when the source collection's static element/key-value types are completely unrelated to the target type arguments (guaranteeing a runtime `TypeError`).

---

## Motivation

Just like `.from()`, the `List.unmodifiable`, `Set.unmodifiable`, and `Map.unmodifiable` constructors in `dart:core` accept untyped `Iterable<dynamic>` / `Map<dynamic, dynamic>` parameters instead of `Iterable<E>` / `Map<K, V>`. As a result:
1. Calling `List.unmodifiable([1, 2, 3])` without explicit type arguments (and without contextual type inference) infers `List<dynamic>` rather than `List<int>`, silently erasing static type information.
2. Calling `List<String>.unmodifiable(<int>[1, 2, 3])` compiles without any analyzer error and throws a `TypeError` only at runtime.

---

## Detection / Behavior

Visit `InstanceCreationExpression` nodes where:
1. The constructor name is `unmodifiable` on `dart:core`'s `List`, `Set`, or `Map`.
2. Check two failure modes against the first positional argument's `staticType`:
   - **Omitted target type arguments with typed source:** `node.constructorName.type.typeArguments == null`, the constructed `node.staticType` resolves to `dynamic` element/key-value types (i.e., no contextual type inferred them), and the source argument's static element/key-value types are non-`dynamic`.
   - **Unrelated static element types:** the target type argument `T` is explicit, the source element type `S` is non-`dynamic`, and `S` and `T` are mutually unassignable (`!typeSystem.isAssignableTo(S, T) && !typeSystem.isAssignableTo(T, S)`). This catches guaranteed runtime `TypeError`s (`int` -> `String`) while still allowing legitimate supertype downcasts (`Object` -> `String`).

### Should flag (bad code)

```dart
void freeze() {
  final numbers = [1, 2, 3]; // List<int>
  final a = List.unmodifiable(numbers); // LINT — infers List<dynamic>, losing <int>
  final b = Set.unmodifiable(numbers); // LINT — infers Set<dynamic>, losing <int>
  final c = Map.unmodifiable({'a': 1}); // LINT — infers Map<dynamic, dynamic>
  final d = List<String>.unmodifiable(numbers); // LINT — int and String are unrelated; throws at runtime
}
```

### Should pass (good code)

```dart
import 'dart:convert';

void freeze() {
  final numbers = [1, 2, 3]; // List<int>
  final a = List<int>.unmodifiable(numbers); // OK — explicit type argument preserves int
  final List<int> b = List.unmodifiable(numbers); // OK — contextual type infers List<int>
  final c = Map<String, int>.unmodifiable({'a': 1}); // OK

  // Legitimate downcasts from dynamic or supertypes:
  final raw = jsonDecode('["a", "b"]') as List<dynamic>;
  final tags = List<String>.unmodifiable(raw); // OK — source is dynamic

  final objects = <Object>['a', 'b'];
  final strings = List<String>.unmodifiable(objects); // OK — String is assignable to Object (valid downcast)
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Prevents both silent `dynamic` erasure and guaranteed runtime `TypeError` crashes when wrapping collections with `.unmodifiable()`, without false positives on valid supertype or `dynamic` downcasts.

---

## Edge Cases

1. **Supertype downcasts (`List<String>.unmodifiable(<Object>['a', 'b'])`)** — because `String` is assignable to `Object`, checking `!isAssignableTo(S, T) && !isAssignableTo(T, S)` ensures valid supertype downcasts pass.
2. **Contextual type inference** — when `final List<int> a = List.unmodifiable(numbers);` causes `node.staticType` to resolve to `List<int>` rather than `List<dynamic>`, the rule must pass.
3. **Quick fix opportunity** — for omitted type arguments, insert the source collection's inferred element/key-value type arguments onto the constructor (e.g., `List.unmodifiable(numbers)` -> `List<int>.unmodifiable(numbers)`).

---

## Alternatives Considered

Flagging whenever `!typeSystem.isAssignableTo(S, T)`. Rejected because that would produce false positives on legitimate downcasts from `<Object>[]` to `List<String>`.

---

## Decision

---

## Implementation Notes

- Verify `element.library.isDartCore` on `List`, `Set`, and `Map` before inspecting `node.staticType` and `node.argumentList.arguments.first.staticType`.

---

## Commits