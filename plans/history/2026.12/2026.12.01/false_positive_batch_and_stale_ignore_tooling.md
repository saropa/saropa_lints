# False-positive batch and stale-ignore tooling

Eighteen reports were handled (17 rule reports plus 1 infrastructure proposal): the 17 rule false-positive reports described lint rules that flagged correct code, so developers added suppressions or stopped trusting the rules. The stale-ignore infrastructure proposal described the tooling judging only `// ignore:` lines, so `// ignore_for_file:` entries and ids naming no current rule were never detected, and pruning a list dropped the ` -- reason` text and CRLF line endings.

## Per-rule changes

- `avoid_future_ignore`: skips `ignore()` on a future that is awaited or returned later on a reachable path in the same function (stable receiver path only). Fresh call results, reassigned variables and hand-written getters still report. `_isReachable` branches carry why-comments.
- `prefer_await_over_then`: skips `.then` chains passed to `unawaited(...)` or ended with `.ignore()`. Header normalized to `Since: v2.7.0 | Updated: v17.14.0 | Rule version: v4`.
- `avoid_passing_self_as_argument`: skips immutable `dart:core` receivers (`DateTime`, `Duration`, `String`, `int`, `num`, `Uri`); mutable receivers still report.
- `avoid_ignoring_return_values`: `Queue.removeFirst()` as a statement is exempt like `removeLast`.
- `is_future` (v3): skips `is Future<T>` on a value already typed `Future<X>` or `Future<X>?`; `dynamic`, `Object`, `Object?` still report.
- `avoid_public_late_final_without_initializer`: skips a `late final` field its own class assigns in its constructors (private class: one assigning constructor; public class: every generative constructor).
- `avoid_unnecessary_nullable_fields`: skips a nullable field initialized by a `this.x` parameter that can receive null; explicitly non-nullable `String this.x` still reports.
- `no_equal_arguments`: skips equal arguments filling the lower and upper bound of an ordered range; same-value `from`/`to` on Strings or non-ordered types still report.
- `prefer_correct_callback_field_name`: skips Flutter `ComputeCallback` work-function fields and parameters.
- `prefer_wildcard_for_unused_param`: skips parameters of abstract, external and native methods.
- `avoid_stack_without_positioned` (v3): skips the sole non-positioned child of a `Stack` whose other children are all `Positioned`; recognizes `AnimatedPositionedDirectional`, `PositionedTransition`, `RelativePositionedTransition`. Header `Since` restored to v2.3.3 and `Updated: v17.14.0` added.
- `avoid_money_arithmetic_on_double`: a bare `amount` reports only when the other operand or the name receiving the result is financial (strong money word). Helper branches (`_looksFinancial`, `_isBareAmount`, `_mentionsMoney`, `_resultIsMoney`, `_enclosingFunctionIsMoney`, `_isMoneyOperand`) carry why-comments.
- `prefer_asmap_over_indexed_iteration` (v2): skips non-List receivers, loops that advance the index or read `x[i+-n]`, non-unit strides, and an index addressing a parallel list the body writes.
- `require_catch_logging`: the narrow-typed-catch exemption now excludes `Exception` and broad IO/network types (`IOException`, `SocketException`, `HandshakeException`, `HttpException`, `TlsException`, `CertificateException`, `OSError`, `FileSystemException`, `WebSocketException`, `ProcessException`) in addition to `Object`/`dynamic`/`Error`, so `try { await login(); } on Exception { return false; }` reports again. The exemption also requires that no statement before the final `return`/`continue`/`break` contains a call at any depth (a recursive visitor checks method, function-expression and constructor invocations): only assignments of non-call values and increments may accompany the control flow, so `on FormatException { audit.skip(); return null; }`, `{ final x = audit(); return null; }`, `{ if (c) { audit(); } return null; }` and `{ s = audit(); return s; }` report, while `return int.tryParse(s) ?? 0;` and `return null;` stay exempt. Message text unchanged (tag stays `{v3}`); header `Updated` set to v17.14.0; DartDoc and CHANGELOG bullet reworded. Fixture: continue/break GOOD cases moved from `on Exception` to `on FormatException`; BAD cases added for `on Exception`, `on SocketException`, narrow-plus-call and the three deep-call shapes (local declaration, nested block, assignment right side); GOOD cases added for a call inside the returned expression and `return null`. Tests pin the same cases plus narrow (TimeoutException, StateError, assignment) cases.
- `avoid_datetime_constructor` and `avoid_datetime_constructor_unvalidated`: skip calls that cannot roll over (day omitted, int day offsets, month-plus-k onto day 1, year-only variation, in-range consts, implicit-this getters in `extension on DateTime`, `DateTime(y, m + 1, 0).day`, values range-checked by an earlier exiting guard). The unvalidated rule shares the primary rule's safe-component check and no longer reports `local = DateTime(...)` or a ternary stored to a local. Round-trip, month/day, time-part, constant and range-guard helpers carry why-comments.
- `prefer_spread_over_addall`: skips `addAll` into fields, parameters, top-level variables or aliases of existing collections, and into a local work list a loop also drains or reads.

