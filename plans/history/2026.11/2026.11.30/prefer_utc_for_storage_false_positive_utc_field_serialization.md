# BUG: `prefer_utc_for_storage` — False Positive on Field Serialization When the Value Is Converted to UTC at the Construction Site

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-11-30
Rule: `prefer_utc_for_storage`
File: `lib/src/rules/core/async_rules.dart` (line ~2041, `PreferUtcForStorageRule`; field check at `_fieldIsAlwaysUtc` ~2272)
Severity: False positive (reporter priority 4 / info; the rule itself emits WARNING)
Rule version: v4 | Since: unknown | Updated: unknown

Triggering location: `lib/src/server/host_statement_capture.dart` line 38 (the `// ignore:` sits on line 38, the flagged `at.toIso8601String()` is line 39) in `saropa_drift_advisor`.

---

## Summary

The rule fires on `at.toIso8601String()` inside `toJson()` even though `at` is always UTC: the only construction site passes `DateTime.now().toUtc()`. The rule inspects the serialization call site and (for fields) the declaring class's own initializers, but the field is set through an initializing formal (`required this.at`), so the UTC conversion that happens at the call site of the constructor is invisible to it. Expected: no diagnostic because the value is provably UTC across the program.

---

## Attribution Evidence

```bash
# Positive — rule IS defined here
grep -rn "prefer_utc_for_storage" D:\src\saropa_lints\lib\src\rules\
# lib/src/rules/core/async_rules.dart:2069:    'prefer_utc_for_storage',
# lib/src/rules/core/async_rules.dart:2070:    '[prefer_utc_for_storage] Local time stored without UTC conversion '

# Negative — rule is NOT defined in the sibling repo (only suppression comments reference it)
grep -rn "prefer_utc_for_storage" ../saropa_drift_advisor/lib/src ../saropa_drift_advisor/extension/src | grep -v "ignore:"
# Expected: 0 matches (confirmed: 0 matches)
```

**Emitter registration:** `lib/src/rules/core/async_rules.dart:2068` (`_code`)
**Rule class:** `PreferUtcForStorageRule` (`async_rules.dart:2041`) — registered in `lib/saropa_lints.dart:1561`
**Diagnostic `source` / `owner` as seen in Problems panel:** `saropa_lints` (`prefer_utc_for_storage`)

---

## Reproducer

Minimal form of the real code in `saropa_drift_advisor/lib/src/server/host_statement_capture.dart` (class at lines 20-41, construction at line 219-223):

```dart
final class HostStatement {
  const HostStatement({
    required this.sql,
    required this.kind,
    required this.at, // initializing formal: field is NOT assigned in an initializer list
  });

  final String sql;
  final String kind;
  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'sql': sql,
    'kind': kind,
    'at': at.toIso8601String(), // LINT — but should NOT lint (false positive)
  };
}

// Sole construction site (same library):
final entry = HostStatement(
  sql: stored,
  kind: isRead ? 'read' : 'write',
  at: DateTime.now().toUtc(), // already UTC here
);
```

**Frequency:** Always, for any `final DateTime` field initialized via `this.field` (initializing formal) whose callers pass `.toUtc()`. The pattern is idiomatic for const-capable value classes, so it is common.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic (value is UTC at its only construction site) |
| **Actual** | `[prefer_utc_for_storage] Local time stored without UTC conversion causes incorrect values when restored in different timezones. {v4}` reported on `at.toIso8601String()` |

---

## AST Context

```
ClassDeclaration (HostStatement)
  └─ MethodDeclaration (toJson)
      └─ ExpressionFunctionBody
          └─ SetOrMapLiteral
              └─ MapLiteralEntry ('at': ...)
                  └─ MethodInvocation (at.toIso8601String)  ← node reported here
                      target: SimpleIdentifier (at) → GetterElement → FieldElement (final, not late)
```

The enclosing statement/expression contains `toJson`/`<String, dynamic>{...}` text, which matches `_storagePatterns` (`\btoJson\w*\s*\(` / map serialization), so the storage-context gate passes and the rule falls through to the UTC checks.

---

## Root Cause

The brief for this report hypothesized that the rule only checks the immediate receiver for `.toUtc()`. Reading the source shows that is only partly true; the rule already has two upstream checks, and this case slips past both:

1. `_expressionIsUtc(target)` (line 2138) — target is the bare identifier `at`, not a `.toUtc()` call. Not UTC.
2. `_isUpstreamUtc(target)` (line 2163) — handles only `LocalVariableElement` with a `final` UTC initializer. `at` is a field. Returns false.
3. `_fieldIsAlwaysUtc(target)` (line 2170) — handles fields, but only when the declaring class itself proves UTC: either a field-declaration initializer, or EVERY generative constructor assigning the field in its initializer list via `_expressionIsUtc`. `HostStatement`'s constructor uses the initializing formal `this.at`, so the loop at lines 2320-2328 finds no `ConstructorFieldInitializer`, `utcAssigned` stays false, and line 2328 returns false ("Initializing formal ... returns false => still reported" per the doc comment at 2270).

So the UTC conversion happens in the constructor's CALLER (`DateTime.now().toUtc()` at the construction site), which the rule intentionally does not trace.

**Design constraint found in the source (must be respected by any fix):** the doc comment on `_isUpstreamUtc` (lines 2235-2249) records that tracing fields back to construction sites was tried and REMOVED because it requires whole-program analysis (redirecting factories, subclass `super(...)` forwarding, mixin-application aliases, tear-offs, construction sites in other files/parts). A same-file/private-class-only approximation was found to still miss paths. The fix therefore cannot simply be "recognize fields assigned from `.toUtc()` at construction" by scanning callers.

