# BUG: `prefer_utc_for_storage` — False Positive When a DateTime Field Was Assigned a UTC Value at Construction

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-11-30
Rule: `prefer_utc_for_storage`
File: `lib/src/rules/core/async_rules.dart` (line ~2081 `_code`; field check `_fieldIsAlwaysUtc` ~2310)
Severity: False positive — Medium (the workaround `.toUtc()` is a harmless no-op, but it adds noise and misleading "may be local" comments)
Rule version: v5 (source at `D:\src\saropa_lints`, package 17.12.0) | Since: unknown | Updated: unknown

Related: `plans/history/2026.11/2026.11.30/prefer_utc_for_storage_false_positive_utc_field_serialization.md` (same root cause, Fixed; first site there is `host_statement_capture.dart`). This report adds three more sites in `saropa_drift_advisor` and records the constraints on the fix options. Merge or close against that file as appropriate.

---

## Summary

The rule flags `x.toIso8601String()` where `x` is a `final DateTime` field that is ALREADY UTC because every caller constructs it with `DateTime.now().toUtc()`. The rule matches the serialization call site and the declaring class only; it cannot see the UTC conversion at the constructor's call site. Expected: no diagnostic when the value is UTC by construction.

---

## Attribution Evidence

```bash
# Positive — rule IS defined here
grep -rn "'prefer_utc_for_storage'" D:\src\saropa_lints\lib\src\rules\
# lib/src/rules/core/async_rules.dart:2082:    'prefer_utc_for_storage',

# Negative — rule is NOT defined in the sibling repo
grep -rn "'prefer_utc_for_storage'" D:\src\saropa_drift_advisor\lib\src\ D:\src\saropa_drift_advisor\extension\src\
# (no output — 0 matches)
```

**Emitter registration:** `lib/src/rules/core/async_rules.dart:2082` (`_code`)
**Rule class:** `PreferUtcForStorageRule` (`async_rules.dart`, `runWithReporter` ~2130)
**Diagnostic `source` / `owner` as seen in Problems panel:** `saropa_lints` (`prefer_utc_for_storage`)

---

## Reproducer

All three real sites declare the field with an initializing formal (`required this.at` / `required this.createdAt`), not an initializer-list assignment:

```dart
class Event {
  // Initializing formal: the field is NOT assigned in an initializer list,
  // so the rule has no UTC evidence inside the declaring class.
  const Event({required this.at});

  final DateTime at;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(), // LINT — but should NOT lint (every caller passes UTC)
  };
}

// Every construction site passes an already-UTC value:
final e = Event(at: DateTime.now().toUtc());
```

Compliant-but-redundant form (what the consumer shipped as a workaround; does not lint, `.toUtc()` is a no-op):

```dart
Map<String, dynamic> toJson() => {
  'at': at.toUtc().toIso8601String(), // OK — redundant, at is already UTC
};
```

Note: the initializer-list form `Event() : at = DateTime.now().toUtc();` is NOT a reproducer. Per the existing source (`_fieldIsAlwaysUtc`, ~2310-2400) that form is already recognized and does not lint. Confirm against the current build before relying on it.

Real sites in `D:\src\saropa_drift_advisor`:

1. `lib/src/server/server_types.dart:38` — `Snapshot.toJson()`, `createdAt` (constructor at line 14, `required this.createdAt`). Populated at `snapshot_handler.dart:53` with `DateTime.now().toUtc()`.
2. `lib/src/server/server_types.dart:303` — query record `toJson()`, field `at` (constructor at line 247, `required this.at`). Populated at `server_context.dart:810` and `host_statement_capture.dart:222`, both `DateTime.now().toUtc()`.
3. `lib/src/server/table_activity_tracker.dart:46` — `TableActivityEvent.toJson()`, field `at` (constructor at line 28, `required this.at`). Populated at line 214 with `now`, where `now = DateTime.now().toUtc()` (line 194).

**Frequency:** Always, for a `final DateTime` field set via an initializing formal whose callers pass `.toUtc()`. Idiomatic for const-capable value classes, so common.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic (value is UTC at every construction site) |
| **Actual** | `[prefer_utc_for_storage] Local time stored without UTC conversion causes incorrect values when restored in different timezones.` reported on `at.toIso8601String()` |

---

## AST Context

```
ClassDeclaration (Event)
  └─ MethodDeclaration (toJson)
      └─ ExpressionFunctionBody
          └─ SetOrMapLiteral
              └─ MapLiteralEntry ('at': ...)
                  └─ MethodInvocation (at.toIso8601String)  ← node reported here
                      target: SimpleIdentifier (at) → FieldElement (final)
```

