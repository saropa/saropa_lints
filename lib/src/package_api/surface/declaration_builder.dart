/// Turns one exported top-level declaration into surface declarations:
/// the declaration itself plus, for types, every public member.
library;

import 'package:analyzer/dart/ast/ast.dart';

import '../contract/api_id.dart';
import '../contract/surface_file.dart';
import '../contract/type_model.dart';
import '../contract/wire_enums.dart';
import 'ast_text.dart';
import 'build_context.dart';
import 'library_index.dart';
import 'member_builder.dart';

/// Builds top-level declarations and delegates members.
class DeclarationBuilder {
  /// Creates a builder over [ctx].
  DeclarationBuilder(this.ctx) : _members = MemberBuilder(ctx);

  /// Shared extraction state.
  final BuildContext ctx;

  final MemberBuilder _members;

  /// Every surface declaration [decl] contributes when exported by
  /// [libraries] (sorted, non-empty).
  List<SurfaceDeclaration> build(TopDecl decl, List<String> libraries) {
    final m = decl.node;
    // Local shorthands: every branch below builds the declaration itself
    // with the same libraries and file, and members with the same owner.
    SurfaceDeclaration top(
      DeclarationKind kind, {
      String? type,
      TypeParameterList? typeParameters,
      List<ApiParameter> parameters = const [],
      List<String> supertypes = const [],
      ExtensionOn? extensionOn,
    }) => _top(
      decl,
      libraries,
      kind,
      type: type,
      typeParameters: typeParametersOf(typeParameters),
      parameters: parameters,
      supertypes: supertypes,
      extensionOn: extensionOn,
    );
    OwnerInfo owner(List<ClassMember> members, {ExtensionOn? on}) => OwnerInfo(
      decl: decl,
      name: decl.name,
      libraries: libraries,
      members: members,
      extensionOn: on,
    );
    switch (m) {
      case ClassDeclaration():
        final o = owner(m.body.members);
        return [
          top(
            DeclarationKind.classKind,
            typeParameters: m.namePart.typeParameters,
            supertypes: supertypesOf(
              superclass: m.extendsClause?.superclass,
              withClause: m.withClause,
              implementsClause: m.implementsClause,
            ),
          ),
          ..._classMembers(m, o),
        ];
      case ClassTypeAlias():
        return [
          top(
            DeclarationKind.classKind,
            typeParameters: m.typeParameters,
            supertypes: supertypesOf(
              superclass: m.superclass,
              withClause: m.withClause,
              implementsClause: m.implementsClause,
            ),
          ),
        ];
      case MixinDeclaration():
        return [
          top(
            DeclarationKind.mixinKind,
            typeParameters: m.typeParameters,
            supertypes: supertypesOf(
              onClause: m.onClause,
              implementsClause: m.implementsClause,
            ),
          ),
          ..._members.members(owner(m.body.members), constructors: false),
        ];
      case EnumDeclaration():
        final o = owner(m.body.members);
        return [
          top(
            DeclarationKind.enumKind,
            typeParameters: m.namePart.typeParameters,
            supertypes: supertypesOf(
              withClause: m.withClause,
              implementsClause: m.implementsClause,
            ),
          ),
          ..._members.enumConstants(o, m.body.constants),
          ..._members.members(o, factoriesOnly: true),
        ];
      case ExtensionDeclaration():
        final on = _extensionOn(decl, m);
        return [
          top(
            DeclarationKind.extension,
            typeParameters: m.typeParameters,
            extensionOn: on,
          ),
          ..._members.members(
            owner(m.body.members, on: on),
            constructors: false,
          ),
        ];
      case ExtensionTypeDeclaration():
        final primary = extensionTypePrimary(m);
        final o = owner(m.body.members);
        return [
          top(
            DeclarationKind.extensionType,
            typeParameters: primary.typeParameters,
            supertypes: supertypesOf(implementsClause: m.implementsClause),
          ),
          // The representation parameter is always a field.
          ..._members.primaryConstructor(
            o,
            primary,
            allParametersAreFields: true,
          ),
          ..._members.members(o),
        ];
      case GenericTypeAlias():
        return [
          top(
            DeclarationKind.typedef,
            type: m.type.toSource(),
            typeParameters: m.typeParameters,
          ),
        ];
      case FunctionTypeAlias():
        // Legacy `typedef void F(int x);` is written in the modern form so
        // migrating a typedef to `=` syntax is not reported as a change.
        final ret = m.returnType?.toSource() ?? 'dynamic';
        return [
          top(
            DeclarationKind.typedef,
            type: '$ret Function${m.parameters.toSource()}',
            typeParameters: m.typeParameters,
          ),
        ];
      case FunctionDeclaration():
        final fn = m.functionExpression;
        final kind = m.isGetter
            ? DeclarationKind.getter
            : m.isSetter
            ? DeclarationKind.setter
            : DeclarationKind.function;
        // Top-level callables have nothing to inherit a type from: an
        // omitted return type is dynamic (void for a setter).
        return [
          top(
            kind,
            type: m.returnType?.toSource() ?? (m.isSetter ? 'void' : 'dynamic'),
            typeParameters: fn.typeParameters,
            parameters: parametersOf(fn.parameters),
          ),
        ];
      case TopLevelVariableDeclaration():
        return [_variable(decl, libraries, m)];
      default:
        return const [];
    }
  }

