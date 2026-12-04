// ignore_for_file: unused_local_variable, unused_element

/// Fixture for `avoid_shrink_wrap_expensive` lint rule.

// NOTE: avoid_shrink_wrap_expensive requires specific framework types
// and widget/package context to trigger.
// See rule documentation for bad/good examples.

void main() {}

// GOOD: two fixed children; there is nothing to virtualize.
Object goodShortLiteral() =>
    ListView(shrinkWrap: true, children: const [Text('a'), Text('b')]);

// BAD: the list can be any length.
// expect_lint: avoid_shrink_wrap_expensive
Object badVariableChildren(List<Object> items) =>
    ListView(shrinkWrap: true, children: items);
