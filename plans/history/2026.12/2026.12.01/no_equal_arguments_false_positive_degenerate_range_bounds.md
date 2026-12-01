# BUG: `no_equal_arguments` — False positive on degenerate ranges passed to a low/high bound pair

**Status: Closed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `no_equal_arguments`
File: `lib/src/rules/data/equality_rules.dart` (line ~409)
Severity: False positive — Medium (forces `// ignore:` on single-point range queries)
Rule version: v4 | Since: v0.1.4 | Updated: v4.13.0

---

## Summary

`rangeSum(index, index)` and `queryRange(point, point)` express the degenerate range `[x, x]` — a single element or a point stab. Passing the same identifier to the lower and upper bound parameters is intentional, the same idiom the rule already exempts for `Rect.fromLTRB` point anchors and square `Size` / `Offset`. The rule only exempts a fixed list of callee names, so every user-defined range API is reported.

Found by reading the rule source only; the plugin was not run to reproduce.

---

## Attribution Evidence

```bash
grep -rn "'no_equal_arguments'" lib/src/rules/
# lib/src/rules/data/equality_rules.dart:429:    'no_equal_arguments',
```

**Emitter registration:** `lib/src/rules/data/equality_rules.dart:429`
**Rule class:** `NoEqualArgumentsRule` (`equality_rules.dart:409`), registered at `lib/saropa_lints.dart:474`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.
class Fenwick {
  num rangeSum(int start, int end) => 0;
  num valueAt(int index) => rangeSum(index, index); // LINT — should NOT lint
}

class IntervalTree {
  List<int> queryRange(num low, num high) => <int>[];
  List<int> queryPoint(num point) => queryRange(point, point); // LINT — should NOT lint
}

// Must still lint (copy-paste bugs the rule exists for):
void setPosition(double x, double y) {}
void move(double x, double y) {
  setPosition(x, x); // LINT — correct (x, y parameters are not a bound pair)
}
void rename(String oldName, String newName) {}
void bad(String name) => rename(name, name); // LINT — correct (not a bound pair)
```

**Frequency:** Always, for any callee outside the hard-coded idiom list when the same identifier fills both bounds.

Seen in a downstream utilities package (Fenwick tree and interval tree), currently carrying two `// ignore:` comments.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic when the two equal positional arguments bind to parameters that form a bound pair (`start`/`end`, `low`/`high`, `lo`/`hi`, `from`/`to`, `min`/`max`, `begin`/`end`, `first`/`last`) |
| **Actual** | `[no_equal_arguments] The same identifier is passed as multiple positional arguments to a function call, ...` at the second argument |

---

## AST Context

```
ClassDeclaration (Fenwick)
  └─ MethodDeclaration (valueAt)
      └─ ExpressionFunctionBody
          └─ MethodInvocation (rangeSum)
              └─ ArgumentList
                  ├─ SimpleIdentifier (index)  → parameter `start`
                  └─ SimpleIdentifier (index)  → parameter `end`  ← reported here
```

---

## Root Cause

`runWithReporter` (`equality_rules.dart:441-479`):

- line 450 skips only callees matched by `_isIdiomaticCallee` (line 499), which checks the name against `_unconditionalIdiomaticCallees` (line 483: `fromRGBO`, `fromARGB`, `fromLTRB`, `Size`, `Offset`, `scaleByDouble`, `diagonal3Values`) and the guarded `scale` on `Matrix4`;
- lines 455-477 then report any repeated `SimpleIdentifier` / boolean literal among positional arguments.

The rule declares `usesTypeResolution => true` (line 426) but never inspects `Argument.correspondingParameter`, so it cannot see that the duplicate fills a lower/upper bound pair.

---

## Suggested Fix

Before reporting a duplicate, resolve the two arguments' `correspondingParameter` names. If they form a known bound pair (case-insensitive, allowing prefixes/suffixes such as `startIndex`/`endIndex`, `lowBound`/`highBound`), skip. This generalizes the existing `fromLTRB` point-anchor exemption instead of growing the callee-name list.

---

## Fixture Gap

`example/lib/equality/no_equal_arguments_fixture.dart` should add:

1. `rangeSum(i, i)` with parameters `(start, end)` — expect NO lint
2. `queryRange(p, p)` with parameters `(low, high)` — expect NO lint
3. `substringBetween(i, i)` with parameters `(from, to)` — expect NO lint
4. `setPosition(x, x)` with parameters `(x, y)` — expect LINT (control)

---

## Resolution

Confirmed and fixed (rule v4 -> v5). The report's name-only suggestion was narrowed: matching bound-pair names alone would also silence `rename(String from, String to)` called with one value (a source/destination no-op, a true positive). The exemption therefore also requires both parameters to be ordered, non-String types.

- `lib/src/rules/data/equality_rules.dart`: a repeated argument is skipped when its `correspondingParameter` and an earlier equal argument's parameter form a bound pair. Names are split into camelCase words; all words but one must match and the differing word must be a pair (`start`/`begin`->`end`, `low`/`high`, `lo`/`hi`, `from`/`to`, `min`/`max`, `first`/`last`), in either order, so `startIndex`/`endIndex` pairs but `minX`/`maxY` and `fromage`/`tomato` do not. Both parameter types must implement `Comparable` (or be a type parameter bounded by one) and not be `String`. A third use (`f(x, x, x)` over start/end/step) and unresolved callees still report.
- Not added: `lower`/`upper` (not in the report's list).
- No quick fix exists for this rule.

## Tests Added

- `test/rules/data/no_equal_arguments_resolved_test.dart` (resolved harness): 12 bound-pair name shapes, DateTime, `Comparable`-bounded type parameter, method and constructor callees (silent); non-pair names, differing remainder, two lower bounds, substring-only match, String from/to, Object from/to, bool, third use, unresolved callee (reported); fixture line check.
- `example/lib/equality/no_equal_arguments_range_bounds_fixture.dart`.

## Related

- Related: plans/history/2026.06/2026.06.09/no_equal_arguments_false_positive_uniform_color_and_geometry.md (fixed; added the color/geometry callee list)
- Related: plans/history/2026.08/2026.08.01/no_equal_arguments_false_positive_uniform_matrix4_scale.md (fixed; added `Matrix4` scale)

---

## Environment

- saropa_lints version: 17.9.0 (downstream resolved version); logic re-read at local HEAD 17.13.0 — `NoEqualArgumentsRule` is unchanged between the two, so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package
- Method: found by reading source only; the plugin was not run.
