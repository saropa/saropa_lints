/// Tests for the surface extractor (plan 3.1, 4.3.1) against small
/// fixture packages written to a temp directory.
library;

import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/src/package_api/contract/schema.dart';
import 'package:saropa_lints/src/package_api/contract/surface_file.dart';
import 'package:saropa_lints/src/package_api/contract/wire_enums.dart';
import 'package:saropa_lints/src/package_api/surface/surface_extractor.dart';
import 'package:test/test.dart';

import 'fixture_package.dart';

const _gen = Generator(name: 'saropa_lints', version: '0.0.0-test');

/// Extracts the surface of a fixture package named `fx`.
Future<SurfaceFile> _extract(Map<String, String> files) async {
  final root = writeFixturePackage('fx', files);
  addTearDown(() => root.deleteSync(recursive: true));
  return const SurfaceExtractor().extract(
    SurfaceRequest(packageName: 'fx', version: '1.0.0', packageRoot: root.path),
    generator: _gen,
  );
}

/// The declaration with [id], failing the test when absent.
SurfaceDeclaration _decl(SurfaceFile f, String id) => f.declarations.firstWhere(
  (d) => d.id == id,
  orElse: () => fail('no $id in ${_ids(f)}'),
);

/// Every id in [f], for assertion messages.
List<String> _ids(SurfaceFile f) => [for (final d in f.declarations) d.id];

const _main = 'package:fx/fx.dart';

