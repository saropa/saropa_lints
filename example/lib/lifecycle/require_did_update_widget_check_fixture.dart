// ignore_for_file: unused_local_variable, unused_element
// ignore_for_file: undefined_function, undefined_identifier
// ignore_for_file: undefined_class, undefined_method

/// Fixture for `require_did_update_widget_check` lint rule.
import 'package:saropa_lints_example/flutter_mocks.dart';

// NOTE: require_did_update_widget_check fires on didUpdateWidget()
// methods without property comparison (widget-only).
//
// BAD:
// void didUpdateWidget(old) { _reload(); } // always reloads
//
// GOOD:
// void didUpdateWidget(old) {
//   if (old.id != widget.id) _reload(); // only when changed
// }

class _CacheWidget extends StatefulWidget {
  final int value = 0;
}

// BAD: didUpdateWidget always does the work.
class _BadCacheState extends State<_CacheWidget> {
  int? _cached;

  // expect_lint: require_did_update_widget_check
  void didUpdateWidget(_CacheWidget old) {
    _cached = widget.value;
  }
}

// GOOD: the widget value is compared with a cached state field.
class _GoodCacheState extends State<_CacheWidget> {
  int? _cached;

  void didUpdateWidget(_CacheWidget old) {
    if (widget.value != _cached) _cached = widget.value;
  }
}

void main() {}
