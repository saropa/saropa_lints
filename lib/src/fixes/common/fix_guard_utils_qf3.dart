// ignore_for_file: depend_on_referenced_packages

/// Safety checks shared by fixes that must refuse to produce broken or lossy
/// rewrites.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/precedence.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';

/// The element that [name] resolves to at the library's top level, or null.
Element? visibleElement(ResolvedUnitResult unit, String name) =>
    unit.libraryFragment.scope.lookup(name).getter;

/// Whether [node] has a comment between its first and last token. Rebuilding
/// the node from its operands would silently drop such a comment.
bool hasInnerComment(AstNode node) {
  Token? token = node.beginToken;
  while (token != null && token != node.endToken) {
    token = token.next;
    if (token?.precedingComments != null) return true;
  }
  return false;
}

/// Whether replacing [node] with an expression of precedence [precedence]
/// needs parentheses to keep the surrounding expression's grouping.
bool needsParentheses(Expression node, Precedence precedence) {
  final parent = node.parent;
  if (parent is! Expression || parent is ParenthesizedExpression) return false;
  return parent.precedence >= precedence;
}
