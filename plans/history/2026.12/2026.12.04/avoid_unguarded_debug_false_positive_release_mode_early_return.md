# BUG: `avoid_unguarded_debug` — false positive after `if (kReleaseMode) return;`

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_unguarded_debug`
File: `lib/src/rules/testing/debug_rules.dart` (`_isDebugGuardCondition`, line ~263)
Severity: False positive
Rule version: v3 | Since: v1.7.2 | Updated: v4.13.0

---

## Summary

A `debugPrint()` that follows `if (kReleaseMode) return;` is reported as unguarded. It is unreachable in release builds, so no diagnostic is expected. The same applies to a `debugPrint()` wrapped in `if (!kReleaseMode)`.

This is the pattern to use when output must appear in debug and profile builds. `if (kDebugMode)` would drop the profile output. The rule already accepts a profile-inclusive guard (`MainSettings.isProfileMode`, line ~278).

---

## Attribution Evidence

```text
$ python scripts/checks/check_report_attribution.py avoid_unguarded_debug
OK    avoid_unguarded_debug: defined at lib/src/rules/testing/debug_rules.dart:123
```

**Rule class:** `AvoidUnguardedDebugRule` (`lib/src/rules/testing/debug_rules.dart:106`)

---

## Duplicate Search

`grep -rl "avoid_unguarded_debug" bugs plans/history` finds no open report.

Closest closed report: `plans/history/2026.08/2026.08.29/avoid_unguarded_debug_false_positive_early_return_guard.md`. It added early-return support for negated debug guards (`if (!kDebugMode) return;`). It does not cover `kReleaseMode`.

---

## Reproducer

```dart
import 'package:flutter/foundation.dart';

void logTiming(String message) {
  if (kReleaseMode) return;

  debugPrint(message); // should NOT lint: unreachable in release
}

void logWrapped(String message) {
  if (!kReleaseMode) {
    debugPrint(message); // should NOT lint: unreachable in release
  }
}

void logDebugOnly(String message) {
  if (!kDebugMode) return;

  debugPrint(message); // OK today
}

void logUnguarded(String message) {
  debugPrint(message); // LINT
}
```

**Frequency:** Always

### Verified Run

```text
$ dart run saropa_lints scan d:/tmp/lint_repro_unguarded_release --tier pedantic --resolve --files lib/repro.dart --format json
exit 1, avoid_unguarded_debug only entries:
  line 6,  column 3  (logTiming)     WARNING  <- false positive
  line 11, column 5  (logWrapped)    WARNING  <- false positive
  line 22, column 3  (logUnguarded)  WARNING  <- correct
  (logDebugOnly, line 18: not reported)
message: [avoid_unguarded_debug] debugPrint() is not guarded by a debug mode check. {v3}
```

Real triggering file, copied unchanged into the scratch package except for removal of its `// ignore:` line for this rule:

```text
$ dart run saropa_lints scan d:/tmp/lint_repro_unguarded_release --tier pedantic --resolve --files lib/real_site.dart --format json
  line 61, column 3  avoid_unguarded_debug  WARNING
```

The site is a top-level function: `if (kReleaseMode) return;`, then several statements, then `debugPrint(...)` in the same block.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic in `logTiming` and `logWrapped` |
| **Actual** | `avoid_unguarded_debug` reported in both |

---

## AST Context

```
FunctionDeclaration (logTiming)
  └─ FunctionExpression
      └─ BlockFunctionBody
          └─ Block
              ├─ IfStatement (kReleaseMode) → ReturnStatement
              └─ ExpressionStatement
                  └─ MethodInvocation / FunctionExpressionInvocation (debugPrint)  ← reported
```

---

## Root Cause

**Verified** against the rule source and the scan above:

- `_isGuarded` (line ~193) passes `_isNegatedDebugGuardCondition` to `hasDominatingEarlyExitGuard`. That predicate (line ~323) matches only `!X`, `X == false` and `X != true`, where `X` satisfies `_isDebugGuardCondition`. A bare `kReleaseMode` matches none of these.
- `_isDebugGuardCondition` (line ~263) has no `kReleaseMode` pattern. So `!kReleaseMode` is not accepted as a wrapping guard or as a negated early-return guard.

---

## Suggested Fix

Treat `kReleaseMode` with inverted polarity. It must not be added to `_isDebugGuardCondition` as a plain regex match, because `if (kReleaseMode) { debugPrint(); }` runs in release and must still be reported.

- Early-exit predicate: also accept `kReleaseMode`, `kReleaseMode == true`, `kReleaseMode != false`, and `kReleaseMode || other` (every release path exits).
- Wrapping guard: accept `!kReleaseMode`, `kReleaseMode == false`, `kReleaseMode != true`, and `!kReleaseMode && other`.
- `if (!kReleaseMode) return;` leaves only release builds running afterwards, so a following call must be reported.

All of this is decidable from the AST of the enclosing function.

Related observation: `_isDebugGuardCondition` matches `\bkDebugMode\b` anywhere in the condition text, and `_hasAncestorGuard` does not check which branch of the `if` holds the call. **Unverified** by a scan; not the subject of this report, but a polarity-aware `kReleaseMode` check should not copy that approach.

---

## Fixture Gap

`example/lib/debug/avoid_unguarded_debug_fixture.dart` should include:

1. `if (kReleaseMode) return;` then `debugPrint` — expect NO lint
2. `if (!kReleaseMode) { debugPrint }` — expect NO lint
3. `if (kReleaseMode) { debugPrint }` — expect LINT
4. `if (!kReleaseMode) return;` then `debugPrint` — expect LINT

---

## Environment

- saropa_lints version: 17.15.0
- Dart SDK version: 3.14.0 (stable), windows_x64

---

## Resolution (2026-12-04)

Rule v4: `kReleaseMode` is read with polarity from the condition AST (`lib/src/release_mode_guard_utils.dart`). Early exits that every release build takes, the `then` branch no release build takes and the `else` branch of a release check are guards. `if (kReleaseMode) { ... }` and `if (!kReleaseMode) return;` still report. Tests: `test/rules/testing/debug_rules_test.dart`. Fixture: `example/lib/debug/avoid_unguarded_debug_fixture.dart`.

The separate observation about `_isDebugGuardCondition` text matching is unchanged.
