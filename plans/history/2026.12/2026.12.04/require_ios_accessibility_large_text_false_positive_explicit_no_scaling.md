# BUG: `require_ios_accessibility_large_text` — a glyph with TextScaler.noScaling in a fixed circle is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `require_ios_accessibility_large_text`
File: `lib/src/rules/platforms/ios_capabilities_permissions_rules.dart` (line ~2712)
Severity: False positive
Rule version: require_ios_accessibility_large_text v2

---

## Summary

The author opted out of scaling on purpose for a fixed-size painted glyph.

---

## Attribution Evidence

```bash
grep -rn "'require_ios_accessibility_large_text'" lib/src/rules/
# lib/src/rules/platforms/ios_capabilities_permissions_rules.dart:2712
```

---

## Reproducer

```dart
TextPainter p() => TextPainter(textScaler: TextScaler.noScaling, textDirection: TextDirection.ltr); // OK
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

An explicit `noScaling` is not treated as intent.

---

## Suggested Fix

Skip when `textScaler: TextScaler.noScaling` is stated.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/spirituality/journey/spiritual_journey_path_painter.dart:123

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Explicit `textScaler: TextScaler.noScaling` on a `TextPainter` is accepted. `Text`/`RichText` opt-outs, `linear(1)` and an omitted painter scaler are still reported. The reproducer above has no `TextStyle`, so it never triggered the rule; the triggering site shape (painter with a literal `fontSize`) did. Tests: `test/rules/ui/accessibility_layout_false_positive_resolved_test.dart`.
