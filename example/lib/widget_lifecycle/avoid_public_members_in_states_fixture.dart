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
// Test fixture for: avoid_public_members_in_states
// Source: lib\src\rules\widget\widget_lifecycle_rules.dart

import 'package:saropa_lints_example/flutter_mocks.dart';

// BAD: public field and public method declared directly on State — both
// are reachable from external code via GlobalKey<_BadCounterState>(),
// bypassing the widget's constructor API.
class _BadCounterState extends State<MyWidget> {
  // expect_lint: avoid_public_members_in_states
  int count = 0;

  // expect_lint: avoid_public_members_in_states
  void increment() {
    setState(() => count++);
  }

  @override
  Widget build(BuildContext context) => Text('$count');
}

// GOOD: private field and private method — only this State can touch them,
// so the widget's public surface stays limited to its constructor.
class _GoodCounterState extends State<MyWidget> {
  int _count = 0;

  void _increment() {
    setState(() => _count++);
  }

  @override
  Widget build(BuildContext context) => Text('$_count');
}

// GOOD: framework-required lifecycle overrides stay public because the
// State contract itself mandates their visibility — not a design choice
// the author made, so flagging them would fire on unavoidable code.
class _GoodLifecycleState extends State<MyWidget> {
  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  void didUpdateWidget(MyWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
  }

  @override
  Widget build(BuildContext context) => Text('static');
}

// GOOD: a static field is part of the class namespace, not instance state
// reachable via a GlobalKey, so it is out of scope for this rule.
class _GoodStaticFieldState extends State<MyWidget> {
  static int sharedCount = 0;

  @override
  Widget build(BuildContext context) => Text('$sharedCount');
}

// GOOD: @visibleForTesting / @protected mark a deliberate, narrow public
// surface (test harness access) rather than an accidental leak of state.
class _GoodTestHookState extends State<MyWidget> {
  @visibleForTesting
  void debugReset() {}

  @protected
  void extensionHook() {}

  @override
  Widget build(BuildContext context) => Text('hooked');
}

// GOOD: WidgetsBindingObserver's callback methods are mandated by the
// mixin's public contract, exactly like State's own lifecycle methods —
// the framework calls them by exact public name, so a private rename
// would silently stop the callback from firing with no compile error.
class _GoodObserverState extends State<MyWidget> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {}

  @override
  void didChangeLocales(List<Locale>? locales) {}

  @override
  void didChangeMetrics() {}

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// GOOD: AutomaticKeepAliveClientMixin.wantKeepAlive is a getter, not a
// method, but its public spelling is equally mandated by the mixin's
// contract — the framework reads it directly, so this must not be flagged
// even though `_checkMethod` sees a getter as a MethodDeclaration.
class _GoodKeepAliveState extends State<MyWidget>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return const SizedBox.shrink();
  }
}

// GOOD: RouteAware and WidgetsBindingObserver are abstract classes with no
// state, so `implements` is just as valid as `with` for them — Flutter's
// own samples use both spellings interchangeably. The exemption must not
// depend on which clause the author chose.
class _GoodImplementsObserverState extends State<MyWidget>
    implements RouteAware {
  @override
  void didPush() {}

  @override
  void didPop() {}

  @override
  void didPushNext() {}

  @override
  void didPopNext() {}

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// BAD: a public method that merely happens to share a mixin-related class
// but is not part of the mixed-in interface's contract must still be
// flagged — the exemption is scoped to the mixin's own callback names,
// not to every method on a class that mixes in a framework interface.
class _BadObserverExtraMethodState extends State<MyWidget>
    with WidgetsBindingObserver {
  // expect_lint: avoid_public_members_in_states
  void refreshFromObserver() {}

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {}

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// GOOD: an @override member that implements a user-defined mixin's abstract
// hook must not fire — its public name and visibility are dictated by the
// mixin contract, so the author cannot make it private. Previously only
// Flutter-SDK supertypes were exempt, so this same-package mixin case was a
// false positive.
mixin PaletteAnimationMixin<T extends StatefulWidget> on State<T> {
  AnimationController get paletteController;
}

class _GoodUserMixinOverrideState extends State<MyWidget>
    with PaletteAnimationMixin<MyWidget> {
  late final AnimationController _c;

  @override
  AnimationController get paletteController => _c;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// GOOD: an @override FIELD that implements a mixin's abstract getter (or
// getter/setter pair) is forced public by that contract, exactly like the
// explicit getter above.
mixin PagingMixin<T extends StatefulWidget> on State<T> {
  ScrollController get scrollController;
  int get page;
  set page(int value);
}

class _GoodFieldOverrideState extends State<MyWidget>
    with PagingMixin<MyWidget> {
  @override
  final ScrollController scrollController = ScrollController();

  @override
  int page = 0;

  // BAD: not an override, so nothing forces it to be public.
  // expect_lint: avoid_public_members_in_states
  int counter = 0;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// BAD: overriding a member of an app-defined State base class is still an
// author-controlled public surface, for fields as well as methods.
abstract class _TotalBaseState extends State<MyWidget> {
  // expect_lint: avoid_public_members_in_states
  int get total;
}

class _BadBaseFieldOverrideState extends _TotalBaseState {
  @override
  // expect_lint: avoid_public_members_in_states
  final int total = 0;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// BAD: a public member that is NOT an @override is still flagged, even on a
// class that mixes in a user-defined mixin.
class _BadUserMixinExtraState extends State<MyWidget>
    with PaletteAnimationMixin<MyWidget> {
  late final AnimationController _c;

  @override
  AnimationController get paletteController => _c;

  // expect_lint: avoid_public_members_in_states
  void leak() {}

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// GOOD (not reproducible here: needs a State base from another package): an
// `@override` of a member declared by a State subclass from a different
// package, e.g. `_S extends PopupMenuItemState<void, W>` from
// `package:material_ui/material_ui.dart` overriding `handleTap()`, must NOT
// be reported. The rule exempts any declarer outside the analyzed class's own
// package; same-package bases (_TotalBaseState above) remain BAD.
