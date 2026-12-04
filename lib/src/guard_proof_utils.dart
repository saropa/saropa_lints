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
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

import 'analyzer_compat.dart';
import 'early_exit_guard_utils.dart';
import 'future_override_utils.dart';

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

/// True when [type] is an Iterable or Stream (or a subtype of either), or when
/// it is unknown.
///
/// Why unresolved passes: the guard proofs also run on unresolved ASTs, where
/// every receiver type is null; rejecting those would disable `where`-filter
/// proofs entirely. A RESOLVED non-collection type (a query builder, an ORM
/// table) is rejected because its `where` filters database rows, not the Dart
/// values the later closure receives.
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

/// True when [elements] is non-empty and every entry contributes exactly one
/// element. Spread, `if` and `for` entries can contribute zero at run time.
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

/// The [BinaryExpression] half of [conditionImpliesNonNull]: `&&`, `||`, `??`
/// with a boolean fallback, `== null` / `!= null`, and `x?.p == literal`.
///
/// Why separate: each operator has its own truth table (a false `&&` proves
/// only what BOTH operands' failures prove), and keeping them here keeps the
/// recursion in [conditionImpliesNonNull] readable. Any operator not listed
/// returns false, so unknown shapes keep the diagnostic.
bool _binaryImpliesNonNull(
  BinaryExpression node,
  bool value,
  Set<String> targets,
) {
  // Shorthand for the recursion with the same targets.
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
      if (!_isReassigned(node, parent.offset, target) &&
          _conditionStillHolds(node, parent, targets)) {
        return true;
      }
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

/// Normalized left operands of every `a ?? b` whose right side contains
/// [node]. While `b` runs, `a` is known to be null, so a condition proving
/// "a or b is non-null" proves `b`.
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

/// True when nothing between the null check in [parent]'s condition and
/// [node] can have set the checked value back to null.
///
/// Bug fix: an enclosing `if (_u != null) { reset(); _u!; }`, a later `&&`
/// operand (`_u != null && reset() && _u!.isEmpty`) or a ternary branch was
/// trusted across calls and `await`s, which the early-exit form already
/// rejected, so a method that nulls the field went unreported. As there, an
/// uncaptured local or parameter, or a final field nothing can override, is
/// immune to code it does not see.
bool _conditionStillHolds(AstNode node, AstNode parent, Set<String> targets) {
  final bool allStable = targets.every(
    (String t) => _isStableLocal(node, t) || _isFinalField(node, t),
  );
  if (allStable) return true;
  final Expression? condition = switch (parent) {
    IfStatement() => parent.expression,
    IfElement() => parent.expression,
    ConditionalExpression() => parent.condition,
    BinaryExpression() => parent.leftOperand,
    _ => null,
  };
  // Unknown shape: not proven, so the diagnostic stays.
  if (condition == null) return false;
  return !_hasEffectBetween(node, _firstMention(condition, targets));
}

/// True unless code that may reset [asserted] runs between the nearest
/// enclosing condition that mentions it and [node].
///
/// For rules with their own ancestor-only null checks (`if (x != null)`,
/// `x != null ? x! : y`, `x == null || x!.isEmpty`), which prove the value
/// non-null at the condition but not still non-null at the use. Bug fix:
/// `if (_u != null) { reset(); _u!; }` was exempted by those checks even
/// though `reset()` may null the field. A `!` inside a closure below the
/// condition runs later, so it is never covered for a non-stable value.
bool isEnclosingGuardUndisturbed(AstNode node, Expression asserted) {
  final String target = normalizeGuardTarget(asserted);
  // Locals nothing else can write and final fields keep their value.
  if (_isStableLocal(node, target) || _isFinalField(node, target)) {
    return true;
  }
  final Set<String> targets = <String>{target};
  bool crossedClosure = false;
  // Innermost mentioning condition, used only when no condition proves the
  // value non-null (the caller's own proof may use a shape this file does
  // not model), so that case keeps its earlier, innermost-window behavior.
  int? fallbackMention;
  bool fallbackCrossed = false;
  AstNode child = node;
  AstNode? parent = node.parent;
  while (parent != null && !_isOuterFunctionBoundary(parent)) {
    if (parent is FunctionExpression) crossedClosure = true;
    final Expression? condition = _guardingCondition(parent, child);
    final _MentionFinder finder = _MentionFinder(targets);
    condition?.accept(finder);
    final int? mention = finder.offset;
    // Bug fix: the walk stopped at the nearest condition that merely
    // MENTIONED the value (`_u == other ? 0 : _u!.length` under an outer
    // `if (_u != null) { reset(); ... }`), so a call between the real guard
    // and that inner condition went unchecked. The window now starts at the
    // condition that actually proves the value non-null.
    if (mention != null && _enclosingConditionProves(parent, child, targets)) {
      return !crossedClosure && !_hasEffectBetween(node, mention);
    }
    if (mention != null && fallbackMention == null) {
      fallbackMention = mention;
      fallbackCrossed = crossedClosure;
    }
    child = parent;
    parent = parent.parent;
  }
  final int? fallback = fallbackMention;
  if (fallback != null) {
    return !fallbackCrossed && !_hasEffectBetween(node, fallback);
  }
  // No enclosing condition names the value: nothing here to undo.
  return true;
}

/// True for the declaration that owns the function being analyzed: a class
/// member or a top-level function. A LOCAL function declaration is not a
/// boundary.
///
/// Bug fix: the walk stopped at any FunctionDeclaration, so a `!` inside a
/// local function declared under a guard (`if (_u != null) { void show() =>
/// print(_u!); reset(); show(); }`) was exempt, while the equivalent closure
/// (`final show = () => _u!;`) was reported. Walking past the local function
/// lets the crossed-closure rule apply to both.
bool _isOuterFunctionBoundary(AstNode node) {
  if (node is ClassMember) return true;
  return node is FunctionDeclaration &&
      node.parent is! FunctionDeclarationStatement;
}

/// The condition that decides whether [child] of [parent] runs: an `if` or
/// ternary condition for its branches, the left side of `&&` / `||` for the
/// right side; null for anything else.
Expression? _guardingCondition(AstNode parent, AstNode child) {
  if (parent is IfStatement && !identical(child, parent.expression)) {
    return parent.expression;
  }
  if (parent is IfElement && !identical(child, parent.expression)) {
    return parent.expression;
  }
  if (parent is ConditionalExpression && !identical(child, parent.condition)) {
    return parent.condition;
  }
  if (parent is BinaryExpression && identical(child, parent.rightOperand)) {
    final TokenType op = parent.operator.type;
    // Only short-circuit operators make the right side conditional.
    if (op == TokenType.AMPERSAND_AMPERSAND || op == TokenType.BAR_BAR) {
      return parent.leftOperand;
    }
  }
  return null;
}

/// Offset of the first mention of a target inside [condition], so calls
/// that run before the null check (`isReady() && _u != null`) do not count;
/// the start of [condition] when no mention is found.
int _firstMention(Expression condition, Set<String> targets) {
  final _MentionFinder finder = _MentionFinder(targets);
  condition.accept(finder);
  return finder.offset ?? condition.offset;
}

/// Records the offset of the first expression whose normalized source is one
/// of [targets].
class _MentionFinder extends GeneralizingAstVisitor<void> {
  _MentionFinder(this.targets);

  final Set<String> targets;
  int? offset;

  @override
  void visitExpression(Expression node) {
    final int? current = offset;
    if (targets.contains(normalizeGuardTarget(node)) &&
        (current == null || node.offset < current)) {
      offset = node.offset;
    }
    super.visitExpression(node);
  }
}

/// True when being in [child]'s branch of [parent] proves a target non-null.
bool _enclosingConditionProves(
  AstNode parent,
  AstNode child,
  Set<String> targets,
) {
  // Shorthand for the recursion with the same targets.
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
///
/// A field, property or captured variable can be set back to null by any
/// code that runs between the guard and the `!`, so for those targets a call
/// or `await` in that window voids the proof
/// (`if (_u == null) return; reset(); _u!;` still reports).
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
    if (targets.any((String t) => _isReassigned(node, stmt.end, t))) continue;
    // Bug fix: a non-local target was trusted across intervening calls, so a
    // method that nulls the field between guard and `!` went unreported. Only
    // an uncaptured local or parameter, or a final field (no code can assign
    // it after construction), is immune to code it does not see.
    final bool allStable = targets.every(
      (String t) => _isStableLocal(node, t) || _isFinalField(node, t),
    );
    if (allStable || !_hasEffectBetween(node, stmt.end)) return true;
  }
  return false;
}

