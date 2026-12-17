# PROPOSAL: `prefer_collection_of_constructor` — Prefer `.of()` Over `.from()` When Source Element Types Are Assignable

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `prefer_typed_unmodifiable_collection`
Duplicate search: `grep -rl "collection" bugs plans` -> pending local repo check

---

## Summary

Flags calls to `.from(...)` constructors on standard library collections (`List`, `Set`, `Map`, `Queue`, `ListQueue`, `DoubleLinkedQueue`, `HashMap`, `LinkedHashMap`, `SplayTreeMap`, `HashSet`, `LinkedHashSet`, `SplayTreeSet`) when the source collection's static element/key-value types are already assignable to the target collection's type arguments, recommending `.of(...)` instead.

---

## Motivation

In `dart:core` and `dart:collection`, `.from(Iterable elements)` accepts an untyped `Iterable<dynamic>` (or `Map<dynamic, dynamic>`) and performs runtime type checks/casts on every element, throwing a `TypeError` only at runtime if an element has an incompatible type. By contrast, `.of(Iterable<E> elements)` is statically typed to the target element type `E`, catching type mismatches at compile time and avoiding unnecessary per-element dynamic cast overhead when copying an already-typed collection.

Crucially, `.from` *is* legitimately required when downcasting from a wider collection type (such as `List<dynamic>` from `jsonDecode` to `List<String>`), where `.of` would fail to compile or throw at runtime. Therefore, this rule must only trigger when the source collection's static type arguments are already assignable to the target type arguments.

---

## Detection / Behavior

Visit `InstanceCreationExpression` nodes where:
1. The constructor name is `from`.
2. The enclosing class is one of the standard library collections in `dart:core` or `dart:collection`:
   - Single-type-argument (`Iterable<E>`): `List`, `Set`, `Queue`, `ListQueue`, `DoubleLinkedQueue`, `HashSet`, `LinkedHashSet`, `SplayTreeSet`
   - Two-type-argument (`Map<K, V>`): `Map`, `HashMap`, `LinkedHashMap`, `SplayTreeMap`
3. Inspect the first positional argument (`node.argumentList.arguments.first`, allowing additional optional/named arguments such as `growable: false` or `compare` that `.of()` also supports):
   - For single-type-argument collections: resolve the argument's type as `Iterable<S>` and the constructed collection's type as `Collection<T>`. Flag only if `typeSystem.isAssignableTo(S, T)` and `!(S is DynamicType && T is! DynamicType && !T.isDartCoreObject)`.
   - For map collections: resolve the argument's type as `Map<SK, SV>` and the constructed map's type as `Map<TK, TV>`. Flag only if `typeSystem.isAssignableTo(SK, TK)` and `typeSystem.isAssignableTo(SV, TV)` (excluding implicit `dynamic` downcasts).

### Should flag (bad code)

```dart
import 'dart:collection';

void copyCollections() {
  final numbers = [1, 2, 3]; // List<int>
  final a = List<int>.from(numbers); // LINT — source is already List<int>
  final b = List<int>.from(numbers, growable: false); // LINT — named args are also supported by .of()
  final c = List.from([1, 2, 3]); // LINT — loses <int> type; .of() preserves List<int>
  final d = HashSet<int>.from(numbers); // LINT — source elements are int
  final e = Queue<int>.from(numbers); // LINT — source elements are int
  final f = Map<String, int>.from({'a': 1}); // LINT — source is Map<String, int>
  final g = LinkedHashMap<String, int>.from({'a': 1}); // LINT — source is Map<String, int>
}
```

### Should pass (good code)

```dart
import 'dart:collection';
import 'dart:convert';

void copyCollections() {
  final a = List.of([1, 2, 3]); // OK
  final b = List.of([1, 2, 3], growable: false); // OK
  final c = HashSet.of([1, 2, 3]); // OK
  final d = Map.of({'a': 1}); // OK

  // Downcasting from wider / dynamic types requires .from():
  final raw = jsonDecode('["a", "b"]') as List<dynamic>;
  final tags = List<String>.from(raw); // OK — List<String>.of(raw) would not compile

  final objects = <Object>['a', 'b'];
  final strings = List<String>.from(objects); // OK — Object is not assignable to String
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Enforces compile-time type safety when copying typed collections while avoiding false positives on legitimate dynamic/supertype downcasts.

---

## Edge Cases

1. **Optional and named arguments** (`List.from(x, growable: false)`, `SplayTreeSet.from(x, compare)`) — inspect `argumentList.arguments.first` rather than requiring `arguments.length == 1`, since `.of()` accepts the same optional/named parameters.
2. **Implicit `dynamic` downcasts (`List<String>.from(dynamicList)`)** — in Dart, `typeSystem.isAssignableTo(dynamic, String)` is `true`. Explicitly exclude `S is DynamicType && T is! DynamicType && !T.isDartCoreObject` so legitimate runtime downcasts from `List<dynamic>` to `List<String>` are never flagged.
3. **Type-narrowing caveat on untyped `List.from([1, 2, 3])`** — changing `final x = List.from([1, 2, 3]);` to `final x = List.of([1, 2, 3]);` narrows the inferred type of `x` from `List<dynamic>` to `List<int>`. This is usually desired, but if downstream code subsequently calls `x.add('text')`, the quick fix will surface a compile error.
4. **Quick fix opportunity** — replace `.from(` with `.of(`.

---

## Alternatives Considered

Flagging all `.from` calls unconditionally. Rejected because `.from` is the idiomatic and necessary constructor for casting `List<dynamic>` (e.g., from `jsonDecode`) into `List<T>`.

---

## Decision

---

## Implementation Notes

- Verify exact library URIs (`element.library.isDartCore` or `element.library.identifier == 'dart:collection'`) so custom user classes named `List` or `Queue` are not falsely flagged.
- Check `lib/src/rules/` first to confirm whether `saropa_lints` already has a rule covering `List.from` or `Map.from` (and extend it rather than duplicating if so).

---

## Commits