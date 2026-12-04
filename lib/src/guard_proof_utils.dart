// ignore_for_file: depend_on_referenced_packages

/// Control-flow and data-flow proofs shared by the rules that report
/// operations which can throw: `avoid_null_assertion` (null),
/// `avoid_unsafe_collection_methods` / `avoid_unsafe_reduce` (empty) and
/// `avoid_string_substring` (too short).
///
/// Every function here answers "is this PROVEN safe". When the answer is not
/// certain it returns false, so the calling rule keeps reporting. All analysis
/// is syntactic, so it also works on unresolved ASTs.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

import 'early_exit_guard_utils.dart';

/// Source of [expr] with null-aware and null-assertion marks removed, so a
/// guard on `a?.b` and an access on `a!.b` compare equal.
String normalizeGuardTarget(Expression expr) =>
    expr.toSource().replaceAll('?', '').replaceAll('!', '');

// ---------------------------------------------------------------------------
// Preceding `.where` filters
// ---------------------------------------------------------------------------

/// One `.where((param) => condition)` filter that every element reaching a
/// later closure in the same call chain has passed.
class WhereFilter {
  /// Creates a filter record from the `where` closure's parts.
  const WhereFilter(this.parameterName, this.condition);

  /// Name of the `where` closure's single parameter.
  final String parameterName;

  /// The expression that was true for every surviving element.
  final Expression condition;
}

/// Methods whose closure receives the receiver's elements unchanged.
const Set<String> _elementConsumers = <String>{
  'map',
  'forEach',
  'expand',
  'any',
  'every',
  'where',
  'takeWhile',
  'skipWhile',
  'firstWhere',
  'lastWhere',
  'singleWhere',
};

/// Chain links that keep each surviving element as it was. Anything else
/// (`map`, `expand`, ...) may produce new elements, which ends the walk.
const Set<String> _elementPreservingCalls = <String>{
  'where',
  'toList',
  'toSet',
  'take',
  'skip',
  'takeWhile',
  'skipWhile',
};

/// The name of [closure]'s only parameter, or null when it has zero or many.
String? singleParameterName(FunctionExpression closure) {
  final List<FormalParameter>? params = closure.parameters?.parameters.toList();
  if (params == null || params.length != 1) return null;
  return params.first.name?.lexeme;
}

/// The `.where` filters that run before [closure], when [closure] is passed to
/// an element-consuming call on the same chain
/// (`xs.where((x) => ...).map(closure)`).
List<WhereFilter> precedingWhereFilters(FunctionExpression closure) {
  final AstNode? argumentList = closure.parent;
  if (argumentList is! ArgumentList) return const <WhereFilter>[];
  final AstNode? call = argumentList.parent;
  if (call is! MethodInvocation ||
      !_elementConsumers.contains(call.methodName.name)) {
    return const <WhereFilter>[];
  }

  final List<WhereFilter> filters = <WhereFilter>[];
  Expression? link = call.target;
  while (link is MethodInvocation &&
      _elementPreservingCalls.contains(link.methodName.name)) {
    final WhereFilter? filter = _filterOf(link);
    if (filter != null) filters.add(filter);
    link = link.target;
  }
  return filters;
}

/// The filter a single `where` link applies, or null when [call] is not an
/// iterable/stream `where` with an arrow closure.
WhereFilter? _filterOf(MethodInvocation call) {
  if (call.methodName.name != 'where') return null;
  // A query builder's `where` filters rows in a database and says nothing
  // about Dart values, so a resolved non-Iterable receiver is rejected.
  if (!_isIterableOrStreamOrUnresolved(call.target?.staticType)) return null;
  final List<Argument> args = call.argumentList.arguments.toList();
  if (args.length != 1) return null;
  final Argument arg = args.first;
  if (arg is! FunctionExpression) return null;
  final String? name = singleParameterName(arg);
  final FunctionBody body = arg.body;
  if (name == null || body is! ExpressionFunctionBody) return null;
  return WhereFilter(name, body.expression);
}

bool _isIterableOrStreamOrUnresolved(DartType? type) {
  if (type == null || type is InvalidType) return true;
  if (type is! InterfaceType) return false;
  return <InterfaceType>[
    type,
    ...type.allSupertypes,
  ].any((InterfaceType t) => t.isDartCoreIterable || t.isDartAsyncStream);
}