---

## Suggested Fix

Options that stay inside the "only suppress when UTC-ness is verifiable" principle, in order of soundness:

1. **Recognize a constructor-side UTC guarantee.** Treat a field as UTC when every generative constructor that uses an initializing formal for it also carries `assert(field.isUtc)` (or `assert(this.field.isUtc)`) in its initializer list. This is verifiable inside the declaring class (no caller tracing), is idiomatic, and makes the invariant checked at runtime in debug builds. The advisor class would add `assert(at.isUtc)` to the constructor. Fits the existing `_fieldIsAlwaysUtc` structure (extend the loop at 2320-2328 to accept an `AssertInitializer` whose condition is `<field>.isUtc` when the field is also an initializing formal).
2. **Accept an initializing formal when the constructor is not reachable outside the class** (private named constructor, or library-private class) AND every in-library call passes a UTC expression. Rejected-risk: this is the same-file approximation the source says was already found incomplete (redirecting factories, tear-offs, subclasses); do not reintroduce without a completeness argument.
3. **Do nothing in the rule; document the suppression.** Users keep `// ignore: prefer_utc_for_storage` with a reason (current workaround in saropa_drift_advisor). Acceptable if option 1 is judged out of scope, but the diagnostic message/correction should then mention the `assert(x.isUtc)` escape hatch.

Recommended: option 1.

---

## Fixture Gap

The fixture at `example*/lib/core/prefer_utc_for_storage_fixture.dart` should include:

1. **Initializing formal + `assert(at.isUtc)` in initializer list, serialized in `toJson()`** — expect NO lint (after fix).
2. **Initializing formal, no assert, caller passes `.toUtc()`** — expect LINT (caller not traced by design).
3. **Initializing formal + assert on only one of two generative constructors** — expect LINT.
4. **Initializer-list `at = now.toUtc()`** — expect NO lint (existing behavior; regression guard).
5. **`late final` / non-final field with assert** — expect LINT (assignable elsewhere).

---

## Changes Made

Uncommitted. Suggested fix option 1, rule version v4 to v5, in `lib/src/rules/core/async_rules.dart`:

- A `final` field passes when every generative, non-redirecting constructor assigns it a UTC value or asserts `isUtc` in its initializer list (`assert(at.isUtc)`; `assert(at == null || at.isUtc)` for a nullable field). Constructor callers are still not traced.
- Reads written as `at!` or in parentheses resolve to the same field.
- Sibling false positives fixed: `: at = null`, `DateTime.timestamp()`, and `fromMillisecondsSinceEpoch`/`fromMicrosecondsSinceEpoch` with a literal `isUtc: true`.
- Correction message and DartDoc name the assert form.

**Consumer action (`saropa_drift_advisor`):** `assert(at.isUtc)` does not compile in a `const` constructor, so `HostStatement` must add the assert AND drop `const`. The reproducer above still lints until both are done.

---

## Tests Added

- Updated `test/rules/core/async_remaining_fp_test.dart`: `dart test test/rules/core/async_remaining_fp_test.dart test/rules/core/async_rules_test.dart`, 146 passed (40 + 106).
- Updated fixture `example/lib/async/prefer_utc_for_storage_fixture.dart`.

---

## Commits

<!-- Add commit hashes as fixes land. -->

---

## Environment

- saropa_lints version: 17.12.0 (local checkout `D:\src\saropa_lints`, HEAD `d3d7becac`)
- Dart SDK version: >=3.11.0 (saropa_drift_advisor floor)
- custom_lint version: unverified
- Triggering project/file: `saropa_drift_advisor` — `lib/src/server/host_statement_capture.dart` lines 20-41 (class) and 219-223 (construction)

---

## Finish Report (2026-11-30)

### Defect

`prefer_utc_for_storage` reported the serialization of a `final DateTime` field supplied through an initializing formal (`required this.at`), even when callers passed a UTC value. The rule does not trace constructor callers, and the declaring class had no way to state the UTC invariant that the rule would accept.

### Changes

- `lib/src/rules/core/async_rules.dart`: rule version v4 to v5. A `final`, non-`late` field with no declaration initializer is accepted when every generative, non-redirecting constructor assigns it a UTC value or `null`, or asserts UTC in its initializer list (`assert(at.isUtc)`, or `assert(at == null || at.isUtc)` for a nullable field).
- Reads written as `at!` or in parentheses resolve to the same field.
- `DateTime.timestamp()` and the from-epoch constructors with a literal `isUtc: true` count as UTC.
- The correction message and DartDoc name the assert form.
- `example/lib/async/prefer_utc_for_storage_fixture.dart`, `test/rules/core/async_remaining_fp_test.dart`, and `CHANGELOG.md` were updated to match.

### Verification

- `test/rules/core/async_remaining_fp_test.dart`: 40 passed.
- `test/rules/core/async_rules_test.dart`: 106 passed.
- `anti_pattern_detection_test.dart`: 5 passed.
- The fixture scan was not rerun after the last edits.

### Limits

- The reproducer still lints until the consumer adds `assert(at.isUtc)` and drops `const` from the constructor.
- Asserts are stripped from release builds, so the invariant is not checked there.
- A subclass override of the field's getter is not detected; such a read is accepted.
- Constructor callers are not traced.

### Pre-existing gaps, not fixed

- Epoch getters (`millisecondsSinceEpoch`, `microsecondsSinceEpoch`) are never reported.
- A map returned from inside `toJson`/`toMap` is missed.
- Display-only formatting in expression-bodied members can be reported when the file contains storage-like calls.
