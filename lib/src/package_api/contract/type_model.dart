/// Value types nested inside surface declarations and diff changes:
/// parameters, type parameters, type references, extension `on` clauses
/// and deprecations (plan sections 3.1 and 4.3.1).
library;

import 'json_read.dart';

/// One formal parameter of a function, method or constructor.
class ApiParameter {
  /// Creates a parameter record.
  const ApiParameter({
    required this.name,
    required this.type,
    required this.required,
    required this.named,
    this.defaultValue,
  });

  /// Reads a parameter; `name` is mandatory because parameter ids use it.
  factory ApiParameter.fromJson(Map<String, Object?> json) => ApiParameter(
    name: reqString(json, 'name'),
    type: strOr(json, 'type', 'dynamic'),
    required: boolOr(json, 'required', false),
    named: boolOr(json, 'named', false),
    defaultValue: optString(json, 'defaultValue'),
  );

  /// Parameter name as written in source.
  final String name;

  /// Declared type in source form; `dynamic` when omitted in source.
  final String type;

  /// True for required positionals and `required` named parameters. A
  /// change from false to true is breaking (plan 3.2).
  final bool required;

  /// True for named parameters; determines the `:` suffix in parameter ids.
  final bool named;

  /// Default value source text, or null when there is none. Compared as
  /// text by the differ to report `defaultChanged`.
  final String? defaultValue;

  /// Serializes with every key present so consumers never branch on absence.
  Map<String, Object?> toJson() => {
    'name': name,
    'type': type,
    'required': required,
    'named': named,
    'defaultValue': defaultValue,
  };
}

/// A type parameter and its bound (`T extends num` -> name T, bound num).
class TypeParameterInfo {
  /// Creates a type parameter record.
  const TypeParameterInfo({required this.name, this.bound});

  /// Reads a type parameter.
  factory TypeParameterInfo.fromJson(Map<String, Object?> json) =>
      TypeParameterInfo(
        name: reqString(json, 'name'),
        bound: optString(json, 'bound'),
      );

  /// Type parameter name.
  final String name;

  /// Bound in source form, or null when unbounded.
  final String? bound;

  /// Serializes; `bound` is written as null rather than omitted (plan 4.3.1).
  Map<String, Object?> toJson() => {'name': name, 'bound': bound};
}

/// A structured type reference (plan 4.3.1), used where consumers must
/// match on the element rather than parse source text, e.g. matching an
/// extension member to a receiver type in `saropa_dart_utils`.
class TypeRef {
  /// Creates a type reference.
  const TypeRef({
    required this.display,
    this.element,
    this.nullable = false,
    this.typeArguments = const [],
  });

  /// Reads a type reference, recursing into type arguments.
  factory TypeRef.fromJson(Map<String, Object?> json) => TypeRef(
    display: strOr(json, 'display', 'dynamic'),
    element: optString(json, 'element'),
    nullable: boolOr(json, 'nullable', false),
    typeArguments: objectList(json, 'typeArguments', TypeRef.fromJson),
  );

  /// Source form, e.g. `List<T>?`.
  final String display;

  /// `<library>#<name>` of the referenced element, or null for a type
  /// parameter, function type or record (which have no single element).
  final String? element;

  /// Whether the reference carries `?`.
  final bool nullable;

  /// Type arguments, same shape, in source order.
  final List<TypeRef> typeArguments;

  /// Serializes recursively.
  Map<String, Object?> toJson() => {
    'display': display,
    'element': element,
    'nullable': nullable,
    'typeArguments': [for (final t in typeArguments) t.toJson()],
  };
}

/// The `on` clause of an extension, carried by the extension and by each
/// of its members so a member can be matched without its parent entry.
class ExtensionOn {
  /// Creates an extension-on record.
  const ExtensionOn({required this.type, this.typeParameters = const []});

  /// Reads an extension-on record; `type` is mandatory because an `on`
  /// clause without a type cannot be matched against anything.
  factory ExtensionOn.fromJson(Map<String, Object?> json) => ExtensionOn(
    typeParameters: objectList(
      json,
      'typeParameters',
      TypeParameterInfo.fromJson,
    ),
    type: TypeRef.fromJson(asObject(json['type'], 'extensionOn.type')),
  );

  /// The extension's own type parameters (not the member's).
  final List<TypeParameterInfo> typeParameters;

  /// The extended type.
  final TypeRef type;

  /// Serializes.
  Map<String, Object?> toJson() => {
    'typeParameters': [for (final t in typeParameters) t.toJson()],
    'type': type.toJson(),
  };
}

/// A deprecation annotation. The field holding it is null when the
/// declaration is not deprecated; [message] is null for bare `@deprecated`.
class Deprecation {
  /// Creates a deprecation record.
  const Deprecation({this.message});

  /// Reads a deprecation; any object (even empty) means "deprecated".
  factory Deprecation.fromJson(Map<String, Object?> json) =>
      Deprecation(message: optString(json, 'message'));

  /// Annotation message verbatim. A replacement named inside it is not
  /// parsed into a separate field (plan 3.2).
  final String? message;

  /// Serializes.
  Map<String, Object?> toJson() => {'message': message};
}
