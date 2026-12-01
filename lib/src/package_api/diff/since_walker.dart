/// Component (b): the `since` walk over intermediate releases (plan 3.2,
/// decision 10: walk by default, cached; `--no-walk` gives a bounded range).
///
/// The walk runs newest to oldest and stops for each API at the first
/// release that lacks it, which yields the start of its current continuous
/// presence (a removed and re-added API gets the re-addition) without
/// reading releases no change needs.
library;

import '../contract/diff_file.dart';
import '../contract/surface_file.dart';
import '../contract/wire_enums.dart';
import '../io/progress_reporter.dart';
import 'change_copy.dart';
import 'surface_lookup.dart';

/// Loads the surface of one version of the package being walked, or null
/// when that version cannot be obtained (which makes affected `since`
/// values inexact rather than failing the diff).
typedef VersionSurfaceLoader = Future<SurfaceFile?> Function(String version);

/// Result of a walk.
typedef SinceWalkResult = ({
  /// Changes with `since` (added) and `deprecatedSince` (deprecated) set.
  List<ApiChange> changes,

  /// Releases whose surface was actually read, ascending; becomes
  /// `DiffFile.releases`.
  List<String> releasesRead,
});

/// Finds the first release of each added API's current continuous presence.
class SinceWalker {
  /// Creates a walker.
  const SinceWalker();

  /// Annotates [changes].
  ///
  /// [releases] are the published stable versions from `from` to `to`
  /// inclusive, ascending. With [walk] false only the endpoints are read and
  /// every `since` is `exact: false` with `after` = `from`. An API removed
  /// and re-added gets the release of the re-addition.
  Future<SinceWalkResult> annotate({
    required List<ApiChange> changes,
    required List<String> releases,
    required VersionSurfaceLoader load,
    required bool walk,
    ProgressReporter progress = const SilentProgress(),
  }) async {
    if (releases.isEmpty) return (changes: changes, releasesRead: <String>[]);
    final read = <String>{};
    Future<SurfaceFile?> tracked(String version) async {
      final surface = await load(version);
      if (surface != null) read.add(version);
      return surface;
    }

    final targets = [
      for (var i = 0; i < changes.length; i++)
        if (_Target.of(changes[i], i) case final target?) target,
    ];
    // Both endpoints are always read: the diff itself was made from them.
    final newest = await tracked(releases.last);
    await tracked(releases.first);
    if (walk && newest != null) {
      await _walkBack(targets, releases, (
        load: tracked,
        newest: newest,
        progress: progress,
      ));
    }
    final annotated = List.of(changes);
    for (final t in targets) {
      final since = t.result(releases, walk: walk && newest != null);
      final change = annotated[t.at];
      annotated[t.at] = t.deprecation
          ? copyChange(change, deprecatedSince: since)
          : copyChange(change, since: since);
    }
    return (
      changes: annotated,
      releasesRead: [
        for (final v in releases)
          if (read.contains(v)) v,
      ],
    );
  }

  /// Reads releases newest first until every target has met a release that
  /// lacks it. The oldest release is `from`, which lacks all of them.
  Future<void> _walkBack(
    List<_Target> targets,
    List<String> releases,
    ({VersionSurfaceLoader load, SurfaceFile newest, ProgressReporter progress})
    context,
  ) async {
    final newestIndex = SurfaceIndex(context.newest);
    for (final t in targets) {
      t.start(newestIndex, releases.length - 1);
    }
    var open = List.of(targets);
    final total = releases.length - 1;
    for (var i = releases.length - 2; i > 0 && open.isNotEmpty; i--) {
      context.progress.progress(
        'since walk',
        done: releases.length - 1 - i,
        total: total,
        detail: releases[i],
      );
      final surface = await context.load(releases[i]);
      // An unobtainable release leaves every open target with a gap.
      if (surface == null) {
        context.progress.warning(
          '${releases[i]} could not be read; since may be inexact',
        );
        continue;
      }
      final index = SurfaceIndex(surface);
      open = [
        for (final t in open)
          if (t.visit(index, i)) t,
      ];
    }
  }
}

/// One change whose first release is being searched for.
class _Target {
  _Target._(this.at, this.kind, this.name, this.libraries, this.deprecation);

  /// Builds a target for additions and deprecations, else null: other kinds
  /// carry no `since`.
  static _Target? of(ApiChange change, int at) {
    final deprecation = change.kind == ApiChangeKind.deprecated;
    final addition =
        change.kind == ApiChangeKind.added ||
        change.kind == ApiChangeKind.parameterAdded;
    final parsed = parseChangeTarget(change.id);
    if ((!deprecation && !addition) || parsed == null) return null;
    return _Target._(
      at,
      change.declarationKind.wire,
      parsed,
      change.libraries,
      deprecation,
    );
  }

  /// Position of the change in the input list.
  final int at;
  final String kind;
  final ChangeTarget name;

  /// Libraries of the last release seen holding the API; followed backwards
  /// so a gradual move between libraries does not read as a gap in presence.
  Iterable<String> libraries;

  /// True when searching for when the deprecation appeared.
  final bool deprecation;

  /// For a positional parameter: its index in the newest release, because a
  /// rename in between must not look like the parameter appearing.
  int? position;

  /// Oldest release index known to hold the API.
  int present = 0;

  /// Newest release index known to lack it; `from` until proven otherwise.
  int absent = 0;

  /// True when an unread release sits inside the range of presence.
  bool gap = false;

  /// Records the newest release as present.
  void start(SurfaceIndex newest, int index) {
    present = index;
    if (name.parameter == null || name.named) return;
    for (final d in _declarations(newest)) {
      final positional = d.parameters.where((p) => !p.named).toList();
      final found = positional.indexWhere((p) => p.name == name.parameter);
      if (found >= 0) position = found;
    }
  }

  /// Examines release [index]; false once the boundary is found.
  bool visit(SurfaceIndex surface, int index) {
    final holder = _holder(surface);
    if (holder == null) {
      absent = index;
      return false;
    }
    // A skipped release between two sightings could hide a removal.
    if (present - index > 1) gap = true;
    present = index;
    libraries = holder.libraries;
    return true;
  }

  /// The final record. `exact` only when the release immediately before was
  /// read (or is `from`) and nothing inside the presence range was skipped.
  SinceInfo result(List<String> releases, {required bool walk}) {
    if (!walk) {
      return SinceInfo(
        version: releases.last,
        after: releases.first,
        exact: false,
      );
    }
    return SinceInfo(
      version: releases[present],
      after: releases[absent],
      exact: !gap && present - absent == 1,
    );
  }

  Iterable<SurfaceDeclaration> _declarations(SurfaceIndex surface) =>
      surface.matches(
        kind: kind,
        qualifiedName: name.qualifiedName,
        libraries: libraries,
      );

  /// The declaration in [surface] that counts as "the API is present".
  SurfaceDeclaration? _holder(SurfaceIndex surface) {
    for (final d in _declarations(surface)) {
      if (deprecation && d.deprecation == null) continue;
      if (name.parameter == null) return d;
      final has = position == null
          ? d.parameters.any(
              (p) => p.name == name.parameter && p.named == name.named,
            )
          : d.parameters.where((p) => !p.named).length > position!;
      if (has) return d;
    }
    return null;
  }
}
