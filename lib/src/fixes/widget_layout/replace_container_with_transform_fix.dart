// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_slot_utils_qf2.dart';

/// Quick fix: replace a transform-only `Container` with `Transform`.
///
/// Requires both `transform` and `child` to be non-null: `Transform` demands a
/// matrix, and a childless Container sizes itself differently.
class ReplaceContainerWithTransformFix extends SaropaFixProducer {
  ReplaceContainerWithTransformFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.replaceContainerWithTransform',
    50,
    'Replace with Transform',
  );

  /// The only arguments both constructors share with identical meaning.
  static const Set<String> _allowed = <String>{'key', 'transform', 'child'};

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode
        ?.thisOrAncestorOfType<InstanceCreationExpression>();
    if (node == null) return;
    final type = node.constructorName.type;
    // A prefixed `m.Container` would need to know where Transform comes from.
    if (type.importPrefix != null || type.name.lexeme != 'Container') return;
    final created = node.staticType;
    if (created is! InterfaceType) return;
    if (!created.element.library.uri.toString().startsWith(
      'package:flutter/',
    )) {
      return;
    }

    final named = <String, Expression>{};
    for (final argument in node.argumentList.arguments) {
      if (argument is! NamedArgument) return;
      if (!_allowed.contains(argument.name.lexeme)) return;
      named[argument.name.lexeme] = argument.argumentExpression;
    }
    if (!_isNonNull(named['transform']) || !_isNonNull(named['child'])) return;
    // The expression's type changes, so the slot must accept any widget.
    if (!acceptsAnyWidget(declaredSlotType(node))) return;
    if (!isNameVisible(unitResult, 'Transform')) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(type.name.offset, type.name.length),
        'Transform',
      );
    });
  }

  /// Whether [value] is present and statically non-nullable.
  bool _isNonNull(Expression? value) {
    final type = value?.staticType;
    return type is InterfaceType && typeSystem.isNonNullable(type);
  }
}
