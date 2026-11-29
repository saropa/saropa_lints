# BUG: `prefer_static_method` — flags State and `mixin ... on State` methods that use inherited or mixin-declared instance members

**Status: Fixed**

Created: 2026-11-28
Rule: `prefer_static_method`
File: `lib/src/rules/architecture/structure_rules.dart` (line ~2112, `_usesThisOrInstanceMembers` ~2238, `_ThisUsageFinder.visitSimpleIdentifier` ~2325)
Severity: False positive
Downstream project: contacts app (scan of 64 files, worktree on branch `fix/lints-export-burndown`)

---

## Summary

14 methods are reported as "does not reference any instance members" although their bodies read `context`, `widget`, `mounted`, `setStateSafe`, or fields declared in the same class or mixin. Making them static would not compile. Expected: no diagnostic.

---

## Attribution Evidence

```bash
grep -rn "'prefer_static_method'" lib/src/rules/
# lib/src/rules/architecture/structure_rules.dart:2112:    'prefer_static_method',
```

Diagnostic source: `saropa_lints scan` JSON export (`ruleName: prefer_static_method`, severity INFO).

---

## Reproducer

```dart
import 'package:flutter/widgets.dart';

class Panel extends StatefulWidget {
  const Panel({super.key, required this.label});
  final String label;
  @override
  State<Panel> createState() => _PanelState();
}

class _PanelState extends State<Panel> {
  // LINT — but should NOT lint: `widget` is inherited from State, not declared here.
  String _title() => widget.label;

  // LINT — but should NOT lint: `context` and `mounted` are inherited from State.
  Future<void> _save() async {
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    debugPrint(Theme.of(context).toString());
  }

  @override
  Widget build(BuildContext context) => Text(_title());
}

// Same with a mixin: the enclosing declaration is a MixinDeclaration.
mixin PanelHelper on State<Panel> {
  int hiddenCount = 0;

  // LINT — but should NOT lint: reads/writes a field declared on this mixin.
  void _recount(int n) {
    hiddenCount = n;
  }

  // LINT — but should NOT lint: calls the instance method above, and uses `widget`.
  String describe() {
    _recount(widget.label.length);
    return widget.label;
  }
}
```

**Frequency:** Always, when the identifier is left unresolved (scan CLI export) and the member is inherited from `State` or declared on a mixin.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic. The body uses instance state. |
| **Actual** | `[prefer_static_method] Method does not reference any instance members and could be static.` at the method name. |

### Confirmed false positives (14, contacts app, line numbers from the scan export)

Mixin `... on State<...>`:

- `lib/components/contact/detail_panels/address/address_panel_view_mixin.dart:57` `fetchAddresses` — reads `context`, `widget.contact`, writes field `hiddenFormerCount`.
- `...address_panel_view_mixin.dart:86` `_applyRowFilters` — writes field `hiddenFormerCount`.
- `...address_panel_view_mixin.dart:108` `cycleAddressLayout` — reads `mounted`, `context`, calls `setStateSafe`.
- `...address_panel_view_mixin.dart:119` `addressLayoutFlags` — reads field `includeRelationshipItems`.
- `...address_panel_view_mixin.dart:134` `buildAddressWidgets` — reads `widget.contact`, `widget.showTimezone`, calls `onRowChanged`.
- `...address_panel_view_mixin.dart:216` `buildGlanceOnly` — reads `widget.showCountryGlance`, `widget.contact`.
- `...address_panel_view_mixin.dart:227` `buildPanelChildren` — reads `widget.contact`, getter `_anyRowCarriesReadout`, passes `setStateSafe`.
- `lib/components/contact/detail_panels/events_reminders/events_reminders_calendar_sync.dart:26` `reconcileCalendarLinks` — reads/writes field `isReconciling`, reads `widget.contact`.
- `lib/views/event/event_list_screen_month_tiles.dart:106` `buildFilteredMonthTiles` — calls instance method `_monthTile`.
- `lib/views/event/event_list_screen_month_tiles.dart:205` `_monthTile` — calls instance method `_monthContactList`.
- `lib/views/event/event_list_screen_month_tiles.dart:222` `_monthContactList` — reads `context`.
- `lib/views/static_data/daily_entrance_mixins.dart:85` `snapEntranceIfMotionReduced` — reads `mainAnimationController`.

State classes:

- `lib/components/user/user_settings_section/events/user_settings_holidays_religious.dart:186` `_buildPanel` — reads `widget.filterText`, `widget.isInitiallyExpanded`.
- `lib/views/crm/crm_pipeline_deal_row.dart:80` `_loadContact` — reads `widget.contactFutureOverride`, `widget.deal`.

(Two other findings in the same scan were true positives and were fixed downstream: `getAvailableYears` and `showDayEventsDialog` in `event_list_screen_month_tiles.dart` used no instance members.)

---

## AST Context

```
MixinDeclaration (AddressPanelViewMixin)            <- not a ClassDeclaration
  └─ MethodDeclaration (cycleAddressLayout)          <- reported
      └─ BlockFunctionBody
          └─ IfStatement
              └─ PrefixExpression (!)
                  └─ SimpleIdentifier (mounted)      <- inherited from State, element unresolved in scan export

ClassDeclaration (_UserSettingsPublicHolidaysReligiousState extends State<...>)
  └─ MethodDeclaration (_buildPanel)                 <- reported
      └─ PrefixedIdentifier (widget.filterText)
          └─ SimpleIdentifier (widget)               <- inherited from State, not declared in the class body
```

