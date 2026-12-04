// ignore_for_file: unused_local_variable, unused_element, unused_field
// ignore_for_file: depend_on_referenced_packages, uri_does_not_exist
// ignore_for_file: undefined_identifier, undefined_function

/// Fixture for `prefer_connectivity_debounce` lint rule.
///
/// The rule matches `Connectivity` by declaring package, which the example
/// package does not depend on, so
/// test/rules/network/prefer_connectivity_debounce_test.dart resolves this
/// file against a stand-in `package:connectivity_plus`.
library;

import 'package:connectivity_plus/connectivity_plus.dart';

class _State {
  void setState(void Function() fn) {}
}

class _BadState extends _State {
  Object? _result;

  void start() {
    // BAD: every raw connectivity event rebuilds the widget
    // expect_lint: prefer_connectivity_debounce
    Connectivity().onConnectivityChanged.listen((result) {
      setState(() => _result = result);
    });
  }
}

class _GoodState extends _State {
  Object? _result;

  void start() {
    // GOOD: repeats are filtered by the stream
    Connectivity().onConnectivityChanged.distinct().listen((result) {
      setState(() => _result = result);
    });

    // GOOD: repeats are filtered by hand
    Connectivity().onConnectivityChanged.listen((result) {
      if (result == _result) return;
      setState(() => _result = result);
    });

    // GOOD: no UI update
    Connectivity().onConnectivityChanged.listen((result) {
      print(result);
    });
  }
}

void main() {}
