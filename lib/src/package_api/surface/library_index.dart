/// Per-library facts the extractor needs: top-level declarations (parts
/// included) and the library's `import` and `export` directives with
/// their combinators and conditional branches.
library;

import 'package:analyzer/dart/ast/ast.dart';

import 'source_loader.dart';

/// Condition name whose branch is read alongside the default (plan 3.1).
const String ioCondition = 'dart.library.io';

/// One top-level declaration of a library.
class TopDecl {
  /// Creates a top-level declaration record.
  const TopDecl({
    required this.name,
    required this.node,
    required this.source,
    required this.libraryUri,
    this.variable,
  });

  /// Lookup name. Setters carry a trailing `=` (Dart's own setter naming)
  /// so a getter and setter of one name stay two namespace entries.
  final String name;

  /// Declaring node.
  final CompilationUnitMember node;

  /// The single variable, for top-level variable declarations.
  final VariableDeclaration? variable;

  /// File holding the declaration (a part file for part declarations).
  final ParsedSource source;

  /// URI of the library the declaration belongs to.
  final String libraryUri;

  /// Identity used to merge the same declaration reached through several
  /// exports (it is listed once, with every exporting library).
  String get key => '$libraryUri::$name';
}

/// One `import` or `export` directive.
class NamespaceRef {
  /// Creates a directive record.
  const NamespaceRef({
    required this.uri,
    required this.combinators,
    this.ioUri,
    this.otherBranches = const [],
    this.prefix,
  });

  /// Resolved URI of the default branch, or null when unresolvable.
  final String? uri;

  /// `dart.library.io` branch URI, when the directive is conditional.
  final String? ioUri;

  /// Other conditional branches, recorded as warnings, never read.
  final List<String> otherBranches;

  /// `show` / `hide` clauses in source order.
  final List<Combinator> combinators;

  /// Import prefix (`as p`), or null.
  final String? prefix;

  /// Whether [name] passes the combinators. `show x` admits the setter
  /// `x=` too, as in Dart, so the bare name is compared.
  bool admits(String name) {
    final bare = name.endsWith('=') ? name.substring(0, name.length - 1) : name;
    for (final c in combinators) {
      if (c is ShowCombinator && !c.shownNames.any((n) => n.name == bare)) {
        return false;
      }
      if (c is HideCombinator && c.hiddenNames.any((n) => n.name == bare)) {
        return false;
      }
    }
    return true;
  }

  /// Names listed in `show` clauses (empty when there are none).
  Set<String> get shownNames => {
    for (final c in combinators.whereType<ShowCombinator>())
      for (final n in c.shownNames) n.name,
  };
}

/// A library: its defining file, parts, declarations and directives.
class LibraryUnit {
  /// Creates a library record.
  LibraryUnit({required this.uri, required this.defining});

  /// Library URI.
  final String uri;

  /// Defining file.
  final ParsedSource defining;

  /// Top-level declarations by lookup name, private names included (a
  /// public extension may be `on` a private type of its own library).
  final Map<String, TopDecl> defined = {};

  /// Export directives (from the defining file and its parts).
  final List<NamespaceRef> exports = [];

  /// Import directives (from the defining file and its parts).
  final List<NamespaceRef> imports = [];
}

/// Builds and caches [LibraryUnit]s through a [SourceLoader].
class LibraryIndex {
  /// Creates an index over [loader].
  LibraryIndex(this.loader);

  /// File loader.
  final SourceLoader loader;

  final Map<String, LibraryUnit?> _cache = {};

  /// The library at [uri], or null when it is not readable or is a part.
  LibraryUnit? library(String uri) {
    if (_cache.containsKey(uri)) return _cache[uri];
    final source = loader.load(uri);
    final unit = source == null || source.isPart ? null : _build(source);
    _cache[uri] = unit;
    return unit;
  }

  /// Collects declarations and directives across the file and its parts.
  LibraryUnit _build(ParsedSource source) {
    final lib = LibraryUnit(uri: source.uri, defining: source);
    final seen = <String>{};
    final pending = [source];
    // Parts may declare their own parts (enhanced parts), so walk them as
    // a work list; `seen` stops a malformed part cycle.
    while (pending.isNotEmpty) {
      final file = pending.removeLast();
      if (!seen.add(file.uri)) continue;
      _readFile(lib, file, pending);
    }
    return lib;
  }

