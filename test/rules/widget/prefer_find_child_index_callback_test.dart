import 'dart:io';

import 'package:saropa_lints/src/rules/widget/widget_layout_flex_scroll_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Behavior of `prefer_find_child_index_callback`, with local stand-ins for the
/// Flutter types (resolved shape) and without them (unresolved shape).
const _stubs = '''
class ValueKey { const ValueKey(Object? v); }
class ObjectKey { const ObjectKey(Object? v); }
class UniqueKey {}
class Keys { static const row = 'r'; }
const kRow = 'r';
class Tile { const Tile({Object? key}); }
class ListView {
  ListView({Object? children});
  ListView.builder({Object? itemBuilder, Object? findChildIndexCallback});
  ListView.separated({Object? itemBuilder, Object? separatorBuilder,
      Object? findItemIndexCallback});
}
class SliverChildBuilderDelegate {
  SliverChildBuilderDelegate(Object? builder, {Object? findChildIndexCallback});
}
''';

Future<int> _count(String expression, {bool stubs = true}) async =>
    (await runRuleResolved(PreferFindChildIndexCallbackRule(), '''
${stubs ? _stubs : ''}
Object f(List<String> items) => $expression;
Object row(Object? c, int i) => Tile(key: ValueKey(i));
''')).length;

/// 1-based lines that directly follow an `expect_lint` marker.
List<int> _markedLines(String source) {
  final lines = source.split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      if (lines[i].trim().startsWith('// expect_lint:')) i + 2,
  ];
}

void main() {
  const bad = <String, String>{
    'builder':
        'ListView.builder(itemBuilder: (c, i) => Tile(key: ValueKey(items[i])))',
    'separated':
        'ListView.separated(itemBuilder: (c, i) => Tile(key: ObjectKey(items[i])), separatorBuilder: null)',
    'delegate':
        'SliverChildBuilderDelegate((c, i) { final item = items[i]; return Tile(key: ValueKey(item)); })',
    'conditional return':
        'ListView.builder(itemBuilder: (c, i) => i == 0 ? Tile() : Tile(key: ValueKey(items[i])))',
  };

  const good = <String, String>{
    'callback present':
        'ListView.builder(findChildIndexCallback: (k) => null, itemBuilder: (c, i) => Tile(key: ValueKey(items[i])))',
    'findItemIndexCallback':
        'ListView.separated(findItemIndexCallback: (k) => null, itemBuilder: (c, i) => Tile(key: ValueKey(items[i])), separatorBuilder: null)',
    'index key':
        'ListView.builder(itemBuilder: (c, i) => Tile(key: ValueKey(i)))',
    'derived index key':
        r"ListView.builder(itemBuilder: (c, i) => Tile(key: ValueKey('row_${i.toString()}')))",
    'constant key':
        "ListView.builder(itemBuilder: (c, i) => Tile(key: ValueKey('header')))",
    'static constant key':
        'ListView.builder(itemBuilder: (c, i) => Tile(key: ValueKey(Keys.row)))',
    'top-level constant key':
        'ListView.builder(itemBuilder: (c, i) => Tile(key: ValueKey(kRow)))',
    'no key': 'ListView.builder(itemBuilder: (c, i) => Tile())',
    'other key type':
        'ListView.builder(itemBuilder: (c, i) => Tile(key: UniqueKey()))',
    'tear-off with index key': 'ListView.builder(itemBuilder: row)',
    'keyed separator only':
        'ListView.separated(itemBuilder: (c, i) => Tile(), separatorBuilder: (c, i) => Tile(key: ValueKey(items[i])))',
    'non-lazy list': 'ListView(children: [Tile(key: ValueKey(items))])',
  };

  group('prefer_find_child_index_callback', () {
    bad.forEach((name, code) {
      test('fires: $name', () async => expect(await _count(code), 1));
      test(
        'fires unresolved: $name',
        () async => expect(await _count(code, stubs: false), 1),
      );
    });
    good.forEach((name, code) {
      test('silent: $name', () async => expect(await _count(code), 0));
    });
    // Without declarations the naming convention alone marks constants.
    for (final name in ['static constant key', 'top-level constant key']) {
      test('silent unresolved: $name', () async {
        expect(await _count(good[name]!, stubs: false), 0);
      });
    }
    // `.separated` needs the item-index callback, so the advice must say so.
    test('advises findItemIndexCallback for separated lists', () {
      expect(
        PreferFindChildIndexCallbackRule().code.correctionMessage,
        contains('findItemIndexCallback on ListView.separated'),
      );
    });
  });

  test('fixture reports exactly the marked lines', () async {
    final source = File(
      'example/lib/widget_layout/prefer_find_child_index_callback_fixture.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final diagnostics = await runRuleResolved(
      PreferFindChildIndexCallbackRule(),
      source,
    );
    expect(
      diagnostics.map((d) => d.line).toList()..sort(),
      _markedLines(source),
    );
  });
}
