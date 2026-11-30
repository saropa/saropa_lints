# BUG: `prefer_utc_for_storage` — Misses local DateTime returned from block-bodied `toJson`/`toMap`

**Status: Fixed**

Created: 2026-11-30
Rule: `prefer_utc_for_storage`
File: `lib/src/rules/core/async_rules.dart` (ancestor walk ~line 2182; early return ~line 2210)
Severity: False negative
Rule version: v5 | Since: v2.0.0 | Updated: v17.13.0

---

## Summary

A local `DateTime` serialized inside `return {...}` in a block-bodied `toJson`/`toMap` method is not reported. It should be: the same serialization in an arrow-bodied `toJson` is reported.

---

## Attribution Evidence

**Rule code:** `lib/src/rules/core/async_rules.dart:2093` (`'prefer_utc_for_storage'`)
**Rule class:** `PreferUtcForStorageRule` (line 2065), registered in `lib/saropa_lints.dart:1561`; tier entry in `lib/src/tiers.dart:660`

---

## Reproducer

From `example/lib/async/prefer_utc_for_storage_fixture.dart`:

```dart
class UserModel {
  final String name;
  final DateTime createdAt;

  UserModel(this.name, this.createdAt);

  Map<String, dynamic> toJsonBad() {
    return {
      'name': name,
      // expect_lint: prefer_utc_for_storage
      'createdAt': createdAt.toIso8601String(), // line 119: missing lint
    };
  }

  Map<String, dynamic> toMapBad() {
    return {
      'name': name,
      // expect_lint: prefer_utc_for_storage
      'createdAt': createdAt.toIso8601String(), // line 133: missing lint
    };
  }
}
```

Command (run from the repo root):

```bash
dart run saropa_lints scan example --resolve --tier pedantic --files lib/async/prefer_utc_for_storage_fixture.dart --format json
```

`prefer_utc_for_storage` is reported at lines 34, 38, 42, 46, 50, 53, 56, 148, 164, 196, 219, 271, 283. It is not reported at line 119 or line 133, although both have `expect_lint` markers (lines 118 and 132).

Control: line 196 (arrow-bodied `toJson() => <String, dynamic>{...}`) is reported.

**Frequency:** Always, for this shape.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | Diagnostic at lines 119 and 133 |
| **Actual** | No `prefer_utc_for_storage` diagnostic at either line |

---

## AST Context

```
ClassDeclaration (UserModel)
  └─ MethodDeclaration (toJsonBad)          <- carries the storage name, never examined
      └─ BlockFunctionBody
          └─ Block
              └─ ReturnStatement            <- walk stops here
                  └─ SetOrMapLiteral
                      └─ MapLiteralEntry
                          └─ MethodInvocation (createdAt.toIso8601String)
```

---

## Root Cause

The storage-context walk tests each ancestor's `toSource()` against `_storagePatterns` and stops at the first `Statement`:

```dart
if (current is Statement) return;
```

For this shape the first `Statement` is the `ReturnStatement`. Its source (`return {'name': name, 'createdAt': createdAt.toIso8601String()};`) contains no storage pattern. The only match, `\btoJson\w*\s*\(` / `\btoMap\w*\s*\(`, is on the enclosing `MethodDeclaration`, which the walk never reaches.

An arrow body has no `Statement` between the invocation and the `MethodDeclaration`, so the declaration's source is scanned and the rule fires.

The statement bound is intentional (see the comment above the loop): scanning whole method or class sources marked unrelated serializations as storage.

---

## Suggested Fix

Keep the statement bound. When the bounding statement is a `ReturnStatement`, also test the name of the enclosing method or function declaration against the serialization names (`toJson*`, `toMap*`, and `serialize*` / `encode*` if wanted). Match the declaration's name only, not its `toSource()`, so unrelated calls elsewhere in the body do not count. A `return` inside a closure should resolve to the closure, not to the outer method.

Related observation from reading the code (not reproduced): with an arrow body there is no `Statement` stop below the declaration, so the walk can continue into class and compilation-unit sources. The same change can bound the walk at the nearest declaration.

---

## Fixture Gap

The cases exist (`toJsonBad`, `toMapBad`) and their `expect_lint` markers do not fire. A test that asserts the reported line numbers would catch this. Cases to add:

1. Block-bodied `toJson` that builds the map in a `return` — expect LINT
2. Block-bodied `toJson` with a non-returned display string, e.g. `final label = at.toIso8601String();` — expect NO lint
3. `return` inside a closure nested in `toJson` whose result is not stored — expect NO lint

---

## Changes Made

See the finish report below.

---

## Tests Added

See the finish report below.

---

## Environment

- saropa_lints version: 17.12.0 (working tree)
- Dart SDK version: 3.14.0 (stable), windows_x64
- Triggering project/file: `example/lib/async/prefer_utc_for_storage_fixture.dart`

---

## Finish Report (2026-11-30)

**Root cause.** The storage-context walk stopped at the first `Statement`. For a block-bodied serializer that was the `ReturnStatement`, so the `toJson`/`toMap` name on the enclosing declaration was never examined.

**Fix** (`lib/src/rules/core/async_rules.dart`, rule version v6). When the walk stops at a `return`, the name of the enclosing method, function or constructor is tested against `toJson`/`toMap`/`serialize`/`encode`; the member's source is not scanned. A `return` inside a closure counts only when the closure sits inside an expression that the member itself returns.

**Tests.** `test/rules/core/async_remaining_fp_test.dart`, group `prefer_utc_for_storage declaration boundaries`, and `test/rules/core/prefer_utc_for_storage_test.dart`, group `block-bodied serialization members`. The fixture scan reports exactly the `expect_lint` lines.

**Limitation.** A map or closure result stored in a local variable and returned afterwards is not detected.
