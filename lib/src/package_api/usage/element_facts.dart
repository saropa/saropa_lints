/// Identity facts of a referenced element: kind, qualified name, the
/// top-level declaration it belongs to, and the declaring package.
///
/// These follow the surface file's conventions (plan 3.1, 4.3.1) so a
/// counted reference can be keyed by the same API id the extractor wrote:
/// `Owner.member`, `Owner.new` for an unnamed constructor, and fields and
/// top-level variables rather than their synthetic accessors.
library;

import 'package:analyzer/dart/element/element.dart';

import '../contract/api_id.dart';
import '../contract/wire_enums.dart';

/// Facts about one element in a package library.
class ElementFacts {
  const ElementFacts._({
    required this.kind,
    required this.qualifiedName,
    required this.top,
    required this.declaringPackage,
    required this.sourcePath,
  });

  /// Declaration kind as the surface file spells it.
  final DeclarationKind kind;

  /// `Name`, `Owner.member` or `Owner.new`.
  final String qualifiedName;

  /// The top-level declaration ([kind] itself for top-level elements, the
  /// owning type or extension for members). Imports and exports provide
  /// top-level names only, so credit and ids are decided on this.
  final Element top;

  /// Package whose `lib/` declares the element.
  final String declaringPackage;

  /// Absolute path of the declaring file, or null when unknown.
  final String? sourcePath;

  /// Computes facts for [raw], or null when it is not a public declaration
  /// of a `package:` library (locals, parameters, prefixes, type
  /// parameters, private names, `dart:` libraries, unnamed extensions).
  static ElementFacts? of(Element raw) {
    final element = canonicalElement(raw);
    final library = element.library;
    if (library == null || library.uri.scheme != 'package') return null;
    final segments = library.uri.pathSegments;
    if (segments.isEmpty) return null;
    final kind = declarationKindOf(element);
    if (kind == null) return null;
    final name = _nameOf(element);
    if (name == null || name.isEmpty || name.startsWith('_')) return null;
    final enclosing = element.enclosingElement;
    final Element top;
    final String qualified;
    if (enclosing is LibraryElement) {
      top = element;
      qualified = name;
    } else if (enclosing is InstanceElement) {
      // Types and extensions are always top-level in Dart, so a member's
      // owner is itself the top-level declaration.
      final owner = enclosing.name;
      // An unnamed extension is invisible outside its library and is not
      // listed in the surface (plan 4.3.1), so its members have no id.
      if (owner == null || owner.isEmpty || owner.startsWith('_')) return null;
      top = enclosing;
      qualified = '$owner.$name';
    } else {
      // Local functions and anything nested deeper are not API.
      return null;
    }
    return ElementFacts._(
      kind: kind,
      qualifiedName: qualified,
      top: top,
      declaringPackage: segments.first,
      sourcePath: element.firstFragment.libraryFragment?.source.fullName,
    );
  }
}

/// The member or top-level name used in the qualified name.
///
/// The analyzer already names the unnamed constructor `new`; the fallback
/// to the shared constant guards against an analyzer version that reports
/// it as null or empty, which would otherwise drop every `Owner()` call.
String? _nameOf(Element element) {
  final name = element.name;
  if (element is ConstructorElement && (name == null || name.isEmpty)) {
    return unnamedConstructorName;
  }
  return name;
}

/// Maps a referenced element to the declaration the surface lists.
///
/// `baseElement` strips generic substitution, so `List<int>.add` and
/// `List<String>.add` are one API. Synthetic accessors map to their field
/// or variable via `nonSynthetic`, because the surface lists `field` and
/// `variable` entries, not accessors. Constructors are kept as-is even when
/// synthetic: an implicit default constructor is still `Owner.new`, and
/// `nonSynthetic` would collapse it into the class (plan 3.4 counts
/// implicit constructors as use).
Element canonicalElement(Element raw) {
  final base = raw.baseElement;
  if (base is ConstructorElement) return base;
  return base.nonSynthetic;
}

/// The surface kind of [element], or null when it is not a declaration
/// kind the surface lists.
DeclarationKind? declarationKindOf(Element element) => switch (element) {
  ClassElement() => DeclarationKind.classKind,
  MixinElement() => DeclarationKind.mixinKind,
  EnumElement() => DeclarationKind.enumKind,
  ExtensionTypeElement() => DeclarationKind.extensionType,
  ExtensionElement() => DeclarationKind.extension,
  TypeAliasElement() => DeclarationKind.typedef,
  TopLevelFunctionElement() => DeclarationKind.function,
  TopLevelVariableElement() => DeclarationKind.variable,
  ConstructorElement() => DeclarationKind.constructor,
  MethodElement() => DeclarationKind.method,
  GetterElement() => DeclarationKind.getter,
  SetterElement() => DeclarationKind.setter,
  FieldElement() => DeclarationKind.field,
  _ => null,
};
