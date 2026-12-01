/// Hand-built surfaces for the diff tests, so they do not depend on the
/// extractor.
library;

import 'package:saropa_lints/src/package_api/contract/contract.dart';

/// Generator stamped on built files.
const Generator testGenerator = Generator(name: 'saropa_lints', version: '0');

/// The main library of the fixture package.
const String mainLibrary = 'package:pkg/pkg.dart';

/// One declaration; the id follows the real id rule.
SurfaceDeclaration decl(
  String qualifiedName, {
  DeclarationKind kind = DeclarationKind.classKind,
  List<String> libraries = const [mainLibrary],
  String declaredIn = 'lib/src/a.dart',
  String? type,
  List<ApiParameter> parameters = const [],
  List<TypeParameterInfo> typeParameters = const [],
  List<String> supertypes = const [],
  Deprecation? deprecation,
  bool? isStatic,
}) => SurfaceDeclaration(
  id: apiIdFor('pkg', libraries, qualifiedName)!,
  kind: kind,
  qualifiedName: qualifiedName,
  libraries: libraries,
  declaredIn: declaredIn,
  type: type,
  parameters: parameters,
  typeParameters: typeParameters,
  supertypes: supertypes,
  deprecation: deprecation,
  isStatic: isStatic,
);

/// A named parameter.
ApiParameter named(
  String name, {
  String type = 'bool',
  bool required = false,
  String? defaultValue,
}) => ApiParameter(
  name: name,
  type: type,
  required: required,
  named: true,
  defaultValue: defaultValue,
);

/// A required positional parameter.
ApiParameter positional(String name, {String type = 'int'}) =>
    ApiParameter(name: name, type: type, required: true, named: false);

/// A surface of package `pkg`.
SurfaceFile surface(String version, List<SurfaceDeclaration> declarations) =>
    SurfaceFile(
      generator: testGenerator,
      package: 'pkg',
      version: version,
      declarations: declarations,
    );
