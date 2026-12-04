/// Caller tracing for "this call needs a try-catch" rules: decides whether
/// the error thrown inside a private helper is already handled by every
/// chain of callers in the same library.
///
/// Shared by `require_firebase_error_handling` and
/// `require_json_decode_try_catch` so both agree on what "handled by the
/// caller" means. References are matched by NAME across the whole unit, which
/// is a superset of the real references (same-named members of other classes,
/// shadowing locals). Requiring every match to be guarded is therefore
/// stricter than an element-exact check, never looser, and works in both the
/// resolved and the syntactic scan pass.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Whether an error leaving [body] is caught by every caller chain.
///
/// True only when [body] belongs to a library-private (or local) function
/// whose every reference is guarded, directly or through further private
/// helpers that pass the error on to their own guarded callers. A unit with
/// `part` / `part of` directives is rejected because callers may live in
/// another file of the same library.
bool hasOnlyGuardedCallers(FunctionBody body) {
  final AstNode root = body.root;
  if (root is! CompilationUnit) return false;
  if (root.directives.any(
    (Directive d) => d is PartDirective || d is PartOfDirective,
  )) {
    return false;
  }
  // An `async` body delivers the error through its Future; a plain body
  // throws straight out of the call.
  return _CallerTrace(root).isBodyHandled(body, viaFuture: body.isAsynchronous);
}

/// One search over a compilation unit; holds the cycle and memo state.
class _CallerTrace {
  _CallerTrace(this._unit);

  final CompilationUnit _unit;

  /// Names on the current search path. Meeting one again is a call cycle,
  /// which proves nothing, so it counts as unguarded.
  final Set<String> _path = <String>{};

  /// Names already proven, so a helper reached by two chains is not searched
  /// twice (which would also grow exponentially on long chains).
  final Set<(String, bool)> _proven = <(String, bool)>{};

  /// Whether the error leaving [body] is handled by all of its callers.
  /// [viaFuture] says whether it travels in a Future or is thrown directly.
  bool isBodyHandled(FunctionBody body, {required bool viaFuture}) {
    // `sync*` / `async*` run lazily, away from the call expression.
    if (body.isGenerator) return false;
    final String? name = _traceableFunctionName(body);
    return name != null && _isNameHandled(name, viaFuture);
  }

  /// Whether [name] has at least one reference and every reference is either
  /// a handled call or a tear-off stored in a traceable variable whose own
  /// references are all handled.
  bool _isNameHandled(String name, bool viaFuture) {
    final (String, bool) key = (name, viaFuture);
    if (_proven.contains(key)) return true;
    if (!_path.add(name)) return false;
    final List<SimpleIdentifier> refs = _RefCollector.collect(_unit, name);
    // An unreferenced helper has no caller handling to credit.
    final bool handled =
        refs.isNotEmpty &&
        refs.every((SimpleIdentifier ref) => _isRefHandled(ref, viaFuture));
    _path.remove(name);
    if (handled) _proven.add(key);
    return handled;
  }

  /// Whether this one use of a helper keeps its error handled.
  bool _isRefHandled(SimpleIdentifier ref, bool viaFuture) {
    final Expression? call = _invocationFor(ref);
    if (call != null) {
      return viaFuture
          ? _isFutureCallHandled(call)
          : _isThrowingCallHandled(call);
    }
    // Tear-off seam: `static Future<void> Function() _seam = _helper;`.
    final String? seam = _traceableTearOffVariable(ref);
    return seam != null && _isNameHandled(seam, viaFuture);
  }

  /// A call whose error arrives in the returned Future: it is handled by a
  /// chained handler or an awaiting try-catch, or passed on by `await` /
  /// `return` to this caller's own callers. A dropped Future is unhandled.
  bool _isFutureCallHandled(Expression call) {
    if (_hasChainedErrorHandler(call)) return true;
    AstNode child = call;
    AstNode? use = call.parent;
    while (use is ParenthesizedExpression) {
      child = use;
      use = use.parent;
    }
    final FunctionBody? body = call.thisOrAncestorOfType<FunctionBody>();
    if (body == null) return false;
    if (use is AwaitExpression) {
      return _isInTryWithCatch(use) || isBodyHandled(body, viaFuture: true);
    }
    // `return _f();` / `=> _f()` hands the Future up, unless the caller is
    // declared `void` and so cannot give anyone a Future to await.
    final bool returned =
        use is ReturnStatement ||
        (use is ExpressionFunctionBody && identical(use.expression, child));
    return returned &&
        !_isDeclaredVoid(body) &&
        isBodyHandled(body, viaFuture: true);
  }

  /// A call that throws synchronously: any enclosing try-catch in the same
  /// function handles it, otherwise it escapes to that function's callers.
  bool _isThrowingCallHandled(Expression call) {
    if (_isInTryWithCatch(call)) return true;
    final FunctionBody? body = call.thisOrAncestorOfType<FunctionBody>();
    return body != null && isBodyHandled(body, viaFuture: body.isAsynchronous);
  }

  /// Whether [node] chains `.catchError` / `.onError` onto its result. Each
  /// step must be the RECEIVER of the next, so a call merely passed as an
  /// argument is not credited with the handler.
  static bool _hasChainedErrorHandler(Expression node) {
    AstNode child = node;
    AstNode? parent = node.parent;
    while (parent is MethodInvocation && identical(parent.target, child)) {
      final String name = parent.methodName.name;
      if (name == 'catchError' || name == 'onError') return true;
      child = parent;
      parent = parent.parent;
    }
    return false;
  }