/// True when a call or `await` completes after [from] and before [node] runs.
///
/// Calls that merely enclose [node] (`print(_u!)`) have not run yet when the
/// `!` is evaluated, so only nodes ENDING before [node] count. A loop that
/// starts after [from] and contains [node] is scanned whole, because a call
/// later in its body runs before the next iteration's `!`.
bool _hasEffectBetween(AstNode node, int from) {
  final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
  // No body (field initializer): nothing can run in between.
  if (body == null) return false;
  final _EffectWindowFinder finder = _EffectWindowFinder(
    from,
    _windowEnd(node, from),
  );
  body.accept(finder);
  return finder.found;
}

/// End offset of the window that can run between [from] and [node]: the
/// node's own offset, or the end of the outermost loop that starts after
/// [from] and contains [node].
int _windowEnd(AstNode node, int from) {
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
  return to;
}

/// True when [name] is a plain local variable or parameter declared in the
/// same function body as [node] and never written from a nested closure or
/// local function. Such a variable can only change through assignments that
/// are visible in that body, so outside code it calls cannot null it.
bool _isStableLocal(AstNode node, String name) {
  final FunctionBody? declaring = _declaringBody(
    node,
    name,
    includeParameters: true,
  );
  if (declaring == null) return false;
  // Declared in an outer function: [node] runs in a closure, and the outer
  // activation (or another closure) may write it between our statements.
  if (!identical(declaring, node.thisOrAncestorOfType<FunctionBody>())) {
    return false;
  }
  final _CapturedWriteFinder finder = _CapturedWriteFinder(name, declaring);
  declaring.accept(finder);
  return !finder.found;
}

/// True when [target] (`_u` or `this._u`) names a `final` field declared in
/// the class, mixin, enum or extension type enclosing [node], and no local or
/// parameter of the same name shadows it.
///
/// Why: the call/`await` window check above exists because a method can set
/// a mutable field back to null. A final field cannot be assigned after
/// construction, so once a guard proved it non-null, no later call can undo
/// that; without this, `if (_f == null) return; log(); _f!` was a false
/// positive.
///
/// Bug fix: the field was trusted even when a subclass could override it
/// with a getter (`String? get u => _flip ? null : 'x';`), which returns a
/// new value on every read, so the guard proved nothing about the later `!`.
/// The field is now trusted only when no override is possible: the type is an
/// enum or extension type, or the field or its type is closed to other
/// libraries (private name, private type, `final`/`sealed`/`interface` class)
/// and no subtype in this file (with no `part` files) declares the name.
/// A public final field of an extensible public class is therefore no longer
/// trusted across calls; with no call in between it is still proven.
bool _isFinalField(AstNode node, String target) {
  final String name = target.startsWith('this.')
      ? target.substring('this.'.length)
      : target;
  // A local or parameter of the same name hides the field; [_isStableLocal]
  // already decided that case, so the field must not be consulted.
  if (_declaringBody(node, name, includeParameters: true) != null) {
    return false;
  }
  // Property paths and index reads are not a single field of this class.
  if (!RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(name)) return false;
  final CompilationUnitMember? container = _enclosingContainer(node);
  if (container == null) return false;
  final bool isFinal = _membersOf(container).whereType<FieldDeclaration>().any(
    (FieldDeclaration f) =>
        f.fields.isFinal &&
        f.fields.variables.any(
          (VariableDeclaration v) => v.name.lexeme == name,
        ),
  );
  return isFinal && !_fieldCanBeOverridden(name, container);
}

/// True when a getter in a subtype may replace field [name] of [container],
/// so `this.name` can return a different value on every read.
bool _fieldCanBeOverridden(String name, CompilationUnitMember container) {
  // Enums cannot be subtyped, and extension type members are dispatched
  // statically, so neither can have the field replaced.
  if (container is EnumDeclaration || container is ExtensionTypeDeclaration) {
    return false;
  }
  final AstNode? unit = container.parent;
  // Unknown shape: treat as overridable, which keeps the diagnostic.
  if (unit is! CompilationUnit) return true;
  return memberCanBeOverridden(name, container, unit);
}

