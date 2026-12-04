# Test diagnostics false positives: avoid_skipped_tests and require_test_description_convention

## Summary

Commit accb593f8 exempted `avoid_skipped_tests` for any skip expression that merely mentioned a host member (`Platform.isWindows`, `Platform.operatingSystem`, ...), so tautologies, reason strings naming the OS, helpers that read the host but always returned `true`, doc-comment references and unrelated same-named declarations all silenced the rule. The same commit made `require_test_description_convention` accept a description consisting solely of one of its newly added verbs (for example `'adds'`), and accidentally deleted the DartDoc of `NoOptionalOperatorsInTestsRule`.

## Original work (accb593f8)

Seven diagnostics were reported by the package's own rules on its own tests:

- `avoid_skipped_tests` on `test/bin/fix_cli_test.dart:106`, a skip gated by the `_runningAsRoot()` helper (host check inside a same-file helper). Fixed in the rule: host checks (`Platform.isWindows` and similar) were added as gates, and identifiers were followed into same-file functions, methods and getters.
- `require_test_description_convention` on short but complete behavior descriptions in `test/scan/quick_fix_batch3_core_test.dart` and `test/scan/quick_fix_batch3_sdk_test.dart` (for example "rewrites to ~/", "unwraps .toJS"). Fixed in the rule: nine transformation verbs (adds, inserts, removes, replaces, rewrites, wraps, unwraps, keeps, preserves) were added to the indicator list.
- One vague test description (`'titles'` in `test/lsp/ignore_code_actions_test.dart`) was renamed to state the behavior.
- Repeated per-test session startup in `test/lsp/lsp_code_action_test.dart` and `test/lsp/lsp_bulk_fix_test.dart` was moved into `setUp`.

## Review defects

1. The exemption fired on any mention of a host member anywhere in the skip expression or a followed helper. Reported cases that were wrongly exempt: `true || Platform.isWindows`, `Platform.isWindows || !Platform.isWindows`, `'flaky on ${Platform.operatingSystem}'`, `Platform.isWindows ? 'a' : 'b'`, `Platform.environment['X'] ?? 'always'`, `Platform.operatingSystem.isNotEmpty`, and `bool _c() { print(Platform.operatingSystem); return true; }`.
2. The DartDoc of `NoOptionalOperatorsInTestsRule` was deleted.
3. A followed helper was scanned as a whole declaration, including its doc comment, so `/// See [Platform.isWindows].` exempted it.
4. An unresolved reference was matched to every same-named declaration in the file, so `dynamic cfg; skip: cfg.reason` was exempted by an unrelated `class O { bool get reason => Platform.isWindows; }`.
5. Only `const` variables were followed; `final s = Platform.isWindows;` (top-level, local, static) was reported, and the DartDoc said "held in a const".
6. A description that is only an indicator word (`'adds'`, `'wraps'`) passed.

A second review of the first fix round (code reading only) found five more defects, each reproduced by a failing test before it was fixed: defects 7, 8, 9 and 11 in both resolved and syntactic modes, defect 10 in syntactic mode only (with resolution the parameter is matched by element and the case already reported):

7. Environment values held in a variable or returned by a helper were not recognized in comparisons or `.isEmpty`: `const mode = String.fromEnvironment('MODE'); skip: mode != 'full'`, `final os = Platform.operatingSystem; skip: os == 'linux'`, `const dir = String.fromEnvironment('DIR'); skip: dir.isEmpty`, `String? _ci() => Platform.environment['CI']; skip: _ci() == null`, `final env = Platform.environment; skip: env['CI'] != null`.
8. Guard-clause helpers were reported because only an enclosing `if` was considered: `if (Platform.isWindows) return 'no symlinks'; return null;` and `if (Platform.isLinux) return true; return false;`.
9. The shared-leaf tautology check reported `(Platform.isWindows && ci) || (Platform.isMacOS && ci)` because both sides contain `ci`.
10. In the syntactic scan a parameter did not shadow a same-named outer variable: `final force = Platform.isWindows; bool _f(bool force) => force; skip: _f(true)` was exempt.
12. A third review found that a null assertion on an environment lookup hid it: `Platform.environment['X']!.isEmpty` and `Platform.environment['X']! == 'y'` were reported. Both tests failed in both modes before the fix.
11. An enclosing environment `if` counted regardless of polarity, so a helper guarded by the contradiction `Platform.isWindows && !Platform.isWindows` was exempt.

## Fixes

