// ignore_for_file: unused_local_variable, unused_element
// ignore_for_file: depend_on_referenced_packages
// ignore_for_file: prefer_const_constructors
// ignore_for_file: unnecessary_import, unused_import
// ignore_for_file: avoid_unused_constructor_parameters_skip_private
// ignore_for_file: override_on_non_overriding_member
// ignore_for_file: annotate_overrides, duplicate_ignore
// ignore_for_file: non_abstract_class_inherits_abstract_member
// ignore_for_file: extends_non_class, mixin_of_non_class
// ignore_for_file: field_initializer_outside_constructor
// ignore_for_file: final_not_initialized
// ignore_for_file: super_in_invalid_context
// ignore_for_file: concrete_class_with_abstract_member
// ignore_for_file: type_argument_not_matching_bounds
// ignore_for_file: missing_required_argument
// ignore_for_file: undefined_named_parameter
// ignore_for_file: argument_type_not_assignable
// ignore_for_file: invalid_constructor_name
// ignore_for_file: super_formal_parameter_without_associated_named
// ignore_for_file: undefined_annotation, creation_with_non_type
// ignore_for_file: invalid_factory_name_not_a_class
// ignore_for_file: invalid_reference_to_this
// ignore_for_file: expected_class_member
// ignore_for_file: body_might_complete_normally
// ignore_for_file: not_initialized_non_nullable_instance_field
// ignore_for_file: unchecked_use_of_nullable_value
// ignore_for_file: return_of_invalid_type
// ignore_for_file: use_of_void_result
// ignore_for_file: missing_function_body
// ignore_for_file: extra_positional_arguments
// ignore_for_file: not_enough_positional_arguments
// ignore_for_file: unused_label
// ignore_for_file: unused_element_parameter
// ignore_for_file: non_type_as_type_argument
// ignore_for_file: expected_identifier_but_got_keyword
// ignore_for_file: expected_token, missing_identifier
// ignore_for_file: unexpected_token
// ignore_for_file: duplicate_definition
// ignore_for_file: override_on_non_overriding_member
// ignore_for_file: extends_non_class
// ignore_for_file: no_default_super_constructor
// ignore_for_file: extra_positional_arguments_could_be_named
// ignore_for_file: missing_function_parameters
// ignore_for_file: invalid_annotation, invalid_assignment
// ignore_for_file: expected_executable
// ignore_for_file: named_parameter_outside_group
// ignore_for_file: obsolete_colon_for_default_value
// ignore_for_file: referenced_before_declaration
// ignore_for_file: await_in_wrong_context
// ignore_for_file: non_type_in_catch_clause
// ignore_for_file: could_not_infer
// ignore_for_file: uri_does_not_exist
// ignore_for_file: const_method
// ignore_for_file: redirect_to_non_class
// ignore_for_file: unused_catch_clause
// ignore_for_file: type_test_with_undefined_name
// ignore_for_file: undefined_identifier, undefined_function
// ignore_for_file: undefined_method, undefined_getter
// ignore_for_file: undefined_setter, undefined_class
// ignore_for_file: undefined_super_member
// ignore_for_file: extraneous_modifier
// ignore_for_file: experiment_not_enabled
// ignore_for_file: missing_const_final_var_or_type
// ignore_for_file: undefined_operator, dead_code
// ignore_for_file: invalid_override
// ignore_for_file: not_initialized_non_nullable_variable
// ignore_for_file: list_element_type_not_assignable
// ignore_for_file: assignment_to_final
// ignore_for_file: equal_elements_in_set
// ignore_for_file: prefix_shadowed_by_local_declaration
// ignore_for_file: const_initialized_with_non_constant_value
// ignore_for_file: non_constant_list_element
// ignore_for_file: missing_statement
// ignore_for_file: unnecessary_cast, unnecessary_null_comparison
// ignore_for_file: unnecessary_type_check
// ignore_for_file: invalid_super_formal_parameter_location
// ignore_for_file: assignment_to_type
// ignore_for_file: instance_member_access_from_factory
// ignore_for_file: field_initializer_not_assignable
// ignore_for_file: constant_pattern_with_non_constant_expression
// ignore_for_file: undefined_identifier_await, cast_to_non_type
// ignore_for_file: read_potentially_unassigned_final
// ignore_for_file: mixin_with_non_class_superclass
// ignore_for_file: instantiate_abstract_class
// ignore_for_file: dead_code_on_catch_subtype, unreachable_switch_case
// ignore_for_file: new_with_undefined_constructor
// ignore_for_file: assignment_to_final_local
// ignore_for_file: late_final_local_already_assigned
// ignore_for_file: missing_default_value_for_parameter
// ignore_for_file: non_bool_condition
// ignore_for_file: non_exhaustive_switch_expression
// ignore_for_file: illegal_async_return_type
// ignore_for_file: type_test_with_non_type
// ignore_for_file: invocation_of_non_function_expression
// ignore_for_file: return_of_invalid_type_from_closure
// ignore_for_file: wrong_number_of_type_arguments_constructor
// ignore_for_file: definitely_unassigned_late_local_variable
// ignore_for_file: static_access_to_instance_member
// ignore_for_file: const_with_undefined_constructor
// ignore_for_file: abstract_super_member_reference
// ignore_for_file: equal_keys_in_map, unused_catch_stack
// ignore_for_file: non_constant_default_value, not_a_type
// Test fixture for: avoid_skipped_tests
// Source: lib\src\rules\testing\test_rules.dart

