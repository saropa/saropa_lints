// ignore_for_file: unused_local_variable, unused_element

/// Fixture for `avoid_stack_without_positioned` lint rule.

import 'package:saropa_lints_example/flutter_mocks.dart';

// BAD: two non-positioned children, so the second only overlaps the first.
Widget badTwoUnpositioned() {
  return Stack(
    children: <Widget>[
      Text('base'),
      // expect_lint: avoid_stack_without_positioned
      Text('overlay'),
    ],
  );
}

// GOOD: the only non-positioned child sizes the Stack. It is second because the
// background has to be painted first.
Widget goodSoleSizingChild() {
  return Stack(
    children: <Widget>[
      Positioned.fill(child: ColoredBox(color: Color(0xFF000000))),
      Text('sizes the stack'),
    ],
  );
}

void main() {}
