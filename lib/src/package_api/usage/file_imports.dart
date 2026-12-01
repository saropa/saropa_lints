/// What a project file imports from packages, with each import's visible
/// names, plus the public-library helpers the id rule needs.
///
/// Credit (plan 3.4: "a re-export is credited to the package imported")
/// depends on which import made a name visible, so it is decided from the
/// import namespaces, which already honor `show`, `hide` and prefixes.
library;

import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:path/path.dart' as p;

/// One `package:` import of a file.
class PackageImport {
  /// Creates an import record.
  const PackageImport({
    required this.package,
    required this.uri,
    required this.names,
    required this.resolved,
  });

  /// Imported package name.
  final String package;

  /// Import URI as written (`package:a/a.dart`).
  final String uri;

  /// Names the import makes visible, keyed without any prefix; empty when
  /// the import did not resolve.
  final Map<String, Element> names;

  /// False when the URI did not resolve to a library (package not fetched
  /// or file missing); counts for the package are then incomplete.
  final bool resolved;

  /// Whether the URI is a public library (not under `lib/src/`).
  bool get isPublic => !uri.contains('/src/');
}

/// The package imports of one library (all its fragments, so a part file
/// sees the imports of the library it belongs to, and enhanced parts with
/// their own imports are covered too).
class FileImports {
  /// Creates the record from already-built imports.
  const FileImports(this.imports);

  /// Reads the imports of [library].
  factory FileImports.of(LibraryElement library) {
    final out = <PackageImport>[];
    for (final fragment in library.fragments) {
      for (final imp in fragment.libraryImports) {
        final uri = directiveUriString(imp.uri);
        final package = packageOfUri(uri);
        if (uri == null || package == null) continue;
        final imported = imp.importedLibrary;
        out.add(
          PackageImport(
            package: package,
            uri: uri,
            names: imported == null ? const {} : imp.namespace.definedNames2,
            resolved: imported != null,
          ),
        );
      }
    }
    return FileImports(out);
  }

  /// Every package import.
  final List<PackageImport> imports;

  /// Packages whose imports make [top] visible, in import order.
  List<String> providersOf(Element top) => [
    for (final imp in imports)
      if (namespaceProvides(imp.names, top)) imp.package,
  ];

  /// Public-library imports of [package].
  Iterable<PackageImport> publicImportsOf(String package) =>
      imports.where((i) => i.package == package && i.isPublic);
}

/// A public library of a package with its export namespace.
class PublicLibrary {
  /// Creates a record.
  const PublicLibrary(this.uri, this.names);

  /// `package:` URI.
  final String uri;

  /// Exported names.
  final Map<String, Element> names;

  /// Whether this library exports [top].
  bool exports(Element top) => namespaceProvides(names, top);
}

/// Whether [names] (an import or export namespace) holds [top].
///
/// A top-level variable appears in a namespace as its getter (and setter
/// under `name=`), so both spellings are checked and compared through
/// `nonSynthetic`, which maps an accessor back to its variable.
bool namespaceProvides(Map<String, Element> names, Element top) {
  final name = top.name;
  if (name == null) return false;
  for (final key in [name, '$name=']) {
    final found = names[key];
    if (found == null) continue;
    if (found == top || found.baseElement.nonSynthetic == top) return true;
  }
  return false;
}

/// The URI string of an import or export directive, or null when the
/// directive's URI could not even be parsed.
String? directiveUriString(DirectiveUri uri) =>
    uri is DirectiveUriWithRelativeUriString ? uri.relativeUriString : null;

/// The package of a `package:<name>/...` URI string, else null.
String? packageOfUri(String? uri) {
  if (uri == null || !uri.startsWith('package:')) return null;
  final slash = uri.indexOf('/');
  return slash <= 'package:'.length ? null : uri.substring(8, slash);
}

/// URIs of every public library of [package]: `.dart` files under
/// `<root>/lib/` outside `lib/src/` (plan 3.1's surface definition).
/// Empty when the package is not fetched.
List<String> listPublicLibraryUris(String package, String? rootDir) {
  if (rootDir == null) return const [];
  final lib = Directory(p.join(rootDir, 'lib'));
  if (!lib.existsSync()) return const [];
  final out = <String>[];
  // Walk by hand instead of `listSync(recursive: true)` so `lib/src/` is
  // never descended: in Flutter it holds thousands of files, all private.
  final pending = <Directory>[lib];
  while (pending.isNotEmpty) {
    final dir = pending.removeLast();
    for (final entity in dir.listSync(followLinks: false)) {
      final rel = p.relative(entity.path, from: lib.path).replaceAll(r'\', '/');
      if (entity is Directory) {
        if (rel != 'src') pending.add(entity);
      } else if (entity is File && rel.endsWith('.dart')) {
        out.add('package:$package/$rel');
      }
    }
  }
  // Sorted so the scan order, and therefore any tie in later processing,
  // is identical on every platform.
  out.sort();
  return out;
}
