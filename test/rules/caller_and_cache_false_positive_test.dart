// False-positive regressions that need same-library tracing: cached futures,
// library-fixed assert lengths, guarded caller chains and Drift queries.
// Every group pairs the reported shape with a near miss that must still lint.
library;

import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../support/resolved_rule_harness.dart';
import '../support/safe_delete.dart';

/// Number of diagnostics [rule] reports on [code].
Future<int> _count(
  SaropaLintRule rule,
  String code, {
  Directory? projectRoot,
}) async =>
    (await runRuleResolved(rule, code, projectRoot: projectRoot)).length;

/// A widget whose `build` passes `[call]` to `FutureBuilder.future`, with
/// [members] declared on the same class.
String _widget(String members, [String call = '_get()']) =>
    '''
class StatelessWidget {}

class FutureBuilder {
  const FutureBuilder({this.future});
  final Object? future;
}

class W extends StatelessWidget {
  Future<int>? _f;
  String? _key;
  final Map<String, Future<int>> _cache = {};
  Future<int> fetch() async => 1;
$members
  Object build(Object context) => FutureBuilder(future: $call);
}
''';

/// A stand-in Firebase client so the rule's target match has something to hit.
const String _firebase = '''
class FirebaseCrashlytics {
  static final FirebaseCrashlytics instance = FirebaseCrashlytics();
  Future<void> log(String message) async {}
}

Future<void> _c() async {
  await FirebaseCrashlytics.instance.log('x');
}
''';

/// `jsonDecode` declared locally; the rule matches the call by name.
const String _json = 'Object? jsonDecode(String s) => s;\n';

