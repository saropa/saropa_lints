// ignore_for_file: unused_element
// Test fixture for: no_equal_arguments (degenerate range bounds)
// Source: lib/src/rules/data/equality_rules.dart
//
// Self-contained so parameter names and types resolve without mocks.

// GOOD: [x, x] is a single-element or point query, not a copy-paste error.
num _rangeSum(int start, int end) => 0;
num _valueAt(int index) => _rangeSum(index, index);

List<int> _queryRange(num low, num high) => <int>[];
List<int> _queryPoint(num point) => _queryRange(point, point);

String _substringBetween(int from, int to) => '';
String _emptyBetween(int i) => _substringBetween(i, i);

// BAD: (x, y) is not a bound pair.
void _setPosition(double x, double y) {}
void _move(double x) {
  // expect_lint: no_equal_arguments
  _setPosition(x, x);
}

// BAD: from/to over strings is source and destination, not a range.
void _rename(String from, String to) {}
void _renameSame(String name) {
  // expect_lint: no_equal_arguments
  _rename(name, name);
}
