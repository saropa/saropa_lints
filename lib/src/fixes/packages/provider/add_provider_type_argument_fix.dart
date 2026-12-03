// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../../native/saropa_fix.dart';

/// Quick fix: write the type argument `Provider.of` already infers.
///
/// Adds nothing when inference found no useful type (`dynamic`, `Object`) or
/// when the inferred type cannot be named in this file without a new import.
class AddProviderTypeArgumentFix extends SaropaFixProducer {
  AddProviderTypeArgumentFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.addProviderTypeArgument',
    50,
    'Add the inferred type argument',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final call = coveringNode?.thisOrAncestorOfType<MethodInvocation>();
    if (call == null || call.typeArguments != null) return;
    if (call.methodName.name != 'of') return;

    final type = call.staticType;
    // `dynamic` and `Object` mean nothing informed inference.
    if (type is! InterfaceType || type.isDartCoreObject) return;
    if (!_isWritable(type)) return;

    final text = type.getDisplayString();
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(call.methodName.end, '<$text>');
    });
  }

  /// Whether every name in [type]'s display string resolves in this file to the
  /// same declaration. Function, record, and invalid types are rejected.
  bool _isWritable(DartType type) {
    // Type parameters are in scope wherever inference produced them.
    if (type is DynamicType || type is VoidType || type is TypeParameterType) {
      return true;
    }
    if (type is! InterfaceType) return false;
    final name = type.element.name;
    if (name == null) return false;
    final found = unitResult.libraryFragment.scope.lookup(name).getter;
    return found == type.element && type.typeArguments.every(_isWritable);
  }
}