/// The nearest class-like declaration enclosing [node]; null for top-level
/// code. Its fields are the ones `node` can name bare.
CompilationUnitMember? _enclosingContainer(AstNode node) {
  for (
    AstNode? current = node.parent;
    current != null;
    current = current.parent
  ) {
    if (current is ClassDeclaration ||
        current is MixinDeclaration ||
        current is EnumDeclaration ||
        current is ExtensionTypeDeclaration) {
      return current as CompilationUnitMember;
    }
  }
  return null;
}

/// Members of [container], through the analyzer-version-safe accessors.
List<ClassMember> _membersOf(CompilationUnitMember container) =>
    switch (container) {
      ClassDeclaration() => container.bodyMembers,
      MixinDeclaration() => container.bodyMembers,
      EnumDeclaration() => container.bodyMembers,
      ExtensionTypeDeclaration() => container.bodyMembers,
      _ => const <ClassMember>[],
    };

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
  // Same window as the call/await check, so both proofs agree on what runs
  // between the guard and the use.
  final int to = _windowEnd(node, from);
  final AstNode? body = node.thisOrAncestorOfType<FunctionBody>();
  if (body == null) return false;
  final _AssignmentFinder finder = _AssignmentFinder(
    from,
    to,
    target,
    aliases: _mayBeAliased(node, target),
  );
  body.accept(finder);
  return finder.found;
}

/// True when [target] is not a plain local or parameter, so another
/// expression (`d.u` with `final d = c`, `other._u`) may denote the same
/// storage. Locals have no other name.
bool _mayBeAliased(AstNode node, String target) =>
    _declaringBody(node, target, includeParameters: true) == null;

/// True when [asserted] was assigned a non-null value earlier in the same
/// block with nothing in between that could set it back to null: no `await`,
/// no call, no further assignment.
bool isAssignedNonNullBefore(AstNode node, Expression asserted) {
  final String target = normalizeGuardTarget(asserted);
  final Statement? use = node.thisOrAncestorOfType<Statement>();
  final AstNode? block = use?.parent;
  if (use == null || block is! Block) return false;
  // Bug fix: a closure between the `!` and its statement (`return () => _s!;`,
  // `register(() => _s!)`) runs LATER, after any code has had the chance to
  // null the field, so an assignment above the closure proves nothing about
  // the deferred `!`.
  for (
    AstNode? current = node.parent;
    current != null && !identical(current, use);
    current = current.parent
  ) {
    if (current is FunctionExpression) return false;
  }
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
    if (_isReassignedWithin(stmt, target, _mayBeAliased(node, target))) {
      return false;
    }
  }
  return false;
}

/// True when [statement] contains an `await` that starts before [offset].
///
/// Why: in `print(await load(), _v!)` the field can be nulled while the
/// function is suspended, so an assignment in an earlier statement no longer
/// proves the later `!` in the same statement.
bool _suspendsBefore(Statement statement, int offset) {
  final _EffectFinder effects = _EffectFinder(offset);
  statement.accept(effects);
  return effects.awaits;
}