  /// Whether [node] sits in the protected block of a `try` that has a
  /// `catch`. A node in a catch or finally clause is not protected. The walk
  /// stops at the first function body: a try around a closure definition does
  /// not guard the closure's later run.
  static bool _isInTryWithCatch(AstNode node) {
    AstNode child = node;
    AstNode? parent = node.parent;
    while (parent != null && parent is! FunctionBody) {
      if (parent is TryStatement &&
          identical(parent.body, child) &&
          parent.catchClauses.isNotEmpty) {
        return true;
      }
      child = parent;
      parent = parent.parent;
    }
    return false;
  }

  /// Whether the method or function owning [body] is written as `void`.
  static bool _isDeclaredVoid(FunctionBody body) {
    final AstNode? owner = body.parent;
    final AstNode? declaration = owner?.parent;
    TypeAnnotation? type;
    if (owner is MethodDeclaration) type = owner.returnType;
    if (declaration is FunctionDeclaration) type = declaration.returnType;
    return type is NamedType && type.name.lexeme == 'void';
  }

  /// Name of the function owning [body] when all of its callers are
  /// guaranteed to be in this library: a `_private` method or top-level
  /// function, or a local function. Public names (callable from other
  /// libraries), closures, constructors, accessors and operators return null.
  static String? _traceableFunctionName(FunctionBody body) {
    final AstNode? owner = body.parent;
    if (owner is MethodDeclaration) {
      // Getters/setters/operators are not invoked by a call expression the
      // reference check understands.
      if (owner.isGetter || owner.isSetter || owner.isOperator) return null;
      final String name = owner.name.lexeme;
      return name.startsWith('_') ? name : null;
    }
    if (owner is FunctionExpression) {
      final AstNode? decl = owner.parent;
      if (decl is! FunctionDeclaration || decl.isGetter || decl.isSetter) {
        return null;
      }
      final String name = decl.name.lexeme;
      // A local function is only reachable inside its enclosing block.
      final bool isLocal = decl.parent is FunctionDeclarationStatement;
      return (isLocal || name.startsWith('_')) ? name : null;
    }
    return null;
  }

  /// The call expression that invokes [ref] directly, or null when [ref] is
  /// used any other way (tear-off, assignment, argument, comparison).
  ///
  /// Covers `_f()`, `this._f()`, `Cls._f()` (MethodInvocation) and the
  /// resolver's rewrite of a function-typed field call into a
  /// FunctionExpressionInvocation (`_seam()`, `Cls._seam()`).
  static Expression? _invocationFor(SimpleIdentifier ref) {
    final AstNode? parent = ref.parent;
    if (parent is MethodInvocation && identical(parent.methodName, ref)) {
      return parent;
    }
    AstNode callee = ref;
    if (parent is PrefixedIdentifier && identical(parent.identifier, ref)) {
      callee = parent;
    } else if (parent is PropertyAccess &&
        identical(parent.propertyName, ref)) {
      callee = parent;
    }
    final AstNode? invocation = callee.parent;
    if (invocation is FunctionExpressionInvocation &&
        identical(invocation.function, callee)) {
      return invocation;
    }
    return null;
  }

  /// When [ref] is the whole initializer of a variable (`_seam = _helper`),
  /// returns that variable's name if all of its uses are in this library:
  /// a `_private` name, a local variable, or a field annotated
  /// `@visibleForTesting` (the analyzer reports any production use of it
  /// outside this library). Otherwise null — the tear-off escapes.
  static String? _traceableTearOffVariable(SimpleIdentifier ref) {
    final AstNode? decl = ref.parent;
    if (decl is! VariableDeclaration || !identical(decl.initializer, ref)) {
      return null;
    }
    final String name = decl.name.lexeme;
    if (name.startsWith('_')) return name;
    final AstNode? holder = decl.parent?.parent;
    if (holder is VariableDeclarationStatement) return name;
    if (holder is FieldDeclaration || holder is TopLevelVariableDeclaration) {
      final NodeList<Annotation> metadata = (holder as AnnotatedNode).metadata;
      // Exact match on the annotation's final identifier so both
      // `@visibleForTesting` and `@meta.visibleForTesting` count.
      final bool visibleForTesting = metadata.any((Annotation a) {
        final Identifier id = a.name;
        final String simple = id is PrefixedIdentifier
            ? id.identifier.name
            : id.name;
        return simple == 'visibleForTesting';
      });
      return visibleForTesting ? name : null;
    }
    return null;
  }
}

/// Collects every [SimpleIdentifier] with one name in a compilation unit.
///
/// Identifiers inside doc-comment references (`[_helper]`) are skipped: they
/// are not code paths, and counting them would make every documented helper
/// look like it had an untraceable reference.
class _RefCollector extends RecursiveAstVisitor<void> {
  _RefCollector(this._name);

  final String _name;
  final List<SimpleIdentifier> _refs = <SimpleIdentifier>[];

  /// Returns all code references to [name] in [unit].
  static List<SimpleIdentifier> collect(CompilationUnit unit, String name) {
    final _RefCollector collector = _RefCollector(name);
    unit.accept(collector);
    return collector._refs;
  }

  @override
  void visitCommentReference(CommentReference node) {
    // Intentionally not descending: doc references are not calls.
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == _name) _refs.add(node);
  }
}
