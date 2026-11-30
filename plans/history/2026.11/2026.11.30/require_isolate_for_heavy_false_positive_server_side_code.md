# BUG: `require_isolate_for_heavy` — False positive on `jsonEncode` in server-side (`dart:io`) code

**Status: Fixed**

<!-- Status values: Open → Investigating → Fix Ready → Closed -->

Created: 2026-11-30
Rule: `require_isolate_for_heavy`
File: `lib/src/rules/core/performance_rules.dart` (line ~5079, `RequireIsolateForHeavyRule`; `runWithReporter` at ~5116)
Severity: False positive (High — forces `// ignore:` workarounds on a common server-side pattern)
Rule version: v2 | Since: v4.1.8 | Updated: v4.13.0

---

## Summary

The rule flags `jsonEncode(...)` calls in pure server-side Dart (`dart:io` `HttpResponse` handlers). Its message ("blocking the UI event loop", "prevents frame rendering", "freezes animations") describes Flutter UI-thread jank, which cannot occur in a server process with no UI frames. Expected: no diagnostic when the code is not Flutter UI code.

---

## Attribution Evidence

```bash
# Positive — rule IS defined here
grep -rn "'require_isolate_for_heavy'" lib/src/rules/
# lib/src/rules/core/performance_rules.dart:5097:    'require_isolate_for_heavy',

# Negative — rule is NOT in sibling repo
grep -rn "'require_isolate_for_heavy'" ../saropa_drift_advisor/lib/src/ ../saropa_drift_advisor/extension/src/
# 0 matches
```

**Emitter registration:** `lib/src/rules/core/performance_rules.dart:5097`
**Rule class:** `RequireIsolateForHeavyRule` — exported via `lib/src/rules/all_rules.dart:48` (`export 'core/performance_rules.dart';`); instantiated in `lib/saropa_lints.dart:2196` (`RequireIsolateForHeavyRule.new`); tier entry `lib/src/tiers.dart:2465`.
**Diagnostic `source` / `owner` as seen in Problems panel:** `saropa_lints` (message: `[require_isolate_for_heavy] Heavy computation such as JSON decoding...`)

---

## Reproducer

```dart
import 'dart:convert';
import 'dart:io';

// Server-side HTTP handler — no Flutter, no UI thread.
Future<void> handleRequest(HttpResponse response) async {
  final result = {'status': 'ok', 'count': 42};
  response.write(jsonEncode(result)); // LINT — but should NOT lint
  await response.close();
}
```

Real-world trigger: `d:\src\saropa_drift_advisor\lib\src\server\analytics_handler.dart`, five `jsonEncode(result)` calls (lines 66, 122, 162, 211, 589), each encoding a small response map held in a local variable and written to `HttpResponse`. The calls in the same file that pass an inline map literal (e.g. `jsonEncode(<String, String>{...})`, lines 73, 581, 597, 695, 713) are NOT flagged, because of the existing literal exemption.

**Frequency:** Always, for any `jsonEncode`/`jsonDecode`/`parse`/`hash`/etc. call in an async function when the argument is not a map/list literal, regardless of whether the library is Flutter or server code.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic — server-side code has no UI event loop or frame budget |
| **Actual** | `[require_isolate_for_heavy] Heavy computation such as JSON decoding, image processing, or data parsing runs on the main thread, blocking the UI event loop...` reported on the `jsonEncode(...)` invocation |

---

## AST Context

```
FunctionDeclaration (handleRequest)  [async]
  └─ BlockFunctionBody
      └─ Block
          └─ ExpressionStatement
              └─ MethodInvocation (response.write)
                  └─ ArgumentList
                      └─ MethodInvocation (jsonEncode)  ← node reported here
```

---

## Root Cause

`runWithReporter` (performance_rules.dart ~5120-5136) registers `addMethodInvocation` and applies only these gates:

1. method name is in `_heavyOperations` (`jsonDecode`, `jsonEncode`, `parse`, `decompress`, `compress`, `encrypt`, `decrypt`, `hash`);
2. not a `jsonEncode`/`jsonDecode` of a map/list literal (`_isBoundedJsonLiteralCall`);
3. not inside `compute()` / `Isolate.run()` (`isInsideIsolate`);
4. `isInAsyncContext(node)` is true — the only "context" check, and it only proves the code is `async`, not that it runs on a Flutter UI isolate.

Nothing checks whether the library is Flutter UI code. Every async Dart function in a server, CLI, or package-internal handler satisfies gate 4. The existing literal exemption (gate 2) only covers inline literals, so the common `final result = {...}; jsonEncode(result)` shape still lints.

### Hypothesis B (secondary)

Name-only matching (`parse`, `hash`, `compress`, ...) with no receiver/type check also means unrelated methods named `parse`/`hash` flag. Out of scope for this report; noted for the fixer.

---

## Suggested Fix

Skip the rule when the file is not Flutter UI code. Any of, in order of preference:

