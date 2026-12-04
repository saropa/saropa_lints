# BUG: `avoid_unsafe_reduce` — reduce on a mapped non-empty literal is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_unsafe_reduce`
File: `lib/src/rules/data/collection_rules.dart` (line ~1257)
Severity: False positive
Rule version: avoid_unsafe_reduce v7

---

## Summary

`.map` keeps the length of a four-element literal.

---

## Attribution Evidence

```bash
grep -rn "'avoid_unsafe_reduce'" lib/src/rules/
# lib/src/rules/data/collection_rules.dart:1257
```

---

## Reproducer

```dart
double f(double x) => [1.0, 2.0, 3.0, 4.0].map((v) => v * x).reduce(max); // OK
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

Only a direct literal receiver is exempt.

---

## Suggested Fix

Look through length-preserving calls such as `map`.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Must Still Be Flagged

- [avoid_unsafe_reduce_fixture.dart:5-10](../example/lib/collection/avoid_unsafe_reduce_fixture.dart#L5): `reduce` on a list not proven non-empty.
- [avoid_unsafe_reduce_fixture.dart:52-57](../example/lib/collections/avoid_unsafe_reduce_fixture.dart#L52): `reduce` on a spread literal.

No local fixture covers the `.map` path. Both must stay reported:

```dart
// expect_lint: avoid_unsafe_reduce
int filtered() => [1, 2, 3].where((n) => n > 9).reduce((a, b) => a + b);

// expect_lint: avoid_unsafe_reduce
int mappedSpread(List<int> maybeEmpty) =>
    [...maybeEmpty].map((n) => n).reduce((a, b) => a + b);
```

Verdicts come from reading the rule source. Not run.

---

## Triggering Sites (downstream app)

- lib/components/primitive/dialog/circle_reveal_clipper.dart:16

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Fixed-size literals are followed through `map`/`toList`/`toSet`/`cast`/`reversed` (rule v8). Filtered and spread literals are still reported.
