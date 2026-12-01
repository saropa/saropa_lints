# BUG: `avoid_money_arithmetic_on_double` — False positive on a bare `amount` operand in non-financial math

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `avoid_money_arithmetic_on_double`
File: `lib/src/rules/core/performance_rules.dart` (line ~4476)
Severity: False positive — Medium (forces `// ignore:` in color, animation, and geometry helpers)
Rule version: v3 | Since: v2.3.11 | Updated: v4.13.0

---

## Summary

A single identifier named `amount` is classified as money because it is one word and that word is in `_moneyPatterns`. `amount` is the conventional parameter name for generic magnitude (`darken(double amount)`, `lerp(a, b, amount)`, `blur(amount)`), so `hsl.lightness - amount` is reported as currency arithmetic. Detection is purely name-based and never checks whether the other operand or the surrounding context is financial.

Found by reading the rule source only; the plugin was not run to reproduce.

---

## Attribution Evidence

```bash
grep -rn "'avoid_money_arithmetic_on_double'" lib/src/rules/
# lib/src/rules/core/performance_rules.dart:4495:    'avoid_money_arithmetic_on_double',
```

**Emitter registration:** `lib/src/rules/core/performance_rules.dart:4495`
**Rule class:** `AvoidMoneyArithmeticOnDoubleRule` (`performance_rules.dart:4476`), registered at `lib/saropa_lints.dart:1873`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.
double darken(double lightness, double amount) =>
    (lightness - amount).clamp(0.0, 1.0); // LINT — should NOT lint

double lighten(double lightness, double amount) =>
    (lightness + amount).clamp(0.0, 1.0); // LINT — should NOT lint

double lerp(double a, double b, double amount) => a + (b - a) * amount; // LINT — should NOT lint

// Must still lint:
double withTax(double price, double taxRate) => price * taxRate;        // LINT — correct (`price`)
double owed(double amount, double fee) => amount + fee;                 // LINT — correct (`fee` is money)
double net(double paymentAmount, double discount) => paymentAmount - discount; // LINT — correct
double grand(double subtotal, double tax) => subtotal + tax;            // LINT — correct
```

**Frequency:** Always, for any `+ - * /` with a `double` operand when the other operand is an identifier named exactly `amount`.

Seen in a downstream utilities package (`Color.darken` / `Color.lighten` HSL helpers), currently carrying two `// ignore:` comments.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic when the only money signal is a bare `amount` and the other operand carries no money word |
| **Actual** | `[avoid_money_arithmetic_on_double] Floating point arithmetic on double values introduces rounding errors in financial calculations. ...` at the binary expression |

---

## AST Context

```
FunctionDeclaration (darken)
  └─ ExpressionFunctionBody
      └─ MethodInvocation (.clamp)
          └─ ParenthesizedExpression
              └─ BinaryExpression (lightness - amount)  ← reported here
                  ├─ SimpleIdentifier (lightness)  → not financial
                  └─ SimpleIdentifier (amount)     → _looksFinancial == true
```

---

## Root Cause

- `_moneyPatterns` (`performance_rules.dart:4503`) includes `'amount'` (line 4506) as a strong word; only `'total'` is in `_weakMoneyPatterns` (line 4538).
- `_looksFinancial` (line 4558) returns true at line 4575 when there is exactly one money word and it is the last word. For the bare identifier `amount`, `_splitIdentifier` (line 4544) yields `['amount']`, so it qualifies.
- The visitor (line 4589) sets `isMoney` from either operand alone (lines 4599, 4605) and reports whenever either operand is `double` (line 4615). Nothing considers the other operand's name.

The earlier fix for compound names (see Related) narrowed `amountOfPixels`-style identifiers but left the bare word as a strong signal.

---

## Suggested Fix

Move `'amount'` into `_weakMoneyPatterns` (alongside `'total'`), so it still counts toward the two-money-word path (`paymentAmount`, `discountAmount`) and still pairs with a money word on the other operand, but a bare `amount` against a non-financial operand no longer fires. Optionally: when only one operand looks financial via a weak word, require the other operand to also look financial (`amount + fee` still lints; `lightness - amount` does not).

---

## Fixture Gap

`example/lib/performance/avoid_money_arithmetic_on_double_fixture.dart` should add:

1. `lightness - amount` (both `double`) — expect NO lint
2. `a + (b - a) * amount` — expect NO lint
3. `amount + fee` — expect LINT (control)
4. `paymentAmount - discount` — expect LINT (control)
5. `price * taxRate` — expect LINT (control)

---

## Resolution

Confirmed; fixed with a different approach than suggested. Suggested fix rejected: making `amount` a weak word would silence `amount * taxRate` / `amount * feeRate` (`taxRate`/`feeRate` are not financial under `_looksFinancial`, since `rate` is not a money word), which the fixture marks as BAD.

Rule v4: a bare `amount` / `_amount` now counts only when corroborated by (a) any strong money word (not `amount`/`total`) in any identifier within the other operand, or (b) a financial name receiving the result (variable, assignment target, or enclosing named function/method returning it). `paymentAmount` etc. are unchanged. Known trade-off: `final x = amount * 0.15` with no other signal no longer lints.

## Changes Made

- `lib/src/rules/core/performance_rules.dart`: `_isBareAmount`, `_hasStrongMoneyWord`, `_mentionsMoney`, `_resultIsMoney`, `_isMoneyOperand`, `_MoneyWordFinder`; message tag v3 -> v4.

---

## Tests Added

- `test/rules/core/avoid_money_arithmetic_on_double_test.dart` (resolved-harness: no-lint cases plus 9 still-reports cases).
- Fixture cases added to `example/lib/performance/avoid_money_arithmetic_on_double_fixture.dart`.

---

## Commits

Not yet committed.

---

## Related

- Related: plans/history/2026.02/20260216/avoid_money_arithmetic_on_double_false_positive_non_financial_variable_names.md (compound names such as `amountOfPixels`; bare `amount` not covered)
- Related: plans/history/2026.05/2026.05.23/avoid_money_arithmetic_on_double_false_positive_total_suffix_non_financial.md (made `total` a weak word — the same treatment proposed here for `amount`)
- Related: plans/history/2026.04/2026.04.28/avoid_money_arithmetic_on_double_false_positive_rate_suffix_non_financial.md

---

## Environment

- saropa_lints version: 17.9.0 (downstream resolved version); logic re-read at local HEAD 17.13.0 — `AvoidMoneyArithmeticOnDoubleRule` is unchanged between the two, so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package
- Method: found by reading source only; the plugin was not run.
