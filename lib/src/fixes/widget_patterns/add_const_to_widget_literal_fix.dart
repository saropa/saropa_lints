// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_slot_utils_qf2.dart';

/// Quick fix: add `const` to a collection literal passed to a widget.
///
/// Offered only when every nested value is provably constant, so the rewrite
/// cannot introduce a const-evaluation error.
class AddConstToWidgetLiteralFix extends SaropaFixProducer {
  AddConstToWidgetLiteralFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.addConstToWidgetLiteral',
    50,
    "Add 'const' to the literal",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<TypedLiteral>();
    if (node == null || node.isConst) return;
    if (!_canBeConst(node)) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(node.offset, 'const ');
    });
  }

  /// Whether [literal] and everything inside it is legal in a const context.
  static bool _canBeConst(TypedLiteral literal) {
    // `const <T>[]` is illegal, whether T is written or inferred.
    if (_usesTypeParameter(literal.staticType)) return false;
    if (literal is ListLiteral) return literal.elements.every(_isConstElement);
    if (literal is! SetOrMapLiteral) return false;
    // Const sets and maps reject duplicate keys and keys with a custom `==`,
    // so only distinct int, bool, and plain string keys are accepted.
    final seen = <Object>{};
    return literal.elements.every((element) {
      final key = switch (element) {
        final MapLiteralEntry entry => entry.key,
        final Expression expression => expression,
        _ => null,
      };
      final value = _primitiveKey(key);
      if (value == null || !seen.add(value)) return false;
      return element is! MapLiteralEntry || _isConstElement(element.value);
    });
  }

  /// Whether a list element or map value can appear in a const literal.
  static bool _isConstElement(CollectionElement element) {
    if (element is! Expression) return false;
    // A nested literal without its own keyword becomes const implicitly.
    if (element is TypedLiteral && !element.isConst) {
      return _canBeConst(element);
    }
    return isConstantExpression(element);
  }

  /// The comparable value of a literal key, or null when it is not one.
  static Object? _primitiveKey(Expression? key) => switch (key) {
    IntegerLiteral() => key.value,
    BooleanLiteral() => key.value,
    SimpleStringLiteral() => key.value,
    _ => null,
  };

  /// Whether [type] mentions a type parameter anywhere in its arguments.
  static bool _usesTypeParameter(DartType? type) {
    if (type is TypeParameterType) return true;
    return type is InterfaceType && type.typeArguments.any(_usesTypeParameter);
  }
}
