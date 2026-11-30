# BUG: `avoid_cache_stampede` — False positive on async method with no cache field

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-11-30
Rule: `avoid_cache_stampede`
File: `lib/src/rules/core/performance_rules.dart` (line ~5575, class `AvoidCacheStampedeRule`; `_code` at ~5595)
Severity: False positive (High — flags methods that have no cache at all)
Rule version: v1 | Since: v5.1.0 | Updated: v5.1.0

---

## Summary

The rule fires on an async method that has no cache: no Map field, no memoization, fresh results on every call. It should only fire when a class-level Map cache is read and then populated across an `await` without in-flight deduplication.

---

## Attribution Evidence

```bash
# Positive — rule IS defined here
grep -rn "'avoid_cache_stampede'" lib/src/rules/
# lib/src/rules/core/performance_rules.dart:5596:    'avoid_cache_stampede',

# Negative — rule is NOT in sibling repos
grep -rn "'avoid_cache_stampede'" ../saropa_drift_advisor/lib/src/ ../saropa_drift_advisor/extension/src/
# 0 matches
```

**Emitter registration:** `lib/src/rules/core/performance_rules.dart:5596` (LintCode)
**Rule class:** `AvoidCacheStampedeRule` — registered in `lib/saropa_lints.dart:2697` (`AvoidCacheStampedeRule.new`); tier entry at `lib/src/tiers.dart:2931`
**Diagnostic `source` / `owner` as seen in Problems panel:** saropa_lints

---

## Reproducer

Triggering project file: `d:\src\saropa_drift_advisor\lib\src\server\analytics_handler.dart` line 224, method `getIssuesList`. It is an async method returning `Future<Map<String, dynamic>>` with no Map cache field. It computes fresh results on each call by delegating to `IndexAnalyzer`, `AnomalyDetector`, `OrphanTableDetector` and `SoftRelationshipDetector`, and assembles the results into a Map return value. No cache, no Map field, no memoization.

```dart
import 'dart:convert';

// No cache field anywhere in this class.
class AnalyticsHandler {
  // Returns a freshly computed map every call — no caching.
  Future<Map<String, dynamic>> getIssuesList(
    Future<List<Map<String, dynamic>>> Function(String) query, {
    String? sources,
  }) async {
    final issues = <Map<String, dynamic>>[];

    // Fresh computation, no cache lookup
    final result = await _fetchIndexSuggestions(query);
    issues.addAll(result);

    return {'issues': issues}; // LINT — but should NOT lint
  }

  Future<List<Map<String, dynamic>>> _fetchIndexSuggestions(
    Future<List<Map<String, dynamic>>> Function(String) query,
  ) async {
    return [];
  }
}
```

Note: per the heuristic in Root Cause, the rule needs a `!= null` (or `containsKey`) statement, then a statement with `await`, then an `identifier[...] = value` statement inside the same method body. The snippet above shows the structure; the real method in `analytics_handler.dart` contains those token shapes (null checks on optional results, `await` on detector calls, and `map['key'] = ...` assignments on local result maps). Add those shapes to the snippet if the minimal form does not reproduce on its own.

**Frequency:** Always, for any async block-bodied method with a null check, an `await`, and a later indexed assignment to any variable.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic (no cache exists) |
| **Actual** | `[avoid_cache_stampede] Async method uses a Map cache without in-flight request deduplication...` reported on the method name token (`getIssuesList`, line 224) |

---

## AST Context

```
ClassDeclaration (AnalyticsHandler)
  └─ MethodDeclaration (getIssuesList)  ← node.name token reported here
      └─ BlockFunctionBody
          └─ Block
              ├─ VariableDeclarationStatement (issues)
              ├─ VariableDeclarationStatement (result = await ...)
              ├─ ExpressionStatement (issues.addAll)
              └─ ReturnStatement
```

---

## Root Cause

The rule is purely textual and never checks for a cache. In `runWithReporter` (`performance_rules.dart` ~5619-5641) it registers `addMethodDeclaration` and, for every block-bodied method:

1. `_cacheBodyRegex` (~5612) matches if the body source contains `containsKey`, `putIfAbsent`, or **any `[` character**. Any list literal, index read, or map literal satisfies this.
2. The body must contain `await`.
3. `_hasDeduplication` (~5645) only suppresses on `??=`, `synchronized`/`Lock(`, or a class field whose declared type contains both `Map` and `Future`. It never asks whether a Map cache field exists at all.
4. `_hasCacheMissThenAwait` (~5670) sets `sawContainsKey` when any statement matches `containsKey(` **or `!= null`** (any null check, not a cache lookup), sets `sawAwait` when a later statement has `await`, then reports when a subsequent statement matches `_isCacheWrite` (`\w+\[.+\]\s*=(?!=)`), i.e. any indexed assignment, including to a local result map.

Result: a null check, an `await`, and a later `localMap['k'] = v` is read as "cache miss, fetch, cache write". The enclosing class is never inspected for a Map field, and the written/read target is never tied to a field.

