# BUG: `prefer_spread_over_addall` — False positive on in-place `addAll` into an existing field or loop-mutated collection

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `prefer_spread_over_addall`
File: `lib/src/rules/stylistic/stylistic_null_collection_rules.dart` (line ~626)
Severity: False positive (forces `// ignore:` on in-place mutation that has no spread equivalent)
Rule version: v3 | Since: (unknown) | Updated: v4.13.0

---

## Summary

The rule reports `addAll` on any explicit `List`/`Set`/`Queue` receiver. Spread (`[...a, ...b]`) builds a new collection. It cannot stand in for `addAll` when the receiver is an existing collection that must be mutated in place:

1. A **field** (often `final`) that the method appends into. There is nothing to reassign, and callers hold a reference to the same object.
2. A **work list mutated inside a loop** (for example an explicit DFS/BFS stack that is also popped with `removeLast()`). The receiver is read and written every iteration, so no one-shot literal can replace it.

The rule should still fire on one-shot construction (`someList.addAll([3, 4])` right after declaration, and `<int>[]..addAll(x)`).

Related history: `plans/history/2026.05/2026.05.21/prefer_spread_over_addall_false_positive_in_place_mutation.md` (Status: Fixed). Its "Suggested Fix" item 2, "Only flag when building a fresh collection ... Do not flag when the receiver is [an existing collection mutated in place]", was **never implemented**. Its "Changes Made" covers only item 1 (skip implicit `this`) and item 3 (receiver type gate). Its Fixture Gap item 2 ("in-place mutation of an existing variable") was left as "treat per chosen policy" and has no fixture case.

---

## Attribution Evidence

```bash
# Positive — rule IS defined here
grep -rn "'prefer_spread_over_addall'" lib/src/rules/
# lib/src/rules/stylistic/stylistic_null_collection_rules.dart:652:    'prefer_spread_over_addall',

python scripts/checks/check_report_attribution.py prefer_spread_over_addall
# OK    prefer_spread_over_addall: defined at lib/src/rules/stylistic/stylistic_null_collection_rules.dart:652
```

**Emitter registration:** `lib/src/rules/stylistic/stylistic_null_collection_rules.dart:652`
**Rule class:** `PreferSpreadOverAddAllRule` (`stylistic_null_collection_rules.dart:626`), registered at `lib/saropa_lints.dart:1055` (`PreferSpreadOverAddAllRule.new`)
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.

// (1) Append into a final field. Spread cannot reassign a final field, and
// callers share the same list instance.
class ErrorBag {
  final List<String> _items = <String>[];

  void addAll(Iterable<String> more) => _items.addAll(more); // LINT, but should NOT lint
}

// (2) Explicit work stack mutated inside a loop (popped and pushed each pass).
List<int> walk(int root, List<int> Function(int) children) {
  final List<int> seen = <int>[];
  final List<int> stack = <int>[root];
  while (stack.isNotEmpty) {
    final int node = stack.removeLast();
    seen.add(node);
    stack.addAll(children(node)); // LINT, but should NOT lint
  }
  return seen;
}

// Must keep linting (one-shot construction, spread is the natural form):
void oneShot() {
  final List<int> someList = <int>[1, 2];
  someList.addAll(<int>[3, 4]); // LINT, correct: [1, 2, 3, 4]
  final List<int> built = <int>[]..addAll(<int>[3, 4]); // LINT, correct
}

// Optional, maintainer's call: a fresh local accumulated in a loop. A
// collection-for with spread is an O(n) equivalent here, so continuing to
// lint this is defensible.
List<int> flatten(List<List<int>> rows) {
  final List<int> out = <int>[];
  for (final List<int> r in rows) {
    out.addAll(r); // LINT today; spread form: [for (final r in rows) ...r]
  }
  return out;
}
```

**Frequency:** Always, for (1) and (2). It was seen on two such sites in a downstream utilities package. Both carry `// ignore:` today.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic for (1) and (2). The one-shot cases still lint. |
| **Actual** | `[prefer_spread_over_addall] Collection uses addAll() instead of the spread operator. ...` reported on each `addAll` invocation |

---

## AST Context

```
ClassDeclaration (ErrorBag)
  └─ MethodDeclaration (addAll)
      └─ ExpressionFunctionBody
          └─ MethodInvocation (addAll)   ← node reported here
              └─ SimpleIdentifier (_items)  — target, a FieldElement

FunctionDeclaration (walk)
  └─ BlockFunctionBody
      └─ Block
          └─ WhileStatement
              └─ Block
                  └─ ExpressionStatement
                      └─ MethodInvocation (addAll)   ← node reported here
                          └─ SimpleIdentifier (stack)  — also receives removeLast() in the same loop
```

