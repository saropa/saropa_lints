// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_slot_utils_qf2.dart';

/// Quick fix: `Border.all(...)` to `const Border.fromBorderSide(BorderSide(...))`.
///
/// This is what `Border.all` itself builds, with the same defaults. Offered only
/// when every argument is constant, because without `const` the rewrite would
/// gain nothing.
class ReplaceBorderAllWithFromBorderSideFix extends SaropaFixProducer {
  ReplaceBorderAllWithFromBorderSideFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.replaceBorderAllWithFromBorderSide',
    50,
    'Use const Border.fromBorderSide',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode
        ?.thisOrAncestorOfType<InstanceCreationExpression>();
    if (node == null || node.keyword != null) return;
    final constructor = node.constructorName;
    if (constructor.name?.name != 'all') return;
    // An import prefix would also be needed on BorderSide; leave those alone.
    if (constructor.type.importPrefix != null) return;
    if (constructor.type.name.lexeme != 'Border') return;

    final owner = constructor.element?.enclosingElement;
    if (owner is! InterfaceElement) return;
    if (owner.getNamedConstructor('fromBorderSide')?.isConst != true) return;
    if (!isNameVisible(unitResult, 'BorderSide')) return;

    final list = node.argumentList;
    final constant = list.arguments.every(
      (a) => a is NamedArgument && isConstantExpression(a.argumentExpression),
    );
    if (!constant) return;

    // Reuse the original parenthesized text to keep layout and comments.
    final arguments = unitResult.content.substring(list.offset, list.end);
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        'const Border.fromBorderSide(BorderSide$arguments)',
      );
    });
  }
}
