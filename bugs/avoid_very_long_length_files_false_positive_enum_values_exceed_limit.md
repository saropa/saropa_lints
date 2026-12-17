# BUG: `avoid_very_long_length_files` fires on a file whose enum value declarations alone exceed the limit

**Status: Open**
Created: 2026-12-10
Rule: `avoid_very_long_length_files`
File: `lib/src/rules/architecture/structure_rules.dart` (line 998)
Severity: False positive
Rule version: v4

---

## Summary

The rule reports a file whose single enum declaration has more than 1000 code lines of values. Dart requires all values inside one declaration, so no part file, extension or helper split can bring the file under the limit.

---

## Attribution Evidence

```
OK    avoid_very_long_length_files: defined at lib/src/rules/architecture/structure_rules.dart:998
```

---

## Duplicate Search

No report for this rule in `bugs/`.

---

## Reproducer

```dart
// LINT today, expected OK: the values alone pass 1000 code lines.
enum Preference { // LINT
  value0001(isAnalytics: true),
  value0002(isAnalytics: false),
  // ... 1000 more values, one or more lines each
  ;

  const Preference({required this.isAnalytics});

  final bool isAnalytics;
}
```

### Verified Run

Not run as a standalone reproducer. Observed in the editor diagnostics export of a consumer project on two files:

- An enum with 409 values, 1239 code lines in the value block.
- An enum with 759 values, 2694 code lines in the value block.

---

## Expected vs Actual

- Expected: no diagnostic when the enum value list by itself exceeds the limit, or the lines of enum constant declarations are excluded from the count.
- Actual: the file is reported. The only way out other than an ignore is to move every per-value constructor argument into separate switch getters, which scatters one value's data across many files.

---

## AST Context

`CompilationUnit` > `EnumDeclaration` > `EnumConstantDeclaration` (hundreds). The rule reports at `unit.beginToken`.

---

## Root Cause

`_checkFileLength` calls `_countCodeLines(unit)`, which counts every non-comment token line. Enum constant declarations are not treated differently from splittable code.

---

## Suggested Fix

In `_checkFileLength`, subtract the code lines spanned by `EnumConstantDeclaration` nodes before comparing with `maxLines`, or skip the report when those lines alone exceed `maxLines`.

---

## Fixture Gap

No fixture with an enum whose constants alone exceed the threshold.

---

## Environment

- saropa_lints 17.15.1
- Windows 11, VS Code analyzer plugin
