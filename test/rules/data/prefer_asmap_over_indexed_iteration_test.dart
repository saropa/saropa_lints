// Resolved regression tests for prefer_asmap_over_indexed_iteration false
// positives: non-List receivers and loops where the index drives the logic.
// Each case runs the real rule, because the receiver check needs types.
library;

import 'package:saropa_lints/src/rules/data/collection_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _code = 'prefer_asmap_over_indexed_iteration';

/// Runs the rule against [source] and returns the reported rule codes.
Future<Set<String>> _run(String source) =>
    reportedRuleCodes(PreferAsmapOverIndexedIterationRule(), source);

void main() {
  // Every entry is valid Dart where following the lint is impossible or wrong.
  const Map<String, String> silent = {
    'String receiver': '''
void f(String s) { for (int i = 0; i < s.length; i++) { print(s[i]); } }
''',
    'String bound indexing a List': '''
void f(String s, List<int> a) {
  for (int i = 0; i < s.length; i++) { print(a[i]); }
}
''',
    'dynamic receiver': '''
void f(dynamic d) { for (int i = 0; i < d.length; i++) { print(d[i]); } }
''',
    'body increments the index': '''
void f(List<String> c) {
  for (int i = 0; i < c.length; i++) { if (c[i] == 'x') i++; print(c[i]); }
}
''',
    'body compound-assigns the index': '''
void f(List<int> c) {
  for (int i = 0; i < c.length; i++) { print(c[i]); i += 2; }
}
''',
    'neighbor read ahead': '''
void f(List<int> s) {
  for (int i = 0; i < s.length; i++) {
    print(i + 1 < s.length ? s[i + 1] - s[i] : 0);
  }
}
''',
    'neighbor read behind': '''
void f(List<int> s) {
  for (int i = 0; i < s.length; i++) { if (i > 0) print(s[i] - s[i - 1]); }
}
''',
    'condition offsets the index': '''
void f(List<int> t) { for (int i = 0; i + 1 < t.length; i++) { print(t[i]); } }
''',
    'stride of two': '''
void f(List<int> a) { for (int i = 0; i < a.length; i += 2) { print(a[i]); } }
''',
    'written parallel state list': '''
void f(List<String> items, List<bool> used, void Function() recurse) {
  for (int i = 0; i < items.length; i++) {
    if (used[i]) continue;
    used[i] = true;
    recurse();
    used[i] = false;
  }
}
''',
    'graph components': '''
void f(List<List<int>> graph, List<bool> seen) {
  for (int s = 0; s < graph.length; s++) {
    if (seen[s]) continue;
    seen[s] = true;
    for (final int v in graph[s == 0 ? 0 : s - 1]) { seen[v] = true; }
  }
}
''',
  };

  // True positives that must survive the narrowing above.
  const Map<String, String> firing = {
    'plain walk': '''
void f(List<int> l) { for (int i = 0; i < l.length; i++) { print(l[i]); } }
''',
    'prefix increment and field receiver': '''
class C {
  final List<int> l = <int>[];
  void f() { for (int i = 0; i < this.l.length; ++i) { print(this.l[i]); } }
}
''',
    'List subtype from dart:typed_data': '''
import 'dart:typed_data';
void f(Uint8List l) { for (int i = 0; i < l.length; i += 1) { print(l[i]); } }
''',
    'type parameter bounded by List': '''
void f<T extends List<int>>(T l) {
  for (int i = 0; i < l.length; i++) { print(l[i]); }
}
''',
    'read-only parallel list': '''
void f(List<String> n, List<int> a) {
  for (int i = 0; i < n.length; i++) { print(a[i]); }
}
''',
    'unrelated writes and null assertion': '''
void f(List<int?> l, List<int> out) {
  int total = 0;
  for (int i = 0; i < l.length; i++) {
    total += l[i]!;
    total++;
    out.add(-i);
  }
  print(total);
}
''',
  };

  group('$_code stays silent', () {
    silent.forEach((String name, String source) {
      test(name, () async {
        expect(await _run(source), isNot(contains(_code)));
      });
    });
  });

  group('$_code still reports', () {
    firing.forEach((String name, String source) {
      test(name, () async {
        expect(await _run(source), contains(_code));
      });
    });
  });
}