/// True when [target] (or a prefix of it) is assigned anywhere inside [scope].
/// [aliases] also counts writes through another name (see [_AssignmentFinder]).
bool _isReassignedWithin(AstNode scope, String target, bool aliases) {
  final _AssignmentFinder finder = _AssignmentFinder(
    scope.offset,
    scope.end,
    target,
    aliases: aliases,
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
///
/// With [aliases], a write to a property of the same name through any other
/// receiver also counts, because that receiver may be the same object.
class _AssignmentFinder extends RecursiveAstVisitor<void> {
  _AssignmentFinder(this.from, this.to, this.target, {this.aliases = false});

  final int from;
  final int to;
  final String target;
  final bool aliases;
  bool found = false;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // `??=` can only replace null with a value, so it never voids a proof. An
    // assignment still being evaluated (`x = x!.trim()`) ends past `to`.
    if (node.offset >= from &&
        node.end <= to &&
        node.operator.type != TokenType.QUESTION_QUESTION_EQ) {
      final Expression lhs = node.leftHandSide;
      final String left = _writtenPath(lhs);
      if (target == left ||
          target.startsWith('$left.') ||
          target.startsWith('$left[') ||
          (aliases && _sameMemberName(lhs))) {
        found = true;
      }
    }
    super.visitAssignmentExpression(node);
  }

  /// Bug fix: a cascade section (`c..u = null`) normalized to `..u`, which
  /// never equals `c.u`, so the write went unseen. The cascade receiver is
  /// spelled out instead.
  static String _writtenPath(Expression lhs) {
    if (lhs is PropertyAccess && lhs.isCascaded) {
      return '${normalizeGuardTarget(lhs.realTarget)}.${lhs.propertyName.name}';
    }
    if (lhs is IndexExpression && lhs.isCascaded) {
      return '${normalizeGuardTarget(lhs.realTarget)}'
          '[${normalizeGuardTarget(lhs.index)}]';
    }
    return normalizeGuardTarget(lhs);
  }

  /// Bug fix: `final d = c; d.u = null;` (or `this._u = null`, `other._u =
  /// null` for the field `_u`) writes the guarded storage under another name
  /// and was missed. Aliasing cannot be decided syntactically, so any write
  /// to a member with the target's last name, through a receiver, counts.
  bool _sameMemberName(Expression lhs) {
    final String? member = switch (lhs) {
      PropertyAccess() => lhs.propertyName.name,
      PrefixedIdentifier() => lhs.identifier.name,
      _ => null,
    };
    if (member == null) return false;
    final String last = target.split('.').last;
    return member == last;
  }
}

/// Flags code that runs without a call expression: a hand-written getter or
/// setter, or a user-defined operator (`a + b`, `a[i]`, `-a`, `a += b`).
///
/// Bug fix: only method, function and constructor invocations counted as
/// code running between a guard and its use, so `final n = g;` with
/// `int get g { _u = null; ... }`, a setter write, or `this + 1` could null a
/// field or clear a list unseen. Restricted to members declared in the
/// analyzed library (where such members can reach its private state), so
/// SDK and package getters such as `length`, `mounted` or `widget` keep the
/// proofs they had. Needs resolution; unresolved ASTs have no elements.
mixin _ImplicitCallVisitor on RecursiveAstVisitor<void> {
  /// Called for each node that runs user code implicitly.
  void onImplicitCall(AstNode node);

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_isUserAccessor(node.element, node)) onImplicitCall(node);
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (_isUserAccessor(node.writeElement, node) ||
        _isUserAccessor(node.readElement, node) ||
        _isUserOperator(node.element, node)) {
      onImplicitCall(node);
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    // Bug fix: `_m != null` resolved to a user `operator ==` declared in this
    // library and counted as code running inside the window, which starts at
    // that very check, so `if (_m != null) use(_m!)` was reported. Dart never
    // calls `operator ==` when either operand is the `null` literal.
    if (_isUserOperator(node.element, node) && !_isNullComparison(node)) {
      onImplicitCall(node);
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    if (_isUserOperator(node.element, node)) onImplicitCall(node);
    super.visitIndexExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    if (_isUserOperator(node.element, node) ||
        _isUserAccessor(node.writeElement, node)) {
      onImplicitCall(node);
    }
    super.visitPrefixExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    if (_isUserOperator(node.element, node) ||
        _isUserAccessor(node.writeElement, node)) {
      onImplicitCall(node);
    }
    super.visitPostfixExpression(node);
  }
}

/// True for a hand-written getter or setter declared in [at]'s library. The
/// implicit accessors of a plain field run no code.
bool _isUserAccessor(Element? element, AstNode at) {
  final bool handWritten =
      (element is GetterElement && element.isOriginDeclaration) ||
      (element is SetterElement && element.isOriginDeclaration);
  return handWritten && _isSameLibrary(element, at);
}

/// True for `x == null` / `x != null` (either side): these compile to an
/// identity check and never invoke a user-defined `operator ==`.
bool _isNullComparison(BinaryExpression node) {
  final TokenType op = node.operator.type;
  if (op != TokenType.EQ_EQ && op != TokenType.BANG_EQ) return false;
  return node.leftOperand is NullLiteral || node.rightOperand is NullLiteral;
}

/// True for an operator method declared in [at]'s library.
bool _isUserOperator(Element? element, AstNode at) =>
    element is MethodElement && _isSameLibrary(element, at);

/// True when [element] is declared in the library being analyzed.
bool _isSameLibrary(Element? element, AstNode at) {
  final AstNode root = at.root;
  if (element == null || root is! CompilationUnit) return false;
  final LibraryElement? here = root.declaredFragment?.element;
  return here != null && element.library == here;
}

/// Records `await`s and calls that start before [limit].
class _EffectFinder extends RecursiveAstVisitor<void>
    with _ImplicitCallVisitor {
  _EffectFinder(this.limit);

  final int limit;
  bool awaits = false;
  bool calls = false;

  @override
  void onImplicitCall(AstNode node) {
    if (node.offset < limit) calls = true;
  }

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

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Bug fix: a non-const `Foo()` runs a constructor body, which can null a
    // field just like a method call. Only resolved ASTs produce this node
    // (unresolved `Foo()` is already a MethodInvocation), so resolved code
    // was trusted where unresolved code was not. `const` runs no code.
    if (node.offset < limit && !node.isConst) calls = true;
    super.visitInstanceCreationExpression(node);
  }
}

/// Finds a call or `await` that starts at or after [from] and ENDS at or
/// before [to], i.e. one that has fully run inside the window.
///
/// Why end-bounded: a call enclosing the use (`print(_u!)`) has not executed
/// when its argument is evaluated, while a call earlier in the same argument
/// list (`print(reset(), _u!)`) has.
class _EffectWindowFinder extends RecursiveAstVisitor<void>
    with _ImplicitCallVisitor {
  _EffectWindowFinder(this.from, this.to);

  final int from;
  final int to;
  bool awaits = false;
  bool calls = false;

  /// Either kind of effect was seen.
  bool get found => awaits || calls;

  /// True when [node] lies wholly inside the window.
  bool _inside(AstNode node) => node.offset >= from && node.end <= to;

  @override
  void onImplicitCall(AstNode node) {
    if (_inside(node)) calls = true;
  }

  @override
  void visitAwaitExpression(AwaitExpression node) {
    if (_inside(node)) awaits = true;
    super.visitAwaitExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_inside(node)) calls = true;
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (_inside(node)) calls = true;
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Bug fix: a non-const `Foo()` runs a constructor body, which can null a
    // field or clear a list exactly like a method call, but only method and
    // function invocations were counted. `const` creation runs no code.
    if (_inside(node) && !node.isConst) calls = true;
    super.visitInstanceCreationExpression(node);
  }
}

/// Finds a write to [name] made from a closure or local function nested in
/// [declaring]: such a write can run whenever that closure is called, which
/// is any call the body makes.
class _CapturedWriteFinder extends RecursiveAstVisitor<void> {
  _CapturedWriteFinder(this.name, this.declaring);

  final String name;
  final FunctionBody declaring;
  bool found = false;

  /// Flags [target] when it names the variable and the write sits in a
  /// different function body than the declaration.
  void _check(Expression target, AstNode write) {
    if (target is! SimpleIdentifier || target.name != name) return;
    final FunctionBody? body = write.thisOrAncestorOfType<FunctionBody>();
    if (!identical(body, declaring)) found = true;
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    _check(node.leftHandSide, node);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    // `++x` / `--x` write the variable too.
    if (node.operator.type.isIncrementOperator) _check(node.operand, node);
    super.visitPrefixExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    if (node.operator.type.isIncrementOperator) _check(node.operand, node);
    super.visitPostfixExpression(node);
  }
}

/// The function body that declares [name] as a local variable (or, with
/// [includeParameters], a parameter) visible at [node]; null when [name] is
/// not a plain identifier or is not declared locally (a field, a top-level
/// variable, a property path).
FunctionBody? _declaringBody(
  AstNode node,
  String name, {
  required bool includeParameters,
}) {
  // Property paths (`a.b`) and index reads (`m[k]`) are never locals.
  if (!RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(name)) return null;
  AstNode? current = node.parent;
  while (current != null) {
    if (_declaresLocal(current, name)) {
      return current.thisOrAncestorOfType<FunctionBody>();
    }
    if (includeParameters) {
      final FunctionBody? body = _bodyIfParameter(current, name);
      if (body != null) return body;
    }
    current = current.parent;
  }
  return null;
}

