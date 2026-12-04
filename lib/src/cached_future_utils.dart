/// Proof that a method called from `build()` hands back a stored Future
/// rather than starting new work, for `avoid_future_in_build`.
///
/// Only declarations in the same compilation unit can be read, so every
/// unprovable shape returns false and keeps the diagnostic.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import 'same_unit_declaration_utils.dart';

/// Whether [call] invokes a same-file function whose every result is a cached
/// value: a stored field that is only reassigned on a cache miss, a `??=`
/// expression, or `storedMap.putIfAbsent(...)`.
bool returnsCachedFuture(MethodInvocation call) {
  // A method on another object may keep its cache on a fresh instance, so
  // only own-class, static and top-level calls are traced.
  final Expression? target = call.target;
  if (target != null &&
      target is! ThisExpression &&
      !(target is SimpleIdentifier && target.element is InterfaceElement)) {
    return false;
  }
  final FunctionBody? body = sameUnitBodyOf(call);
  // An `async` method wraps its result in a new Future on every call.
  if (body == null || body.isAsynchronous || body.isGenerator) return false;

  // A `null` result starts no work, but on its own it proves no cache.
  final List<Expression> results = returnedExpressions(
    body,
  ).where((Expression e) => e.unParenthesized is! NullLiteral).toList();
  return results.isNotEmpty &&
      results.every((Expression e) => _isCachedValue(e, body));
}

/// Whether [result], returned from [body], is read from or written to a cache.
bool _isCachedValue(Expression result, FunctionBody body) {
  Expression value = result.unParenthesized;
  // `_future!` reads the same stored value.
  if (value is PostfixExpression && value.operator.type == TokenType.BANG) {
    value = value.operand.unParenthesized;
  }
  if (value is AssignmentExpression) {
    // A plain `return _f = load();` overwrites the cache every time.
    if (value.operator.type != TokenType.QUESTION_QUESTION_EQ) return false;
    final Expression slot = value.leftHandSide;
    // `_cache[key] ??= load()` keys the cache by entry.
    if (slot is IndexExpression) {
      return _isStoredMapEntryKept(slot.realTarget, body);
    }
    final Element? written = _variableOf(value.writeElement);
    return _isStored(written, body) && _isOnlyRefilledOnMiss(written, body);
  }
  if (value is MethodInvocation) {
    return value.methodName.name == 'putIfAbsent' &&
        _isStoredMapEntryKept(value.realTarget, body);
  }
  final Element? read = _readVariable(value);
  if (!_isStored(read, body)) return false;
  // With no write here, only a pure `=> _future` accessor is accepted: a
  // helper called first could replace the field on every build.
  if (_writesTo(read, body).isEmpty) return _isBareReturn(body);
  return _isOnlyRefilledOnMiss(read, body);
}

/// Whether [target] is a stored Map that [body] does not empty before reading.
bool _isStoredMapEntryKept(Expression? target, FunctionBody body) {
  if (target == null || !_isMap(target.staticType)) return false;
  final Element? map = _readVariable(target.unParenthesized);
  if (!_isStored(map, body)) return false;
  final _CallFinder finder = _CallFinder();
  body.accept(finder);
  // An unconditional eviction forces a new entry on every call.
  return !finder.calls.any(
    (MethodInvocation c) =>
        const <String>{'clear', 'remove'}.contains(c.methodName.name) &&
        _readVariable(c.realTarget) == map &&
        c.thisOrAncestorOfType<IfStatement>() == null,
  );
}

/// Whether every write to [variable] in [body] is `??=` or sits under an `if`
/// that tests the variable for `null`.
bool _isOnlyRefilledOnMiss(Element? variable, FunctionBody body) {
  return _writesTo(variable, body).every((AssignmentExpression write) {
    if (write.operator.type == TokenType.QUESTION_QUESTION_EQ) return true;
    AstNode child = write;
    AstNode? parent = write.parent;
    while (parent != null && !identical(parent, body)) {
      if (parent is IfStatement &&
          identical(parent.thenStatement, child) &&
          _testsForNull(parent.expression, variable)) {
        return true;
      }
      child = parent;
      parent = parent.parent;
    }
    return false;
  });
}

/// Whether [condition] has a `variable == null` operand, alone or joined by
/// `||` / `&&` (for example `_f == null || key != _lastKey`).
bool _testsForNull(Expression condition, Element? variable) {
  final Expression expr = condition.unParenthesized;
  if (expr is! BinaryExpression) return false;
  final TokenType op = expr.operator.type;
  if (op == TokenType.BAR_BAR || op == TokenType.AMPERSAND_AMPERSAND) {
    return _testsForNull(expr.leftOperand, variable) ||
        _testsForNull(expr.rightOperand, variable);
  }
  return op == TokenType.EQ_EQ &&
      expr.rightOperand is NullLiteral &&
      _readVariable(expr.leftOperand) == variable;
}

/// Whether [variable] outlives the call: a field or top-level variable
/// declared in this unit. A local would be recreated on every build.
bool _isStored(Element? variable, FunctionBody body) {
  if (variable == null) return false;
  final VariableDeclaration? declaration = sameUnitVariable(body, variable);
  final AstNode? holder = declaration?.parent?.parent;
  return holder is FieldDeclaration || holder is TopLevelVariableDeclaration;
}

/// The field or top-level variable read by `x`, `this.x` or `Cls.x`.
Element? _readVariable(Expression? expr) {
  if (expr is SimpleIdentifier) return _variableOf(expr.element);
  if (expr is PrefixedIdentifier) return _variableOf(expr.identifier.element);
  if (expr is PropertyAccess && expr.target is ThisExpression) {
    return _variableOf(expr.propertyName.element);
  }
  return null;
}

/// Maps a field's getter or setter back to the variable behind it.
Element? _variableOf(Element? element) {
  if (element is GetterElement) return element.variable.baseElement;
  if (element is SetterElement) return element.variable.baseElement;
  return null;
}

/// Every assignment to [variable] inside [body], closures included.
List<AssignmentExpression> _writesTo(Element? variable, FunctionBody body) {
  final _WriteFinder finder = _WriteFinder();
  body.accept(finder);
  return finder.writes
      .where(
        (AssignmentExpression w) => _variableOf(w.writeElement) == variable,
      )
      .toList();
}

/// Whether [body] does nothing but return one expression.
bool _isBareReturn(FunctionBody body) =>
    body is ExpressionFunctionBody ||
    (body is BlockFunctionBody && body.block.statements.length == 1);

/// Whether [type] is `dart:core` Map or a subtype of it.
bool _isMap(DartType? type) =>
    type is InterfaceType &&
    <InterfaceType>[type, ...type.allSupertypes].any(
      (InterfaceType t) =>
          t.element.name == 'Map' && t.element.library.isDartCore,
    );

/// Gathers assignment expressions.
class _WriteFinder extends RecursiveAstVisitor<void> {
  final List<AssignmentExpression> writes = <AssignmentExpression>[];

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    writes.add(node);
    super.visitAssignmentExpression(node);
  }
}

/// Gathers method invocations.
class _CallFinder extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> calls = <MethodInvocation>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    calls.add(node);
    super.visitMethodInvocation(node);
  }
}
