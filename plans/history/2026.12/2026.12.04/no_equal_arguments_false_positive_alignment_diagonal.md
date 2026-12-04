# BUG: `no_equal_arguments` — Alignment(d, d) is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `no_equal_arguments`
File: `lib/src/rules/data/equality_rules.dart` (line ~439)
Severity: False positive
Rule version: no_equal_arguments v5

---

## Summary

Equal arguments name a diagonal point.

---

## Attribution Evidence

```bash
grep -rn "'no_equal_arguments'" lib/src/rules/
# lib/src/rules/data/equality_rules.dart:439
```

---

## Reproducer

```dart
Alignment f(double d) => Alignment(d, d); // OK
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

`Alignment` is missing from the idiomatic callee list.

---

## Suggested Fix

Add `Alignment` and `AlignmentDirectional`.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Must Still Be Flagged

- [no_equal_arguments_fixture.dart:141-146](../example/lib/equality/no_equal_arguments_fixture.dart#L141): `setPosition(value, value)`. The callee is not on an idiomatic list.

Verdicts come from reading the rule source. Not run.

---

## Triggering Sites (downstream app)

- lib/components/splash/spin_and_settle_start_frame.dart:36

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

`Alignment` and `AlignmentDirectional` added to the idiomatic callee list (rule v6).