import 'package:saropa_lints_example/flutter_mocks.dart';

// BAD: Should trigger avoid_skipped_tests — skip: true on test() disables
// the test entirely while the suite still reports a green CI run.
// expect_lint: avoid_skipped_tests
void _badSkippedTestBoolean() {
  test(
    'computes total',
    () {
      expect(1, equals(1));
    },
    skip: true, // LINT
  );
}

// BAD: Should trigger avoid_skipped_tests — a string reason still disables
// the test; the reason documents intent but does not run any code.
// expect_lint: avoid_skipped_tests
void _badSkippedTestReason() {
  test(
    'computes total',
    () {
      expect(1, equals(1));
    },
    skip: 'flaky on CI', // LINT
  );
}

// BAD: Should trigger avoid_skipped_tests — skip: true on group() disables
// every test nested inside the group, not just one test case.
// expect_lint: avoid_skipped_tests
void _badSkippedGroup() {
  group(
    'checkout flow',
    () {
      test('adds item', () {
        expect(1, equals(1));
      });
    },
    skip: true, // LINT
  );
}

// GOOD: Should NOT trigger avoid_skipped_tests — no skip argument at all.
void _goodTest() {
  test('computes total', () {
    expect(1, equals(1));
  });
}

const bool _screenshotsEnabled = bool.fromEnvironment('SCREENSHOTS');

// GOOD: Should NOT trigger avoid_skipped_tests — opt-in gate driven by a
// --dart-define flag via a const; the test runs when the flag is supplied.
void _goodEnvGatedSkipViaConst() {
  test('renders golden', () {}, skip: !_screenshotsEnabled);
}

// GOOD: Should NOT trigger avoid_skipped_tests — inline fromEnvironment gate.
void _goodEnvGatedSkipInline() {
  test(
    'renders golden',
    () {},
    skip: !const bool.fromEnvironment('SCREENSHOTS'),
  );
}

// GOOD: Should NOT trigger avoid_skipped_tests — skip explicitly disabled.
void _goodTestExplicitlyNotSkipped() {
  test('computes total', () {
    expect(1, equals(1));
  }, skip: false);
}

// GOOD: Should NOT trigger avoid_skipped_tests — Platform.environment gate.
void _goodEnvGatedSkipPlatform() {
  test('renders golden', () {}, skip: Platform.environment['CI'] == null);
}

// GOOD: Should NOT trigger avoid_skipped_tests — host check; the test still
// runs on every other operating system.
void _goodHostGatedSkip() {
  test('renders golden', () {}, skip: Platform.isWindows);
}

bool _isUnsupportedHost() {
  if (Platform.isWindows) return false;
  return Platform.operatingSystem == 'fuchsia';
}

// GOOD: Should NOT trigger avoid_skipped_tests — the host check lives in a
// same-file helper and the reason string applies only when it holds.
void _goodHostGatedSkipViaHelper() {
  test(
    'renders golden',
    () {},
    skip: _isUnsupportedHost() ? 'unsupported host' : false,
  );
}

String? _alwaysSkipReason() => 'flaky';

// BAD: Should trigger avoid_skipped_tests — a helper with no environment or
// host check disables the test everywhere.
// expect_lint: avoid_skipped_tests
void _badSkippedViaHelper() {
  test('computes total', () {}, skip: _alwaysSkipReason()); // LINT
}

