/// Round-trip and tolerance tests for the package API 1.0.0 contract models.
///
/// Each model is written, encoded, decoded and re-read; the second write
/// must equal the first, which proves every field survives serialization.
library;

import 'dart:convert';

import 'package:saropa_lints/src/package_api/contract/contract.dart';
import 'package:test/test.dart';

const _gen = Generator(name: 'saropa_lints', version: '17.13.0');

/// Encodes and decodes [json] the way a file round-trip would.
Object? _wire(Map<String, Object?> json) => jsonDecode(jsonEncode(json));

void main() {
  group('schema header', () {
    test('writes 1.0.0 and accepts 1, 1.0 and 1.0.0', () {
      final json = schemaHeader(PackageApiSchemas.usage, _gen);
      expect(json['schemaVersion'], '1.0.0');
      for (final v in ['1', '1.0', '1.0.0', '1.4.2']) {
        final doc = {'schema': PackageApiSchemas.usage, 'schemaVersion': v};
        expect(checkSchemaHeader(doc, PackageApiSchemas.usage), v);
      }
    });

    test('refuses an unknown major, a missing version, or another schema', () {
      Map<String, Object?> doc(String schema, Object? v) => {
        'schema': schema,
        'schemaVersion': v,
      };
      expect(
        () => checkSchemaHeader(
          doc(PackageApiSchemas.usage, '2.0.0'),
          PackageApiSchemas.usage,
        ),
        throwsA(isA<SchemaVersionException>()),
      );
      expect(
        () => checkSchemaHeader(
          doc(PackageApiSchemas.usage, null),
          PackageApiSchemas.usage,
        ),
        throwsA(isA<SchemaVersionException>()),
      );
      expect(
        () => checkSchemaHeader(
          doc(PackageApiSchemas.diff, '1.0.0'),
          PackageApiSchemas.usage,
        ),
        throwsA(isA<SchemaVersionException>()),
      );
    });
  });

  test('surface file round-trips, including the plan 4.3.1 example', () {
    const decl = SurfaceDeclaration(
      id: 'package:example/example.dart#NumListExtensions.total',
      kind: DeclarationKind.getter,
      qualifiedName: 'NumListExtensions.total',
      libraries: ['package:example/example.dart'],
      declaredIn: 'lib/list/num_list_extensions.dart',
      isStatic: false,
      type: 'T',
      extensionOn: ExtensionOn(
        typeParameters: [TypeParameterInfo(name: 'T', bound: 'num')],
        type: TypeRef(
          display: 'List<T>?',
          element: 'dart:core#List',
          nullable: true,
          typeArguments: [TypeRef(display: 'T')],
        ),
      ),
      deprecation: Deprecation(message: 'Use sum'),
      parameters: [
        ApiParameter(
          name: 'x',
          type: 'int',
          required: false,
          named: true,
          defaultValue: '0',
        ),
      ],
    );
    final file = SurfaceFile(
      generator: _gen.withExtraction(1),
      generatedAt: DateTime.utc(2026, 12, 1),
      package: 'example',
      version: '1.0.0',
      declarations: const [decl],
    );
    final first = file.toJson();
    final again = SurfaceFile.fromJson(_wire(first));
    expect(again.toJson(), first);
    expect(again.generator.extractionVersion, 1);
    expect(
      again.declarations.single.extensionOn!.type.element,
      'dart:core#List',
    );
  });

  test('surface: unknown fields ignored, unknown kind reads as other', () {
    final json = {
      ...schemaHeader(PackageApiSchemas.surface, _gen),
      'package': 'p',
      'version': '1.0.0',
      'futureField': {'x': 1},
      'declarations': [
        {'id': 'package:p/p.dart#X', 'kind': 'macro', 'newThing': true},
      ],
    };
    final file = SurfaceFile.fromJson(_wire(json));
    final d = file.declarations.single;
    expect(d.kind, DeclarationKind.other);
    // qualifiedName falls back to the id's name part.
    expect(d.qualifiedName, 'X');
    // Top-level declarations do not write `static`.
    expect(d.toJson().containsKey('static'), isFalse);
  });

  test('surface: declaration without id is a format error', () {
    final json = {
      ...schemaHeader(PackageApiSchemas.surface, _gen),
      'package': 'p',
      'version': '1.0.0',
      'declarations': [
        {'kind': 'class'},
      ],
    };
    expect(
      () => SurfaceFile.fromJson(_wire(json)),
      throwsA(isA<ContractFormatException>()),
    );
  });

  test('diff file round-trips and reports inexact since', () {
    final file = DiffFile(
      generator: _gen.withExtraction(1),
      package: 'material_ui',
      from: '1.11.0',
      to: '1.12.0',
      walked: true,
      releases: const ['1.11.0', '1.11.1', '1.12.0'],
      changelogFound: true,
      changes: const [
        ApiChange(
          id: 'package:material_ui/material_ui.dart#Tooltip.new(showOnFocus:)',
          kind: ApiChangeKind.parameterAdded,
          declarationKind: DeclarationKind.constructor,
          libraries: ['package:material_ui/material_ui.dart'],
          breaking: false,
          since: SinceInfo(version: '1.12.0', after: '1.11.1', exact: true),
          changelog: ['Adds Tooltip.showOnFocus'],
        ),
        ApiChange(
          id: 'package:material_ui/material_ui.dart#Old',
          kind: ApiChangeKind.deprecated,
          libraries: ['package:material_ui/material_ui.dart'],
          breaking: false,
          deprecation: Deprecation(),
          deprecatedSince: SinceInfo(
            version: '1.12.0',
            after: '1.11.0',
            exact: false,
          ),
          before: 'a',
          after: 'b',
        ),
      ],
      unmatchedChangelog: const [
        ChangelogBullet(
          version: '1.12.0',
          category: ChangelogCategory.behavior,
          text: 'Uses ColorScheme.scrim',
        ),
      ],
    );
    final first = file.toJson();
    final again = DiffFile.fromJson(_wire(first));
    expect(again.toJson(), first);
    expect(again.hasInexactSince, isTrue);
    // Bare @deprecated: object present, message null.
    expect(again.changes.last.deprecation!.message, isNull);
  });

  test('usage file round-trips; totals exclude generated code', () {
    const api = ApiUsage(
      id: 'package:material_ui/material_ui.dart#Tooltip',
      kind: DeclarationKind.classKind,
      references: {'app': 2, 'test': 1, 'generated': 5},
      namedArguments: {'message': 2},
      locations: [
        UsageLocation(
          path: 'lib/a.dart',
          line: 12,
          column: 5,
          scope: UsageScope.app,
          namedArguments: ['message'],
        ),
      ],
    );
    final file = UsageFile(
      generator: _gen,
      inputs: const UsageInputs(
        pubspecLockSha256: 'aa',
        sourceDigestSha256: 'bb',
        roots: ['lib', 'test'],
      ),
      packages: const [
        PackageUsage(
          name: 'material_ui',
          version: '1.12.0',
          dependency: DependencyKind.direct,
          complete: true,
          importingFiles: 3,
          apisAvailable: 4,
          apisUsed: 1,
          references: 3,
          apis: [api],
        ),
      ],
    );
    final first = file.toJson();
    final again = UsageFile.fromJson(_wire(first));
    expect(again.toJson(), first);
    expect(again.package('material_ui')!.apis.single.totalReferences, 3);
    expect(again.package('missing'), isNull);
  });

  test('usage: missing complete reads as false (zero is never trusted)', () {
    final p = PackageUsage.fromJson({'name': 'x'});
    expect(p.complete, isFalse);
    expect(p.apisAvailable, isNull);
  });

  test('review file round-trips; dismissal wins over done', () {
    final state = PackageReviewState(
      reviewedVersion: '1.11.0',
      baselineSource: BaselineSource.gitHistory,
      reviewedAt: DateTime.utc(2026, 12, 1),
      dismissed: const ['b', 'a'],
      done: const ['a', 'c'],
    );
    final file = ReviewFile(generator: _gen).withPackage('ui', state);
    final first = file.toJson();
    final again = ReviewFile.fromJson(_wire(first));
    expect(again.toJson(), first);
    final s = again.packages['ui']!;
    expect(s.dismissed, ['a', 'b']);
    expect(s.stateOf('a'), ItemState.dismissed);
    expect(s.stateOf('c'), ItemState.done);
    expect(s.stateOf('z'), ItemState.open);
  });

  test('review: one malformed package does not lose the others', () {
    final json = {
      ...schemaHeader(PackageApiSchemas.review, _gen),
      'packages': {
        'bad': {'dismissed': []},
        'good': {'reviewedVersion': '1.0.0', 'baselineSource': 'user'},
      },
    };
    final file = ReviewFile.fromJson(_wire(json));
    expect(file.packages.keys, ['good']);
  });

  test('status report round-trips', () {
    final report = StatusReport(
      generator: _gen,
      state: DataState.stale,
      reason: 'pubspec.lock changed',
      command: 'dart run saropa_lints package-api usage',
      files: const [
        FileStatus(
          kind: ContractFileKind.usage,
          path: '.saropa/package_api/usage.json',
          state: FileState.stale,
          reason: 'pubspec.lock changed',
          command: 'dart run saropa_lints package-api usage',
        ),
      ],
    );
    final first = report.toJson();
    expect(StatusReport.fromJson(_wire(first)).toJson(), first);
  });

  test('whats-new report round-trips; absent stale reads as stale', () {
    const item = AdviceItem(
      itemId: 'parameterAdded:package:ui/ui.dart#Tooltip.new(showOnFocus:)',
      tier: AdviceTier.newOnUsed,
      state: ItemState.open,
      apiId: 'package:ui/ui.dart#Tooltip.new(showOnFocus:)',
      changeKind: ApiChangeKind.parameterAdded,
      group: 'package:ui/ui.dart#Tooltip',
      references: 2,
      since: SinceInfo(version: '1.12.0', after: '1.11.1', exact: true),
    );
    final report = WhatsNewReport(
      generator: _gen,
      stale: false,
      packages: const [
        PackageAdvice(
          package: 'ui',
          reviewedVersion: '1.11.0',
          installedVersion: '1.12.0',
          usageComplete: true,
          ranges: [
            RangeAdvice(
              range: ReleaseRange.justInstalled,
              from: '1.11.0',
              to: '1.12.0',
              items: [item],
              moreCount: 3,
            ),
          ],
        ),
      ],
    );
    final first = report.toJson();
    expect(WhatsNewReport.fromJson(_wire(first)).toJson(), first);
    final bare = WhatsNewReport.fromJson(
      _wire(schemaHeader(PackageApiSchemas.whatsNew, _gen)),
    );
    expect(bare.stale, isTrue);
  });

  test('index upsert replaces by path and keeps order', () {
    var index = const IndexFile(generator: _gen);
    index = index.upsert(
      const IndexEntry(kind: ContractFileKind.usage, path: 'usage.json'),
    );
    index = index.upsert(
      const IndexEntry(
        kind: ContractFileKind.surface,
        path: 'surface/ui@1.0.0.json',
        package: 'ui',
        version: '1.0.0',
      ),
    );
    index = index.upsert(
      const IndexEntry(kind: ContractFileKind.usage, path: 'usage.json'),
    );
    expect(index.files.map((f) => f.path), [
      'surface/ui@1.0.0.json',
      'usage.json',
    ]);
    final first = index.toJson();
    expect(IndexFile.fromJson(_wire(first)).toJson(), first);
  });

  test('dependency kind maps pubspec.lock values', () {
    expect(DependencyKind.fromLock('direct main'), DependencyKind.direct);
    expect(DependencyKind.fromLock('direct dev'), DependencyKind.dev);
    expect(DependencyKind.fromLock('transitive'), DependencyKind.transitive);
    expect(DependencyKind.fromLock('weird'), DependencyKind.other);
  });
}