/// True when [scope] itself declares a local variable named [name]: a block
/// statement or a `for` loop variable.
bool _declaresLocal(AstNode scope, String name) {
  bool named(VariableDeclarationList list) =>
      list.variables.any((VariableDeclaration v) => v.name.lexeme == name);
  if (scope is Block) {
    return scope.statements.whereType<VariableDeclarationStatement>().any(
      (VariableDeclarationStatement s) => named(s.variables),
    );
  }
  if (scope is ForStatement) {
    final ForLoopParts parts = scope.forLoopParts;
    if (parts is ForEachPartsWithDeclaration) {
      return parts.loopVariable.name.lexeme == name;
    }
    if (parts is ForPartsWithDeclarations) return named(parts.variables);
  }
  return false;
}

/// The body of [scope] when [scope] is a function, method or constructor with
/// a parameter named [name]; null otherwise.
FunctionBody? _bodyIfParameter(AstNode scope, String name) {
  final (FormalParameterList?, FunctionBody?) owner = switch (scope) {
    FunctionExpression() => (scope.parameters, scope.body),
    MethodDeclaration() => (scope.parameters, scope.body),
    ConstructorDeclaration() => (scope.parameters, scope.body),
    _ => (null, null),
  };
  final FormalParameterList? params = owner.$1;
  if (params == null) return null;
  final bool declares = params.parameters.any(
    (FormalParameter p) => p.name?.lexeme == name,
  );
  return declares ? owner.$2 : null;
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

/// Calls that remove elements. Not escapes (the collection stays where it
/// is), but [_ShrinkFinder] rejects them wherever they sit between the add and
/// the read.
const Set<String> _shrinkingCalls = <String>{
  'clear',
  'remove',
  'removeAt',
  'removeLast',
  'removeRange',
  'removeWhere',
  'retainWhere',
};

/// True when an unconditional `name.add(...)` precedes [node] and nothing in
/// between can empty the collection again.
///
/// Only a local variable that never escapes (never aliased, passed out,
/// returned or captured) is immune to calls. Fields, parameters (the caller
/// holds the same list), property paths and index reads (`g[k]`) can be
/// emptied or replaced by any call, so for those no call may complete between
/// the add and the read.
bool isNonEmptyByPrecedingAdd(AstNode node, String name) {
  // Bug fix: parameters, aliased locals (`final b = a; b.clear()`) and locals
  // captured by a local function (`void reset() => xs.clear()`) were trusted
  // across calls, so the clear went unseen.
  final bool isLocal = _isUnescapedLocal(node, name);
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
        // FP fix: `_addDefault(list);` whose private same-file body always
        // ends by adding to that parameter was not credited as an add.
        if (_isUnconditionalAdd(stmt, name) ||
            _isAddingHelperCall(stmt, name)) {
          return _nothingRunsBetween(node, stmt.end, isLocal: isLocal);
        }
        if (!_keepsElements(stmt, name)) return false;
      }
    }
    child = parent;
    parent = parent.parent;
  }
  return false;
}

/// True when no `await` (and, unless [isLocal], no call) completes between
/// [from] and [node], including the earlier part of [node]'s own statement and
/// the rest of any loop that wraps [node].
bool _nothingRunsBetween(AstNode node, int from, {required bool isLocal}) {
  final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
  if (body == null) return true;
  final _EffectWindowFinder finder = _EffectWindowFinder(
    from,
    _windowEnd(node, from),
  );
  body.accept(finder);
  // An `await` lets other code run even for a private local; kept strict.
  if (finder.awaits) return false;
  return isLocal || !finder.calls;
}

/// True when [name] is a local variable (not a parameter) declared in the
/// same function body as [node] whose list object never leaves that body.
///
/// The local must also hold a collection built right there ([_EscapeFinder]
/// rejects `final xs = _items;`): an alias of a field shares its list with
/// every method that can clear the field.
bool _isUnescapedLocal(AstNode node, String name) {
  final FunctionBody? declaring = _declaringBody(
    node,
    name,
    includeParameters: false,
  );
  if (declaring == null) return false;
  if (!identical(declaring, node.thisOrAncestorOfType<FunctionBody>())) {
    return false;
  }
  final _EscapeFinder finder = _EscapeFinder(name, declaring);
  declaring.accept(finder);
  return !finder.escapes;
}

/// True when [statement] is `name.add(x);` (or a cascade of non-shrinking
/// calls that includes an add) at statement level, so it always runs and
/// always leaves at least one element.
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

/// True when nothing inside [scope] can shrink or replace the collection
/// [name]: no removal, no `length =`, no hand-off, and no write to [name], to
/// any prefix of it, or to a variable used in its index (`k` in `g[k]`).
bool _keepsElements(AstNode scope, String name) {
  final _ShrinkFinder finder = _ShrinkFinder(name);
  scope.accept(finder);
  return !finder.mayShrink;
}

/// Flags a local list that leaves its declaring body: aliased
/// (`final b = a`), passed as an argument, returned, stored, or referenced
/// from a nested closure or local function. Code outside the body can then
/// empty it during any call.
class _EscapeFinder extends RecursiveAstVisitor<void> {
  _EscapeFinder(this.name, this.declaring);

