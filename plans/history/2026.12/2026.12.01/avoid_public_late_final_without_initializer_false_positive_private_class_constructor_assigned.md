# BUG: `avoid_public_late_final_without_initializer` — false positive on a field of a private class assigned by its own constructor

**Status: Open**

Created: 2026-12-01
Rule: `avoid_public_late_final_without_initializer`
File: `lib/src/rules/code_quality/code_quality_variables_rules.dart` (line ~1902)
Severity: False positive
Rule version: v1

---

## Summary

The rule treats a field as public from its name alone. A `late final` field without a leading underscore inside a library-private class is not public API, and here the class's own constructor body assigns it, so no outside code has an assign-before-read obligation.

---

## Attribution Evidence

```bash
grep -rn "'avoid_public_late_final_without_initializer'" lib/src/rules/
# lib/src/rules/code_quality/code_quality_variables_rules.dart:1881:    'avoid_public_late_final_without_initializer',
```

**Rule class:** `AvoidPublicLateFinalWithoutInitializerRule`

---

## Reproducer

```dart
class _Node<T> {
  _Node(T value) {
    this.value = value; // the declaring class assigns it
  }

  // Sentinel: never carries a value and is never read.
  _Node.head();

  late final T value; // LINT today, should be OK
}
```

Real site: saropa_dart_utils `lib/collections/skip_list_utils.dart` `_SkipNode.value`.

**Frequency:** Always

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | `[avoid_public_late_final_without_initializer] Public late final field has no inline initializer...` |

---

## Root Cause

The `addFieldDeclaration` callback (line ~1902) exempts only fields whose own name starts with `_`. It checks neither the enclosing declaration's privacy nor constructor-body assignments.

---

## Suggested Fix

Skip when the enclosing class / mixin / enum / extension type name starts with `_`. Optionally also skip when a generative constructor body of the declaring class assigns the field.

---

## Fixture Gap

Add expect-NO-lint: the reproducer above. Keep expect-LINT: the same field in a public class with no assigning constructor.

---

## Environment

- saropa_lints version: constraint `^17.10.0` in the triggering project
- Dart SDK version: 3.14.0
- Triggering project: saropa_dart_utils
