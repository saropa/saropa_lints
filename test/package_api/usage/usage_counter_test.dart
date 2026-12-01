/// Resolved usage counting against a fixture project (plan 3.4 rules):
/// ids from the surface rule, scopes, named arguments, locations,
/// generated code out of totals, re-export credit, subclassing, overriding
/// and implicit constructors, completeness, and batching.
library;

import 'package:saropa_lints/src/package_api/contract/schema.dart';
import 'package:saropa_lints/src/package_api/contract/surface_file.dart';
import 'package:saropa_lints/src/package_api/contract/usage_file.dart';
import 'package:saropa_lints/src/package_api/contract/wire_enums.dart';
import 'package:saropa_lints/src/package_api/io/installed_packages.dart';
import 'package:saropa_lints/src/package_api/usage/usage_counter.dart';
import 'package:test/test.dart';

import 'usage_fixture.dart';

const Generator _generator = Generator(name: 'saropa_lints', version: '0');
const String _main = 'package:pkg_a/pkg_a.dart';

void main() {
  late UsageFixture fixture;
  late Map<String, InstalledPackage> installed;
  late UsageFile result;

  Future<UsageFile> count({
    UsageCounter counter = const UsageCounter(),
    InstalledSurfaceLookup? surfaces,
  }) => counter.count(
    UsageRequest(projectRoot: fixture.projectRoot),
    generator: _generator,
    installed: installed,
    surfaces: surfaces ?? (_) async => null,
  );

  setUpAll(() async {
    fixture = UsageFixture.create();
    installed = await readInstalledPackages(fixture.projectRoot);
    result = await count();
  });

  tearDownAll(() => fixture.dispose());

  PackageUsage pkg(String name) => result.package(name)!;

  ApiUsage api(String id) => pkg('pkg_a').apis.firstWhere(
    (a) => a.id == id,
    orElse: () =>
        fail('no usage for $id; have ${pkg('pkg_a').apis.map((a) => a.id)}'),
  );

  test('counts direct dependencies only, sorted, stamped', () {
    expect(result.packages.map((p) => p.name), ['pkg_a', 'pkg_c']);
    expect(result.generator.extractionVersion, usageExtractionVersion);
    expect(result.inputs.pubspecLockSha256, isNotNull);
    expect(pkg('pkg_a').version, '1.2.0');
    expect(pkg('pkg_a').dependency, DependencyKind.direct);
  });

  test('ids use the main library and Owner.new for constructors', () {
    expect(api('$_main#Widget').kind, DeclarationKind.classKind);
    expect(api('$_main#Widget.new').kind, DeclarationKind.constructor);
    expect(api('$_main#Widget.named').kind, DeclarationKind.constructor);
    expect(api('$_main#Widget.run').kind, DeclarationKind.method);
    expect(api('$_main#Widget.count').kind, DeclarationKind.getter);
    expect(api('$_main#Widget.defaultSize').kind, DeclarationKind.field);
    expect(api('$_main#topFn').kind, DeclarationKind.function);
    expect(api('$_main#WidgetX.shout').kind, DeclarationKind.getter);
  });

  test('app, test and generated scopes are counted separately', () {
    final widget = api('$_main#Widget');
    // App: `Widget(` and `Widget.defaultSize`; test: `Widget.named`;
    // generated: return type and constructor call in models.g.dart.
    expect(widget.references, {'app': 2, 'test': 1, 'generated': 2});
    expect(widget.totalReferences, 3);
    expect(api('$_main#Widget.named').references, {'app': 0, 'test': 1});
  });

  test('named arguments are tallied, generated sites excluded', () {
    final ctor = api('$_main#Widget.new');
    expect(ctor.references, {'app': 1, 'test': 0, 'generated': 1});
    expect(ctor.namedArguments, {'flag': 1, 'label': 1});
    expect(api('$_main#Widget.run').namedArguments, {'times': 1});
    expect(api('$_main#topFn').namedArguments, {'n': 1});
  });

  test('locations are project-relative, 1-based, sorted', () {
    final run = api('$_main#Widget.run').locations.single;
    expect(run.path, 'lib/main.dart');
    expect(run.line, 5);
    expect(run.column, 5);
    expect(run.scope, UsageScope.app);
    expect(run.namedArguments, ['times']);
    final ctor = api('$_main#Widget.new').locations;
    expect(ctor.map((l) => l.path), ['lib/main.dart', 'lib/models.g.dart']);
    expect(ctor.first.line, 4);
    expect(ctor.first.column, 13);
    expect(ctor.last.scope, UsageScope.generated);
  });

  test('a re-export is credited to the imported package', () {
    final helper = api('$_main#Helper');
    expect(helper.declaringPackage, 'pkg_b');
    expect(api('$_main#Helper.new').declaringPackage, 'pkg_b');
    expect(api('$_main#Helper.twice').references['app'], 1);
  });

  test('subclassing, overriding and implicit constructors count', () {
    expect(api('$_main#Base').references['app'], 1);
    expect(api('$_main#Base.onEvent').references['app'], 1);
    expect(api('$_main#Base.new').references['app'], 1);
  });

  test('package totals: spread, breadth, weight, completeness', () {
    final a = pkg('pkg_a');
    expect(a.complete, isTrue);
    expect(a.unresolvedFiles, 0);
    // main.dart and main_test.dart; the generated importer is excluded.
    expect(a.importingFiles, 2);
    expect(a.apisAvailable, isNull);
    expect(a.apisUsed, a.apis.where((x) => x.totalReferences > 0).length);
    expect(
      a.references,
      a.apis.fold<int>(0, (sum, x) => sum + x.totalReferences),
    );
    // A package that is not fetched reads as unknown, not zero.
    expect(pkg('pkg_c').complete, isFalse);
    expect(pkg('pkg_c').references, 0);
  });

  test('surface ids win and fill apisAvailable', () async {
    final surface = SurfaceFile(
      generator: _generator,
      package: 'pkg_a',
      version: '1.2.0',
      declarations: const [
        SurfaceDeclaration(
          id: 'package:pkg_a/extra.dart#Widget',
          kind: DeclarationKind.classKind,
          qualifiedName: 'Widget',
          libraries: ['package:pkg_a/extra.dart'],
          declaredIn: 'lib/src/widget.dart',
        ),
        SurfaceDeclaration(
          id: '$_main#Base',
          kind: DeclarationKind.classKind,
          qualifiedName: 'Base',
          libraries: [_main],
          declaredIn: 'lib/src/widget.dart',
        ),
        SurfaceDeclaration(
          id: '$_main#topFn',
          kind: DeclarationKind.function,
          qualifiedName: 'topFn',
          libraries: [_main],
          declaredIn: 'lib/src/fns.dart',
        ),
      ],
    );
    final withSurface = await count(
      surfaces: (name) async => name == 'pkg_a' ? surface : null,
    );
    final a = withSurface.package('pkg_a')!;
    expect(a.apisAvailable, 3);
    final ids = a.apis.map((x) => x.id).toSet();
    expect(ids, contains('package:pkg_a/extra.dart#Widget'));
    expect(ids, isNot(contains('$_main#Widget')));
    // Not in the surface: falls back to the computed id.
    expect(ids, contains('$_main#Widget.run'));
  });

  test('a throwing surface lookup only loses apisAvailable', () async {
    final again = await count(surfaces: (_) async => throw StateError('x'));
    expect(again.package('pkg_a')!.apisAvailable, isNull);
    expect(again.package('pkg_a')!.references, pkg('pkg_a').references);
  });

  test('one file per batch gives the same counts', () async {
    final batched = await count(counter: const UsageCounter(batchSize: 1));
    Map<String, Object?> body(UsageFile f) => f.toJson()..remove('generatedAt');
    expect(body(batched), body(result));
  });
}