1. File does NOT import `package:flutter/` (no Flutter dependency means no UI frame budget).
2. File imports `dart:io` (server-side indicator) — minimum acceptable fix.
3. Enclosing function has an `HttpRequest` / `HttpResponse` parameter type.

Option 1 is the most accurate; combine with 2/3 only if a Flutter app file legitimately imports both and should still lint. Add a comment at the new early return explaining that the rule's rationale (UI frame budget) does not apply outside Flutter.

---

## Fixture Gap

The fixture for `require_isolate_for_heavy` should include:

1. **Server-side handler** — imports `dart:convert` + `dart:io`, no Flutter import, `async` function taking `HttpResponse`, `response.write(jsonEncode(result))` where `result` is a local map variable — expect NO lint.
2. **Server-side `jsonDecode` of request body** (`await utf8.decoder.bind(request).join()` then `jsonDecode(body)`) — expect NO lint.
3. **Flutter file** (imports `package:flutter/`) with `jsonDecode(largeString)` in an async method — still expect LINT (regression guard).

---

## Changes Made

- Report verified: no gate looked at whether the code is Flutter UI code.
- `_hasNoUiThread` in `lib/src/rules/core/performance_rules.dart`: silent when the project has no Flutter dependency and the file does not import `package:flutter/`. Project-level, because pure-Dart files in a Flutter app run on the UI isolate. The same gate is applied to `avoid_json_in_main`.
- Not exempt: `dart:io` server code inside a Flutter project (it runs on the app's isolate), and files with no discoverable pubspec.
- `saropa_drift_advisor/pubspec.yaml` declares no Flutter dependency, so the triggering project is covered (checked by reading the pubspec, not by scanning the project).
- `require_isolate_for_heavy` also exempts a `parse` call returning `int`, `double`, `num`, `bool`, `BigInt`, `DateTime`, `Uri` or `Duration`, in every project including Flutter apps (partial answer to Hypothesis B; other name-only matches are unchanged).
- Message and DartDoc of both rules bumped to v3; DartDoc records the pubspec-based limitation; CHANGELOG entries under 17.13.0 name both rules and the parse exemption.

---

## Tests Added

- `test/rules/core/performance_rules_test.dart`: resolved behavior tests (server `jsonEncode`/`jsonDecode` and a pure-Dart repository are silent; Flutter-project and Flutter-import code still lints; the example fixture's marked cases lint).
- `test/rules/core/require_isolate_for_heavy_resolved_test.dart`: the same gate for both rules; `dart:io` server code in a Flutter project still lints; the server fixture is silent under a pure-Dart pubspec and lints under a Flutter pubspec (control); primitive `parse` is exempt while a domain-object `parse` lints.
- `example/lib/performance/avoid_json_in_main_fixture.dart`: Flutter import so its cases still fire.
- `example/lib/performance/require_isolate_for_heavy_fixture.dart`: Flutter import so BAD cases still fire.
- `example/lib/performance/require_isolate_for_heavy_server_fixture.dart`: server-side cases.

---

## Commits

<!-- Add commit hashes as fixes land. -->

---

## Environment

- saropa_lints version: 17.12.0 (pubspec.yaml)
- Dart SDK version: >=3.11.0 <4.0.0
- custom_lint version: not checked
- Triggering project/file: saropa_drift_advisor — `lib/src/server/analytics_handler.dart`

---

## Finish Report (2026-11-30)

**Defect.** `require_isolate_for_heavy` reported `jsonEncode`/`jsonDecode` and related calls in any async function, including server code in packages with no Flutter dependency, where there is no UI thread to block. `avoid_json_in_main` had the same gap.

**Change.** Both rules return early when the nearest pubspec shows no Flutter dependency and the file does not import `package:flutter/`. `require_isolate_for_heavy` additionally exempts `parse` calls with a primitive result type. Both rules are at v3, with DartDoc, fixtures, tests and CHANGELOG updated.

**Trade-offs of the gate.**

- The nearest pubspec decides. A pure-Dart package (e.g. a shared monorepo package) consumed by a Flutter app is not reported, although its code can run on the UI isolate.
- `dart:io` server code inside a Flutter project still lints.
- A file with no discoverable pubspec is not exempt.
- Known limitation: Flutter detection is a substring match on the pubspec, so a comment mentioning `flutter:` keeps the lint on.

**Verification.**

- Earlier audit: 2868 tests passed across the two test files, `test/integrity` and `test/scan/rule_tier_index_test.dart`.
- Earlier audit: scan CLI on a copy of the triggering file gave 0 hits under its real pubspec and 5 under a Flutter-dependency control.
- After the review fixes: `dart test test/rules/core/performance_rules_test.dart test/rules/core/require_isolate_for_heavy_resolved_test.dart` gave 122 passed, 0 failed. `dart format` was applied to the touched Dart files. `test/integrity` and the tier index test were not rerun after these fixes.
- `dart analyze` was not run: under 4 GB of physical RAM was free.
