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
// Test fixture for: prefer_spread_over_addall
// Source: lib\src\rules\stylistic_null_collection_rules.dart

import 'dart:collection';

import 'package:saropa_lints_example/flutter_mocks.dart';

// BAD: addAll on a named List receiver has a spread equivalent.
void _badList() {
  final List<int> someList = [1, 2];
  // expect_lint: prefer_spread_over_addall
  someList.addAll([3, 4]);
}

// BAD: addAll on a Set receiver.
void _badSet() {
  final Set<int> s = {1, 2};
  // expect_lint: prefer_spread_over_addall
  s.addAll({3, 4});
}

// BAD: cascade onto a fresh list literal — realTarget resolves the receiver.
void _badCascade() {
  // expect_lint: prefer_spread_over_addall
  final List<int> built = <int>[]..addAll([3, 4]);
}

// GOOD: in-place mutation of `this` (no receiver) — spread cannot mutate `this`.
extension _UniqueInPlace<T> on List<T> {
  void replaceAllWith(List<T> items) {
    clear();
    addAll(items);
  }
}

// GOOD: unrelated user-defined addAll on a non-collection type.
class _Bag {
  void addAll(List<int> items) {}
}

void _goodUnrelated() {
  final _Bag bag = _Bag();
  bag.addAll([1, 2]);
}

// BAD: Queue.addAll on a named receiver (positive control for collection coverage).
void _badQueue() {
  final Queue<int> q = Queue<int>();
  // expect_lint: prefer_spread_over_addall
  q.addAll([1, 2]);
}

// GOOD: append into a final field — nothing to reassign, identity is shared.
class _ErrorBag {
  final List<String> _items = <String>[];

  void addAll(Iterable<String> more) => _items.addAll(more);
}

// GOOD: non-final field receiver is still shared state.
class _Holder {
  List<int> items = <int>[];

  void load(List<int> more) {
    items.addAll(more);
  }
}

// GOOD: parameter — the caller observes the in-place mutation.
void _goodOutParameter(List<int> out) {
  out.addAll([1, 2]);
}

// GOOD: work stack drained and refilled by the same loop.
List<int> _goodWorkList(int root, List<int> Function(int) children) {
  final List<int> seen = <int>[];
  final List<int> stack = <int>[root];
  while (stack.isNotEmpty) {
    final int node = stack.removeLast();
    seen.add(node);
    stack.addAll(children(node));
  }
  return seen;
}

// BAD: pure loop accumulator — [for (final r in rows) ...r] is equivalent.
List<int> _badFlatten(List<List<int>> rows) {
  final List<int> out = <int>[];
  for (final List<int> r in rows) {
    // expect_lint: prefer_spread_over_addall
    out.addAll(r);
  }
  return out;
}
