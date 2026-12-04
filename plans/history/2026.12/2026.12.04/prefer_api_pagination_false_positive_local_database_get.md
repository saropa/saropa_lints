# BUG: `prefer_api_pagination` — a local database query .get() is treated as an API list fetch

**Status: Fixed**

Created: 2026-12-04
Rule: `prefer_api_pagination`
File: `lib/src/rules/network/api_network_rules.dart` (line ~1757)
Severity: False positive
Rule version: prefer_api_pagination v2

---

## Summary

A local Drift query limited to supplied IDs, batched by 500, is reported.

---

## Attribution Evidence

```bash
grep -rn "'prefer_api_pagination'" lib/src/rules/
# lib/src/rules/network/api_network_rules.dart:1757
```

---

## Reproducer

```dart
Future<void> f(Db db, List<String> ids) async {
  await (db.select(db.items)..where((t) => t.id.isIn(ids))).get(); // OK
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

The API call pattern matches a Drift `Selectable.get()`.

---

## Suggested Fix

Skip receivers whose static type is a database query.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/database/drift_middleware/user_data/group_hub_member_names_io.dart:39
- lib/database/drift_middleware/user_data/group_hub_member_reach_io.dart:27

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Fixed. A body whose only `get` calls are on `package:drift` `Selectable` receivers is skipped. Unresolved receivers (syntactic scan) still report. Tests: `test/rules/caller_and_cache_false_positive_test.dart`.
