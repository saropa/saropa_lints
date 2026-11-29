/// Naming and receiver-chain tests for subscription/entitlement holders, used
/// by `subscription_status_utils.dart`. Name based, so that the same answer is
/// reached with and without resolution.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';

/// Names that put a receiver in the purchase domain but also name plain data
/// types and enums (`Subscription.premium`).
const Set<String> _dataWords = <String>{
  'entitlement',
  'entitlements',
  'purchases',
  'subscription',
  'subscriptions',
};

/// Words in a receiver name that put it in the purchase domain.
const Set<String> _domainWords = <String>{
  ..._dataWords,
  'billing',
  'iap',
  'premium',
  'purchase',
};

/// Last words that make a domain name a stateful holder. Enum-like endings
/// (`Status`, `Plan`, `Tier`) are deliberately absent: `EntitlementStatus.x`
/// is a constant, not a runtime read. Bare `purchase` / `premium` are absent
/// because they name data records and UI flags.
const Set<String> _holderWords = <String>{
  ..._dataWords,
  'bloc', 'client', 'controller', 'cubit', 'gate', 'helper', 'manager', //
  'notifier', 'provider', 'repo', 'repository', 'service', 'store',
};

/// Member-name words that describe entitlement state. An allow-list, so that
/// `subscription.title` never silences the rule.
const Set<String> _statusWords = <String>{
  ..._dataWords,
  'access', 'active', 'allows', 'can', 'check', 'enabled', 'entitled', //
  'expiration', 'expired', 'expiry', 'free', 'gold', 'info', 'level', //
  'locked', 'member', 'paid', 'plan', 'plus', 'premium', 'pro', //
  'purchased', 'state', 'status', 'subscribed', 'subscriber', 'tier', //
  'trial', 'unlocked', 'valid', 'value', 'verified', 'verify', 'vip',
};

/// Members that only inspect their target (`entitlements.isNotEmpty`), so the
/// target's own name decides whether status was read.
const Set<String> _inspectors = <String>{
  'contains', 'containsKey', 'index', 'isEmpty', 'isNotEmpty', 'length', //
};

/// Splits `_subscriptionService` / `IAPManager` into their camelCase words.
final RegExp _wordPattern = RegExp(r'[A-Z]+(?![a-z])|[A-Z]?[a-z]+');

/// A capitalized name, ignoring privacy underscores, denotes a type.
final RegExp _typeName = RegExp('^_*[A-Z]');

/// Lower-cased camelCase words of [name].
List<String> _words(String name) => _wordPattern
    .allMatches(name)
    .map((Match m) => m.group(0)!.toLowerCase())
    .toList();

/// True when [name] ends like a stateful object and mentions the domain.
bool _isHolderName(String name) {
  final List<String> words = _words(name);
  if (words.isEmpty || !_holderWords.contains(words.last)) return false;

  // `RevenueCat` splits into two words, neither of which is a domain word.
  return words.any(_domainWords.contains) ||
      words.join().contains('revenuecat');
}

/// True for `context.read<SubscriptionBloc>()` / `getIt<EntitlementService>()`.
bool _hasHolderTypeArgument(TypeArgumentList? arguments) =>
    arguments != null &&
    arguments.arguments.any(
      (TypeAnnotation a) => a is NamedType && _isHolderName(a.name.lexeme),
    );

/// True for `ref.read(subscriptionProvider)`, where the argument names it.
bool _isProviderRead(MethodInvocation node) {
  final String method = node.methodName.name;
  if (method != 'read' && method != 'watch') return false;
  final Object? first = node.argumentList.arguments.firstOrNull;
  return first is Expression && chainHasHolder(first);
}

/// True when a call itself yields a holder: a DI lookup, or a construction
/// that an unresolved parse represents as a method call.
bool _callYieldsHolder(MethodInvocation node) {
  final String method = node.methodName.name;
  final bool isLookup =
      node.target == null ||
      const <String>{'find', 'get', 'of', 'read', 'watch'}.contains(method);

  return (_typeName.hasMatch(method) && _isHolderName(method)) ||
      (isLookup && _hasHolderTypeArgument(node.typeArguments)) ||
      _isProviderRead(node);
}

