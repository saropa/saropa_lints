/// Analysis shared by the Firebase rules in `firebase_rules.dart` and their
/// quick fixes, so detection and rewrite cannot disagree.
library;

import 'package:analyzer/dart/ast/ast.dart';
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
