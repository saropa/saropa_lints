# BUG: `avoid_datetime_constructor` — False positive on safe calendar arithmetic and range-checked components

**Status: Open**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `avoid_datetime_constructor`
File: `lib/src/rules/data/json_datetime_rules.dart` (line ~2198)
Severity: False positive — High (forces `// ignore:` on standard month-iteration and day-stepping idioms)
Rule version: v1 | Since: v14.3.14 | Updated: v14.3.14

---

## Summary

The rule still reports `DateTime(...)` calls that cannot produce a silently wrong date:

1. Components from a valid `DateTime` with the **day omitted** (`DateTime(d.year, d.month)`), so day defaults to 1, which exists in every month.
2. Day arithmetic with a **non-literal int offset** (`DateTime(d.year, d.month, d.day + stepDays)`). Only `± IntegerLiteral` is accepted today, though rollover is the same for any int.
3. **Month arithmetic when the day is omitted** (`DateTime(d.year, d.month + 1)`). The fixture rightly flags `DateTime(dt.year, dt.month + 1, dt.day)` (Jan 31 + 1 month gives Mar 3), but with day 1 the result is always the 1st of the target month.
4. Components that were **range-checked before the call** by an exiting guard (`if (month < 1 || month > 12) return ...;`). The rule's own correction message says "validate ranges before calling the constructor", but the rule only recognizes validation done after the call (`isRoundTripValidated`).
5. **Implicit-`this` getters inside an `extension on DateTime`** (`DateTime(year, month, day)` in a `startOfDay` getter). These are the same validated components as `this.year, this.month, this.day`, but `_matchPropertyAccess` only matches `PropertyAccess` / `PrefixedIdentifier`, not a bare `SimpleIdentifier` that resolves to a `DateTime` getter.
6. **Only the year varies** (`DateTime(year)`, `DateTime.utc(targetYear)`, `DateTime(yearVal, 1, 4)`). A year cannot roll over; month/day are omitted (default 1) or in-range literals.
7. **In-range `const` identifiers** in month/day/time positions (`DateTime.december`, `DateConstants.decemberLastDay`, `DateConstants.maxHour`). `allLiteralsInRange` accepts only `IntegerLiteral` nodes, so named constants with the same values fail.
8. **Days-in-month idiom** `DateTime(y, m + 1, 0).day`. Day 0 / month + 1 overflow IS the computation (last day of month `m`), and only `.day` of the result is read, so no silently wrong date can escape.

Related history (both closed, neither covers these shapes): `plans/history/2026.08/2026.08.28/avoid_datetime_constructor_false_positive_components_from_valid_datetime.md`, `plans/history/2026.10/2026.10.29/avoid_datetime_constructor_false_positive_round_trip_validated_components.md`.

---

## Attribution Evidence

```bash
grep -rn "'avoid_datetime_constructor'" lib/src/rules/
# lib/src/rules/data/json_datetime_rules.dart:2236:    'avoid_datetime_constructor',
```

**Emitter registration:** `lib/src/rules/data/json_datetime_rules.dart:2236`
**Rule class:** `AvoidDateTimeConstructorRule` (`json_datetime_rules.dart:2198`), registered at `lib/saropa_lints.dart:2904`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.

// (1) Day omitted, components from a valid DateTime.
DateTime firstOfMonth(DateTime d) =>
    DateTime(d.year, d.month); // LINT, but should NOT lint

// (2) Day arithmetic with an int variable (literal offsets already pass).
DateTime stepDays(DateTime d, int n) =>
    DateTime(d.year, d.month, d.day + n); // LINT, but should NOT lint

// (3) Month arithmetic with the day omitted (day 1 always exists).
DateTime nextMonthStart(DateTime d) =>
    DateTime(d.year, d.month + 1); // LINT, but should NOT lint

// (4) Range-checked before the call; day is a const in-range value.
const int minDaysInAnyMonth = 28;
DateTime? someDayOf({required int year, required int month}) {
  if (month < 1 || month > 12) return null;
  return DateTime(year, month, minDaysInAnyMonth); // LINT, but should NOT lint
}

// Must keep linting:
DateTime sameDayNextMonth(DateTime d) =>
    DateTime(d.year, d.month + 1, d.day); // LINT (Jan 31 -> Mar 3), correct
