# BUG: `require_firebase_error_handling` — a try two private calls up is not credited

**Status: Fixed**

Created: 2026-12-04
Rule: `require_firebase_error_handling`
File: `lib/src/rules/packages/firebase_rules.dart` (line ~2488)
Severity: False positive
Rule version: require_firebase_error_handling v3

---

## Summary

The only call chain reaches the Firebase call from inside a try.

---

## Attribution Evidence

```bash
grep -rn "'require_firebase_error_handling'" lib/src/rules/
# lib/src/rules/packages/firebase_rules.dart:2488
```

---

## Reproducer

```dart
void a() { try { _b(); } on Object { log(); } }
void _b() => _c();
void _c() => crashlytics.log('x'); // OK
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

The caller search does not follow two private helpers.

---

## Suggested Fix

Follow private call chains transitively.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/service/anr_telemetry/anr_exit_reporter.dart:138

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Fixed. Caller tracing is now transitive through private helpers that await or return the call (`lib/src/guarded_caller_utils.dart`). The reproducer above is wrong: its Firebase call has no `await`, which this rule never reports; the downstream site is the async form. Tests: `test/rules/caller_and_cache_false_positive_test.dart`.
