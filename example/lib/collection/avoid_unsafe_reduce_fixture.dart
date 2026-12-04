// ignore_for_file: unused_local_variable, unused_element

/// Fixture for `avoid_unsafe_reduce` lint rule.

// BAD: Should trigger avoid_unsafe_reduce
// expect_lint: avoid_unsafe_reduce
void _bad245() {
  final items = <int>[];
  final sum = items.reduce((a, b) => a + b); // Throws if empty
}

// GOOD: Should NOT trigger avoid_unsafe_reduce
void _good245() {
  final items = <int>[];
  final sum = items.fold(0, (a, b) => a + b); // fold has initial value
}

void main() {}

// GOOD: map keeps the four elements of the literal.
double _goodMappedLiteral(double x) => <double>[1, 2, 3, 4]
    .map((double v) => v * x)
    .reduce((double a, double b) => a > b ? a : b);

// BAD: where can drop every element.
int _badFilteredLiteral() =>
    // expect_lint: avoid_unsafe_reduce
    <int>[1, 2, 3].where((int n) => n > 9).reduce((int a, int b) => a + b);

// BAD: the spread source can be empty.
int _badMappedSpread(List<int> maybeEmpty) =>
    // expect_lint: avoid_unsafe_reduce
    <int>[...maybeEmpty].map((int n) => n).reduce((int a, int b) => a + b);
