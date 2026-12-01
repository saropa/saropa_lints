// ignore_for_file: unused_element
// Test fixture for: prefer_asmap_over_indexed_iteration
// BAD: manual index loop
// expect_lint: prefer_asmap_over_indexed_iteration
void bad() {
  final list = ['a', 'b'];
  for (var i = 0; i < list.length; i++) {
    print(list[i]);
  }
}

// GOOD: asMap().entries
void good() {
  final list = ['a', 'b'];
  for (final e in list.asMap().entries) {
    print('${e.key}: ${e.value}');
  }
}

// GOOD: pairwise scan - the inner start depends on the outer index.
void goodPairwise(List<int> l) {
  for (int i = 0; i < l.length; i++) {
    for (int j = i + 1; j < l.length; j++) {
      print(l[i] + l[j]);
    }
  }
}

// GOOD: the index also addresses a second collection.
void goodSecondCollection(List<int> a, List<int> b) {
  for (int j = 0; j < a.length; j++) {
    print(a[j] + b[j]);
  }
}

// GOOD: the iterated list grows during the loop (BFS).
void goodGrowingList(List<int> seed) {
  final group = <int>[...seed];
  for (int i = 0; i < group.length; i++) {
    group.addAll(<int>[group[i] + 1]);
  }
}

// GOOD: String has no asMap().
void goodStringReceiver(String s, List<String> out) {
  for (int i = 0; i < s.length; i++) {
    out.add(s[i]);
  }
}

// GOOD: the body advances the index to skip an element.
void goodBodySkips(List<String> chars, StringBuffer out) {
  for (int i = 0; i < chars.length; i++) {
    if (chars[i] == r'\' && i + 1 < chars.length) {
      i++;
    }
    out.write(chars[i]);
  }
}

// GOOD: neighbor lookahead keeps the index.
void goodLookahead(List<int> starts, int end, List<int> lengths) {
  for (int i = 0; i < starts.length; i++) {
    final int next = i + 1 < starts.length ? starts[i + 1] : end;
    lengths.add(next - starts[i]);
  }
}

// GOOD: adjacent pairs, bound written as `i + 1 < length`.
void goodAdjacentPairs(List<String> tokens, List<String> out) {
  for (int i = 0; i + 1 < tokens.length; i++) {
    out.add(tokens[i]);
  }
}

// GOOD: the only indexed list is parallel state that the body writes.
void goodParallelState(List<String> items, List<bool> used) {
  for (int i = 0; i < items.length; i++) {
    if (used[i]) continue;
    used[i] = true;
  }
}

// GOOD: a stride of two cannot be expressed with asMap().entries.
void goodStride(List<int> a) {
  for (int i = 0; i < a.length; i += 2) {
    print(a[i]);
  }
}

// BAD: a read-only parallel list is still an indexed-iteration candidate.
// expect_lint: prefer_asmap_over_indexed_iteration
void badReadOnlyParallel(List<String> names, List<int> ages) {
  for (int i = 0; i < names.length; i++) {
    print(ages[i]);
  }
}

// BAD: near miss - mutates a different list, one indexed target.
// expect_lint: prefer_asmap_over_indexed_iteration
void badMutatesOther(List<int> a, List<int> out) {
  for (int i = 0; i < a.length; i++) {
    out.add(a[i]);
  }
}
