/// Members of classes, mixins, enums, extensions and extension types:
/// constructors, methods, getters, setters and fields.
library;

import 'package:analyzer/dart/ast/ast.dart';

import '../contract/api_id.dart';
import '../contract/surface_file.dart';
import '../contract/type_model.dart';
import '../contract/wire_enums.dart';
import 'ast_text.dart';
import 'build_context.dart';
import 'library_index.dart';

/// The type that owns a set of members.
class OwnerInfo {
  /// Creates an owner record.
  const OwnerInfo({
    required this.decl,
    required this.name,
    required this.libraries,
    required this.members,
    this.extensionOn,
  });

  /// The owner's top-level declaration.
  final TopDecl decl;

  /// Owner name (the part before the `.` in qualified names).
  final String name;

  /// Exporting libraries, shared by every member.
  final List<String> libraries;

  /// Body members, used to read field types for `this.x` parameters.
  final List<ClassMember> members;

  /// Extensions only: copied onto every member (plan 4.3.1).
  final ExtensionOn? extensionOn;
}

/// Builds member declarations.
class MemberBuilder {
  /// Creates a builder sharing [ctx] with the top-level builder.
  MemberBuilder(this.ctx);

  /// Shared extraction state.
  final BuildContext ctx;

  /// Public members of [owner]; constructors only when [constructors]
  /// (enum generative constructors cannot be invoked, so enums pass
  /// `factoriesOnly`).
  List<SurfaceDeclaration> members(
    OwnerInfo owner, {
    bool constructors = true,
    bool factoriesOnly = false,
  }) {
    final out = <SurfaceDeclaration>[];
    for (final m in owner.members) {
      if (m is ConstructorDeclaration) {
        if (!constructors || (factoriesOnly && m.factoryKeyword == null)) {
          continue;
        }
        final c = _constructor(owner, m);
        if (c != null) out.add(c);
      } else if (m is MethodDeclaration) {
        final d = _method(owner, m);
        if (d != null) out.add(d);
      } else if (m is FieldDeclaration) {
        out.addAll(_fields(owner, m));
      }
    }
    return out;
  }

  /// The constructor a class without one gets implicitly (`Owner.new`).
  /// Listed because `Owner()` is callable public API that usage counting
  /// and the differ must be able to name.
  SurfaceDeclaration implicitConstructor(OwnerInfo owner) => _make(
    owner,
    'new',
    DeclarationKind.constructor,
    isStatic: false,
    annotated: null,
  );

  /// A primary constructor (`class P(int x)`, `extension type E(int v)`)
  /// plus the fields its declaring parameters introduce.
  List<SurfaceDeclaration> primaryConstructor(
    OwnerInfo owner,
    PrimaryConstructorDeclaration primary, {
    required bool allParametersAreFields,
  }) {
    final name = primary.constructorName?.name.lexeme;
    if (name != null && name.startsWith('_')) return const [];
    final params = primary.formalParameters;
    final out = [
      _make(
        owner,
        name ?? unnamedConstructorName,
        DeclarationKind.constructor,
        isStatic: false,
        annotated: null,
        parameters: parametersOf(params),
      ),
    ];
    for (final p in params.parameters) {
      final fieldName = p.name?.lexeme;
      final declares =
          allParametersAreFields ||
          p.finalKeyword != null ||
          p.varKeyword != null;
      if (!declares || fieldName == null || fieldName.startsWith('_')) {
        continue;
      }
      out.add(
        _make(
          owner,
          fieldName,
          DeclarationKind.field,
          isStatic: false,
          annotated: p,
          type: p.type?.toSource() ?? 'dynamic',
        ),
      );
    }
    return out;
  }

  /// Enum values, listed as static fields of the enum's own type.
  List<SurfaceDeclaration> enumConstants(
    OwnerInfo owner,
    List<EnumConstantDeclaration> constants,
  ) => [
    for (final c in constants)
      _make(
        owner,
        c.name.lexeme,
        DeclarationKind.field,
        isStatic: true,
        annotated: c,
        type: owner.name,
      ),
  ];

  /// One constructor, or null when private.
  SurfaceDeclaration? _constructor(OwnerInfo owner, ConstructorDeclaration c) {
    final name = c.name?.lexeme;
    if (name != null && name.startsWith('_')) return null;
    return _make(
      owner,
      name ?? unnamedConstructorName,
      DeclarationKind.constructor,
      isStatic: false,
      annotated: c,
      parameters: parametersOf(
        c.parameters,
        omitted: (p) => ctx.omittedParameterType(owner, c, p),
      ),
    );
  }

  /// One method, getter, setter or operator, or null when private.
  SurfaceDeclaration? _method(OwnerInfo owner, MethodDeclaration m) {
    final raw = m.name.lexeme;
    if (raw.startsWith('_')) return null;
    final kind = m.isGetter
        ? DeclarationKind.getter
        : m.isSetter
        ? DeclarationKind.setter
        : DeclarationKind.method;
    // Setters are named `x=` so a getter/setter pair gets two ids.
    final name = m.isSetter ? '$raw=' : raw;
    var type = m.returnType?.toSource();
    if (type == null) {
      if (m.isSetter) {
        type = 'void';
      } else if (m.isStatic || owner.extensionOn != null) {
        // Nothing to inherit from: Dart types the omission as dynamic.
        type = 'dynamic';
      }
    }
    final d = _make(
      owner,
      name,
      kind,
      isStatic: m.isStatic,
      annotated: m,
      type: type,
      typeParameters: typeParametersOf(m.typeParameters),
      parameters: parametersOf(m.parameters),
    );
    // An instance member without a return type inherits it from the
    // member it overrides, which only resolution can see.
    if (type == null) ctx.inferred.add(d.id);
    return d;
  }

  /// The public fields of one field declaration.
  List<SurfaceDeclaration> _fields(OwnerInfo owner, FieldDeclaration f) {
    final out = <SurfaceDeclaration>[];
    for (final v in f.fields.variables) {
      if (v.name.lexeme.startsWith('_')) continue;
      final type = f.fields.type?.toSource() ?? literalType(v.initializer);
      final d = _make(
        owner,
        v.name.lexeme,
        DeclarationKind.field,
        isStatic: f.isStatic,
        annotated: f,
        type: type ?? (v.initializer == null ? 'dynamic' : null),
      );
      if (d.type == null) ctx.inferred.add(d.id);
      out.add(d);
    }
    return out;
  }

  /// Assembles one member declaration.
  SurfaceDeclaration _make(
    OwnerInfo owner,
    String member,
    DeclarationKind kind, {
    required bool isStatic,
    required AnnotatedNode? annotated,
    String? type,
    List<TypeParameterInfo> typeParameters = const [],
    List<ApiParameter> parameters = const [],
  }) {
    final qualified = '${owner.name}.$member';
    return SurfaceDeclaration(
      id: apiIdFor(ctx.packageName, owner.libraries, qualified)!,
      kind: kind,
      qualifiedName: qualified,
      libraries: owner.libraries,
      declaredIn: owner.decl.source.declaredIn,
      isStatic: isStatic,
      typeParameters: typeParameters,
      parameters: parameters,
      type: type,
      extensionOn: owner.extensionOn,
      deprecation: annotated == null ? null : deprecationOf(annotated.metadata),
      docSummary: docSummary(annotated?.documentationComment),
    );
  }
}