  final String name;
  final FunctionBody declaring;
  bool escapes = false;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    // Bug fix: `final xs = _items;` was treated as private because `xs`
    // itself never left the body, yet the list it holds is the field's, which
    // any call can clear. Only a freshly built collection is private. No
    // initializer is fine: every later `xs = ...` is checked in [_staysHere].
    final Expression? init = node.initializer;
    if (node.name.lexeme == name && init != null && !_isFresh(init)) {
      escapes = true;
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == name && !_isMemberName(node) && !_staysHere(node)) {
      escapes = true;
    }
    super.visitSimpleIdentifier(node);
  }

  /// True when [node] is the member half of `a.name` / `a.name()`, which
  /// names a property of something else rather than the variable.
  static bool _isMemberName(SimpleIdentifier node) {
    final AstNode? parent = node.parent;
    return (parent is MethodInvocation && identical(parent.methodName, node)) ||
        (parent is PropertyAccess && identical(parent.propertyName, node)) ||
        (parent is PrefixedIdentifier && identical(parent.identifier, node)) ||
        parent is Label;
  }

  /// True when the reference [node] uses the list in place: calls a known
  /// collection method on it, reads a property or index, writes it, or
  /// iterates it, all inside the declaring body.
  bool _staysHere(SimpleIdentifier node) {
    // A reference from a nested closure is a capture.
    if (!identical(node.thisOrAncestorOfType<FunctionBody>(), declaring)) {
      return false;
    }
    final AstNode? parent = node.parent;
    bool knownCall(Expression s) =>
        s is MethodInvocation &&
        (_nonShrinkingCalls.contains(s.methodName.name) ||
            _shrinkingCalls.contains(s.methodName.name));
    if (parent is MethodInvocation && identical(parent.target, node)) {
      return knownCall(parent);
    }
    if (parent is CascadeExpression && identical(parent.target, node)) {
      return parent.cascadeSections.every(knownCall);
    }
    // Bug fix: any `xs.member` without a call was accepted, so a tear-off
    // (`register(xs.add)`, `onClear = xs.clear`) handed the list's methods to
    // other code unseen. Only known read-only properties stay here.
    if (parent is PrefixedIdentifier && identical(parent.prefix, node)) {
      return _harmlessReads.contains(parent.identifier.name);
    }
    if (parent is PropertyAccess && identical(parent.target, node)) {
      return _harmlessReads.contains(parent.propertyName.name);
    }
    if (parent is AssignmentExpression &&
        identical(parent.leftHandSide, node)) {
      // A plain or `??=` write stores a new list in the local; it is private
      // only when that list is built right here (see visitVariableDeclaration).
      final TokenType op = parent.operator.type;
      final bool storesValue =
          op == TokenType.EQ || op == TokenType.QUESTION_QUESTION_EQ;
      return !storesValue || _isFresh(parent.rightHandSide);
    }
    return (parent is IndexExpression && identical(parent.target, node)) ||
        (parent is ForEachParts && identical(parent.iterable, node));
  }

  /// Collection-type names whose `of` / `from` / ... factories build a new
  /// collection, for unresolved ASTs where `List.of(x)` is a method call.
  static const Set<String> _collectionTypes = <String>{
    'List',
    'Set',
    'Queue',
    'ListQueue',
    'DoubleLinkedQueue',
    'LinkedHashSet',
    'HashSet',
    'SplayTreeSet',
  };

  /// Factory names on [_collectionTypes] that return a new collection.
  static const Set<String> _freshFactories = <String>{
    'of',
    'from',
    'empty',
    'filled',
    'generate',
  };

  /// True when [value] evaluates to a collection created by the expression
  /// itself, so no other code holds a reference to it.
  static bool _isFresh(Expression value) {
    final Expression e = value.unParenthesized;
    // Literals and constructor calls always allocate.
    if (e is ListLiteral || e is SetOrMapLiteral) return true;
    if (e is InstanceCreationExpression) return true;
    // `[]..add(x)` is still the new list.
    if (e is CascadeExpression) return _isFresh(e.target);
    // `c ? [] : <int>[]` is fresh only when both branches are.
    if (e is ConditionalExpression) {
      return _isFresh(e.thenExpression) && _isFresh(e.elseExpression);
    }
    if (e is MethodInvocation) {
      final String method = e.methodName.name;
      // Iterable.toList / toSet always return a new collection.
      if (method == 'toList' || method == 'toSet') return true;
      final Expression? target = e.target;
      return target is SimpleIdentifier &&
          _collectionTypes.contains(target.name) &&
          _freshFactories.contains(method);
    }
    return false;
  }
}

/// Flags any use of the collection that is not a known non-shrinking one
/// (removal, reassignment, `length =`, or handing it to other code), and any
/// write that changes WHICH collection [name] denotes.
class _ShrinkFinder extends GeneralizingAstVisitor<void> {
  _ShrinkFinder(this.name)
    : _parts = RegExp(
        r'[A-Za-z_$][A-Za-z0-9_$]*',
      ).allMatches(name).map((Match m) => m.group(0)!).toSet();

  final String name;

  /// Every identifier in [name]: the root (`o` in `o.items`), the members and
  /// the index variables (`k` in `g[k]`).
  final Set<String> _parts;

  bool mayShrink = false;

  @override
  void visitExpression(Expression node) {
    // Bug fix: `g[k] = <int>[]`, `k = 2` and `o = O()` replace the list that
    // `g[k]` / `o.items` reads without touching the old one, and were missed.
    if (_rebindsTarget(node)) mayShrink = true;
    // `g[k]!` and `g[k]` are references too, not just identifier paths.
    final bool isReference =
        (node is SimpleIdentifier ||
            node is PrefixedIdentifier ||
            node is PropertyAccess ||
            node is IndexExpression ||
            (node is PostfixExpression &&
                node.operator.type == TokenType.BANG)) &&
        normalizeGuardTarget(node) == name;
    if (!isReference) {
      super.visitExpression(node);
      return;
    }
    if (!_isHarmlessUse(node)) mayShrink = true;
  }

  /// True when [node] writes [name] itself, a prefix of it, or a plain
  /// variable that appears anywhere in it (an index variable or the root).
  bool _rebindsTarget(Expression node) {
    final Expression? written = switch (node) {
      AssignmentExpression() => node.leftHandSide,
      PrefixExpression() when node.operator.type.isIncrementOperator =>
        node.operand,
      PostfixExpression() when node.operator.type.isIncrementOperator =>
        node.operand,
      _ => null,
    };
    if (written == null) return false;
    final String left = normalizeGuardTarget(written);
    return left == name ||
        name.startsWith('$left.') ||
        name.startsWith('$left[') ||
        (written is SimpleIdentifier && _parts.contains(written.name));
  }

