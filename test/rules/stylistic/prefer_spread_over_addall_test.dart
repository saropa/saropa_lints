import 'package:saropa_lints/src/rules/stylistic/stylistic_null_collection_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Resolved-analyzer behavior tests for `prefer_spread_over_addall`.
///
/// The rule depends on receiver types and elements, so each case needs a fully
/// resolved unit rather than a parsed one.
void main() {
  // Number of diagnostics the rule reports for [code].
  Future<int> count(String code) async =>
      (await runRuleResolved(PreferSpreadOverAddAllRule(), code)).length;

  group('prefer_spread_over_addall still lints', () {
    test('straight-line local list, set and queue', () async {
      expect(
        await count('''
import 'dart:collection';

void f() {
  final List<int> list = <int>[1, 2];
  list.addAll(<int>[3]);
  final Set<int> set = <int>{1};
  set.addAll(<int>{2});
  final Queue<int> queue = Queue<int>();
  queue.addAll(<int>[1]);
}
'''),
        3,
      );
    });

    test('cascade onto a fresh collection', () async {
      expect(
        await count('''
void f(List<int> a) {
  final List<int> built = <int>[]..addAll(a);
  final List<int> copied = List<int>.of(a)..addAll(a);
}
'''),
        2,
      );
    });

    test('fresh local accumulated in a for-in loop', () async {
      expect(
        await count('''
List<int> f(List<List<int>> rows) {
  final List<int> out = <int>[];
  for (final List<int> r in rows) {
    out.addAll(r);
  }
  return out;
}
'''),
        1,
      );
    });

    test('local re-created inside each loop iteration', () async {
      expect(
        await count('''
void f(List<List<int>> rows) {
  for (final List<int> r in rows) {
    final List<int> row = <int>[0];
    row.addAll(r);
    print(row.length);
  }
}
'''),
        1,
      );
    });
  });

  group('prefer_spread_over_addall stays silent', () {
    test('field receivers, bare and qualified', () async {
      expect(
        await count('''
class Bag {
  final List<String> _items = <String>[];
  static final List<String> shared = <String>[];

  void merge(Iterable<String> more, Bag other) {
    _items.addAll(more);
    this._items.addAll(more);
    other._items.addAll(more);
    shared.addAll(more);
    Bag.shared.addAll(more);
  }
}
'''),
        0,
      );
    });

    test('top-level variable, parameter, alias and lookup result', () async {
      expect(
        await count('''
final List<int> global = <int>[];

void f(List<int> out, Map<String, List<int>> map) {
  global.addAll(<int>[1]);
  out.addAll(<int>[1]);
  final List<int> alias = global;
  alias.addAll(<int>[1]);
  map.putIfAbsent('a', () => <int>[]).addAll(<int>[1]);
  map['a']!.addAll(<int>[1]);
}
'''),
        0,
      );
    });

    test('work stack popped by the enclosing loop', () async {
      expect(
        await count('''
void f(int root, List<int> Function(int) children) {
  final List<int> stack = <int>[root];
  while (stack.isNotEmpty) {
    final int node = stack.removeLast();
    stack.addAll(children(node));
  }
}
'''),
        0,
      );
    });

    test('index-based work list and nested refill loop', () async {
      expect(
        await count('''
void f(List<int> Function(int) children) {
  final List<int> queue = <int>[0];
  for (int i = 0; i < queue.length; i++) {
    queue.addAll(children(queue[i]));
  }
  final List<int> stack = <int>[0];
  while (stack.isNotEmpty) {
    for (final int c in children(stack.removeLast())) {
      stack.addAll(children(c));
    }
  }
}
'''),
        0,
      );
    });
  });
}