// ---------------------------------------------------------------------------
// Statically non-empty collections
// ---------------------------------------------------------------------------

/// Calls that return exactly as many elements as their receiver holds (or, for
/// `toSet`, at least one when the receiver has one).
const Set<String> _nonEmptyPreservingCalls = <String>{
  'map',
  'toList',
  'toSet',
  'cast',
};

/// True when [expr] cannot be empty: a list/set literal with only plain
/// elements, possibly passed through `map`/`toList`/`toSet`/`cast`/`reversed`.
///
/// Spread, `if` and `for` elements can contribute nothing at run time, and
/// `where`/`skip`/`take` can drop everything, so none of those qualify.
bool isStaticallyNonEmptyIterable(Expression expr) {
  if (expr is ParenthesizedExpression) {
    return isStaticallyNonEmptyIterable(expr.expression);
  }
  if (expr is ListLiteral) return _hasFixedElements(expr.elements);
  if (expr is SetOrMapLiteral) {
    return expr.isSet && _hasFixedElements(expr.elements);
  }
  if (expr is MethodInvocation &&
      _nonEmptyPreservingCalls.contains(expr.methodName.name)) {
    final Expression? target = expr.target;
    return target != null && isStaticallyNonEmptyIterable(target);
  }
  if (expr is PropertyAccess && expr.propertyName.name == 'reversed') {
    final Expression? target = expr.target;
    return target != null && isStaticallyNonEmptyIterable(target);
  }
  return false;
}

bool _hasFixedElements(List<CollectionElement> elements) =>
    elements.isNotEmpty &&
    !elements.any(
      (CollectionElement e) =>
          e is SpreadElement || e is IfElement || e is ForElement,
    );

// ---------------------------------------------------------------------------
// Null proofs
// ---------------------------------------------------------------------------

/// Predicates that are true only for a non-null receiver.
const Set<String> _truthyNonNullPredicates = <String>{
  'isNotNullOrEmpty',
  'isNotNullOrBlank',
  'isNeitherNullNorEmpty',
  'isNotListNullOrEmpty',
  'isNotNullOrZero',
  'isNotEmpty',
};

/// Predicates that are true for a null receiver, so FALSE proves non-null.
const Set<String> _falsyNullPredicates = <String>{
  'isListNullOrEmpty',
  'isNullOrEmpty',
  'isNullOrBlank',
  'isNullOrZero',
  'isEmpty',
};

/// True when knowing that [condition] evaluated to [value] proves that at
/// least one of [targets] (normalized sources) is non-null.
bool conditionImpliesNonNull(
  Expression condition,
  bool value,
  Set<String> targets,
) {
  if (condition is ParenthesizedExpression) {
    return conditionImpliesNonNull(condition.expression, value, targets);
  }
  if (condition is PrefixExpression &&
      condition.operator.type == TokenType.BANG) {
    return conditionImpliesNonNull(condition.operand, !value, targets);
  }
  if (condition is BinaryExpression) {
    return _binaryImpliesNonNull(condition, value, targets);
  }
  // A `?.` chain that produced a real bool did not short-circuit, so every
  // null-aware receiver in it was non-null.
  if (_nullAwareReceivers(condition).any(targets.contains)) return true;
  return _predicateImpliesNonNull(condition, value, targets);
}

bool _binaryImpliesNonNull(
  BinaryExpression node,
  bool value,
  Set<String> targets,
) {
  bool implies(Expression e, bool v) => conditionImpliesNonNull(e, v, targets);
  final Expression left = node.leftOperand;
  final Expression right = node.rightOperand;
  final TokenType op = node.operator.type;
  // `a && b` true means both held; false means either one may have failed, so
  // both failures must prove the fact. `||` is the mirror image.
  if (op == TokenType.AMPERSAND_AMPERSAND) {
    return value
        ? implies(left, true) || implies(right, true)
        : implies(left, false) && implies(right, false);
  }
  if (op == TokenType.BAR_BAR) {
    return value
        ? implies(left, true) && implies(right, true)
        : implies(left, false) || implies(right, false);
  }
  // `x?.isEmpty ?? true` evaluating to false (and `?? false` to true) can only
  // come from the left side, never from the fallback.
  if (op == TokenType.QUESTION_QUESTION) {
    return right is BooleanLiteral &&
        right.value != value &&
        implies(left, value);
  }
  if (op != TokenType.EQ_EQ && op != TokenType.BANG_EQ) return false;
  final bool equal = (op == TokenType.EQ_EQ) == value;
  final Expression other = left is NullLiteral ? right : left;
  if (left is NullLiteral || right is NullLiteral) {
    // Only "not equal to null" proves anything.
    if (equal) return false;
    return targets.contains(normalizeGuardTarget(other)) ||
        _nullAwareReceivers(other).any(targets.contains);
  }
  // `x?.length == 2`: equality with a non-null literal rules out null.
  if (!equal || right is! Literal) return false;
  return targets.contains(normalizeGuardTarget(left)) ||
      _nullAwareReceivers(left).any(targets.contains);
}

