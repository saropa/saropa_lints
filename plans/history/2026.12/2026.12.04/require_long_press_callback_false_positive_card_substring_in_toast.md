# BUG: `require_long_press_callback` — a snackbar widget named ToastCard is treated as a list item

**Status: Fixed**

Created: 2026-12-04
Rule: `require_long_press_callback`
File: `lib/src/rules/widget/widget_patterns_require_rules.dart` (line ~1096)
Severity: False positive
Rule version: require_long_press_callback v3

---

## Summary

A tap-to-dismiss snackbar is reported as a list item without a long press.

---

## Attribution Evidence

```bash
grep -rn "'require_long_press_callback'" lib/src/rules/
# lib/src/rules/widget/widget_patterns_require_rules.dart:1096
```

---

## Reproducer

```dart
Widget f() => GestureDetector(onTap: dismiss, child: const ToastCard()); // OK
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

The match is on "Card" inside the class name.

---

## Suggested Fix

Require a list context, or exclude toast and snackbar names.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/static_data/static_content_reimport_banner.dart:113

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed (v4). Source-text matching replaced by an AST walk over built widget names; toast and snackbar widgets and their subtrees are excluded.

Tests: `test/rules/widget/widget_downstream_fp_batch_test.dart`.
