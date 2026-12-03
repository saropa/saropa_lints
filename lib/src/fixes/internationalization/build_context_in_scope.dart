// ignore_for_file: depend_on_referenced_packages

/// Answers "may a quick fix write `context` here and get a BuildContext?".
///
/// Deliberately conservative: any doubt returns false, because a wrong true
/// produces a fix that breaks the build.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

const String _name = 'context';

/// Whether the identifier `context` at [node] is a non-nullable BuildContext.
/// The nearest declaration wins, mirroring Dart's shadowing rules.
bool hasBuildContextInScope(AstNode node) {
  // Pattern, loop, and catch bindings have narrow scopes that are not modeled
  // below; if one reuses the name anywhere in this declaration, give up.
  final root = node.thisOrAncestorMatching((n) => n.parent is CompilationUnit);
  final finder = _NarrowBindingFinder();
  root?.accept(finder);
  if (finder.found) return false;

  AstNode child = node;
  for (var parent = node.parent; parent != null; parent = parent.parent) {
    if (parent is Block) {
      final local = _localDeclaration(parent.statements, child);
      if (local != null) return local;
    } else if (parent is SwitchMember) {
      final local = _localDeclaration(parent.statements, child);
      if (local != null) return local;
    } else if (parent is FunctionExpression) {
      final param = _parameter(parent.parameters);
      if (param != null) return param;
    } else if (parent is MethodDeclaration) {
      return _parameter(parent.parameters) ?? _fromMethod(parent);
    } else if (parent is ConstructorDeclaration) {
      // Without a parameter there is no usable `context` during construction.
      return parent.constKeyword == null &&
          (_parameter(parent.parameters) ?? false);
    } else if (parent is FieldDeclaration) {
      // Only a late instance field initializer may read instance members.
      return !parent.isStatic &&
          parent.fields.isLate &&
          _fromEnclosingType(parent.fields.variables.first);
    }
    child = parent;
  }
  return false;
}

/// Checks [statements] for a local named `context`. Null when there is none;
/// false when it is declared after [use], which would not compile.
bool? _localDeclaration(List<Statement> statements, AstNode use) {
  for (final statement in statements) {
    if (statement is VariableDeclarationStatement) {
      for (final variable in statement.variables.variables) {
        if (variable.name.lexeme != _name) continue;
        final element = variable.declaredFragment?.element;
        return statement.end <= use.offset &&
            element is VariableElement &&
            _isBuildContext(element.type);
      }
    }
    if (statement is FunctionDeclarationStatement &&
        statement.functionDeclaration.name.lexeme == _name) {
      return false;
    }
  }
  return null;
}

/// Null when no parameter is named `context`, else whether it qualifies.
bool? _parameter(FormalParameterList? parameters) {
  for (final parameter in parameters?.parameters ?? <FormalParameter>[]) {
    if (parameter.name?.lexeme != _name) continue;
    return _isBuildContext(parameter.declaredFragment?.element.type);
  }
  return null;
}

/// Whether [method] can use an inherited `context` getter (e.g. `State`).
bool _fromMethod(MethodDeclaration method) {
  if (method.isStatic) return false;
  // Inherited-widget lookups throw at runtime in these lifecycle methods.
  const unsafe = <String>{'initState', 'dispose'};
  if (unsafe.contains(method.name.lexeme)) return false;
  final element = method.declaredFragment?.element;
  return _hasContextGetter(element?.enclosingElement, element?.library);
}

/// Same lookup as [_fromMethod], starting from a field [variable].
bool _fromEnclosingType(VariableDeclaration variable) {
  final element = variable.declaredFragment?.element;
  return _hasContextGetter(element?.enclosingElement, element?.library);
}

/// Whether [type] declares or inherits a BuildContext getter named `context`.
bool _hasContextGetter(Element? type, LibraryElement? library) {
  if (type is! InterfaceElement || library == null) return false;
  final getter = type.thisType.lookUpGetter(_name, library);
  return _isBuildContext(getter?.returnType);
}

/// Matches by name so the check holds for any Flutter SDK layout.
bool _isBuildContext(DartType? type) =>
    type is InterfaceType &&
    type.element.name == 'BuildContext' &&
    type.nullabilitySuffix == NullabilitySuffix.none;

/// Finds pattern, loop, or catch bindings named `context`.
class _NarrowBindingFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    if (node.name.lexeme == _name) found = true;
    super.visitDeclaredVariablePattern(node);
  }

  @override
  void visitDeclaredIdentifier(DeclaredIdentifier node) {
    if (node.name.lexeme == _name) found = true;
    super.visitDeclaredIdentifier(node);
  }

  @override
  void visitForPartsWithDeclarations(ForPartsWithDeclarations node) {
    final names = node.variables.variables.map((v) => v.name.lexeme);
    if (names.any((n) => n == _name)) found = true;
    super.visitForPartsWithDeclarations(node);
  }

  @override
  void visitCatchClause(CatchClause node) {
    if (node.exceptionParameter?.name.lexeme == _name ||
        node.stackTraceParameter?.name.lexeme == _name) {
      found = true;
    }
    super.visitCatchClause(node);
  }
}
