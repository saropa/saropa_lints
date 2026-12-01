# BUG: `prefer_await_over_then` — False positive on `.then` used inside `unawaited(...)` to race a Completer

**Status: Closed (fixed)**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `prefer_await_over_then`
File: `lib/src/rules/stylistic/stylistic_control_flow_rules.dart` (line ~1141)
Severity: False positive (low; opinionated opt-in rule, but its correction message is wrong for this shape)
Rule version: v3 | Since: unknown | Updated: unknown

---

## Summary

The rule reports every `.then(...)` invocation with no context check. When `.then` is the argument of `unawaited(...)`, the code deliberately does not suspend: it starts a Future and lets a `Completer` (or a sibling producer) win a race. The correction message, "Replace .then() with await", changes behavior there. A plain `await` suspends the enclosing function until the task finishes, which defeats the early return on cancellation or the concurrent launch of every producer. The only await-based equivalent is an extra async closure (`unawaited(() async { ... }())`), which reads no more clearly than the `.then`.

Found by reading source only. The plugin was not run, so the "Actual" column below is derived from the rule logic and has not been observed.

---

## Attribution Evidence

```bash
grep -rn "'prefer_await_over_then'" lib/src/rules/
# lib/src/rules/stylistic/stylistic_control_flow_rules.dart:1163:    'prefer_await_over_then',
```

Negative sibling-repo grep: not needed, the label is unambiguous.

**Emitter registration:** `lib/src/rules/stylistic/stylistic_control_flow_rules.dart:1163`
**Rule class:** `PreferAwaitOverThenRule` (`stylistic_control_flow_rules.dart:1141`), registered at `lib/saropa_lints.dart:1073`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.
import 'dart:async';

// Race a task against cancellation: must return the completer's future
// immediately, not after the task finishes.
Future<T> raceWithCancel<T>(Future<T> Function() task, Future<void> cancel) {
  final Completer<T> c = Completer<T>();
  unawaited(cancel.then((_) { // LINT, but should NOT lint
    if (!c.isCompleted) c.completeError(StateError('cancelled'));
  }));
  unawaited(task().then( // LINT, but should NOT lint
    (T v) { if (!c.isCompleted) c.complete(v); },
    onError: (Object e, StackTrace st) { if (!c.isCompleted) c.completeError(e, st); },
  ));
  return c.future;
}

// First-success race over N producers launched concurrently.
Future<T> raceFirst<T>(List<Future<T> Function()> producers) {
  final Completer<T> c = Completer<T>();
  for (final Future<T> Function() fn in producers) {
    unawaited(fn().then((T v) { // LINT, but should NOT lint
      if (!c.isCompleted) c.complete(v);
    }).catchError((Object _) {}));
  }
  return c.future;
}

// Must keep linting:
Future<void> sequential(Future<int> Function() load) async {
  await load().then((int v) => print(v)); // LINT, correct (await available)
}

Future<int> chained(Future<int> f) {
  return f.then((int v) => v + 1); // LINT, correct (returned chain, rewritable as async/await)
}

void fireAndForgetStatement(Future<int> f) {
  f.then(print); // LINT, correct (bare statement, not explicitly unawaited)
}
```

**Frequency:** Always, for `.then` whose enclosing call chain is the argument of `unawaited(...)`.

Seen in a downstream utilities package: two files carrying `// ignore_for_file: saropa_lints/prefer_await_over_then` for this pattern (cancellation race, first-success race).

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic when the `.then` chain is passed to `unawaited(...)`. Awaited, returned and bare-statement `.then` still lint |
| **Actual** | `[prefer_await_over_then] The .then() chain obscures sequential async logic and complicates error handling. Rewrite with await for clearer control flow.` at each `.then` (derived from source) |

---

## AST Context

```
FunctionDeclaration (raceFirst)
  └─ ... ForStatement
      └─ ExpressionStatement
          └─ MethodInvocation (unawaited)
              └─ ArgumentList
                  └─ MethodInvocation (.catchError)
                      └─ MethodInvocation (.then)  ← reported
```

---

## Root Cause

`runWithReporter` (`stylistic_control_flow_rules.dart:1175-1179`; 17.9.0 lines 1174-1178) is:

```dart
context.addMethodInvocation((node) {
  if (node.methodName.name == 'then') {
    reporter.atNode(node);
  }
});
```

There is no check of the surrounding context: not whether the chain is wrapped in `unawaited(...)`, not whether the enclosing function is `async`, and not whether the result is awaited or returned. The rule therefore cannot tell "a sequential chain that should be awaited" apart from "a deliberately non-suspending race".

---

## Suggested Fix

Before reporting, walk up from the `.then` node through enclosing `MethodInvocation` targets (the `.then(...).catchError(...)` / `.whenComplete(...)` chain) to the outermost chain expression. Skip it when that expression is an argument of a `MethodInvocation` named `unawaited` (ideally resolved to `dart:async`). Optionally also skip when the chain is passed to `.ignore()`. Keep reporting bare `.then` statements, awaited chains and returned chains.

---

## Fixture Gap

`example/lib/stylistic_control_flow/prefer_await_over_then_fixture.dart` is a placeholder (`_bad1092` / `_good1092` contain only TODO comments at lines 108-117), so the rule currently has no real fixture coverage. Add:

1. `await f.then(...)`: expect LINT
2. `return f.then(...)`: expect LINT
3. Bare statement `f.then(print);`: expect LINT
4. `unawaited(f.then(...))`: expect NO lint
5. `unawaited(f.then(...).catchError(...))`: expect NO lint
6. `unawaited(Future<void>(() => f.then(...)))` (the `.then` is nested, not the chain passed to `unawaited`): expect LINT

---

## Changes Made

See Resolution below.

---

## Tests Added

See Resolution below.

---

## Commits

Not committed at time of writing.

---

## Environment

- saropa_lints version: 17.9.0 (resolved in the downstream package). Rule logic re-read at local source 17.13.0: unchanged (lines shifted by +1), so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package (two files, file-level ignores)
- Found by reading source only; the plugin was not run.


---

## Resolution (2026-12-01)

Verdict: confirmed and fixed. Rule logic matched the report (no context check at all).

- `PreferAwaitOverThenRule` (rule version v4) now skips a `.then` chain when the outermost chain expression (climbing through `.catchError`/`.whenComplete`/further `.then` receivers and parentheses) is the argument of `unawaited(...)`, or the chain is ended with `.ignore()`. `unawaited` is matched by name (repo convention; also works on unresolved ASTs).
- Still reported: awaited, returned, bare-statement chains, a `.then` inside a closure within `unawaited(...)`, and a `.then` passed as an argument to another call inside `unawaited(...)`.
- No quick fix exists for this rule, so none changed.
- Fixture: `example/lib/stylistic_control_flow/prefer_await_over_then_fixture.dart` (placeholder replaced, 4 BAD / 3 GOOD).
- Tests: `test/rules/stylistic/stylistic_control_flow_rules_test.dart`, group "prefer_await_over_then behavior" (7 still-firing, 8 exempt, fixture-line cross-check). Run result: 66 passed.
