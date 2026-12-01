# BUG: `avoid_future_ignore` — false positive when the same future is also awaited

**Status: Fixed**

Created: 2026-12-01
Rule: `avoid_future_ignore`
Severity: False positive

---

## Summary

`ignore()` is called on a `Completer.future` only to mark an early error as handled; the same
future is awaited later in the function, so the error is not discarded.

## Reproducer

```dart
Future<T> race<T>(Future<T> Function() fn, Completer<T> c) async {
  c.future.ignore(); // LINT, should be OK: awaited below
  final T result = await fn();
  if (!c.isCompleted) c.complete(result);
  return await c.future;
}
```

## Expected

No report when the receiver of `ignore()` is also awaited or returned in the same function body.

## Source

`saropa_dart_utils`, `lib/datetime/timebox_exception.dart` (`timebox`).

## Resolution

Confirmed: the rule reported every `ignore()` on a Future-typed target without looking at later uses.

Fixed in `lib/src/rules/core/async_rules.dart` (rule v7). No report when the same future is awaited
or returned later in the same function body. "Same" means a local, parameter, field, or
`Completer.future` path resolving to the same elements. Still reported: method-call receivers,
hand-written getters, reassignment in between, await only before the `ignore()`, only inside a
closure, in an exclusive branch, or after the `ignore()` block has exited. Quick fix unchanged.

Tests: `test/rules/core/avoid_future_ignore_consumed_later_test.dart`.
Fixture: `example/lib/async/avoid_future_ignore_fixture.dart`.

The `// ignore:` in `saropa_dart_utils` `lib/datetime/timebox_exception.dart` can be removed once
this ships.