/// Normalized sources of every receiver reached through `?.` / `?[` in [expr].
Iterable<String> _nullAwareReceivers(Expression expr) sync* {
  Expression? current = expr;
  while (current != null) {
    Expression? next;
    bool nullAware = false;
    if (current is PropertyAccess) {
      next = current.target;
      nullAware = current.operator.type == TokenType.QUESTION_PERIOD;
    } else if (current is MethodInvocation) {
      next = current.target;
      nullAware = current.operator?.type == TokenType.QUESTION_PERIOD;
    } else if (current is IndexExpression) {
      next = current.target;
      nullAware = current.question != null;
    }
    if (nullAware && next != null) yield normalizeGuardTarget(next);
    current = next;
  }
}

/// `x.isNotNullOrEmpty`, `x.isNullOrEmpty()` and `isListNullOrEmpty(x)`.
bool _predicateImpliesNonNull(
  Expression condition,
  bool value,
  Set<String> targets,
) {
  String? name;
  Expression? subject;
  if (condition is PrefixedIdentifier) {
    name = condition.identifier.name;
    subject = condition.prefix;
  } else if (condition is PropertyAccess) {
    name = condition.propertyName.name;
    subject = condition.target;
  } else if (condition is MethodInvocation) {
    name = condition.methodName.name;
    subject = condition.target;
    final List<Argument> args = condition.argumentList.arguments.toList();
    // Top-level helper form: the tested value is the only argument.
    if (subject == null && args.length == 1 && args.first is Expression) {
      subject = args.first as Expression;
    }
  }
  if (name == null || subject == null) return false;
  final Set<String> names = value
      ? _truthyNonNullPredicates
      : _falsyNullPredicates;
  return names.contains(name) &&
      targets.contains(normalizeGuardTarget(subject));
}

/// True when control flow around [node] proves that [asserted] is non-null:
/// an enclosing condition, a preceding early-exit sibling, or an earlier
/// `.where` filter. A reassignment between the proof and [node] voids it.
bool isProvenNonNullByGuard(AstNode node, Expression asserted) {
  final String target = normalizeGuardTarget(asserted);
  // Inside the right side of `a ?? b`, `a` is known null, so a condition
  // proving "a or b is non-null" proves b.
  final Set<String> targets = <String>{target, ..._nullFallbackLefts(node)};

  AstNode child = node;
  AstNode? parent = node.parent;
  // Stop at the member boundary, not at any `Declaration`: a
  // `VariableDeclaration` (`final y = x!;`) sits between the `!` and the guard.
  while (parent != null &&
      parent is! FunctionDeclaration &&
      parent is! ClassMember) {
    if (_enclosingConditionProves(parent, child, targets)) {
      if (!_isReassigned(node, parent.offset, target)) return true;
    }
    if (parent is Block && _precedingExitProves(parent, child, node, targets)) {
      return true;
    }
    if (parent is FunctionExpression) {
      // Guards outside a closure do not cover its deferred execution; only the
      // filters that fed this closure its elements do.
      return _whereFilterProves(parent, target);
    }
    child = parent;
    parent = parent.parent;
  }
  return false;
}

Iterable<String> _nullFallbackLefts(AstNode node) sync* {
  AstNode child = node;
  AstNode? parent = node.parent;
  while (parent != null && parent is! FunctionBody) {
    if (parent is BinaryExpression &&
        parent.operator.type == TokenType.QUESTION_QUESTION &&
        identical(parent.rightOperand, child)) {
      yield normalizeGuardTarget(parent.leftOperand);
    }
    child = parent;
    parent = parent.parent;
  }
}