## Stale-ignore tooling (infrastructure proposal)

`--find-stale-ignores` and `--fix-stale-ignores` judge `// ignore_for_file:` entries, list ids that name no current rule (config aliases, unknown `saropa_lints/` ids) as a separate never-removed category, and keep the ` -- reason` when pruning a list (also fixes CRLF loss). `--only-stale-ignore <line>:<rule>` removes a single entry; the extension uses it for a per-id "Remove stale ignore" quick fix.

## Suggestions rejected by the fix agents

- Skip all private classes (`avoid_public_late_final_without_initializer`): would silence real hazards (a private class that never assigns the field, a field leaked through a public subclass) and break 3 existing fixtures; the assignment-in-constructor check was used.
- Exempt all named arguments (`no_equal_arguments`): argument names say nothing about safety (`list.addAll(iterable: list)`); only ordered-range bound pairs are exempt.
- Treat `amount` as a weak word (`avoid_money_arithmetic_on_double`): would silence `amount * taxRate`; a bare `amount` needs corroboration instead.
- Accept any int year as safe (`avoid_datetime_constructor`): `DateTime(y, d.month, d.day)` rolls Feb 29 into Mar 1 in a non-leap year; only the DateTime's own year or a constant leap year is accepted.
- Bound-pair name matching alone (`no_equal_arguments`): `rename(String from, String to)` with one value passed twice is a real bug, so ordered non-String types are also required.
- Bare hyphenated ignore ids (stale-ignore): skipped because they may be another plugin's live ignores; neither judged nor removed.
- Alias-without-prefix rewrite (stale-ignore): rejected because e.g. `prefer_foreach` is both a saropa alias and a Dart SDK lint; unknown ids are listed and never removed.
- `on Error` (`require_catch_logging`): left broad.
- Resolver-based allowlist for `ComputeCallback` (`prefer_correct_callback_field_name`): rejected because it would stop flagging user callback typedefs and the rule runs on unresolved code.

## Review findings and resolution

- The narrow-typed-catch exemption accepted `on Exception` and IO types, hiding failed logins and TLS failures: broad-type set added; tests and fixture pin it.
- The exemption accepted a body padded with an unrelated call, and the first no-call check inspected only top-level expression statements, so a call in a local declaration, a nested block or an assignment right side bypassed it: replaced by a recursive call finder over every statement before the final control-flow statement (calls inside the returned expression are not inspected).
- Header inconsistencies in `PreferAwaitOverThenRule`, `AvoidStackWithoutPositionedRule` and `RequireCatchLoggingRule`: normalized.
- Undocumented branches in `_isReachable`, the money helpers and the datetime helpers: why-comments added.
- `_processLine` measures 48 lines and `_isRangeGuarded` nests three levels (for, for, if), both within the CLAUDE.md limits: no split performed.
- The DartDoc of `PreferAwaitOverThenRule` is merged with the DartDoc of a preceding async-rule block (present at 19b1ee523): left as is.

## Test and analysis results

- Scoped `dart test` over require_catch_logging, avoid_future_ignore_consumed_later, avoid_money_arithmetic_on_double, avoid_datetime_constructor_safe_components, money_rules, stale_ignore_filter, stale_ignore_for_file, stale_ignore_live: 161 passed, 0 failed.
- Scoped `dart test` over require_catch_logging_test.dart and security_rules_test.dart: 166 passed, 0 failed.
- `dart analyze` on the 17 fixtures changed since 19b1ee523: 5 issues (1 error, 4 warnings). The error is `CustomFuture` in `example/lib/core/is_future_fixture.dart` (`no_generative_constructors_in_superclass`); the class is unchanged since 19b1ee523, so it is pre-existing and not caused by this work. Warnings: dead code in avoid_ignoring_return_values_fixture, two unnecessary `!` in avoid_datetime_constructor_fixture, and a nullable return without a return value in require_catch_logging_fixture (`_bad600SiblingLogsButEmpty`, pre-existing).

## Remaining unverified items and known gaps

- Unverified: stale-ignore quick fixes not seen in an Extension Development Host (light and dark themes, per `.claude/rules/extension-verification.md`).
- Extension i18n locale catalogs are stale for 6 new `en.json` keys; regenerated at publish.
- Analyzer-side stale-ignore diagnostic (item 4 of the proposal) deferred pending engine design. `bugs/proposal_infra_stale_ignore_for_file_and_unknown_ids.md` remains in `bugs/` as In Progress.
- Known gaps: `avoid_unnecessary_nullable_fields` still fires on a field set non-null by one constructor and left unset by another; `is_future` on `FutureOr<Object?>`; `avoid_stack_without_positioned` ignores helper-returned positioned widgets; `avoid_money_arithmetic_on_double` compound names like `blurAmount` still fire and `final x = amount * 0.15` no longer fires; `avoid_datetime_constructor` arrow-body returns not handled; stale-ignore has no table of retired ids and does not detect ignore text inside strings.