  /// True when the reference [node] uses the collection in a way that cannot
  /// reduce its length: a known non-shrinking call, an index access, or a
  /// read of a harmless property (but not `length =`).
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

// ---------------------------------------------------------------------------
// Private same-file callees
// ---------------------------------------------------------------------------
//
// A private function or method is visible only inside its library. When the
// library is this one file (no `part` / `part of`) and the name is spelled
// nowhere else, every call to it is in view, so a fact proven at every call
// (or inside its one body) is a fact about every run. Anything weaker (a
// tear-off, a second declaration that could override, a string interpolation
// of the name, a part file) makes the proof give up.

/// The single top-level private function or private method [name] declared
/// in [node]'s file, with every call to it; null when any call could be
/// hidden from this file.
_SameFileCallee? _sameFileCallee(AstNode node, String name) {
  if (!name.startsWith('_')) return null;
  final AstNode root = node.root;
  if (root is! CompilationUnit) return null;
  // Privacy spans every part of a library; a part could hold more callers.
  final bool hasParts = root.directives.any(
    (Directive d) => d is PartDirective || d is PartOfDirective,
  );
  if (hasParts) return null;
  final _CalleeReferenceFinder finder = _CalleeReferenceFinder(name);
  root.accept(finder);
  if (finder.declarations.length != 1 || finder.otherUse) return null;
  // Every token spelled [name] must be the declaration or one of the calls:
  // a field, parameter, class or local of the same name means some call
  // site may not reach this declaration.
  int tokens = 0;
  Token token = root.beginToken;
  while (!token.isEof) {
    if (token.lexeme == name) tokens++;
    final Token? next = token.next;
    if (next == null) break;
    token = next;
  }
  if (tokens != 1 + finder.calls.length) return null;
  return _SameFileCallee.of(finder.declarations.single, finder.calls);
}

/// A same-file callee: its parameter list, body and every call to it.
class _SameFileCallee {
  _SameFileCallee(this.parameters, this.body, this.calls);

  final FormalParameterList parameters;
  final FunctionBody body;
  final List<MethodInvocation> calls;

  /// Builds the callee for a top-level function or a method; null for a
  /// local function (it can be captured and run later), a getter, setter or
  /// operator, and a body that is abstract, external, async or a generator
  /// (a generator body runs only when iterated, long after the call).
  static _SameFileCallee? of(
    AstNode declaration,
    List<MethodInvocation> calls,
  ) {
    final (FormalParameterList?, FunctionBody?) parts = switch (declaration) {
      FunctionDeclaration(:final AstNode? parent)
          when parent is CompilationUnit &&
              !declaration.isGetter &&
              !declaration.isSetter =>
        (
          declaration.functionExpression.parameters,
          declaration.functionExpression.body,
        ),
      MethodDeclaration()
          when !declaration.isGetter &&
              !declaration.isSetter &&
              !declaration.isOperator =>
        (declaration.parameters, declaration.body),
      _ => (null, null),
    };
    final FormalParameterList? parameters = parts.$1;
    final FunctionBody? body = parts.$2;
    if (parameters == null || body == null) return null;
    if (body is! BlockFunctionBody && body is! ExpressionFunctionBody) {
      return null;
    }
    if (body.isAsynchronous || body.isGenerator) return null;
    return _SameFileCallee(parameters, body, calls);
  }

  /// The parameter that receives [argument] in [call]; null when the
  /// argument list does not line up with the declaration.
  FormalParameter? parameterFor(MethodInvocation call, Argument argument) {
    final List<FormalParameter> params = parameters.parameters;
    if (argument is NamedArgument) {
      final String label = argument.name.lexeme;
      for (final FormalParameter p in params) {
        if (p.isNamed && p.name?.lexeme == label) return p;
      }
      return null;
    }
    final int index = call.argumentList.arguments
        .where((Argument a) => a is! NamedArgument)
        .toList()
        .indexOf(argument);
    final List<FormalParameter> positional = params
        .where((FormalParameter p) => p.isPositional)
        .toList();
    return index >= 0 && index < positional.length ? positional[index] : null;
  }

  /// The argument [call] passes for [param]; null when it is omitted (an
  /// optional parameter then takes its default, which may be empty).
  Expression? argumentFor(MethodInvocation call, FormalParameter param) {
    for (final Argument a in call.argumentList.arguments) {
      if (identical(parameterFor(call, a), param)) return a.argumentExpression;
    }
    return null;
  }
}

/// Collects declarations of [name] and the calls to it, and flags any other
/// reference (a tear-off, an interpolation, a property read).
class _CalleeReferenceFinder extends RecursiveAstVisitor<void> {
  _CalleeReferenceFinder(this.name);

  final String name;
  final List<AstNode> declarations = <AstNode>[];
  final List<MethodInvocation> calls = <MethodInvocation>[];
  bool otherUse = false;

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (node.name.lexeme == name) declarations.add(node);
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.name.lexeme == name) declarations.add(node);
    super.visitMethodDeclaration(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == name) {
      final AstNode? parent = node.parent;
      if (parent is MethodInvocation && identical(parent.methodName, node)) {
        calls.add(parent);
      } else {
        otherUse = true;
      }
    }
    super.visitSimpleIdentifier(node);
  }
}

/// True when [statement] is `_helper(..., name, ...);` and the private
/// same-file helper always ends by adding to the parameter that receives
/// [name].
bool _isAddingHelperCall(Statement statement, String name) {
  if (statement is! ExpressionStatement) return false;
  final Expression call = statement.expression;
  // A target (`other._fill(xs)`) may run a different object's override in
  // principle; only the plain unqualified call is handled.
  if (call is! MethodInvocation || call.target != null) return false;
  final List<Argument> passing = call.argumentList.arguments
      .where((Argument a) => normalizeGuardTarget(a.argumentExpression) == name)
      .toList();
  // Passed twice, the helper could add through one name and clear through
  // the other; not handled.
  if (passing.length != 1) return false;
  final _SameFileCallee? callee = _sameFileCallee(call, call.methodName.name);
  if (callee == null) return false;
  final String? param = callee.parameterFor(call, passing.single)?.name?.lexeme;
  return param != null && _helperEndsWithAdd(callee.body, param);
}

