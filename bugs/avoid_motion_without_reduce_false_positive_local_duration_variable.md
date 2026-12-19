# avoid_motion_without_reduce: false positive on a gated local duration variable

Status: Investigating (fix written, tests not yet run)

## Defect

The rule reports an animated widget whose `duration:` is a local variable, even when the variable holds a reduce-motion ternary with a zero branch.

## Reproduction

```dart
final bool isReduced = MotionPreferenceUtils.maybeIsMotionReduced(context);
final Duration fade = isReduced ? Duration.zero : const Duration(milliseconds: 300);

return AnimatedOpacity(
  opacity: 1,
  duration: fade, // reported; expected: no report
  child: child,
);
```

Writing the same ternary inline in `duration:` is not reported.

## Cause

`lib/src/rules/ui/accessibility_rules.dart`, `AvoidMotionWithoutReduceRule`:

- The name pattern is matched against the source of the `duration:` argument only, here `fade`.
- `_isZeroGatedByPreference` returns false unless that argument is itself a `ConditionalExpression`, so an identifier is never followed to its initializer.

## Suggested fix

When the `duration:` argument is a reference to a local variable, apply the same checks to the variable's initializer. Only do so for a `final` or `const` local, so a later assignment cannot change the value.

## Test cases

- `final` local with a zero-branch ternary on the preference: no report.
- `final` local with a constant non-zero duration: report.
- Reassignable local: report.

## Fix

The rule follows a `duration:` identifier to the initializer of a `final` or `const` local and applies the name, zero and gated-zero-ternary checks to it (rule v6). A chain of such locals is followed to its end, with the same restrictions at every step and a visited set against cycles. Fields, top-level variables, reassignable locals and unassigned `late final` locals are not followed. Tests, not yet run: `test/rules/ui/avoid_motion_without_reduce_resolved_test.dart` and the rule fixture.
