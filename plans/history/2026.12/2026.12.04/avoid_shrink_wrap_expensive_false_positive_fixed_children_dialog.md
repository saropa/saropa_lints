# BUG: `avoid_shrink_wrap_expensive` — a dialog list with two fixed children is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_shrink_wrap_expensive`, `require_refresh_indicator_on_lists`
File: `lib/src/rules/widget/scroll_rules.dart` (line ~988)
Severity: False positive
Rule version: avoid_shrink_wrap_expensive v5, require_refresh_indicator_on_lists v3

---

## Summary

Shrink wrap cost is bounded for two children, and pull to refresh has no meaning in this dialog.

---

## Attribution Evidence

```bash
grep -rn "'avoid_shrink_wrap_expensive'" lib/src/rules/
# lib/src/rules/widget/scroll_rules.dart:988
grep -rn "'require_refresh_indicator_on_lists'" lib/src/rules/
# lib/src/rules/widget/scroll_rules.dart:869
```

---

## Reproducer

```dart
Widget dialog() => Dialog(
  child: ListView(shrinkWrap: true, children: const [Text('a'), Text('b')]), // OK
);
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

Neither rule exempts a short literal child list. The refresh rule overlay exemption misses this builder shape.

---

## Suggested Fix

Exempt a short literal `children:` list, and extend dialog detection to builder callbacks.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/spirituality/tarot_birth_card_note.dart:46 (shrink wrap)
- lib/components/spirituality/tarot_birth_card_note.dart:43 (refresh indicator)

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed. `avoid_shrink_wrap_expensive` (v6) skips a literal `children:` list of at most five entries without spread or `for`. `require_refresh_indicator_on_lists` (v4) skips lists inline under a project overlay wrapper.

Correction: builder callbacks were already covered; the miss was that `isInsideTransientOverlay` did not recognize wrapper names such as `showDialogCommon`. The change is in the shared helper, so other rules using it follow. The short-literal exemption was not applied to the refresh rule.

Tests: `test/rules/widget/widget_downstream_fp_batch_test.dart`.