DateTime fromInput(int y, int m, int d) => DateTime(y, m, d); // LINT, correct

// (5) Implicit-this getters in an extension on DateTime.
extension Bounds on DateTime {
  DateTime get startOfDay => DateTime(year, month, day); // LINT, but should NOT lint
  DateTime get startOfMonth => DateTime(year, month); // LINT, but should NOT lint
}

// (6) Only the year varies.
DateTime jan4(int y) => DateTime(y, 1, 4); // LINT, but should NOT lint

// (7) In-range const identifiers.
DateTime lastOfYear(DateTime d) =>
    DateTime(d.year, DateTime.december, 31); // LINT, but should NOT lint

// (8) Days-in-month idiom: overflow is the computation, only .day escapes.
int daysIn(int y, int m) => DateTime(y, m + 1, 0).day; // LINT, but should NOT lint
```

**Frequency:** Always, for these shapes.

Downstream sites (saropa_dart_utils, all currently carrying `// ignore:`):

| File:line | Shape |
|---|---|
| `lib/datetime/date_time_list_extensions.dart:33` `DateTime(current.year, current.month, current.day + stepDays)` | (2) |
| `lib/datetime/date_time_more_extensions.dart:32` `DateTime(now.year, now.month, now.day - n)` | (2) |
| `lib/datetime/date_time_more_extensions.dart:68,70` `DateTime(start.year, start.month)` | (1) |
| `lib/datetime/date_time_more_extensions.dart:75` `DateTime(d.year, d.month + 1)` | (3) |
| `lib/datetime/date_time_utils.dart:310` `DateTime(someDayNextMonth.year, someDayNextMonth.month)` | (1) |
| `lib/datetime/date_time_range_utils.dart:52` `DateTime(year, month)` after `if (month < DateConstants.minMonth \|\| month > DateConstants.maxMonth) return false;` | (4) |
| `lib/datetime/date_time_range_utils.dart:55` `DateTime(year, month + 1)` after the same guard | (4)+(3) |
| `lib/datetime/date_time_utils.dart:301` `DateTime(year, month, DateConstants.minDaysInAnyMonth)` after the same guard | (4) |
| `lib/datetime/date_time_fiscal_extensions.dart:24` `DateTime(fy, startMonth)` after `if (startMonth < 1 \|\| startMonth > DateConstants.maxMonth) return ...;` | (4)+(6) |
| `lib/datetime/business_calendar_utils.dart:141`, `sla_calculator_utils.dart:193`, `date_time_business_days_utils.dart:37`, `calendar_heatmap_utils.dart:115` `DateTime(d.year, d.month, d.day ± n)` | (2) |
| `lib/datetime/date_time_week_extensions.dart:52` `DateTime(monday.year, monday.month, monday.day + (weekVal - 1) * 7)` | (2) |
| `lib/datetime/date_time_bounds_extensions.dart:15,156`, `date_time_comparison_extensions.dart:89`, `date_time_calendar_extensions.dart:67` `DateTime(year, month, day)` / `DateTime.utc(year, month, day)` | (5) |
| `lib/datetime/date_time_bounds_extensions.dart:68`, `date_time_extensions.dart:35`, `date_time_week_extensions.dart:12` `DateTime(year, month)` | (5)+(1) |
| `lib/datetime/date_time_bounds_extensions.dart:41`, `date_time_calendar_extensions.dart:55` `DateTime(year, month, day - k)` | (5)+(2) |
| `lib/datetime/date_time_bounds_extensions.dart:21,169`, `date_time_calendar_extensions.dart:177` `DateTime(year, month, day, <time from constants / another DateTime / TimeOfDay>)` | (5) |
| `lib/datetime/date_time_bounds_extensions.dart:209` `DateTime(0, month, day)` | (5) |
| `lib/datetime/date_time_bounds_extensions.dart:129`, `date_time_extensions.dart:153`, `date_time_fiscal_extensions.dart:21`, `date_time_calendar_extensions.dart:65,95` `DateTime(year)` / `DateTime.utc(targetYear)` | (6) |
| `lib/datetime/date_time_week_extensions.dart:45` `DateTime(yearVal, 1, 4)` | (6) |
| `lib/datetime/date_time_bounds_extensions.dart:135`, `date_time_extensions.dart:171`, `date_time_fiscal_extensions.dart:33`, `date_time_calendar_extensions.dart:89` `DateTime(year, DateTime.december, DateConstants.decemberLastDay, ...)` | (6)+(7) |
| `lib/datetime/billing_cycle_utils.dart:33`, `recurrence_iterator_utils.dart:211` `DateTime(year, month + 1, 0).day` | (8) |

