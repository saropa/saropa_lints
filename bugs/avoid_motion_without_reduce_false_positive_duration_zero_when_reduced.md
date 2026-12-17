# avoid_motion_without_reduce: false positive when duration is zeroed by disableAnimationsOf

Rule: `avoid_motion_without_reduce`. Reported on the `AnimatedSwitcher(` constructor name.

## Reproduction

```dart
final bool isReduced = MediaQuery.disableAnimationsOf(context);
return AnimatedSwitcher(
  duration: isReduced ? Duration.zero : const Duration(milliseconds: 1400),
  child: child,
);
```

The rule flags the `AnimatedSwitcher`. The build method reads `MediaQuery.disableAnimationsOf` and the duration is `Duration.zero` when reduced, so no motion plays.

## Expected

No finding when the same build method reads `MediaQuery.disableAnimationsOf` (or `.of(context).disableAnimations`) and the value feeds the `duration:` argument.

## Source

`lib/components/main_layout/search/search_hint_rotator.dart` in the contacts app. Suppressed there with an ignore comment.