void main() {
  test('exports with show and hide; id uses the main library', () async {
    final f = await _extract({
      'lib/fx.dart':
          "export 'src/a.dart' show Shown, both;\n"
          "export 'src/b.dart' hide Hidden;",
      'lib/src/a.dart': 'class Shown {}\nclass NotShown {}\nint both = 1;',
      'lib/src/b.dart': 'class Kept {}\nclass Hidden {}',
      'lib/extra/more.dart': "export '../src/b.dart' show Hidden, Kept;",
    });
    final shown = _decl(f, '$_main#Shown');
    expect(shown.kind, DeclarationKind.classKind);
    expect(shown.declaredIn, 'lib/src/a.dart');
    expect(shown.libraries, [_main]);
    expect(_decl(f, '$_main#both').kind, DeclarationKind.variable);
    expect(_ids(f), isNot(contains('$_main#NotShown')));
    // Kept is exported by both libraries (listed sorted); the main
    // library wins the id.
    expect(_decl(f, '$_main#Kept').libraries, [
      'package:fx/extra/more.dart',
      _main,
    ]);
    // Hidden from the main library, so the other exporter supplies the id.
    expect(_decl(f, 'package:fx/extra/more.dart#Hidden').libraries, [
      'package:fx/extra/more.dart',
    ]);
  });

  test(
    'a hidden declaration keeps its own file library id (plan 4.2)',
    () async {
      final f = await _extract({
        'lib/fx.dart':
            "export 'stats/robust.dart' hide median;\n"
            'num median(List<num> v) => 0;',
        'lib/stats/robust.dart':
            'num median(List<num> v) => 1;\n'
            'num mean(List<num> v) => 1;',
      });
      expect(_decl(f, '$_main#median').declaredIn, 'lib/fx.dart');
      final hidden = _decl(f, 'package:fx/stats/robust.dart#median');
      expect(hidden.declaredIn, 'lib/stats/robust.dart');
      expect(_decl(f, '$_main#mean').libraries, [
        _main,
        'package:fx/stats/robust.dart',
      ]);
    },
  );

  test('without a main library the shortest path wins the id', () async {
    final f = await _extract({
      'lib/a/deep.dart': "export '../src/t.dart';",
      'lib/b.dart': "export 'src/t.dart';",
      'lib/src/t.dart': 'class T {}',
    });
    expect(_ids(f), contains('package:fx/b.dart#T'));
  });

  test('constructors, members, static flag and setters', () async {
    final f = await _extract({
      'lib/fx.dart': '''
class Box {
  Box(this.size, {required String label, int count = 3});
  Box.named();
  Box._private();
  final int size;
  static const int max = 9;
  int get area => 0;
  set area(int value) {}
  void _hidden() {}
  static Box make() => Box(1, label: 'x');
}
class Implicit {}
abstract class NoImplicit {}
''',
    });
    final ctor = _decl(f, '$_main#Box.new');
    expect(ctor.kind, DeclarationKind.constructor);
    expect(ctor.isStatic, isFalse);
    expect(ctor.parameters.map((p) => p.toJson()).toList(), [
      {
        'name': 'size',
        'type': 'int',
        'required': true,
        'named': false,
        'defaultValue': null,
      },
      {
        'name': 'label',
        'type': 'String',
        'required': true,
        'named': true,
        'defaultValue': null,
      },
      {
        'name': 'count',
        'type': 'int',
        'required': false,
        'named': true,
        'defaultValue': '3',
      },
    ]);
    expect(_ids(f), contains('$_main#Box.named'));
    expect(_ids(f), isNot(contains('$_main#Box._private')));
    expect(_ids(f), isNot(contains('$_main#Box._hidden')));
    expect(_decl(f, '$_main#Box.max').isStatic, isTrue);
    expect(_decl(f, '$_main#Box.area').kind, DeclarationKind.getter);
    expect(_decl(f, '$_main#Box.area=').kind, DeclarationKind.setter);
    expect(_decl(f, '$_main#Box.make').isStatic, isTrue);
    expect(_decl(f, '$_main#Implicit.new').parameters, isEmpty);
    expect(_ids(f), isNot(contains('$_main#NoImplicit.new')));
    // Top-level declarations never carry `static` (members only).
    expect(_decl(f, '$_main#Box').toJson().containsKey('static'), isFalse);
  });

  test('super parameters take their type from the superclass', () async {
    final f = await _extract({
      'lib/fx.dart': "export 'src/w.dart';",
      'lib/src/w.dart': '''
class Base { Base({String? key, required int n}); }
class Child extends Base { Child({super.key, required super.n}); }
''',
    });
    final params = _decl(f, '$_main#Child.new').parameters;
    expect(params.map((p) => '${p.name}:${p.type}'), ['key:String?', 'n:int']);
  });

  test('extensions: on type, static members, unnamed skipped', () async {
    final f = await _extract({
      'lib/fx.dart': '''
import 'src/model.dart';
export 'src/model.dart';
extension NumListExtensions<T extends num> on List<T>? {
  T get total => throw 0;
  static int zero() => 0;
}
extension ModelX on Model { void touch() {} }
extension on String { void nothing() {} }
''',
      'lib/src/model.dart': 'class Model {}',
    });
    final total = _decl(f, '$_main#NumListExtensions.total');
    expect(total.isStatic, isFalse);
    expect(total.type, 'T');
    expect(total.extensionOn!.toJson(), {
      'typeParameters': [
        {'name': 'T', 'bound': 'num'},
      ],
      'type': {
        'display': 'List<T>?',
        'element': 'dart:core#List',
        'nullable': true,
        'typeArguments': [
          {
            'display': 'T',
            'element': null,
            'nullable': false,
            'typeArguments': <Object?>[],
          },
        ],
      },
    });
    expect(_decl(f, '$_main#NumListExtensions.zero').isStatic, isTrue);
    expect(_decl(f, '$_main#NumListExtensions').extensionOn, isNotNull);
    // In-package types are named by their id library.
    expect(
      _decl(f, '$_main#ModelX.touch').extensionOn!.type.element,
      '$_main#Model',
    );
    expect(
      f.declarations.where((d) => d.qualifiedName.contains('nothing')),
      isEmpty,
    );
  });

  test('deprecations verbatim and doc summaries', () async {
    final f = await _extract({
      'lib/fx.dart': '''
/// Paints things. More detail here.
@Deprecated('Use Brush. Removed in 2.0')
class Paint {}
@deprecated
void old() {}
/// Ends without a period
enum Color { red, @Deprecated('use red') crimson }
''',
    });
    final paint = _decl(f, '$_main#Paint');
    expect(paint.deprecation!.message, 'Use Brush. Removed in 2.0');
    expect(paint.docSummary, 'Paints things.');
    expect(_decl(f, '$_main#old').deprecation!.toJson(), {'message': null});
    expect(_decl(f, '$_main#Color').docSummary, 'Ends without a period');
    final red = _decl(f, '$_main#Color.red');
    expect(red.isStatic, isTrue);
    expect(red.type, 'Color');
    expect(red.deprecation, isNull);
    expect(_decl(f, '$_main#Color.crimson').deprecation!.message, 'use red');
  });

  test('conditional, foreign and cyclic exports; parts', () async {
    final f = await _extract({
      'lib/fx.dart': '''
export 'src/stub.dart' if (dart.library.io) 'src/io.dart'
    if (dart.library.js_interop) 'src/web.dart';
export 'package:other/other.dart';
export 'src/cycle_a.dart';
part 'src/part.dart';
''',
      'lib/src/stub.dart': 'class Platform {}\nclass StubOnly {}',
      'lib/src/io.dart': 'class Platform { void io() {} }',
      'lib/src/web.dart': 'class WebOnly {}',
      'lib/src/cycle_a.dart': "export 'cycle_b.dart';\nclass A {}",
      'lib/src/cycle_b.dart': "export 'cycle_a.dart';\nclass B {}",
      'lib/src/part.dart': "part of '../fx.dart';\nclass InPart {}",
    });
    expect(_decl(f, '$_main#Platform').declaredIn, 'lib/src/io.dart');
    expect(_ids(f), contains('$_main#Platform.io'));
    expect(_ids(f), contains('$_main#StubOnly'));
    expect(_ids(f), isNot(contains('$_main#WebOnly')));
    expect(_ids(f), containsAll(['$_main#A', '$_main#B']));
    expect(_decl(f, '$_main#InPart').declaredIn, 'lib/src/part.dart');
    // The part file is not itself a library.
    expect(_ids(f).where((id) => id.startsWith('package:fx/src/')), isEmpty);
    expect(f.warnings, contains(contains('dart.library.js_interop')));
    expect(f.warnings, contains(contains('package:other/other.dart')));
  });

  test('typedefs, functions, variables and inferred types', () async {
    final f = await _extract({
      'lib/fx.dart': '''
typedef void Legacy(int x);
typedef Mapper<T> = T Function(T value);
R apply<R>(R Function() f, [int times = 1]) => f();
final inferredLiteral = 'x';
final inferredCall = DateTime.now();
const counter = Counter();
class Counter { const Counter(); }
''',
    });
    expect(_decl(f, '$_main#Legacy').type, 'void Function(int x)');
    final mapper = _decl(f, '$_main#Mapper');
    expect(mapper.type, 'T Function(T value)');
    expect(mapper.typeParameters.single.name, 'T');
    final apply = _decl(f, '$_main#apply');
    expect(apply.kind, DeclarationKind.function);
    expect(apply.type, 'R');
    expect(apply.parameters.last.defaultValue, '1');
    expect(apply.parameters.first.type, 'R Function()');
    expect(_decl(f, '$_main#inferredLiteral').type, 'String');
    expect(_decl(f, '$_main#counter').type, 'Counter');
    expect(_decl(f, '$_main#inferredCall').type, isNull);
    expect(f.warnings, contains(contains('$_main#inferredCall')));
  });

  test('extension types: constructor and representation field', () async {
    final f = await _extract({
      'lib/fx.dart':
          'extension type Meters(double value) '
          'implements double { Meters.zero() : value = 0; }',
    });
    expect(_decl(f, '$_main#Meters').kind, DeclarationKind.extensionType);
    expect(_decl(f, '$_main#Meters').supertypes, ['double']);
    expect(_decl(f, '$_main#Meters.new').parameters.single.type, 'double');
    expect(_decl(f, '$_main#Meters.value').kind, DeclarationKind.field);
    expect(_ids(f), contains('$_main#Meters.zero'));
  });

  test('output is sorted, stamped and round-trips through JSON', () async {
    final f = await _extract({
      'lib/fx.dart': 'class Z {}\nclass A {}\nmixin M on A {}',
    });
    final ids = _ids(f);
    expect(ids, [...ids]..sort());
    expect(f.generator.extractionVersion, surfaceExtractionVersion);
    expect(_decl(f, '$_main#M').supertypes, ['A']);
    final again = SurfaceFile.fromJson(jsonDecode(jsonEncode(f.toJson())));
    expect(jsonEncode(again.toJson()), jsonEncode(f.toJson()));
  });

  test('a package without lib/ throws FileSystemException', () async {
    final root = Directory.systemTemp.createTempSync('surface_nolib_');
    addTearDown(() => root.deleteSync(recursive: true));
    await expectLater(
      const SurfaceExtractor().extract(
        SurfaceRequest(packageName: 'x', version: '1', packageRoot: root.path),
        generator: _gen,
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}
