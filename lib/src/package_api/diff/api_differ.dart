/// Component (b): comparing two surfaces (plan 3.2).
library;

import '../contract/diff_file.dart';
import '../contract/surface_file.dart';
import '../contract/wire_enums.dart';
import 'declaration_diff.dart';
import 'surface_lookup.dart';

/// Diff algorithm version, stamped as `generator.extractionVersion` on diff
/// files. Bump when the same two surfaces would produce different changes;
/// diff files with another value are stale (plan 4.5).
const int diffExtractionVersion = 1;

/// Compares two surfaces of one package.
class ApiDiffer {
  /// Creates a differ.
  const ApiDiffer();

  /// Changes from [from] to [to], sorted by id then kind, without `since`
  /// or changelog (added later by `SinceWalker` and `ChangelogAttacher`).
  ///
  /// Contract: declarations match with `isSameDeclaration` (kind, qualified
  /// name, intersecting libraries), never by id or `declaredIn`, so a file
  /// move reports nothing. Required parameter added, removal and narrowed
  /// type set `breaking: true`. Renames are removed plus added.
  ///
  /// Members of an added or removed type are listed individually, so a
  /// consumer can look up any member it uses or wants a `since` for.
  List<ApiChange> compare(SurfaceFile from, SurfaceFile to) {
    final oldIndex = SurfaceIndex(from);
    final newIndex = SurfaceIndex(to);
    final unmatched = Set<SurfaceDeclaration>.identity()
      ..addAll(from.declarations);
    final changes = <ApiChange>[];
    final pending = <SurfaceDeclaration>[];

    // Exact ids pair first, so that when two libraries export same-named
    // declarations an overlapping export cannot steal the obvious partner.
    for (final next in to.declarations) {
      final old = _partner(oldIndex, next, unmatched, sameId: true);
      if (old == null) {
        pending.add(next);
        continue;
      }
      unmatched.remove(old);
      changes.addAll(
        diffDeclaration(
          (old: old, index: oldIndex),
          (old: next, index: newIndex),
        ),
      );
    }
    // The rest pair on libraries alone (the id moved to the main library).
    for (final next in pending) {
      final old = _partner(oldIndex, next, unmatched, sameId: false);
      if (old == null) {
        changes.add(_presence(next, ApiChangeKind.added));
        continue;
      }
      unmatched.remove(old);
      changes.addAll(
        diffDeclaration(
          (old: old, index: oldIndex),
          (old: next, index: newIndex),
        ),
      );
    }
    changes.addAll(unmatched.map((d) => _presence(d, ApiChangeKind.removed)));
    return changes..sort(_order);
  }

  /// The not-yet-paired old declaration that is the same as [next].
  SurfaceDeclaration? _partner(
    SurfaceIndex oldIndex,
    SurfaceDeclaration next,
    Set<SurfaceDeclaration> unmatched, {
    required bool sameId,
  }) {
    final candidates = oldIndex.matches(
      kind: next.kind.wire,
      qualifiedName: next.qualifiedName,
      libraries: next.libraries,
    );
    for (final old in candidates) {
      if (unmatched.contains(old) && (!sameId || old.id == next.id)) {
        return old;
      }
    }
    return null;
  }

  /// An added or removed declaration. Only removal is breaking.
  ApiChange _presence(SurfaceDeclaration d, ApiChangeKind kind) => ApiChange(
    id: d.id,
    kind: kind,
    declarationKind: d.kind,
    libraries: d.libraries,
    breaking: kind == ApiChangeKind.removed,
    // A declaration that arrives already deprecated says so on the entry.
    deprecation: kind == ApiChangeKind.added ? d.deprecation : null,
  );

  /// Stable output order: id, then kind; the declaration kind separates a
  /// getter and a setter, which share an id.
  int _order(ApiChange a, ApiChange b) {
    var result = a.id.compareTo(b.id);
    if (result == 0) result = a.kind.wire.compareTo(b.kind.wire);
    if (result != 0) return result;
    return a.declarationKind.wire.compareTo(b.declarationKind.wire);
  }
}