- `lib/src/rules/testing/test_rules.dart`: the mention-based `_EnvRefVisitor` / `_SameFileDeclarations` pair was replaced by a value analysis (`_SkipGate`). It asks whether the skip value can be `false`/`null` because of the environment, with three answer levels (never, constant, environment) and boolean polarity for `!`, `&&`, `||` and `?:`. `||` requires both sides able to be false; `&&` requires one. `??`, string interpolation and arithmetic are not modeled and therefore report.
- Non-boolean environment values are separate questions in the same analysis (any environment value; a value that may be empty or absent; the environment map), so they are followed through `final`/`const` variables and helpers exactly like booleans (defect 7). Comparisons count only with exactly one environment-valued operand. `.isEmpty`/`.isNotEmpty` count only on a value that may be empty (`String.fromEnvironment`, an environment lookup), in both the `PrefixedIdentifier` and `PropertyAccess` shapes, and a postfix `!` is peeled off before these value questions (defect 12; as the skip value itself `env['X']!` is never null and still reports), so `Platform.operatingSystem.isNotEmpty` still reports.
- The tautology check now flattens one `&&`/`||` chain and rejects it only when it holds an operand and its textual negation (`P || !P`, including nested `P || (ci || !P)`); different operands sharing a sub-expression are no longer rejected (defect 9).
- Helpers are followed through their body only: expression bodies directly, block bodies through their `return` expressions (closures excluded). A literal return counts as environment-decided when the environment decides whether it is reached: an enclosing `if` whose condition selects that branch on some hosts only, asked in the branch's polarity (defect 11), or an earlier `if (c) return/throw` guard without `else` in an enclosing block whose condition is false on some hosts only (defect 8). `_runningAsRoot()` is the enclosing-`if` shape.
- Reference following: a resolved reference matches only its own element. An unresolved one is followed when bare (unprefixed or `this.`) and unique in the innermost enclosing scope that declares the name, or when qualified by a type declared once in the file (`Hosts.win`). Any other qualifier (`cfg.reason`) is not followed. Parameters are indexed with the function or method as their scope, so they shadow outer names and, being unfollowable, yield nothing (defect 10).
- `final` and `const` variables (top-level, static, local) are followed; mutable variables are not. Cross-file `const` values are still followed through their constant initializer.
- The rule DartDoc lists what is exempt, what is still reported, and the limits of the heuristic. The `{v2}` tag was kept because accb593f8 is unpublished.
- The `NoOptionalOperatorsInTestsRule` DartDoc was restored verbatim from `accb593f8^`.
- `lib/src/rules/testing/testing_best_practices_rules.dart`: an indicator word only counts when the description is not exactly that word. This applies to all indicator words, not only the new verbs, because a bare `'throws'` names no subject either. `{v4}` kept.
- Fixtures: `example/lib/test/avoid_skipped_tests_fixture.dart` gained seven reported cases (including the contradictory guard) and six exempt cases (a `final` host gate, a reason-or-null form, a compared `fromEnvironment` const, a guard-clause helper, conjunctions sharing a flag, and a null-asserted lookup); `example/lib/test/require_test_description_convention_fixture.dart` gained a bare `'adds'` case.
- `CHANGELOG.md`: the two existing `[17.15.1] — Unreleased` bullets were updated in place.

## Verification

- Before the second-round fixes, the new cases for defects 7-11 failed (19 failing test runs); after them, all passed. Before the defect 12 fix, its 4 test runs failed; after it, they passed.
- `dart test test/rules/testing/avoid_skipped_tests_test.dart test/rules/testing/require_test_description_convention_test.dart test/rules/testing/test_rules_test.dart test/rules/testing/testing_best_practices_rules_test.dart test/integrity/anti_pattern_detection_test.dart`: 239 passed after the second round. After the defect 12 fix, `avoid_skipped_tests_test.dart`, `test_rules_test.dart` and `anti_pattern_detection_test.dart` were rerun (162 passed). The skip test runs 44 cases (25 exempt, 19 reported), each under the resolved and the syntactic harness (88 tests); the description test runs 14.
- `dart analyze --fatal-infos` on the two rule files and the two test files: no issues.
- `dart run saropa_lints scan . --tier pedantic --files test/bin/fix_cli_test.dart test/scan/quick_fix_batch3_core_test.dart test/scan/quick_fix_batch3_sdk_test.dart`, syntactic and `--resolve`: 19 findings from other rules, none from `avoid_skipped_tests` or `require_test_description_convention`.
- The same scan on both fixtures, syntactic and `--resolve`: `avoid_skipped_tests` reports exactly the 12 `// LINT` lines and no exempt case; `require_test_description_convention` reports exactly the 4 marked cases in its fixture. After the defect 12 fix the `avoid_skipped_tests` fixture was rescanned in both modes: it reports exactly the 12 `// LINT` lines, and the new null-asserted lookup case is not reported.

## Known limits

- Mutable variables, parameters, `??`, `switch`, and non-const declarations in other files are not followed; such skips report.
- Tautologies are detected only as an operand and its textual negation within one `&&`/`||` chain; semantic ones (`Platform.isWindows || Platform.operatingSystem != 'windows'`) stay exempt.
- A guard clause counts only as `if (c) return/throw` without `else`; loops, `switch`, and early returns inside `try` are not treated as guards.
- Unresolved scope lookup ignores declaration order and does not index catch, loop or pattern variables.
- Method calls on an environment value (`Platform.environment['X']?.toLowerCase() == 'true'`, `Platform.operatingSystemVersion.contains('10')`) report.
- A host boolean compared to a literal (`Platform.isWindows == false`) reports.
- `Platform.environment.isNotEmpty` and `Platform.environment != null` are wrongly exempt.
- A negated parenthesized group (`(a || b) || !(a || b)`) is not detected as a tautology.
- In the syntactic scan, a parameter name inside a function type (`void Function(bool force)`) can shadow an outer name and cause an extra report.

## Not run

- Full test suite: left to CI.
- The editor Problems panel was not checked; behavior in the IDE plugin is covered only by the resolved harness.
