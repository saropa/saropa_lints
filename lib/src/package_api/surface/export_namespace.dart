/// Export namespaces of a package's libraries (Dart's export scope):
/// a library's own public declarations plus everything its `export`
/// directives bring in, filtered by `show` and `hide`.
///
/// Computed as a fixed point because exports may form cycles, which Dart
/// allows; a depth-first walk would silently drop names on a cycle.
library;

import 'library_index.dart';

/// Computes and holds export namespaces.
class ExportNamespaces {
  /// Creates the computation over [index].
  ExportNamespaces(this.index);

  /// Library facts.
  final LibraryIndex index;

  /// Extraction notes: unread re-exports and conditional branches.
  final List<String> warnings = [];

  final Map<String, Map<String, TopDecl>> _spaces = {};

  /// The export namespace of [uri] (public lookup names to declarations),
  /// empty for an unreadable library. Valid after [compute].
  Map<String, TopDecl> of(String uri) => _spaces[uri] ?? const {};

  /// Computes the namespaces of [roots] and every library they export.
  void compute(Iterable<String> roots) {
    final libs = _closure(roots);
    for (final lib in libs) {
      _spaces[lib.uri] = {
        for (final e in lib.defined.entries)
          if (!e.key.startsWith('_')) e.key: e.value,
      };
    }
    var changed = true;
    // Each pass only adds names, and the set of names is finite, so this
    // terminates; in practice it settles in a pass or two per export depth.
    while (changed) {
      changed = false;
      for (final lib in libs) {
        final space = _spaces[lib.uri]!;
        for (final ref in lib.exports) {
          for (final entry in _exported(ref).entries) {
            // putIfAbsent: a name the library declares itself shadows an
            // exported one, and the first export of a name wins.
            if (!space.containsKey(entry.key)) {
              space[entry.key] = entry.value;
              changed = true;
            }
          }
        }
      }
    }
  }

  /// Names one export directive contributes right now.
  ///
  /// Plan 3.1 reads the default and `dart.library.io` branches. Both are
  /// read and merged with the `io` branch winning a clash, because that is
  /// what a VM or Flutter build sees while names only the default declares
  /// still exist on some platform.
  Map<String, TopDecl> _exported(NamespaceRef ref) {
    final out = <String, TopDecl>{};
    for (final uri in [ref.ioUri, ref.uri]) {
      if (uri == null) continue;
      for (final e in (_spaces[uri] ?? const <String, TopDecl>{}).entries) {
        if (ref.admits(e.key)) out.putIfAbsent(e.key, () => e.value);
      }
    }
    return out;
  }

  /// Breadth-first closure of [roots] over exports, then over in-package
  /// imports.
  ///
  /// Exports decide the surface, so an unreadable export (another
  /// package, `dart:`, missing file) is recorded as a warning. Imports are
  /// followed only so the type scope can look names up in the imported
  /// library's namespace; their unread exports do not affect the surface
  /// and are not warned about.
  List<LibraryUnit> _closure(Iterable<String> roots) {
    final out = <LibraryUnit>[];
    final seen = <String>{};
    final exportQueue = [...roots];
    final importQueue = <String>[];
    while (exportQueue.isNotEmpty || importQueue.isNotEmpty) {
      final viaExport = exportQueue.isNotEmpty;
      final uri = viaExport ? exportQueue.removeAt(0) : importQueue.removeAt(0);
      if (!seen.add(uri)) continue;
      final lib = index.library(uri);
      if (lib == null) continue;
      out.add(lib);
      for (final ref in lib.exports) {
        if (viaExport) _noteUnread(lib.uri, ref);
        (viaExport ? exportQueue : importQueue).addAll(_ownTargets(ref));
      }
      for (final ref in lib.imports) {
        importQueue.addAll(_ownTargets(ref));
      }
    }
    return out;
  }

  /// In-package URIs a directive can point at (default and `io` branch).
  Iterable<String> _ownTargets(NamespaceRef ref) => [
    for (final target in [ref.uri, ref.ioUri])
      if (target != null && index.loader.isOwn(target)) target,
  ];

  /// Records exports whose declarations are not in this surface.
  void _noteUnread(String from, NamespaceRef ref) {
    for (final branch in ref.otherBranches) {
      warnings.add('$from: conditional export branch "$branch" not read');
    }
    final target = ref.uri;
    if (target == null) {
      warnings.add('$from: export with an interpolated URI not read');
    } else if (!index.loader.isOwn(target)) {
      // Declarations of another package or the SDK belong to that
      // package's own surface; listing them here would differ between an
      // installed and a downloaded version of this package.
      warnings.add('$from: re-export of $target not expanded');
    }
  }
}
