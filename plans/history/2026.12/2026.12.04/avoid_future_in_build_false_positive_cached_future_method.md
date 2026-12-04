# BUG: `avoid_future_in_build` — a keyed cached future passed to future: is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_future_in_build`
File: `lib/src/rules/core/async_rules.dart` (line ~4973)
Severity: False positive
Rule version: avoid_future_in_build v3

---

## Summary

The called member returns a future cached by key, so no new future is created per build.

---

## Attribution Evidence

```bash
grep -rn "'avoid_future_in_build'" lib/src/rules/
# lib/src/rules/core/async_rules.dart:4973
```

---

## Reproducer

```dart
final Map<String, Future<int>> _cache = {};
Future<int> _load(String k) => _cache.putIfAbsent(k, () async => 1);
Widget build(BuildContext context) => FutureBuilder<int>(
  future: _load('a'), // OK, reported today
  builder: (_, __) => const SizedBox(),
);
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

The rule flags a method call in `future:` without resolving the target body.

---

## Suggested Fix

Skip same-library targets that return a field or a `putIfAbsent` / `??=` cached value.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/static_data/curious_facts/curious_fact_list_section.dart:156
- lib/components/static_data/inspirational_quote/inspirational_quote_list_section.dart:162
- lib/components/static_data/interesting_vocabulary/interesting_vocabulary_list_section.dart:156
- lib/components/static_data/mental_model/mental_model_list_section.dart:116

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Fixed. A same-file, non-async target is skipped when every value it returns is cached: a field reassigned only under a `== null` test, `??=`, or `storedMap.putIfAbsent` (`lib/src/cached_future_utils.dart`). Targets in other files or on other objects still report. Tests: `test/rules/caller_and_cache_false_positive_test.dart`.
