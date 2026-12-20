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
// Test fixture for: avoid_motion_without_reduce
// Source: lib\src\rules\accessibility_rules.dart

import 'package:saropa_lints_example/flutter_mocks.dart';

final context = BuildContext();

// BAD: Should trigger avoid_motion_without_reduce
// expect_lint: avoid_motion_without_reduce
void _bad24() {
  AnimatedContainer(duration: Duration(milliseconds: 500));
}

// GOOD: Should NOT trigger avoid_motion_without_reduce
void _good24() {
  AnimatedContainer(
    duration: MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : Duration(milliseconds: 500),
  );
}

// GOOD: duration gated through a project helper (isMotionReduced).
void _goodHelper() {
  AnimatedOpacity(
    opacity: 1,
    duration: MotionPreferenceUtils.isMotionReduced(context)
        ? Duration.zero
        : Duration(milliseconds: 300),
  );
}

// GOOD: transition whose class collapses the controller via a helper.
class _HelperMotionState extends State<StatefulWidget> {
  void initState() {
    if (MotionPreferenceUtils.isMotionReduced(context)) {
      _controller.value = 1;
    }
  }

  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: child);
}

// BAD: transition in a class with no reduced-motion handling.
class _BadMotionState extends State<StatefulWidget> {
  Widget build(BuildContext context) =>
      // expect_lint: avoid_motion_without_reduce
      FadeTransition(opacity: _opacity, child: child);
}

// GOOD: controller is settled via a reduced-motion helper in the same class.
class _ToastMotionState extends State<StatefulWidget> {
  void initState() {
    toastPlayOrSettle(_controller);
  }

  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: child);
}

// BAD: reduced motion is only mentioned in a comment and `settlement` is an
// unrelated word; neither handles the preference.
class _CommentOnlyMotionState extends State<StatefulWidget> {
  // TODO: respect reduceMotion and disableAnimations here.
  int settlement = 0;

  Widget build(BuildContext context) =>
      // expect_lint: avoid_motion_without_reduce
      FadeTransition(opacity: _opacity, child: child);
}

// GOOD: gated transition in an extension method (no enclosing class).
extension _GatedFadeView on Object {
  Widget buildFade() {
    final bool off = MediaQuery.of(context).disableAnimations;
    return FadeTransition(opacity: off ? _settled : _opacity, child: child);
  }
}

// GOOD: gated transition in a mixin method.
mixin _GatedFadeMixin {
  Widget buildFade() {
    final bool off = MediaQuery.of(context).disableAnimations;
    return FadeTransition(opacity: off ? _settled : _opacity, child: child);
  }
}

// GOOD: gated transition in a top-level function.
Widget _gatedFade() {
  final bool off = MediaQuery.of(context).disableAnimations;
  return FadeTransition(opacity: off ? _settled : _opacity, child: child);
}

// BAD: ungated transition in an extension method.
extension _UngatedFadeView on Object {
  Widget buildFade() =>
      // expect_lint: avoid_motion_without_reduce
      FadeTransition(opacity: _opacity, child: child);
}

// GOOD (FP regression): early return under a reduce-motion test.
Widget _goodEarlyReturn(Widget child) {
  if (MotionPreferenceUtils.isMotionReduced(context)) return child;
  return AnimatedContainer(duration: Duration(milliseconds: 300));
}

// GOOD (FP regression): zero duration passes the child straight through.
Widget _goodZeroPassThrough(Duration duration, Widget child) {
  if (duration == Duration.zero) return child;
  return AnimatedContainer(duration: duration);
}

// BAD: the guard leaves only when motion is ALLOWED, so what follows animates
// exactly when the user asked it not to.
Widget _badInvertedGuard(Widget child) {
  if (!MotionPreferenceUtils.isMotionReduced(context)) return child;
  // expect_lint: avoid_motion_without_reduce
  return AnimatedContainer(duration: Duration(milliseconds: 300));
}

// GOOD (FP regression): a bool flag named only `reduce` gates the animation.
Widget _goodReduceFlag(bool reduce, Duration d, Widget child) {
  if (reduce) return child;
  return AnimatedContainer(duration: d);
}

// BAD: `Iterable.reduce` is a method, not the preference flag.
Widget _badIterableReduce(List<bool> bits, Duration d, Widget child) {
  if (bits.reduce((bool a, bool b) => a && b)) return child;
  // expect_lint: avoid_motion_without_reduce
  return AnimatedContainer(duration: d);
}

// GOOD (FP regression): the gated ternary is held in a `final` local.
Widget _goodLocalDuration(Widget child) {
  final bool isReduced = MediaQuery.disableAnimationsOf(context);
  final Duration fade = isReduced
      ? Duration.zero
      : Duration(milliseconds: 300);
  return AnimatedContainer(duration: fade);
}

// BAD: a `final` local holding an ungated duration.
Widget _badLocalDuration(Widget child) {
  final Duration fade = Duration(milliseconds: 300);
  // expect_lint: avoid_motion_without_reduce
  return AnimatedContainer(duration: fade);
}

// GOOD (FP regression): zero duration chosen through a local flag read from
// the preference.
Widget _goodLocalFlagZero(Widget child) {
  final bool isReduced = MediaQuery.disableAnimationsOf(context);
  return AnimatedSwitcher(
    duration: isReduced ? Duration.zero : const Duration(milliseconds: 1400),
    child: child,
  );
}

// BAD: ternary with a zero branch but nothing reads the preference.
Widget _badZeroTernaryNoPreference(bool flag, Widget child) {
  // expect_lint: avoid_motion_without_reduce
  return AnimatedSwitcher(
    duration: flag ? Duration.zero : const Duration(milliseconds: 1400),
    child: child,
  );
}

// BAD: the zero branch is taken when motion is ALLOWED, so the animation plays
// exactly when the user asked it not to.
Widget _badInvertedZeroTernary(Widget child) {
  final bool isReduced = MediaQuery.disableAnimationsOf(context);
  // expect_lint: avoid_motion_without_reduce
  return AnimatedSwitcher(
    duration: isReduced ? const Duration(milliseconds: 1400) : Duration.zero,
    child: child,
  );
}

// BAD: the preference is read, but an unrelated flag picks the zero branch.
Widget _badUnrelatedZeroFlag(bool flag, Widget child) {
  final bool isReduced = MediaQuery.disableAnimationsOf(context);
  // expect_lint: avoid_motion_without_reduce
  return AnimatedSwitcher(
    duration: flag ? Duration.zero : const Duration(milliseconds: 1400),
    child: child,
  );
}

// GOOD: negated condition with the zero on the reduced-motion side.
Widget _goodNegatedZeroTernary(Widget child) {
  final bool animate = !MediaQuery.disableAnimationsOf(context);
  return AnimatedSwitcher(
    duration: animate ? const Duration(milliseconds: 1400) : Duration.zero,
    child: child,
  );
}

// GOOD (FP regression): constant animations never move.
Widget _goodStoppedAnimation(double opacity, Widget child) =>
    FadeTransition(opacity: AlwaysStoppedAnimation<double>(opacity), child: child);

Widget _goodAlwaysComplete(Widget child) =>
    FadeTransition(opacity: kAlwaysCompleteAnimation, child: child);

// BAD: controller-driven transition still fires.
Widget _badControllerDriven(Widget child) =>
    // expect_lint: avoid_motion_without_reduce
    FadeTransition(opacity: _opacity, child: child);