void main() {
  group('avoid_future_in_build cached targets', () {
    const Map<String, String> cached = <String, String>{
      'putIfAbsent on a stored map':
          'Future<int> _get() => _cache.putIfAbsent("a", () async => 1);',
      '??= on a field': 'Future<int> _get() => _f ??= fetch();',
      '??= on a map entry': 'Future<int> _get() => _cache["a"] ??= fetch();',
      'plain field accessor': 'Future<int>? _get() => _f;',
      'keyed refill under a null test': '''
  Future<int>? _get() {
    if (_f == null || _key != 'a') {
      _key = 'a';
      if (_key != null) {
        _f = fetch();
      } else {
        _f = null;
      }
    }
    return _f;
  }''',
      // Regression: a refill guarded by `_key != current` that stores the
      // new key in the same branch only reruns when the key changes.
      'refill guarded by a stored-key inequality': '''
  Future<int>? _get() {
    if (_key != 'a') {
      _key = 'a';
      _f = fetch();
    }
    return _f;
  }''',
    };
    const Map<String, String> fresh = <String, String>{
      // Near misses of the key guard: the key never changes, so the guard
      // stays true and the refill runs on every call.
      'key guard without a key update': '''
  Future<int>? _get() {
    if (_key != 'a') {
      _f = fetch();
    }
    return _f;
  }''',
      'key guard storing a different key': '''
  Future<int>? _get() {
    if (_key != 'a') {
      _key = 'b';
      _f = fetch();
    }
    return _f;
  }''',
      'key updated only in a closure': '''
  Future<int>? _get() {
    if (_key != 'a') {
      final void Function() later = () { _key = 'a'; };
      _f = fetch();
    }
    return _f;
  }''',
      'new future each call': 'Future<int> _get() => fetch();',
      'field overwritten each call':
          'Future<int>? _get() { _f = fetch(); return _f; }',
      'reset before ??=':
          'Future<int> _get() { _f = null; return _f ??= fetch(); }',
      'async wrapper': 'Future<int> _get() async => _f ??= fetch();',
      'local map':
          'Future<int> _get() => <String, Future<int>>{}'
          '.putIfAbsent("a", fetch);',
      'map cleared each call': '''
  Future<int> _get() {
    _cache.clear();
    return _cache.putIfAbsent("a", fetch);
  }''',
      'field replaced by a helper': '''
  void _reset() => _f = fetch();
  Future<int>? _get() {
    _reset();
    return _f;
  }''',
    };

    cached.forEach((String label, String member) {
      test('silent: $label', () async {
        expect(await _count(AvoidFutureInBuildRule(), _widget(member)), 0);
      });
    });
    fresh.forEach((String label, String member) {
      test('fires: $label', () async {
        expect(await _count(AvoidFutureInBuildRule(), _widget(member)), 1);
      });
    });
    test('fires: method on another object', () async {
      final String code = _widget(
        'W other() => W();\n  Future<int> _get() => _f ??= fetch();',
        'other()._get()',
      );
      expect(await _count(AvoidFutureInBuildRule(), code), 1);
    });

    test('silent: argument-keyed refill updates the key', () async {
      final String code = _widget('''
  Future<int>? _get(String id) {
    if (id != _key) {
      _key = id;
      _f = fetch();
    }
    return _f;
  }''', "_get('a')");
      expect(await _count(AvoidFutureInBuildRule(), code), 0);
    });

    /// A widget whose block-bodied `build` runs [before] and then passes
    /// `_get()` (a bare `=> _f` accessor) to `FutureBuilder.future`.
    String buildBody(String before) =>
        '''
class StatelessWidget {}
class FutureBuilder {
  const FutureBuilder({this.future});
  final Object? future;
}
class W extends StatelessWidget {
  Future<int>? _f;
  String? _key;
  Future<int> fetch() async => 1;
  Future<int>? _get() => _f;
  Object build(Object context) {
    $before
    return FutureBuilder(future: _get());
  }
}
''';

    // Regression: the bare accessor was trusted even when build itself
    // replaced the field on every call.
    test('fires: build overwrites the field before the accessor', () async {
      expect(
        await _count(AvoidFutureInBuildRule(), buildBody('_f = fetch();')),
        1,
      );
    });

    test('silent: build only refills the field on a miss', () async {
      expect(
        await _count(AvoidFutureInBuildRule(), buildBody('_f ??= fetch();')),
        0,
      );
    });

    // Regression: build's own key-change refill was treated as an overwrite.
    test('silent: build refills the field when a stored key changes', () async {
      expect(
        await _count(
          AvoidFutureInBuildRule(),
          buildBody("if (_key != 'a') { _key = 'a'; _f = fetch(); }"),
        ),
        0,
      );
    });

    test('fires: build key guard that never updates the key', () async {
      expect(
        await _count(
          AvoidFutureInBuildRule(),
          buildBody("if (_key != 'a') { _f = fetch(); }"),
        ),
        1,
      );
    });

    test('silent: build writes the field only in a callback', () async {
      expect(
        await _count(
          AvoidFutureInBuildRule(),
          buildBody('final void Function() retry = () { _f = fetch(); };'),
        ),
        0,
      );
    });
  });

  group('avoid_assert_in_production library-fixed lengths', () {
    test('silent: local built by a private list literal helper', () async {
      expect(
        await _count(AvoidAssertInProductionRule(), '''
const int _n = 2;
List<int> _build() => <int>[1, 2];
void f() {
  final List<int> actions = _build();
  assert(actions.length == _n, 'count changed');
}
'''),
        0,
      );
    });

    const Map<String, String> reported = <String, String>{
      'parameter length': 'void f(List<int> a) { assert(a.length == 4); }',
      'spread of a parameter':
          'void f(List<int> p) { final a = [...p]; assert(a.length == 4); }',
      'public helper':
          'List<int> build() => [1];\n'
          'void f() { final a = build(); assert(a.length == 1); }',
      'non-constant bound':
          'void f(int n) { final a = [1]; assert(a.length == n); }',
      'reassignable local':
          'void f(List<int> p) { var a = [1]; a = p; '
          'assert(a.length == 1); }',
      // Regression: a final literal list is still growable; these grow it
      // or hand it to code that may.
      'private final field grown by add':
          'class Q { final List<String> _q = <String>[]; '
          'void add(String s) { _q.add(s); assert(_q.length <= 10); } }',
      'local grown by addAll':
          'void f(Iterable<int> input) { final xs = <int>[]; '
          'xs.addAll(input); assert(xs.length > 0); }',
      'local handed to another function':
          'void g(List<int> l) {}\n'
          'void f() { final a = [1]; g(a); assert(a.length == 1); }',
      'length written':
          'void f() { final a = [1]; a.length = 0; '
          'assert(a.length == 1); }',
      // Regression: a method tear-off hands a resizing method to other code.
      'add torn off':
          'void reg(void Function(int) cb) {}\n'
          'void f() { final a = [1]; reg(a.add); assert(a.length == 1); }',
      'field clear torn off':
          'class Q { final List<int> _q = [1]; '
          'void Function() get reset => _q.clear; '
          'void f() { assert(_q.length == 1); } }',
    };
    reported.forEach((String label, String code) {
      test('fires: $label', () async {
        expect(await _count(AvoidAssertInProductionRule(), code), 1);
      });
    });

    const Map<String, String> fixed = <String, String>{
      'const field list':
          'class Q { static const List<int> _q = [1, 2]; '
          'void f() { assert(_q.length == 2); } }',
      'private final list that is only read':
          'class Q { final List<int> _q = [1, 2]; '
          'void f() { print(_q.first); assert(_q.length == 2); } }',
      'const literal in a final local':
          'void f() { final a = const [1]; assert(a.length == 1); }',
      // Known read-only properties stay harmless after the tear-off fix.
      'local read through known properties':
          'void f() { final a = [1]; print(a.isNotEmpty); print(a.last); '
          'assert(a.length == 1); }',
    };
    fixed.forEach((String label, String code) {
      test('silent: $label', () async {
        expect(await _count(AvoidAssertInProductionRule(), code), 0);
      });
    });
  });

  group('require_json_decode_try_catch caller chains', () {
    const Map<String, String> guarded = <String, String>{
      'sync private decoder, caller in try': '''
Object? safe(String s) { try { return _d(s); } on Object { return null; } }
Object? _d(String s) => jsonDecode(s);''',
      'two private helpers up': '''
Object? safe(String s) { try { return _a(s); } on Object { return null; } }
Object? _a(String s) => _d(s);
Object? _d(String s) => jsonDecode(s);''',
      'async decoder awaited in try': '''
Future<void> safe(String s) async { try { await _d(s); } on Object {} }
Future<Object?> _d(String s) async => jsonDecode(s);''',
    };
    const Map<String, String> reported = <String, String>{
      'public decoder': '''
Object? safe(String s) { try { return d(s); } on Object { return null; } }
Object? d(String s) => jsonDecode(s);''',
      'one unguarded caller': '''
Object? safe(String s) { try { return _d(s); } on Object { return null; } }
Object? raw(String s) => _d(s);
Object? _d(String s) => jsonDecode(s);''',
      'try without catch': '''
Object? safe(String s) { try { return _d(s); } finally {} }
Object? _d(String s) => jsonDecode(s);''',
      'async decoder not awaited': '''
void safe(String s) { try { _d(s); } on Object {} }
Future<Object?> _d(String s) async => jsonDecode(s);''',
      'tear-off escapes': '''
List<Object?> all(List<String> s) => s.map(_d).toList();
Object? _d(String s) => jsonDecode(s);''',
      'recursion with no outer try': '''
Object? _d(String s) => s.isEmpty ? _d(s) : jsonDecode(s);''',
    };
    guarded.forEach((String label, String body) {
      test('silent: $label', () async {
        expect(await _count(RequireJsonDecodeTryCatchRule(), '$_json$body'), 0);
      });
    });
    reported.forEach((String label, String body) {
      test('fires: $label', () async {
        expect(await _count(RequireJsonDecodeTryCatchRule(), '$_json$body'), 1);
      });
    });
  });

  group('require_firebase_error_handling private chains', () {
    const Map<String, String> guarded = <String, String>{
      'awaited two helpers up': '''
Future<void> a() async { try { await _b(); } on Object {} }
Future<void> _b() async { await _c(); }''',
      'returned by a sync forwarder': '''
Future<void> a() async { try { await _b(); } on Object {} }
Future<void> _b() => _c();''',
      'same helper called twice on one chain': '''
Future<void> a() async { try { await _b(); } on Object {} }
Future<void> _b() async { await _c(); await _c(); }''',
    };
    const Map<String, String> reported = <String, String>{
      'no try anywhere': '''
Future<void> a() async { await _b(); }
Future<void> _b() async { await _c(); }''',
      'middle helper drops the future': '''
Future<void> a() async { try { await _b(); } on Object {} }
Future<void> _b() async { _c(); }''',
      'void forwarder cannot be awaited': '''
void a() { try { _b(); } on Object {} }
void _b() => _c();''',
      'public middle function': '''
Future<void> a() async { try { await b(); } on Object {} }
Future<void> b() async { await _c(); }''',
    };
    guarded.forEach((String label, String body) {
      test('silent: $label', () async {
        final code = '$_firebase$body';
        expect(await _count(RequireFirebaseErrorHandlingRule(), code), 0);
      });
    });
    reported.forEach((String label, String body) {
      test('fires: $label', () async {
        final code = '$_firebase$body';
        expect(await _count(RequireFirebaseErrorHandlingRule(), code), 1);
      });
    });
  });

  group('prefer_api_pagination local database queries', () {
    late Directory project;

    // A fake `drift` package, so the receiver's type resolves to a
    // `package:drift/` Selectable without a real dependency.
    setUpAll(() {
      project = Directory.systemTemp.createTempSync('saropa_drift_');
      void write(String path, String content) {
        File('${project.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
      }

      write('pubspec.yaml', 'name: app\nenvironment:\n  sdk: ^3.0.0\n');
      write('drift/lib/drift.dart', '''
class Selectable<T> {
  Future<List<T>> get() async => <T>[];
}
class Query<T> extends Selectable<T> {
  void where(Object filter) {}
}
''');
      write(
        '.dart_tool/package_config.json',
        jsonEncode(<String, Object>{
          'configVersion': 2,
          'packages': <Object>[
            for (final (String name, String root) in <(String, String)>[
              ('app', '../'),
              ('drift', '../drift/'),
            ])
              <String, String>{
                'name': name,
                'rootUri': root,
                'packageUri': 'lib/',
                'languageVersion': '3.0',
              },
          ],
        }),
      );
    });

    tearDownAll(() => safeDeleteDir(project));

    const String header = '''
import 'package:drift/drift.dart';
class Api { Future<List<int>> get(String path) async => <int>[]; }
''';

    Future<int> countIn(String body) =>
        _count(PreferPaginationRule(), '$header$body', projectRoot: project);

    test('silent: cascaded Drift query', () async {
      expect(
        await countIn('''
class R {
  Future<List<int>> load(Query<int> q) async => (q..where(1)).get();
}
'''),
        0,
      );
    });

    test('fires: API get', () async {
      expect(
        await countIn('''
class R {
  Future<List<int>> load(Api api) async => api.get('/items');
}
'''),
        1,
      );
    });

    test('fires: API get beside a Drift query', () async {
      expect(
        await countIn('''
class R {
  Future<List<int>> load(Api api, Query<int> q) async {
    await q.get();
    return api.get('/items');
  }
}
'''),
        1,
      );
    });

    test('fires: look-alike Selectable outside package:drift', () async {
      expect(
        await _count(PreferPaginationRule(), '''
class Selectable { Future<List<int>> get() async => <int>[]; }
class R {
  Future<List<int>> load(Selectable q) async => q.get();
}
'''),
        1,
      );
    });
  });
}
