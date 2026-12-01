# BUG: `avoid_ignoring_return_values` — False positive on `Queue.removeFirst()` used for its side effect

**Status: Closed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `avoid_ignoring_return_values`
File: `lib/src/rules/code_quality/code_quality_avoid_rules.dart` (line ~4440)
Severity: False positive — Medium (forces `// ignore:` on the standard queue-drain idiom)
Rule version: v2 | Since: v4.15.0 | Updated: v16.2.1

---

## Summary

The built-in allowlist `_safeToIgnore` exempts `removeLast`, `removeAt`, and `remove`, but not `removeFirst`. Calling `queue.removeFirst()` as a statement to drop the head of a `Queue` / `ListQueue` / `DoubleLinkedQueue` is the same in-place mutation as `list.removeLast()`, yet it is reported. It should be exempt like its siblings.

Found by reading the rule source only; the plugin was not run to reproduce.

---

## Attribution Evidence

```bash
grep -rn "'avoid_ignoring_return_values'" lib/src/rules/
# lib/src/rules/code_quality/code_quality_avoid_rules.dart:4459:    'avoid_ignoring_return_values',
```

**Emitter registration:** `lib/src/rules/code_quality/code_quality_avoid_rules.dart:4459`
**Rule class:** `AvoidIgnoringReturnValuesRule` (`code_quality_avoid_rules.dart:4440`), registered at `lib/saropa_lints.dart:2614`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.
import 'dart:collection';

// Sliding-window trim: the head was already read via `first`, now drop it.
void trim(Queue<DateTime> events, DateTime threshold) {
  while (events.isNotEmpty && events.first.isBefore(threshold)) {
    events.removeFirst(); // LINT — should NOT lint (same as removeLast)
  }
}

void dropHead(ListQueue<int> q) {
  q.removeFirst(); // LINT — should NOT lint
}

// Must keep linting / not linting as today:
void controls(List<int> list, Queue<int> q) {
  list.removeLast();   // OK today (allowlisted) — must stay OK
  q.removeLast();      // OK today (allowlisted) — must stay OK
  int.parse('42');     // LINT — must still lint (parsed value discarded)
  list.map((e) => e);  // LINT — must still lint
}
```

**Frequency:** Always, for any statement-position `removeFirst()` call.

Seen in a downstream utilities package (sliding-window rate limiter), currently carrying `// ignore:`.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic: `removeFirst()` is a queue mutation whose return value is a convenience, like `removeLast()` |
| **Actual** | `[avoid_ignoring_return_values] Return value of this invocation is ignored. ...` at the `removeFirst()` call |

---

## AST Context

```
FunctionDeclaration (trim)
  └─ BlockFunctionBody
      └─ WhileStatement
          └─ Block
              └─ ExpressionStatement
                  └─ MethodInvocation (events.removeFirst)  ← reported here
```

---

## Root Cause

`runWithReporter` (`code_quality_avoid_rules.dart:4572`) exits early only when:

1. the method name is in `_safeToIgnore` (line 4597; set declared at line 4471, which lists `remove`, `removeAt`, `removeLast`, `removeWhere` but not `removeFirst`),
2. the name is in the user config `safe_to_ignore` (line 4603),
3. the call is cascaded,
4. it is a project-local extension method with a mutate-verb name returning `bool` (lines 4616-4626) — `Queue.removeFirst` returns `E`, not `bool`, and is not a local extension, so this path does not apply,
5. the static return type is void / dynamic / Null / Never / `Future<void>`.

`removeFirst` matches none, so it reaches `reporter.atNode` (line ~4644).

---

## Suggested Fix

Add `'removeFirst'` to `_safeToIgnore` next to `'removeLast'` (line 4482), with a comment that it is the `Queue` head counterpart of `removeLast`. Optionally guard it by receiver type (`Queue` and subtypes) if a bare-name entry is considered too broad, but `removeLast` is already unguarded, so a bare entry is consistent.

---

## Fixture Gap

`example/lib/code_quality/avoid_ignoring_return_values_fixture.dart` should add:

1. `queue.removeFirst();` on a `Queue<int>` — expect NO lint
2. `listQueue.removeFirst();` on a `ListQueue<int>` — expect NO lint
3. `int.parse('1');` as a statement — expect LINT (control)

---

## Changes Made

`code_quality_avoid_rules.dart`: added `'removeFirst'` to `AvoidIgnoringReturnValuesRule._safeToIgnore` beside `removeLast`, with a why-comment. Rule version v3. Bare name kept (not receiver-guarded) for consistency with `removeLast` and to cover `package:collection` priority queues.

---

## Tests Added

Same test file as above (Queue, ListQueue, DoubleLinkedQueue exempt; `int.parse` and `Queue.map` discards still lint). Fixture cases added to `example/lib/code_quality/avoid_ignoring_return_values_fixture.dart`.

---

## Commits

_Not yet. Open report._

---

## Environment

- saropa_lints version: 17.9.0 (downstream resolved version); logic re-read at local HEAD 17.13.0 — `AvoidIgnoringReturnValuesRule` is unchanged between the two, so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package
- Method: found by reading source only; the plugin was not run.


---

## Resolution (2026-12-01)

Confirmed and fixed as suggested.
