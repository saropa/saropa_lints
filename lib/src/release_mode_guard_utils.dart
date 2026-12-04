/// Polarity-aware reasoning about `kReleaseMode` guards.
///
/// `kReleaseMode` guards debug-only code only when negated (or when it exits
/// early), so it cannot be matched by name the way `kDebugMode` is:
/// `if (kReleaseMode) { debugPrint(x); }` runs in release and must still be
/// reported. These predicates walk the condition's AST instead, and treat any
/// shape they do not model as proving nothing.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

/// True when every release build evaluates [condition] to TRUE.
///
/// Use for early exits (`if (condition) return;` leaves no release path
/// running) and for `else` branches (never reached in release).
bool isTrueInRelease(Expression condition) =>
    _releaseForces(condition, value: true);

/// True when every release build evaluates [condition] to FALSE.
///
/// Use for the `then` branch: it is never reached in release.
bool isFalseInRelease(Expression condition) =>
    _releaseForces(condition, value: false);

/// True when being in release forces [condition] to evaluate to [value].
bool _releaseForces(Expression condition, {required bool value}) {
  // Parentheses do not change the value.
  if (condition is ParenthesizedExpression) {
    return _releaseForces(condition.expression, value: value);
  }
  // Negation flips the value the operand has to be forced to.
  if (condition is PrefixExpression &&
      condition.operator.type == TokenType.BANG) {
    return _releaseForces(condition.operand, value: !value);
  }
  if (condition is BinaryExpression) {
    return _releaseForcesBinary(condition, value: value);
  }
  // The constant itself is true in release, and never false there.
  return value && _isReleaseModeReference(condition);
}

/// [_releaseForces] for `||`, `&&`, `==` and `!=`.
bool _releaseForcesBinary(BinaryExpression expr, {required bool value}) {
  final TokenType type = expr.operator.type;
  if (type == TokenType.BAR_BAR || type == TokenType.AMPERSAND_AMPERSAND) {
    final bool left = _releaseForces(expr.leftOperand, value: value);
    final bool right = _releaseForces(expr.rightOperand, value: value);
    // One operand settles `true || x` and `false && x`; forcing the opposite
    // result needs both operands forced.
    final bool oneIsEnough = (type == TokenType.BAR_BAR) == value;
    return oneIsEnough ? left || right : left && right;
  }
  if (type != TokenType.EQ_EQ && type != TokenType.BANG_EQ) return false;

  // Comparison with a bool literal behaves as the operand or its negation.
  final Expression leftSide = expr.leftOperand;
  final Expression rightSide = expr.rightOperand;
  final Expression operand;
  final bool literal;
  if (rightSide is BooleanLiteral) {
    operand = leftSide;
    literal = rightSide.value;
  } else if (leftSide is BooleanLiteral) {
    operand = rightSide;
    literal = leftSide.value;
  } else {
    return false;
  }
  final bool keepsPolarity = (type == TokenType.EQ_EQ) == literal;
  return _releaseForces(operand, value: keepsPolarity ? value : !value);
}

/// True for `kReleaseMode`, bare or behind an import prefix.
bool _isReleaseModeReference(Expression expr) {
  if (expr is SimpleIdentifier) return expr.name == 'kReleaseMode';
  if (expr is! PrefixedIdentifier) return false;
  if (expr.identifier.name != 'kReleaseMode') return false;
  // `config.kReleaseMode` on an ordinary object is a runtime value, so the
  // prefix has to be one the file declares on an import.
  final AstNode root = expr.root;
  return root is CompilationUnit &&
      root.directives.whereType<ImportDirective>().any(
        (ImportDirective d) => d.prefix?.name == expr.prefix.name,
      );
}
