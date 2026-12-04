# BUG: `prefer_static_method` — extension members called on implicit this are not counted as instance use

**Status: Closed: partly fixed, remainder declined**

Created: 2026-12-04
Rule: `prefer_static_method`
File: `lib/src/rules/architecture/structure_rules.dart` (line ~2112)
Severity: False positive
Rule version: prefer_static_method v5

---

## Summary

Methods that use `this` through an extension member or inherited enum member are reported. Adding `static` does not compile. A second group is reported although other files call the method through an instance.

---

## Attribution Evidence

```bash
grep -rn "'prefer_static_method'" lib/src/rules/
# lib/src/rules/architecture/structure_rules.dart:2112
```

---

## Reproducer

```dart
enum Kind {
  one;
  String label() => name; // OK, reported today
}
class Contact {
  String letters() => avatarLetters(); // OK, extension on Contact
}
extension ContactX on Contact {
  String avatarLetters() => 'A';
}
```

Reduced from source reading. Not run.

**Frequency:** Always, for these patterns.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | Diagnostic reported |

---

## Root Cause

`_ThisUsageFinder` counts only members whose enclosing element is an `InterfaceElement`. Extension members invoked on implicit `this` are missed. The cross-file cases follow from the current-file-only scan that the source documents.

---

## Suggested Fix

Count an unprefixed reference to an extension instance member of the enclosing type, and `Enum` members such as `name`. Consider skipping public methods that cannot be proven unused through instances.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- Does not compile if static: lib/models/service/affirmations/affirmation_type_enum.dart:26, lib/models/service/interesting_vocabulary/word_type_enum.dart:27, lib/models/service/static_knowledge/mental_models/mental_model_type_enum.dart:86, lib/models/contact/contact_name_model.dart:292
- Called through an instance elsewhere: lib/components/weather/glyph/weather_thunder_painter.dart:68, lib/controllers/app_search_bar/app_search_controller.dart:235, lib/service/app_search/providers/settings_search_provider.dart:238, lib/models/_base/base_model.dart:247

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Partial resolution

Rule v6: bare use of an extension instance member, including `Enum.name`, counts as instance use. Regression tests: `test/rules/code_quality/batch_fp_fixes_2026_12_04_test.dart`.

Still open: methods called through an instance only from other files. The rule scans one file; skipping every public method would drop real violations.

---

## Closing note (2026-12-04)

Declined: methods called through an instance only from other files. The rule analyzes one file; skipping every public method would drop real violations, so the case keeps reporting.