  /// Class members, the primary constructor, and the implicit default
  /// constructor of a concrete class that declares none.
  List<SurfaceDeclaration> _classMembers(ClassDeclaration m, OwnerInfo o) {
    final part = m.namePart;
    final out = <SurfaceDeclaration>[
      if (part is PrimaryConstructorDeclaration)
        ..._members.primaryConstructor(o, part, allParametersAreFields: false),
      ..._members.members(o),
    ];
    final declaresConstructor =
        part is PrimaryConstructorDeclaration ||
        m.body.members.any((c) => c is ConstructorDeclaration);
    // Abstract and sealed classes cannot be instantiated, so they have no
    // callable implicit constructor to list.
    final concrete = m.abstractKeyword == null && m.sealedKeyword == null;
    if (!declaresConstructor && concrete) {
      out.add(_members.implicitConstructor(o));
    }
    return out;
  }

  /// A top-level variable, typed from its declaration or initializer.
  SurfaceDeclaration _variable(
    TopDecl decl,
    List<String> libraries,
    TopLevelVariableDeclaration m,
  ) {
    final v = decl.variable!;
    final type =
        m.variables.type?.toSource() ??
        literalType(v.initializer) ??
        (v.initializer == null ? 'dynamic' : null);
    final d = _top(decl, libraries, DeclarationKind.variable, type: type);
    if (type == null) ctx.inferred.add(d.id);
    return d;
  }

  /// The `on` clause of a named extension as a structured type.
  ExtensionOn? _extensionOn(TopDecl decl, ExtensionDeclaration m) {
    final extended = m.onClause?.extendedType;
    final lib = ctx.index.library(decl.libraryUri);
    if (extended == null || lib == null) return null;
    final params = typeParametersOf(m.typeParameters);
    return ExtensionOn(
      typeParameters: params,
      type: ctx.scope.typeRef(extended, lib, {
        for (final t in params) t.name,
      }, onUnresolved: (name) => ctx.unresolved.add('${decl.name}: $name')),
    );
  }

  /// Assembles one top-level declaration.
  SurfaceDeclaration _top(
    TopDecl decl,
    List<String> libraries,
    DeclarationKind kind, {
    String? type,
    List<TypeParameterInfo> typeParameters = const [],
    List<ApiParameter> parameters = const [],
    List<String> supertypes = const [],
    ExtensionOn? extensionOn,
  }) {
    final node = decl.node;
    return SurfaceDeclaration(
      id: apiIdFor(ctx.packageName, libraries, decl.name)!,
      kind: kind,
      qualifiedName: decl.name,
      libraries: libraries,
      declaredIn: decl.source.declaredIn,
      typeParameters: typeParameters,
      parameters: parameters,
      type: type,
      supertypes: supertypes,
      extensionOn: extensionOn,
      deprecation: deprecationOf(node.metadata),
      docSummary: docSummary(node.documentationComment),
    );
  }
}
