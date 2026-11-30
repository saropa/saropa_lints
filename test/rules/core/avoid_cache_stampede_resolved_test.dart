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

  // A write reached only past an unrelated await is not a stampede.
  group('await does not reach the write', () {
    _allows('await in an early-return branch', '''
  final Map<String, String> _c = {};
  Future<void> get(String id, bool f) async {
    if (_c.containsKey(id)) return;
    if (f) {
      await fetch(id);
      return;
    }
    _c[id] = 'x';
  }
''');
    _allows('await inside a closure, then a synchronous write', '''
  final Map<String, String> _c = {};
  void later(Future<void> Function() job) {}
  Future<void> get(String id) async {
    if (_c.containsKey(id)) return;
    later(() async {
      await fetch(id);
    });
    _c[id] = 'x';
  }
''');
  });

  group('exclusive arms and flags', () {
    _allows('await in the other if/else branch', '''
  final Map<String, String> _c = {};
  Future<void> get(String id, bool f) async {
    if (_c.containsKey(id)) return;
    if (f) {
      await fetch(id);
    } else {
      _c[id] = id;
    }
  }
''');
    _allows('await in another switch case', '''
  final Map<String, String> _c = {};
  Future<void> get(String id, int i) async {
    if (_c.containsKey(id)) return;
    switch (i) {
      case 0:
        await fetch(id);
      case 1:
        _c[id] = id;
    }
  }
''');
    _allows('await in the other ternary arm', '''
  final Map<String, String> _c = {};
  Future<void> get(String id, bool f) async {
    if (_c.containsKey(id)) return;
    f ? await fetch(id) : _c[id] = id;
  }
''');
    _allows('bool busy flag claimed before the await', '''
  final Map<String, bool> _busy = {};
  Future<void> get(String id) async {
    if (_busy[id] ?? false) return;
    _busy[id] = true;
    try {
      await fetch(id);
    } finally {
      _busy[id] = false;
    }
  }
''');
    _flags('bool cache filled only after the await', '''
  final Map<String, bool> _known = {};
  Future<void> get(String id) async {
    if (_known.containsKey(id)) return;
    _known[id] = (await fetch(id)).isEmpty;
  }
''');
  });

  group('map owner', () {
    const request = 'class Request { final headers = <String, String>{}; }';
    _allows('map on a parameter object', '''
  Future<void> sign(Request request) async {
    if (request.headers.containsKey('a')) return;
    request.headers['a'] = await fetch('a');
  }
''', top: request);
    _allows('map on a local object', '''
  Future<void> sign() async {
    final request = Request();
    if (request.headers['a'] != null) return;
    request.headers['a'] = await fetch('a');
  }
''', top: request);
    _flags('map on an object held in a field', '''
  final Request _shared = Request();
  Future<void> sign() async {
    if (_shared.headers.containsKey('a')) return;
    _shared.headers['a'] = await fetch('a');
  }
''', top: request);
    _flags('nullable map reached with !', '''
  Map<String, String>? _c;
  Future<void> get(String id) async {
    if (_c![id] != null) return;
    _c![id] = await fetch(id);
  }
''');
    _flags('cascade write', '''
  final Map<String, String> _c = {};
  Future<void> get(String id) async {
    if (_c.containsKey(id)) return;
    final data = await fetch(id);
    _c..[id] = data;
  }
''');
  });

  group('loops and handlers', () {
    _flags('loop that continues on a hit', '''
  final Map<String, String> _c = {};
  Future<void> get(List<String> ids) async {
    for (final id in ids) {
      if (_c.containsKey(id)) continue;
      _c[id] = await fetch(id);
    }
  }
''');
    _flags('fallback written in catch after return await', '''
  final Map<String, String> _c = {};
  Future<String> get(String id) async {
    if (_c.containsKey(id)) return _c[id]!;
    try {
      return await fetch(id);
    } catch (_) {
      return _c[id] = '';
    }
  }
''');
  });

  group('further stampede shapes', () {
    _flags('??= with an awaited value', '''
  final Map<String, String> _c = {};
  Future<String> get(String id) async {
    return _c[id] ??= await fetch(id);
  }
''');
    _flags('addAll after await', '''
  final Map<String, String> _c = {};
  Future<void> get(String id) async {
    if (_c.containsKey(id)) return;
    final data = await fetch(id);
    _c.addAll({id: data});
  }
''');
    _flags('update after await', '''
  final Map<String, String> _c = {};
  Future<void> get(String id) async {
    if (_c[id] != null) return;
    final data = await fetch(id);
    _c.update(id, (_) => data, ifAbsent: () => data);
  }
''');
    _flags('await for between lookup and write', '''
  final Map<String, String> _c = {};
  Future<void> get(String id, Stream<String> values) async {
    if (_c.containsKey(id)) return;
    await for (final value in values) {
      _c[id] = value;
    }
  }
''');
    _flags('cache reached through a final alias', '''
  final Map<String, String> _c = {};
  Future<void> get(String id) async {
    final c = _c;
    if (c.containsKey(id)) return;
    c[id] = await fetch(id);
  }
''');
    _flags('await in a returning try whose finally writes', '''
  final Map<String, String> _c = {};
  Future<String> get(String id) async {
    if (_c.containsKey(id)) return id;
    try {
      return await fetch(id);
    } finally {
      _c[id] = id;
    }
  }
''');
    // Declaring a pending field deduplicates nothing unless it is used.
    _flags('unused pending-map field in the class', '''
  Future<Map<String, int>>? config;
  final Map<String, String> _c = {};
  Future<void> get(String id) async {
    if (_c.containsKey(id)) return;
    _c[id] = await fetch(id);
  }
''');
  });

  group('deduplicated', () {
    _allows('pending futures joined through a map', '''
  final Map<String, String> _c = {};
  final _inFlight = <String, Future<String>>{};
  Future<String> get(String id) async {
    if (_c.containsKey(id)) return _c[id]!;
    final data = await (_inFlight[id] ??= fetch(id));
    return _c[id] = data;
  }
''');
    _allows('Completer map used by the method', '''
  final Map<String, String> _c = {};
  final Map<String, Completer<String>> _waiting = {};
  Future<String> get(String id) async {
    if (_c.containsKey(id)) return _c[id]!;
    final pending = _waiting[id];
    if (pending != null) return pending.future;
    return _c[id] = await fetch(id);
  }
''');
    _allows('single pending load assigned with ??=', '''
  final Map<String, String> _c = {};
  Future<Map<String, String>>? _loading;
  Future<void> get(String id) async {
    if (_c.containsKey(id)) return;
    _c.addAll(await (_loading ??= load()));
  }
  Future<Map<String, String>> load() async => {};
''');
    _allows('tracker used by a called helper', '''
  final Map<String, String> _c = {};
  final _inFlight = <String, Future<String>>{};
  Future<void> get(String id) async {
    if (_c.containsKey(id)) return;
    _c[id] = await joined(id);
  }
  Future<String> joined(String id) => _inFlight[id] ??= fetch(id);
''');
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
