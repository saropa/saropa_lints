# BUG: `avoid_datetime_constructor_unvalidated` — False positive on reassignment of an existing local and on safe component shapes

**Status: Open**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `avoid_datetime_constructor_unvalidated`
File: `lib/src/rules/data/json_datetime_rules.dart` (line ~2497)
Severity: False positive — High (forces `// ignore:` in date-iteration loops)
Rule version: v1 | Since: v14.4.0 | Updated: v14.4.0

---

## Summary

Three independent defects:

1. `_isConsumedInline` treats `local = DateTime(...)` (assignment to an existing **local variable**) as inline consumption, while `final local = DateTime(...)` is exempt. Both leave the value in a local where components can be checked, which is the rule's stated criterion ("without being assigned to a local variable", class doc at `json_datetime_rules.dart:2478-2483`).
2. The rule reuses `AvoidDateTimeConstructorRule.componentsFromValidDateTime` (line 2569), so it inherits that helper's gaps: day omitted (`DateTime(d.year, d.month)`), non-literal day offsets (`d.day + n`), and month arithmetic with the day omitted (`d.month + 1`). See `bugs/avoid_datetime_constructor_false_positive_calendar_arithmetic_and_prevalidated_components.md`. Fixing the helper there also fixes this rule for those shapes (including that report's shapes 5-7: implicit-`this` getters, year-only variation, const identifiers).
3. A `ConditionalExpression` parent is always treated as inline consumption (line 2603), even when the conditional itself initializes a local (`final DateTime shifted = base.isUtc ? DateTime.utc(...) : DateTime(...);`). The value lands in a local exactly as with a plain initializer.

---

## Attribution Evidence

```bash
grep -rn "'avoid_datetime_constructor_unvalidated'" lib/src/rules/
# lib/src/rules/data/json_datetime_rules.dart:2534:    'avoid_datetime_constructor_unvalidated',
```

**Emitter registration:** `lib/src/rules/data/json_datetime_rules.dart:2534`
**Rule class:** `AvoidDateTimeConstructorUnvalidatedRule` (`json_datetime_rules.dart:2497`), registered at `lib/saropa_lints.dart:2905`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.

// Defect 1 (combined with defect 2's d.day + n): local reassignment in a loop.
Iterable<DateTime> range(DateTime start, DateTime end, int step) sync* {
  DateTime current = start;
  while (!current.isAfter(end)) {
    yield current;
    current = DateTime(current.year, current.month, current.day + step); // LINT, should NOT
  }
}

// Defect 1 in isolation (raw ints, so the primary rule still applies; this
// rule should not, because the value lands in a local).
DateTime? build(int y, int m, int d) {
  DateTime date;
  date = DateTime(y, m, d); // LINT, should NOT (same as `final date = ...`)
  if (date.month != m || date.day != d) return null;
  return date;
}

// Defect 2: returned directly, but components are from a valid DateTime with the day omitted.
DateTime firstOfMonth(DateTime d) => DateTime(d.year, d.month); // LINT, should NOT

// Must keep linting:
class Holder { DateTime? when; }
void store(Holder h, int y, int m) => h.when = DateTime(y, m); // LINT, correct (field)
DateTime raw(int y, int m, int d) => DateTime(y, m, d);        // LINT, correct
```

**Frequency:** Always, for these shapes.

Downstream sites (saropa_dart_utils, currently carrying `// ignore:`):

| File:line | Cause |
|---|---|
| `lib/datetime/date_time_list_extensions.dart:33` `current = DateTime(current.year, current.month, current.day + stepDays);` | defects 1 + 2 |
| `lib/datetime/date_time_more_extensions.dart:75` `d = DateTime(d.year, d.month + 1);` | defects 1 + 2 |
| `lib/datetime/date_time_utils.dart:310` `return DateTime(someDayNextMonth.year, someDayNextMonth.month);` | defect 2 |
| `lib/datetime/date_time_business_days_utils.dart:37` `current = DateTime(current.year, current.month, current.day + step);` | defects 1 + 2 |
| `lib/datetime/iso_interval_parse_utils.dart:34,45` `final DateTime shifted = base.isUtc ? DateTime.utc(...) : DateTime(...);` | defect 3 |
| `lib/datetime/date_time_bounds_extensions.dart:41`, `calendar_heatmap_utils.dart:115` `return DateTime(year, month, day - delta);` | defect 2 (companion shapes 2/5) |
| `lib/datetime/date_time_extensions.dart:153,171`, `date_time_fiscal_extensions.dart:21,33` `return DateTime(year ...)` with const/omitted month and day | defect 2 (companion shapes 6/7) |

