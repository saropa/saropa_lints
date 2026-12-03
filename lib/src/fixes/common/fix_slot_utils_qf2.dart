// ignore_for_file: depend_on_referenced_packages

/// Shared guards for quick fixes that swap one expression for another and so
/// must prove the surrounding code still accepts the result.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// The type declared by the slot holding [node], independent of the value in
/// it. Null when nothing declares one (e.g. `final a = ...`), because changing
/// an inferred type could break later uses.
DartType? declaredSlotType(Expression node) {
  final parent = node.parent;
  if (parent is NamedArgument) return parent.correspondingParameter?.type;
  if (parent is ArgumentList) return node.correspondingParameter?.type;
  if (parent is VariableDeclaration) {
    final list = parent.parent;
    return list is VariableDeclarationList ? list.type?.type : null;
  }
  if (parent is ListLiteral) return _elementSlotType(parent);
  if (parent is ReturnStatement || parent is ExpressionFunctionBody) {
    return _declaredReturnType(node);
  }
  return null;
}

/// Element type demanded of a list: its explicit type argument, otherwise the
/// one required by the slot holding the list itself.
DartType? _elementSlotType(ListLiteral list) {
  final explicit = list.typeArguments?.arguments.firstOrNull;
  if (explicit != null) return explicit.type;
  final outer = declaredSlotType(list);
  return outer is InterfaceType ? outer.typeArguments.firstOrNull : null;
}

/// Declared return type of the function returning [node]. Closures, async
/// bodies, and generators yield null so no fix is offered for them.
DartType? _declaredReturnType(AstNode node) {
  final body = node.thisOrAncestorOfType<FunctionBody>();
  if (body == null || body.isGenerator || body.isAsynchronous) return null;
  final annotation = switch (body.parent) {
    final MethodDeclaration method => method.returnType,
    FunctionExpression(parent: final FunctionDeclaration declaration) =>
      declaration.returnType,
    _ => null,
  };
  return annotation?.type;
}

/// Whether a slot of [type] accepts any widget, so one widget class can be
/// swapped for another without a type error.
bool acceptsAnyWidget(DartType? type) {
  if (type is DynamicType) return true;
  if (type is! InterfaceType) return false;
  return type.isDartCoreObject || type.element.name == 'Widget';
}

/// Whether [name] resolves in the file, so generated code can mention it
/// without adding an import (a `show`/`hide` combinator can remove it).
bool isNameVisible(ResolvedUnitResult unit, String name) =>
    unit.libraryFragment.scope.lookup(name).getter != null;

/// Whether any comment sits after [begin] up to and including [end]. Rewrites
/// that rebuild text from parts would silently drop such comments.
bool hasCommentBetween(Token begin, Token end) {
  Token? token = begin;
  while (token != null && token.offset <= end.offset) {
    if (token != begin && token.precedingComments != null) return true;
    if (token == end || token.isEof) break;
    token = token.next;
  }
  return false;
}

/// Whether [node] is a compile-time constant expression, judged conservatively:
/// anything not recognized counts as non-constant.
bool isConstantExpression(Expression node) {
  return switch (node) {
    BooleanLiteral() || IntegerLiteral() || DoubleLiteral() => true,
    NullLiteral() || SimpleStringLiteral() || SymbolLiteral() => true,
    AdjacentStrings() => node.strings.every(isConstantExpression),
    PrefixExpression() =>
      node.operator.type == TokenType.MINUS &&
          isConstantExpression(node.operand),
    ParenthesizedExpression() => isConstantExpression(node.expression),
    InstanceCreationExpression() => node.isConst,
    TypedLiteral() => node.isConst,
    SimpleIdentifier() => _isConstReference(node.element),
    PrefixedIdentifier() => _isConstReference(node.identifier.element),
    PropertyAccess() => _isConstReference(node.propertyName.element),
    _ => false,
  };
}

/// Whether [element] names a `const` variable, field, or enum value.
bool _isConstReference(Element? element) {
  if (element is GetterElement) return element.variable.isConst;
  return element is VariableElement && element.isConst;
}
