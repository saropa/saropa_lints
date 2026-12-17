# BUG: `prefer_scalable_text` - size scaled by the caller and passed in as a parameter

**Status: Open**

Created: 2026-12-10
Rule: `prefer_scalable_text`
File: `lib/src/rules/ui/accessibility_rules.dart` (line ~2011)
Severity: False positive
Rule version: v3

---

## Summary

A `Text` with `textScaler: TextScaler.noScaling` is reported although its `fontSize` was already multiplied by the user text scale in another method and passed in as a parameter.

---

## Attribution Evidence

```
python scripts/checks/check_report_attribution.py prefer_scalable_text
OK    prefer_scalable_text: defined at lib/src/rules/ui/accessibility_rules.dart:2011
```

**Rule class:** `PreferScalableTextRule`
**Diagnostic `source` / `owner` as seen in Problems panel:** `saropa_lints` / `saropaLintsLsp`

---

## Duplicate Search

`grep -rlE "prefer_scalable_text" bugs plans` finds no open report in `bugs/`. Closed reports under `plans/history/` cover other shapes.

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
    "line": 40,
    "column": 5,
    "endLine": 40,
    "endColumn": 37,
    "ruleName": "prefer_scalable_text",
    "severity": "INFO",
    "impact": "warning",
    "problemMessage": "[prefer_scalable_text] Text uses a fixed font size and does not respect user accessibility settings. This prevents users who rely on larger text for readability from accessing your content. All text should scale with the system text scale factor for accessibility compliance. {v3}",
    "correctionMessage": null
  }
]
```

Real site: an auto-size text helper in the downstream app: `_buildText(double fontSize, ...)` receives a size computed as `preset * userScale`, where `userScale` comes from `MediaQuery.textScalerOf(context).scale(base) / base`. The real file was not scanned with the CLI; the evidence for it is the editor Problems export.

---

## Expected vs Actual

Expected: no diagnostic, because pinning the scaler prevents double scaling. Actual: reported on the `textScaler:` argument.

---

## AST Context

`InstanceCreationExpression(Text)` > `NamedArgument(textScaler)`; the `style:` argument holds `fontSize: <SimpleIdentifier bound to a formal parameter>`.

---

## Root Cause

`_derivesFromTextScaler` follows only `final` locals. A parameter returns false, as the method doc states.

---

## Suggested Fix

For a private method, trace the parameter to every call site in the same library and stay silent when all pass a value derived from `TextScaler.scale` (including through record fields and local reassignment). This is not decidable for public methods with callers in other libraries; those should keep reporting.

---

## Fixture Gap

Add an OK case: private method taking `fontSize`, whose only caller passes `scaler.scale(14)`.

---

## Environment

saropa_lints 17.15.1 (commit f66e690e5), Windows 11, downstream Flutter app with Windows and web targets.
