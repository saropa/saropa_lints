# BUG: `prefer_layout_builder_for_constraints` — screen width used to match an overlay calculation is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `prefer_layout_builder_for_constraints`
File: `lib/src/rules/widget/widget_layout_constraints_rules.dart` (line ~2831)
Severity: False positive
Rule version: prefer_layout_builder_for_constraints (no version tag)

---

## Summary

The screen width is needed to match a slide menu that computes from the screen width.

---

## Attribution Evidence

```bash
grep -rn "'prefer_layout_builder_for_constraints'" lib/src/rules/
# lib/src/rules/widget/widget_layout_constraints_rules.dart:2831
```

---

## Reproducer

```dart
double extent(BuildContext c) => MediaQuery.sizeOf(c).width * 0.25; // OK when mirroring a screen-relative calculation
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

Screen-relative intent is not distinguished from parent sizing.

---

## Suggested Fix

Skip when the value feeds a slide or overlay extent and not a child size.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/youtube/youtube_video_list_widget.dart:146

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed. A screen dimension passed as a named argument (other than `width:`/`height:`) to a method returning `int`, `bool` or an enum is skipped.

The reproducer in this report (`.width * 0.25`) was already exempt; the triggering site was the named-argument calculation. A general "overlay or slide extent" exemption was not added.

Tests: `test/rules/widget/widget_downstream_fp_batch_test.dart`.
