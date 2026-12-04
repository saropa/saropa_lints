/// Analysis shared by the Firebase rules in `firebase_rules.dart` and their
/// quick fixes, so detection and rewrite cannot disagree.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// The whole-name pattern asserted by `firebase_messaging` for FCM topics.
final RegExp fcmTopicPattern = RegExp(r'^[a-zA-Z0-9\-_.~%]{1,900}$');

/// Server-API path prefix that is not part of a client-side topic name.
const String fcmTopicsPrefix = '/topics/';

/// The amount operand of a read-modify-write [value] stored under [key], or
/// null when the expression is not a counter update.
///
/// Requiring one operand to read the very field being written is what keeps
/// ordinary arithmetic (`'total': subtotal + tax`) silent.
Expression? firestoreCounterAmount(BinaryExpression value, Expression key) {
  final String op = value.operator.lexeme;
  if (op != '+' && op != '-') return null;
  if (key is! StringLiteral) return null;
  final String? keyText = key.stringValue;
  if (keyText == null) return null;
  // Dot paths (`stats.likes`) name the field by their last segment.
  final String field = _normalizeField(keyText.split('.').last);

  if (_isCounterPair(value.leftOperand, value.rightOperand, field)) {
    return value.rightOperand;
  }
  // `1 + likes` is a counter too; `1 - likes` is not, so only for `+`.
  if (op == '+' &&
      _isCounterPair(value.rightOperand, value.leftOperand, field)) {
    return value.leftOperand;
  }
  return null;
}

/// True when the old value in the counter [value], stored under [key], is
/// demonstrably the same field of the document [target] refers to, and any
/// `??` fallback is zero.
///
/// Only then does `FieldValue.increment` write the same result: a value copied
/// from another object (`template.version + 1`) or a non-zero fallback
/// (`(data['stock'] ?? 100) - 1`) would silently change what is stored.
bool isCounterReadFromTarget(
  BinaryExpression value,
  Expression key,
  Expression target,
) {
  final Expression? amount = firestoreCounterAmount(value, key);
  final String? field = key is StringLiteral ? key.stringValue : null;
  if (amount == null || field == null) return false;
  final Expression read = identical(amount, value.rightOperand)
      ? value.leftOperand
      : value.rightOperand;
  return _readsTargetField(read, field, target);
}

/// True when [read] resolves to `snapshot[field]` / `snapshot.get(field)` on a
/// snapshot of [target], possibly through `final` locals.
bool _readsTargetField(Expression read, String field, Expression target) {
  final Expression e = read.unParenthesized;
  if (e is BinaryExpression && e.operator.lexeme == '??') {
    return _isZero(e.rightOperand) &&
        _readsTargetField(e.leftOperand, field, target);
  }
  final Expression? inner = _unwrap(e);
  if (inner != null) return _readsTargetField(inner, field, target);
  if (e is SimpleIdentifier) {
    final Expression? source = _finalLocalInitializer(e);
    return source != null && _readsTargetField(source, field, target);
  }
  if (e is IndexExpression) {
    return _isString(e.index, field) && _isTargetSnapshot(e.realTarget, target);
  }
  if (e is MethodInvocation && e.methodName.name == 'get') {
    final Argument? first = e.argumentList.arguments.firstOrNull;
    return first is Expression &&
        _isString(first, field) &&
        _isTargetSnapshot(e.realTarget, target);
  }
  return false;
}

/// True when [source] is a snapshot, or the data map, of the document that
/// [target] writes.
bool _isTargetSnapshot(Expression? source, Expression target) {
  if (source == null) return false;
  final Expression e = source.unParenthesized;
  final Expression? inner = _unwrap(e);
  if (inner != null) return _isTargetSnapshot(inner, target);
  if (e is AwaitExpression) return _isTargetSnapshot(e.expression, target);
  if (e is SimpleIdentifier) {
    // `snapshot.reference.update(...)` writes the document that was read.
    if (_isReferenceOf(target, e)) return true;
    final Expression? value = _finalLocalInitializer(e);
    return value != null && _isTargetSnapshot(value, target);
  }
  if (e is! MethodInvocation) return false;
  if (e.methodName.name == 'data') {
    return _isTargetSnapshot(e.realTarget, target);
  }
  if (e.methodName.name != 'get') return false;
  final Argument? first = e.argumentList.arguments.firstOrNull;
  // `transaction.get(ref)` names the document as its argument.
  if (first is Expression && _isSameDocument(first, target)) return true;
  // `ref.get()` fetches the document; `snap.get('x')` reads a field instead.
  return first is! StringLiteral && _isSameDocument(e.realTarget, target);
}