Also suppressed downstream but **not** proposed for a detector change (the rule cannot prove these and they are deliberate): month + day overflow by design in `iso_interval_parse_utils.dart:34,45` and `recurrence_iterator_utils.dart:239,251`; values bounded by other code (`monthDayCount` days, quarter-derived months, clamped billing day) in `date_time_bounds_extensions.dart:52,76,103,113`, `date_time_fiscal_extensions.dart:40`, `billing_cycle_utils.dart:55`, `date_time_week_extensions.dart:50`, `date_time_extensions.dart:204`.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic for shapes (1) to (8); `DateTime(d.year, d.month + 1, d.day)` and raw unvalidated ints still lint |
| **Actual** | `[avoid_datetime_constructor] The DateTime constructor silently rolls over out-of-range values ...` on every call above |

---

## AST Context

```
FunctionDeclaration (nextMonthStart)
  └─ ExpressionFunctionBody
      └─ InstanceCreationExpression (DateTime)   ← reported
          └─ ArgumentList (2 args)
              ├─ PrefixedIdentifier (d.year)
              └─ BinaryExpression (d.month + 1)
```

---

## Root Cause

`runWithReporter` (`json_datetime_rules.dart:2253-2280`) exempts only three cases: `allLiteralsInRange`, `componentsFromValidDateTime` and `isRoundTripValidated`.

- `componentsFromValidDateTime` returns false whenever there are fewer than 3 args (`json_datetime_rules.dart:2348`, `if (args.length < 3) return false;`). That excludes shapes (1) and (3), although an omitted day is the safest possible day.
- `_matchDateComponent` allows arithmetic only on position 2 (`allowArithmetic: i == 2`, line 2365) and only when the other operand is an `IntegerLiteral` (lines 2410-2415). That excludes shape (2) (`d.day + n`) and shape (3) (`d.month + 1`).
- `allLiteralsInRange` (line 2317) accepts only `IntegerLiteral` nodes, so a `const int` identifier with an in-range value (`DateConstants.minDaysInAnyMonth == 28`) fails (line 2327).
- Nothing looks at statements before the call. `isRoundTripValidated` (line 2287) scans only statements after the declaration, so a preceding exiting range guard (shape 4) is ignored, contrary to the correction message at lines 2245-2248.
- The year position is never special-cased, although the year itself never rolls over (only month/day/time overflow carries into it). That is shape (6).
- `_matchPropertyAccess` (line 2424) handles `PropertyAccess` and `PrefixedIdentifier` only. Inside `extension on DateTime`, `year`/`month`/`day` are `SimpleIdentifier`s whose element is the `DateTime` getter on the implicit `this`, so shape (5) never matches.
- No exemption considers how the result is consumed. For shape (8), `.day` on `DateTime(y, m + 1, 0)` cannot expose a wrong date because the normalization is the intended output.

---

## Suggested Fix

Replace the all-or-nothing positional checks with a per-position "safe component" test. Report only when some position is unsafe.

