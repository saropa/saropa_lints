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

**Verified:** none. The rule source (pub cache 17.15.1, identical to the repo at lines 5533-5547 and 5586-5612) was read. Reading it, `_overridesUserStateBase` should return false: walking `allSupertypes`, `PopupMenuItemState.getMethod('handleTap')` resolves to an owner in `package:flutter/...`, which hits the `uri.startsWith('package:flutter/')` early return. Yet the diagnostic is produced, so one of the steps does not behave as read.

**Unverified:** candidate mechanisms, each confirmable with a debug print in `_overridesUserStateBase` on the reproducer:
1. The owning library URI is not `package:flutter/...` in the plugin's analysis context (for example a `file:///` URI for the SDK checkout at `D:/tools/flutter`), so the SDK test fails and `userClassDeclares` is set.
2. A supertype earlier in `allSupertypes` reports a `handleTap` member whose owner is not treated as SDK (for example a substituted/member-view element whose `enclosingElement` is not the declaring class).
3. `_hasAnnotation(node.metadata, 'override')` does not match in this context.

---

## Suggested Fix

Make the SDK-origin test robust: decide by the overridden member's declaring element rather than by URI prefix alone. For example, use the inheritance manager's overridden-member lookup (`InterfaceElement.getInheritedMember` / `lookUpInheritedMethod`) and treat the member as SDK-owned when its library `isInSdk` or its source path lies inside the Flutter SDK package (`package:flutter/` OR a resolved file path under the `flutter` package root). Also short-circuit: if any supertype that declares the member is SDK-owned, return false before marking `userClassDeclares`.

Decidable: yes. The rule needs only the resolved supertype chain of the class, which it already has.

---

## Fixture Gap

The fixture for this rule should include:

1. **`@override handleTap()` on a `PopupMenuItemState<T, W>` subclass** — expect NO lint.
2. **Same, with a `with SomeMixin<W>` clause added** — expect NO lint.
3. **`@override` of a member first declared on an app-defined `BaseState<T> extends State<T>`** — expect LINT (keeps the existing guarded case).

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
