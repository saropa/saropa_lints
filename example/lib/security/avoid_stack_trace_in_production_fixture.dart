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
// Test fixture for: avoid_stack_trace_in_production
// Source: lib\src\rules\security_rules.dart

import 'dart:developer' as developer;

import 'package:saropa_lints_example/flutter_mocks.dart';

const kDebugMode = true;
const kReleaseMode = false;
final context = BuildContext();

// ============================================================================
// BAD: Should trigger avoid_stack_trace_in_production
// ============================================================================

// expect_lint: avoid_stack_trace_in_production
void _bad1() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    print(stackTrace); // Leaks internal architecture details
  }
}

// expect_lint: avoid_stack_trace_in_production
void _bad2() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    debugPrint('Error: $stackTrace'); // Stack trace in debug output
  }
}

// expect_lint: avoid_stack_trace_in_production
void _bad3() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    log('$stackTrace'); // Stack trace in log
  }
}

// ============================================================================
// GOOD: Should NOT trigger avoid_stack_trace_in_production
// ============================================================================

// OK: Stack trace sent to crash reporter, not displayed to user
void _good1() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    // Send to crash reporter
    crashReporter.recordError(e, stackTrace);
  }
}

// OK: Stack trace guarded by kDebugMode
void _good2() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (kDebugMode) {
      print(stackTrace); // Only in debug mode
    }
  }
}

// OK: No stack trace in print
void _good3() {
  try {
    fetchData();
  } catch (e) {
    print('Something went wrong: $e');
  }
}

// OK: User-friendly error message
void _good4() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    crashReporter.recordError(e, stackTrace);
    showUserError('Something went wrong. Please try again.');
  }
}

// ============================================================================
// FALSE POSITIVES: Should NOT trigger avoid_stack_trace_in_production
// ============================================================================

// OK: Variable named stackTrace but not actually a StackTrace type
void _falsePositive1() {
  print('Processing complete');
}

// OK: Printing error message (not stack trace) in catch
void _falsePositive2() {
  try {
    fetchData();
  } catch (e) {
    print('Error occurred: $e');
  }
}

// OK: dart:developer's log() is a structured-diagnostics API (IDE /
// DevTools console) that is purpose-built to carry a stackTrace field —
// it never renders to end-user-visible UI, so it is not the leak this
// rule targets. Distinguished from the same-named local `log()` helper
// below (still flagged in `_bad3`) by the call's library URI when resolved,
// and by the import prefix when unresolved.
// See plans/history/2026.09/2026.09.05/avoid_stack_trace_in_production_false_positive_cli_tool.md
// and plans/history/2026.12/2026.12.03/avoid_stack_trace_in_production_false_positive_unresolved_developer_log.md.
void _falsePositive3() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    developer.log('Fetch failed', error: e, stackTrace: stackTrace);
  }
}

// OK: Stack trace guarded by the Dart-VM-native `dart.vm.product` flag
// directly in the `if` condition — the non-Flutter equivalent of
// `kDebugMode`, appropriate for `dart:` packages that can't depend on
// `package:flutter/foundation.dart`.
// See bugs/avoid_stack_trace_in_production_false_positive_indirect_debug_guard.md.
void _falsePositive4() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (!bool.fromEnvironment('dart.vm.product')) {
      print(stackTrace);
    }
  }
}

// OK: Same guard, but reached through a local `bool` variable rather
// than inline in the `if` condition.
void _falsePositive5() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    final bool includeTrace = !bool.fromEnvironment('dart.vm.product');
    if (includeTrace) {
      print(stackTrace);
    }
  }
}

// OK: Same guard, reached through a zero-arg local helper function call.
bool _isDebugEnvironment() =>
    !bool.fromEnvironment('dart.vm.product', defaultValue: false);

void _falsePositive6() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (_isDebugEnvironment()) {
      print(stackTrace);
    }
  }
}

// OK: The exact two-hop shape from the bug report — a local variable
// whose initializer combines an unrelated flag with a helper-function
// call that itself resolves to the `dart.vm.product` guard.
void _falsePositive7({bool includeStack = true}) {
  try {
    fetchData();
  } catch (e, stackTrace) {
    final bool includeTrace = includeStack && _isDebugEnvironment();
    if (includeTrace) {
      print(stackTrace);
    }
  }
}

// expect_lint: avoid_stack_trace_in_production
// BAD: `dart.vm.product` guard NOT negated — this actually guards for
// production (the inverse of what's intended), so the stack trace is
// genuinely reachable in every release build. The indirection fix must
// not suppress this.
void _bad4() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    final bool isProduction = bool.fromEnvironment('dart.vm.product');
    if (isProduction) {
      print(stackTrace);
    }
  }
}

// ============================================================================
// TRUE POSITIVES: sound-guard-analysis regressions
// ============================================================================
// These all look superficially like a debug guard (they mention a
// recognized debug/production check somewhere in the condition) but are
// NOT sound guards for the then-branch, and must keep firing. Confirms the
// `&&`/`||`/`!` duality fix — see
// bugs/avoid_stack_trace_in_production_false_positive_indirect_debug_guard.md
// Finish Report (2026-09-18) — doesn't treat these as "either operand /
// any substring counts".

