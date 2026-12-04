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
      results.every((Expression e) => _isCachedValue(e, body, call));
}

/// Whether [result], returned from [body], is read from or written to a cache
/// that the code making [call] does not itself overwrite.
bool _isCachedValue(
  Expression result,
  FunctionBody body,
  MethodInvocation call,
) {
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
    return _isStored(written, body) &&
        _isOnlyRefilledOnMiss(written, body) &&
        !_callerOverwrites(call, written);
  }
  if (value is MethodInvocation) {
    return value.methodName.name == 'putIfAbsent' &&
        _isStoredMapEntryKept(value.realTarget, body);
  }
  final Element? read = _readVariable(value);
  if (!_isStored(read, body)) return false;
  // Bug fix: a bare `=> _future` accessor was accepted even when the calling
  // `build` assigns `_future = load()` right before the call, which starts new
  // work on every build exactly like calling `load()` directly.
  if (_callerOverwrites(call, read)) return false;
  // With no write here, only a pure `=> _future` accessor is accepted: a
  // helper called first could replace the field on every build.
  if (_writesTo(read, body).isEmpty) return _isBareReturn(body);
  return _isOnlyRefilledOnMiss(read, body);
}

/// Whether the member that makes [call] (usually `build`) writes [variable]
/// other than as a cache-miss refill (`??=`, or under `if (_f == null)`).
///
/// Writes inside callbacks that do not contain [call] (`onPressed: () {
/// _f = load(); }`) run on a user action, not on every build, so they are
/// left out.
bool _callerOverwrites(MethodInvocation call, Element? variable) {
  final AstNode? member = call.thisOrAncestorMatching(
    (AstNode n) => n is MethodDeclaration || n is FunctionDeclaration,
  );
  final FunctionBody? caller = switch (member) {
    MethodDeclaration() => member.body,
    FunctionDeclaration() => member.functionExpression.body,
    _ => null,
  };
  if (caller == null) return false;
  final List<AssignmentExpression> writes = _writesTo(
    variable,
    caller,
  ).where((AssignmentExpression w) => _runsWithCall(w, call, caller)).toList();
  return writes.any(
    (AssignmentExpression w) => !_isRefillOnMiss(w, variable, caller),
  );
}

/// Whether [write] runs in the same activation as [call]: every closure
/// around [write] (below [caller]) also contains [call].
bool _runsWithCall(AstNode write, AstNode call, FunctionBody caller) {
  for (
    AstNode? current = write.parent;
    current != null && !identical(current, caller);
    current = current.parent
  ) {
    if (current is FunctionExpression &&
        !(call.offset >= current.offset && call.end <= current.end)) {
      return false;
    }
  }
  return true;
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
  return _writesTo(variable, body).every(
    (AssignmentExpression write) => _isRefillOnMiss(write, variable, body),
  );
}

/// Whether [write] is `??=` or sits (inside [body]) in the then-branch of an
/// `if` that tests [variable] for `null`, so it only fills an empty cache.
bool _isRefillOnMiss(
  AssignmentExpression write,
  Element? variable,
  FunctionBody body,
) {
  if (write.operator.type == TokenType.QUESTION_QUESTION_EQ) return true;
  AstNode child = write;
  AstNode? parent = write.parent;
  while (parent != null && !identical(parent, body)) {
    if (parent is IfStatement &&
        identical(parent.thenStatement, child) &&
        (_testsForNull(parent.expression, variable) ||
            _isKeyChangeRefill(parent, variable, body))) {
      return true;
    }
    child = parent;
    parent = parent.parent;
  }
  return false;
}

/// Whether [ifStatement] tests `key != _lastKey` (a stored key other than
/// [variable]) and its then-branch stores that same key: `if (id != _lastId)
/// { _lastId = id; _future = load(id); }`.
///
/// FP fix: only `== null` guards counted as a cache miss, so a Future keyed by
/// an argument was reported even though it is rebuilt only when the key
/// changes. The branch must update the key, or the guard stays true and the
/// refill runs on every call.
bool _isKeyChangeRefill(
  IfStatement ifStatement,
  Element? variable,
  FunctionBody body,
) {
  for (final BinaryExpression test in _inequalities(ifStatement.expression)) {
    // Either side may hold the stored key; the other is the current key.
    for (final (Expression stored, Expression current)
        in <(Expression, Expression)>[
          (test.leftOperand, test.rightOperand),
          (test.rightOperand, test.leftOperand),
        ]) {
      final Element? key = _readVariable(stored.unParenthesized);
      if (key == null || key == variable || !_isStored(key, body)) continue;
      final String currentSource = current.unParenthesized.toSource();
      final bool updatesKey = _writesTo(key, body).any(
        (AssignmentExpression w) =>
            w.operator.type == TokenType.EQ &&
            _runsInBranch(w, ifStatement.thenStatement) &&
            w.rightHandSide.unParenthesized.toSource() == currentSource,
      );
      if (updatesKey) return true;
    }
  }
  return false;
}

/// Every `a != b` in [condition], alone or joined by `||` / `&&`.
Iterable<BinaryExpression> _inequalities(Expression condition) sync* {
  final Expression expr = condition.unParenthesized;
  if (expr is! BinaryExpression) return;
  final TokenType op = expr.operator.type;
  if (op == TokenType.BAR_BAR || op == TokenType.AMPERSAND_AMPERSAND) {
    yield* _inequalities(expr.leftOperand);
    yield* _inequalities(expr.rightOperand);
  } else if (op == TokenType.BANG_EQ) {
    yield expr;
  }
}

/// Whether [node] lies within [branch] and runs when the branch runs, i.e. is
/// not inside a closure there (a closure's write happens later, if ever).
bool _runsInBranch(AstNode node, AstNode branch) {
  for (
    AstNode? current = node.parent;
    current != null;
    current = current.parent
  ) {
    if (identical(current, branch)) return true;
    if (current is FunctionExpression) return false;
  }
  return false;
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
