// ignore_for_file: unused_local_variable, unused_element
// ignore_for_file: prefer_const_constructors

/// Fixture for `avoid_expanded_outside_flex` lint rule.
library;

import 'package:saropa_lints_example/flutter_mocks.dart';

// A project widget that forwards its children into a real Column.
class _ForwardingColumn extends StatelessWidget {
  const _ForwardingColumn({required this.children});
  const _ForwardingColumn.centerMin({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: children);
}

// BAD: Stack is a known non-flex parent.
class _BadExpandedInStack extends StatelessWidget {
  const _BadExpandedInStack();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        // expect_lint: avoid_expanded_outside_flex
        Expanded(child: Container()),
      ],
    );
  }
}

// GOOD: the custom wrapper builds a Column from these children.
class _GoodFlexibleInCustomColumn extends StatelessWidget {
  const _GoodFlexibleInCustomColumn();

  @override
  Widget build(BuildContext context) {
    return _ForwardingColumn(children: <Widget>[Flexible(child: Container())]);
  }
}

// GOOD: the same through a named constructor.
class _GoodExpandedInNamedCustomColumn extends StatelessWidget {
  const _GoodExpandedInNamedCustomColumn();

  @override
  Widget build(BuildContext context) {
    return _ForwardingColumn.centerMin(
      children: <Widget>[
        Expanded(child: Container()),
        Spacer(),
      ],
    );
  }
}

void main() {}
