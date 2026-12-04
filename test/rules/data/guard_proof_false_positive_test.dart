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
        // A parameter cannot be nulled by code it never sees.
        'local guard survives a call':
            'void g() {} void f(String? x) { if (x == null) return; g(); '
            'print(x!); }',
        'field guard with nothing in between':
            'class C { String? _u; String f() { if (_u == null) return ""; '
            'return _u!; } }',
        // Regression: a final field cannot be reassigned, so the call-window
        // check must not void its guard, as long as no subclass can replace
        // the field with a getter (closed class, private type or name, enum).
        'final field of a final class survives a call':
            'final class C { C(this.u); final String? u; void g() {} '
            'String f() { if (u == null) return ""; g(); return u!; } }',
        'final field via this. of a sealed class survives a call':
            'sealed class C { C(this.u); final String? u; void g() {} '
            'String f() { if (this.u == null) return ""; g(); '
            'return this.u!; } }',
        'final field of a private class survives a call':
            'class _C { _C(this.u); final String? u; void g() {} '
            'String f() { if (u == null) return ""; g(); return u!; } } '
            'Object k() => _C(null);',
        'private final field survives a call':
            'class C { C(this._u); final String? _u; void g() {} '
            'String f() { if (_u == null) return ""; g(); return _u!; } }',
        'final field of an enum survives a call':
            'enum E { a(null); const E(this.u); final String? u; void g() {} '
            'String f() { if (u == null) return ""; g(); return u!; } }',
        // A const creation runs no constructor body.
        'const creation between field guard and use':
            'class K { const K(); } class C { String? _u; '
            'void f() { if (_u == null) return; const K(); print(_u!); } }',
        // Regression: `_m != null` resolved to the user `operator ==` and
        // counted as a call inside the window that starts at that check.
        'null check on a type with a same-library operator ==':
            'class M { int id = 0; @override bool operator ==(Object o) => '
            'identical(this, o); @override int get hashCode => 0; } '
            'class S { M? _m; void f() { if (_m != null) print(_m!.id); } }',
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
        // Regression: an early-exit guard on a field was trusted across code
        // that may set the field back to null.
        'call between field guard and use':
            'class C { String? _u; void out() { _u = null; } '
            'void f() { if (_u == null) return; out(); print(_u!); } }',
        'await between field guard and use':
            'class C { String? _u; Future<void> out() async { _u = null; } '
            'Future<void> f() async { if (_u == null) return; await out(); '
            'print(_u!); } }',
        'local written by a local function':
            'void f(String? x) { void clear() { x = null; } '
            'if (x == null) return; clear(); print(x!); }',
        // Regression: a non-const constructor body runs code that can null
        // the field, but only method/function invocations were counted.
        'constructor call between field guard and use':
            'class D { D(C c) { c._u = null; } } class C { String? _u; '
            'void f() { if (_u == null) return; D(this); print(_u!); } }',
        // Regression: a subclass getter can replace a final field and return
        // null on the next read, so the guard is not trusted across a call
        // when an override is possible.
        'public final field of an open class across a call':
            'class C { C(this.u); final String? u; void g() {} '
            'String f() { if (u == null) return ""; g(); return u!; } }',
        'private final field overridden by a same-file getter':
            'class C { C(this._u); final String? _u; void g() {} '
            'String f() { if (_u == null) return ""; g(); return _u!; } } '
            'class D extends C { D() : super("x"); bool _b = false; '
            'String? get _u { _b = !_b; return _b ? null : "x"; } }',
        'final class field overridden by a same-file mixin':
            'final class C { C(this.u); final String? u; void g() {} '
            'String f() { if (u == null) return ""; g(); return u!; } } '
            'mixin M on C { String? get u => null; } '
            'final class D extends C with M { D() : super("x"); }',
        // A local shadowing a final field is judged as the local.
        'local shadowing a final field':
            'class C { C(this.u); final String? u; '
            'void f(String? u) { void clear() { u = null; } '
            'if (u == null) return; clear(); print(u!); } }',
        // Regression: an assignment above a closure does not cover the
        // closure's later execution.
        'assignment above a returned closure':
            'class C { Object? _s; void Function() f() { _s = Object(); '
            'return () => print(_s!); } void d() { _s = null; } }',
        'assignment above a registered closure':
            'class C { Object? _s; void f(void Function(void Function()) reg) '
            '{ _s = Object(); reg(() => print(_s!)); } '
            'void d() { _s = null; } }',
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
        // A local that never leaves the body is immune to calls.
        'private local across a call':
            'void g() {} int f() { final xs = <int>[]; xs.add(1); g(); '
            'return xs.last; }',
        'index entry added then read':
            'int f(Map<String, List<int>> g, String k) { g[k]!.add(1); '
            'return g[k]!.last; }',
        // A local built by a factory or toList() is still private.
        'private copy across a call':
            'void g() {} int f(List<int> o) { final xs = List<int>.of(o); '
            'xs.add(1); g(); return xs.last; }',
        'private toList across a call':
            'void g() {} int f(Iterable<int> o) { final xs = o.toList(); '
            'xs.add(1); g(); return xs.last; }',
        // Reading a known property does not hand the list out.
        'length read passed to a call':
            'void g(int n) {} int f() { final xs = <int>[]; xs.add(1); '
            'g(xs.length); return xs.last; }',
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
        // Regression: writes that replace the list `g[k]` / `o.items` reads
        // (the entry, the index variable, the root object) were missed.
        'index entry replaced':
            'void f(Map<String, List<int>> g, String k) { g[k]!.add(1); '
            'g[k] = <int>[]; print(g[k]!.first); }',
        'index variable changed':
            'void f(Map<int, List<int>> m, int k) { m[k]!.add(1); k = 2; '
            'print(m[k]!.first); }',
        'root object replaced':
            'class O { List<int> items = []; } '
            'void f(O o) { o.items.add(1); o = O(); print(o.items.first); }',
        // Regression: a local that escapes can be emptied by other code.
        'aliased local cleared':
            'void f() { final a = <int>[]; final b = a; a.add(1); b.clear(); '
            'print(a.first); }',
        'local captured by a local function':
            'void f() { final xs = <int>[]; void reset() => xs.clear(); '
            'xs.add(1); reset(); print(xs.first); }',
        'parameter across a call':
            'void g() {} void f(List<int> l) { l.add(1); g(); print(l.last); }',
        // Regression: a local that aliases a field shares the field's list,
        // which a call can clear.
        'local aliasing a field':
            'class A { final List<int> _items = []; void r() => _items.clear(); '
            'int f() { final xs = _items; xs.add(1); r(); return xs.last; } }',
        'local reassigned to a field':
            'class A { final List<int> _items = []; void r() => _items.clear(); '
            'int f() { var xs = <int>[]; xs = _items; xs.add(1); r(); '
            'return xs.last; } }',
        // Regression: a method tear-off hands the list to other code.
        'method tear-off of a local':
            'void Function()? _cb; void reg(void Function() c) => _cb = c; '
            'void g() => _cb?.call(); '
            'int f() { final xs = <int>[]; reg(xs.clear); xs.add(1); g(); '
            'return xs.last; }',
        // Regression: a non-const constructor body can clear a field.
        'constructor call between add and field read':
            'class D { D(A a) { a.l.clear(); } } '
            'class A { final List<int> l = []; '
            'int f() { l.add(1); D(this); return l.last; } }',
      });
    });

    // An add made inside a private same-file helper counts only when the
    // helper always ends with that add and every call to it is in view.
    group('helper add: proven -> silent', () {
      cases(AvoidUnsafeCollectionMethodsRule.new, 0, <String, String>{
        'block helper':
            'void _fill(List<int> l) { l.add(1); } '
            'void f(List<int> l) { _fill(l); print(l.last); }',
        'expression helper':
            'void _fill(List<int> l) => l.add(1); '
            'void f(List<int> l) { _fill(l); print(l.first); }',
        'work before the add':
            'void _fill(List<int> l, int v) { final x = v * 2; l.add(x); } '
            'void f(List<int> l) { _fill(l, 3); print(l.last); }',
        'private method helper':
            'class A { final List<int> xs = []; '
            'void _fill(List<int> l) { l.add(1); return; } '
            'int f() { _fill(xs); return xs.last; } }',
      });
    });

    group('helper add: not proven -> reported', () {
      cases(AvoidUnsafeCollectionMethodsRule.new, 1, <String, String>{
        'early return before the add':
            'void _fill(List<int> l, bool b) { if (b) return; l.add(1); } '
            'void f(List<int> l) { _fill(l, true); print(l.last); }',
        'conditional add':
            'void _fill(List<int> l, bool b) { if (b) l.add(1); } '
            'void f(List<int> l) { _fill(l, true); print(l.last); }',
        'code after the add':
            'List<int> _keep = []; '
            'void _fill(List<int> l) { l.add(1); _keep.clear(); } '
            'void f() { _fill(_keep); print(_keep.last); }',
        'public helper':
            'void fill(List<int> l) { l.add(1); } '
            'void f(List<int> l) { fill(l); print(l.last); }',
        'helper torn off elsewhere':
            'void _fill(List<int> l) { l.add(1); } '
            'final Object t = _fill; '
            'void f(List<int> l) { _fill(l); print(l.last); }',
        'async helper not awaited':
            'Future<void> _fill(List<int> l) async { await null; l.add(1); } '
            'void f(List<int> l) { _fill(l); print(l.last); }',
        'list passed twice':
            'void _fill(List<int> a, List<int> b) { a.add(1); } '
            'void f(List<int> l) { _fill(l, l); print(l.last); }',
        'shadowed parameter':
            'void _fill(List<int> l) { { final l = <int>[]; l.add(1); } } '
            'void f(List<int> l) { _fill(l); print(l.last); }',
        'call between helper and read':
            'void g() {} void _fill(List<int> l) { l.add(1); } '
            'void f(List<int> l) { _fill(l); g(); print(l.last); }',
      });
    });

    // A guard written by every caller of a private same-file function covers
    // the function's read of the parameter.
    group('caller length check: proven -> silent', () {
      cases(AvoidUnsafeCollectionMethodsRule.new, 0, <String, String>{
        'early return in the caller':
            'int _pick(List<int> l) => l.first; '
            'int f(List<int> xs) { if (xs.isEmpty) return 0; '
            'return _pick(xs); }',
        'ternary in every caller':
            'int _pick(List<int> l) => l.last; '
            'int? f(List<int> xs) => xs.isEmpty ? null : _pick(xs); '
            'int g(List<int> ys) => ys.isNotEmpty ? _pick(ys) : 0;',
        'private method':
            'class A { int _pick(List<int> l) => l.first; '
            'int f(List<int> xs) => xs.length > 0 ? _pick(xs) : 0; }',
        'literal argument':
            'int _pick(List<int> l) => l.first; int f() => _pick([1, 2]);',
      });
    });

    group('caller length check: not proven -> reported', () {
      cases(AvoidUnsafeCollectionMethodsRule.new, 1, <String, String>{
        'one unguarded caller':
            'int _pick(List<int> l) => l.first; '
            'int f(List<int> xs) => xs.isEmpty ? 0 : _pick(xs); '
            'int g(List<int> ys) => _pick(ys);',
        'call between guard and call':
            'void r() {} int _pick(List<int> l) => l.first; '
            'int f(List<int> xs) { if (xs.isEmpty) return 0; r(); '
            'return _pick(xs); }',
        'emptied after the guard':
            'int _pick(List<int> l) => l.first; '
            'int f(List<int> xs) { if (xs.isEmpty) return 0; xs.length = 0; '
            'return _pick(xs); }',
        'other argument runs code':
            'int _n() => 0; int _pick(List<int> l, int n) => l.first; '
            'int f(List<int> xs) => xs.isEmpty ? 0 : _pick(xs, _n());',
        'callee calls before the read':
            'void g() {} int _pick(List<int> l) { g(); return l.first; } '
            'int f(List<int> xs) => xs.isEmpty ? 0 : _pick(xs);',
        'read inside a closure':
            'int Function() _pick(List<int> l) => () => l.first; '
            'Object f(List<int> xs) => xs.isEmpty ? 0 : _pick(xs);',
        'torn off':
            'int _pick(List<int> l) => l.first; final Object t = _pick; '
            'int f(List<int> xs) => xs.isEmpty ? 0 : _pick(xs);',
        'single is not covered':
            'int _pick(List<int> l) => l.single; '
            'int f(List<int> xs) => xs.isEmpty ? 0 : _pick(xs);',
        'omitted optional argument':
            'int _pick([List<int> l = const []]) => l.first; '
            'int f(List<int> xs) => xs.isEmpty ? 0 : _pick(xs); '
            'int g() => _pick();',
        'public function':
            'int pick(List<int> l) => l.first; '
            'int f(List<int> xs) => xs.isEmpty ? 0 : pick(xs);',
        'caller is a closure':
            'int _pick(List<int> l) => l.first; '
            'Object f(List<int> xs) => () { if (xs.isEmpty) return 0; '
            'return _pick(xs); };',
        'no callers': 'int _pick(List<int> l) => l.first;',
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
