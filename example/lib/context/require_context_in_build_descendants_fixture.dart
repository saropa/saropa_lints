// ignore_for_file: unused_element, undefined_class, undefined_method
// ignore_for_file: undefined_identifier, uri_does_not_exist
// ignore_for_file: undefined_function, extends_non_class

/// Fixture for `require_context_in_build_descendants` lint rule.
///
/// The example package has no Flutter dependency, so
/// test/rules/core/context_closest_rules_test.dart resolves this file against
/// a stand-in `package:flutter` and checks the markers.
library;

import 'package:flutter/material.dart';

class _BadScaffold extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: TextButton(
        // LINT: require_context_in_build_descendants
        onPressed: () => Scaffold.of(context).openDrawer(),
        child: const Text('Menu'),
      ),
    );
  }
}

class _BadTheme extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(),
      // LINT: require_context_in_build_descendants
      child: Text('${Theme.of(context)}'),
    );
  }
}

class _GoodBuilder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => Scaffold.of(context).openDrawer(),
          child: const Text('Menu'),
        ),
      ),
    );
  }
}

class _GoodConfiguresFromOuter extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Theme(data: Theme.of(context), child: const Text('x'));
  }
}

class _GoodProvidedHigher extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => Scaffold.of(context).openDrawer(),
      child: const Text('Menu'),
    );
  }
}
