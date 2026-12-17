# PROPOSAL: `avoid_storing_build_contexts` — Disallow Storing `BuildContext` in Fields or Top-Level Variables

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `avoid_async_build_context_parameters`, `check_state_mounted_after_await`
Duplicate search: `grep -rl "build_context" bugs plans` -> pending local repo check

---

## Summary

Flags instance fields, static fields, and top-level variables whose static type is `BuildContext`, `BuildContext?`, or a collection/wrapper containing `BuildContext` (excluding `WeakReference<BuildContext>`).

---

## Motivation

In Flutter, a `BuildContext` is a handle to a widget's `Element` in the element tree and is only valid while that element is mounted. Storing a `BuildContext` in a class field, static field, or top-level variable bypasses Dart's `use_build_context_synchronously` lint, risks operating on an unmounted element later (throwing runtime errors or silently dropping UI actions), and can retain references to disposed widget subtrees in memory.

---

## Detection / Behavior

Visit `FieldDeclaration` and `TopLevelVariableDeclaration` nodes in the resolved AST. Inspect each declared variable's `staticType`:
1. Flag if the type (ignoring nullability) is Flutter's `BuildContext` (resolved via `InterfaceType` from `package:flutter/src/widgets/framework.dart`, not string matching).
2. Flag if the type is a generic collection or notifier/wrapper (e.g., `List<BuildContext>`, `Set<BuildContext>`, `Map<K, BuildContext>`, `ValueNotifier<BuildContext?>`) whose type arguments contain `BuildContext`.
3. Skip `WeakReference<BuildContext>` and `Expando<BuildContext>`, which do not retain strong references.

### Should flag (bad code)

```dart
import 'package:flutter/widgets.dart';

BuildContext? globalContext; // LINT — top-level BuildContext

class NavigationService {
  static BuildContext? currentContext; // LINT — static field BuildContext
  BuildContext? _savedContext; // LINT — instance field BuildContext
  final List<BuildContext> _history = []; // LINT — collection of BuildContext
}
```

### Should pass (good code)

```dart
import 'package:flutter/widgets.dart';

class NavigationService {
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>(); // OK
  final WeakReference<BuildContext>? debugRef = null; // OK — weak reference

  void show(BuildContext context) { // OK — local parameter, not stored
    final navigator = Navigator.of(context);
    navigator.pop();
  }
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Storing a `BuildContext` in a field or top-level variable is almost always a lifecycle/memory bug with near-zero false-positive risk.

---

## Edge Cases

1. **Nullable `BuildContext?`** — must be flagged just like non-nullable `BuildContext`.
2. **Inferred types without explicit type annotations** (`final _ctx = context;`) — inspecting the resolved `variable.declaredElement?.type` catches both explicit and inferred `BuildContext` fields.
3. **`WeakReference<BuildContext>`** — must pass, as it does not prevent garbage collection of the underlying `Element`.
4. **Test files** — consider whether test harnesses legitimately capture a `BuildContext` in a test field; if so, skip `ProjectContext.isTestFile` or document the exception.

---

## Alternatives Considered

Relying on `use_build_context_synchronously`. Rejected because `use_build_context_synchronously` only tracks local `BuildContext` usage across `await` boundaries within a single function body and does not detect contexts stored in fields or globals.

---

## Decision

---

## Implementation Notes

- Check `InterfaceType` element name `'BuildContext'` and library URI starting with `'package:flutter/'` rather than plain string matching on `toSource()`.
- Walk `typeArguments` recursively for generic containers, short-circuiting on `WeakReference` and `Expando`.

---

## Commits