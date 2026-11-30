# BUG: `prefer_utc_for_storage` — Treats any `encode`/`serialize` name prefix as a serializer

**Status: Fixed**

Created: 2026-11-30
Rule: `prefer_utc_for_storage`
File: `lib/src/rules/core/async_rules.dart`
Severity: False positive
Rule version: v6 (fixed in v7) | Since: v2.0.0 | Updated: v17.13.0

---

## Summary

A member or call whose name merely starts with `encode`, `serialize`, `toJson` or `toMap` counted as a serializer, so display text was reported.

## Reproducer

```dart
String encodedLabel(DateTime d) {
  return 'Seen ${d.toIso8601String()}'; // reported; stores nothing
}
```

---

## Finish Report (2026-11-30)

**Root cause.** Both name checks were prefix matches: the declaration-name pattern `^(toJson|toMap|serialize|encode)` and the source patterns `\bencode\w*\s*\(` and its siblings.

**Fix.** Both patterns are built from one shared word list that must end at a camelCase boundary (no lowercase letter after it), with optional leading underscores. Plural `toJson`/`toJSON`/`toMap` still count. `serializeForLog` is still reported, because `serialize` is a whole word there; no log-name denylist was added.

**Added detections.** Private serializers such as `_encode`, which neither check matched, are now reported. Arrow getters and other arrow members whose name has no following parameter list are now checked by name, as block bodies already were.

**Not changed.** The storage-call patterns (`insert`, `update`, `save`, `store`, `write`, `put`, `cache`, `persist`, `.set`) are still prefix matches.

**Tests.** `test/rules/core/prefer_utc_for_storage_test.dart`, group `serializer names match whole camelCase words` (33 cases failed before the fix). The touched and related test files pass (264 tests), and the fixture scan reports exactly the `expect_lint` lines. `dart analyze` was not run: free RAM was under 4 GB.
