// ignore_for_file: depend_on_referenced_packages

/// Same-file name lookup for `avoid_listview_without_item_extent`.
///
/// Finds what a name used by an `itemBuilder` refers to inside the current
/// file. Lookup is syntactic so it behaves the same on resolved (IDE) and
/// unresolved (scan CLI) ASTs.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../../analyzer_compat.dart';

/// What a name resolves to within one file. A declaration with neither a
/// [helper] nor an [initializer] still matters: it shadows outer names.
class SameFileDeclaration {
  /// Creates a lookup result; pass nothing for an opaque shadowing name.
  const SameFileDeclaration({this.helper, this.initializer});

  /// Set when the name is a method, function, or local closure that can be
  /// inspected.
  final SameFileHelper? helper;

  /// Set when the name is a local variable declared with a value.
  final Expression? initializer;
}

/// A method or function declared in the same file as the code using it.
class SameFileHelper {
  /// Captures the two parts of a declaration that decide what it builds.
  const SameFileHelper(this.body, this.returnType);

  /// The code to inspect for returned widgets.
  final FunctionBody body;

  /// The written return type; null when omitted.
  final TypeAnnotation? returnType;

  /// The method behind `target.name`, where [target] is `this`, `super`, or
  /// the name of a type declared in this file. Null for any other object,
  /// because its method must not be matched to a same-named local one.
  static SameFileHelper? member(Expression target, String name) {
    if (target is ThisExpression || target is SuperExpression) {
      final AstNode? type = _enclosingType(target);
      if (type == null) return null;
      // `super.x` skips the type's own override.
      return _inherited(
        type,
        name,
        <AstNode>{},
        skipOwn: target is SuperExpression,
      )?.helper;
    }
    if (target is! SimpleIdentifier) return null;
    // A variable or parameter with this name is an object, not the type.
    if (lookUp(target, target.name) != null) return null;
    final AstNode? type = _typeNamed(target, target.name);
    if (type == null) return null;
    // Only static members are reachable through a type name.
    return _ownMember(type, name, isStatic: true)?.helper;
  }

  /// Walks outward from [from] the way Dart scoping does: parameters and
  /// locals, then members of the enclosing type (including in-file
  /// supertypes), then top-level declarations. Null when the file declares no
  /// such name.
  static SameFileDeclaration? lookUp(AstNode from, String name) {
    // The child is tracked because an if-case binds in only some branches.
    AstNode child = from;
    for (AstNode? n = from.parent; n != null; child = n, n = n.parent) {
      final SameFileDeclaration? found = _declaredBy(n, child, name);
      if (found != null) return found;
    }
    return null;
  }

  /// The declaration of [name] that [node] puts in scope for [child], if any.
  static SameFileDeclaration? _declaredBy(
    AstNode node,
    AstNode child,
    String name,
  ) {
    // A parameter, pattern binding, or loop/catch variable hides any outer
    // helper of that name, and its value is unknown here.
    if (_bindsOpaquely(node, name) || _patternBinds(node, child, name)) {
      return const SameFileDeclaration();
    }
    if (node is Block) return _inStatements(node.statements, name);
    // A switch case body declares locals without a surrounding Block.
    if (node is SwitchMember) return _inStatements(node.statements, name);
    if (node is CompilationUnit) return _topLevel(node, name);
    if (_membersOf(node) != null) {
      return _inherited(node, name, <AstNode>{});
    }
    return null;
  }

  /// True when [node] introduces [name] as a parameter, loop variable, or
  /// caught exception.
  static bool _bindsOpaquely(AstNode node, String name) {
    final FormalParameterList? parameters = switch (node) {
      FunctionExpression() => node.parameters,
      MethodDeclaration() => node.parameters,
      ConstructorDeclaration() => node.parameters,
      _ => null,
    };
    if (parameters != null &&
        parameters.parameters.any(
          (FormalParameter p) => p.name?.lexeme == name,
        )) {
      return true;
    }
    final ForLoopParts? loop = switch (node) {
      ForStatement() => node.forLoopParts,
      ForElement() => node.forLoopParts,
      _ => null,
    };
    if (loop is ForEachPartsWithDeclaration) {
      return loop.loopVariable.name.lexeme == name;
    }
    if (loop is ForPartsWithDeclarations) {
      return loop.variables.variables.any(
        (VariableDeclaration v) => v.name.lexeme == name,
      );
    }
    return node is CatchClause &&
        (node.exceptionParameter?.name.lexeme == name ||
            node.stackTraceParameter?.name.lexeme == name);
  }

