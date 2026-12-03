// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_slot_utils_qf2.dart';

/// Quick fix: replace `Container(child: x)` with `x`.
///
/// A Container given only a child builds exactly that child. No fix is offered
/// when a `key` is present (it would lose the element identity), when there is
/// no non-null child (an empty Container still sizes itself), or when the
/// surrounding code does not declare that it accepts the child's type.
class UnwrapChildOnlyContainerFix extends SaropaFixProducer {
  UnwrapChildOnlyContainerFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.unwrapChildOnlyContainer',
    50,
    'Replace the Container with its child',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode
        ?.thisOrAncestorOfType<InstanceCreationExpression>();
    if (node == null) return;

    // Exactly one argument, and it must be `child:`.
    final arguments = node.argumentList.arguments;
    if (arguments.length != 1) return;
    final argument = arguments.first;
    if (argument is! NamedArgument || argument.name.lexeme != 'child') return;

    final child = argument.argumentExpression;
    final childType = child.staticType;
    // A nullable child would not be assignable where the Container was.
    if (childType is! InterfaceType) return;
    if (!typeSystem.isNonNullable(childType)) return;
    final slot = declaredSlotType(node);
    if (slot == null || !typeSystem.isAssignableTo(childType, slot)) return;
    // Only the child's text survives, so comments elsewhere would be lost.
    if (hasCommentBetween(node.beginToken, child.beginToken) ||
        hasCommentBetween(child.endToken, node.endToken)) {
      return;
    }

    final source = unitResult.content.substring(child.offset, child.end);
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(SourceRange(node.offset, node.length), source);
    });
  }
}