/// True when any link of a receiver chain is a holder, so that
/// `EntitlementService.instance.status` is recognized as well.
bool chainHasHolder(Expression? target) => switch (target) {
  SimpleIdentifier() => _isHolderName(target.name),
  PrefixedIdentifier() =>
    _isHolderName(target.prefix.name) || _isHolderName(target.identifier.name),
  PropertyAccess() =>
    _isHolderName(target.propertyName.name) ||
        chainHasHolder(target.realTarget),
  // `service.of(context).isPro` as well as lookups and constructions.
  MethodInvocation() =>
    _callYieldsHolder(target) || chainHasHolder(target.realTarget),
  // `getIt<X>()` when `getIt` is a callable object rather than a function.
  FunctionExpressionInvocation() => _hasHolderTypeArgument(
    target.typeArguments,
  ),
  InstanceCreationExpression() => _isHolderName(
    target.constructorName.type.name.lexeme,
  ),
  // Wrappers around a holder do not change what is being read.
  PostfixExpression() => chainHasHolder(target.operand),
  ParenthesizedExpression() => chainHasHolder(target.expression),
  AwaitExpression() => chainHasHolder(target.expression),
  _ => false,
};

/// The receiver of a member access, or null for anything else.
Expression? _targetOf(Expression node) => switch (node) {
  PrefixedIdentifier() => node.prefix,
  PropertyAccess() => node.realTarget,
  MethodInvocation() => node.realTarget,
  PostfixExpression() => node.operand,
  _ => null,
};

/// The accessed member's name (or the identifier itself).
String? _memberName(Expression node) => switch (node) {
  SimpleIdentifier() => node.name,
  PrefixedIdentifier() => node.identifier.name,
  PropertyAccess() => node.propertyName.name,
  MethodInvocation() => node.methodName.name,
  _ => null,
};

/// True when the member read by [node] describes entitlement state.
bool isStatusMember(Expression node) {
  final String? name = _memberName(node);
  if (name == null) return false;

  if (_inspectors.contains(name)) {
    final Expression? target = _targetOf(node);
    return target != null && isStatusMember(target);
  }
  return _words(name).any(_statusWords.contains);
}

/// First identifier of a chain: `info` for `info.plan.isActive`.
String? rootName(Expression node) {
  if (node is SimpleIdentifier) return node.name;
  final Expression? target = _targetOf(node);
  return target == null ? null : rootName(target);
}

/// A `const` member (including an enum value) never changes at runtime. With
/// no element (unresolved), a member of a data-named type such as
/// `Subscription.premium` is assumed to be an enum constant.
bool _isConstantRead(SimpleIdentifier member, Expression receiver) {
  final Element? element = member.element;
  if (element != null) {
    return element is PropertyAccessorElement && element.variable.isConst;
  }
  final String? name = _memberName(receiver);
  if (name == null || !_typeName.hasMatch(name)) return false;
  final List<String> words = _words(name);
  return words.isNotEmpty && _dataWords.contains(words.last);
}

/// True when [node] is a runtime read of entitlement state from a holder.
bool isStatusRead(Expression node) => switch (node) {
  PrefixedIdentifier() =>
    chainHasHolder(node.prefix) &&
        isStatusMember(node) &&
        !_isConstantRead(node.identifier, node.prefix),
  PropertyAccess() =>
    chainHasHolder(node.realTarget) &&
        isStatusMember(node) &&
        !_isConstantRead(node.propertyName, node.realTarget),
  // `ref.read(subscriptionProvider)` returns the state itself.
  MethodInvocation() =>
    _isProviderRead(node) ||
        (chainHasHolder(node.realTarget) && isStatusMember(node)),
  _ => false,
};