/// The operand of a cast or null assertion, which do not change the source.
Expression? _unwrap(Expression e) {
  if (e is AsExpression) return e.expression;
  if (e is PostfixExpression && e.operator.lexeme == '!') return e.operand;
  return null;
}

/// True when [e] is the string literal [text].
bool _isString(Expression e, String text) =>
    e is StringLiteral && e.stringValue == text;

/// True for a literal zero, the value `increment` assumes for a missing field.
bool _isZero(Expression e) {
  final Expression value = e.unParenthesized;
  return (value is IntegerLiteral && value.value == 0) ||
      (value is DoubleLiteral && value.value == 0);
}

/// True when [target] is `snapshot.reference` for that same [snapshot].
bool _isReferenceOf(Expression target, SimpleIdentifier snapshot) {
  final (Expression? owner, String? member) = switch (target) {
    PrefixedIdentifier() => (target.prefix, target.identifier.name),
    PropertyAccess() => (target.realTarget, target.propertyName.name),
    _ => (null, null),
  };
  return member == 'reference' &&
      owner is SimpleIdentifier &&
      owner.element == snapshot.element;
}

/// True when both expressions are written alike and bind to the same elements.
bool _isSameDocument(Expression? read, Expression written) {
  if (read == null || read.toSource() != written.toSource()) return false;
  // `doc()` without an id creates a new document on every call.
  if (written.toSource().contains('.doc()')) return false;
  final _ElementCollector a = _ElementCollector();
  final _ElementCollector b = _ElementCollector();
  read.accept(a);
  written.accept(b);
  // Identical source guarantees both lists have the same length.
  for (int i = 0; i < a.elements.length; i++) {
    if (a.elements[i] != b.elements[i]) return false;
  }
  return true;
}

/// The initializer of the `final` local that [use] reads; null for anything
/// that could have been reassigned or came from outside the function.
Expression? _finalLocalInitializer(SimpleIdentifier use) {
  final Element? element = use.element;
  if (element is! LocalVariableElement) return null;
  if (!element.isFinal && !element.isConst) return null;
  final _DeclarationFinder finder = _DeclarationFinder(element);
  use.root.accept(finder);
  return finder.initializer;
}

/// Gathers the elements an expression names, in source order.
class _ElementCollector extends RecursiveAstVisitor<void> {
  final List<Element?> elements = <Element?>[];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    elements.add(node.element);
  }
}

/// Finds the initializer of the variable declaring [element].
class _DeclarationFinder extends RecursiveAstVisitor<void> {
  _DeclarationFinder(this.element);

  final Element element;
  Expression? initializer;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.declaredFragment?.element == element) {
      initializer = node.initializer;
    }
    super.visitVariableDeclaration(node);
  }
}

/// True when [read] reads [field] and [amount] is a plausible step size.
bool _isCounterPair(Expression read, Expression amount, String field) {
  final (String name, bool fromDocument)? source = _readSource(read);
  if (source == null || _normalizeField(source.$1) != field) return false;
  final Expression step = amount.unParenthesized;
  if (step is IntegerLiteral || step is DoubleLiteral) return true;
  // A variable step is only trusted when the read is visibly from document
  // data; two plain locals are too often unrelated arithmetic.
  final DartType? type = step.staticType;
  return source.$2 &&
      type != null &&
      (type.isDartCoreInt || type.isDartCoreDouble || type.isDartCoreNum);
}

/// The field name [expression] reads, and whether it is a document-data read
/// (`data['x']`, `snap.get('x')`). Strips `??`, `as`, `!` and parentheses.
(String, bool)? _readSource(Expression expression) {
  final Expression e = expression.unParenthesized;
  if (e is BinaryExpression && e.operator.lexeme == '??') {
    return _readSource(e.leftOperand);
  }
  if (e is AsExpression) return _readSource(e.expression);
  if (e is PostfixExpression && e.operator.lexeme == '!') {
    return _readSource(e.operand);
  }
  if (e is SimpleIdentifier) return (e.name, false);
  if (e is PrefixedIdentifier) return (e.identifier.name, false);
  if (e is PropertyAccess) return (e.propertyName.name, false);
  Expression? lookup;
  if (e is IndexExpression) lookup = e.index;
  if (e is MethodInvocation && e.methodName.name == 'get') {
    final Argument? first = e.argumentList.arguments.firstOrNull;
    if (first is Expression) lookup = first;
  }
  final String? name = lookup is StringLiteral ? lookup.stringValue : null;
  return name == null ? null : (name, true);
}

/// Folds naming noise so `current_likes`, `oldLikes` and `likes` compare
/// equal.
String _normalizeField(String name) => name
    .toLowerCase()
    .replaceAll('_', '')
    .replaceFirst(RegExp(r'^(current|previous|prev|old|existing)(?=.)'), '');
