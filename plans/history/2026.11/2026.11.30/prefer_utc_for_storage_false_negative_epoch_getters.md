# BUG: `prefer_utc_for_storage` — documented epoch getter detection never fires

**Status: Fixed**

Created: 2026-11-30
Rule: `prefer_utc_for_storage`
File: `lib/src/rules/core/async_rules.dart` (line ~2137)
Severity: False negative (against the documented behavior). Recommended resolution: documentation and dead-code removal, not detection.
Rule version: v5 | Since: v2.0.0 | Updated: v17.13.0

---

## Summary

The DartDoc says the rule detects `toIso8601String()`, `millisecondsSinceEpoch` and `microsecondsSinceEpoch` in storage contexts. Storing a local DateTime's `millisecondsSinceEpoch` or `microsecondsSinceEpoch` is never reported. Epoch values do not depend on the time zone, so the claim is wrong, not the silence.

---

## Attribution Evidence

```bash
grep -rn "'prefer_utc_for_storage'" lib/src/rules/
# lib/src/rules/core/async_rules.dart:2093:    'prefer_utc_for_storage',
```

**Rule class:** `PreferUtcForStorageRule`, registered in `lib/saropa_lints.dart:1561`; tier entry in `lib/src/tiers.dart:660`.

---

## Reproducer

Already in `example/lib/async/prefer_utc_for_storage_fixture.dart`, lines 58-64:

```dart
// expect_lint: prefer_utc_for_storage
await db.insert({'epoch': DateTime.now().millisecondsSinceEpoch}); // no diagnostic

// expect_lint: prefer_utc_for_storage
await db.insert({'microEpoch': DateTime.now().microsecondsSinceEpoch}); // no diagnostic
```

```bash
dart run saropa_lints scan example --resolve --tier pedantic --files lib/async/prefer_utc_for_storage_fixture.dart --format json
```

`prefer_utc_for_storage` is reported on lines 34, 38, 42, 46, 50, 53, 56, 148, 164, 196, 219, 271, 283. Nothing on line 60 or 64.

**Frequency:** Always.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Documented / fixture** | Diagnostic on lines 60 and 64 |
| **Actual** | No diagnostic |
| **Correct** | No diagnostic; remove the claim and the markers |

---

## Root Cause

Two independent reasons, either one is enough:

1. `runWithReporter` registers only `context.addMethodInvocation` (line 2147). `millisecondsSinceEpoch` and `microsecondsSinceEpoch` are getters, so they parse as `PropertyAccess` or `PrefixedIdentifier` and are never visited.
2. `_dateTimeStorageMethodPatterns` (lines 2137-2140) is `\bmilliseconds\b` and `\bmicroseconds\b`. There is no word boundary between `milliseconds` and `SinceEpoch`, so neither pattern matches the getter names. They match only a method named exactly `milliseconds` / `microseconds` on a DateTime receiver. `DateTime` declares no such member, so the list is dead code unless a user extension adds one.

The v2.0.0 version (commit `7de956dbd`) also visited method invocations only, so the getters have not been detected by this visitor design.

---

## Is detection warranted?

No. An epoch value counts from `1970-01-01T00:00:00Z`, whatever the DateTime's `isUtc` flag is. Verified with Dart 3.14.0 on a machine at UTC-5:

```dart
final l = DateTime(2024, 1, 15, 14, 30);
final u = l.toUtc();
l.millisecondsSinceEpoch; // 1705347000000
u.millisecondsSinceEpoch; // 1705347000000
l.microsecondsSinceEpoch; // 1705347000000000
u.microsecondsSinceEpoch; // 1705347000000000
DateTime.fromMillisecondsSinceEpoch(l.millisecondsSinceEpoch).isAtSameMomentAs(l); // true
l.toIso8601String(); // 2024-01-15T14:30:00.000   (no offset: the real hazard)
u.toIso8601String(); // 2024-01-15T19:30:00.000Z
```

Reporting the getters would be a false positive every time: adding `.toUtc()` does not change the stored number.

Reading the value back with `DateTime.fromMillisecondsSinceEpoch(ms)` yields a local DateTime for the same instant. The stored data is still correct.

---

## Suggested Fix

Remove the claim; do not add getter detection.

1. DartDoc (lines 2012-2014): say the rule detects `toIso8601String()` only, and that epoch getters are not reported because they are time-zone independent.
2. Delete `_dateTimeStorageMethodPatterns` and reduce the guard at lines 2149-2152 to `methodName != 'toIso8601String'`.
3. Fixture: drop the two `expect_lint` markers at lines 59 and 63, and move both statements to the GOOD section. Line 83 (`.toUtc().millisecondsSinceEpoch`, labelled "Epoch with UTC") implies `.toUtc()` is needed; reword or remove it.

---

## Fixture Gap

`example/lib/async/prefer_utc_for_storage_fixture.dart` should include:

1. Local `millisecondsSinceEpoch` stored in a database call: expect NO lint.
2. Local `microsecondsSinceEpoch` stored in a database call: expect NO lint.

The stale markers survived because nothing compared them with scan output. Lines 119 and 133 also carry markers with no diagnostic in the run above; that has a different cause and is outside this report.

---

## Changes Made

- `lib/src/rules/core/async_rules.dart`: the DartDoc claim for the epoch getters is replaced by a statement that they are not reported; `_dateTimeStorageMethodPatterns` is deleted and the visitor checks `toIso8601String` only. Rule version v6.
- `example/lib/async/prefer_utc_for_storage_fixture.dart`: both epoch markers removed, the statements moved to the GOOD section, and the "Epoch with UTC" statement removed.
- `test/rules/core/prefer_utc_for_storage_test.dart`: group `epoch getters are time-zone independent`.

---

## Environment

- saropa_lints version: 17.12.0 (working tree, 17.13.0 unreleased)
- Dart SDK version: 3.14.0 (windows_x64)
- Triggering project/file: `example/lib/async/prefer_utc_for_storage_fixture.dart`

---

## Finish Report (2026-11-30)

**Root cause.** The documented epoch getter detection never existed: the visitor saw method invocations only, and the two patterns meant for the getters could not match their names. Epoch values do not depend on the time zone, so the documentation was wrong and the silence correct.

**Fix.** The claim and the dead patterns are removed; no getter detection is added.

**Verification.** `dart test` on `prefer_utc_for_storage_test.dart` passed, and a resolved scan of the fixture reports exactly the `expect_lint` lines.
