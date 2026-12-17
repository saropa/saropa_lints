# PROPOSAL: `prefer_abstract_interface_over_abstract_class` — Prefer `abstract interface class` for Private Pure-Interface Abstract Classes

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `avoid_implementation_in_interface`
Duplicate search: `grep -rl "interface" bugs plans` -> pending local repo check

---

## Summary

Flags library-private `abstract class` declarations (`_Foo`) that have no `interface`, `base`, `sealed`, or `mixin` modifier, contain exclusively abstract instance members, and are never extended within the library, recommending `abstract interface class` instead.

---

## Motivation

In Dart 3, a plain `abstract class` allows both `implements` and `extends`. When an `abstract class` defines only abstract signatures (a pure contract), marking it `abstract interface class` explicitly communicates pure-interface intent and prevents accidental inheritance coupling.

Restricting this rule to **library-private** classes (`_Foo`) ensures the check is 100% decidable within the defining library: a single-file AST rule cannot see whether another file or downstream package `extends` a public `abstract class`, so flagging public classes would risk breaking-change false positives.

---

## Detection / Behavior

Visit `ClassDeclaration` nodes where:
1. The class name is library-private (`node.name.lexeme.startsWith('_')`).
2. `node.abstractKeyword != null`.
3. `node.interfaceKeyword == null`, `node.baseKeyword == null`, `node.sealedKeyword == null`, and `node.mixinKeyword == null`.
4. `node.extendsClause == null` and `node.withClause == null`.
5. `node.members` is non-empty, contains at least one abstract instance member (`MethodDeclaration` with `EmptyFunctionBody` and `!isStatic`), and contains **zero** concrete instance methods, instance fields, or non-factory generative constructors.
6. No class in the same `CompilationUnit` (and `part` files, if resolved) has an `extendsClause` targeting this class.

### Should flag (bad code)

```dart
abstract class _AuthStorage { // LINT — pure private interface; prefer `abstract interface class`
  Future<String?> readToken();
  Future<void> deleteToken();
}
```

### Should pass (good code)

```dart
abstract interface class _AuthStorage { // OK
  Future<String?> readToken();
  Future<void> deleteToken();
}

abstract class PublicAuthStorage { // OK — public class may be extended in other files
  Future<String?> readToken();
}

abstract class _BaseStorage { // OK — provides concrete helper method
  Future<String?> readToken();
  Future<bool> hasToken() async => (await readToken()) != null;
}

abstract class _EmptyMarker {} // OK — empty marker class
```

---

## Proposed Tier

Tier: Professional
Justification: Encourages modern Dart 3 class-modifier hygiene on private pure interfaces with zero cross-file false positives.

---

## Edge Cases

1. **Public `abstract class` declarations** — intentionally skipped because whether external files `extend` a public class is undecidable from a single-file AST pass.
2. **Empty `abstract class _Marker {}`** — skipped because empty marker classes have no contract members.
3. **Quick fix opportunity** — safely insert `interface ` between `abstract` and `class`.

---

## Alternatives Considered

Flagging public `abstract class` declarations as well. Rejected because single-file AST analysis cannot verify whether other files or packages `extend` a public class, making an auto-fix unsafe and violating decidability requirements.

---

## Decision

---

## Implementation Notes

- Check `node.name.lexeme.startsWith('_')` before inspecting modifiers and members.
- Scan `CompilationUnit.declarations` for any `ClassDeclaration` whose `extendsClause?.superclass.element` matches this class's element.

---

## Commits