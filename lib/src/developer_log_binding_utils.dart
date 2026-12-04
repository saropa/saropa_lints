/// Syntax-only recognition of calls to `dart:developer`'s `log()`.
///
/// Why this exists: an unresolved pass (the default scan, `parseString`) has
/// no elements, so a rule cannot ask which library a `log` call belongs to.
/// The answer is reconstructed from the file's import directives and its own
/// declarations. Whenever syntax leaves the binding in doubt the answer is
/// "no", so a rule keeps reporting instead of hiding a custom logger.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';

const String _developerUri = 'dart:developer';
const String _logName = 'log';

/// Named parameters of `dart:developer`'s `log()`. A call using any other
/// name is calling some other function.
const Set<String> _logNamedParameters = <String>{
  'time',
  'sequenceNumber',
  'level',
  'name',
  'zone',
  'error',
  'stackTrace',
};

/// True when the syntax around [node] shows that it calls the `log()` of
/// `dart:developer`, either bare (`log(...)`) or through an import prefix
/// (`developer.log(...)`).
///
/// Intended only for nodes whose element is unavailable; a resolved element
/// is authoritative and must be preferred. A `part` file has no imports of
/// its own, so it never matches.
bool isSyntacticDartDeveloperLog(MethodInvocation node) {
  if (node.methodName.name != _logName || node.isCascaded) return false;
  if (!_fitsLogSignature(node.argumentList)) return false;

  final CompilationUnit? unit = node.thisOrAncestorOfType<CompilationUnit>();
  if (unit == null) return false;
  final List<ImportDirective> imports = unit.directives
      .whereType<ImportDirective>()
      .toList();

  final Expression? target = node.target;
  if (target == null) {
    // A local `log` of any kind wins over an imported one.
    return _bindsBareLog(imports) && !_isDeclaredInScope(node, _logName);
  }
  if (target is! SimpleIdentifier) return false;
  // A variable or member named like the prefix hides the prefix.
  return _bindsPrefixedLog(imports, target.name) &&
      !_isDeclaredInScope(node, target.name);
}

/// `dart:developer`'s `log()` takes exactly one positional argument (the
/// message) plus the named parameters above. Rejecting other shapes keeps a
/// custom `log(error, stackTrace)` from another import reported.
bool _fitsLogSignature(ArgumentList arguments) {
  int positional = 0;
  for (final Argument argument in arguments.arguments) {
    if (argument is! NamedArgument) {
      positional++;
    } else if (!_logNamedParameters.contains(argument.name.lexeme)) {
      return false;
    }
  }
  return positional == 1;
}

/// True when an unprefixed `dart:developer` import brings `log` into scope
/// and no other unprefixed import is known to supply a competing `log`.
bool _bindsBareLog(List<ImportDirective> imports) {
  bool fromDeveloper = false;
  for (final ImportDirective import in imports) {
    if (import.prefix != null) continue;
    final String uri = import.uri.stringValue ?? '';
    if (uri == _developerUri) {
      fromDeveloper = fromDeveloper || _admitsLog(import);
    } else if (_mayCompeteForBareLog(import, uri)) {
      return false;
    }
  }
  return fromDeveloper;
}

/// Whether [import] is known to put a different `log` in the same namespace.
///
/// Another library's exports are invisible without resolution, so only the
/// certain cases count: an explicit `show log`, or `dart:math` (which is
/// known to export `log`). A plain import of an arbitrary package is not
/// treated as competing, otherwise almost every real file would be reported.
bool _mayCompeteForBareLog(ImportDirective import, String uri) {
  if (!_admitsLog(import)) return false;
  return uri == 'dart:math' ||
      import.combinators.whereType<ShowCombinator>().isNotEmpty;
}

/// True when [prefix] names a `dart:developer` import that admits `log`, and
/// no other library sharing the prefix could provide `log` instead (a
/// non-SDK library would take precedence over `dart:developer`).
bool _bindsPrefixedLog(List<ImportDirective> imports, String prefix) {
  bool fromDeveloper = false;
  for (final ImportDirective import in imports) {
    if (import.prefix?.name != prefix || !_admitsLog(import)) continue;
    if (import.uri.stringValue != _developerUri) return false;
    fromDeveloper = true;
  }
  return fromDeveloper;
}

