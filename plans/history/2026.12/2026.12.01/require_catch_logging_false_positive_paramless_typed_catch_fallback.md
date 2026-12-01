# BUG: `require_catch_logging` — False positive on a parameterless typed catch that returns a fallback (marked Fixed, still fires)

**Status: Closed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `require_catch_logging`
File: `lib/src/rules/security/security_network_input_rules.dart` (line ~4744)
Severity: False positive (forces `// ignore:` on the standard `tryParse`-style fallback idiom)
Rule version: v2 | Since: v4.0.0 | Updated: v4.13.0

---

## Summary

A narrow typed catch with no exception variable that returns a fallback is still reported, for example `on FormatException { return s; }`. This is the exact pattern ("Pattern 1: documented fallback return", `on NoSuchMethodError { return false; }`) in `plans/history/2026.09/2026.09.05/require_catch_logging_false_positive_intentional_fallback.md`. That report is marked **Fixed**, but the 17.9.0 source and the current local source (17.13.0) both still report it.

The rule's own fixture also marks this shape as GOOD: `example/lib/security/require_catch_logging_fixture.dart:38-44`, `_good600Return`, `} on StateError { return false; }`, with no `expect_lint`. By source reading, the rule fires on that fixture, so the fixture and the rule disagree.

Related, different patterns (both closed): `plans/history/2026.10/2026.10.29/require_catch_logging_false_positive_typed_result_status_mapping.md` and `plans/history/2026.10/2026.10.31/require_catch_logging_false_positive_typed_catch_with_logging_fallback.md` (sibling-catch exemption).

Found by reading source only. The plugin was not run, so the "Actual" column below is derived from the rule logic and has not been observed.

---

## Attribution Evidence

```bash
grep -rn "'require_catch_logging'" lib/src/rules/
# lib/src/rules/security/security_network_input_rules.dart:4773:    'require_catch_logging',
```

Negative sibling-repo grep: not needed, the label is unambiguous.

**Emitter registration:** `lib/src/rules/security/security_network_input_rules.dart:4773`
**Rule class:** `RequireCatchLoggingRule` (`security_network_input_rules.dart:4744`), registered at `lib/saropa_lints.dart:1863`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.

// Percent-decode with a no-throw fallback (the tryParse idiom).
String decodeOrRaw(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException { // LINT, but should NOT lint
    return s;
  }
}

// Version probe (Pattern 1 of the 2026.09.05 report, still firing).
bool hasFeature(bool Function() probe) {
  try {
    return probe();
  } on NoSuchMethodError { // LINT, but should NOT lint
    return false;
  }
}

// Must keep linting:
String? catchAllNull(String s) {
  try {
    return Uri.decodeComponent(s);
  } on Object { // LINT, correct (catch-all, fixture _bad600ReturnNull)
    return null;
  }
}

String? untypedNull(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (e) { // LINT, correct (C1 fix: untyped catch discarding e)
    return null;
  }
}

void emptyTyped() {
  try {
    Uri.decodeComponent('%');
  } on FormatException {} // LINT, correct (empty body)
}
```

**Frequency:** Always, for a typed catch (type other than `Object`/`dynamic`) with no `catch (e)` parameter whose body ends in `return`/`continue`/`break` and contains no logging or throw keyword.

Seen in a downstream utilities package: one site carrying `// ignore: saropa_lints/require_catch_logging` on `} on FormatException { return s; }`.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic for a narrow typed catch handled by control flow. Untyped / `on Object` catches returning literals and empty catches still lint |
| **Actual** | `[require_catch_logging] Catch block swallows the exception without logging or rethrowing. ...` reported at the catch clause (derived from source) |

---

## AST Context

```
FunctionDeclaration (decodeOrRaw)
  └─ BlockFunctionBody
      └─ TryStatement
          └─ CatchClause (on FormatException, exceptionParameter == null)  ← reported
              └─ Block
                  └─ ReturnStatement (s)
```

---

## Root Cause

In `runWithReporter` (current source line numbers; 17.9.0 is +1):

