/// Finding "the same declaration" in another surface, shared by the differ
/// and the `since` walk so both apply one matching rule.
library;

import '../contract/api_id.dart';
import '../contract/surface_file.dart';

/// A surface indexed by kind and qualified name.
class SurfaceIndex {
  /// Indexes [surface] once; lookups are then independent of its size.
  SurfaceIndex(SurfaceFile surface) {
    for (final d in surface.declarations) {
      (_byName[_key(d.kind.wire, d.qualifiedName)] ??= []).add(d);
      _byQualifiedName[d.qualifiedName] ??= d;
    }
  }

  final Map<String, List<SurfaceDeclaration>> _byName = {};
  final Map<String, SurfaceDeclaration> _byQualifiedName = {};

  /// Declarations matching kind, qualified name and at least one library
  /// (`isSameDeclaration`), never compared by id or `declaredIn`.
  Iterable<SurfaceDeclaration> matches({
    required String kind,
    required String qualifiedName,
    required Iterable<String> libraries,
  }) => (_byName[_key(kind, qualifiedName)] ?? const <SurfaceDeclaration>[])
      .where(
        (d) => isSameDeclaration(
          kindA: kind,
          qualifiedNameA: qualifiedName,
          librariesA: libraries,
          kindB: d.kind.wire,
          qualifiedNameB: d.qualifiedName,
          librariesB: d.libraries,
        ),
      );

  /// Type parameter names visible inside [d]: its owner's, then its own.
  List<String> typeParameterNames(SurfaceDeclaration d) {
    final dot = d.qualifiedName.indexOf('.');
    final owner = dot < 0
        ? null
        : _byQualifiedName[d.qualifiedName.substring(0, dot)];
    return [
      ...?owner?.typeParameters.map((t) => t.name),
      ...d.typeParameters.map((t) => t.name),
    ];
  }

  /// Space cannot occur in a kind name, so the key is unambiguous.
  String _key(String kind, String qualifiedName) => '$kind $qualifiedName';
}

/// The parts of a change id: the declaration's qualified name and, for a
/// parameter id, the parameter.
typedef ChangeTarget = ({String qualifiedName, String? parameter, bool named});

/// `(name)` or `(name:)` at the end of a parameter id.
final RegExp _parameterSuffix = RegExp(r'\(([A-Za-z_$][\w$]*)(:?)\)$');

/// Splits a change [id] built by `apiId` / `parameterId`; null when [id] is
/// not an API id.
ChangeTarget? parseChangeTarget(String id) {
  final parsed = parseApiId(id);
  if (parsed == null) return null;
  final match = _parameterSuffix.firstMatch(parsed.qualifiedName);
  if (match == null) {
    return (qualifiedName: parsed.qualifiedName, parameter: null, named: false);
  }
  return (
    qualifiedName: parsed.qualifiedName.substring(0, match.start),
    parameter: match.group(1),
    named: match.group(2) == ':',
  );
}