The rule evaluates the receiver (`at`) only. The reported node is the `MethodInvocation`; the UTC-ness lives in a different AST (the constructor call site), which is not on this parent chain.

---

## Root Cause

### Hypothesis A (consistent with source): UTC evidence lives at the caller, outside the declaring class

The rule's checks, in order: `_expressionIsUtc(target)` (receiver is a `.toUtc()` call? no, it is a bare identifier), `_isUpstreamUtc(target)` (local `final` with UTC initializer? no, it is a field), `_fieldIsAlwaysUtc(target)` (every generative constructor assigns the field a UTC value or asserts `isUtc` in the initializer list). With an initializing formal there is no `ConstructorFieldInitializer` and no assert, so all three return false and the rule reports.

The report's original premise (receiver-chain check only) is partly wrong: the rule already does field-level analysis inside the declaring class. What it deliberately does not do is trace constructor callers.

**Design constraint:** the doc comment on `_isUpstreamUtc` records that tracing fields back to construction sites was tried and removed. It needs whole-program analysis (redirecting factories, `super(...)` forwarding, tear-offs, other files/parts). A same-file approximation still missed paths.

---

## Suggested Fix

- **A. Document `// ignore:` as the escape hatch.** Acceptable, but it hides a real check for the whole line.
- **B. Cross-reference all constructor assignments** (all callers prove UTC). Rejected by the existing design constraint above; not sound without whole-program analysis.
- **C. Name/doc heuristic** (field name contains "utc", or class documents UTC-only). Unsound: names and docs are not enforced. Would silence real local-time bugs.
- **D. (Recommended, already implemented as v5 per the related report)** Accept `assert(field.isUtc)` in the constructor's initializer list when the field is an initializing formal. Verifiable inside the declaring class and checked at runtime in debug builds. Limitation: `assert(...)` is not allowed in a `const` constructor, so the consumer must drop `const`.

If D is judged too costly for const value classes, the remaining sound option is a documented `// ignore:`. Decide, then close this file against the related report.

---

## Fixture Gap

The fixture at `example/lib/async/prefer_utc_for_storage_fixture.dart` should include:

1. **`final DateTime` field + initializing formal + `assert(at.isUtc)` in a non-const constructor, serialized with `.toIso8601String()` in `toJson()`** — expect NO lint.
2. **Initializing formal, no assert, callers pass `.toUtc()`** — expect LINT (callers not traced by design; documents the limitation).
3. **Initializer-list `at = DateTime.now().toUtc()`, serialized in `toJson()`** — expect NO lint (regression guard).
4. **Two generative constructors, assert on only one** — expect LINT.
5. **Field assigned a local `final now = DateTime.now().toUtc()` via initializer list** — expect NO lint (mirrors `table_activity_tracker.dart`).

---

## Changes Made

Option D, delivered by the v5 change recorded in the related report (commit `87b3a6384`): `assert(field.isUtc)` in the constructor's initializer list is accepted. No caller tracing was added.

---

## Tests Added

None specific to this report. Fixture cases `AssertedStatement`, `HostStatement`, `UtcEntry` and `HalfAsserted` cover Fixture Gap items 1 to 4. Item 5 has no separate form: an initializer list cannot read a caller's local variable, so that site is an initializing formal (item 2).

---

## Commits

- `87b3a6384` fix: accept constructor-asserted UTC fields in prefer_utc_for_storage

---

## Environment

- saropa_lints version: 17.12.0 (`D:\src\saropa_lints\pubspec.yaml`; rule at v5)
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: not declared in `D:\src\saropa_lints\pubspec.yaml` (grep for `custom_lint` returned no match); analyzer plugin API used instead
- Triggering project/files: `D:\src\saropa_drift_advisor` — `lib/src/server/server_types.dart:38`, `server_types.dart:303`, `lib/src/server/table_activity_tracker.dart:46`

---

## Finish Report (2026-11-30)

**Root cause.** The UTC conversion happens in the constructor's caller, which the rule does not trace by design, and before v5 the declaring class had no accepted way to state the invariant.

**Resolution.** A `final`, non-`late` field is accepted when every generative, non-redirecting constructor assigns it UTC or `null`, or asserts UTC in its initializer list.

**Verification.** A resolved scan of the fixture reports exactly the `expect_lint` lines: the asserted and initializer-list classes are silent, while the unasserted and half-asserted classes are reported.

**Consumer action.** The three `saropa_drift_advisor` sites still lint until each constructor adds `assert(field.isUtc)`; a `const` constructor must also drop `const`. This is intended behavior.
