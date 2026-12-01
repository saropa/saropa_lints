# BUG: `is_future` — false positive on a generic downcast of a value already statically typed `Future`

**Status: Fixed (v3, 17.14.0)**

Created: 2026-12-01
Rule: `is_future`
File: `lib/src/rules/core/is_future_rules.dart` (line ~157)
Severity: False positive
Rule version: v2 | Since: v14.3.3 | Updated: v14.3.4

---

## Summary

The rule reports `v is Future<T>` where `v` is statically `Future<Object?>?`. The value is already known to be asynchronous; the test is a null check plus a downcast of the type argument, not a sync-versus-async probe of an untyped value.

---

## Attribution Evidence

```bash
grep -rn "'is_future'" lib/src/rules/
# lib/src/rules/core/is_future_rules.dart:109:    'is_future',
```

**Rule class:** `IsFutureRule`

---

## Reproducer

```dart
class Dedupe {
  final Map<Object, Future<Object?>> _inFlight = <Object, Future<Object?>>{};

  Future<T> run<T>(Object key, Future<T> Function() fn) {
    final v = _inFlight[key]; // static type: Future<Object?>?
    if (v is Future<T>) return v; // LINT today, should be OK
    final Future<T> f = fn();
    _inFlight[key] = f;
    return f;
  }
}
```

Real site: saropa_dart_utils `lib/async/idempotent_async_utils.dart`.

**Frequency:** Always

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | `[is_future] Runtime "is Future" type check used to branch on whether an untyped value is asynchronous...` |

The correction message (type the value as `FutureOr<T>` and `await` it) does not apply: the function returns the future itself, and the map cannot carry a per-entry `T`.

---

## Root Cause

`_isFutureOrNarrowing` returns false for any value type that is not `FutureOr` (line ~174), so a value typed `Future<X>` or `Future<X>?` falls through to `reporter.atNode`. The rule's stated target ("no static evidence of being asynchronous") is not what the code checks.

---

## Suggested Fix

Also return without reporting when the tested expression's static type is `Future` (`valueType.isDartAsyncFuture`, which includes the nullable form). Keep reporting `dynamic`, `Object`, and `Object?`.

---

## Fixture Gap

Add expect-NO-lint: `Future<Object?>? v; if (v is Future<int>) ...`. Keep expect-LINT: `Object? v; if (v is Future<int>) ...`.

---

## Environment

- saropa_lints version: constraint `^17.10.0` in the triggering project
- Dart SDK version: 3.14.0
- Triggering project: saropa_dart_utils

---

## Resolution

Confirmed and fixed (rule v3). The report was accurate: `_isFutureOrNarrowing` only exempted `FutureOr` values, so a `Future<X>` / `Future<X>?` value fell through to the report.

- `IsFutureRule` now returns early when the tested expression's static type satisfies `isDartAsyncFuture` (covers the nullable form). `dynamic`, `Object` and `Object?` still report.
- Regression tests: `test/rules/core/is_future_test.dart` (Future<Object?>? downcast, negated non-null Future, Object? still fires).
- Fixture: `example/lib/core/is_future_fixture.dart` (`Dedupe.run` expect-no-lint, `handleObjectValueCheck` expect-lint).
- Not changed: `FutureOr<Object?>` tested against `Future<T>` (argument mismatch) still reports; outside this report's scope.