/// True when being in [child]'s branch of [parent] proves a target non-null.
bool _enclosingConditionProves(
  AstNode parent,
  AstNode child,
  Set<String> targets,
) {
  bool implies(Expression c, bool v) => conditionImpliesNonNull(c, v, targets);
  // `if (x case ...)` conditions are patterns, not booleans.
  if (parent is IfStatement && parent.caseClause == null) {
    if (identical(child, parent.thenStatement)) {
      return implies(parent.expression, true);
    }
    return identical(child, parent.elseStatement) &&
        implies(parent.expression, false);
  }
  if (parent is IfElement && parent.caseClause == null) {
    if (identical(child, parent.thenElement)) {
      return implies(parent.expression, true);
    }
    return identical(child, parent.elseElement) &&
        implies(parent.expression, false);
  }
  if (parent is ConditionalExpression) {
    if (identical(child, parent.thenExpression)) {
      return implies(parent.condition, true);
    }
    return identical(child, parent.elseExpression) &&
        implies(parent.condition, false);
  }
  if (parent is BinaryExpression && identical(child, parent.rightOperand)) {
    if (parent.operator.type == TokenType.AMPERSAND_AMPERSAND) {
      return implies(parent.leftOperand, true);
    }
    if (parent.operator.type == TokenType.BAR_BAR) {
      return implies(parent.leftOperand, false);
    }
  }
  return false;
}

/// `if (x == null) return;` earlier in [block].
bool _precedingExitProves(
  Block block,
  AstNode child,
  AstNode node,
  Set<String> targets,
) {
  for (final Statement stmt in block.statements) {
    if (stmt.offset >= child.offset) break;
    if (stmt is! IfStatement || stmt.caseClause != null) continue;
    if (!endsWithEarlyExit(stmt.thenStatement)) continue;
    if (!conditionImpliesNonNull(stmt.expression, false, targets)) continue;
    // `targets` may hold a `??` left side; the asserted value is the one whose
    // reassignment matters, and checking every target is the safe choice.
    if (targets.every((String t) => !_isReassigned(node, stmt.end, t))) {
      return true;
    }
  }
  return false;
}

/// `xs.where((e) => e.f != null).map((x) => x.f!)`.
bool _whereFilterProves(FunctionExpression closure, String target) {
  final String? name = singleParameterName(closure);
  if (name == null) return false;
  // Only the closure's own element (or a field read from it) was filtered.
  if (target != name && !target.startsWith('$name.')) return false;
  return precedingWhereFilters(closure).any((WhereFilter filter) {
    final String renamed =
        '${filter.parameterName}${target.substring(name.length)}';
    return conditionImpliesNonNull(filter.condition, true, <String>{renamed});
  });
}

/// True when [target] (or a prefix of it) is assigned after [from] and before
/// [node] runs. A loop that starts after [from] and contains [node] is scanned
/// whole, because a later assignment reaches the next iteration.
bool _isReassigned(AstNode node, int from, String target) {
  int to = node.offset;
  AstNode? current = node.parent;
  while (current != null && current is! FunctionBody) {
    final bool isLoop =
        current is ForStatement ||
        current is WhileStatement ||
        current is DoStatement;
    if (isLoop && current.offset >= from) to = current.end;
    current = current.parent;
  }
  final AstNode? body = node.thisOrAncestorOfType<FunctionBody>();
  if (body == null) return false;
  final _AssignmentFinder finder = _AssignmentFinder(from, to, target);
  body.accept(finder);
  return finder.found;
}

/// True when [asserted] was assigned a non-null value earlier in the same
/// block with nothing in between that could set it back to null: no `await`,
/// no call, no further assignment.
bool isAssignedNonNullBefore(AstNode node, Expression asserted) {
  final String target = normalizeGuardTarget(asserted);
  final Statement? use = node.thisOrAncestorOfType<Statement>();
  final AstNode? block = use?.parent;
  if (use == null || block is! Block) return false;
  // An `await` earlier in the using statement suspends before the `!` runs.
  if (_suspendsBefore(use, node.offset)) return false;
  final List<Statement> statements = block.statements;
  for (int i = statements.indexOf(use) - 1; i >= 0; i--) {
    final Statement stmt = statements[i];
    if (stmt is ExpressionStatement) {
      final Expression e = stmt.expression;
      if (e is AssignmentExpression &&
          normalizeGuardTarget(e.leftHandSide) == target) {
        return e.operator.type == TokenType.EQ &&
            _isNonNullValue(e.rightHandSide);
      }
    }
    final _EffectFinder effects = _EffectFinder(stmt.end);
    stmt.accept(effects);
    if (effects.awaits || effects.calls) return false;
    if (_isReassignedWithin(stmt, target)) return false;
  }
  return false;
}

