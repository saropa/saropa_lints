// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_source_guards.dart';

/// Quick fix: rewrite `if (x != null) x` in a collection literal as `?x`.
///
/// `?x` reads `x` once, so it is offered only where a second read cannot
/// differ: locals, parameters and final variables.
class UseNullAwareElementFix extends SaropaFixProducer {
  UseNullAwareElementFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.useNullAwareElement',
    50,
    'Use a null-aware element',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    // Libraries on an older language version cannot parse `?x`.
    final features = unitResult.libraryElement.featureSet;
    if (!features.isEnabled(Feature.null_aware_elements)) return;

    final node = coveringNode?.thisOrAncestorOfType<IfElement>();
    if (node == null || node.elseElement != null) return;
    if (node.caseClause != null || hasInnerComment(node)) return;
    final condition = node.expression;
    if (condition is! BinaryExpression) return;
    if (condition.operator.lexeme != '!=') return;
    if (condition.rightOperand is! NullLiteral) return;
    final checked = condition.leftOperand;
    final element = node.thenElement;
    if (checked is! SimpleIdentifier || element is! SimpleIdentifier) return;
    if (checked.name != element.name || !_isRepeatable(element.element)) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        '?${element.name}',
      );
    });
  }

  /// True when two reads of [element] always yield the same value.
  bool _isRepeatable(Element? element) {
    if (element is LocalVariableElement) return true;
    if (element is FormalParameterElement) return true;
    if (element is! GetterElement) return false;
    // A hand-written getter may compute a new value on every call.
    return element.isOriginVariable && element.variable.isFinal;
  }
}