// BAD: Should trigger avoid_skipped_tests — a same-named local that is NOT
// env-derived must not be exempted by an unrelated env const elsewhere.
// expect_lint: avoid_skipped_tests
void _badSkippedViaPlainLocal() {
  const bool _screenshotsEnabled = true;
  test('computes total', () {}, skip: _screenshotsEnabled); // LINT
}

// BAD: Should trigger avoid_skipped_tests — `true || ...` is always true, so
// the host check never decides anything.
// expect_lint: avoid_skipped_tests
void _badAlwaysTrueDisjunction() {
  test('computes total', () {}, skip: true || Platform.isWindows); // LINT
}

// BAD: Should trigger avoid_skipped_tests — a host tautology skips on every
// host.
// expect_lint: avoid_skipped_tests
void _badHostTautology() {
  test(
    'computes total',
    () {},
    skip: Platform.isWindows || !Platform.isWindows, // LINT
  );
}

// BAD: Should trigger avoid_skipped_tests — the host only appears inside the
// reason string; the skip is unconditional.
// expect_lint: avoid_skipped_tests
void _badHostInReason() {
  test(
    'computes total',
    () {},
    skip: 'flaky on ${Platform.operatingSystem}', // LINT
  );
}

// BAD: Should trigger avoid_skipped_tests — both branches are reasons, so
// every host skips.
// expect_lint: avoid_skipped_tests
void _badHostPicksReason() {
  test('computes total', () {}, skip: Platform.isWindows ? 'a' : 'b'); // LINT
}

// BAD: Should trigger avoid_skipped_tests — the fallback is always a reason.
// expect_lint: avoid_skipped_tests
void _badEnvWithFallback() {
  test(
    'computes total',
    () {},
    skip: Platform.environment['X'] ?? 'always', // LINT
  );
}

bool _readsHostAlwaysTrue() {
  print(Platform.operatingSystem);
  return true;
}

// BAD: Should trigger avoid_skipped_tests — the helper reads the host but
// returns true everywhere.
// expect_lint: avoid_skipped_tests
void _badHelperIgnoresHost() {
  test('computes total', () {}, skip: _readsHostAlwaysTrue()); // LINT
}

final bool _onWindows = Platform.isWindows;

// GOOD: Should NOT trigger avoid_skipped_tests — a final host check is as
// fixed as a const.
void _goodFinalHostGate() {
  test('renders golden', () {}, skip: _onWindows);
}

// GOOD: Should NOT trigger avoid_skipped_tests — the reason applies on one
// host only; elsewhere the skip is null and the test runs.
void _goodHostReasonOrNull() {
  test(
    'renders golden',
    () {},
    skip: Platform.isWindows ? 'no symlinks on Windows' : null,
  );
}

const String _mode = String.fromEnvironment('MODE');

// GOOD: Should NOT trigger avoid_skipped_tests — a fromEnvironment value held
// in a const decides the skip through a comparison.
void _goodComparedEnvConst() {
  test('renders golden', () {}, skip: _mode != 'full');
}

String? _symlinkSkipReason() {
  if (Platform.isWindows) return 'no symlinks on Windows';
  return null;
}

// GOOD: Should NOT trigger avoid_skipped_tests — a guard-clause helper falls
// through to null on every host but Windows.
void _goodGuardClauseHelper() {
  test('follows symlinks', () {}, skip: _symlinkSkipReason());
}

const bool _onCi = bool.fromEnvironment('CI');

// GOOD: Should NOT trigger avoid_skipped_tests — two different conjunctions
// sharing a flag can both be false; this is not a tautology.
void _goodConjunctionsSharingFlag() {
  test(
    'renders golden',
    () {},
    skip: (Platform.isWindows && _onCi) || (Platform.isMacOS && _onCi),
  );
}

bool _contradictoryGuard() {
  if (Platform.isWindows && !Platform.isWindows) return false;
  return true;
}

// BAD: Should trigger avoid_skipped_tests — the guard condition can never
// hold, so the helper returns true on every host.
// expect_lint: avoid_skipped_tests
void _badContradictoryGuard() {
  test('computes total', () {}, skip: _contradictoryGuard()); // LINT
}

// GOOD: Should NOT trigger avoid_skipped_tests — a null assertion on an
// environment lookup leaves it environment-decided.
void _goodNullAssertedLookup() {
  test(
    'uploads artifacts',
    () {},
    skip: Platform.environment['TOKEN']!.isEmpty,
  );
}
