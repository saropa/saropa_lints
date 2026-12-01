/// Turns a resolved element into the API it belongs to: the credited
/// package, the surface API id and the declaration kind (plan 3.1, 3.4).
///
/// Separate from the AST walk because id resolution may need to load other
/// libraries' export namespaces (async), while an AST visitor is sync. The
/// visitor collects elements; this class resolves each distinct one once per
/// batch.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/session.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:path/path.dart' as p;

import '../contract/api_id.dart';
import '../contract/wire_enums.dart';
import 'element_facts.dart';
import 'file_imports.dart';
import 'surface_index.dart';

/// The API a reference is credited to.
class ApiRef {
  /// Creates a reference target.
  const ApiRef({
    required this.package,
    required this.id,
    required this.kind,
    this.declaringPackage,
  });

  /// Package credited with the use (the imported package, plan 3.4).
  final String package;

  /// Surface API id.
  final String id;

  /// Declaration kind.
  final DeclarationKind kind;

  /// Package that declares the API when it differs from [package]
  /// (a re-export); null otherwise.
  final String? declaringPackage;
}

/// A package whose usage is being counted.
class UsageTarget {
  /// Creates a target.
  const UsageTarget({required this.name, this.rootDir, this.surface});

  /// Package name.
  final String name;

  /// Absolute package root, or null when the package is not fetched.
  final String? rootDir;

  /// Installed surface index, or null when no surface file was available;
  /// ids are then computed from the package's own public libraries.
  final SurfaceIndex? surface;
}

/// Above this many public libraries, computing ids scans only the main
/// library and the libraries the file imports: loading every library's
/// element model of a very wide package (generated API clients ship
/// hundreds) would cost more memory than the id precision is worth, and a
/// surface file, when present, makes the scan unnecessary anyway.
const int _maxPublicLibrariesScanned = 64;

/// Resolves elements to API references for one analysis session (one
/// batch). Caches are per session because element objects are not shared
/// between analysis context collections.
class ApiResolver {
  /// Creates a resolver.
  ApiResolver({
    required this.session,
    required this.targets,
    required this.packageRoots,
  });

  /// Session the elements came from; used to load public libraries.
  final AnalysisSession session;

  /// Counted packages by name.
  final Map<String, UsageTarget> targets;

  /// Root directory of every installed package, including transitive ones
  /// (a re-exported declaration lives in a package that is not a target).
  final Map<String, String?> packageRoots;

  /// Public libraries per package with their export namespaces; null
  /// entry means the package was too wide to scan.
  final Map<String, List<PublicLibrary>?> _publicLibraries = {};

  /// Resolves [element], referenced from a file whose imports are
  /// [imports], or returns null when it is not a counted package's API.
  Future<ApiRef?> resolve(Element element, FileImports imports) async {
    final facts = ElementFacts.of(element);
    if (facts == null) return null;
    final credited = _creditedPackage(facts, imports);
    final target = targets[credited];
    if (target == null) return null;
    final declaring = facts.declaringPackage == credited
        ? null
        : facts.declaringPackage;
    final fromSurface = target.surface?.find(
      facts.qualifiedName,
      facts.kind,
      declaredIn: declaring == null ? _declaredIn(facts) : null,
    );
    // The surface id wins: plan 3.4 keys usage by the surface's id, and
    // the extractor saw every public library, which this run may not have.
    if (fromSurface != null) {
      return ApiRef(
        package: credited,
        id: fromSurface.id,
        kind: fromSurface.kind,
        declaringPackage: declaring,
      );
    }
    final libraries = await _exportingLibraries(credited, facts.top, imports);
    // An empty list means the project imported a `lib/src/` file directly;
    // the declaring library is the only honest id then.
    final id = libraries.isEmpty
        ? apiId(facts.top.library!.uri.toString(), facts.qualifiedName)
        : apiIdFor(credited, libraries, facts.qualifiedName)!;
    return ApiRef(
      package: credited,
      id: id,
      kind: facts.kind,
      declaringPackage: declaring,
    );
  }

  /// Plan 3.4: a re-export is credited to the package imported. When the
  /// declaring package is itself imported it keeps the credit; when no
  /// import provides the element (a member reached through an inferred
  /// type) the declaring package gets it.
  String _creditedPackage(ElementFacts facts, FileImports imports) {
    final providers = imports.providersOf(facts.top);
    if (providers.contains(facts.declaringPackage)) {
      return facts.declaringPackage;
    }
    return providers.isNotEmpty ? providers.first : facts.declaringPackage;
  }

  /// Package-relative path of the declaring file, used only to break ties
  /// between surface entries with the same qualified name.
  String? _declaredIn(ElementFacts facts) {
    final root = packageRoots[facts.declaringPackage];
    final source = facts.sourcePath;
    if (root == null || source == null) return null;
    return p.relative(source, from: root).replaceAll(r'\', '/');
  }

  /// Public libraries of [package] that export [top], for the plan 3.1
  /// id rule. Falls back to the file's own imports of the package when the
  /// package is too wide to scan.
  Future<List<String>> _exportingLibraries(
    String package,
    Element top,
    FileImports imports,
  ) async {
    final libraries = await _librariesOf(package);
    if (libraries != null) {
      return [
        for (final lib in libraries)
          if (lib.exports(top)) lib.uri,
      ];
    }
    return [
      for (final imp in imports.publicImportsOf(package))
        if (namespaceProvides(imp.names, top)) imp.uri,
    ];
  }

  /// Loads (once per batch) every public library of [package]: `.dart`
  /// files under `lib/` outside `lib/src/`. Part files fail to load as
  /// libraries and are skipped.
  Future<List<PublicLibrary>?> _librariesOf(String package) async {
    if (_publicLibraries.containsKey(package)) {
      return _publicLibraries[package];
    }
    final uris = listPublicLibraryUris(package, packageRoots[package]);
    if (uris.length > _maxPublicLibrariesScanned) {
      _publicLibraries[package] = null;
      return null;
    }
    final loaded = <PublicLibrary>[];
    for (final uri in uris) {
      try {
        final result = await session.getLibraryByUri(uri);
        if (result is! LibraryElementResult) continue;
        loaded.add(
          PublicLibrary(uri, result.element.exportNamespace.definedNames2),
        );
      } on Object {
        // One unloadable library (for example a platform-only file) must
        // not stop the id computation for the rest.
        continue;
      }
    }
    _publicLibraries[package] = loaded;
    return loaded;
  }
}