### Hypothesis A (confirmed against source)

Missing field-level precondition: no check that the indexed target is a class-level Map field that is also read earlier in the method.

### Hypothesis B (contributing)

`!= null` and bare `[` are over-broad stand-ins for "cache lookup", so ordinary result-assembly code matches.

---

## Suggested Fix

Flag only when all hold:

1. The enclosing class declares a Map field (instance or static), and
2. the async method reads that field (`field[key]`, `field.containsKey`, `field.putIfAbsent`) before an `await`, and
3. the method writes that same field (`field[key] = ...`) after the `await`, and
4. no `Completer`/`Future`-valued Map, `??=` in-flight pattern, or lock exists.

A method that merely returns a Map or builds a local Map is not caching. Replace the `!= null` trigger with a resolved-element check: the indexed target must resolve to a `FieldElement` whose type is `Map`. Remove bare `\[` from `_cacheBodyRegex`. Update `_isCacheWrite` to require the same field identifier seen in the lookup.

---

## Fixture Gap

The fixture at `example/lib/performance/avoid_cache_stampede_fixture.dart` is a placeholder (`void placeholderAvoidCacheStampede() {}`) with no LINT or OK cases. It should include:

1. **Class with `Map<String, T> _cache`, async method does containsKey, await, `_cache[k] = v`, no dedup** — expect LINT
2. **Same with `_inFlight` `Map<String, Future<T>>` / `??=`** — expect NO lint
3. **Async method returning `Future<Map<String, dynamic>>` with no class-level Map field, null checks, awaits, and local-map assignments (this report)** — expect NO lint
4. **Async method building a local `<String, dynamic>{}` and assigning `result['k'] = await ...`** — expect NO lint

---

## Changes Made

- `lib/src/rules/core/performance_rules.dart`, `AvoidCacheStampedeRule` (v3): detection uses resolved elements. A field or top-level `Map` (or a `final` local alias of one) must be looked up and then written, with an `await` or `await for` that can reach the write.
- Writes covered: `[]=`, `??=`, `putIfAbsent`, `update`, `addAll`, `addEntries`.
- An `await` inside a closure, or in a branch that returns or throws, no longer counts.
- `??=` suppresses only through a pending-work tracker; a tracker suppresses only when the method, or a sibling method it calls, uses it.
- Limits recorded in the DartDoc: methods only; local maps and map parameters are not reported; order across loop iterations is not modeled; one level of helper calls.

---

## Tests Added

- `test/rules/core/avoid_cache_stampede_resolved_test.dart`: reported and silent shapes against resolved source, plus the example fixture.
- `example/lib/performance/avoid_cache_stampede_fixture.dart`: marked BAD case, deduplicated case, and no-cache case.

---

## Commits

- 5c3fb0a83
- 36aefa847
- The follow-up changes described in the finish report were not committed when it was written.

---

## Environment

- saropa_lints version: 17.12.0 (pubspec.yaml)
- Dart SDK version: not recorded
- custom_lint version: not recorded
- Triggering project/file: saropa_drift_advisor, `d:\src\saropa_drift_advisor\lib\src\server\analytics_handler.dart` line 224, `getIssuesList`

---

## Finish Report (2026-11-30)

The original false positive was fixed by 5c3fb0a83 and 36aefa847: the textual heuristic was replaced with element-based detection of a shared `Map` that is read, awaited past, and written.

A later review found further defects, which this pass corrected. Offset-only ordering reported awaits that could not reach the write. Any `??=` in the body, and any unused pending-map field in the class, silenced the rule. `addAll`, `update`, `await for`, and `final` aliases of the cache were missed. The DartDoc examples were top-level functions, which the rule never visits.

The same review covered neighboring rules. `require_isolate_for_heavy` (v4) and `avoid_expensive_build` (v4) now exempt a `parse` call by its declaring library (`dart:core` or `package:intl`) instead of its result type, and `Object.hash` is exempt. `prefer_binary_format` (v2) is silent in projects without Flutter. Duplicate behavior tests were removed, and the `avoid_json_in_main` fixture is now executed by a test.

Observed and not changed: `prefer_binary_format` reads only the nearest function body, so a decode inside a `Timer.periodic` or `listen` callback is not reported.

Verification: the touched rule tests and the fixture integrity test passed. `dart analyze` was not run because free physical memory was under 4 GB.

A hardening pass probed the control-flow logic with further shapes. It stopped reports for an `await` in another `if`, `switch` or ternary arm, for maps on local or parameter objects, and for `Map<K, bool>` busy flags; it added detection of `!`-accessed nullable maps and of `catch` writes after `return await`. An unreadable pubspec no longer exempts a project from the isolate, JSON-in-main and binary-format rules.

Hardening pass verification: the seven changed rule test files and the fixture integrity test passed, and `dart analyze --fatal-infos` on the eleven changed `lib/` and `test/` Dart files reported no issues.
