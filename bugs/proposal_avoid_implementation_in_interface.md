# PROPOSAL: `avoid_implementation_in_interface` — Disallow Concrete Members, Instance Fields, and Generative Constructors in `abstract interface` Classes

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `prefer_abstract_interface_over_abstract_class`
Duplicate search: `grep -rl "interface" bugs plans` -> pending local repo check

---

## Summary

Flags concrete instance method/getter/setter bodies, instance field declarations, and non-factory generative constructors inside `abstract interface class` declarations, where implementation details cannot be inherited outside the defining library.

---

## Motivation

In Dart 3, an `abstract interface class` represents a pure contract: it cannot be instantiated directly (`abstract`) and cannot be extended (`extends`) or mixed in (`with`) outside its defining library (`interface`). When a developer or AI coding agent writes a concrete method body, an instance field (`final String id;`), or a generative constructor (`MyInterface();`) inside an `abstract interface class`, the Dart analyzer emits no warning—even though external implementers must redeclare everything and can never inherit the method body, field backing storage, or constructor.

---

## Detection / Behavior

Visit `ClassDeclaration` nodes where `node.abstractKeyword != null` and `node.interfaceKeyword != null`. Iterate over `node.members`:
1. **Concrete instance methods/getters/setters/operators:** flag any `MethodDeclaration` where `!member.isStatic` and `member.body is! EmptyFunctionBody`.
2. **Instance fields:** flag any `FieldDeclaration` where `!member.isStatic`.
3. **Generative constructors:** flag any `ConstructorDeclaration` where `member.factoryKeyword == null`.

### Should flag (bad code)

```dart
abstract interface class Logger {
  final String prefix; // LINT — instance field storage cannot be inherited externally

  Logger(this.prefix); // LINT — generative constructor cannot be called externally

  void log(String message) {
    print('$prefix$message'); // LINT — concrete body cannot be inherited externally
  }

  String get tag => '[LOG]'; // LINT — concrete getter body
}
```

### Should pass (good code)

```dart
abstract interface class Logger {
  factory Logger(String prefix) => _ConsoleLogger(prefix); // OK — factory constructor

  String get prefix; // OK — abstract getter
  String get tag; // OK — abstract getter
  void log(String message); // OK — abstract method

  static const String defaultTag = '[LOG]'; // OK — static field
  static void helper() {
    print('static methods are callable on the interface type'); // OK
  }
}

abstract class BaseLogger {
  void log(String message) {
    print(message); // OK — plain abstract class can be extended
  }
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Enforces clean Dart 3 `abstract interface class` contracts by catching dead implementation details (bodies, fields, and generative constructors) in a single cohesive rule.

---

## Edge Cases

1. **`static` methods, getters, and fields** — must pass, as static members are accessed directly on the interface type (`Logger.defaultTag`, `Logger.helper()`).
2. **`factory` and redirecting `factory` constructors** (`factory Logger() = _ConsoleLogger;`) — must pass, as factory constructors are the idiomatic way to provide default implementations on an interface.
3. **Same-library subclasses** — in Dart 3, an `abstract interface class` *can* technically be extended within its own defining library (including `part` files). If a class in the same `CompilationUnit` has `extends` pointing to this class, consider either suppressing the diagnostic or recommending `abstract class` instead.
4. **Quick fix opportunities**:
   - Concrete method/getter/setter: replace body with `;`.
   - `final T x;` field without initializer: convert to `T get x;`.

---

## Alternatives Considered

Splitting concrete methods, instance fields, and generative constructors into three separate rules. Consolidated into one rule because all three enforce the exact same invariant on the same `ClassDeclaration` AST node.

---

## Decision

---

## Implementation Notes

- Check `ClassDeclaration.abstractKeyword != null && ClassDeclaration.interfaceKeyword != null`.
- Inspect `MethodDeclaration`, `FieldDeclaration`, and `ConstructorDeclaration` children in a single pass over `node.members`.

---

## Commits