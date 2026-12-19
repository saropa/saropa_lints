# PROPOSAL: `avoid_state_context_mounted` — Use `State.mounted`, Not `context.mounted`, Inside a `State`

**Status: Open**

Created: 2026-12-19
Type: New rule (with quick fix)
Related rules: `use_closest_build_context` (already identifies the `State.context` getter), `avoid_context_across_async` (accepts `context.mounted` as a guard)
Duplicate search: rule codes containing `mounted` or `context` in `lib/src/rules/`, and `context.mounted|State.context|state.context` in `bugs/` and `plans/` -> no rule or proposal flags this pattern.

---

## Summary

Inside a Flutter `State`, flag `context.mounted` when `context` is the State's own getter. After dispose the getter throws before `.mounted` is evaluated, so the guard crashes in the case it exists to handle. The State's `mounted` returns `false` instead.

---

## Motivation

`State.context` is a getter that returns `_element!`. After dispose, `_element` is null:

- debug builds: the getter's assert throws a `FlutterError`
- release builds: `_element!` throws a null check error

`if (!context.mounted) return;` after an `await` therefore looks safe and is not. `if (!mounted) return;` reads `_element != null` and never throws.

One Flutter app had 415 sites with this pattern.

No existing rule reports it. `avoid_context_across_async` treats `context.mounted` as a valid guard.

---

## Detection / Behavior

Report a `.mounted` read when both are true:

1. The receiver is `context` or `this.context`.
2. That identifier resolves to the `context` getter declared on Flutter's `State`.

Resolve the element. Do not match on the name. `outerContextReference` in `lib/src/rules/core/context_rules.dart` already has the getter test (`GetterElement` named `context` whose enclosing element is Flutter's `State`). The resolved element covers `State` subclasses (direct and indirect), extensions on `State`, and mixins `on State<T>`, including closures declared inside them.

### Should flag (bad code)

```dart
import 'package:flutter/material.dart';

class Page extends StatefulWidget {
  const Page({super.key});

  @override
  State<Page> createState() => _PageState();
}

class _PageState extends State<Page> {
  Future<void> save() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    if (!context.mounted) return; // LINT
    Navigator.of(context).pop();
  }

  Future<void> reload() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    if (this.context.mounted) setState(() {}); // LINT
  }

  void schedule() {
    // Closure without its own `context`: still the State getter.
    Future<void>.delayed(const Duration(seconds: 1), () {
      if (context.mounted) setState(() {}); // LINT
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

mixin SaveMixin<T extends StatefulWidget> on State<T> {
  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    if (!context.mounted) return; // LINT
  }
}

extension PageActions on State<Page> {
  Future<void> close() async {
    await Future<void>.delayed(Duration.zero);
    if (context.mounted) Navigator.of(context).pop(); // LINT
  }
}
```

### Should pass (good code)

```dart
import 'package:flutter/material.dart';

class Page extends StatefulWidget {
  const Page({super.key});

  @override
  State<Page> createState() => _PageState();
}

class _PageState extends State<Page> {
  Future<void> save() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    if (!mounted) return; // OK: State.mounted
    Navigator.of(context).pop();
  }

  // OK: `context` is a parameter.
  Future<void> open(BuildContext context) async {
    await Future<void>.delayed(Duration.zero);
    if (!context.mounted) return;
  }

  Future<void> captured() async {
    final BuildContext context = this.context;
    await Future<void>.delayed(Duration.zero);
    if (!context.mounted) return; // OK: local, holds the Element itself
  }

  // OK: static method, `context` is a parameter.
  static Future<void> show(BuildContext context) async {
    await Future<void>.delayed(Duration.zero);
    if (!context.mounted) return;
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          await Future<void>.delayed(Duration.zero);
          if (!context.mounted) return; // OK: builder context
        },
        child: const Text('x'),
      ),
    );
  }
}
```

### Quick fix

| Before | After |
|---|---|
| `context.mounted` | `mounted` |
| `!context.mounted` | `!mounted` |
| `this.context.mounted` | `this.mounted` |

Emit `this.mounted` when a local, parameter or top-level declaration named `mounted` would shadow the State member.

While the State is mounted both expressions are `true`. After dispose the old one throws and the new one is `false`.

---

## Proposed Tier

Tier: Recommended (suggested severity: WARNING)
Justification: a crash on a common async path, decidable from the resolved element, with a mechanical fix.

---

## Edge Cases

1. **`build(BuildContext context)` and other methods with a `context` parameter** — pass. The receiver is the parameter, even when it is the same Element.
2. **Builder callback with `context` as its parameter name** — pass.
3. **Local or field named `context`** — pass.
4. **`context` getter on a class that is not Flutter's `State`** — pass.
5. **`widget.context.mounted`, `navigatorKey.currentContext?.mounted`** — pass. Not the `State` getter.
6. **`otherState.context.mounted`** (for example through `GlobalKey.currentState`) — same throw, outside this proposal. Needs discussion.
7. **Compound guards** (`context.mounted && ready`, ternary conditions, `context.mounted == false`) — flag the `context.mounted` read wherever it appears.
8. **No preceding `await`** — still flag. Delayed callbacks and listeners can run after dispose without one.

---

## Alternatives Considered

- **Extending `avoid_context_across_async` to reject `context.mounted` as a guard.** Rejected: that rule only looks after an `await`, and its message and fix say something different.
- **`use_closest_build_context`.** It deliberately skips `.mounted` reads.

---

## Decision

---

## Implementation Notes

- Set `usesTypeResolution` to `true`.
- The corrected `mounted` guard must stay recognized by the async-context rules (`lib/src/async_context_utils.dart` already accepts it).

---

## Commits
