// Behavior tests for the guard proofs shared by avoid_null_assertion,
// avoid_unsafe_collection_methods, avoid_unsafe_reduce and
// avoid_string_substring. Each group pins both directions: the proven-safe
// form is silent and the near-miss that can still throw is reported.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

void main() {
  /// Registers one test per snippet, expecting [count] diagnostics from the
  /// rule built by [rule].
  void cases(
    SaropaLintRule Function() rule,
    int count,
    Map<String, String> snippets,
  ) {
    for (final MapEntry<String, String> entry in snippets.entries) {
      test(entry.key, () async {
        final diags = await runRuleResolved(rule(), entry.value);
        expect(diags, hasLength(count));
      });
    }
  }

  group('avoid_null_assertion', () {
    group('proven -> silent', () {
      cases(AvoidNullAssertionRule.new, 0, <String, String>{
        'early return, use in a variable initializer':
            'void f(String? x) { if (x == null) return; final y = x!; print(y); }',
        'early return, use in a method':
            'class A { String f(String? x) { if (x == null) return ""; '
            'return x!; } }',
        'early return':
            'void f(String? x) { if (x == null) return; print(x!); }',
        'continue in loop':
            'void f(List<String?> l) { for (final x in l) { '
            'if (x == null) continue; print(x!); } }',
        '?? true exit':
            'void f(String? x) { if (x?.isEmpty ?? true) return; print(x!); }',
        '?? false positive':
            'void f(String? x) { if (x?.isNotEmpty ?? false) print(x!); }',
        'collection if with &&':
            'List<String> f(String? x) => [if (x != null && x.length > 1) x!];',
        '?.length == n ternary':
            "String f(String? x) => x?.length == 2 ? x! : '';",
        'a ?? b! under a || b':
            'void f(int? a, int? b) { '
            'if (a != null || b != null) print(a ?? b!); }',
        'else of == null ||':
            'void f(String? x, bool y) { if (x == null || y) {} else { x!; } }',
        'where filter before map':
            'class A { String? n; } '
            'Iterable<String> f(List<A> l) => '
            'l.where((e) => e.n != null).map((a) => a.n!);',
        'non-null assignment just above':
            'class A { String? _v; String f() { _v = "a"; return _v!; } }',
      });
    });

    group('not proven -> reported', () {
      cases(AvoidNullAssertionRule.new, 1, <String, String>{
        'early return on another value':
            'void f(String? x, String? y) { if (y == null) return; x!; }',
        'guard without exit':
            'void f(String? x) { if (x == null) print(1); x!; }',
        '&& exit proves nothing':
            'void f(String? x, bool y) { if (x == null && y) return; x!; }',
        'reassigned after guard':
            'void f(String? x, String? y) { if (x == null) return; x = y; x!; }',
        'reassigned later in a loop':
            'void f(String? x) { if (x == null) return; '
            'for (var i = 0; i < 2; i++) { x!; x = null; } }',
        '?? false exit proves nothing':
            'void f(String? x) { if (x?.isEmpty ?? false) return; x!; }',
        'a ?? b! under a && check of a':
            'void f(int? a, int? b) { if (a != null || b == null) print(a ?? b!); }',
        'map between where and use':
            'class A { String? n; A c() => A(); } '
            'Iterable<String> f(List<A> l) => '
            'l.where((e) => e.n != null).map((a) => a.c()).map((a) => a.n!);',
        'call after assignment':
            'class A { String? _v; void r() { _v = null; } '
            'String f() { _v = "a"; r(); return _v!; } }',
        'await after assignment':
            'class A { String? _v; Future<String> f() async { _v = "a"; '
            'await Future<void>.value(); return _v!; } }',
        'user-defined lerp':
            'double? lerpDouble(double a, double b, double t) => null; '
            'double f() => lerpDouble(1, 2, 0.5)!;',
      });
    });

    // SDK `lerp` needs a library under package:flutter, so a stand-in flutter
    // package is generated next to the fixture.
    group('flutter lerp', () {
      late Directory root;

      setUpAll(() {
        root = Directory.systemTemp.createTempSync('saropa_lerp_');
        void write(String path, String content) {
          File(p.join(root.path, path))
            ..createSync(recursive: true)
            ..writeAsStringSync(content);
        }

        write('pubspec.yaml', 'name: app\nenvironment:\n  sdk: ^3.0.0\n');
        write(
          'flutter/lib/ui.dart',
          'double? lerpDouble(num? a, num? b, double t) => null;\n',
        );
        write(
          '.dart_tool/package_config.json',
          '{"configVersion":2,"packages":['
              '{"name":"app","rootUri":"../","packageUri":"lib/",'
              '"languageVersion":"3.0"},'
              '{"name":"flutter","rootUri":"../flutter","packageUri":"lib/",'
              '"languageVersion":"3.0"}]}',
        );
      });

      tearDownAll(() => root.deleteSync(recursive: true));

      Future<int> count(String params) async {
        final diags = await runRuleResolved(
          AvoidNullAssertionRule(),
          "import 'package:flutter/ui.dart';\n"
          'double f($params) => lerpDouble(a, b, 0.5)!;\n',
          projectRoot: root,
        );
        return diags.length;
      }

      test('non-null inputs -> silent', () async {
        expect(await count('double a, double b'), 0);
      });

      test('nullable inputs -> reported', () async {
        expect(await count('double? a, double? b'), 1);
      });
    });
  });

  group('avoid_unsafe_collection_methods', () {
    group('proven -> silent', () {
      cases(AvoidUnsafeCollectionMethodsRule.new, 0, <String, String>{
        'preceding add': 'void f(List<int> l) { l.add(1); print(l.last); }',
        'preceding add on a field':
            'class A { final List<int> l = []; int f() { l.add(1); '
            'return l.last; } }',
        'compound null-or-empty ternary':
            'int? f(List<int>? s) => s == null || s.isEmpty ? null : s.first;',
        'mapped literal':
            'int f(int x) => [1, 2].map((v) => v * x).toList().first;',
      });
    });

    group('not proven -> reported', () {
      cases(AvoidUnsafeCollectionMethodsRule.new, 1, <String, String>{
        'add then clear':
            'void f(List<int> l) { l.add(1); l.clear(); print(l.last); }',
        'conditional add':
            'void f(List<int> l, bool b) { if (b) l.add(1); print(l.last); }',
        'addAll may add nothing':
            'void f(List<int> l, List<int> o) { l.addAll(o); print(l.last); }',
        'call between add and field read':
            'class A { final List<int> l = []; void r() => l.clear(); '
            'int f() { l.add(1); r(); return l.last; } }',
        'handed to other code':
            'void g(List<int> l) => l.clear(); '
            'void f(List<int> l) { l.add(1); g(l); print(l.last); }',
        'loop removes after read':
            'void f(List<int> l) { l.add(1); for (var i = 0; i < 3; i++) { '
            'print(l.last); l.removeLast(); } }',
        'single after add':
            'void f(List<int> l) { l.add(1); print(l.single); }',
        'or without emptiness':
            'int? f(List<int> s, bool b) => b || s.length > 9 ? null : s.first;',
        'isNotEmpty early return':
            'int f(List<int> s) { if (s.isNotEmpty) return 0; return s.first; }',
        'filtered literal': 'int f() => [1, 2].where((v) => v > 9).first;',
      });
    });
  });

  group('avoid_unsafe_reduce', () {
    const String max = 'int max(int a, int b) => a > b ? a : b; ';
    group('proven -> silent', () {
      cases(AvoidUnsafeReduceRule.new, 0, <String, String>{
        'mapped literal':
            '${max}int f(int x) => [1, 2, 3, 4].map((v) => v * x).reduce(max);',
      });
    });
    group('not proven -> reported', () {
      cases(AvoidUnsafeReduceRule.new, 1, <String, String>{
        'filtered literal':
            '${max}int f() => [1, 2, 3].where((n) => n > 9).reduce(max);',
        'mapped spread':
            '${max}int f(List<int> e) => [...e].map((n) => n).reduce(max);',
      });
    });
  });

  group('avoid_string_substring', () {
    group('proven -> silent', () {
      cases(AvoidSubstringRule.new, 0, <String, String>{
        'ISO 8601 prefix':
            'String f(DateTime d) => d.toIso8601String().substring(0, 10);',
        'where length filter':
            'Iterable<String> f(List<String> s) => '
            's.where((x) => x.length >= 3).map((x) => x.substring(0, 3));',
        'split, where, map':
            "List<String> f(String q) => q.split(' ')"
            '.where((String w) => w.length >= 3)'
            '.map((String w) => w.substring(0, 3)).toList();',
      });
    });
    group('not proven -> reported', () {
      cases(AvoidSubstringRule.new, 1, <String, String>{
        'past the ISO minimum':
            'String f(DateTime d) => d.toIso8601String().substring(0, 30);',
        'filter shorter than slice':
            'Iterable<String> f(List<String> s) => '
            's.where((x) => x.length >= 2).map((x) => x.substring(0, 3));',
        'filter joined by ||':
            'Iterable<String> f(List<String> s, bool b) => '
            's.where((x) => x.length >= 3 || b).map((x) => x.substring(0, 3));',
        'map between filter and slice':
            'Iterable<String> f(List<String> s) => '
            's.where((x) => x.length >= 3).map((x) => x.trim())'
            '.map((x) => x.substring(0, 3));',
        'unrelated toIso8601String':
            "class D { String toIso8601String() => ''; } "
            'String f(D d) => d.toIso8601String().substring(0, 10);',
      });
    });
  });
}
