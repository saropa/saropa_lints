# BUG: `prefer_utc_for_storage` — display-only format in an expression body is reported when a storage-like name appears anywhere in the file

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-11-30
Rule: `prefer_utc_for_storage`
File: `lib/src/rules/core/async_rules.dart` (line ~2182-2212)
Severity: False positive
Rule version: v5 | Since: unknown | Updated: unknown

---

## Summary

A `toIso8601String()` call with no `Statement` ancestor (expression-bodied getter, method or top-level function, or top-level variable initializer) is reported when any storage-like name (`save(`, `update(`, ...) appears anywhere else in the file. Unrelated code elsewhere in the file should not affect the result.

---

## Attribution Evidence

```bash
grep -rn "'prefer_utc_for_storage'" lib/src/rules/ lib/src/tiers.dart
# lib/src/rules/core/async_rules.dart:2093:    'prefer_utc_for_storage',
# lib/src/tiers.dart:660:  'prefer_utc_for_storage', // WARNING - timezone consistency
```

**Emitter registration:** `lib/src/rules/core/async_rules.dart:2093`
**Rule class:** `PreferUtcForStorageRule` — registered at `lib/saropa_lints.dart:1561`; file exported at `lib/src/rules/all_rules.dart:42`
**Diagnostic `source` / `owner` as seen in Problems panel:** not observed (reproduced with the scan CLI)

---

## Reproducer

```dart
class Repo {
  void save(Object o) {}
}

class Event {
  Event(this.when);
  final DateTime when;

  String get label => when.toIso8601String(); // LINT — but should NOT lint
}

void other(Repo repo, Object x) {
  repo.save(x); // unrelated to `when`
}
```

Scanned in a temporary standalone package:

```bash
dart run saropa_lints scan <probe_dir> --tier comprehensive --resolve --files <files> --format json
```

| Variant | Reported? |
|---|---|
| Code above | Yes (line 9, column 23) |
| `Event` alone, no storage-like name in the file | No |
| Code above with `label` rewritten as a block body with `return` | No |
| `Event` with `label` plus an uncalled declaration `void save() {}` in the class | Yes |

A second file whose only storage-like call was an unrelated `m.update('a', (v) => v + 1);` inside a separate function was also reported at all three of these sites:

```dart
String describe(DateTime when) => when.toIso8601String(); // reported

class View {
  View(this.when);
  final DateTime when;

  String title() => when.toIso8601String(); // reported
}

final String startedAt = DateTime.now().toIso8601String(); // reported

void unrelated(Map<String, int> m) {
  m.update('a', (v) => v + 1);
}
```

**Frequency:** Always, for the shapes listed above.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic on a value that no storage call or serialization member receives |
| **Actual** | `[prefer_utc_for_storage] Local time stored without UTC conversion causes incorrect values when restored in different timezones. {v5}` |

---

## AST Context

```
CompilationUnit                      ← walk ends here; toSource() is the whole file
  └─ ClassDeclaration (Event)
      └─ (class body)
          └─ MethodDeclaration (get label)
              └─ ExpressionFunctionBody
                  └─ MethodInvocation (when.toIso8601String())  ← node reported
```

No node in this chain is a `Statement`.

---

## Root Cause

The loop at `async_rules.dart:2182-2212` runs `_storagePatterns` against `current.toSource()` for each ancestor and stops only at `if (current is Statement) return;` (line 2210). An expression body has no enclosing `Statement`, so the walk reaches the `CompilationUnit` and matches the patterns against the whole file. The patterns also match declarations (`void save(`), not only calls.

The comment at lines 2175-2181 describes this over-scoping as the problem the `Statement` stop was meant to prevent; the stop covers block bodies only.

---

## Suggested Fix

Also stop the walk after scanning the enclosing declaration (`MethodDeclaration`, `FunctionDeclaration`, field or top-level variable declaration), so it never reaches a class or the compilation unit. Stopping after the declaration, not at the `ExpressionFunctionBody`, keeps the member name in the scanned source, so `Map<String, dynamic> toJson() => {...}` still matches `toJson(`.

---

## Fixture Gap

`example/lib/async/prefer_utc_for_storage_fixture.dart` should include, in a file that also holds an unrelated storage call:

1. Expression-bodied getter formatting for display — expect NO lint
2. Expression-bodied method and top-level function — expect NO lint
3. Top-level variable initializer with no storage name of its own — expect NO lint
4. Expression-bodied `toJson()` with a local `DateTime` — expect LINT

---

## Changes Made

See the finish report below.

---

## Tests Added

See the finish report below.

---

## Commits

None.

---

## Environment

- saropa_lints version: 17.12.0 (working tree)
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: not used (scan CLI)
- Triggering project/file: temporary probe package, removed after the run

---

## Finish Report (2026-11-30)

**Root cause.** The storage-context walk stopped only at a `Statement`. Expression bodies, field and top-level initializers, and constructor initializer lists have none, so the storage patterns ran against class and compilation-unit source.

**Fix** (`lib/src/rules/core/async_rules.dart`, rule version v6). The walk stops after scanning the enclosing declaration. The suggested fix was confirmed by tests that failed before the change. Constructors are an exception to scanning: a constructor's source includes its body, so only the constructor's name is tested.

**Tests.** `test/rules/core/async_remaining_fp_test.dart`, group `prefer_utc_for_storage declaration boundaries`, covers each shape next to an unrelated storage call. The fixture scan reports exactly the `expect_lint` lines.

**Limitation.** A declaration whose own name matches a storage pattern (for example `void save(DateTime d) => print(d.toIso8601String());`) is still reported.