Other downstream suppressions of this rule (returns of deliberately overflowed or externally bounded components, e.g. `recurrence_iterator_utils.dart:239,251`, `date_time_bounds_extensions.dart:52,76,103,113`) are not proposed for a detector change.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic when the result is assigned to a local (declared or reassigned), or when components are safe per the companion report |
| **Actual** | `[avoid_datetime_constructor_unvalidated] This DateTime constructor result is consumed directly without being assigned to a local variable ...` at each site |

---

## AST Context

```
WhileStatement
  └─ Block
      └─ ExpressionStatement
          └─ AssignmentExpression (current = ...)
              ├─ SimpleIdentifier (current)  → LocalVariableElement
              └─ InstanceCreationExpression (DateTime)  ← reported
```

---

## Root Cause

`_isConsumedInline` (`json_datetime_rules.dart:2579-2610`):

```dart
if (parent is AssignmentExpression) {
  return parent.leftHandSide != node;
}
```

Every right-hand side of an assignment returns true, whatever the target. The `VariableDeclaration` branch just above (lines 2595-2600) already separates locals (exempt) from fields (reported). The assignment branch has no such distinction.

Defect 2: the early exits at lines 2565-2571 call the primary rule's helpers. `componentsFromValidDateTime` rejects fewer than 3 args (line 2348) and allows only `± IntegerLiteral` on the day (lines 2365, 2410-2415).

---

## Suggested Fix

1. In `_isConsumedInline`, for `AssignmentExpression` where `node` is the right-hand side: return false when `leftHandSide` is a `SimpleIdentifier` whose element is a `LocalVariableElement` (or a parameter), and when the operator is plain `=`. Keep returning true for property/index/field targets and for compound operators.
2. Apply the helper changes from the companion report. No separate change is needed here beyond that, because the rule calls `AvoidDateTimeConstructorRule.componentsFromValidDateTime` directly.
3. For a `ConditionalExpression` parent, recurse: treat the conditional (walking up through nested conditionals and parentheses) as the node and apply the same parent checks, so a conditional that initializes a local variable is not reported.

---

## Fixture Gap

`example/lib/json_datetime/avoid_datetime_constructor_unvalidated_fixture.dart` should add:

1. `DateTime x; x = DateTime(y, m, d);` with a local `x`: expect NO lint
2. `h.when = DateTime(y, m);` (field/property target): expect LINT
3. `return DateTime(dt.year, dt.month);`: expect NO lint (after the helper fix)
4. `current = DateTime(current.year, current.month, current.day + n);` in a loop: expect NO lint
5. `final DateTime x = c ? DateTime.utc(y, m, d) : DateTime(y, m, d);`: expect NO lint (primary rule still applies); `return c ? DateTime.utc(y, m, d) : DateTime(y, m, d);`: expect LINT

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

- saropa_lints version: 17.9.0 (downstream `pubspec.lock`); logic re-read at local HEAD 17.13.0. Since v17.9.0 the only change to this rule is a brace-style edit at the `NamedArgument` branch, so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: saropa_dart_utils (`d:\src\saropa_dart_utils`), sites listed above

---

## Resolution (2026-12-01) — Fixed (defects 1 and 3); defect 2 fixed via the companion; one claim rejected

Status: Closed. `_isConsumedInline` now treats plain `=` to a local or parameter, and a ternary (through nested ternaries and parentheses) that initializes or is assigned to a local, as non-inline. Fields, properties, indexes and compound operators (`??=`) still report. Defect 2 is covered by the shared helper described in the companion report. Tests: `test/rules/data/avoid_datetime_constructor_safe_components_test.dart`; fixtures: `example/lib/json_datetime/avoid_datetime_constructor_unvalidated_fixture.dart`.

Rejected claim: the reproducer marks `DateTime firstOfMonth(DateTime d) => DateTime(d.year, d.month);` and `raw(...) => DateTime(y, m, d);` as reported. Arrow bodies (`ExpressionFunctionBody`) were never in `_isConsumedInline`, so this rule never reported them. The `return` forms are reported. Pinned by a test; widening the rule to arrow bodies is not part of this fix.

Fixture change: `BadFieldInit` used `DateTime(2026 + 1, 1, 1)`, which is now safe (year only varies); changed to `DateTime(2026, 12 + 1, 1)`.
