/// Component (a): public API surface extraction (plan 3.1, 4.3.1).
///
/// Parses (never runs or resolves) the package's `lib/` and lists every
/// declaration reachable from a public library: the library's own public
/// declarations plus what its `export` directives bring in through `show`
/// and `hide`. Other components call only what is declared in this file.
library;

import '../contract/api_id.dart';
import '../contract/schema.dart';
import '../contract/surface_file.dart';
import '../io/progress_reporter.dart';
import 'build_context.dart';
import 'declaration_builder.dart';
import 'export_namespace.dart';
import 'library_index.dart';
import 'source_loader.dart';
import 'type_scope.dart';

/// Extraction algorithm version. Bump when output for the same package
/// source would change; surface files with another value are stale
/// (plan 4.5). Stamped as `generator.extractionVersion`.
const int surfaceExtractionVersion = 1;

/// How many ids a summary warning lists before saying "and N more", so a
/// large package's warnings stay readable.
const int _warningIdLimit = 20;

/// What to extract.
class SurfaceRequest {
  /// Creates a request.
  const SurfaceRequest({
    required this.packageName,
    required this.version,
    required this.packageRoot,
  });

  /// Package name (used for the main-library id rule).
  final String packageName;

  /// Version being described (recorded, not detected).
  final String version;

  /// Absolute directory holding the package's `pubspec.yaml` and `lib/`.
  /// For downloaded archives this is the extraction directory; the code is
  /// parsed, never run.
  final String packageRoot;
}

/// Extracts every public declaration of one package version.
class SurfaceExtractor {
  /// Creates an extractor.
  const SurfaceExtractor();

  /// Extracts [request]'s surface.
  ///
  /// Contract: declarations sorted by id; ids built with `apiIdFor` from
  /// `contract/api_id.dart`; `generator` stamped with
  /// [surfaceExtractionVersion]; unread conditional-export branches and
  /// other gaps recorded in `SurfaceFile.warnings`. Throws
  /// `FileSystemException` when [SurfaceRequest.packageRoot] has no `lib/`.
  Future<SurfaceFile> extract(
    SurfaceRequest request, {
    required Generator generator,
    ProgressReporter progress = const SilentProgress(),
  }) async {
    final loader = SourceLoader(
      packageName: request.packageName,
      packageRoot: request.packageRoot,
    );
    final index = LibraryIndex(loader);
    final candidates = loader.publicLibraryCandidates();
    final publicLibs = <String>[];
    for (final (i, uri) in candidates.indexed) {
      // A part file under lib/ is not a library; index.library is null.
      if (index.library(uri) != null) publicLibs.add(uri);
      progress.progress('parse', done: i + 1, total: candidates.length);
    }
    final namespaces = ExportNamespaces(index)..compute(publicLibs);
    final exported = _exportingLibraries(publicLibs, namespaces);
    final ctx = BuildContext(
      packageName: request.packageName,
      index: index,
      scope: TypeScope(
        namespaces: namespaces,
        // In-package types are named by their id library when public, so
        // an `on` type element matches the id consumers already hold.
        elementLibrary: (decl) =>
            chooseIdLibrary(
              request.packageName,
              exported[decl.key]?.libraries ?? const <String>{},
            ) ??
            decl.libraryUri,
      ),
    );
    final declarations = _build(ctx, exported, progress);
    return SurfaceFile(
      generator: generator.withExtraction(surfaceExtractionVersion),
      generatedAt: DateTime.now().toUtc(),
      package: request.packageName,
      version: request.version,
      warnings: _dedupe([
        ...loader.warnings,
        ...namespaces.warnings,
        ...declarations.warnings,
        ..._summaries(ctx),
      ]),
      declarations: declarations.list,
    );
  }

  /// Groups each exported declaration with every public library that
  /// exports it (the same declaration is listed once, plan 3.1).
  Map<String, _Exported> _exportingLibraries(
    List<String> publicLibs,
    ExportNamespaces namespaces,
  ) {
    final out = <String, _Exported>{};
    for (final lib in publicLibs) {
      for (final decl in namespaces.of(lib).values) {
        out.putIfAbsent(decl.key, () => _Exported(decl)).libraries.add(lib);
      }
    }
    return out;
  }

  /// Builds, de-duplicates and sorts every declaration.
  ({List<SurfaceDeclaration> list, List<String> warnings}) _build(
    BuildContext ctx,
    Map<String, _Exported> exported,
    ProgressReporter progress,
  ) {
    final builder = DeclarationBuilder(ctx);
    final byId = <String, SurfaceDeclaration>{};
    final warnings = <String>[];
    // Sorted keys make the "first one wins" rule below deterministic.
    final keys = exported.keys.toList()..sort();
    for (final (i, key) in keys.indexed) {
      final entry = exported[key]!;
      final libraries = entry.libraries.toList()..sort();
      for (final d in builder.build(entry.decl, libraries)) {
        // Two declarations with one id would make every consumer's lookup
        // ambiguous; keep the first and say so.
        if (byId.containsKey(d.id)) {
          warnings.add('duplicate id ${d.id}; kept the first declaration');
          continue;
        }
        byId[d.id] = d;
      }
      progress.progress('declarations', done: i + 1, total: keys.length);
    }
    final list = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return (list: list, warnings: warnings);
  }

  /// Summary warnings for gaps that only resolution could fill.
  List<String> _summaries(BuildContext ctx) => [
    if (ctx.inferred.isNotEmpty)
      '${ctx.inferred.length} declaration(s) have a compiler-inferred type, '
          'written as null: ${_list(ctx.inferred)}',
    if (ctx.unresolved.isNotEmpty)
      '${ctx.unresolved.length} extension on-type name(s) have no single '
          'source, element written as null: ${_list(ctx.unresolved)}',
  ];

  /// Joins up to [_warningIdLimit] items, noting how many were left out.
  String _list(List<String> items) {
    final shown = items.take(_warningIdLimit).join(', ');
    final more = items.length - _warningIdLimit;
    return more > 0 ? '$shown (and $more more)' : shown;
  }

  /// Removes repeated warnings, keeping first-seen order.
  List<String> _dedupe(List<String> warnings) => warnings.toSet().toList();
}

/// One exported declaration and the public libraries exporting it.
class _Exported {
  _Exported(this.decl);

  /// The declaration.
  final TopDecl decl;

  /// Public libraries whose export namespace contains it.
  final Set<String> libraries = {};
}
