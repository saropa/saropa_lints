# BUG: `prefer_clip_behavior` — fires where the default `clipBehavior` has no effect (childless `Container`, non-overflowing `Stack`)

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-11-30
Rule: `prefer_clip_behavior`
File: `lib/src/rules/widget/widget_layout_constraints_rules.dart` (line ~3393)
Severity: False positive
Rule version: v4 | Since: v1.4.2 | Updated: v4.13.0

---

## Summary

The rule reports every `Stack` / `Container` / `Clip*` creation that lacks a `clipBehavior` argument, without looking at the widget's default or children. The only way to silence it on the two shapes below is to restate a value that changes nothing. Neither shape should be reported.

---

## Attribution Evidence

```
$ python scripts/checks/check_report_attribution.py prefer_clip_behavior
OK    prefer_clip_behavior: defined at lib/src/rules/widget/widget_layout_constraints_rules.dart:3373
```

**Emitter registration:** `lib/src/rules/widget/widget_layout_constraints_rules.dart:3373`
**Rule class:** `PreferClipBehaviorRule` — registered in `lib/saropa_lints.dart:1156`

---

## Reproducer

```dart
// Case 1: childless Container. The default is already Clip.none, so nothing is
// clipped, and there is no child that could be.
final Widget swatch = Container( // LINT — but should NOT lint
  width: 10,
  height: 10,
  decoration: const BoxDecoration(color: Color(0xFF000000)),
);

// Case 2: Stack whose children cannot overflow. Align sizes within the Stack's
// constraints, so the default Clip.hardEdge never pushes a clip layer.
final Widget axis = Stack( // LINT — but should NOT lint
  children: <Widget>[
    const Opacity(opacity: 0, child: Text('0')),
    const Align(alignment: Alignment.centerLeft, child: Text('Now')),
  ],
);
```

**Frequency:** Always

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | `[prefer_clip_behavior] Widget does not specify clipBehavior explicitly. Default clipping wastes rendering performance when no overflow occurs, ...` on both constructor names |

---

## AST Context

```
MethodDeclaration (build)
  └─ ... CollectionElement
      └─ InstanceCreationExpression (Container / Stack)
          └─ ConstructorName  ← node reported here
```

---

## Root Cause

`runWithReporter` (lines 3393-3408) checks the type name against `_clippableWidgets`, scans for a `NamedArgument` called `clipBehavior`, and reports when there is none. No other condition exists.

The message's premise does not hold for these shapes (Flutter framework source):

- `Container`: the constructor default is `Clip.none` (`widgets/container.dart`, `this.clipBehavior = Clip.none`). There is no default clipping to waste. A clip is added only when `clipBehavior != Clip.none`.
- `Stack`: `RenderStack.paint` clips only when `clipBehavior != Clip.none && _hasVisualOverflow` (`rendering/stack.dart`). With no overflow the default costs nothing.

Note for triage: the existing fixture expects a lint on a bare `Stack(children: [OverflowingWidget()])`. That case differs from case 2 because its child can overflow.

---

## Suggested Fix

1. `Container`: do not report when `clipBehavior` is omitted. The default is already `Clip.none`. At minimum, skip a `Container` with no `child`.
2. `Stack`: do not report when no child can overflow (no `Positioned` / `PositionedDirectional` / `Transform` child). If the rule is meant as a pure "state it explicitly" style rule, remove the performance claim from the message and move it to the stylistic set.

---

## Fixture Gap

`example/lib/widget_layout/prefer_clip_behavior_fixture.dart` should include:

1. **Childless `Container` with a decoration** — expect NO lint
2. **`Stack` with only `Align` children** — expect NO lint
3. **`Stack` with a negatively offset `Positioned` child** — expect LINT

---

## Environment

- saropa_lints version: repository 17.12.0; triggering project resolves 17.11.1
- Dart SDK version: 3.14.0
- custom_lint version: not used (native analyzer plugin)
- Triggering project/file: contacts, `lib/components/country/timezone/world_band_axis.dart` (`WorldBandAxis` Stack, `WorldBandLegend` swatch)

---

## Finish Report (2026-11-30)

### Defect

`prefer_clip_behavior` reported every `Stack`, `Container`, `ClipRect`, `ClipRRect` and `ClipOval` creation that omitted `clipBehavior`. The report was confirmed, and the defect was wider than the two shapes it described.

### Root cause

The detection checked only the type name and the absence of the named argument. It ignored each widget's default and children. Checked against Flutter 3.50.1:

- `Container` defaults to `Clip.none`, so omitting the argument clips nothing. The old correction message offered `Clip.hardEdge`, which trips an assert on a `Container` without a `decoration`.
- `RenderStack` records visual overflow only while laying out positioned children, and clips only when that flag is set.
- `ClipRect`, `ClipRRect` and `ClipOval` exist to clip, so the message about wasted clipping did not apply to them.

### What changed

- Only `Stack` is reported, and only when `clipBehavior` is absent and the `children` expression directly includes a positioned widget that can reach outside: `Positioned`, `PositionedDirectional`, `AnimatedPositioned`, `AnimatedPositionedDirectional`, `PositionedTransition` or `RelativePositionedTransition`.
- The walk follows list literals, collection `if` and `for`, spread literals, null-aware elements, parentheses, ternaries, switch expressions and `??`.
- A positioned child whose insets on all four sides are non-negative constants is not reported, including a plain `Positioned.fill()`. Parentheses are unwrapped and constant values evaluated, so named constants count.
- The message, correction message and DartDoc were rewritten, and the rule version moved from v4 to v5.
- The fixture was rewritten, `test/rules/widget/prefer_clip_behavior_behavior_test.dart` was added, and a CHANGELOG bullet was added under the unreleased section.

No quick fix exists for the rule, and no sibling rule sharing the logic was found. The tier is unchanged. ROADMAP, README and CODEBASE_INDEX do not describe the old behavior, so none was updated.

### Suggestions in the report that were not adopted

- Skipping only a childless `Container`: no `Container` is reported, because the default is `Clip.none` with or without a child.
- Treating a `Transform` child as able to overflow: a non-positioned child never sets the `RenderStack` overflow flag, so a `Transform` alone cannot cause a clip.
- Moving the rule to the stylistic set: not needed, because the rule now reports only where the default can have a visible effect. The performance claim was removed from the message.

### Accepted misses

- Positioned widgets built inside custom widgets, held in list variables, or generated by `map(...).toList()` or `List.generate` are not checked. The old fixture case `Stack(children: [OverflowingWidget()])` is therefore no longer reported.
- A `left` or `top` inset larger than the stack still places a child outside, even with all four insets non-negative. `positionedChildConstraints` clamps the size to zero but keeps the offset, and the stack size is not known statically.

### Tests run

- `dart test test/rules/widget/prefer_clip_behavior_behavior_test.dart test/rules/widget/widget_layout_rules_test.dart test/integrity/anti_pattern_detection_test.dart`: 198 passed, 0 failed. The first two files are the only matches in `test/` for the rule name, class name, message text and fixture name.
- Scan CLI with `--resolve` on the fixture: 2 `prefer_clip_behavior` diagnostics, on the two marked lines. An earlier scan of the same fixture also logged a failure of the unrelated rule `require_platform_check` while parsing it.
- `dart analyze --fatal-infos` on the rule file and behavior test: no issues. `dart format` was applied to the changed Dart files.

### Unverified

- The triggering project was not scanned.
- The registration integrity test was not run; no registration or tier changed.
- `extension/media/rules_catalog.json` still holds the v4 message until the publish script regenerates it.
