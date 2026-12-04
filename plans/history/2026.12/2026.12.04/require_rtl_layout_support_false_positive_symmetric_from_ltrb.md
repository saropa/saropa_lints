# BUG: `require_rtl_layout_support` — fromLTRB with equal left and right is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `require_rtl_layout_support`
File: `lib/src/rules/ui/internationalization_rules.dart` (line ~2922)
Severity: False positive
Rule version: require_rtl_layout_support v1

---

## Summary

Insets with equal left and right are identical in both directions.

---

## Attribution Evidence

```bash
grep -rn "'require_rtl_layout_support'" lib/src/rules/
# lib/src/rules/ui/internationalization_rules.dart:2922
```

---

## Reproducer

```dart
const p = EdgeInsets.fromLTRB(8, 0, 8, 4); // OK
```

Reduced from source reading. Not run.

**Frequency:** Always, for these patterns.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | Diagnostic reported |

---

## Root Cause

Every `fromLTRB` call is flagged without comparing arguments.

---

## Suggested Fix

Skip when the left and right arguments are equal.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Must Still Be Flagged

No local fixture covers `fromLTRB`. Add this case. The rule reports every `EdgeInsets.fromLTRB` ([internationalization_rules.dart:2953](../lib/src/rules/ui/internationalization_rules.dart#L2953)), and arguments 1 and 3 differ here, so it must stay reported.

```dart
// expect_lint: require_rtl_layout_support
final _badInsets = EdgeInsets.fromLTRB(8, 0, 4, 0);
```

Check the rule's quick fix against this case too.

Verdicts come from reading the rule source. Not run.

---

## Triggering Sites (downstream app)

- lib/components/people_strip/people_strip_block.dart:138
- lib/components/user/user_settings/app_spacing_setting_row.dart:120,141

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

`EdgeInsets.fromLTRB` is skipped when left and right are the same literal value or the same variable/property read. The quick fix already declines `fromLTRB`. Tests: `test/rules/ui/accessibility_layout_false_positive_resolved_test.dart`.
