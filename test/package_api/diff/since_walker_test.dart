/// `since` walk: exact, bounded, and removed-then-re-added.
library;

import 'package:saropa_lints/src/package_api/contract/contract.dart';
import 'package:saropa_lints/src/package_api/diff/api_differ.dart';
import 'package:saropa_lints/src/package_api/diff/since_walker.dart';
import 'package:test/test.dart';

import 'surface_builders.dart';

const List<String> _releases = ['1.0.0', '1.1.0', '1.2.0', '1.3.0'];

/// Walks surfaces given per release; a null list is an unobtainable release.
Future<SinceWalkResult> _walk(
  List<List<SurfaceDeclaration>?> releases, {
  bool walk = true,
}) {
  final byVersion = {
    for (var i = 0; i < releases.length; i++)
      if (releases[i] case final d?) _releases[i]: surface(_releases[i], d),
  };
  return const SinceWalker().annotate(
    changes: const ApiDiffer().compare(
      byVersion[_releases.first]!,
      byVersion[_releases.last]!,
    ),
    releases: _releases,
    walk: walk,
    load: (v) async => byVersion[v],
  );
}

(String, String?, bool) _record(SinceInfo s) => (s.version, s.after, s.exact);

void main() {
  final api = [decl('Added')];
  final none = <SurfaceDeclaration>[];

  test('exact since names the release that added the API', () async {
    final result = await _walk([none, none, api, api]);
    expect(_record(result.changes.single.since!), ('1.2.0', '1.1.0', true));
    expect(result.releasesRead, ['1.0.0', '1.1.0', '1.2.0', '1.3.0']);
  });

  test('stops reading once the boundary is found', () async {
    final result = await _walk([none, none, none, api]);
    expect(_record(result.changes.single.since!), ('1.3.0', '1.2.0', true));
    expect(result.releasesRead, ['1.0.0', '1.2.0', '1.3.0']);
  });

  test('an unobtainable boundary release gives a bounded range', () async {
    final result = await _walk([none, null, api, api]);
    expect(_record(result.changes.single.since!), ('1.2.0', '1.0.0', false));
    expect(result.releasesRead, ['1.0.0', '1.2.0', '1.3.0']);
  });

  test('a gap inside the range of presence is not exact', () async {
    final result = await _walk([none, api, null, api]);
    expect(_record(result.changes.single.since!), ('1.1.0', '1.0.0', false));
  });

  test('removed then re-added gets the re-addition', () async {
    final result = await _walk([none, api, none, api]);
    expect(_record(result.changes.single.since!), ('1.3.0', '1.2.0', true));
  });

  test('--no-walk bounds every since by the endpoints', () async {
    final result = await _walk([none, api, api, api], walk: false);
    expect(_record(result.changes.single.since!), ('1.3.0', '1.0.0', false));
    expect(result.releasesRead, ['1.0.0', '1.3.0']);
  });

  test('parameters and deprecations are walked too', () async {
    SurfaceDeclaration fn(List<ApiParameter> p, {bool old = false}) => decl(
      'run',
      kind: DeclarationKind.function,
      parameters: p,
      deprecation: old ? const Deprecation() : null,
    );
    final result = await _walk([
      [fn(const [])],
      [
        fn([named('x')]),
      ],
      [
        fn([named('x')], old: true),
      ],
      [
        fn([named('x')], old: true),
      ],
    ]);
    final byKind = {for (final c in result.changes) c.kind: c};
    expect(_record(byKind[ApiChangeKind.parameterAdded]!.since!), (
      '1.1.0',
      '1.0.0',
      true,
    ));
    expect(_record(byKind[ApiChangeKind.deprecated]!.deprecatedSince!), (
      '1.2.0',
      '1.1.0',
      true,
    ));
  });

  test('a positional parameter renamed midway keeps its since', () async {
    SurfaceDeclaration fn(List<ApiParameter> p) =>
        decl('run', kind: DeclarationKind.function, parameters: p);
    final result = await _walk([
      [fn(const [])],
      [
        fn([positional('first')]),
      ],
      [
        fn([positional('renamed')]),
      ],
      [
        fn([positional('renamed')]),
      ],
    ]);
    expect(_record(result.changes.single.since!), ('1.1.0', '1.0.0', true));
  });
}
