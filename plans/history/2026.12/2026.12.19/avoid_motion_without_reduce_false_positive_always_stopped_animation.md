# BUG: `avoid_motion_without_reduce` — fires on a transition driven by a constant `AlwaysStoppedAnimation`

**Status: Fixed**

Created: 2026-12-07

## Summary

`FadeTransition(opacity: AlwaysStoppedAnimation<double>(x), ...)` paints a fixed opacity. Nothing moves, so there is no motion for Reduce Motion to cut. The rule reports it anyway because it only looks at the widget type, a `duration:` argument, early exits and reduce-motion identifiers in the enclosing declaration. It never inspects the driving animation. The same applies to `kAlwaysCompleteAnimation`, `kAlwaysDismissedAnimation` and `const AlwaysStoppedAnimation(...)` passed to `opacity:`, `position:`, `scale:` or `turns:`.

## Attribution Evidence

```
$ python scripts/checks/check_report_attribution.py avoid_motion_without_reduce
OK    avoid_motion_without_reduce: defined at lib/src/rules/ui/accessibility_rules.dart:3874
```

## Reproducer

```dart
import 'package:flutter/widgets.dart';

class Layer extends StatelessWidget {
  const Layer({required this.opacity, required this.child, super.key});
  final double opacity;
  final Widget child;

  @override
  Widget build(BuildContext context) => _faded(opacity, child);

  static Widget _faded(double opacity, Widget child) =>
      FadeTransition(opacity: AlwaysStoppedAnimation<double>(opacity), child: child); // LINT (false positive)

  static Widget _shown(Widget child) =>
      FadeTransition(opacity: kAlwaysCompleteAnimation, child: child); // LINT (false positive), should be OK
}
```

Real triggering site (downstream app, editor diagnostics from the native analyzer plugin, rule v4):

```
people_graph_morph_layer.dart line 92 col 7-21
[avoid_motion_without_reduce] Animation should respect disableAnimations preference. ... {v4}
  static Widget _faded(double opacity, Widget child) =>
      FadeTransition(opacity: AlwaysStoppedAnimation<double>(opacity), child: child);
```

The helper is called inside an `AnimatedBuilder` whose controller only runs when the host state's reduce-motion flag is off (that gate lives in another file of the same library, which the rule cannot see). The FadeTransition itself never animates.

Scratch-package CLI scan: not run. `dart run saropa_lints scan ... --resolve` stops with "Scan RSS (3577MB) exceeds limit (1500MB) after 1/3 files" on the filing machine, and the unresolved scan reports nothing for this type-resolution rule. Unverified by CLI; the editor diagnostic above is the firing evidence.

## Expected vs Actual

- Expected: no diagnostic when the transition's driving argument is a constant animation (`AlwaysStoppedAnimation`, `kAlwaysCompleteAnimation`, `kAlwaysDismissedAnimation`).
- Actual: diagnostic at the `FadeTransition` constructor name.

## AST Context

`InstanceCreationExpression` (`FadeTransition`) -> `ArgumentList` -> `NamedArgument` `opacity:` -> `InstanceCreationExpression` (`AlwaysStoppedAnimation<double>`), or a `SimpleIdentifier` `kAlwaysCompleteAnimation`.

## Root Cause

`AvoidMotionWithoutReduceRule.runWithReporter` (accessibility_rules.dart, around line 3900) checks `duration:`, `_followsNoMotionExit`, and for `*Transition` the `_ReducedMotionIdentifierFinder` over the enclosing top-level declaration. No branch looks at the transition's animation argument, so a constant animation is treated as motion. Verified by reading the source; not tested against the rule's unit tests.

## Suggested Fix

For `*Transition` widgets, read the driving named argument (`opacity`, `position`, `scale`, `turns`, `sizeFactor`). Return early when it is an `InstanceCreationExpression` of `AlwaysStoppedAnimation` (with or without `const`), or an identifier named `kAlwaysCompleteAnimation` / `kAlwaysDismissedAnimation`. Decidable from the AST alone; no real violation is lost, because a constant animation cannot move.

## Fixture Gap

`example/lib/accessibility/avoid_motion_without_reduce_fixture.dart` has no `AlwaysStoppedAnimation` or `kAlwaysCompleteAnimation` case. Add both as `// OK`, and keep a controller-driven `FadeTransition` as `// LINT`.

## Environment

- saropa_lints: native analyzer plugin, rule version v4 (Updated v17.15.1)
- Downstream: Flutter app, Windows 11, VS Code Problems panel

## Finish note (2026-12-19)

Valid report; the direct forms were fixed in v17.15.2 and are covered by tests and fixture cases. Follow-up: a constant animation held in a `final` or `const` local is now accepted too.