1. The body is not empty, so the line-4827 early report is skipped.
2. `_siblingCatchLogs` (line 4835) is false because there is no sibling catch.
3. There are no logging or `throw`/`rethrow` keywords in the body.
4. The single-statement exemption (lines 4857-4862) accepts only `return <InstanceCreationExpression>`. `return s` / `return false` do not qualify.
5. `_isExceptionUsedMeaningfully` returns false immediately when `exceptionParameter == null` (line 4920; 17.9.0 line 4921).
6. The control-flow exemption is gated on `exceptionUsed && catchHandlesViaControlFlow(body)` (line 4883; 17.9.0 line 4884). With `exceptionUsed == false` it never applies, so the code falls through to `reporter.atNode(node)`.

The C1 fix moved the control-flow check behind the usage check so that `catch (e) { return null; }` keeps linting. That is right for untyped catches, but it also removed the exemption for typed catches, where naming the type is itself the acknowledgement that the failure is expected. This is why the 2026.09.05 report's Pattern 1, and the fixture's `_good600Return`, `_good600Continue` and `_good600Break` cases, fire again.

---

## Suggested Fix

Before the usage check, exempt typed catches whose type is narrower than `Object`/`dynamic` when the body handles via control flow:

```dart
final TypeAnnotation? type = node.exceptionType;
final bool isNarrowTyped = type != null &&
    !(type.type?.isDartCoreObject ?? false) &&
    !(type.type is DynamicType);
if (isNarrowTyped && catchHandlesViaControlFlow(body)) return;
```

This keeps `on Object { return null; }` (fixture `_bad600ReturnNull`, `_bad600ReturnFalse`), untyped `catch (e) { return null; }` (C1) and empty bodies (`_bad600Empty`) linting. Maintainer call: whether `on Exception` / `on Error` count as narrow. The fixture's `_good600Continue` / `_good600Break` use `on Exception` and are marked GOOD, which suggests yes.

---

## Fixture Gap

`example/lib/security/require_catch_logging_fixture.dart` already marks `_good600Return` (line 38), `_good600Continue` (line 50) and `_good600Break` (line 63) as NO lint. Verify the fixture harness actually asserts absence of a diagnostic there, since by source reading the rule fires on all three. Add:

1. `on FormatException { return s; }` returning a non-literal identifier: expect NO lint
2. `on FormatException {}`: expect LINT
3. `catch (e) { return null; }` (untyped): expect LINT (keep C1)
4. `on Object { return s; }`: expect LINT

---

## Resolution (2026-12-01)

Confirmed by source reading and by running the rule through the resolved harness: the C1 usage check made the control-flow exemption unreachable for any catch without a used exception variable, so `_good600Return`, `_good600Continue` and `_good600Break` fired despite being marked GOOD. The fixture's GOOD cases were never executed, so nothing caught it.

Fix in `RequireCatchLoggingRule.runWithReporter`: before the usage check, a narrow typed catch (`_isNarrowTypedCatch`) whose body ends in return/continue/break is exempt, with or without an exception variable. Narrow means any `on <Type>` other than `Object`, `dynamic` or `Error`. The resolved type is used when present and the written name otherwise (the syntactic scan has no types). `on Exception` counts as narrow, per the fixture. `on Error` stays broad (maintainer call, kept firing as before). Untyped `catch (e) { return null; }` (C1), `on Object`, empty bodies and typed catches with no control flow still report. Message tag bumped to `{v3}`.

Tests: `test/rules/security/require_catch_logging_test.dart` (new, 14 cases) plus a fixture-wide check that only `_bad600*` functions are reported. Fixture additions: `_good600TypedFallback`, `_good600TypedWildcard`, `_bad600ObjectReturnsValue`, `_bad600UntypedDiscarded`, `_bad600TypedEmpty`, `_bad600TypedNoControlFlow`.

---

## Environment

- saropa_lints version: 17.9.0 (resolved in the downstream package). Rule logic re-read at local source 17.13.0: same logic, lines shifted by -1, so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package (one site)
- Found by reading source only; the plugin was not run.
