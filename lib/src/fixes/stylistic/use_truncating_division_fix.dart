// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/precedence.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_guard_utils_qf3.dart';

/// Quick fix: `(a / b).toInt()` becomes `a ~/ b`.
class UseTruncatingDivisionFix extends SaropaFixProducer {
  UseTruncatingDivisionFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.useTruncatingDivision',
    50,
    "Replace with '~/'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<MethodInvocation>();
    if (node == null || node.methodName.name != 'toInt') return;
    // `?.` and cascades have no direct `~/` spelling.
    if (node.operator?.type != TokenType.PERIOD) return;
    Expression? division = node.target;
    while (division is ParenthesizedExpression) {
      division = division.expression;
    }
    if (division is! BinaryExpression) return;
    if (division.operator.type != TokenType.SLASH) return;
    // Custom `/` operators need not declare `~/`; only core numbers do.
    if (!_isNumber(division.leftOperand.staticType)) return;
    if (!_isNumber(division.rightOperand.staticType)) return;
    if (hasInnerComment(node)) return;

    // The operands already bind at multiplicative level, so reuse their text.
    final left = utils.getNodeText(division.leftOperand);
    final right = utils.getNodeText(division.rightOperand);
    final result = '$left ~/ $right';
    final wrap = needsParentheses(node, Precedence.multiplicative);
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        wrap ? '($result)' : result,
      );
    });
  }

  static bool _isNumber(DartType? type) =>
      type != null &&
      type.nullabilitySuffix == NullabilitySuffix.none &&
      (type.isDartCoreInt || type.isDartCoreDouble || type.isDartCoreNum);
}
