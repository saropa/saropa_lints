// ignore_for_file: unused_local_variable, unused_element
// ignore_for_file: depend_on_referenced_packages, prefer_const_constructors

/// Fixture for `prefer_find_child_index_callback` lint rule.

import 'package:saropa_lints_example/flutter_mocks.dart';

// BAD: items are keyed by data but cannot be found after a reorder
Widget bad(List<String> items) => // keep the list call on its own line
    // expect_lint: prefer_find_child_index_callback
    ListView.builder(
      itemBuilder: (context, i) => SizedBox(key: ValueKey(items[i])),
    );

// BAD: the delegate form has the same problem
Object badDelegate(List<String> items) => // keep the call on its own line
    // expect_lint: prefer_find_child_index_callback
    SliverChildBuilderDelegate(
      (context, i) => SizedBox(key: ValueKey(items[i])),
    );

// GOOD: lookup callback supplied
Widget good(List<String> items) => ListView.builder(
  findChildIndexCallback: (key) => null,
  itemBuilder: (context, i) => SizedBox(key: ValueKey(items[i])),
);

// GOOD: key identifies a position, not an item
Widget indexKey() => ListView.builder(
  itemBuilder: (context, i) => SizedBox(key: ValueKey('row_$i')),
);

// GOOD: unkeyed items
Widget unkeyed() => ListView.builder(itemBuilder: (context, i) => Text('$i'));

void main() {}
