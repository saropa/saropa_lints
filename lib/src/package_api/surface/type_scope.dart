/// Builds structured type references ([TypeRef]) for extension `on`
/// clauses, finding each named type's `<library>#<name>` element by
/// following the declaring library's own scope and imports.
///
/// Plan 4.3.1 allows resolving if unresolved parsing cannot supply
/// `element`. Full resolution is not available for a downloaded archive
/// (no dependency set), so the lookup mirrors Dart's scope rules over
/// the package's own files and, for names from other packages or the SDK,
/// uses the import that can supply them. When no single import can, the
/// element is left null and a warning names the declaration.
library;

import 'package:analyzer/dart/ast/ast.dart';

import '../contract/type_model.dart';
import 'export_namespace.dart';
import 'library_index.dart';

/// Type names exported by `dart:core`, which every library imports
/// implicitly. Used only when no in-package declaration or explicit
/// import supplies the name.
const Set<String> dartCoreTypeNames = {
  'ArgumentError',
  'BigInt',
  'Comparable',
  'Comparator',
  'DateTime',
  'Deprecated',
  'Duration',
  'Enum',
  'Error',
  'Exception',
  'Expando',
  'Finalizer',
  'FormatException',
  'Function',
  'Future',
  'Invocation',
  'Iterable',
  'Iterator',
  'List',
  'Map',
  'MapEntry',
  'Match',
  'Null',
  'Object',
  'Pattern',
  'Record',
  'RegExp',
  'RegExpMatch',
  'Runes',
  'Set',
  'Sink',
  'StackTrace',
  'Stopwatch',
  'Stream',
  'String',
  'StringBuffer',
  'StringSink',
  'Symbol',
  'Type',
  'Uri',
  'WeakReference',
  'bool',
  'double',
  'int',
  'num',
  'StateError',
  'RangeError',
  'UnsupportedError',
};

/// Names that are types but not elements of any library.
const Set<String> _nonElementTypes = {'dynamic', 'void', 'Never'};

/// Resolves type names within one library's scope.
class TypeScope {
  /// Creates a resolver.
  ///
  /// [elementLibrary] maps an in-package declaration to the library used
  /// in its element string (its id library when it is public).
  TypeScope({required this.namespaces, required this.elementLibrary});

  /// Export namespaces (also used for in-package imports).
  final ExportNamespaces namespaces;

  /// Library URI to write for an in-package declaration.
  final String Function(TopDecl decl) elementLibrary;

  /// Builds a [TypeRef] for [type] as written in [lib], treating
  /// [typeParameters] as type variables (element null). Calls
  /// [onUnresolved] with each name whose element could not be found.
  TypeRef typeRef(
    TypeAnnotation type,
    LibraryUnit lib,
    Set<String> typeParameters, {
    required void Function(String name) onUnresolved,
  }) {
    if (type is! NamedType) {
      // Function types and records have no single element (plan 4.3.1).
      return TypeRef(display: type.toSource(), nullable: type.question != null);
    }
    final name = type.name.lexeme;
    final prefix = type.importPrefix?.name.lexeme;
    String? element;
    if (prefix == null && typeParameters.contains(name)) {
      element = null;
    } else if (!_nonElementTypes.contains(name)) {
      element = _find(lib, name, prefix);
      if (element == null) onUnresolved(name);
    }
    return TypeRef(
      display: type.toSource(),
      element: element,
      nullable: type.question != null,
      typeArguments: [
        for (final arg in type.typeArguments?.arguments ?? <TypeAnnotation>[])
          typeRef(arg, lib, typeParameters, onUnresolved: onUnresolved),
      ],
    );
  }

  /// The in-package declaration [name] (optionally `prefix.name`) refers
  /// to in [lib], or null when it is not declared in this package.
  ///
  /// Also used to find a superclass so an omitted `super.x` parameter
  /// type can be read from the superclass constructor.
  TopDecl? findDecl(LibraryUnit lib, String name, String? prefix) {
    // Dart scope order: the library's own declarations shadow imports.
    if (prefix == null) {
      final own = lib.defined[name];
      if (own != null) return own;
    }
    for (final ref in lib.imports.where((i) => i.prefix == prefix)) {
      if (!ref.admits(name)) continue;
      for (final uri in [ref.ioUri, ref.uri]) {
        if (uri == null) continue;
        final decl = namespaces.of(uri)[name];
        if (decl != null) return decl;
      }
    }
    return null;
  }

  /// `<library>#<name>` for [name] in [lib]'s scope, or null.
  String? _find(LibraryUnit lib, String name, String? prefix) {
    final decl = findDecl(lib, name, prefix);
    if (decl != null) return '${elementLibrary(decl)}#$name';
    if (prefix == null && dartCoreTypeNames.contains(name)) {
      return 'dart:core#$name';
    }
    final imports = lib.imports.where((i) => i.prefix == prefix).toList();
    return _externalImport(imports, name);
  }

  /// For a name no readable library declares: the import of another
  /// package or the SDK that names it in `show`, else the only such
  /// import that does not hide it. Null when that is ambiguous.
  String? _externalImport(List<NamespaceRef> imports, String name) {
    final external = imports
        .where((i) => i.uri != null && !namespaces.index.loader.isOwn(i.uri!))
        .where((i) => i.admits(name))
        .toList();
    for (final ref in external) {
      if (ref.shownNames.contains(name)) return '${ref.uri}#$name';
    }
    final open = external.where((i) => i.shownNames.isEmpty).toList();
    return open.length == 1 ? '${open.single.uri}#$name' : null;
  }
}