/// Applies the `show` / `hide` combinators of [import] to the name `log`.
/// Every combinator must let the name through, as in the language.
bool _admitsLog(ImportDirective import) {
  for (final Combinator combinator in import.combinators) {
    if (combinator is ShowCombinator &&
        !combinator.shownNames.any((n) => n.name == _logName)) {
      return false;
    }
    if (combinator is HideCombinator &&
        combinator.hiddenNames.any((n) => n.name == _logName)) {
      return false;
    }
  }
  return true;
}

/// True when this file declares [name] somewhere lexically visible at [node]:
/// top level, an enclosing type's own members, a parameter or a local.
/// Inherited members are irrelevant because Dart looks up imports before
/// falling back to `this.name`.
bool _isDeclaredInScope(AstNode node, String name) {
  final Set<AstNode> enclosing = <AstNode>{};
  for (AstNode? n = node.parent; n != null; n = n.parent) {
    enclosing.add(n);
  }
  final _DeclarationScopeCollector collector = _DeclarationScopeCollector(name);
  node.root.accept(collector);
  return collector.scopes.any(enclosing.contains);
}

/// Records, for every declaration of [name] in a unit, the node that bounds
/// that declaration's visibility.
class _DeclarationScopeCollector extends RecursiveAstVisitor<void> {
  _DeclarationScopeCollector(this.name);

  /// The identifier being searched for.
  final String name;

  /// Scope nodes in which [name] is declared by this file.
  final List<AstNode> scopes = <AstNode>[];

  /// Stores [scope] when [token] declares the searched name.
  void _add(Token? token, AstNode? scope) {
    if (token?.lexeme == name && scope != null) scopes.add(scope);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    final AstNode? parent = node.parent;
    // A local function is wrapped in a statement; its scope is outside it.
    _add(
      node.name,
      parent is FunctionDeclarationStatement ? parent.parent : parent,
    );
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    // The parent is the type (or its body), which encloses every member.
    _add(node.name, node.parent);
    super.visitMethodDeclaration(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final AstNode? owner = node.parent?.parent;
    // Fields and top-level variables are visible across the owner's parent;
    // locals and loop variables only within the surrounding block or loop.
    final bool isMember =
        owner is FieldDeclaration || owner is TopLevelVariableDeclaration;
    _add(node.name, isMember ? owner?.parent : _localScope(node));
    super.visitVariableDeclaration(node);
  }

  @override
  void visitFormalParameterList(FormalParameterList node) {
    final AstNode? scope = _localScope(node);
    for (final FormalParameter parameter in node.parameters) {
      _add(parameter.name, scope);
    }
    super.visitFormalParameterList(node);
  }

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    _add(node.name, _localScope(node));
    super.visitDeclaredVariablePattern(node);
  }

  @override
  void visitDeclaredIdentifier(DeclaredIdentifier node) {
    _add(node.name, _localScope(node));
    super.visitDeclaredIdentifier(node);
  }

  @override
  void visitCatchClause(CatchClause node) {
    _add(node.exceptionParameter?.name, node);
    _add(node.stackTraceParameter?.name, node);
    super.visitCatchClause(node);
  }

  /// The nearest ancestor that limits the visibility of a local declaration.
  AstNode? _localScope(AstNode node) => node.thisOrAncestorMatching(
    (AstNode n) =>
        n is Block ||
        n is SwitchMember ||
        n is SwitchExpressionCase ||
        n is IfStatement ||
        n is IfElement ||
        n is ForStatement ||
        n is ForElement ||
        n is FunctionExpression ||
        n is MethodDeclaration ||
        n is ConstructorDeclaration ||
        // Names inside a function type bind nothing at any call site.
        n is GenericFunctionType,
  );
}
