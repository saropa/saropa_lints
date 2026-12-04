// ignore_for_file: unused_local_variable, unused_element

/// Fixture for `avoid_future_in_build` lint rule.

// NOTE: avoid_future_in_build fires on Future creation passed to
// FutureBuilder(future: fetchData()) inside a widget build() method.
// Requires widget class with properly typed FutureBuilder usage.
//
// BAD:
// Widget build(BuildContext context) {
//   return FutureBuilder(future: fetchData(), ...); // re-creates Future
// }
//
// GOOD:
// late final _future = fetchData(); // in initState
// Widget build(BuildContext context) {
//   return FutureBuilder(future: _future, ...); // stored Future
// }

void main() {}

class FutureBuilder {
  const FutureBuilder({this.future});
  final Future<int>? future;
}

class _CachedFutureWidget extends StatelessWidget {
  static final Map<String, Future<int>> _cache = {};
  Future<int>? _future;
  String? _key;

  Future<int> _load(String k) => _cache.putIfAbsent(k, () async => 1);

  Future<int>? _keyed(String k) {
    if (_future == null || k != _key) {
      _key = k;
      _future = Future<int>.delayed(Duration.zero, () => 1);
    }
    return _future;
  }

  Future<int>? _fresh() {
    _future = Future<int>.delayed(Duration.zero, () => 1);
    return _future;
  }

  Object build(Object context) => [
    // GOOD: both targets hand back a cached Future.
    FutureBuilder(future: _load('a')),
    FutureBuilder(future: _keyed('a')),
    // BAD: the field is overwritten on every call.
    // expect_lint: avoid_future_in_build
    FutureBuilder(future: _fresh()),
  ];
}
