/// Tests for the package API id rule (plan 3.1) and advice item ids.
library;

import 'package:saropa_lints/src/package_api/contract/api_id.dart';
import 'package:test/test.dart';

void main() {
  group('chooseIdLibrary', () {
    test('main library wins when it exports the declaration', () {
      // Rule 1: package:<name>/<name>.dart beats shorter paths.
      expect(
        chooseIdLibrary('ui', ['package:ui/a.dart', 'package:ui/ui.dart']),
        'package:ui/ui.dart',
      );
    });

    test('fewest path segments wins without the main library', () {
      expect(
        chooseIdLibrary('ui', [
          'package:ui/x/deep.dart',
          'package:ui/top.dart',
        ]),
        'package:ui/top.dart',
      );
    });

    test('ties break alphabetically and are order independent', () {
      final a = chooseIdLibrary('ui', [
        'package:ui/b.dart',
        'package:ui/a.dart',
      ]);
      final b = chooseIdLibrary('ui', [
        'package:ui/a.dart',
        'package:ui/b.dart',
      ]);
      expect(a, 'package:ui/a.dart');
      expect(b, a);
    });

    test('no exporting library gives no id', () {
      expect(chooseIdLibrary('ui', const []), isNull);
      expect(apiIdFor('ui', const [], 'Tooltip'), isNull);
    });

    test('hidden declaration gets its own file library (plan 4.2)', () {
      // `median` hidden from the main library is exported only by its file.
      expect(
        apiIdFor('saropa_dart_utils', [
          'package:saropa_dart_utils/stats/robust_stats_utils.dart',
        ], 'median'),
        'package:saropa_dart_utils/stats/robust_stats_utils.dart#median',
      );
    });
  });

  group('ids', () {
    test('apiId and parseApiId round-trip', () {
      final id = apiId('package:ui/ui.dart', 'Tooltip.new');
      expect(id, 'package:ui/ui.dart#Tooltip.new');
      final parsed = parseApiId(id)!;
      expect(parsed.library, 'package:ui/ui.dart');
      expect(parsed.qualifiedName, 'Tooltip.new');
    });

    test('parseApiId rejects ids without a separator or name', () {
      expect(parseApiId('package:ui/ui.dart'), isNull);
      expect(parseApiId('package:ui/ui.dart#'), isNull);
      expect(parseApiId('#Name'), isNull);
    });

    test('named and positional parameter ids differ', () {
      const callable = 'package:ui/ui.dart#Tooltip.new';
      expect(
        parameterId(callable, 'showOnFocus', named: true),
        'package:ui/ui.dart#Tooltip.new(showOnFocus:)',
      );
      expect(
        parameterId(callable, 'child', named: false),
        'package:ui/ui.dart#Tooltip.new(child)',
      );
    });
  });

  group('isSameDeclaration', () {
    bool same(List<String> a, List<String> b, {String kindB = 'class'}) =>
        isSameDeclaration(
          kindA: 'class',
          qualifiedNameA: 'Tooltip',
          librariesA: a,
          kindB: kindB,
          qualifiedNameB: 'Tooltip',
          librariesB: b,
        );

    test('declaration later added to the main library is the same', () {
      // Its id changes (main library now wins) but it is not a removal.
      expect(
        same(
          ['package:ui/tooltip.dart'],
          ['package:ui/tooltip.dart', 'package:ui/ui.dart'],
        ),
        isTrue,
      );
    });

    test('disjoint libraries or different kinds are different', () {
      expect(same(['package:ui/a.dart'], ['package:ui/b.dart']), isFalse);
      expect(
        same(['package:ui/a.dart'], ['package:ui/a.dart'], kindB: 'mixin'),
        isFalse,
      );
    });
  });

  group('item ids', () {
    test('change item id carries kind and recovers the package', () {
      final id = changeItemId('deprecated', 'package:ui/ui.dart#Tooltip');
      expect(id, 'deprecated:package:ui/ui.dart#Tooltip');
      expect(packageOfItemId(id), 'ui');
    });

    test('changelog item id is stable under re-wrapping', () {
      final a = changelogItemId('ui', '1.2.0', 'Uses  the\nscrim  color');
      final b = changelogItemId('ui', '1.2.0', ' Uses the scrim color ');
      expect(a, b);
      expect(a, startsWith('changelog:ui@1.2.0:'));
      expect(packageOfItemId(a), 'ui');
    });

    test('malformed item id has no package', () {
      expect(packageOfItemId('nonsense'), isNull);
    });
  });

  group('fnv1a64Hex', () {
    test('matches published FNV-1a 64-bit vectors', () {
      // Reference values from the FNV specification test suite.
      expect(fnv1a64Hex(''), 'cbf29ce484222325');
      expect(fnv1a64Hex('a'), 'af63dc4c8601ec8c');
      expect(fnv1a64Hex('foobar'), '85944171f73967e8');
    });
  });
}
