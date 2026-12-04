/// Element-exact lookups of declarations in the current compilation unit, for
/// rules that need to read what a called function returns.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

/// The body of the function or method that [call] invokes, when it is
/// declared in the same compilation unit. Null when unresolved or elsewhere.
FunctionBody? sameUnitBodyOf(MethodInvocation call) {
  final Element? element = call.methodName.element?.baseElement;
  if (element == null) return null;
  final _DeclarationFinder finder = _DeclarationFinder(element);
  call.root.accept(finder);
  return finder.body;
}

/// The declaration of [variable] in the unit containing [from], or null.
VariableDeclaration? sameUnitVariable(AstNode from, Element variable) {
  final _DeclarationFinder finder = _DeclarationFinder(variable);
  from.root.accept(finder);
  return finder.variable;
}

/// Every value [body] can return, ignoring returns inside nested closures and
/// local functions.
List<Expression> returnedExpressions(FunctionBody body) {
  if (body is ExpressionFunctionBody) return <Expression>[body.expression];
  final _ReturnFinder finder = _ReturnFinder();
  body.visitChildren(finder);
  return finder.values;
}

/// Finds the declaration whose element is [target].
class _DeclarationFinder extends RecursiveAstVisitor<void> {
  _DeclarationFinder(this.target);

  final Element target;
  FunctionBody? body;
  VariableDeclaration? variable;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.declaredFragment?.element == target) body = node.body;
    super.visitMethodDeclaration(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (node.declaredFragment?.element == target) {
      body = node.functionExpression.body;
    }
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    // Locals expose their element on the same property as fields.
    if (node.declaredFragment?.element == target) variable = node;
    super.visitVariableDeclaration(node);
  }
}

/// Gathers returned expressions of one function body.
class _ReturnFinder extends RecursiveAstVisitor<void> {
  final List<Expression> values = <Expression>[];

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // A closure's return is not this function's return. Local functions are
    // covered too, since their body hangs off a FunctionExpression.
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    final Expression? value = node.expression;
    if (value != null) values.add(value);
    super.visitReturnStatement(node);
  }
}
