/// Lookup from a referenced declaration to its entry in the installed
/// surface file, so usage is keyed by exactly the id the extractor wrote
/// (plan 3.4: "keyed by the surface API id").
library;

import '../contract/surface_file.dart';
import '../contract/wire_enums.dart';

/// Kinds that describe the same storage from a caller's point of view: a
/// reference to `x.value` may be an explicit getter in one package and a
/// field in another, and the surface spells whichever the source declared.
const Set<DeclarationKind> _propertyKinds = {
  DeclarationKind.getter,
  DeclarationKind.setter,
  DeclarationKind.field,
  DeclarationKind.variable,
};

/// Index over one surface file.
class SurfaceIndex {
  /// Builds the index; declarations are grouped by qualified name.
  SurfaceIndex(this.file) {
    for (final declaration in file.declarations) {
      _byName.putIfAbsent(declaration.qualifiedName, () => []).add(declaration);
    }
  }

  /// The indexed surface.
  final SurfaceFile file;

  final Map<String, List<SurfaceDeclaration>> _byName = {};

  /// Number of declarations, reported as `apisAvailable`.
  int get declarationCount => file.declarations.length;

  /// Finds the declaration for [qualifiedName] of [kind].
  ///
  /// Preference order: same kind, then a compatible property kind, then
  /// any kind. Among equals, the entry declared in [declaredIn] wins (two
  /// same-named declarations can exist when libraries `hide` one another),
  /// then the lowest id, so the choice is deterministic. A setter is also
  /// looked up as `name=` in case the extractor spells setters that way.
  SurfaceDeclaration? find(
    String qualifiedName,
    DeclarationKind kind, {
    String? declaredIn,
  }) {
    final candidates = [
      ...?_byName[qualifiedName],
      if (kind == DeclarationKind.setter) ...?_byName['$qualifiedName='],
    ];
    if (candidates.isEmpty) return null;
    final sameKind = candidates.where((d) => d.kind == kind).toList();
    final compatible = _propertyKinds.contains(kind)
        ? candidates.where((d) => _propertyKinds.contains(d.kind)).toList()
        : const <SurfaceDeclaration>[];
    final pool = sameKind.isNotEmpty
        ? sameKind
        : compatible.isNotEmpty
        ? compatible
        : candidates;
    pool.sort((a, b) {
      final aHere = a.declaredIn == declaredIn ? 0 : 1;
      final bHere = b.declaredIn == declaredIn ? 0 : 1;
      return aHere != bHere ? aHere - bHere : a.id.compareTo(b.id);
    });
    return pool.first;
  }
}