bool _suspendsBefore(Statement statement, int offset) {
  final _EffectFinder effects = _EffectFinder(offset);
  statement.accept(effects);
  return effects.awaits;
}

bool _isReassignedWithin(AstNode scope, String target) {
  final _AssignmentFinder finder = _AssignmentFinder(
    scope.offset,
    scope.end,
    target,
  );
  scope.accept(finder);
  return finder.found;
}

/// A value that cannot be null: a literal or constructor call, or any
/// expression whose resolved type is non-nullable.
bool _isNonNullValue(Expression value) {
  if (value is NullLiteral) return false;
  if (value is Literal || value is InstanceCreationExpression) return true;
  return isNonNullableType(value.staticType);
}

/// True only for a resolved, concrete, non-nullable type. `dynamic`, invalid
/// types and unpromoted type parameters can all hold null.
bool isNonNullableType(DartType? type) {
  if (type is! InterfaceType) return false;
  if (type.isDartCoreNull) return false;
  return type.nullabilitySuffix == NullabilitySuffix.none;
}

/// Finds plain/compound assignments to a target inside an offset window.
class _AssignmentFinder extends RecursiveAstVisitor<void> {
  _AssignmentFinder(this.from, this.to, this.target);

  final int from;
  final int to;
  final String target;
  bool found = false;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // `??=` can only replace null with a value, so it never voids a proof. An
    // assignment still being evaluated (`x = x!.trim()`) ends past `to`.
    if (node.offset >= from &&
        node.end <= to &&
        node.operator.type != TokenType.QUESTION_QUESTION_EQ) {
      final String left = normalizeGuardTarget(node.leftHandSide);
      if (target == left ||
          target.startsWith('$left.') ||
          target.startsWith('$left[')) {
        found = true;
      }
    }
    super.visitAssignmentExpression(node);
  }
}

/// Records `await`s and calls that start before [limit].
class _EffectFinder extends RecursiveAstVisitor<void> {
  _EffectFinder(this.limit);

  final int limit;
  bool awaits = false;
  bool calls = false;

  @override
  void visitAwaitExpression(AwaitExpression node) {
    if (node.offset < limit) awaits = true;
    super.visitAwaitExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.offset < limit) calls = true;
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (node.offset < limit) calls = true;
    super.visitFunctionExpressionInvocation(node);
  }
}

// ---------------------------------------------------------------------------
// Preceding unconditional add
// ---------------------------------------------------------------------------

/// Calls that always leave the receiver holding at least one element.
/// `addAll` is excluded: it can add nothing.
const Set<String> _guaranteedAddCalls = <String>{
  'add',
  'addFirst',
  'addLast',
  'insert',
};

/// Calls on a collection that never reduce its length.
const Set<String> _nonShrinkingCalls = <String>{
  ..._guaranteedAddCalls,
  'addAll',
  'insertAll',
  'sort',
  'shuffle',
  'contains',
  'indexOf',
  'elementAt',
  'join',
  'map',
  'where',
  'forEach',
  'fold',
  'any',
  'every',
  'toList',
  'toSet',
};

/// Property reads that leave a collection unchanged.
const Set<String> _harmlessReads = <String>{
  'first',
  'last',
  'single',
  'length',
  'isEmpty',
  'isNotEmpty',
  'reversed',
};

