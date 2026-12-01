/// One test per change kind, plus the cases that must report nothing.
library;

import 'package:saropa_lints/src/package_api/contract/contract.dart';
import 'package:saropa_lints/src/package_api/diff/api_differ.dart';
import 'package:test/test.dart';

import 'surface_builders.dart';

List<ApiChange> _diff(
  List<SurfaceDeclaration> from,
  List<SurfaceDeclaration> to,
) => const ApiDiffer().compare(surface('1.0.0', from), surface('2.0.0', to));

/// A function with [parameters].
SurfaceDeclaration _fn(List<ApiParameter> parameters, {String type = 'void'}) =>
    decl(
      'run',
      kind: DeclarationKind.function,
      type: type,
      parameters: parameters,
    );

void main() {
  test('added is not breaking; removed is', () {
    final changes = _diff([decl('Old')], [decl('New')]);
    expect(changes.map((c) => (c.id, c.kind, c.breaking)), [
      ('$mainLibrary#New', ApiChangeKind.added, false),
      ('$mainLibrary#Old', ApiChangeKind.removed, true),
    ]);
  });

  test('a file move reports nothing', () {
    expect(
      _diff(
        [decl('A', declaredIn: 'lib/src/old.dart')],
        [decl('A', declaredIn: 'lib/src/moved/new.dart')],
      ),
      isEmpty,
    );
  });

  test('gaining the main library changes the id but is not a change', () {
    const other = 'package:pkg/widgets.dart';
    expect(
      _diff(
        [
          decl('A', libraries: [other]),
        ],
        [
          decl('A', libraries: [mainLibrary, other]),
        ],
      ),
      isEmpty,
    );
  });

  test('same name in disjoint libraries is removed plus added', () {
    final changes = _diff(
      [
        decl('A', libraries: ['package:pkg/a.dart']),
      ],
      [
        decl('A', libraries: ['package:pkg/b.dart']),
      ],
    );
    expect(changes.map((c) => c.kind), [
      ApiChangeKind.removed,
      ApiChangeKind.added,
    ]);
  });

  test('deprecated carries the message', () {
    final change = _diff(
      [decl('A')],
      [decl('A', deprecation: const Deprecation(message: 'Use B'))],
    ).single;
    expect(change.kind, ApiChangeKind.deprecated);
    expect(change.deprecation!.message, 'Use B');
  });

  test('parameterAdded is breaking only when required', () {
    final changes = _diff(
      [_fn(const [])],
      [
        _fn([named('a'), named('b', required: true)]),
      ],
    );
    expect(changes.map((c) => (c.id, c.kind, c.breaking)), [
      ('$mainLibrary#run(a:)', ApiChangeKind.parameterAdded, false),
      ('$mainLibrary#run(b:)', ApiChangeKind.parameterAdded, true),
    ]);
  });

  test('parameterRemoved is breaking', () {
    final change = _diff(
      [
        _fn([named('a')]),
      ],
      [_fn(const [])],
    ).single;
    expect(change.kind, ApiChangeKind.parameterRemoved);
    expect(change.breaking, isTrue);
  });

  test('renaming a positional parameter is not a change', () {
    expect(
      _diff(
        [
          _fn([positional('a')]),
        ],
        [
          _fn([positional('b')]),
        ],
      ),
      isEmpty,
    );
  });

  test('defaultChanged records both sources', () {
    final change = _diff(
      [
        _fn([named('a', defaultValue: 'false')]),
      ],
      [
        _fn([named('a', defaultValue: 'true')]),
      ],
    ).single;
    expect(change.kind, ApiChangeKind.defaultChanged);
    expect(
      (change.before, change.after, change.breaking),
      ('false', 'true', false),
    );
  });

  test('formatting of a default is not a change; string content is', () {
    List<ApiChange> run(String a, String b) => _diff(
      [
        _fn([named('x', defaultValue: a)]),
      ],
      [
        _fn([named('x', defaultValue: b)]),
      ],
    );
    expect(run('const [1, 2]', '[\n  1,\n  2,\n]'), isEmpty);
    expect(run("'a b'", "'a  b'"), hasLength(1));
  });

  test('parameter type: narrowing is breaking, widening is not', () {
    ApiChange run(String a, String b) => _diff(
      [
        _fn([named('x', type: a)]),
      ],
      [
        _fn([named('x', type: b)]),
      ],
    ).single;
    expect(run('int?', 'int').breaking, isTrue);
    expect(run('num', 'int').breaking, isTrue);
    expect(run('int', 'num?').breaking, isFalse);
    expect(run('int', 'num').kind, ApiChangeKind.signatureChanged);
  });

  test('return type: widening is breaking, narrowing is not', () {
    ApiChange run(String a, String b) =>
        _diff([_fn(const [], type: a)], [_fn(const [], type: b)]).single;
    expect(run('String', 'String?').breaking, isTrue);
    expect(run('String?', 'String').breaking, isFalse);
    expect(run('String?', 'String').after, 'String run');
  });

  test('renaming a type parameter is not a change', () {
    SurfaceDeclaration box(String t) => decl(
      'wrap',
      kind: DeclarationKind.function,
      type: 'List<$t>',
      typeParameters: [TypeParameterInfo(name: t)],
      parameters: [positional('v', type: t)],
    );
    expect(_diff([box('T')], [box('E')]), isEmpty);
  });

  test('losing a supertype is a breaking signature change', () {
    final change = _diff(
      [
        decl('A', supertypes: ['B', 'C']),
      ],
      [
        decl('A', supertypes: ['B']),
      ],
    ).single;
    expect(change.kind, ApiChangeKind.signatureChanged);
    expect(change.breaking, isTrue);
  });
}
