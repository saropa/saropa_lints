# BUG: `require_app_lifecycle_handling` — inner subscriptions canceled in onCancel are not attributed

**Status: Fixed**

Created: 2026-12-04
Rule: `require_app_lifecycle_handling`
File: `lib/src/rules/architecture/lifecycle_rules.dart` (line ~664)
Severity: False positive
Rule version: require_app_lifecycle_handling v5

---

## Summary

`dispose` cancels the outer subscription. Inner ones are canceled in the stream `onCancel`.

---

## Attribution Evidence

```bash
grep -rn "'require_app_lifecycle_handling'" lib/src/rules/
# lib/src/rules/architecture/lifecycle_rules.dart:664
```

---

## Reproducer

```dart
void wire(StreamController<int> c, Stream<int> source) {
  StreamSubscription<int>? inner;
  c.onListen = () => inner = source.listen(c.add);
  c.onCancel = () => inner?.cancel(); // OK
}
```

Reduced from source reading. Not run.

**Frequency:** Always, for these patterns.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | Diagnostic reported |

---

## Root Cause

`onCancel` cancellation is not linked to the inner subscriptions.

---

## Suggested Fix

Accept cancellation inside a `StreamController.onCancel` callback.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/user/user_profile_avatar.dart:92

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Rule v6. A subscription stored in a variable or list that a `StreamController` `onCancel` callback cancels counts as cleaned up. The triggering file checked: no diagnostic. Regression tests: `test/rules/code_quality/batch_fp_fixes_2026_12_04_test.dart`.
