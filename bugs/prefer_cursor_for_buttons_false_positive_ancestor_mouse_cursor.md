# BUG: `prefer_cursor_for_buttons` - GestureDetector under a FocusableActionDetector that sets the click cursor

**Status: Open**

Created: 2026-12-10
Rule: `prefer_cursor_for_buttons`
File: `lib/src/rules/widget/widget_patterns_avoid_prefer_rules.dart` (line ~4173)
Severity: False positive
Rule version: v7

---

## Summary

A `GestureDetector` wrapped by `FocusableActionDetector(mouseCursor: SystemMouseCursors.click)` is reported as lacking a pointer cursor. The ancestor shows the click cursor over the whole subtree.

---

## Attribution Evidence

```
python scripts/checks/check_report_attribution.py prefer_cursor_for_buttons
OK    prefer_cursor_for_buttons: defined at lib/src/rules/widget/widget_patterns_avoid_prefer_rules.dart:4173
```

**Rule class:** `PreferCursorForButtonsRule`
**Diagnostic `source` / `owner` as seen in Problems panel:** `saropa_lints` / `saropaLintsLsp`

---

## Duplicate Search

`grep -rlE "prefer_cursor_for_buttons" bugs plans` finds no open report in `bugs/`. Closed reports under `plans/history/` cover other shapes.

---

## Reproducer

```dart
// Stubs stand in for the Flutter classes so the package resolves without Flutter.
class TextScaler {
  const TextScaler();
  static const TextScaler noScaling = TextScaler();
  double scale(double v) => v;
}

class TextStyle {
  const TextStyle({this.fontSize});
  final double? fontSize;
}

class Text {
  const Text(this.data, {this.style, this.textScaler});
  final String data;
  final TextStyle? style;
  final TextScaler? textScaler;
}

class SystemMouseCursors {
  static const Object click = Object();
}

class FocusableActionDetector {
  const FocusableActionDetector({this.mouseCursor, this.child});
  final Object? mouseCursor;
  final Object? child;
}

class GestureDetector {
  const GestureDetector({this.onTap, this.child});
  final void Function()? onTap;
  final Object? child;
}

class Painter {
  Text build(double fontSize) => Text(
    'a',
    style: TextStyle(fontSize: fontSize),
    textScaler: TextScaler.noScaling, // LINT today, should be OK
  );

  Text caller(TextScaler scaler) => build(scaler.scale(14));

  Object banner(bool enabled) => FocusableActionDetector(
    mouseCursor: SystemMouseCursors.click,
    child: GestureDetector(onTap: () => print(enabled), child: 'x'), // LINT today, should be OK
  );
}

class Widget {
  const Widget();
}

class StatelessWidget extends Widget {
  const StatelessWidget();
}

// Marks the file as a widget file, which the cursor and hover rules require.
class Banner extends StatelessWidget {
  const Banner();
  Widget build(Object context) => const Widget();
}
```

Command:

```
dart run saropa_lints scan <scratch>/lint_repro --tier pedantic --resolve --files lib/repro.dart --format json
```

Output for this rule:

```json
[
  {
    "filePath": "lint_repro/lib/repro.dart",
    "line": 47,
    "column": 12,
    "endLine": 47,
    "endColumn": 27,
    "ruleName": "prefer_cursor_for_buttons",
    "severity": "INFO",
    "impact": "warning",
    "problemMessage": "[prefer_cursor_for_buttons] Interactive widget on web/desktop without a pointer cursor leaves the default arrow cursor, giving users no visual indication that the element is clickable. This violates web platform conventions and reduces discoverability of interactive elements, especially for GestureDetector-based custom buttons. {v7}",
    "correctionMessage": null
  }
]
```

Real site: a tap-to-dismiss overlay banner: `Semantics(button: flag) > FocusableActionDetector(mouseCursor: ...) > GestureDetector(onTap: ...)`. The real file was not scanned with the CLI; the evidence for it is the editor Problems export.

---

## Expected vs Actual

Expected: no diagnostic. Actual: reported on the `GestureDetector` constructor name.

---

## AST Context

`InstanceCreationExpression(GestureDetector)` > `NamedArgument(child)` of `InstanceCreationExpression(FocusableActionDetector)`.

---

## Root Cause

The rule reads only the detector's own arguments (`mouseCursor`). `isMarkerOrSemanticButtonTapTarget` accepts only a literal `Semantics(button: true)` ancestor; here the value is a variable.

---

## Suggested Fix

Stay silent when an ancestor in the same member is `MouseRegion` or `FocusableActionDetector` with a `mouseCursor` argument (for hover, also `onShowHoverHighlight` or `onEnter`). Decidable from the same expression tree.

---

## Fixture Gap

Add an OK case: `FocusableActionDetector(mouseCursor: SystemMouseCursors.click, child: GestureDetector(onTap: f))`.

---

## Environment

saropa_lints 17.15.1 (commit f66e690e5), Windows 11, downstream Flutter app with Windows and web targets.