  /// True when a pattern attached to [node] binds [name] where [child] is.
  static bool _patternBinds(AstNode node, AstNode child, String name) {
    // if-case bindings reach the guard and then-branch, never the else-branch.
    final DartPattern? pattern = switch (node) {
      IfStatement()
          when child == node.thenStatement || child == node.caseClause =>
        node.caseClause?.guardedPattern.pattern,
      IfElement() when child == node.thenElement || child == node.caseClause =>
        node.caseClause?.guardedPattern.pattern,
      SwitchExpressionCase() => node.guardedPattern.pattern,
      SwitchPatternCase() => node.guardedPattern.pattern,
      ForStatement() => _loopPattern(node.forLoopParts),
      ForElement() => _loopPattern(node.forLoopParts),
      _ => null,
    };
    return pattern != null && _declaresVariable(pattern, name);
  }

  /// The pattern of `for (final (a, b) in x)` style loops.
  static DartPattern? _loopPattern(ForLoopParts parts) => switch (parts) {
    ForEachPartsWithPattern() => parts.pattern,
    ForPartsWithPattern() => parts.variables.pattern,
    _ => null,
  };

  /// True when [pattern], at any depth, declares a variable called [name].
  static bool _declaresVariable(DartPattern pattern, String name) {
    final _PatternBindingFinder finder = _PatternBindingFinder(name);
    pattern.accept(finder);
    return finder.found;
  }

  /// A local function or variable declared directly in [statements].
  static SameFileDeclaration? _inStatements(
    List<Statement> statements,
    String name,
  ) {
    for (final Statement s in statements) {
      // `final (row, _) = pair;` binds names with no inspectable value.
      if (s is PatternVariableDeclarationStatement &&
          _declaresVariable(s.declaration.pattern, name)) {
        return const SameFileDeclaration();
      }
      if (s is FunctionDeclarationStatement &&
          s.functionDeclaration.name.lexeme == name) {
        return _fromFunction(s.functionDeclaration);
      }
      if (s is VariableDeclarationStatement) {
        for (final VariableDeclaration v in s.variables.variables) {
          if (v.name.lexeme == name) {
            return _fromVariable(v);
          }
        }
      }
    }
    return null;
  }

  /// A local variable; one holding a closure is callable like a function.
  static SameFileDeclaration _fromVariable(VariableDeclaration v) {
    final Expression? value = v.initializer;
    return SameFileDeclaration(
      initializer: value,
      helper: value is FunctionExpression
          ? SameFileHelper(value.body, null)
          : null,
    );
  }

  /// A top-level function, or a top-level variable that only shadows.
  static SameFileDeclaration? _topLevel(CompilationUnit unit, String name) {
    for (final CompilationUnitMember d in unit.declarations) {
      if (d is FunctionDeclaration && d.name.lexeme == name) {
        return _fromFunction(d);
      }
      if (d is TopLevelVariableDeclaration &&
          d.variables.variables.any((v) => v.name.lexeme == name)) {
        return const SameFileDeclaration();
      }
    }
    return null;
  }

  /// Getters and setters are not callable helpers, but still claim the name.
  static SameFileDeclaration _fromFunction(FunctionDeclaration f) {
    if (f.isGetter || f.isSetter) return const SameFileDeclaration();
    return SameFileDeclaration(
      helper: SameFileHelper(f.functionExpression.body, f.returnType),
    );
  }

  /// A member [type] declares itself. Fields and getters yield an opaque
  /// result so they shadow top-level functions. A non-null [isStatic] limits
  /// the search to static (true) or instance (false) members.
  static SameFileDeclaration? _ownMember(
    AstNode type,
    String name, {
    bool? isStatic,
  }) {
    for (final ClassMember m in _membersOf(type) ?? const <ClassMember>[]) {
      if (m is MethodDeclaration && m.name.lexeme == name) {
        if (isStatic != null && m.isStatic != isStatic) continue;
        if (m.isGetter || m.isSetter) return const SameFileDeclaration();
        return SameFileDeclaration(
          helper: SameFileHelper(m.body, m.returnType),
        );
      }
      if (m is FieldDeclaration &&
          (isStatic == null || m.isStatic == isStatic) &&
          m.fields.variables.any((v) => v.name.lexeme == name)) {
        return const SameFileDeclaration();
      }
    }
    return null;
  }

