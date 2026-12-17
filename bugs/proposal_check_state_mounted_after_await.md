# PROPOSAL: `check_state_mounted_after_await` — Require `.mounted` Check Before Using Captured Flutter `State` Objects After `await`

**Status: Open**

Created: 2026-12-07
Type: New rule
Related rules: `avoid_async_build_context_parameters`, `avoid_storing_build_contexts`
Duplicate search: `grep -rl "mounted" bugs plans` -> pending local repo check

---

## Summary

Flags method calls or property accesses on captured Flutter `State` objects (such as `NavigatorState`, `ScaffoldMessengerState`, `OverlayState`, `FormState`, or `ScaffoldState`) after an `await` expression when their `.mounted` property has not been checked since the `await`.

---

## Motivation

When developers follow the recommended pattern of extracting `Navigator.of(context)` or `ScaffoldMessenger.of(context)` before an `await` (to avoid passing `BuildContext` across async gaps), they step outside the protection of Dart's built-in `use_build_context_synchronously` lint—which only tracks `BuildContext` and `State.this`.

However, captured `State` objects still have a lifecycle: a nested `NavigatorState` inside a tab or a `ScaffoldMessengerState` on a popped route can be disposed while an `await` is in flight. Calling `navigator.push(...)` or `messenger.showSnackBar(...)` after an `await` without first checking `if (!navigator.mounted) return;` (or `if (messenger.mounted)`) can throw a runtime error on a disposed state.

---

## Detection / Behavior

Inside `async` / `async*` function bodies (`FunctionBody.isAsynchronous`):
1. Identify local variables and parameters whose static type is a subtype of Flutter's `State` (specifically common UI-controller states like `NavigatorState`, `ScaffoldMessengerState`, `ScaffoldState`, `OverlayState`, `FormState`, or any `State<T>`).
2. Track `AwaitExpression` boundaries within the same block/control-flow path.
3. If a captured `State` variable is used after an `await` (e.g., `navigator.push(...)`, `messenger.showSnackBar(...)`, `navigator.context`) without a dominating `if (variable.mounted)` or `if (!variable.mounted) return;` guard after the most recent `await`, report a lint on the usage.

### Should flag (bad code)

```dart
import 'package:flutter/material.dart';

Future<void> submitAndNavigate({
  required NavigatorState navigator,
  required ScaffoldMessengerState messenger,
}) async {
  await Future<void>.delayed(const Duration(seconds: 1));
  navigator.pop(); // LINT — navigator.mounted not checked after await
  messenger.showSnackBar( // LINT — messenger.mounted not checked after await
    const SnackBar(content: Text('Done')),
  );
}
```

### Should pass (good code)

```dart
import 'package:flutter/material.dart';

Future<void> submitAndNavigate({
  required NavigatorState navigator,
  required ScaffoldMessengerState messenger,
}) async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (navigator.mounted) {
    navigator.pop(); // OK — guarded by navigator.mounted
  }
  if (!messenger.mounted) return;
  messenger.showSnackBar( // OK — early return on !messenger.mounted
    const SnackBar(content: Text('Done')),
  );
}
```

---

## Proposed Tier

Tier: Recommended
Justification: Closes the exact runtime-crash blind spot created when migrating away from `BuildContext` parameters to captured `NavigatorState` / `ScaffoldMessengerState` references.

---

## Edge Cases

1. **Reading `.mounted` itself** (`if (!navigator.mounted) return;`) — accessing `.mounted` is the guard itself and must never be flagged.
2. **Multiple `await`s in sequence** — a `.mounted` check before a second `await` does not protect usages after the second `await`; the guard must occur after the most recent `await` on the control-flow path.
3. **Uses before the first `await`** — using `navigator.push(...)` before any `await` is synchronous and must pass.
4. **Checking `context.mounted` instead of `navigator.mounted`** — checking an unrelated `context.mounted` does *not* guarantee a captured `NavigatorState` or `ScaffoldMessengerState` is still mounted, so it should not silence the lint for the captured state variable.

---

## Alternatives Considered

Relying on `use_build_context_synchronously`. Rejected because `use_build_context_synchronously` does not track `NavigatorState`, `ScaffoldMessengerState`, or other captured `State` instances passed as parameters or stored in local variables.

---

## Decision

---

## Implementation Notes

- Check `InterfaceType.allSupertypes` for Flutter's `State` class (`package:flutter/src/widgets/framework.dart`).
- Start with intra-block sequential `await` + `IfStatement` guard tracking (matching the pattern used by existing async-gap rules in `lib/src/rules/`).

---

## Commits