# BUG: `avoid_redundant_async` — flags an async function whose only async construct is `await for`

**Status: Open**

Created: 2026-12-15
Rule: `avoid_redundant_async`
File: `lib/src/rules/core/async_rules.dart` (line ~625-700)
Severity: False positive
Rule version: v7 | saropa_lints 17.15.1

---

## Summary

`await for` is only legal inside an `async` body, but the rule reports the function as "async without await". `_containsAwait` visits only `AwaitExpression` nodes; an `await for` loop is a `ForStatement` (or `ForElement`) with an await keyword, not an `AwaitExpression`. Removing `async` is a compile error.

---

## Attribution Evidence

```text
$ python D:\src\saropa_lints\scripts\checks\check_report_attribution.py avoid_redundant_async
OK    avoid_redundant_async: defined at lib/src/rules/core/async_rules.dart:650
```

**Rule class:** `AvoidRedundantAsyncRule` at `lib/src/rules/core/async_rules.dart:625`
**Problems panel:** source `saropa_lints`, owner `saropaLintsLsp`

---

## Duplicate Search

```bash
grep -rl "avoid_redundant_async" bugs plans
```

No open report in `bugs/`. Matches in `plans/history/` are rule-creation and triage notes, none about `await for`.

---

## Reproducer

```dart
// LINT but should NOT lint: `await for` is only legal inside an async body.
Future<List<int>> collect(Stream<List<int>> stream) async {
  final List<int> all = <int>[];
  await for (final List<int> batch in stream) {
    all.addAll(batch);
  }
  return all;
}

// LINT and correct: no await construct at all.
Future<int> noAwait() async {
  return 1;
}
```

**Frequency:** Always, for any async function that uses `await for` and no `await` expression.

### Verified Run

```text
$ dart run saropa_lints scan d:/tmp/lint_repro_redundant_async --tier pedantic --resolve --files lib/repro.dart --format json
avoid_redundant_async  repro.dart ..-10  (function `collect`, the await-for case)   <- false positive
avoid_redundant_async  repro.dart ..-15  (function `noAwait`)                       <- correct
byRule: avoid_redundant_async: 2
```

Exit code 1 (findings produced). Scratch package: `d:/tmp/lint_repro_redundant_async`.

**Triggering site (downstream):** `lib/components/emergency/tips/emergency_tip_tab_section.dart:191` (`collectSearchResults`, Problems panel export pasted by the owner).

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic for `collect` (the `async` keyword is required by `await for`) |
| **Actual** | `[avoid_redundant_async]` reported on the whole function |

---

## AST Context

```
FunctionDeclaration (collect)
  └─ BlockFunctionBody (async)
      └─ Block
          └─ ForStatement (forLoopParts: ForEachPartsWithDeclaration, awaitKeyword != null)  <- not an AwaitExpression
```

---

## Root Cause

**Verified** (rule source read, reproducer run): `_AwaitFinder` (`async_rules.dart`, after `_containsAwait`) overrides only `visitAwaitExpression`. `ForStatement.awaitKeyword` and `ForElement.awaitKeyword` are never checked.

---

## Suggested Fix

In `_AwaitFinder`, also report found on `visitForStatement` / `visitForElement` when `node.awaitKeyword != null`. Decidable from the AST alone; no real violation is lost.

---

## Fixture Gap

`avoid_redundant_async_fixture.dart` needs:

1. async function with only `await for` — expect NO lint
2. async function with an `await for` inside a collection literal (`ForElement`) — expect NO lint
3. async function with no await construct — expect LINT

---

## Environment

- saropa_lints version: 17.15.1
- Dart SDK version: 3.14.0
- Triggering project/file: contacts, `lib/components/emergency/tips/emergency_tip_tab_section.dart:191`
