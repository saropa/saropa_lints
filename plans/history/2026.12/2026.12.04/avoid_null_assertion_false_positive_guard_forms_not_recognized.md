# BUG: `avoid_null_assertion` — guard clauses and several guard forms are not recognized

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_null_assertion`
File: `lib/src/rules/data/type_rules.dart` (line ~1196)
Severity: False positive
Rule version: avoid_null_assertion v8

---

## Summary

89 assertions that cannot throw are reported. Each is protected by a guard the rule does not credit. The rule documentation lists `if (x == null) return; x!` as safe.

---

## Attribution Evidence

```bash
grep -rn "'avoid_null_assertion'" lib/src/rules/
# lib/src/rules/data/type_rules.dart:1196
```

---

## Reproducer

```dart
void a(String? x) {
  if (x == null) return;
  print(x!); // OK, reported today
}
void b(String? x) {
  if (x?.isEmpty ?? true) return;
  print(x!); // OK
}
void c(String? x) {
  if (x?.isNotEmpty ?? false) print(x!); // OK
}
List<String> d(String? x) => [if (x != null && x.length > 1) x!]; // OK
String e(String? x) => x?.length == 2 ? x! : ''; // OK
void f(int? a, int? b) {
  if (a != null || b != null) print(a ?? b!); // OK
}
double g(double a, double b) => lerpDouble(a, b, 0.5)!; // OK, non-null inputs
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

`_isInSafeIfBlock` only walks the ancestors of the `!`. A preceding sibling `if` that exits (`return`, `continue`) is never examined. `_isInSafeTernary` handles only a direct `== null` or `!= null`. The collection-`if` branch does not walk `&&` chains. `?.isEmpty ?? true`, `?.isNotEmpty ?? false` and `isListNullOrEmpty(x)` are not understood. SDK `lerp` calls with non-null inputs need the `!` only because of the nullable signature.

---

## Suggested Fix

1. Scan preceding statements in each enclosing block for an early exit on a null or empty test, stopping at a reassignment. 2. Recognize the `?? true` exit and `?? false` positive forms. 3. Walk `&&` chains in `if`, collection-`if` and ternary conditions, and `?.length == n`. 4. Treat `a ?? b!` under `if (a != null || b != null)` as safe. 5. Exempt `lerp` calls with non-null arguments. 6. Credit a non-null assignment with no later `await`, a preceding `.where(f != null)`, and the else branch of `x == null || ...`.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

Representative sites (the same causes cover the rest of the 89):

- lib/database/drift_middleware/event_data/contact_event_bulk_io.dart:39
- lib/env/env_type_enum.dart:622
- lib/models/address/address_lat_long_model.dart:119
- lib/models/currency/currency_rate_model.dart:100,253,254,307,324,341,357
- lib/models/country/country_city_model.dart:119,164,232,302,314,319
- lib/models/country/country_state_model.dart:51,56,201,230,242,246
- lib/models/emergency/emergency_email.dart:31,46,67
- lib/models/emergency/emergency_phone.dart:72,143
- lib/models/emergency/emergency_service_import_utils.dart:210,215,270,275,322,327,354,358
- lib/models/system/public_holiday/public_holiday_date.dart:100,277,300
- lib/models/system/public_holiday/public_holiday_name.dart:116,119,138
- lib/models/youtube/youtube_video_item.dart:330,331,334
- lib/service/app_badge/app_badge_service.dart:160
- lib/components/weather/weather_day_view.dart:161,200,201

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Suggested items 1-6 implemented in `lib/src/guard_proof_utils.dart` (rule v9). Item 6 is stricter than proposed: a non-null assignment is credited only with no `await` and no call before the `!`, because a call can reset a field. The downstream sites were not re-scanned.
