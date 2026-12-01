# BUG: `prefer_asmap_over_indexed_iteration` — false positive on `String` receivers and index-driven loops (lookahead, cursor skip, neighbor access)

**Status: Fixed (2026-12-01), rule v2**

Created: 2026-12-01
Rule: `prefer_asmap_over_indexed_iteration`
File: `lib/src/rules/data/collection_rules.dart` (line ~2788)
Severity: False positive
Rule version: v1 | Since: v4.13.0

---

## Summary

The rule fires on loops where `asMap().entries` either does not exist (the receiver is a `String`) or cannot replace the index (the body advances the index itself, or reads `x[i + 1]`). Following the correction message is a compile error in the first case and breaks or worsens the loop in the others.

---

## Attribution Evidence

```bash
grep -rn "'prefer_asmap_over_indexed_iteration'" lib/src/rules/
# lib/src/rules/data/collection_rules.dart:2807:    'prefer_asmap_over_indexed_iteration',
```

**Rule class:** `PreferAsmapOverIndexedIterationRule`

---

## Reproducer

```dart
// 1. String receiver: String has no asMap(). LINT today, should be OK.
void splitLines(String s, List<String> out) {
  int start = 0;
  for (int i = 0; i < s.length; i++) {
    if (s[i] == '\n') {
      out.add(s.substring(start, i + 1));
      start = i + 1;
    }
  }
}

// 2. Body advances the index (escape / doubled-quote skipping).
//    A for-in cannot skip an element. LINT today, should be OK.
void unescape(List<String> chars, StringBuffer out) {
  for (int i = 0; i < chars.length; i++) {
    if (chars[i] == r'\' && i + 1 < chars.length) {
      i++;
    }
    out.write(chars[i]);
  }
}

// 3. Neighbor lookahead: the index is still required after any rewrite.
//    LINT today, should be OK.
void sections(List<int> starts, int end, List<int> lengths) {
  for (int i = 0; i < starts.length; i++) {
    final int next = i + 1 < starts.length ? starts[i + 1] : end;
    lengths.add(next - starts[i]);
  }
}

// 4. Adjacent pairs, bound written as `i + 1 < length`. LINT today, should be OK.
void bigrams(List<String> tokens, List<String> out) {
  for (int i = 0; i + 1 < tokens.length; i++) {
    out.add('${tokens[i]} ${tokens[i + 1]}');
  }
}
```

**Frequency:** Always

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic on the four cases above |
| **Actual** | `[prefer_asmap_over_indexed_iteration] Prefer asMap().entries for indexed iteration over manual index variable.` |

Real sites (saropa_dart_utils):

- `String` receiver: `lib/num/num_locale_utils.dart` (digit grouping), `lib/parsing/csv_parse_utils.dart` `parseCsvLine` (also `i++` skip), `lib/parsing/ini_parser_utils.dart` `_unescapeDouble` (also `i++` skip), `lib/string/apply_patch_utils.dart` `_splitLines` and `_opToLines`, `lib/string/myers_diff_utils.dart` `_splitLines`
- Neighbor access on a `List`: `lib/parsing/changelog_section_utils.dart`, `lib/string/keyphrase_utils.dart` `_addBigramScores`

---

## Root Cause

In `runWithReporter` (line ~2819):

1. No type check on the bound/indexed target. `s.length` + `s[i]` on a `String` satisfies every condition.
2. The body is never checked for writes to the index variable (`i++`, `i += n`, `i = ...`).
3. `_IndexAccessVisitor` records only `x[i]` where the index is the bare identifier; `x[i + 1]` / `x[i - 1]` is ignored rather than treated as a reason to keep the index.
4. Only the right operand of the condition is inspected, so `i + 1 < x.length` passes the `.length` check.

---

## Suggested Fix

Return early (no report) when any of these hold:

