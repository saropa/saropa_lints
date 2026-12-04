// ignore_for_file: unused_local_variable, unused_element, unused_field
// ignore_for_file: depend_on_referenced_packages

/// Fixture for `prefer_connectivity_debounce` lint rule.

import 'package:saropa_lints_example/flutter_mocks.dart';

class _BadState extends State<StatefulWidget> {
  Object? _result;

  void start() {
    // BAD: every raw connectivity event rebuilds the widget
    // expect_lint: prefer_connectivity_debounce
    Connectivity().onConnectivityChanged.listen((result) {
      setState(() => _result = result);
    });
  }
}

class _GoodState extends State<StatefulWidget> {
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
