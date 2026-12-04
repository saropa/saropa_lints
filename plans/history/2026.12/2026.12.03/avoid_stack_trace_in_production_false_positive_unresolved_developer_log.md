# BUG: `avoid_stack_trace_in_production` — `dart:developer` `log()` exemption is lost without type resolution

**Status: Fixed**

Created: 2026-12-03
Rule: `avoid_stack_trace_in_production`
File: `lib/src/rules/security/security_network_input_rules.dart` (line ~5213)
Severity: False positive
Rule version: v1 (fixed in v2)

---

## Summary

The rule exempts `dart:developer`'s `log()` only when `node.methodName.element` resolves. In an unresolved pass (`ScanRunner.run()`, `parseString`) the element is null, the exemption is skipped, and the call is reported as "Stack trace exposed to user-visible output".

---

## Attribution Evidence

```bash
grep -rn "'avoid_stack_trace_in_production'" lib/src/rules/
# lib/src/rules/security/security_network_input_rules.dart:5160:    'avoid_stack_trace_in_production',
```

---

## Reproducer

```dart
import 'dart:developer' show log;

void decode() {
  try {
    int.parse('x');
  } on FormatException catch (e, stackTrace) {
    log('decode failed', error: e, stackTrace: stackTrace); // LINT, should NOT lint
  }
}
```

Run `dart run saropa_lints:scan <project>` without `--resolve`, on a project whose configuration enables the rule (or add `--tier comprehensive`).

Verified on 17.14.1 with `--tier comprehensive`:

| File | Unresolved | `--resolve` |
|---|---|---|
| The snippet above | reported (line 7) | not reported |
| Same with `import 'dart:developer' as developer;` and `developer.log(...)` | reported | not reported |
| Control: locally declared `log()` receiving a stack trace | reported | reported |

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic, same as the resolved scan |
| **Actual** | `[avoid_stack_trace_in_production]` on the `log()` call |

---

## Root Cause

```dart
if (methodName == 'log' &&
    node.methodName.element?.library?.uri.toString() ==
        'dart:developer') {
  return;
}
```

A null element falls through to `_hasStackTraceArg`, whose source-text fallback matches the `stackTrace:` argument label.

The earlier fix (`plans/history/2026.09/2026.09.05/avoid_stack_trace_in_production_false_positive_cli_tool.md`) covers the resolved path only.

---

## Suggested Fix

When `node.methodName.element` is null and the method is `log`, decide from syntax: return without reporting if the compilation unit imports `dart:developer` such that the call target binds to it (unprefixed import with no `show`/`hide` excluding `log`, or a matching prefix on `node.target`) and the unit declares no `log` of its own and the enclosing class has no `log` member.

Alternative: do not run the `log` branch of this rule in unresolved passes.

---

## Fixture Gap

Add an unresolved-scan test for:

1. `import 'dart:developer' show log;` plus `log(..., stackTrace: stackTrace)` — expect NO lint
2. `import 'dart:developer' as developer;` plus `developer.log(..., stackTrace: stackTrace)` — expect NO lint
3. Locally declared `log()` receiving a stack trace — expect LINT

---

## Environment

- Rule source read at saropa_lints 17.14.1
- Downstream: `saropa_dart_utils` `lib/json/json_utils.dart`, four `log()` calls. A fast (unresolved) scan there on 2026-12-01 with 17.13.0 reported eight such calls.
- Downstream on 17.14.1: unresolved scan reports eight calls (four in `lib/json/json_utils.dart`, two in `lib/base64/base64_utils.dart`, two in `lib/async/async_more_utils.dart`); `--resolve` reports none of them.
- Not confirmed: which scan path produced the current editor diagnostics (`.saropa/diagnostics/lints.json` names producer version 17.14.19).

---

## Finish Report (2026-12-03)

### Changes

- `lib/src/developer_log_binding_utils.dart` (new): decides from syntax whether a `log` call binds to `dart:developer`, using import prefixes, `show`/`hide` combinators, the `log()` signature and lexically visible declarations.
- `lib/src/rules/security/security_network_input_rules.dart`: the rule uses the element when present and the syntactic check otherwise; message version bumped to `{v2}`; the class doc comment, which described `require_secure_storage_error_handling`, now describes this rule.
- `test/rules/security/avoid_stack_trace_in_production_developer_log_test.dart` (new): exempt and still-reported cases without resolution, plus two resolved controls.
- `example/lib/security/avoid_stack_trace_in_production_fixture.dart`: comment updated.
- `CHANGELOG.md`: bullet under `### Fixed`.

### Verification

- The new test file passes (27 tests). The existing debug-guard and security rule tests passed (167 tests).
- `dart analyze --fatal-infos` on the four changed Dart files reports no issues.
- Scans with `--tier comprehensive` over a temporary project holding the `show log` repro, the prefixed variant, the locally declared `log()` control and copies of the three downstream files with their ignore comments removed: unresolved and `--resolve` each report only the control.

### Limitations of the unresolved pass

- A plain unprefixed import of another non-SDK library that exports its own `log` is invisible without resolution; such a call is exempted when its arguments fit the `dart:developer` signature.
- A `part` file has no imports of its own and stays reported.

