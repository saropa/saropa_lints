# PROPOSAL: `avoid_async_build_context_parameters` — Disallow `BuildContext` Parameters on `async` and `async*` Functions

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `avoid_storing_build_contexts`, `check_state_mounted_after_await`
Duplicate search: `grep -rl "build_context" bugs plans` -> pending local repo check

---

## Summary

Flags `async` and `async*` functions, methods, and closures that accept a `BuildContext` (or `BuildContext?`) parameter, encouraging callers to extract needed dependencies (such as `NavigatorState`, `ScaffoldMessengerState`, or localization/theme values) synchronously before crossing an `await` boundary.

---

## Motivation

Dart's built-in `use_build_context_synchronously` lint is satisfied by adding `if (!context.mounted) return;` after an `await`. However, that guard can silently drop intended follow-up work: if the widget owning `context` is removed or replaced with a different `runtimeType` or `key` during the `await` (for example, an action button swapped for a loading spinner, or a list row removed while a bottom sheet is open), `context.mounted` becomes `false` and the subsequent dialog, snackbar, or navigation never executes. (Note: an ordinary rebuild with the same `runtimeType` and `key` keeps the element mounted; unmounting occurs on removal or replacement.)

Extracting the required objects (`Navigator.of(context)`, `ScaffoldMessenger.of(context)`, etc.) synchronously in the event handler and passing them into the `async` function avoids tying the async operation's lifetime to a transient child widget's `BuildContext`.

---

## Detection / Behavior

Visit `FunctionDeclaration`, `MethodDeclaration`, and `FunctionExpression` nodes whose `body.isAsynchronous` is `true` (covering both `async` and `async*`). Inspect the formal parameter list (`parameters?.parameters`):
1. Flag any parameter whose resolved `staticType` (ignoring nullability) is Flutter's `BuildContext`.
2. **Skip `@override` methods** (`hasOverride` metadata), because the developer may not control the inherited signature.
3. **Skip anonymous `FunctionExpression` closures** whose expected contextual parameter type is mandated by an external callback signature (e.g., `Future<void> Function(BuildContext)` in a third-party widget API).

### Should flag (bad code)

```dart
import 'package:flutter/material.dart';

Future<void> saveAndNotify(BuildContext context, String data) async { // LINT
  await Future<void>.delayed(const Duration(seconds: 1));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Saved')),
  );
}

class ProfileActions {
  Stream<int> watchProgress(BuildContext context) async* { // LINT
    yield 1;
  }
}
```

### Should pass (good code)

```dart
import 'package:flutter/material.dart';

Future<void> saveAndNotify({
  required ScaffoldMessengerState messenger,
  required String data,
}) async { // OK — no BuildContext parameter
  await Future<void>.delayed(const Duration(seconds: 1));
  if (!messenger.mounted) return;
  messenger.showSnackBar(
    const SnackBar(content: Text('Saved')),
  );
}

void onSavePressed(BuildContext context, String data) { // OK — synchronous function
  final messenger = ScaffoldMessenger.of(context);
  saveAndNotify(messenger: messenger, data: data);
}
```

---

## Proposed Tier

Tier: Professional
Justification: Enforces a strict, high-discipline async architecture that eliminates silent `context.mounted` drop-offs, but can be noisy on existing Flutter codebases that rely on `context.mounted` checks.

---

## Edge Cases

1. **`@override` methods** — must pass, since the subclass cannot remove a `BuildContext` parameter defined by a superclass or interface.
2. **Third-party callback closures** (e.g., `onPressed: (context) async { ... }` where the widget API requires a `BuildContext` parameter) — must pass when the `FunctionExpression` is passed as an argument to a function/constructor whose parameter type expects `BuildContext`.
3. **Synchronous functions returning `Future`** (`Future<void> foo(BuildContext context) { ... }`) — `body.isAsynchronous` is `false`; this rule targets `async` / `async*` bodies specifically.
4. **Captured `State` lifetime** — remind users in the correction message that captured `NavigatorState` / `ScaffoldMessengerState` objects still have a lifetime and should be checked with `.mounted` after an `await` (see `check_state_mounted_after_await`).

---

## Alternatives Considered

A scoped variant that only flags `BuildContext` parameters on `async` functions when `context` is referenced *after* an `await` expression. Rejected as the primary behavior because the strict version is simpler, easier to reason about, and consistently prevents future edits from introducing post-`await` context usage.

---

## Decision

---

## Implementation Notes

- Check `body.isAsynchronous` on `FunctionBody`.
- Resolve parameter types via `param.declaredElement?.type` and verify Flutter's `BuildContext` element.

---

## Commits