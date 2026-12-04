/// Proof that a `.length` comparison checks a size the library itself fixed,
/// for `avoid_assert_in_production`.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';

import 'same_unit_declaration_utils.dart';

/// Whether [condition] compares a constant with the length of a list that is
/// built by a list literal in this file. Such an assert restates a developer
/// invariant; no runtime input can change the outcome. Parameters and values
/// from other files are never accepted.
bool comparesLibraryFixedLength(Expression condition) {
  final Expression expr = condition.unParenthesized;
  if (expr is! BinaryExpression) return false;
  const Set<TokenType> comparisons = <TokenType>{
    TokenType.EQ_EQ,
    TokenType.BANG_EQ,
    TokenType.LT,
    TokenType.LT_EQ,
    TokenType.GT,
    TokenType.GT_EQ,
  };
  if (!comparisons.contains(expr.operator.type)) return false;
  // The constant may be written on either side.
  return (_isFixedLength(expr.leftOperand) && _isConstant(expr.rightOperand)) ||
      (_isFixedLength(expr.rightOperand) && _isConstant(expr.leftOperand));
}

/// An integer literal or a read of a `const` variable.
bool _isConstant(Expression expr) {
  final Expression value = expr.unParenthesized;
  if (value is IntegerLiteral) return true;
  if (value is! SimpleIdentifier) return false;
  final Element? element = value.element;
  if (element is LocalVariableElement) return element.isConst;
  return element is GetterElement && element.variable.isConst;
}

/// Whether [expr] is `x.length` where `x` is a fixed-shape list.
bool _isFixedLength(Expression expr) {
  final Expression read = expr.unParenthesized;
  if (read is! PrefixedIdentifier || read.identifier.name != 'length') {
    return false;
  }
  final Element? element = read.prefix.element;
  Element? variable;
  if (element is LocalVariableElement && (element.isFinal || element.isConst)) {
    variable = element;
  } else if (element is GetterElement) {
    final Element stored = element.variable;
    // A public field can be read and filled by other files, so only constants
    // and private finals are trusted.
    final bool private = stored.name?.startsWith('_') ?? false;
    if (element.variable.isConst || (element.variable.isFinal && private)) {
      variable = stored.baseElement;
    }
  }
  if (variable == null) return false;
  final Expression? source = sameUnitVariable(read, variable)?.initializer;
  return source != null && _isFixedList(source);
}

/// A plain list literal, or a call to a private or local function in this
/// file that only returns plain list literals.
bool _isFixedList(Expression source) {
  final Expression value = source.unParenthesized;
  if (value is ListLiteral) return _isPlainList(value);
  if (value is! MethodInvocation) return false;
  final Element? target = value.methodName.element;
  // A public method can be overridden by another library.
  if (target is! LocalFunctionElement &&
      !(target?.name?.startsWith('_') ?? false)) {
    return false;
  }
  final FunctionBody? body = sameUnitBodyOf(value);
  if (body == null || body.isAsynchronous || body.isGenerator) return false;
  final List<Expression> results = returnedExpressions(body);
  return results.isNotEmpty &&
      results.every((Expression r) {
        final Expression result = r.unParenthesized;
        return result is ListLiteral && _isPlainList(result);
      });
}

/// Whether every element is an ordinary expression: spreads, `if`, `for` and
/// null-aware elements make the length depend on runtime data.
bool _isPlainList(ListLiteral list) =>
    list.elements.every((CollectionElement e) => e is Expression);
