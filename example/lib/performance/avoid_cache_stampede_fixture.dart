// ignore_for_file: unused_element, unused_field
// Fixture for avoid_cache_stampede.
// The rule reports an async method that looks up a shared Map, awaits, then
// writes the same Map, without any way for concurrent callers to share work.

/// BAD: classic lookup, await, write.
class _BadStampedeCache {
  final Map<String, String> _cache = {};

  // expect_lint: avoid_cache_stampede
  Future<String> getData(String id) async {
    if (_cache.containsKey(id)) return _cache[id]!;
    final String data = await _fetch(id);
    _cache[id] = data;
    return data;
  }

  Future<String> _fetch(String id) async => 'data_$id';
}

/// GOOD: an in-flight map lets concurrent callers join the pending fetch.
class _DedupedStampedeCache {
  final Map<String, String> _cache = {};
  final _inFlight = <String, Future<String>>{};

  Future<String> getData(String id) async {
    final String? hit = _cache[id];
    if (hit != null) return hit;
    final Future<String>? pending = _inFlight[id];
    if (pending != null) return pending;
    final Future<String> request = _fetch(id);
    _inFlight[id] = request;
    final String data = await request;
    _cache[id] = data;
    _inFlight.remove(id);
    return data;
  }

  Future<String> _fetch(String id) async => 'data_$id';
}

/// GOOD: no cache at all; the result map is rebuilt on every call.
class _FreshReportBuilder {
  Future<Map<String, dynamic>> build(String? source) async {
    final Map<String, dynamic> report = <String, dynamic>{};
    final Map<String, dynamic> raw = await _fetch();
    if (raw.containsKey('error')) return raw;
    if (source != null) report['source'] = source;
    report['rows'] = await _fetch();
    return report;
  }

  Future<Map<String, dynamic>> _fetch() async => <String, dynamic>{};
}