1. **Year (pos 0):** any `int` expression is safe. It cannot roll over.
2. **Month (pos 1):** safe if it is an in-range int literal, an in-range const value (`computeConstantValue()` on the identifier's element), `X.month` on a core-`DateTime` receiver, or an identifier guarded by a preceding exiting `if` in the same function body whose condition compares that identifier with both `<`/`<=` and `>`/`>=` (same toSource-style check as `isRoundTripValidated`, reversed in direction). `X.month ± intLiteral` and `guarded ± intLiteral` are safe **only when the day is omitted or is a safe literal/const in 1..28**. This keeps `DateTime(dt.year, dt.month + 1, dt.day)` (fixture line 51) linting.
3. **Day (pos 2):** safe if omitted, an int literal/const in 1..28 (or in range when month is a literal), `X.day`, or `X.day ± <any int-typed expression>`. Day arithmetic on a valid date is always intended calendar rollover.
4. **Same-receiver requirement:** keep it when both month and day come from `DateTime` getters. When the day is omitted, the year/month receivers only need to be core `DateTime`.
5. Positions 3+ unchanged, except that in-range const identifiers (`computeConstantValue()`) count as literals in every position (shape 7).
6. **Implicit `this`:** in `_matchPropertyAccess`, also accept a `SimpleIdentifier` named `year`/`month`/`day` whose `element` is a getter declared on core `DateTime` and whose enclosing `ExtensionDeclaration.onType` is core `DateTime` (use the receiver source `this` so the same-receiver check still works). Shape (5).
7. **Days-in-month idiom:** skip when the `InstanceCreationExpression`'s parent is a `PropertyAccess` reading `.day` and the day argument is the literal `0`. Shape (8).

Keep the change inside `AvoidDateTimeConstructorRule`'s static helpers so `AvoidDateTimeConstructorUnvalidatedRule` (which calls `componentsFromValidDateTime` at line 2569) picks it up. See the companion report `bugs/avoid_datetime_constructor_unvalidated_false_positive_local_reassignment_and_shared_component_gaps.md`.

Note: fixture line 47 (`DateTime(dt.year, dt.month, 15)`, currently `expect_lint`) would flip to OK under rule 3. Either accept that (day 15 exists in every month) or restrict the literal-day relaxation to the omitted-day case. Maintainer call.

---

## Fixture Gap

`example/lib/json_datetime/avoid_datetime_constructor_fixture.dart` should add:

1. `DateTime(dt.year, dt.month)`: expect NO lint
2. `DateTime(dt.year, dt.month, dt.day + n)` with `int n`: expect NO lint
3. `DateTime(dt.year, dt.month + 1)`: expect NO lint
4. `DateTime(dt.year, dt.month + 1, dt.day)`: expect LINT (already present, keep)
5. `if (month < 1 || month > 12) return null; DateTime(year, month)`: expect NO lint
6. Same as 5 without the guard: expect LINT
7. `DateTime(year, month, kTwentyEight)` with `const kTwentyEight = 28` after the guard: expect NO lint
8. Guard that does not exit (`if (month > 12) print('x');`): expect LINT
9. `extension on DateTime { DateTime get s => DateTime(year, month, day); }`: expect NO lint
10. `DateTime(y)` and `DateTime(y, 1, 4)` with `int y`: expect NO lint
11. `DateTime(d.year, DateTime.december, 31)`: expect NO lint
12. `DateTime(y, m + 1, 0).day`: expect NO lint; `DateTime(y, m + 1, 0)` used as a date: expect LINT

---

## Changes Made

_Not yet. Open report._

---

## Tests Added

_Not yet. Open report._

---

## Commits

_Not yet. Open report._

---

## Environment

- saropa_lints version: 17.9.0 (installed in downstream `pubspec.lock`); rule logic re-read at local HEAD 17.13.0. `git diff v17.9.0 HEAD` shows no change to `AvoidDateTimeConstructorRule` (only a brace-style edit in the unvalidated rule), so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: saropa_dart_utils (`d:\src\saropa_dart_utils`), sites listed in the Reproducer table

---

## Resolution (2026-12-01) — Fixed, with two deviations from the suggested fix

Status: Closed. Rule logic is now one shared `AvoidDateTimeConstructorRule.hasSafeComponents` in `json_datetime_rules.dart`, used by both rules. Shapes 1-8 no longer report; tests in `test/rules/data/avoid_datetime_constructor_safe_components_test.dart`, fixtures extended in `example/lib/json_datetime/avoid_datetime_constructor_fixture.dart`.

Deviations (suggested fix would have hidden real rollovers):
- Year "any int is safe" was not applied when the day comes from a DateTime. `DateTime(y, d.month, d.day)` rolls Feb 29 into Mar 1 in a non-leap `y`, so year must be `d.year` (or a constant leap year such as `0`, covering `DateTime(0, month, day)`).
- A literal or const day is bounded per month, not 1..28 everywhere: 1..28 when the month is not a constant, the real non-leap length when it is. `DateTime(y, 2, 29)` still reports.
- Range guards are checked by value: both bounds must be present and inside the position's range (`m < 0 || m > 99` does not count), `&&` conditions do not count, and a variable written anywhere in the function is rejected.
- Fixture line `DateTime(dt.year, dt.month, 15)` flipped to OK (day 15 exists in every month).
