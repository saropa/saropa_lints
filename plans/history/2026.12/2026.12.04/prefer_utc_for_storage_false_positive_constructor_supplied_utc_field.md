# BUG: `prefer_utc_for_storage` — serializing a constructor-supplied field that is always UTC is reported

**Status: Closed: declined (by design)**

Created: 2026-12-04
Rule: `prefer_utc_for_storage`
File: `lib/src/rules/core/async_rules.dart` (line ~2356)
Severity: False positive
Rule version: prefer_utc_for_storage v7

---

## Summary

Every construction path read produces UTC values.

---

## Attribution Evidence

```bash
grep -rn "'prefer_utc_for_storage'" lib/src/rules/
# lib/src/rules/core/async_rules.dart:2356
```

---

## Reproducer

```dart
class A { A(this.at); final DateTime at; String j() => at.toIso8601String(); } // OK
A make(String s) => A(DateTime.parse(s).toUtc());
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

The field analysis cannot see all construction paths.

---

## Suggested Fix

Extend construction-site proof across files.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/models/weather/capital_weather_day.dart:112,113,155
- lib/models/weather/place_weather_entry.dart:25

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Not changed. The reproducer class is public, so code in other files can pass a local `DateTime`; the report is correct to fire. The rule documents that constructor callers are never traced, and an earlier construction-site trace was removed as unsound (see `_isUpstreamUtc`). Options for the app: call `.toUtc()` at the serialization site, or `assert(field.isUtc)` in a non-const constructor. Gap: a `const` constructor such as `CapitalWeatherDay` cannot take that assert.

---

## Closing note (2026-12-04)

Declined: no one-file change can prove every construction path of a public class, so the case keeps reporting.
