# BUG: `move_variable_closer_to_its_usage` — Bare field snapshot before awaits is flagged

**Status: Fixed**

Created: 2026-12-17
Rule: `move_variable_closer_to_its_usage`
File: `lib/src/rules/code_quality/code_quality_variables_rules.dart` (`_StateReadFinder`, line ~2943)
Severity: False positive
Rule version: v10 | Since: unknown | Updated: unknown

---

## Summary

A local that snapshots a mutable field (`final int limit = _limit;`) before several awaits is reported, although moving it past the awaits would read a different value. The rule's "state snapshot" guard exists for this case but does not recognize a bare (implicit `this`) field read.

---

## Attribution Evidence

```bash
$ python scripts/checks/check_report_attribution.py move_variable_closer_to_its_usage
OK    move_variable_closer_to_its_usage: defined at lib/src/rules/code_quality/code_quality_variables_rules.dart:2637
```

---

## Duplicate Search

```bash
grep -rl "move_variable_closer_to_its_usage" bugs
# no open report in bugs/. Related closed reports (plans/history): loop_accumulator, batch_declaration_grouping, throwing_await_before_header_writes (different guards).
```

---

## Reproducer

```dart
class Fetcher {
  int _limit = 4;
  int _visible = 4;
  int _sink = 0;

  Future<int> _load() async => 1;

  Future<int> run() async {
    final int limit = _limit; // LINT but must not: snapshot of a field, awaits below can change it
    final int visible = _visible; // LINT but must not
    _sink++;
    final int a = await _load();
    _sink++;
    final int b = await _load();
    final int c = await _load();
    return a + b + c + limit + visible;
  }
}
```

**Frequency:** Always when the initializer is a bare field or getter identifier.

### Verified Run (required)

```text
$ dart run saropa_lints scan D:/tmp/lint_repro_mvc --tier comprehensive --resolve --files lib/repro.dart --format json
ruleName move_variable_closer_to_its_usage at line 9 (col 15-20) and line 10 (col 15-22)

Same file with `this._limit` instead of `_limit`: line 9 no longer reported, line 10 still reported.

$ dart run saropa_lints scan d:/src/contacts --tier comprehensive --resolve --files lib/components/home/section/home_section_top_contacts_fetch.dart --format json
ruleName move_variable_closer_to_its_usage at line 75 (col 15-24, gridLimit) and line 77 (col 15-27, visibleCount)
```

**Triggering site(s):** `lib/components/home/section/home_section_top_contacts_fetch.dart:75` and `:77` in the contacts app. Both capture `_gridFillLimit` / `_gridVisibleCount` before `await` calls; the code comment says a toggle mid-flight must not change this fetch's limit.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic: the initializer reads mutable state and an awaiting statement sits between declaration and use |
| **Actual** | `[move_variable_closer_to_its_usage]` reported at the declaration |

---

## AST Context

```
MethodDeclaration (run)
  └─ BlockFunctionBody > Block
      └─ VariableDeclarationStatement
          └─ VariableDeclaration (limit)
              └─ SimpleIdentifier (_limit)   <- initializer, not matched by _StateReadFinder
```

---

## Root Cause

**Verified:** `_canMoveCloser` skips a declaration when `_readsMutableState(initializer)` is true and an intervening statement awaits (lines ~2787-2793). `_StateReadFinder` (line ~2943) sets `found` only in `visitMethodInvocation`, `visitFunctionExpressionInvocation`, `visitPropertyAccess` and `visitPrefixedIdentifier`. A bare `SimpleIdentifier` that resolves to an instance field or getter (implicit `this`) matches none of them, so the guard returns false. Confirmed by the `this._limit` variant: it is a `PropertyAccess` and is not reported.

**Unverified:** none.

---

## Suggested Fix

In `_StateReadFinder` add `visitSimpleIdentifier`: set `found = true` when `node.element` (or `staticElement`) is a `FieldElement`, a property accessor of a class member, or a non-final top-level variable, and the identifier is a read reference (not a declaration name, not a local, not a type name).

---

## Fixture Gap

The fixture `code_quality_variables` for this rule should include:

1. Bare instance field snapshot before an awaiting statement, with 3+ unrelated statements before use: expect NO lint
2. Bare instance getter snapshot, same shape: expect NO lint
3. Local-to-local copy (`final int b = a;`) with the same shape: expect LINT (locals are not mutable state)

---

## Environment

- saropa_lints version: workspace checkout at D:\src\saropa_lints
- Triggering project/file: contacts app, `lib/components/home/section/home_section_top_contacts_fetch.dart`
