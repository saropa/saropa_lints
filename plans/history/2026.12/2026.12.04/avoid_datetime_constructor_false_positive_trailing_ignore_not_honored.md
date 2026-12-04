# BUG: `avoid_datetime_constructor` — a trailing ignore with a reason does not suppress the report

**Status: Open**

Created: 2026-12-04
Rule: `avoid_datetime_constructor`
File: `lib/src/rules/data/json_datetime_rules.dart` (line ~2240)
Severity: False positive
Rule version: avoid_datetime_constructor v3

---

## Summary

The line carries a trailing ignore with a reason and is still reported.

---

## Attribution Evidence

```bash
grep -rn "'avoid_datetime_constructor'" lib/src/rules/
# lib/src/rules/data/json_datetime_rules.dart:2240
```

---

## Reproducer

```dart
final d = DateTime(2000, 1, 1); // ignore: saropa_lints/avoid_datetime_constructor -- curated value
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

Not determined.

---

## Suggested Fix

Check ignore handling for this rule at the cited site.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/models/system/public_holiday/public_holiday_date.dart:56

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Not rule-specific: an engine suppression bug in `IgnoreUtils._hasTrailingIgnoreComment` (`lib/src/ignore_utils.dart`). The triggering site is `=> c ? DateTime(y, m, d).addDays((n ?? 1) - 1) : null; // ignore: ...`. A trailing comment hangs off the first token AFTER it, but the forward walk stopped after 10 tokens, short of the comment; an expression body has no containing Statement, so the statement-level fallback could not catch it. The ` -- reason` suffix was not the cause. The walk is now bounded by the node's line (stops at the first token past it, or EOF) with a 2000-token safety cap. Reproduced and verified with `scan --resolve`. Regression tests in `test/utils/ignore_utils_test.dart` (the far-trailing case fails with the old cap of 10); fixture case added to `example/lib/json_datetime/avoid_datetime_constructor_fixture.dart`.
