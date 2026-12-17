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
// Test fixture for: move_variable_closer_to_its_usage
// Source: lib/src/rules/code_quality/code_quality_variables_rules.dart

import 'package:saropa_lints_example/flutter_mocks.dart';

// No-op helpers keep the fixtures as straight-line code without pulling in the
// example project's print(...) rules.
void _step() {}
int _compute(int seed) => seed * 2;

// BAD: the declaration sits three unrelated statements above its only use, and
// that use is a direct sibling — it can move down without changing semantics.
int _bad_movableLocal(int seed) {
  // expect_lint: move_variable_closer_to_its_usage
  final result = _compute(seed);
  _step();
  _step();
  _step();
  return result;
}

// GOOD: declared immediately before its first use.
int _good_movableLocal(int seed) {
  _step();
  _step();
  _step();
  final result = _compute(seed);
  return result;
}

// NO LINT (Defect 1): accumulator declared before the loop it must enclose.
// Its first use is inside the loop body; moving the declaration in would reset
// it every iteration.
List<int> _accumulatorBeforeLoop(List<int> input) {
  final result = <int>[];
  final scale = 2;
  final base = input.length;
  for (final value in input) {
    result.add(value * scale + base);
  }
  return result;
}

// NO LINT (Defect 2): a single multi-line initializer is not "distance" — there
// are zero intervening statements before the use, only a long own initializer.
List<int> _longOwnInitializer() {
  final out = List<int>.generate(8, (i) {
    final doubled = i * 2;
    final shifted = doubled + 1;
    return shifted > 15 ? 15 : shifted;
  });
  return out;
}

// NO LINT (Defect 3): a value read in several sibling branches must enclose them
// all; its first use is nested inside the first branch, so it is never flagged.
int _multiUseConstAcrossBranches(int mode) {
  const factor = 100;
  if (mode == 1) {
    return factor;
  }
  if (mode == 2) {
    return factor * 2;
  }
  return factor * 3;
}

class _StartupResult {
  bool driftOk = false;
  bool prefsOk = false;
  bool permsOk = false;
  bool envOk = false;
  bool cacheOk = false;
}

bool _initDrift() => true;
bool _initPrefs() => true;
bool _initPermissions() => true;
bool _initEnvOverrides() => true;
bool _warmCache() => true;

// NO LINT (Defect 4, batch-declaration grouping): five sequential loads
// followed by five assignments consuming them in the same declared order.
// The intervening siblings between each early declaration and its use are
// themselves declarations awaiting their own later use, not unrelated code —
// this reads as one deliberate "load N, then assign N" unit.
// See: plans/history/2026.08/2026.08.15/move_variable_closer_to_its_usage_false_positive_batch_declaration_grouping.md
_StartupResult _loadStartup() {
  final driftOk = _initDrift();
  final prefsOk = _initPrefs();
  final permsOk = _initPermissions();
  final envOk = _initEnvOverrides();
  final cacheOk = _warmCache();

  final result = _StartupResult();
  result.driftOk = driftOk;
  result.prefsOk = prefsOk;
  result.permsOk = permsOk;
  result.envOk = envOk;
  result.cacheOk = cacheOk;
  return result;
}

// LINT (batch-grouping carve-out must not blanket-suppress real cases): two
// declarations separated by genuinely unrelated statements, each used far
// apart and in the OPPOSITE order from how they were declared — not a
// matching load/assign batch, so both must still be flagged.
int _outOfOrderUseNotABatch(int seed) {
  // expect_lint: move_variable_closer_to_its_usage
  final first = _compute(seed);
  // expect_lint: move_variable_closer_to_its_usage
  final second = _compute(seed + 1);
  _step();
  _step();
  _step();
  _step();
  final total = second + first;
  return total;
}

// LINT (batch carve-out must not exempt dead-clutter declarations sitting
// next to a real one): three of the four declarations here are pure padding
// with no use anywhere in the function, so they are not a genuine batch —
// only `target`'s own declaration/use pair exists. `target` must still be
// flagged for the unrelated padding sitting between it and its one use.
int _unusedPaddingDeclarationsNotABatch(int seed) {
  // expect_lint: move_variable_closer_to_its_usage
  final target = _compute(seed);
  final unrelated1 = _compute(seed + 1);
  final unrelated2 = _compute(seed + 2);
  final unrelated3 = _compute(seed + 3);
  return target;
}

