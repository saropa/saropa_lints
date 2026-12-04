// ignore_for_file: unused_element, undefined_class, undefined_method
// ignore_for_file: undefined_identifier, uri_does_not_exist
// ignore_for_file: undefined_function, extends_non_class

/// Fixture for `use_closest_build_context` lint rule.
///
/// The example package has no Flutter dependency, so
/// test/rules/core/context_closest_rules_test.dart resolves this file against
/// a stand-in `package:flutter` and checks the markers.
library;

import 'package:flutter/material.dart';

Widget _badNamedParameter(BuildContext context) {
  return Builder(
    // LINT: use_closest_build_context
    builder: (innerContext) => Text('${Theme.of(context)}'),
  );
}

Widget _badWildcard(BuildContext context) {
  return Builder(
    // LINT: use_closest_build_context
    builder: (_) => Text('${Theme.of(context)}'),
  );
}

Widget _goodClosest(BuildContext context) {
  return Builder(builder: (innerContext) => Text('${Theme.of(innerContext)}'));
}

// GOOD: a dialog route is mounted under the navigator, so the outer context
// can see providers the route's context cannot.
Future<void> _goodModalRoute(BuildContext context) {
  return showDialog(
    context: context,
    builder: (_) => Text('${Theme.of(context)}'),
  );
}

Widget _goodMounted(BuildContext context) {
  return Builder(builder: (innerContext) => Text('${context.mounted}'));
}

Widget _goodOutsideBuilder(BuildContext context) {
  return TextButton(
    onPressed: () => Theme.of(context),
    child: const Text('go'),
  );
}

Widget _goodDeliberateChoice(BuildContext context) {
  return Builder(
    builder: (dialogContext) => TextButton(
      onPressed: () {
        Navigator.of(dialogContext).pop();
        Theme.of(context);
      },
      child: const Text('close'),
    ),
  );
}
