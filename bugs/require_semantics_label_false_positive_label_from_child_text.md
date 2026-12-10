# BUG: `require_semantics_label` — false positive when the child Text names the button

**Status: Open**

Created: 2026-12-10
Rule: `require_semantics_label`
File: `lib/src/rules/ui/accessibility_rules.dart` (line ~1101)
Severity: False positive
Rule version: v5

---

## Summary

The rule reports `Semantics(button: true, child: ...)` with no `label:` even when the child holds visible text. That text names the node, so adding `label:` makes a screen reader say it twice.

---

## Attribution Evidence

```text
$ python scripts/checks/check_report_attribution.py require_semantics_label
OK    require_semantics_label: defined at lib/src/rules/ui/accessibility_rules.dart:1081
```

---

## Duplicate Search

`grep -rn require_semantics_label bugs plans` finds only quick-fix checklist rows (`plans/PLAN_quick_fix_all.md` and two history copies). No bug report.

---

## Reproducer

```dart
import 'package:flutter/material.dart';

/// The visible Text names the button: Semantics merges it into the tappable node.
Widget buildLine(VoidCallback onTap) {
  return Semantics(
    button: true,
    child: InkWell(onTap: onTap, child: const Text('Best way to reach: No preference')),
  ); // OK: should not lint
}
```

**Frequency:** Always

### Verified Run

```text
$ dart run saropa_lints scan d:/tmp/lint_repro --tier pedantic --resolve --files lib/repro.dart --format json
"line": 5, "column": 10, "ruleName": "require_semantics_label", "severity": "WARNING"

$ dart run saropa_lints scan d:/src/contacts --tier pedantic --resolve --files lib/components/reminder/check_in/check_in_best_way_to_reach.dart --format json
"line": 74, "column": 10, "ruleName": "require_semantics_label", "severity": "WARNING"
```

**Triggering site:** contacts `lib/components/reminder/check_in/check_in_best_way_to_reach.dart:74`

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic: the descendant text is the label |
| **Actual** | `[require_semantics_label] ... is missing a label` |

---

## AST Context

```
FunctionDeclaration (buildLine)
  └─ ReturnStatement
      └─ InstanceCreationExpression (Semantics)  ← reported on its constructor name
          ├─ NamedArgument button: true
          └─ NamedArgument child: InkWell
              └─ NamedArgument child: Text('...')
```

---

## Root Cause

**Verified:** the check (lines 1101-1127) reads only the `Semantics` argument list. It reports when an interactive flag is `true` and no `label:` argument exists. It never looks at `child`.

**Unverified:** that the child text merges into the button node at runtime. A widget test for it is in contacts `test/lib/components/reminder/check_in/check_in_dialog_test.dart` and has not been run.

---

## Suggested Fix

Stay silent when the `child` subtree visibly contains a `Text` with a non-empty argument and `excludeSemantics: true` is not set. Text built by a custom widget is not decidable from this file.

---

## Fixture Gap

1. `Semantics(button: true, child: InkWell(child: Text('Save')))` — expect NO lint
2. `Semantics(button: true, excludeSemantics: true, child: Text('Save'))` — expect LINT
3. `Semantics(button: true, child: Icon(Icons.add))` — expect LINT

---

## Environment

- saropa_lints version: 17.15.1
- Dart SDK version: 3.14.0
- Triggering project/file: contacts, `lib/components/reminder/check_in/check_in_best_way_to_reach.dart`
