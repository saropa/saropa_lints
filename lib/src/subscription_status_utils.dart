/// AST detection of a subscription/entitlement status read that gates UI.
///
/// Used by `require_subscription_status_check`. A fixed list of API names
/// (`checkStatus`, `FutureBuilder`, ...) cannot cover app-defined services, so
/// a `build` that reads `EntitlementService.status` into a condition was
/// reported although it verifies status.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'subscription_holder_utils.dart';

/// True when [body] reads state from an entitlement/subscription holder and
/// that value takes part in a decision (directly or through a local), or
/// listens to such a holder through a `listenable:` argument.
///
/// Merely mentioning the holder is not enough: `SubscriptionService.upgrade()`
/// or `Text(subscriptionService.title)` decide nothing. Neither does a test
/// inside an event handler, which runs after the content is already shown.
bool readsSubscriptionStatus(FunctionBody body) {
  final _StatusReadVisitor visitor = _StatusReadVisitor();
  body.accept(visitor);

  // The local case covers `final paying = Service.isPro; if (paying) ...`.
  return visitor.isVerified ||
      visitor.statusLocals.any(visitor.conditionNames.contains);
}

/// Binary operators whose operands take part in a decision.
const Set<TokenType> _decisionOperators = <TokenType>{
  TokenType.EQ_EQ,
  TokenType.BANG_EQ,
  TokenType.AMPERSAND_AMPERSAND,
  TokenType.BAR_BAR,
  TokenType.GT,
  TokenType.GT_EQ,
  TokenType.LT,
  TokenType.LT_EQ,
};

/// `onTap`, `onPressed`, ... (not `only` or `onboarding`).
final RegExp _handlerName = RegExp(r'^on[A-Z]');

/// Climbs past wrappers that pass the value through unchanged: parentheses,
/// `await`, `!` and `??`.
AstNode _unwrap(AstNode node) {
  AstNode current = node;
  AstNode? parent = current.parent;
  while (parent is ParenthesizedExpression ||
      parent is AwaitExpression ||
      parent is PostfixExpression ||
      (parent is BinaryExpression &&
          parent.operator.type == TokenType.QUESTION_QUESTION)) {
    current = parent!;
    parent = current.parent;
  }
  return current;
}

/// True when the value of [node] decides something: it is compared, combined
/// logically, negated, type tested, or is the subject of an `if` / ternary /
/// `switch`.
bool _isInDecision(AstNode node) {
  final AstNode child = _unwrap(node);
  final AstNode? parent = child.parent;

  return switch (parent) {
    BinaryExpression() => _decisionOperators.contains(parent.operator.type),
    PrefixExpression() => parent.operator.type == TokenType.BANG,
    IsExpression() => parent.expression == child,
    ConditionalExpression() => parent.condition == child,
    IfStatement() => parent.expression == child,
    IfElement() => parent.expression == child,
    SwitchStatement() => parent.expression == child,
    SwitchExpression() => parent.expression == child,
    _ => false,
  };
}

/// Name of the local that receives the value of [node], by declaration or by a
/// later assignment; null when it is not stored.
String? _storedInto(AstNode node) {
  final AstNode value = _unwrap(node);
  final AstNode? parent = value.parent;
  if (parent is VariableDeclaration) return parent.name.lexeme;
  if (parent is! AssignmentExpression || parent.rightHandSide != value) {
    return null;
  }
  final Expression left = parent.leftHandSide;
  return left is SimpleIdentifier ? left.name : null;
}

/// True when [node] is the callback of an `on...:` argument, possibly chosen
/// by a conditional (`onTap: enabled ? () {} : null`).
bool _isEventHandler(FunctionExpression node) {
  AstNode? parent = node.parent;
  while (parent is ParenthesizedExpression ||
      parent is ConditionalExpression ||
      parent is BinaryExpression) {
    parent = parent!.parent;
  }
  return parent is NamedArgument && _handlerName.hasMatch(parent.name.lexeme);
}

/// Collects status reads, the locals they are stored in, and the names that
/// are used to make decisions.
class _StatusReadVisitor extends RecursiveAstVisitor<void> {
  bool isVerified = false;
  final Set<String> statusLocals = <String>{};
  final Set<String> conditionNames = <String>{};

  /// Records [node] when it is a status read that is decided on or stored, and
  /// remembers the root of a decided chain so `info.isActive` links to `info`.
  void _check(Expression node) {
    final bool decides = _isInDecision(node);
    // `info.title.isEmpty` must not link: only status members count.
    if (decides && isStatusMember(node)) {
      final String? root = rootName(node);
      if (root != null) conditionNames.add(root);
    }
    if (!isStatusRead(node)) return;
    if (decides) {
      isVerified = true;
      return;
    }
    final String? local = _storedInto(node);
    if (local != null) statusLocals.add(local);
  }

  /// Covers the two-part reads `holder.member` and `local.member`.
  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    _check(node);
    super.visitPrefixedIdentifier(node);
  }

  /// Covers longer chains such as `Service.instance.isPro`.
  @override
  void visitPropertyAccess(PropertyAccess node) {
    _check(node);
    super.visitPropertyAccess(node);
  }

  /// Covers status methods (`hasAccess()`) and provider reads.
  @override
  void visitMethodInvocation(MethodInvocation node) {
    _check(node);
    super.visitMethodInvocation(node);
  }

  /// Needed because a bare name used in a decision may be a stored status.
  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_isInDecision(node)) conditionNames.add(node.name);
    super.visitSimpleIdentifier(node);
  }

  /// Overridden to skip event handlers, which do not gate what `build` shows.
  /// Builder closures do gate it and are still visited.
  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!_isEventHandler(node)) super.visitFunctionExpression(node);
  }

  /// `ValueListenableBuilder(valueListenable: EntitlementService.status, ...)`
  /// rebuilds on every status change, which is itself a status check.
  @override
  void visitNamedArgument(NamedArgument node) {
    final String name = node.name.lexeme;
    if ((name == 'valueListenable' || name == 'listenable') &&
        chainHasHolder(node.argumentExpression)) {
      isVerified = true;
    }
    super.visitNamedArgument(node);
  }
}
