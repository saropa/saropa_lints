/// Walks one resolved unit and collects every reference into a package
/// library, with the named arguments passed at call sites (plan 3.4).
///
/// Collection only: deciding which API a reference belongs to needs async
/// library loads, so it happens afterwards in `ApiResolver`. Each reference
/// is kept once per (element, offset): several AST nodes can resolve to
/// the same element at the same spot (an invocation and its method name, a
/// constructor and its name identifier), and counting both would double
/// every call.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

import 'element_facts.dart';

/// One collected reference.
class RawReference {
  /// Creates a reference.
  const RawReference(this.element, this.offset, this.namedArguments);

  /// Element as resolved (canonicalized later).
  final Element element;

  /// Offset of the reference's name in the file.
  final int offset;

  /// Named arguments passed at this site; empty for non-calls.
  final List<String> namedArguments;
}

/// Collects references to elements declared in [packages].
class UsageVisitor extends RecursiveAstVisitor<void> {
  /// Creates a visitor; [packages] holds every installed package name, so
  /// re-exports through a counted package are seen even though the
  /// declaring package itself is not counted.
  UsageVisitor(this.packages);

  /// Installed package names (filter applied before any expensive work).
  final Set<String> packages;

  /// Collected references in visit order.
  final List<RawReference> references = [];

  final Set<(Element, int)> _seen = {};

  /// Records [element] at [offset] if it lives in an installed package.
  /// The first record at a spot wins, so call-site visitors that run
  /// before their children attach the named arguments.
  void _add(Element? element, int offset, [List<String> named = const []]) {
    if (element == null) return;
    final uri = element.library?.uri;
    if (uri == null || uri.scheme != 'package') return;
    final segments = uri.pathSegments;
    if (segments.isEmpty || !packages.contains(segments.first)) return;
    // Deduplicate on the canonical element so a compound assignment's
    // getter read and setter write of one field count as one reference.
    if (!_seen.add((canonicalElement(element), offset))) return;
    references.add(RawReference(element, offset, named));
  }

  /// Names of the named arguments in [list], in source order.
  static List<String> _named(ArgumentList? list) => [
    if (list != null)
      for (final arg in list.arguments)
        if (arg is NamedArgument) arg.name.lexeme,
  ];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    // A declaration's own name is not a reference to it.
    if (!node.inDeclarationContext()) _add(node.element, node.offset);
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitNamedType(NamedType node) {
    // Type names are tokens, not identifiers, so they need their own hook;
    // this covers annotations of variables, `extends`, `with`,
    // `implements` and `on` clauses (subclassing counts as use).
    _add(node.element, node.name.offset);
    super.visitNamedType(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName;
    _add(name.element, _constructorOffset(name), _named(node.argumentList));
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitConstructorName(ConstructorName node) {
    // Tear-offs (`Foo.new`) and redirections; calls were recorded above
    // with their named arguments and are deduplicated here.
    _add(node.element, _constructorOffset(node));
    super.visitConstructorName(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName;
    _add(name.element, name.offset, _named(node.argumentList));
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    // `obj(...)` calling a package `call` method, or a getter returning a
    // function: the invoked element carries the named arguments.
    _add(node.element, node.argumentList.offset, _named(node.argumentList));
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitAnnotation(Annotation node) {
    // `@Foo(x: 1)` calls a constructor; `@foo` reads a constant, which the
    // name identifier already records.
    if (node.arguments != null) {
      _add(node.element, node.name.offset, _named(node.arguments));
    }
    super.visitAnnotation(node);
  }

  @override
  void visitSuperConstructorInvocation(SuperConstructorInvocation node) {
    _add(node.element, node.offset, _named(node.argumentList));
    super.visitSuperConstructorInvocation(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // The assigned name's identifier does not resolve to the setter, so
    // the write (and the read of a compound `+=`) is taken from here.
    final offset = _nameOffset(node.leftHandSide);
    _add(node.writeElement, offset);
    _add(node.readElement, offset);
    _add(node.element, node.operator.offset);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    // Operators declared by a package type (`a + b` on a package class).
    _add(node.element, node.operator.offset);
    super.visitBinaryExpression(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    _add(node.element, node.leftBracket.offset);
    super.visitIndexExpression(node);
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    _recordImplicitSuper(node);
    super.visitConstructorDeclaration(node);
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    // A class without constructors gets a synthetic one that calls the
    // superclass's unnamed constructor; plan 3.4 counts that implicit
    // call as use of the superclass constructor.
    final element = node.declaredFragment?.element;
    if (element != null) {
      for (final constructor in element.constructors) {
        // The origin flag is this element model's spelling of "synthetic"
        // (`Element.isSynthetic` no longer exists).
        if (constructor.isOriginImplicitDefault) {
          _add(
            constructor.superConstructor,
            node.firstTokenAfterCommentAndMetadata.offset,
          );
        }
      }
    }
    super.visitClassDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _recordOverrides(node);
    super.visitMethodDeclaration(node);
  }

  /// Records the implicit `super()` of a generative constructor with no
  /// explicit super or redirecting initializer.
  void _recordImplicitSuper(ConstructorDeclaration node) {
    final element = node.declaredFragment?.element;
    if (element == null || element.isFactory) return;
    final explicit = node.initializers.any(
      (i) =>
          i is SuperConstructorInvocation ||
          i is RedirectingConstructorInvocation,
    );
    if (explicit || node.redirectedConstructor != null) return;
    _add(
      element.superConstructor,
      node.firstTokenAfterCommentAndMetadata.offset,
    );
  }

  /// Records each package member [node] overrides (plan 3.4: overriding
  /// counts as use, e.g. `build` of a package widget base class).
  void _recordOverrides(MethodDeclaration node) {
    final element = node.declaredFragment?.element;
    final owner = element?.enclosingElement;
    if (element == null || owner is! InterfaceElement) return;
    final name = element.name;
    if (name == null || node.isStatic) return;
    for (final supertype in owner.allSupertypes) {
      final type = supertype.element;
      final Element? overridden = node.isGetter
          ? type.getGetter(name)
          : node.isSetter
          ? type.getSetter(name)
          : type.getMethod(name);
      _add(overridden, node.name.offset);
    }
  }

  /// Offset of a constructor reference: the constructor name when written
  /// (`Foo.named`), else the type name (`Foo()` is `Foo.new`).
  static int _constructorOffset(ConstructorName node) =>
      node.name?.offset ?? node.type.name.offset;

  /// Offset of the assigned name in an assignment target, so the setter
  /// lands on the same spot an identifier visit would use.
  static int _nameOffset(Expression target) => switch (target) {
    PrefixedIdentifier(:final identifier) => identifier.offset,
    PropertyAccess(:final propertyName) => propertyName.offset,
    IndexExpression(:final leftBracket) => leftBracket.offset,
    _ => target.offset,
  };
}
