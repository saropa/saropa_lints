# BUG: `avoid_listview_without_item_extent` — Fires when self-sizing tiles are built through helper methods

**Status: Fixed**

Created: 2026-11-30
Rule: `avoid_listview_without_item_extent`
File: `lib/src/rules/widget/widget_layout_flex_scroll_rules.dart` (`_buildsSelfSizingItem`, line ~729)
Severity: False positive
Rule version: v7

---

## Summary

The self-sizing-item exemption only recognizes a `*ListTile` / `Expansion*` constructor returned directly by `itemBuilder`. The same tile returned through a helper method is still flagged, although no constant extent is correct.

One direct `*ListTile` return anywhere in `itemBuilder` exempts the whole list, even when every other return is a helper call or a different widget (`_buildsSelfSizingItem` uses `returnedExpressions.any`). The diagnostic therefore fires only when no return is a direct construction.

---

## Attribution Evidence

```
python scripts/checks/check_report_attribution.py avoid_listview_without_item_extent
OK    avoid_listview_without_item_extent: defined at lib/src/rules/widget/widget_layout_flex_scroll_rules.dart:615
```

---

## Reproducer

```dart
class Example extends StatelessWidget {
  const Example({super.key, required this.rows});
  final List<String> rows;

  Widget _buildRow(String text) => ListTile(title: Text(text), subtitle: Text(text));

  @override
  Widget build(BuildContext context) {
    return ListView.builder( // LINT, but should be OK
      itemCount: rows.length,
      itemBuilder: (BuildContext context, int index) {
        return _buildRow(rows[index]);
      },
    );
  }

  // The same rows, with one return constructing the tile directly.
  Widget buildDirect(BuildContext context) {
    return ListView.builder( // OK
      itemCount: rows.length,
      itemBuilder: (BuildContext context, int index) {
        if (index == 0) {
          return ListTile(title: Text(rows[index]));
        }
        return _buildRow(rows[index]);
      },
    );
  }
}
```

**Frequency:** Always.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic: the rows are self-sizing tiles. |
| **Actual** | `[avoid_listview_without_item_extent]` on `ListView.builder`. |

---

## AST Context

```
InstanceCreationExpression (ListView.builder)   <- reported on constructorName
  └─ NamedArgument (itemBuilder)
      └─ FunctionExpression
          └─ ReturnStatement
              └─ MethodInvocation (_buildRow, no target)   <- not followed to its declaration
```

---

## Root Cause

`_expressionBuildsSelfSizing` accepts an `InstanceCreationExpression`, an un-targeted `MethodInvocation` whose first letter is uppercase, or a conditional of those. A call such as `_buildRow(...)` fails the uppercase test, and the helper body is never inspected.

---

## Suggested Fix

For an un-targeted `MethodInvocation` in a return position, resolve the method declaration in the enclosing class and apply the same self-sizing test to its returned expressions (one level is enough). A declared return type ending in `ListTile` should also count.

---

## Fixture Gap

1. `itemBuilder` returning a same-class helper that returns `ListTile` — expect NO lint.
2. `itemBuilder` returning a helper that returns a fixed-height `SizedBox` — expect LINT.

---

## Environment

- saropa_lints version: source 17.12.0; consumer constraint ^17.11.1, resolved 17.11.1
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: not used (saropa_lints is a native analyzer plugin)
- Triggering project/file: Saropa Contacts, `lib/components/contact/detail_panels/timezone/contact_timezone_picker.dart`
- Related: `plans/history/2026.06/2026.06.10/avoid_listview_without_item_extent_false_positive_variable_height_items.md` (fixed the direct-constructor case only)

---

## Finish Report (2026-11-30)

Status: fixed (rule v8).

### Root cause

The self-sizing exemption inspected only widgets constructed directly in `itemBuilder` and conditionals of them. Helper calls, tear-offs and local variables were never followed.

### Changes

- Rows are followed to same-file declarations: local functions, own and inherited members (superclass and mixin), static members of other in-file types including extension types, top-level functions, and local variable initializers. A cycle guard stops recursion.
- Parameters, locals and fields that shadow a function name are not matched to that function.
- A self-sizing static type on any returned expression exempts the list, which covers function-typed values and helpers in other files that declare such a type.
- Unresolved named constructors such as `SwitchListTile.adaptive` count as self-sizing.
- Parenthesized and switch-expression returns are inspected.
- An extent hint now returns before any row inspection.
- Pattern bindings (declaration, for-in, if-case, switch) shadow function names.
- Local closures are inspected like local functions, and locals declared in switch case bodies are found.
- Superclass statics are not treated as inherited, and an abstract member yields to an in-file implementation.
- Cycle tests cover self and mutual initializers, mutual and closure recursion, and cyclic superclasses.
- The lookup lives in `lib/src/rules/widget/listview_item_helper_lookup.dart`.

One self-sizing return still exempts the whole list, because one variable-height row rules out a constant extent.

### Not covered

Rows from getters; instance methods on another object without a self-sizing static type; closures held in fields or top-level variables; locals assigned after their declaration; `??` and other operators; members reached through mixin application classes, extension `on` types, or other files (including `part` files) whose static return type is only `Widget`. A top-level function is matched even if a supertype from another file declares the same name.

### Verification

- `dart test` on the rule's two test files, `widget_layout_rules_test.dart`, `rule_quick_fix_presence_test.dart` and the anti-pattern, type-resolution, instantiation, stub-registration and rule-lane integrity tests: 477 passed.
- Scan of the fixture, five syntactic runs and two `--resolve` runs: each reported lines 116, 228 and 250 only (the three BAD cases).
- `dart analyze` was not run (3.7 GB free RAM, below the 4 GB limit). The editor's problem list showed no diagnostics for the three changed Dart files, which does not prove they were analyzed.
- The IDE plugin and the originating consumer file were not checked.

### Early line 239 report

Two early syntactic scans also listed line 239 (a GOOD case). No later run did. The scan runs in-process and no result cache was found in the scan runner. A `--resolve` run made between those scans and the later ones already behaved as the new code does. A stale compiled snapshot was not proven or ruled out. Cause unknown.
