# BUG: `require_notify_listeners` — any assignment to a private field is reported

**Status: Fixed**

Created: 2026-12-04
Rule: `require_notify_listeners`
File: `lib/src/rules/core/state_management_rules.dart` (line ~66)
Severity: False positive
Rule version: require_notify_listeners v5

---

## Summary

Lazy starts, ticker lifecycle, dispose and test-only timer settles assign private fields that need no notification.

---

## Attribution Evidence

```bash
grep -rn "'require_notify_listeners'" lib/src/rules/
# lib/src/rules/core/state_management_rules.dart:66
```

---

## Reproducer

```dart
class C extends ChangeNotifier {
  Future<int>? _load;
  Future<int> load() => _load ??= fetch(); // OK
  @override
  void dispose() { _load = null; super.dispose(); } // OK
}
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

The rule does not check whether the field is observable through a public member.

---

## Suggested Fix

Skip `dispose`, lazy `??=` starts, ticker and timer fields, and methods that delegate to one that notifies.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/user/pro/pro_screen_purchase_controller.dart:43,52,124
- lib/components/weather/glyph/weather_motion_clock.dart:48,54
- lib/service/app_badge/tab_badge_service.dart:266,305,315

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Rule v6. Skips `dispose`, `Timer`/`Ticker`/`StreamSubscription` fields, `??=` in value-returning methods, private fields no public reader exposes, and methods delegating to a sibling that notifies. The three triggering files checked: no diagnostic. Regression tests: `test/rules/code_quality/batch_fp_fixes_2026_12_04_test.dart`.