// NO LINT (multi-variable declaration statement inside a batch): `a` and `b`
// are declared in a single statement, both consumed by later statements in
// matching order — the group logic must treat this statement as one unit
// (excluded because at least one of its variables is genuinely consumed),
// not crash or miscount because it holds more than one declared variable.
int _multiVariableDeclarationInBatch(int seed) {
  final a = _compute(seed), b = _compute(seed + 1);
  final c = _compute(seed + 2);
  _step();
  final sum = a + b + c;
  return sum;
}

class _FakeResponse {
  int statusCode = 0;
  String? disposition;
}

Future<List<int>> _getBytes() async => <int>[1, 2, 3];

// NO LINT (Defect 5, throwing await before side-effecting statements a
// sibling catch depends on): moving this declaration down past the
// status/header writes below would let a throw from `_getBytes()` happen
// AFTER those writes ran, so the catch's response would carry a stale
// success status on an error body.
// See: bugs/move_variable_closer_to_its_usage_false_positive_throwing_await_before_header_writes.md
Future<void> _sendDatabaseFile(_FakeResponse res) async {
  try {
    final bytes = await _getBytes();
    res.statusCode = 200;
    res.disposition = 'attachment; filename="db.sqlite"';
    _step();
    _step();
    // ignore: avoid_print
    print(bytes.length);
  } catch (error) {
    res.statusCode = 500;
    res.disposition = null;
  }
}

// LINT (throwing-await guard must not over-suppress unrelated cases): same
// distance and shape as Defect 5, but the initializer has no `await`, so the
// new guard (which keys specifically on `await` as a checkable proxy for
// "can suspend and skip the rest of the block") does not apply and the
// declaration is still flagged. NOTE: this is a narrower guard than the
// hazard in principle — a synchronous call that can throw (e.g.
// `int.parse(...)`) has the same before/after-the-side-effects reordering
// risk as an `await` that can throw, but is NOT exempted here and remains a
// known, not-yet-fixed false-positive shape. See "Known remaining gap" in
// bugs history: plans/history/2026.09/2026.09.18/move_variable_closer_to_its_usage_false_positive_throwing_await_before_header_writes.md.
int _syncInitializerInTryStillFlagged(int seed) {
  try {
    // expect_lint: move_variable_closer_to_its_usage
    final result = _compute(seed);
    _step();
    _step();
    _step();
    return result;
  } catch (error) {
    return -1;
  }
}

Future<int> _write(String t) async => 1;

// GOOD: awaited write initializer in a closure block; reordering the writes
// would change behavior.
Future<int> Function() _awaitedWriteInitializerNotFlagged = () async {
  final int deleted = await _write('a');
  await _write('b');
  await _write('c');
  await _write('d');
  return deleted;
};

final Set<String> _snapStore = <String>{};
Set<String> _loadSnap() => Set<String>.of(_snapStore);
Future<void> _mutateSnap(String k) async => _snapStore.add(k);

// GOOD: snapshot of mutable state taken before awaited writes; moving it down
// would capture the post-mutation state.
Future<Set<String>> _snapshotBeforeAwaitedLoop(List<String> items) async {
  final Set<String> before = _loadSnap();
  for (final String i in items) {
    await _mutateSnap(i);
  }
  _step();
  _step();
  return _loadSnap().difference(before);
}

class _FocusNodeLike {
  bool get hasFocus => true;
  void requestFocus() {}
}

class _GoodReadBeforeSetState {
  final _FocusNodeLike node = _FocusNodeLike();
  void setState(void Function() change) => change();
  void _expand() {}
  void _log() {}

  // GOOD: focus must be read before setState rebuilds the tree.
  void toggle() {
    final bool hadFocus = node.hasFocus;
    setState(_expand);
    _log();
    _log();
    if (hadFocus) node.requestFocus();
  }
}

class _GoodBareFieldSnapshot {
  int _limit = 4;
  int get _limitView => _limit;
  int _sink = 0;
  Future<int> _load() async => 1;

  // GOOD: a bare mutable-field read is a state snapshot; awaits below can
  // change the field, so the read must stay ahead of them.
  Future<int> field() async {
    final int limit = _limit;
    _sink++;
    final int a = await _load();
    _sink++;
    final int b = await _load();
    return a + b + limit;
  }

  // GOOD: same for a bare getter.
  Future<int> getter() async {
    final int limit = _limitView;
    _sink++;
    final int a = await _load();
    _sink++;
    final int b = await _load();
    return a + b + limit;
  }
}
