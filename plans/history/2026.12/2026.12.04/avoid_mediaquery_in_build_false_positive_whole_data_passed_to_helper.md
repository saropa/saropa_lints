# BUG: `avoid_mediaquery_in_build` — passing the whole MediaQueryData to a helper is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_mediaquery_in_build`
File: `lib/src/rules/widget/widget_patterns_avoid_prefer_rules.dart` (line ~2373)
Severity: False positive
Rule version: avoid_mediaquery_in_build v6

---

## Summary

The helper reads display features, orientation and size.

---

## Attribution Evidence

```bash
grep -rn "'avoid_mediaquery_in_build'" lib/src/rules/
# lib/src/rules/widget/widget_patterns_avoid_prefer_rules.dart:2373
```

---

## Reproducer

```dart
Widget build(BuildContext c) => describe(MediaQuery.of(c)); // OK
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

Use of the whole object is not recognized.

---

## Suggested Fix

Skip when the result is passed on as `MediaQueryData`.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/system/about/about_section_environment.dart:228

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed (v7). A `MediaQuery.of` call passed to a parameter typed `MediaQueryData` is skipped.

Tests: `test/rules/widget/widget_downstream_fp_batch_test.dart`.
