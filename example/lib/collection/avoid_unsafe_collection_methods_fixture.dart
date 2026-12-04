// ignore_for_file: unused_local_variable, unused_element

/// Fixture for `avoid_unsafe_collection_methods` lint rule.

// BAD: Should trigger avoid_unsafe_collection_methods
// expect_lint: avoid_unsafe_collection_methods
void _bad244() {
  final items = <int>[];
  final first = items.first; // Throws StateError if empty
}

// GOOD: Should NOT trigger avoid_unsafe_collection_methods
void _good244() {
  final items = <int>[];
  final first = items.firstOrNull; // Returns null if empty — safe
}

// --- False-positive regression tests (bug fix) ---

// GOOD: .first guarded by length == 1 check
String _goodLengthGuard(List<String> parts) {
  if (parts.length == 1) {
    return parts.first; // Safe — length check guarantees non-empty
  }

  return parts.join(', ');
}

// GOOD: .first guarded by isNotEmpty check
String _goodIsNotEmptyGuard(List<String> parts) {
  if (parts.isNotEmpty) {
    return parts.first; // Safe — isNotEmpty guarantees non-empty
  }

  return '';
}

// GOOD (Pattern 1): combined `== null || isEmpty` early return.
Object? _goodCombinedNullOrEmpty(List<Object>? pages) {
  if (pages == null || pages.isEmpty) {
    return null;
  }
  return pages.first;
}

// GOOD (Pattern 2): `length <= 1` early return leaves length >= 2.
double _goodLengthLeOne(List<double> xs) {
  if (xs.length <= 1) {
    return 0;
  }
  return xs.first;
}

// GOOD (Pattern 3): `continue` guard inside a for loop.
List<String> _goodContinueGuard(Map<String, List<Object>> byName) {
  final List<String> out = <String>[];
  for (final List<Object> candidates in byName.values) {
    if (candidates.length != 1) {
      continue;
    }
    out.add(candidates.first.toString());
  }
  return out;
}

// GOOD (Pattern 5): map.keys.first inside a `while (map.length > n)` loop.
void _goodWhileTrim(Map<String, int> map, int maxEntries) {
  while (map.length > maxEntries) {
    final String oldest = map.keys.first;
    map.remove(oldest);
  }
}

// GOOD (Pattern 8): split() result accessed through a local variable.
String _goodSplitViaVariable(String prefix) {
  final List<String> parts = prefix.split(';');
  return parts.first;
}

// --- Short-circuit guard regression tests (access in right operand) ---

bool _same(String a, String b) => a == b;

// GOOD: `.first` as call argument in the right operand of `isNotEmpty &&`.
void _goodAndGuardArgument(List<String> list, String x) {
  if (list.isNotEmpty && _same(list.first, x)) {}
}

// GOOD: `.first` in the right operand of `isEmpty ||`.
void _goodOrGuardArgument(List<String> list, String x) {
  if (list.isEmpty || _same(list.first, x)) return;
}

// GOOD: `.first` as a direct operand of `isNotEmpty &&`.
void _goodAndGuardDirect(List<String> list, String x) {
  final bool ok = list.isNotEmpty && list.first == x;
}

// BAD: wrong operator (`||` with isNotEmpty does not guard).
void _badWrongOperator(List<String> list, String x) {
  // expect_lint: avoid_unsafe_collection_methods
  if (list.isNotEmpty || _same(list.first, x)) {}
}

// BAD: guard is on a different collection.
void _badOtherCollection(List<String> list, List<String> other, String x) {
  // expect_lint: avoid_unsafe_collection_methods
  if (other.isNotEmpty && _same(list.first, x)) {}
}

// --- Null-aware guard vs null-asserted access ---

// GOOD: `countries?.length == 1` guard covers `countries!.first`.
Object? _goodNullAwareLengthGuard(List<Object>? countries) =>
    countries?.length == 1 ? countries!.first : null;

// GOOD: `(xs?.isNotEmpty ?? false)` guard covers `xs!.first`.
Object? _goodNullAwareIsNotEmptyGuard(List<Object>? xs) =>
    (xs?.isNotEmpty ?? false) ? xs!.first : null;

// BAD: null-aware guard is on a different collection.
Object? _badNullAwareOtherCollection(List<Object>? xs, List<Object>? other) =>
    // expect_lint: avoid_unsafe_collection_methods
    other?.length == 1 ? xs!.first : null;

// BAD: no guard at all.
Object? _badNullAssertedNoGuard(List<Object>? xs) =>
    // expect_lint: avoid_unsafe_collection_methods
    xs!.first;

// GOOD: split() never returns an empty list.
String _goodSplitInline(String line) => line.split('\t').first;

// BAD: guard names `items`, which merely ends with the accessed name `s`.
Object _badSuffixNameGuard(List<Object> s, List<Object> items) =>
    // expect_lint: avoid_unsafe_collection_methods
    items.length == 1 ? s.first : Object();

// GOOD: marker with a reason on the line above.
Object? _goodNonEmptyMarkerAbove(List<Object>? rs) =>
    // non-empty: API returns at least one result
    rs == null ? null : rs.first;

// GOOD: marker with a reason on the same line.
Object? _goodNonEmptyMarkerSameLine(List<Object> rs) =>
    rs.first; // non-empty: API contract

// BAD: marker without a reason does not count.
Object _badNonEmptyMarkerNoReason(List<Object> rs) =>
    // non-empty:
    // expect_lint: avoid_unsafe_collection_methods
    rs.first;

void main() {}

// GOOD: the add above guarantees at least one element.
void _goodLastAfterAdd(List<int> values) {
  values.add(1);
  print(values.last);
}

// GOOD: the else branch runs only when the list is neither null nor empty.
int? _goodNullOrEmptyTernary(List<int>? values) =>
    values == null || values.isEmpty ? null : values.first;

// BAD: the add is undone before the read.
void _badLastAfterClear(List<int> values) {
  values.add(1);
  values.clear();
  // expect_lint: avoid_unsafe_collection_methods
  print(values.last);
}
