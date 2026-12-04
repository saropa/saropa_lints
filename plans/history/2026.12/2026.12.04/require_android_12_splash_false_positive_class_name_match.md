# BUG: `require_android_12_splash` — a Dart class with Splash in its name is reported although Android 12 styles exist

**Status: Fixed**

Created: 2026-12-04
Rule: `require_android_12_splash`
File: `lib/src/rules/platforms/android_rules.dart` (line ~415)
Severity: False positive
Rule version: require_android_12_splash v2

---

## Summary

The app ships Android 12 splash styles in values-v31. The rule reports anyway.

---

## Attribution Evidence

```bash
grep -rn "'require_android_12_splash'" lib/src/rules/
# lib/src/rules/platforms/android_rules.dart:415
```

---

## Reproducer

```dart
class SpinSplash extends StatefulWidget {} // OK when res/values-v31/styles.xml configures the splash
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

The match is on the class name. Project resources are not read.

---

## Suggested Fix

Check `android/app/src/main/res/values-v31/styles.xml` before reporting.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/splash/spin_and_settle_splash.dart:25,60

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Rule v3. Silent when a day `values-v31`+ `styles.xml`/`themes.xml` under `android/app/src/main/res` sets a `windowSplashScreen*` item. The triggering file checked: no diagnostic. Regression tests: `test/rules/code_quality/batch_fp_fixes_2026_12_04_test.dart`.
