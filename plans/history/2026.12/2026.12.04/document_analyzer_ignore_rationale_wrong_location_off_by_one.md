# BUG: `document_analyzer_ignore_rationale` — the diagnostic is reported one line below the bare ignore

**Status: Open**

Created: 2026-12-04
Rule: `document_analyzer_ignore_rationale`
File: `lib/src/rules/stylistic/stylistic_rules.dart` (line ~5562)
Severity: Wrong location
Rule version: document_analyzer_ignore_rationale v1

---

## Summary

The finding is valid. The reported line is wrong.

---

## Attribution Evidence

```bash
grep -rn "'document_analyzer_ignore_rationale'" lib/src/rules/
# lib/src/rules/stylistic/stylistic_rules.dart:5562
```

---

## Reproducer

```dart
// ignore: some_rule        <- bare ignore, report expected here
final x = 1;                 // report lands here
```

Reduced from source reading. Not run.

**Frequency:** Always, for these patterns.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | Diagnostic on the offending line |
| **Actual** | Diagnostic one line lower |

---

## Root Cause

The rule passes `i + 1` to `getOffsetOfLine`, which is 0-based.

---

## Suggested Fix

Pass the 0-based index.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Must Still Be Flagged

- [plan_additional_rules_31_40_fixture.dart:59](../example/lib/plan_additional_rules_31_40_fixture.dart#L59): the bare ignore must be reported, on line 59. The current code reports at line 60.

No local fixture covers a documented ignore. This one must stay silent:

```dart
// ignore: dead_code -- kept for the fixture
void _documentedIgnore() {}
```

The same `getOffsetOfLine(i + 1)` call is in `duplicate_ignore_comment` ([stylistic_rules.dart:5366](../lib/src/rules/stylistic/stylistic_rules.dart#L5366)).

Verdicts come from reading the rule source. Not run.

---

## Triggering Sites (downstream app)

- The search place index source file: ignore on line 32, report on line 33

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Confirmed with the scan CLI: a bare ignore on line 1 was reported on line 2; `duplicate_ignore_comment` had the same off-by-one. Both rules in `lib/src/rules/stylistic/stylistic_rules.dart` now pass the 0-based index to `LineInfo.getOffsetOfLine` (the `i + 1` form also threw `ArgumentError` for a comment on the file's last line). `duplicate_ignore_comment` also trims a CRLF `\r` from its span. Regression test: `test/scan/ignore_comment_rule_location_test.dart` (runs the real rules through `ScanRunner`). Fixture: documented-ignore GOOD case added to `example/lib/plan_additional_rules_31_40_fixture.dart`; the existing bare-ignore `expect_lint` now matches line 59.
