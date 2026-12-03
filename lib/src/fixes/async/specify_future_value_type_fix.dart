// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_guard_utils_qf3.dart';

/// Quick fix: write out the type argument `Future.value` already infers.
///
/// No fix is offered when inference yields `dynamic` or `Null`, or a type that
/// cannot be named from this library without adding an import.
class SpecifyFutureValueTypeFix extends SaropaFixProducer {
  SpecifyFutureValueTypeFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.specifyFutureValueType',
    50,
    'Add the inferred type argument',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode
        ?.thisOrAncestorOfType<InstanceCreationExpression>();
    if (node == null) return;
    final type = node.constructorName.type;
    if (type.name.lexeme != 'Future' || type.typeArguments != null) return;
    final future = node.staticType;
    if (future is! InterfaceType || !future.isDartAsyncFuture) return;
    final value = future.typeArguments.single;
    // Spelling out `dynamic` would silence the rule without adding safety.
    if (value is DynamicType || value.isDartCoreNull) return;
    final name = _spell(value);
    if (name == null) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(type.name.end, '<$name>');
    });
  }

  /// Source spelling of [type], or null if it cannot be written safely here
  /// (records, function types, type parameters, unimported or prefixed names).
  String? _spell(DartType type) {
    if (type is DynamicType) return 'dynamic';
    if (type is VoidType) return 'void';
    if (type is! InterfaceType) return null;
    final name = type.element.name;
    if (name == null || visibleElement(unitResult, name) != type.element) {
      return null;
    }
    final arguments = type.typeArguments.map(_spell).toList();
    if (arguments.contains(null)) return null;
    final generics = arguments.isEmpty ? '' : '<${arguments.join(', ')}>';
    final nullable = type.nullabilitySuffix == NullabilitySuffix.question;
    return '$name$generics${nullable ? '?' : ''}';
  }
}
