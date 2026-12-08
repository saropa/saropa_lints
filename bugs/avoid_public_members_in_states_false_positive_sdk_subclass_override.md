# BUG: `avoid_public_members_in_states` — fires on `@override handleTap()` of Flutter's `PopupMenuItemState`

**Status: Open**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-07
Rule: `avoid_public_members_in_states`
File: `lib/src/rules/widget/widget_lifecycle_rules.dart` (line ~5510, `_checkMethod`; ~5586, `_overridesUserStateBase`)
Severity: False positive
Rule version: v2 | Since: unknown | Updated: 17.15.1

---

## Summary

The rule reports `handleTap` on State classes that extend Flutter's `PopupMenuItemState<T, W>` and override its `@protected void handleTap()`. The name and visibility are dictated by the Flutter SDK, so the member cannot be made private. The rule's own `@override` exemption (SDK-declared supertype member) should skip it, but in 17.15.1 it does not.

---

## Attribution Evidence

```bash
$ python D:\src\saropa_lints\scripts\checks\check_report_attribution.py avoid_public_members_in_states
OK    avoid_public_members_in_states: defined at lib/src/rules/widget/widget_lifecycle_rules.dart:5349
```

**Emitter registration:** `lib/src/rules/widget/widget_lifecycle_rules.dart:5349`
**Rule class:** `AvoidPublicMembersInStatesRule` (`widget_lifecycle_rules.dart:5322`)
**Diagnostic `source` / `owner` as seen in Problems panel:** `saropa_lints`

---

## Duplicate Search

```bash
$ grep -rl "avoid_public_members_in_states" bugs plans
plans/history/2026.09/2026.09.05/proposal_avoid_public_members_in_states.md
plans/history/2026.09/2026.09.05/proposal_infra_diagnostic_triage_report.md
plans/history/2026.09/2026.09.08/avoid_public_members_in_states_false_positive_mixin_interface_override.md
plans/history/2026.11/2026.11.21/avoid_public_members_in_states_false_positive.md
plans/history/2026.11/2026.11.21/false_positive_batch_fixes.md
plans/history/2026.11/2026.11.29/avoid_public_members_in_states_false_positive_override_fields.md
plans/PLAN_quick_fix_all.md
plans/tier_1_quick_wins/duplicate_manifest.json
```

No open report. None of the closed reports mention `handleTap` or `PopupMenuItemState` (`grep -l "handleTap\|PopupMenuItemState"` on them: 0 matches). The closed fixes added the `@override` origin test this case should pass; this report is the case where that test still lets the diagnostic through.

---

## Reproducer

Matches the real sites: private State class, extends the Flutter SDK `PopupMenuItemState`, public `@override` method, no other annotation.

```dart
import 'package:flutter/material.dart';

class MyMenuItem extends PopupMenuItem<void> {
  const MyMenuItem({super.key}) : super(child: const Text('x'));

  @override
  PopupMenuItemState<void, MyMenuItem> createState() => _MyMenuItemState();
}

class _MyMenuItemState extends PopupMenuItemState<void, MyMenuItem> {
  @override
  void handleTap() {} // LINT today — should NOT lint (SDK-declared, @protected in PopupMenuItemState)
}
```

**Frequency:** Always, at all four downstream sites below.

### Verified Run (required)

Not run. The scanner run was blocked: the machine had 1.56 GB free RAM, under the 2 GB floor for any Dart job. Commands to run:

```text
dart run saropa_lints scan d:/tmp/lint_repro --tier pedantic --resolve --files lib/repro.dart --format json
dart run saropa_lints scan d:/src/contacts --tier pedantic --resolve --files lib/components/primitive/menu/common_popup_menu_item.dart --format json
```

Evidence in hand: the VS Code Problems panel (native plugin, saropa_lints 17.15.1 from pub.dev, `pubspec.lock` sha256 `005b9a17...`) reports at `common_popup_menu_item.dart` line 103, cols 8-17:

```text
[avoid_public_members_in_states] Public (non-underscore) member declared directly on a State<T> subclass. ... {v2}
source: saropa_lints, severity: Warning
```

**Triggering site(s):**
- contacts `lib/components/primitive/menu/common_popup_menu_item.dart:103` (`_CommonPopupMenuItemState extends PopupMenuItemState<dynamic, CommonPopupMenuItem>`)
- contacts `lib/components/primitive/menu/common_popup_menu_item_async.dart:102` (`extends PopupMenuItemState<dynamic, ...>`)
- contacts `lib/components/user/user_settings/menus/menu_toggle_facebook_integration.dart:104` (`extends PopupMenuItemState<void, ...> with SafeSetStateMixin<...>`)
- contacts `lib/components/user/user_settings/menus/menu_toggle_user_preference.dart:230` (`extends PopupMenuItemState<void, ...> with SafeSetStateMixin<...>`)

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic: `handleTap` is declared `@protected` on Flutter's `PopupMenuItemState` (`packages/flutter/lib/src/material/popup_menu.dart:398-399`); the override must keep that public name. |
| **Actual** | `[avoid_public_members_in_states]` reported on the `handleTap` name token. |