  /// [type]'s member, falling back to mixins and superclasses declared in this
  /// file. An abstract declaration is used only when no in-file supertype
  /// implements it. [seen] stops a malformed cyclic hierarchy from looping.
  /// [isStatic] is false while walking supertypes: statics are not inherited.
  static SameFileDeclaration? _inherited(
    AstNode type,
    String name,
    Set<AstNode> seen, {
    bool skipOwn = false,
    bool? isStatic,
  }) {
    if (!seen.add(type)) return null;
    SameFileDeclaration? abstractOnly;
    if (!skipOwn) {
      final SameFileDeclaration? own = _ownMember(
        type,
        name,
        isStatic: isStatic,
      );
      if (own != null) {
        if (!_isAbstract(own)) return own;
        abstractOnly = own;
      }
    }
    for (final NamedType superType in _superTypesOf(type)) {
      // A prefixed name refers to another library, never to this file.
      if (superType.importPrefix != null) continue;
      final AstNode? declaration = _typeNamed(type, superType.name.lexeme);
      if (declaration == null) continue;
      final SameFileDeclaration? found = _inherited(
        declaration,
        name,
        seen,
        isStatic: false,
      );
      if (found == null) continue;
      if (!_isAbstract(found)) return found;
      abstractOnly ??= found;
    }
    return abstractOnly;
  }

  /// True for a method declared without a body.
  static bool _isAbstract(SameFileDeclaration d) =>
      d.helper?.body is EmptyFunctionBody;

  /// Supertypes that can contribute an implementation, in Dart lookup order
  /// (last mixin first, then the superclass). `implements` inherits no code.
  static List<NamedType> _superTypesOf(AstNode type) {
    if (type is ClassDeclaration) {
      return <NamedType>[
        ...?type.withClause?.mixinTypes.reversed,
        ?type.extendsClause?.superclass,
      ];
    }
    if (type is MixinDeclaration) {
      return <NamedType>[...?type.onClause?.superclassConstraints];
    }
    if (type is EnumDeclaration) {
      return <NamedType>[...?type.withClause?.mixinTypes.reversed];
    }
    return const <NamedType>[];
  }

  /// The nearest type-like declaration containing [node].
  static AstNode? _enclosingType(AstNode node) {
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (_membersOf(n) != null) return n;
    }
    return null;
  }

  /// The type-like declaration called [name] in [from]'s file.
  static AstNode? _typeNamed(AstNode from, String name) {
    final CompilationUnit? unit = from.thisOrAncestorOfType<CompilationUnit>();
    for (final CompilationUnitMember d
        in unit?.declarations ?? const <CompilationUnitMember>[]) {
      if (_typeNameOf(d) == name) return d;
    }
    return null;
  }

  /// Members of a type-like declaration, or null when [node] is not one.
  static List<ClassMember>? _membersOf(AstNode node) {
    if (node is ClassDeclaration) return node.bodyMembers;
    if (node is MixinDeclaration) return node.bodyMembers;
    if (node is EnumDeclaration) return node.bodyMembers;
    if (node is ExtensionDeclaration) return node.bodyMembers;
    if (node is ExtensionTypeDeclaration) return node.bodyMembers;
    return null;
  }

  /// Name used to qualify a static member of [node], if it has one.
  static String? _typeNameOf(AstNode node) {
    if (node is ClassDeclaration) return node.nameToken.lexeme;
    if (node is MixinDeclaration) return node.name.lexeme;
    if (node is EnumDeclaration) return node.nameToken.lexeme;
    if (node is ExtensionDeclaration) return node.name?.lexeme;
    if (node is ExtensionTypeDeclaration) return node.nameToken.lexeme;
    return null;
  }
}

/// Looks for a variable called [name] declared anywhere inside a pattern.
class _PatternBindingFinder extends RecursiveAstVisitor<void> {
  _PatternBindingFinder(this.name);

  /// The identifier being searched for.
  final String name;

  /// Set once a matching declaration is visited.
  bool found = false;

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    if (node.name.lexeme == name) found = true;
    super.visitDeclaredVariablePattern(node);
  }
}