// expect_lint: avoid_stack_trace_in_production
// BAD: negated helper call — `!isDebug()` guarantees PRODUCTION, not debug.
void _bad5() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (!_isDebugEnvironment()) {
      print(stackTrace);
    }
  }
}

// expect_lint: avoid_stack_trace_in_production
// BAD: `||` with an unguarded operand — the branch still runs outside
// debug whenever `verbose` is true, regardless of `_isDebugEnvironment()`.
void _bad6({bool verbose = false}) {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (verbose || _isDebugEnvironment()) {
      print(stackTrace);
    }
  }
}

// expect_lint: avoid_stack_trace_in_production
// BAD: local variable holding a NEGATED guard — `release` is true exactly
// when NOT in debug, so `if (release)` is the opposite of a debug guard.
void _bad7() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    final bool release = !_isDebugEnvironment();
    if (release) {
      print(stackTrace);
    }
  }
}

// expect_lint: avoid_stack_trace_in_production
// BAD: unmodeled binary operator (`!=`) — not a recognized guard shape,
// so it must stay reported rather than be assumed safe.
void _bad8({bool x = true}) {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (x != _isDebugEnvironment()) {
      print(stackTrace);
    }
  }
}

// expect_lint: avoid_stack_trace_in_production
// BAD: local variable whose initializer is `||` with an unguarded operand
// — same shape as _bad6, reached through one hop of variable indirection.
void _bad9({bool verbose = false}) {
  try {
    fetchData();
  } catch (e, stackTrace) {
    final bool show = verbose || !bool.fromEnvironment('dart.vm.product');
    if (show) {
      print(stackTrace);
    }
  }
}

// A helper whose body mentions `kDebugMode` as one arm of an `||` whose
// other arm is the (unnegated) production check — the whole expression is
// true only in production (or when `kDebugMode` is somehow false there
// too), so `isRelease()` is a production check, not a debug guard. The
// old whole-text `contains('kDebugMode')` check matched this body's
// source regardless of position; the atoms-only fix must not.
bool _isRelease() => bool.fromEnvironment('dart.vm.product') || !kDebugMode;

// expect_lint: avoid_stack_trace_in_production
// BAD: helper-call indirection to a production check, not a debug guard.
void _bad10() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (_isRelease()) {
      print(stackTrace);
    }
  }
}

// ============================================================================
// TRUE POSITIVES: reassigned-local and exact-atom-match regressions
// ============================================================================
// A second review pass caught two more soundness gaps: the initializer
// resolver trusted a mutable local's initializer even after the local was
// reassigned, and the atom check used `toSource().contains(...)`, so any
// expression that merely MENTIONS a recognized name anywhere in its text
// (not just as the whole atom) counted as a guard. See
// bugs/avoid_stack_trace_in_production_false_positive_indirect_debug_guard.md
// Finish Report Amendment (2026-09-18, V3).

// expect_lint: avoid_stack_trace_in_production
// BAD: `t` is reassigned to `true` AFTER its debug-guard initializer and
// BEFORE the `if` — the initializer no longer describes `t`'s value at
// the use site, so it must not be trusted.
void _bad11() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    var t = _isDebugEnvironment();
    t = true;
    if (t) {
      print(stackTrace);
    }
  }
}

// expect_lint: avoid_stack_trace_in_production
// BAD: same shape, but the reassignment is conditional (`if (v) t = true;`)
// — still enough to make the mutable local's initializer untrustworthy at
// the use site, regardless of whether the reassignment actually runs.
void _bad12({bool v = false}) {
  try {
    fetchData();
  } catch (e, stackTrace) {
    bool t = kDebugMode;
    if (v) {
      t = true;
    }
    if (t) {
      print(stackTrace);
    }
  }
}

bool _hide(bool b) => !b;

// expect_lint: avoid_stack_trace_in_production
// BAD: `kDebugMode` is merely an ARGUMENT to an unrelated call, not the
// condition itself — `hide(kDebugMode)` is not a recognized guard shape
// (a 1-arg call isn't followed by indirection, and the call expression
// itself doesn't match any atom). The old substring check on
// `toSource()` would have matched 'kDebugMode' anywhere in the text and
// wrongly suppressed this.
void _bad13() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (_hide(kDebugMode)) {
      print(stackTrace);
    }
  }
}

// OK: `kDebugMode == true` is recognized as equivalent to bare
// `kDebugMode` (the `== true`/`!= false`/`== false`/`!= true` comparison
// forms are modeled for a flag atom).
void _falsePositive8() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (kDebugMode == true) {
      print(stackTrace);
    }
  }
}

// OK: `kReleaseMode == false` is recognized as equivalent to
// `!kReleaseMode`.
void _falsePositive9() {
  try {
    fetchData();
  } catch (e, stackTrace) {
    if (kReleaseMode == false) {
      print(stackTrace);
    }
  }
}

// Helpers
void fetchData() {}
void showUserError(String msg) {}
void log(String msg) {}

class _CrashReporter {
  void recordError(dynamic e, dynamic st) {}
}

final crashReporter = _CrashReporter();