---

## Root Cause

### Hypothesis A (strongest): name fallback only knows members declared in a `ClassDeclaration` body

`_usesThisOrInstanceMembers` builds `instanceMemberNames` from `node.thisOrAncestorOfType<ClassDeclaration>()` (structure_rules.dart ~2241). Two gaps:

1. For a `mixin` the ancestor is a `MixinDeclaration`, so `cls` is null and the name set is empty. Fields and methods declared on the mixin itself are never collected.
2. For a State class the set holds only members declared in that class body. `widget`, `context`, `mounted`, `setState` are inherited from `State`, so they are never in the set.

When the scan export leaves identifiers unresolved (`element == null`, see the "scan CLI" comment at ~2386), the name fallback is the only detection path, so these bodies read as stateless. The resolved path (`element is ExecutableElement && !isStatic && enclosingElement is InterfaceElement`) would catch `context`, `widget` and `mounted`. This is unverified: not reproduced with a resolved analysis.

### Hypothesis B: a call to another instance method that is itself flagged

`_monthTile` only calls `_monthContactList`, which is an instance method. With an empty name set (mixin) the call is invisible, so the whole chain is reported. Fixing Hypothesis A fixes this.

---

## Suggested Fix

- Collect member names from `MixinDeclaration` bodies as well as `ClassDeclaration` (`ClassBody` and the mixin's body).
- When the enclosing declaration extends or constrains `State` (`extends State<...>` or `mixin ... on State<...>`), add the inherited names `widget`, `context`, `mounted`, `setState`, `didUpdateWidget`, `initState`, `dispose` to the fallback set. More general: treat any unresolved bare identifier that is a member of a supertype or `on` constraint as instance state.
- Cheaper alternative: skip the rule for any method inside a class that extends `State` or a mixin with an `on State` constraint. A State method that is genuinely static is rare, and the rule's message is misleading there.

---

## Fixture Gap

The fixture for `prefer_static_method` should include:

1. Method in `extends State<W>` reading `widget.x` — expect NO lint.
2. Method in `extends State<W>` reading `context` / `mounted` / `setState` — expect NO lint.
3. Method in `mixin M on State<W>` reading a field declared on the mixin — expect NO lint.
4. Method in `mixin M on State<W>` calling another instance method of the mixin — expect NO lint.
5. Method in `mixin M on State<W>` using only its parameters — expect LINT (true positive; note that a mixin static is not inherited, so callers must qualify it).

---

## Environment

- saropa_lints version: version pinned by the contacts app `analysis_options.yaml` plugins block (scan export of 2026-11)
- Triggering project: contacts app, 64-file lint burndown

---

## Finish Report (2026-11-29)

### Root cause

The name fallback used for unresolved identifiers collected members only from the enclosing `ClassDeclaration` body, so mixin-declared members and inherited `State` members were unknown.

### Change

The fallback covers classes, mixins and enums, follows supertypes declared in the same file, adds the well-known `State` members, and adds `ref` for `ConsumerState` supertypes only. Method parameters are removed from the set; locals, local functions, loop variables, catch parameters, pattern variables and closure parameters hide a member name within their own scope (`_LocalShadows`). Rule version v4 to v5.

### Known limits

- In unresolved scans, members inherited from another file are not recognized beyond the `State` list and `ref`; this includes extension members and project base-class members.
- Any supertype whose name ends in `State` receives the `State` member list.
- The 14 downstream findings were not re-scanned in the reporting project.
- The example fixture's `expect_lint` lines were not executed against the rule.
- The `require_subscription_status_check` false positive formerly in this report was not fixed by this change; it is filed as `plans/history/2026.11/2026.11.29/require_subscription_status_check_false_positive_static_entitlement_service_read.md`.

### Tests

`dart test test/integrity test/report/progress_tracker_max_issues_test.dart test/rules/architecture/prefer_static_method_resolved_test.dart test/rules/architecture/structure_rules_test.dart test/rules/code_quality/batch_fp_fixes_2026_10_29_test.dart test/rules/review_findings_resolved_test.dart test/rules/widget/avoid_expanded_outside_flex_custom_wrapper_test.dart test/rules/widget/widget_layout_rules_test.dart test/rules/widget/widget_lifecycle_rules_test.dart test/scan/rule_quick_fix_presence_test.dart`: 3378 passed, 0 failed.

### Analyze

`dart analyze` was not run: free physical RAM was below the 4 GB floor (2.05 GB and 2.67 GB at the two checks).

## Hardening (2026-11-29)

This section supersedes the Analyze section and the note about unexecuted `expect_lint` lines.

- Resolved scan of the example fixture found two stale markers, both also mismatched under the previous rule: one sat on the class line instead of the method, and `_helper` was marked BAD although a `this..` cascade call exempts it. Both were corrected; all four `expect_lint` lines then matched.
- Resolved scan of a throwaway project against the installed Flutter SDK: only the two methods using no instance state were reported.
- Against the previous rule code, 5 tests in the inherited-and-mixin group failed.
- Added tests: shadowing by local function, C-style loop variable, collection `for`, `if-case` element, switch expression and stack-trace parameter; a non-Flutter `*State` supertype.
- Documented behavior: under a non-Flutter `*State` supertype, an unresolved scan treats a top-level `context` read as instance state and drops the INFO hint; a resolved scan still reports it. The rule was not changed.

`dart test` over the files listed under Tests above: 3384 passed, 0 failed. `dart analyze --fatal-infos`: no issues (15 GB free RAM at the check).