/// True when [body] always adds to parameter [param] and then finishes
/// without running any more code, and never shrinks, rebinds, shadows or
/// hands off [param].
bool _helperEndsWithAdd(FunctionBody body, String param) {
  final _LocalNameFinder shadow = _LocalNameFinder(param);
  body.accept(shadow);
  if (shadow.found || !_keepsElements(body, param)) return false;
  // `=> list.add(x)`: the add is the whole body, so nothing runs after it.
  if (body is ExpressionFunctionBody) {
    final Expression e = body.expression;
    final Expression? target = e is MethodInvocation ? e.target : null;
    return e is MethodInvocation &&
        target != null &&
        normalizeGuardTarget(target) == param &&
        _guaranteedAddCalls.contains(e.methodName.name);
  }
  if (body is! BlockFunctionBody) return false;
  final List<Statement> statements = body.block.statements;
  for (int i = 0; i < statements.length; i++) {
    if (_isUnconditionalAdd(statements[i], param)) {
      // Code after the add could empty the list through an alias the
      // helper holds (a field, another parameter); allow only a plain end.
      return statements.skip(i + 1).every(_isPlainReturn);
    }
    // An earlier `return` skips the add on some runs.
    final _ReturnFinder exits = _ReturnFinder();
    statements[i].accept(exits);
    if (exits.found) return false;
  }
  return false;
}

/// True for `return;` or `return <identifier or literal>;`: no code runs.
bool _isPlainReturn(Statement statement) {
  if (statement is! ReturnStatement) return false;
  final Expression? value = statement.expression;
  return value == null || value is SimpleIdentifier || value is Literal;
}

/// Finds a `return` that leaves the visited function (not one inside a
/// nested closure or local function).
class _ReturnFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitReturnStatement(ReturnStatement node) {
    found = true;
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // A nested function's `return` leaves only that function.
  }
}

/// Finds a declaration of [name] (local variable, loop variable or nested
/// parameter) that would shadow the parameter of the same name.
class _LocalNameFinder extends RecursiveAstVisitor<void> {
  _LocalNameFinder(this.name);

  final String name;
  bool found = false;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.name.lexeme == name) found = true;
    super.visitVariableDeclaration(node);
  }

  @override
  void visitDeclaredIdentifier(DeclaredIdentifier node) {
    if (node.name.lexeme == name) found = true;
    super.visitDeclaredIdentifier(node);
  }

  @override
  void visitFormalParameterList(FormalParameterList node) {
    // A nested closure's parameter of the same name shadows it too.
    if (node.parameters.any((FormalParameter p) => p.name?.lexeme == name)) {
      found = true;
    }
    super.visitFormalParameterList(node);
  }
}

/// True when [node] reads parameter [name] of the private same-file
/// top-level function or method that directly encloses it, and every call
/// to that function passes an argument that [provenAt] proves non-empty.
///
/// Used for caller-side length checks: `if (xs.isEmpty) return; _pick(xs);`
/// with `_pick(List l) => l.first`. The callee must read the parameter
/// before any call or `await` (the caller still holds the list and that code
/// could empty it) and must never shrink, rebind or hand it off.
bool isParameterNonEmptyAtEveryCall(
  AstNode node,
  String name,
  bool Function(MethodInvocation call, Expression argument) provenAt,
) {
  final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
  final AstNode? owner = body?.parent;
  // A read inside a closure can run long after the call returned.
  final AstNode? declaration = owner is FunctionExpression
      ? owner.parent
      : owner;
  if (body == null || declaration == null) return false;
  final String? callee = switch (declaration) {
    FunctionDeclaration() => declaration.name.lexeme,
    MethodDeclaration() => declaration.name.lexeme,
    _ => null,
  };
  if (callee == null) return false;
  final _SameFileCallee? target = _sameFileCallee(declaration, callee);
  if (target == null || !identical(target.body, body)) return false;
  FormalParameter? param;
  for (final FormalParameter p in target.parameters.parameters) {
    if (p.name?.lexeme == name) param = p;
  }
  if (param == null || target.calls.isEmpty) return false;
  // A local of the same name in scope shadows the parameter.
  if (_declaringBody(node, name, includeParameters: false) != null) {
    return false;
  }
  if (!_keepsElements(body, name) || _hasEffectBetween(node, body.offset)) {
    return false;
  }
  for (final MethodInvocation call in target.calls) {
    final Expression? argument = target.argumentFor(call, param);
    if (argument == null || !provenAt(call, argument)) return false;
  }
  return true;
}

/// True when [argument] (a plain identifier passed in [call]) cannot have
/// been emptied between the start of the caller and the call, so a guard
/// found before the call still holds when the callee runs.
///
/// Conservative: the caller must be a top-level function, method or
/// constructor (not a closure or local function, which can run later); no
/// call or `await` may complete in the caller before [call]; no other
/// argument of [call] may run code; and the caller must never shrink,
/// rebind or hand off [argument] other than through [call] itself.
bool isStableUntilCall(MethodInvocation call, SimpleIdentifier argument) {
  final FunctionBody? body = call.thisOrAncestorOfType<FunctionBody>();
  final AstNode? owner = body?.parent;
  final bool isDeclarationBody =
      (owner is FunctionExpression &&
          owner.parent is FunctionDeclaration &&
          owner.parent?.parent is CompilationUnit) ||
      owner is MethodDeclaration ||
      owner is ConstructorDeclaration;
  if (body == null || !isDeclarationBody) return false;
  if (_hasEffectBetween(call, body.offset)) return false;
  // `_use(xs, reset())`: reset runs after the guard, before the callee.
  final _EffectFinder argEffects = _EffectFinder(call.end);
  for (final Argument a in call.argumentList.arguments) {
    if (!identical(a.argumentExpression, argument)) a.accept(argEffects);
  }
  if (argEffects.calls || argEffects.awaits) return false;
  final _ShrinkFinderExcept shrink = _ShrinkFinderExcept(
    argument.name,
    argument,
  );
  body.accept(shrink);
  return !shrink.mayShrink;
}

/// [_ShrinkFinder] that treats one reference (the argument handed to the
/// proven call) as harmless; every other hand-off still counts.
class _ShrinkFinderExcept extends _ShrinkFinder {
  _ShrinkFinderExcept(super.name, this.ignored);

  final Expression ignored;

  @override
  void visitExpression(Expression node) {
    if (identical(node, ignored)) return;
    super.visitExpression(node);
  }
}