/// True when an unconditional `name.add(...)` precedes [node] and nothing in
/// between can empty the collection again.
///
/// A collection that is not a local or parameter can be cleared by any call,
/// so for fields the statements in between must contain no calls at all.
bool isNonEmptyByPrecedingAdd(AstNode node, String name) {
  final bool isLocal = _isLocalName(node, name);
  AstNode child = node;
  AstNode? parent = node.parent;
  while (parent != null && parent is! FunctionBody) {
    // Everything on the path to the access (loop bodies, `if` conditions) must
    // itself leave the collection alone.
    if (child is Statement && !_keepsElements(child, name)) return false;
    if (parent is Block) {
      final List<Statement> statements = parent.statements;
      for (int i = statements.indexOf(child as Statement) - 1; i >= 0; i--) {
        final Statement stmt = statements[i];
        if (_isUnconditionalAdd(stmt, name)) return true;
        if (!_keepsElements(stmt, name)) return false;
        final _EffectFinder effects = _EffectFinder(stmt.end);
        stmt.accept(effects);
        if (effects.awaits || (!isLocal && effects.calls)) return false;
      }
    }
    child = parent;
    parent = parent.parent;
  }
  return false;
}

bool _isUnconditionalAdd(Statement statement, String name) {
  if (statement is! ExpressionStatement) return false;
  final Expression e = statement.expression;
  if (e is MethodInvocation) {
    final Expression? target = e.target;
    return target != null &&
        normalizeGuardTarget(target) == name &&
        _guaranteedAddCalls.contains(e.methodName.name);
  }
  // `list..add(a)..add(b);` — every section must keep elements.
  if (e is CascadeExpression && normalizeGuardTarget(e.target) == name) {
    final List<Expression> sections = e.cascadeSections.toList();
    return sections.every(
          (Expression s) =>
              s is MethodInvocation &&
              _nonShrinkingCalls.contains(s.methodName.name),
        ) &&
        sections.any(
          (Expression s) =>
              s is MethodInvocation &&
              _guaranteedAddCalls.contains(s.methodName.name),
        );
  }
  return false;
}

bool _keepsElements(AstNode scope, String name) {
  final _ShrinkFinder finder = _ShrinkFinder(name);
  scope.accept(finder);
  return !finder.mayShrink;
}

/// True when [name] is declared as a local variable or parameter around [node].
bool _isLocalName(AstNode node, String name) {
  AstNode? current = node.parent;
  while (current != null) {
    if (current is Block &&
        current.statements.whereType<VariableDeclarationStatement>().any(
          (VariableDeclarationStatement s) => s.variables.variables.any(
            (VariableDeclaration v) => v.name.lexeme == name,
          ),
        )) {
      return true;
    }
    final FormalParameterList? params = current is FunctionExpression
        ? current.parameters
        : current is MethodDeclaration
        ? current.parameters
        : null;
    if (params != null &&
        params.parameters.any((FormalParameter p) => p.name?.lexeme == name)) {
      return true;
    }
    current = current.parent;
  }
  return false;
}

/// Flags any use of the collection that is not a known non-shrinking one
/// (removal, reassignment, `length =`, or handing it to other code).
class _ShrinkFinder extends GeneralizingAstVisitor<void> {
  _ShrinkFinder(this.name);

  final String name;
  bool mayShrink = false;

  @override
  void visitExpression(Expression node) {
    final bool isReference =
        (node is SimpleIdentifier ||
            node is PrefixedIdentifier ||
            node is PropertyAccess) &&
        normalizeGuardTarget(node) == name;
    if (!isReference) {
      super.visitExpression(node);
      return;
    }
    if (!_isHarmlessUse(node)) mayShrink = true;
  }

  bool _isHarmlessUse(Expression node) {
    final AstNode? parent = node.parent;
    if (parent is MethodInvocation && identical(parent.target, node)) {
      return _nonShrinkingCalls.contains(parent.methodName.name);
    }
    if (parent is CascadeExpression && identical(parent.target, node)) {
      return parent.cascadeSections.every(
        (Expression s) =>
            s is MethodInvocation &&
            _nonShrinkingCalls.contains(s.methodName.name),
      );
    }
    if (parent is IndexExpression && identical(parent.target, node)) {
      return true;
    }
    final String? property =
        parent is PrefixedIdentifier && identical(parent.prefix, node)
        ? parent.identifier.name
        : parent is PropertyAccess && identical(parent.target, node)
        ? parent.propertyName.name
        : null;
    if (property == null) return false;
    // `list.length = 0` writes through the property.
    final AstNode? grandparent = parent?.parent;
    if (grandparent is AssignmentExpression &&
        identical(grandparent.leftHandSide, parent)) {
      return false;
    }
    return _harmlessReads.contains(property);
  }
}
