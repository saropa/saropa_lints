/// State shared by the top-level and member builders during one
/// extraction: the package name, the type scope, and the gaps found
/// (types only resolution could supply) that end up as warnings.
library;

import 'package:analyzer/dart/ast/ast.dart';

import 'ast_text.dart';
import 'library_index.dart';
import 'member_builder.dart';
import 'type_scope.dart';

/// How deep an omitted `super.x` type is chased up the superclass chain
/// before giving up; real hierarchies inside one package are shallow,
/// and the cap guards against a malformed cyclic hierarchy.
const int _maxSuperDepth = 8;

/// Shared extraction state.
class BuildContext {
  /// Creates the context.
  BuildContext({
    required this.packageName,
    required this.index,
    required this.scope,
  });

  /// Package being described (for the id rule).
  final String packageName;

  /// Library facts, to reach a superclass's library.
  final LibraryIndex index;

  /// Type name resolution.
  final TypeScope scope;

  /// Ids whose `type` is null because it is inferred by the compiler.
  final List<String> inferred = [];

  /// `declaration id: type name` pairs whose element could not be found.
  final List<String> unresolved = [];

  /// The type of a constructor parameter written without one: `this.x`
  /// takes field `x`'s type, `super.x` the matching superclass
  /// constructor parameter's type. Null (caller writes `dynamic`, as the
  /// contract says for an omitted type) when the declaration is outside
  /// this package or itself untyped.
  String? omittedParameterType(
    OwnerInfo owner,
    ConstructorDeclaration ctor,
    FormalParameter param,
  ) => _omitted(owner.decl, owner.members, ctor, param, 0);

  /// [omittedParameterType] for a class given by its declaration, so the
  /// super chain can recurse into classes that are not owners being built.
  String? _omitted(
    TopDecl cls,
    List<ClassMember> members,
    ConstructorDeclaration ctor,
    FormalParameter param,
    int depth,
  ) {
    if (depth > _maxSuperDepth) return null;
    if (param is FieldFormalParameter) {
      return fieldType(members, param.name.lexeme);
    }
    if (param is! SuperFormalParameter) return null;
    final superDecl = _superclassOf(cls);
    final superNode = superDecl?.node;
    if (superDecl == null || superNode is! ClassDeclaration) return null;
    final target = _superTarget(superNode, ctor);
    final match = target == null ? null : _matching(ctor, target, param);
    if (match == null) return null;
    return match.type?.toSource() ??
        _omitted(superDecl, superNode.body.members, target!, match, depth + 1);
  }

  /// Declared (or literal-inferred) type of field [name] in [members].
  String? fieldType(List<ClassMember> members, String name) {
    for (final f in members.whereType<FieldDeclaration>()) {
      for (final v in f.fields.variables) {
        if (v.name.lexeme == name) {
          return f.fields.type?.toSource() ?? literalType(v.initializer);
        }
      }
    }
    return null;
  }

  /// The in-package superclass of [cls], or null.
  TopDecl? _superclassOf(TopDecl cls) {
    final node = cls.node;
    final named = node is ClassDeclaration
        ? node.extendsClause?.superclass
        : null;
    final lib = index.library(cls.libraryUri);
    if (named == null || lib == null) return null;
    return scope.findDecl(
      lib,
      named.name.lexeme,
      named.importPrefix?.name.lexeme,
    );
  }

  /// The superclass constructor [ctor] invokes: the one its
  /// `super.name(...)` initializer names, else the unnamed one.
  ConstructorDeclaration? _superTarget(
    ClassDeclaration superNode,
    ConstructorDeclaration ctor,
  ) {
    final call = ctor.initializers.whereType<SuperConstructorInvocation>();
    final wanted = call.isEmpty ? null : call.first.constructorName?.name;
    for (final c
        in superNode.body.members.whereType<ConstructorDeclaration>()) {
      if (c.name?.lexeme == wanted) return c;
    }
    return null;
  }

  /// The parameter of [target] that `super.x` parameter [param] of
  /// [ctor] forwards to: same name when named, same position among
  /// positional super parameters otherwise.
  FormalParameter? _matching(
    ConstructorDeclaration ctor,
    ConstructorDeclaration target,
    SuperFormalParameter param,
  ) {
    final targets = target.parameters.parameters;
    if (param.isNamed) {
      return targets
          .where((t) => t.isNamed && t.name?.lexeme == param.name.lexeme)
          .firstOrNull;
    }
    final positionalSupers = ctor.parameters.parameters
        .where((p) => p is SuperFormalParameter && p.isPositional)
        .toList();
    final at = positionalSupers.indexOf(param);
    final positional = targets.where((t) => t.isPositional).toList();
    return at >= 0 && at < positional.length ? positional[at] : null;
  }
}
