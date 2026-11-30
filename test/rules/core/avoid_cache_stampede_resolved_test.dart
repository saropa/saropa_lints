// Behavior tests for avoid_cache_stampede against resolved source.
//
// Regression: the rule matched source text (`[`, `!= null`, any `x[y] =`), so
// an async method that only assembled a local result map was reported as an
// un-deduplicated cache.
library;

import 'dart:io';

import 'package:saropa_lints/src/rules/core/performance_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _rule = 'avoid_cache_stampede';

/// Runs the rule over a class containing [members] plus a shared `fetch`.
Future<List<HarnessDiagnostic>> _run(String members, {String top = ''}) {
  return runRuleResolved(AvoidCacheStampedeRule(), '''
import 'dart:async';
import 'dart:collection';

$top
class Service {
$members
  Future<String> fetch(String id) async => id;
}
''');
}

/// Registers a test expecting one report for [members].
void _flags(String name, String members, {String top = ''}) {
  test('flags $name', () async {
    final diags = await _run(members, top: top);
    expect(diags.map((d) => d.ruleName), [_rule]);
  });
}

/// Registers a test expecting silence for [members].
void _allows(String name, String members, {String top = ''}) {
  test('allows $name', () async {
    expect(await _run(members, top: top), isEmpty);
  });
}

void main() {
  group('stampede shapes', () {
    _flags('containsKey, await, write', '''
  final Map<String, String> _cache = {};
  Future<String> get(String id) async {
    if (_cache.containsKey(id)) return _cache[id]!;
    final data = await fetch(id);
    _cache[id] = data;
    return data;
  }
''');
    _flags('index lookup with null check on an inferred field', '''
  final _cache = <String, String>{};
  Future<String> get(String id) async {
    final hit = this._cache[id];
    if (hit != null) return hit;
    return this._cache[id] = await fetch(id);
  }
''');
    _flags('static LinkedHashMap with putIfAbsent after await', '''
  static final LinkedHashMap<String, String> _cache = LinkedHashMap();
  Future<void> get(String id) async {
    if (Service._cache.containsKey(id)) return;
    final data = await fetch(id);
    Service._cache.putIfAbsent(id, () => data);
  }
''');
    _flags('write inside a then callback', '''
  final Map<String, String> _cache = {};
  Future<void> get(String id) async {
    if (_cache.containsKey(id)) return;
    await fetch(id).then((data) {
      _cache[id] = data;
    });
  }
''');
    _flags('top-level cache', '''
  Future<void> get(String id) async {
    if (shared[id] != null) return;
    shared[id] = await fetch(id);
  }
''', top: 'final Map<String, String> shared = {};');
  });

  group('no cache', () {
    _allows('result map assembled from fetched data (reported case)', '''
  Future<Map<String, dynamic>> issues(String? column) async {
    final issues = <Map<String, dynamic>>[];
    final result = <String, dynamic>{'rows': await fetch('a')};
    if (result.containsKey('error')) return result;
    final issue = <String, dynamic>{};
    if (column != null) issue['column'] = column;
    issues.add(issue);
    return {'issues': issues};
  }
''');
    _allows('local map assigned from await', '''
  Future<Map<String, dynamic>> build(String? id) async {
    final result = <String, dynamic>{};
    if (id != null) result['a'] = await fetch(id);
    result['b'] = await fetch('b');
    return result;
  }
''');
    _allows('map parameter', '''
  Future<void> fill(Map<String, String> into, String id) async {
    if (into.containsKey(id)) return;
    into[id] = await fetch(id);
  }
''');
    _allows('field written but never looked up', '''
  final Map<String, String> _latest = {};
  Future<void> refresh(String? id) async {
    if (id != null) _latest[id] = await fetch(id);
  }
''');
    _allows('lookup and write on different fields', '''
  final Map<String, String> _names = {};
  final Map<String, String> _log = {};
  Future<void> record(String id) async {
    if (!_names.containsKey(id)) return;
    _log[id] = await fetch(id);
  }
''');
    _allows('write before any await', '''
  final Map<String, String> _cache = {};
  Future<void> mark(String id) async {
    if (_cache.containsKey(id)) return;
    _cache[id] = 'pending';
    await fetch(id);
  }
''');
    _allows('list field indexed like a cache', '''
  final List<String> _slots = [''];
  Future<void> fill(int i) async {
    if (_slots[i] != '') return;
    _slots[i] = await fetch('x');
  }
''');
  });

  group('deduplicated', () {
    const String body = '''
  final Map<String, String> _cache = {};
  Future<void> get(String id) async {
    if (_cache.containsKey(id)) return;
    _cache[id] = await fetch(id);
  }
''';
    _allows(
      'inferred Future map field',
      '  final _inFlight = <String, Future<String>>{};\n$body',
    );
    _allows(
      'Completer map field',
      '  final Map<String, Completer<String>> _waiting = {};\n$body',
    );
    _allows(
      'single pending load of the whole map',
      '  Future<Map<String, String>>? _loading;\n$body',
    );
    _allows('cache that stores the futures themselves', '''
  final Map<String, Future<String>> _cache = {};
  Future<String> get(String id) async {
    if (!_cache.containsKey(id)) _cache[id] = fetch(id);
    final data = await _cache[id]!;
    _cache[id] = Future.value(data);
    return data;
  }
''');
  });

  test('fixture reports only the marked method', () async {
    final source = File(
      'example/lib/performance/avoid_cache_stampede_fixture.dart',
    ).readAsStringSync();
    final lines = source.split('\n');
    final marked = [
      for (var i = 0; i < lines.length; i++)
        // The diagnostic belongs on the 1-based line after the marker.
        if (lines[i].contains('expect_lint: $_rule')) i + 2,
    ];

    final diags = await runRuleResolved(AvoidCacheStampedeRule(), source);

    expect(marked, hasLength(1));
    expect(diags.map((d) => d.line), marked);
  });
}
