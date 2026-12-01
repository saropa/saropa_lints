/// Reads and parses the Dart files of one package for surface extraction.
///
/// Only the package's own `lib/` is readable here. Declarations that a
/// public library re-exports from another package are deliberately not
/// expanded (see `export_namespace.dart`): the archive of an older version
/// has no resolved dependency set, so expanding them for the installed
/// version only would make every diff report them as added or removed.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;

/// One parsed file of the package.
class ParsedSource {
  /// Creates a parsed-file record.
  const ParsedSource({
    required this.uri,
    required this.declaredIn,
    required this.unit,
  });

  /// `package:<name>/<path>` URI of the file.
  final String uri;

  /// Package-relative path with forward slashes (`lib/src/a.dart`), the
  /// form written to `SurfaceDeclaration.declaredIn`.
  final String declaredIn;

  /// Unresolved syntax tree. The code is parsed, never run or resolved,
  /// because a downloaded archive has no dependency set to resolve against.
  final CompilationUnit unit;

  /// Whether this file is a `part of` another library. Parts belong to
  /// their parent library and are never libraries themselves.
  bool get isPart => unit.directives.any((d) => d is PartOfDirective);
}

/// Loads `package:<packageName>/...` files from [packageRoot]`/lib`,
/// caching each parse (including misses) so the export fixed point and the
/// type scope never parse a file twice.
class SourceLoader {
  /// Creates a loader for one package directory.
  SourceLoader({required this.packageName, required String packageRoot})
    : libDir = p.join(p.normalize(p.absolute(packageRoot)), 'lib');

  /// Package whose files are readable.
  final String packageName;

  /// Absolute `lib/` directory.
  final String libDir;

  /// Extraction notes (unparseable files, files that do not exist).
  final List<String> warnings = [];

  final Map<String, ParsedSource?> _cache = {};

  /// The `package:` URI prefix of this package, e.g. `package:a/`.
  String get _ownPrefix => 'package:$packageName/';

  /// Whether [uri] names a file inside this package's `lib/`.
  bool isOwn(String uri) => uri.startsWith(_ownPrefix);

  /// Every `.dart` file under `lib/` outside `lib/src/`, as URIs, sorted.
  ///
  /// Plan 4.2: a file outside `lib/src/` is a public library by path even
  /// when nothing exports it, so these are the candidate public libraries
  /// (part files are filtered out by the caller after parsing).
  List<String> publicLibraryCandidates() {
    final dir = Directory(libDir);
    if (!dir.existsSync()) {
      throw FileSystemException('package has no lib/ directory', libDir);
    }
    final out = <String>[];
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final rel = p.relative(entity.path, from: libDir).replaceAll(r'\', '/');
      // lib/src/ is private by convention (plan 3.1); only an export makes
      // its declarations public.
      if (rel == 'src' || rel.startsWith('src/')) continue;
      out.add('$_ownPrefix$rel');
    }
    out.sort();
    return out;
  }

  /// Resolves [reference] (as written in a directive) against [baseUri].
  ///
  /// Returns null for an unparseable URI string so one bad directive does
  /// not abort the whole extraction.
  String? resolve(String baseUri, String reference) {
    try {
      return Uri.parse(baseUri).resolve(reference).toString();
    } on FormatException {
      return null;
    }
  }

  /// Parses the file at [uri], or returns null when it is not part of this
  /// package or does not exist. A missing in-package file is recorded as a
  /// warning because it means a directive points nowhere.
  ParsedSource? load(String uri) {
    if (_cache.containsKey(uri)) return _cache[uri];
    final parsed = isOwn(uri) ? _parseOwn(uri) : null;
    _cache[uri] = parsed;
    return parsed;
  }

  /// Reads and parses one in-package file.
  ParsedSource? _parseOwn(String uri) {
    final rel = uri.substring(_ownPrefix.length);
    final file = File(p.joinAll([libDir, ...rel.split('/')]));
    if (!file.existsSync()) {
      warnings.add('$uri is referenced but does not exist; not read');
      return null;
    }
    // throwIfDiagnostics: false keeps a file with one syntax error useful;
    // the parser recovers and the error count is reported as a warning.
    final result = parseString(
      content: file.readAsStringSync(),
      path: file.path,
      throwIfDiagnostics: false,
    );
    if (result.errors.isNotEmpty) {
      warnings.add(
        '$uri has ${result.errors.length} parse error(s); declarations '
        'were read from the recovered syntax tree',
      );
    }
    return ParsedSource(uri: uri, declaredIn: 'lib/$rel', unit: result.unit);
  }
}