---

## AST Context

```
ClassDeclaration (_CommonPopupMenuItemState)  extends PopupMenuItemState<dynamic, CommonPopupMenuItem>
  └─ MethodDeclaration (handleTap)  metadata: @override
      └─ name token "handleTap"  ← reported here (reporter.atToken(node.name), _checkMethod)
```

---

## Root Cause

**Verified (source reading):** the SDK test is a hard-coded URI prefix list that does not include the decoupled Material package. All four contacts sites import `package:material_ui/material_ui.dart`, not `package:flutter/material.dart`. There, `PopupMenuItemState` is declared at `material_ui-1.12.0/lib/src/popup_menu.dart:392` and `handleTap` at `:409` (`@protected`). Its library URI is `package:material_ui/src/popup_menu.dart`.

Path through the rule (`lib/src/rules/widget/widget_lifecycle_rules.dart`, identical at tag `v17.15.1` and HEAD; `git diff v17.15.1 HEAD` on the file is empty):
1. `:5433` `_extendsStateTransitively` admits the class: the superclass chain reaches `State` (`:5560`).
2. `:5542` the method has `@override`, so `_overridesUserStateBase` runs.
3. `:5594-5595` walking `allSupertypes`, `PopupMenuItemState.getMethod('handleTap')` returns the `material_ui` declaration.
4. `:5600-5601` the owner is a plain class, not a mixin, so no exemption.
5. `:5604-5605` `uri` is `package:material_ui/...`; it matches neither `dart:` nor `package:flutter/`.
6. `:5608` `userClassDeclares = true`; no other supertype declares `handleTap`, so `:5611` returns true and `:5549` reports.

The rule treats the Flutter-owned `material_ui` package as an app-defined State base class. The same gap applies to `package:cupertino_ui/` and any other Flutter-team package split out of `package:flutter/`. No `material_ui` or `cupertino_ui` handling exists anywhere in `lib/` (grep: 0 matches outside a comment in `package_api/usage/usage_resolution.dart:18`).

**Not stale:** no fix exists after 17.15.1. contacts resolves 17.15.1 (`pubspec.yaml` `saropa_lints: ^17.15.1`, `pubspec.lock` 17.15.1 from pub.dev; the `plugins:` pin in `analysis_options.yaml` is `version: "17.15.1"`, currently commented out by the VS Code extension toggle). Commits after `v17.15.1` are docs only.

**Unverified:** not confirmed with a debug print or a scanner run (RAM floor). Earlier candidates (a `file:///` URI for the Flutter SDK, a member-view `enclosingElement`, the `@override` name check) are not needed to explain the report.

---

## Suggested Fix

At `widget_lifecycle_rules.dart:5605`, treat any owner outside the current package as a contract the author cannot change. Compare the owner's library to the analyzed class's own package: an override of a member declared in a different package (`dart:`, `package:flutter/`, `package:material_ui/`, `package:cupertino_ui/`, any third-party package) returns false. Only a member declared in the same package as the State class (the app-defined `BaseState<T>` case) sets `userClassDeclares`.

If the narrower option is preferred, add `package:material_ui/` and `package:cupertino_ui/` to the prefix list, and put the list in one shared constant so other rules with the same `package:flutter/` test pick it up. The package-boundary test is the recommended fix: it also covers third-party State base classes, whose member names the author cannot rename either.

Decidable: yes. The rule needs only the resolved supertype chain of the class, which it already has.

---

## Fixture Gap

The fixture for this rule should include:

The existing fixture (`example/lib/widget_lifecycle/avoid_public_members_in_states_fixture.dart:106`) imports only `package:saropa_lints_example/flutter_mocks.dart`. No case has a State supertype from a Flutter-owned package outside `package:flutter/`, which is the gap.

1. **`@override handleTap()` on a `PopupMenuItemState<T, W>` subclass imported from `package:material_ui/material_ui.dart`** — expect NO lint. This is the failing case.
2. **Same, imported from `package:flutter/material.dart`** — expect NO lint (regression guard).
3. **Case 1 with a `with SomeMixin<W>` clause added** — expect NO lint.
4. **`@override` of a member declared on a State base class from a third-party package** — expect NO lint under the package-boundary fix.
5. **`@override` of a member first declared on an app-defined `BaseState<T> extends State<T>` in the same package** — expect LINT (keeps the existing guarded case).

---

## Changes Made

<!-- Fill in when a fix is written. -->

---

## Tests Added

<!-- List new or updated fixture/test files and what they verify. -->

---

## Commits

<!-- Add commit hashes as fixes land. -->

---

## Environment

- saropa_lints version: 17.15.1 (pub.dev, native analyzer plugin)
- Dart SDK version: 3.14.0 (stable), windows_x64
- Triggering project/file: contacts app, the four sites listed above
