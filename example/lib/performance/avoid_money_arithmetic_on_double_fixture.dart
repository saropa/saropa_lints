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
// Test fixture for: avoid_money_arithmetic_on_double
// Source: lib\src\rules\performance_rules.dart

import 'package:saropa_lints_example/flutter_mocks.dart';

// BAD: Should trigger avoid_money_arithmetic_on_double
// expect_lint: avoid_money_arithmetic_on_double
double _bad813_total = price * quantity; // 0.1 + 0.2 != 0.3
double discount = amount * 0.15; // Rounding errors compound

// GOOD: Should NOT trigger avoid_money_arithmetic_on_double
int _good813_totalCents = priceCents * quantity;
Decimal total = Decimal.parse('10.00') * quantity;

// GOOD: Non-financial "*Rate" identifiers should not be treated as money.
double frameRate = 60.0;
double sampleRate = 44.1;
double heartRate = 72.0;
double growthRate = 1.05;
double flatRate = 2.0;
double tailRate = 0.5;

double _good813_frameCalc = frames / frameRate;
double _good813_sampleCalc = samples / sampleRate;
double _good813_heartCalc = beats * heartRate;
double _good813_growthCalc = baseValue * growthRate;
double _good813_flatCalc = inputValue * flatRate;
double _good813_tailCalc = remaining * tailRate;

// BAD: Financially qualified rates should still trigger.
// expect_lint: avoid_money_arithmetic_on_double
double taxRate = 0.08;
double feeRate = 0.02;
double _bad813_taxCalc = amount * taxRate;
double _bad813_feeCalc = amount * feeRate;

// GOOD: Non-financial "*Total" aggregates (trailing "total") are pixel/geometry
// sums, not money. `total` is a weak word and must not flag on its own.
double trailingTotal = 100.0;
double widthTotal = 0;
double heightTotal = 0;
double angleTotal = 0;
double animValue = 0.5;
double scale = 2.0;
double delta = 1.0;

double _good813_revealCalc = trailingTotal * animValue;
double _good813_widthCalc = widthTotal * scale;
double _good813_heightCalc = heightTotal / 2.0;
double _good813_angleCalc = angleTotal + delta;

// GOOD: A single-word total is no longer flagged — this pins the accepted
// trade-off (cartTotal/orderTotal/grandTotal need a paired money word to fire).
double cartTotal = 50.0;
double _good813_cartCalc = cartTotal * 1.0;

// BAD: "total" paired with a real money word stays financial via the
// two-money-word path (regression guard for totalPrice / invoiceTotal).
// expect_lint: avoid_money_arithmetic_on_double
double totalPrice = 9.99;
double invoiceTotal = 100.0;
double _bad813_totalPriceCalc = totalPrice * quantity;
double _bad813_invoiceTotalCalc = invoiceTotal - discount;

// GOOD: A bare "amount" is a generic magnitude (color/animation helpers) when
// nothing else in the expression or receiving name is financial.
double darken(double lightness, double amount) =>
    (lightness - amount).clamp(0.0, 1.0);
double lighten(double lightness, double amount) =>
    (lightness + amount).clamp(0.0, 1.0);
double lerpBy(double a, double b, double amount) => a + (b - a) * amount;

// BAD: A bare "amount" with a money word beside it, or receiving the result.
// expect_lint: avoid_money_arithmetic_on_double
double _bad813_owed(double amount, double fee) => amount + fee;
// expect_lint: avoid_money_arithmetic_on_double
double _bad813_withTax(double amount, double taxRate) => amount * (1 + taxRate);
// expect_lint: avoid_money_arithmetic_on_double
double _bad813_fee(double amount) => amount * 0.029;
// expect_lint: avoid_money_arithmetic_on_double
double _bad813_net(double paymentAmount, double k) => paymentAmount - k;