1. The bound target's static type is not assignable to `List` (rule already declares `usesTypeResolution => true`). This covers `String`, and `Iterable`/`Set`/custom types with `length` + `[]` but no `asMap()`.
2. The body contains an assignment, prefix, or postfix `++`/`--` whose operand is the index variable.
3. The body contains an index expression on the bound target whose index mentions the loop variable but is not the bare identifier.
4. The condition's left operand is not the bare index identifier.

Optionally mention `Iterable.indexed` (Dart 3) in the correction message: it avoids building a map view and destructures as `(int i, T value)`.

---

## Fixture Gap

`example/lib/collection/prefer_asmap_over_indexed_iteration_fixture.dart` should add, all expecting NO lint:

1. `String` receiver indexed by the loop variable
2. Body increments the index
3. Body reads `list[i + 1]`
4. Condition `i + 1 < list.length`

---

## Environment

- saropa_lints version: constraint `^17.10.0` in the triggering project
- Dart SDK version: 3.14.0
- Triggering project: saropa_dart_utils

---

## Additional case: the index addresses a state list that is not the bound receiver and is written in the body

The loop walks ids `0 ..< a.length`; the only list indexed by the bare loop variable is a different, parallel state list that the body writes. `a.asMap()` does not remove the index, and iterating the state list instead means iterating a list while assigning its elements (including entries not yet visited).

```dart
// LINT today, should be OK: bound is graph.length, `seen` is mutable parallel state.
void components(List<List<int>> graph, List<bool> seen) {
  for (int s = 0; s < graph.length; s++) {
    if (seen[s]) continue;
    seen[s] = true;
    for (final int v in graph[s == 0 ? 0 : s - 1]) {
      seen[v] = true; // writes entries the outer loop has not reached yet
    }
  }
}

// LINT today, should be OK: `items` is never indexed here; `used` is written
// and restored around a recursive call.
void permute(List<String> items, List<bool> used, void Function() recurse) {
  for (int i = 0; i < items.length; i++) {
    if (used[i]) continue;
    used[i] = true;
    recurse();
    used[i] = false;
  }
}
```

Real sites (saropa_dart_utils): `lib/graph/bipartite_utils.dart` `bipartitePartition`, `lib/graph/connected_components_utils.dart` `connectedComponents`, `lib/collections/lazy_combinatorics_utils.dart` `_permute`.

**Mechanism:** `_indexedTargets` collects `x[i]` receivers but never compares the single collected target with the bound receiver, and `_mutatesTarget` checks only growth/shrink method calls on the bound receiver, not `target[...] = ...` assignments.

**Suggested detector change:** do not report when the single indexed target differs from the bound receiver and the body assigns to an element of that target. Keep reporting when the differing target is only read (a parallel list built to the same length is a genuine `.indexed` candidate). Fixture: add both snippets above as expect-NO-lint.

---

## Resolution

All five claims verified against the code and fixed in `PreferAsmapOverIndexedIterationRule` (v2):

- Bounded receiver must be statically a `List` (or subtype / `T extends List`); `String`, `Set`, dynamic and unresolved types are skipped.
- Body writing the index (`i++`, `++i`, `i += n`, `i = ...`) suppresses the lint.
- `x[i + n]` / `x[i - n]` on the bounded list suppresses the lint.
- Condition left operand must be the bare index (`i + 1 < x.length` suppressed).
- A different bare-indexed list whose elements the body assigns (`used[i] = true`, `seen[v] = true`, `used[i]++`) suppresses the lint; a read-only parallel list still reports.
- Extra defect found: `i += 2` strides reported although `asMap().entries` cannot express them; now only `i++`, `++i`, `i += 1` qualify.
- Correction message now mentions `.indexed`.

Tests: `test/rules/data/prefer_asmap_over_indexed_iteration_test.dart` (11 silent, 6 still-firing, resolved harness); fixture `example/lib/collection/prefer_asmap_over_indexed_iteration_fixture.dart` extended.