---

## Root Cause

`PreferSpreadOverAddAllRule.runWithReporter` (`stylistic_null_collection_rules.dart:660-692`) has only two gates:

- Line 673-674: `node.realTarget == null` returns early (implicit `this`).
- Lines 681-688: the receiver's display type must start with `List`, `Set` or `Queue`.

After those, it reports unconditionally (line 690). Nothing looks at:

- whether the receiver resolves to a **field** (`FieldElement` / `PropertyAccessorElement` on `this` or a static), whose identity must be kept;
- whether the `addAll` sits **inside a loop body** whose receiver is also mutated or read by the loop (`removeLast`, `removeAt`, `isNotEmpty` in the loop condition). That is the work-list pattern.

The correction message (line 655) offers `[...list1, ...list2]`, an expression that yields a new collection. Applying it to case (1) or (2) either fails to compile (`final` field) or changes behavior (the stack's identity and in-loop mutation are lost).

---

## Suggested Fix

In `PreferSpreadOverAddAllRule.runWithReporter`, after the type gate (line ~688):

1. **Skip field receivers.** If `target` is a `SimpleIdentifier`/`PrefixedIdentifier`/`PropertyAccess` whose element is a field or a getter of one (`element is PropertyAccessorElement && element.variable is FieldElement`, or a `FieldElement` directly), return. In-place mutation of shared state is what `addAll` is for.
2. **Skip loop-mutated work lists.** If the invocation is inside a `WhileStatement`/`DoStatement`/`ForStatement` body, and the same receiver (same `toSource()` or same element) is also the target of a removing mutator (`removeLast`, `removeAt`, `removeFirst`, `remove`, `clear`) inside that loop or in its condition, return.
3. Leave straight-line local construction and cascades onto fresh literals linting (the current fixture BAD cases).

Policy decision for the maintainer: whether a fresh local accumulated in a loop (`flatten` above) should keep linting. A collection-for spread is an O(n) rewrite, so linting it is defensible. If kept, the correction message could mention `[for (final x in xs) ...x]`.

---

## Fixture Gap

`example/lib/stylistic_null_collection/prefer_spread_over_addall_fixture.dart` should add:

1. `final List<int> _items = []; void addAll(Iterable<int> e) => _items.addAll(e);` in a class: expect NO lint
2. A while-loop DFS stack with `removeLast()` and `addAll(...)` on the same local: expect NO lint
3. A non-final field receiver (`List<int> items = [];` then `items.addAll(x)` in a method): expect NO lint
4. Existing BAD cases (`someList.addAll([3, 4])`, `<int>[]..addAll(...)`, Set, Queue): keep expect LINT
5. Fresh local accumulated in a for-in loop (`out.addAll(r)`): per the chosen policy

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

- saropa_lints version: 17.9.0 (as resolved by the downstream package). Rule logic was re-read at local HEAD 17.13.0. `PreferSpreadOverAddAllRule` is byte-identical apart from line endings, so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package (two sites: a final-field forwarding `addAll`, and a BK-tree search work stack)
- Method: found by **reading the rule source only**. The plugin was not run against the downstream code, so the diagnostics above are inferred from the rule logic, not observed.

---

## Resolution (2026-12-01)

Verdict: confirmed and fixed (rule v4). Both reported cases were real: the rule had only the implicit-`this` and type gates.

- Rule now reports only when a spread can replace the call: the receiver is a fresh collection (literal, constructor, `toList()`/`toSet()`, or a cascade on one) or a local variable initialized with one.
- Silent for: fields (instance, static, qualified), getters, top-level variables, parameters, aliases of existing collections, method/index results, and `this`. Parameters, top-level variables and aliases go beyond the report; same defect class (identity must be kept).
- Loop work lists: a fresh local declared outside a loop is skipped when that loop reads it any way other than `add`/`addAll` (`removeLast`, `isNotEmpty`, indexing).
- Policy: pure loop accumulator (`flatten`) keeps linting; correction message now mentions `[for (final x in xs) ...x]`.
- No quick fix exists for this rule.
- Tests: `test/rules/stylistic/prefer_spread_over_addall_test.dart` (resolved-harness, 9 cases, positive and negative); fixture cases added to `example/lib/stylistic_null_collection/prefer_spread_over_addall_fixture.dart`.
