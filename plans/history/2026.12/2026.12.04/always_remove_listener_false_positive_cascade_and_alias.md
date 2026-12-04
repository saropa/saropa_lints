# BUG: `always_remove_listener` — removal by cascade or through an aliasing field is not matched

**Status: Fixed**

Created: 2026-12-04
Rule: `always_remove_listener`
File: `lib/src/rules/widget/widget_lifecycle_rules.dart` (line ~2564)
Severity: False positive
Rule version: always_remove_listener v3

---

## Summary

Both listeners are removed. The add and remove targets differ textually.

---

## Attribution Evidence

```bash
grep -rn "'always_remove_listener'" lib/src/rules/
# lib/src/rules/widget/widget_lifecycle_rules.dart:2564
```

---

## Reproducer

```dart
void initState() { final a = access; _held = a; a.addListener(_on); }
void dispose() { _held?.removeListener(_on); } // OK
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

Targets are compared as source text.

---

## Suggested Fix

Resolve cascade targets and local-to-field aliases.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/primitive/speed_dial/speed_dial_hold_circle.dart:108 (removed by cascade at lines 158-161)
- lib/components/primitive/timer/stop_watch_widget.dart:208 (removed at line 237 through a field)

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution (2026-12-04)

Fixed (v4). A cascade add is matched through the variable receiving the cascade; locals handed to a field are treated as aliases, collected separately for `initState` and `dispose`.

Tests: `test/rules/widget/widget_downstream_fp_batch_test.dart`.
