# BUG: `avoid_passing_self_as_argument` — False positive when an immutable value is passed as a named reference argument

**Status: Closed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-12-01
Rule: `avoid_passing_self_as_argument`
File: `lib/src/rules/code_quality/code_quality_avoid_rules.dart` (line ~589)
Severity: False positive — Medium (forces `// ignore:` on reference-date / identity-case tests)
Rule version: v4 | Since: v0.1.4 | Updated: v4.13.0

---

## Summary

The rule compares only the source text of the receiver and each argument. When the receiver is an immutable value type such as `DateTime` and it is passed as a reference value (e.g. `now.isYesterday(now: now)`), none of the hazards the message names — circular reference, infinite recursion, mutation of the object during the call — can occur. The only exemption today is for literal receivers. Immutable core value types (and, at minimum, named arguments carrying a comparison reference) should be exempt.

Found by reading the rule source only; the plugin was not run to reproduce.

---

## Attribution Evidence

```bash
grep -rn "'avoid_passing_self_as_argument'" lib/src/rules/
# lib/src/rules/code_quality/code_quality_avoid_rules.dart:609:    'avoid_passing_self_as_argument',
```

**Emitter registration:** `lib/src/rules/code_quality/code_quality_avoid_rules.dart:609`
**Rule class:** `AvoidPassingSelfAsArgumentRule` (`code_quality_avoid_rules.dart:589`), registered at `lib/saropa_lints.dart:340`
**Diagnostic `source` / `owner`:** `saropa_lints`

---

## Reproducer

```dart
// Standalone; compiles with plain `dart`.
extension on DateTime {
  bool isYesterday({required DateTime now}) =>
      DateTime(now.year, now.month, now.day - 1) ==
      DateTime(year, month, day);
  bool isSameDay(DateTime other) =>
      year == other.year && month == other.month && day == other.day;
}

void main() {
  final DateTime now = DateTime(2024, 6, 15);
  print(now.isYesterday(now: now)); // LINT — should NOT lint (immutable value)
  print(now.isSameDay(now));        // LINT — should NOT lint (immutable value)
  final Duration d = const Duration(seconds: 1);
  print(d.compareTo(d));            // LINT — should NOT lint (immutable value)

  // Must still lint:
  final List<Object> list = <Object>[];
  list.add(list);                   // LINT — correct (self-containing collection)
  final StringBuffer sb = StringBuffer();
  sb.write(sb);                     // LINT — correct (mutable receiver)
}
```

**Frequency:** Always, whenever the receiver expression text equals an argument expression text and the receiver is not a literal.

Seen in a downstream utilities package's tests (relative-date predicates exercising the `this == now` case), currently carrying three `// ignore:` comments.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic when the receiver's static type is an immutable core value type (`DateTime`, `Duration`, `num`/`int`/`double`, `String`, `bool`, `BigInt`, `Uri`) |
| **Actual** | `[avoid_passing_self_as_argument] Object passed as an argument to its own method, creating a self-referential call. ...` at the argument |

---

## AST Context

```
FunctionDeclaration (main)
  └─ BlockFunctionBody
      └─ ExpressionStatement
          └─ MethodInvocation (print)
              └─ ArgumentList
                  └─ MethodInvocation (now.isYesterday)
                      ├─ SimpleIdentifier (now)  ← target, staticType DateTime
                      └─ ArgumentList
                          └─ NamedExpression (now: now)
                              └─ SimpleIdentifier (now)  ← reported here
```

---

## Root Cause

`runWithReporter` (`code_quality_avoid_rules.dart:621-638`):

- line 627 skips only `target is Literal`;
- line 629 takes `target.toSource()`;
- line 634 reports any argument whose `argumentExpression.toSource()` equals it.

The rule declares `usesTypeResolution => true` (line ~606) but never reads `target.staticType`, so it cannot tell an immutable value from a mutable object. The class doc (lines 566-588) justifies the literal exemption with "literals are values, not object references that could cause circular reference issues"; the same reasoning applies to any immutable value type, not only to literals.

---

## Suggested Fix

After the literal check, read `target.staticType`. If it is an `InterfaceType` from `dart:core` whose element name is in an immutable-value set (`DateTime`, `Duration`, `int`, `double`, `num`, `String`, `bool`, `BigInt`, `Uri`), return without reporting. Keep reporting for collections, `StringBuffer`, and user types.

---

## Fixture Gap

`example/lib/code_quality/avoid_passing_self_as_argument_fixture.dart` should add:

1. `dt.isAtSameMomentAs(dt)` with `DateTime dt` — expect NO lint
2. `dt.ext(now: dt)` (named argument) — expect NO lint
3. `d.compareTo(d)` with `Duration d` — expect NO lint
4. `list.add(list)` — expect LINT (control)
5. `buffer.write(buffer)` with `StringBuffer` — expect LINT (control)

---

## Changes Made

`code_quality_avoid_rules.dart`: `AvoidPassingSelfAsArgumentRule` now returns early when `target.staticType` is a `dart:core` `BigInt`/`DateTime`/`Duration`/`String`/`Uri`/`bool`/`double`/`int`/`num` (library-checked, exact type). Rule version v5.

---

## Tests Added

`test/rules/code_quality/avoid_self_argument_and_queue_remove_first_fp_test.dart` (resolved harness: all ten immutable types incl. nullable, named argument, list/StringBuffer/user type/shadowing `Duration` still lint). Fixture cases added to `example/lib/code_quality/avoid_passing_self_as_argument_fixture.dart`.

---

## Commits

_Not yet. Open report._

---

## Environment

- saropa_lints version: 17.9.0 (downstream resolved version); logic re-read at local HEAD 17.13.0 — `AvoidPassingSelfAsArgumentRule` is unchanged between the two, so upgrading does not fix this.
- Dart SDK version: 3.14.0 (stable), windows_x64
- custom_lint version: n/a
- Triggering project/file: a downstream utilities package (test files)
- Method: found by reading source only; the plugin was not run.


---

## Resolution (2026-12-01)

Confirmed and fixed. The root cause matched the report. One suggestion was rejected: exempting all named arguments ("at minimum" in the Summary). Name carries no safety information, so `list.addAll(iterable: list)` would stop firing. The type-based exemption alone covers the reported cases.