  /// Adds one file's directives and declarations to [lib].
  void _readFile(LibraryUnit lib, ParsedSource file, List<ParsedSource> parts) {
    for (final d in file.unit.directives) {
      if (d is ExportDirective) {
        lib.exports.add(_ref(file.uri, d, null));
      } else if (d is ImportDirective) {
        lib.imports.add(_ref(file.uri, d, d.prefix?.name));
      } else if (d is PartDirective) {
        final target = _resolveLiteral(file.uri, d.uri);
        final part = target == null ? null : loader.load(target);
        // Only files that really are parts join the library.
        if (part != null && part.isPart) parts.add(part);
      }
    }
    for (final member in file.unit.declarations) {
      for (final decl in _declsOf(member, file, lib.uri)) {
        // First declaration wins; a duplicate is a compile error in the
        // package itself and must not crash extraction.
        lib.defined.putIfAbsent(decl.name, () => decl);
      }
    }
  }

  /// Builds a directive record, separating conditional branches.
  NamespaceRef _ref(String base, NamespaceDirective d, String? prefix) {
    String? io;
    final others = <String>[];
    for (final config in d.configurations) {
      // toSource() renders the dotted name as written (`dart.library.io`)
      // regardless of how the token list is split across analyzer versions.
      final name = config.name.toSource();
      final target = _resolveLiteral(base, config.uri);
      if (name == ioCondition && io == null) {
        io = target;
      } else {
        others.add('if ($name) ${config.uri.stringValue ?? config.uri}');
      }
    }
    return NamespaceRef(
      uri: _resolveLiteral(base, d.uri),
      ioUri: io,
      otherBranches: others,
      combinators: d.combinators.toList(),
      prefix: prefix,
    );
  }

  /// Resolves a directive's string literal, or null for interpolated text.
  String? _resolveLiteral(String base, StringLiteral literal) {
    final value = literal.stringValue;
    return value == null ? null : loader.resolve(base, value);
  }

  /// The named top-level declarations one member contributes.
  Iterable<TopDecl> _declsOf(
    CompilationUnitMember m,
    ParsedSource file,
    String libraryUri,
  ) sync* {
    TopDecl make(String name, {VariableDeclaration? v}) => TopDecl(
      name: name,
      node: m,
      source: file,
      libraryUri: libraryUri,
      variable: v,
    );
    if (m is TopLevelVariableDeclaration) {
      for (final v in m.variables.variables) {
        yield make(v.name.lexeme, v: v);
      }
      return;
    }
    final name = topLevelName(m);
    if (name == null) return;
    // A top-level setter is keyed `name=` so it never replaces its getter.
    final isSetter = m is FunctionDeclaration && m.isSetter;
    yield make(isSetter ? '$name=' : name);
  }
}

/// Declared name of a top-level member, or null for an unnamed extension
/// (which is invisible outside its library and never listed, plan 4.3.1).
String? topLevelName(CompilationUnitMember m) => switch (m) {
  ClassDeclaration() => m.namePart.typeName.lexeme,
  MixinDeclaration() => m.name.lexeme,
  EnumDeclaration() => m.namePart.typeName.lexeme,
  ExtensionDeclaration() => m.name?.lexeme,
  ExtensionTypeDeclaration() => extensionTypePrimary(m).typeName.lexeme,
  TypeAlias() => m.name.lexeme,
  FunctionDeclaration() => m.name.lexeme,
  _ => null,
};

/// The primary constructor of an extension type (its name, type
/// parameters and representation parameter).
///
/// pubspec allows analyzer 13 and 14: 14 deprecates `primaryConstructor`
/// in favor of `namePart`, but 13 has no `namePart` on this node, so the
/// deprecated accessor is the only one that compiles against both.
PrimaryConstructorDeclaration extensionTypePrimary(
  ExtensionTypeDeclaration m,
) =>
    // ignore: deprecated_member_use -- only accessor in analyzer 13 and 14
    m.primaryConstructor;
