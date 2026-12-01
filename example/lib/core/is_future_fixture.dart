// ignore_for_file: unused_element

/// Fixtures for is_future.
library;

import 'dart:async';

// =============================================================================
// BAD: fragile runtime `is Future` checks used to branch async behavior
// =============================================================================

void handleDynamicResult(dynamic result) {
  // expect_lint: is_future
  if (result is Future) {
    result.then((dynamic value) => print(value));
  } else {
    print(result);
  }
}

void handleNegatedCheck(dynamic result) {
  // expect_lint: is_future
  if (result is! Future) {
    print(result);
  } else {
    result.then((dynamic value) => print(value));
  }
}

void handleTypedFutureCheck(dynamic result) {
  // expect_lint: is_future
  if (result is Future<int>) {
    result.then((int value) => print(value));
  }
}

void handleNullableFutureCheck(dynamic result) {
  // isDartAsyncFuture is true for the nullable form Future<T>? too, so this
  // is just as fragile as the non-nullable check and must still be flagged.
  // expect_lint: is_future
  if (result is Future<int>?) {
    result?.then((int value) => print(value));
  }
}

// A custom class that extends Future — used below to document that checking
// against it is intentionally OUT of scope for this rule (see the "Scope
// note" in is_future_rules.dart's class DartDoc: only the literal `Future`
// annotation is matched, supertypes are not walked).
class CustomFuture<T> extends Future<T> {
  @override
  Stream<T> asStream() => throw UnimplementedError();

  @override
  Future<T> catchError(Function onError, {bool Function(Object)? test}) =>
      throw UnimplementedError();

  @override
  Future<R> then<R>(FutureOr<R> Function(T) onValue, {Function? onError}) =>
      throw UnimplementedError();

  @override
  Future<T> timeout(Duration timeLimit, {FutureOr<T> Function()? onTimeout}) =>
      throw UnimplementedError();

  @override
  Future<T> whenComplete(FutureOr<void> Function() action) =>
      throw UnimplementedError();
}

// =============================================================================
// GOOD: FutureOr<T> + await handles both sync and async cases uniformly
// =============================================================================

Future<void> handleFutureOr(FutureOr<Object?> result) async {
  // Near-miss: FutureOr<T> is NOT a Future — awaiting it directly is the
  // correct, non-fragile way to unify sync and async values.
  final Object? value = await result;
  print(value);
}

/// A synchronous interface whose contract forbids an `async` implementation —
/// the reason the narrowing below cannot be replaced by `await`.
abstract class SyncReader {
  int? tryReadSync(FutureOr<int> value);
}

class EagerReader implements SyncReader {
  // GOOD (v2 exemption): the value is ALREADY typed FutureOr<int>, and this
  // override cannot be made async without breaking the SyncReader contract,
  // so `is Future<int>` is the only way to narrow it. The rule must stay
  // silent here — no expect_lint marker.
  @override
  int? tryReadSync(FutureOr<int> value) {
    if (value is Future<int>) {
      return null; // Not yet available synchronously.
    }
    return value; // Promoted to int by the narrowing above.
  }
}

FutureOr<String> _label(FutureOr<String> value) {
  // GOOD (v2 exemption), negated form: `is!` narrowing of a FutureOr<T> value
  // is the same legitimate idiom and is likewise not reported.
  if (value is! Future<String>) {
    return value.toUpperCase();
  }
  return value;
}

void handleMismatchedFutureOrArgument(FutureOr<int> value) {
  // BAD: the value is FutureOr<int> but the check names Future<String>, so
  // this is NOT a narrowing of that FutureOr — the exemption does not apply.
  // expect_lint: is_future
  if (value is Future<String>) {
    print(value);
  }
}

class Dedupe {
  final Map<Object, Future<Object?>> _inFlight = <Object, Future<Object?>>{};

  Future<T> run<T>(Object key, Future<T> Function() fn) {
    // GOOD (v3 exemption): the lookup is statically Future<Object?>?, so this
    // is a null test plus a type-argument downcast, not a probe of whether an
    // untyped value is asynchronous - no expect_lint marker.
    final Future<Object?>? pending = _inFlight[key];
    if (pending is Future<T>) return pending;
    final Future<T> created = fn();
    _inFlight[key] = created;
    return created;
  }
}

void handleObjectValueCheck(Object? result) {
  // BAD: Object? carries no static evidence of being asynchronous, so the v3
  // exemption for Future-typed values must not reach it.
  // expect_lint: is_future
  if (result is Future<int>) {
    print(result);
  }
}

void handleUnrelatedTypeCheck(dynamic result) {
  // Near-miss: type-checking against an unrelated type is not what this
  // rule targets.
  if (result is String) {
    print(result);
  }
}

void handleCustomFutureSubclassCheck(dynamic result) {
  // Out of scope by design: this rule only matches the literal `Future`
  // annotation and does not walk supertypes, so a custom Future subclass
  // written by the author is not flagged (see the class DartDoc's "Scope
  // note" in is_future_rules.dart for why).
  if (result is CustomFuture) {
    print(result);
  }
}
