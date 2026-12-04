// Pins removedRuleKeysIn, which init uses to warn about config entries that
// name removed rules (previously skipped silently).
library;

import 'package:saropa_lints/src/removed_rule_names.dart';
import 'package:test/test.dart';

void main() {
  group('removedRuleKeysIn', () {
    test('finds removed rules in diagnostics map and override forms', () {
      const String yaml = '''
plugins:
  saropa_lints:
    diagnostics:
      prefer_show_hide: true
      avoid_print: false
      prefer_closest_context:
        severity: warning
- require_will_pop_scope: false
prefer_show_hide: false
''';
      expect(removedRuleKeysIn(yaml), <String>[
        'prefer_show_hide',
        'prefer_closest_context',
        'require_will_pop_scope',
      ]);
    });

    test('ignores comments, live rules and values', () {
      const String yaml = '''
# prefer_show_hide: true
avoid_print: prefer_show_hide
use_closest_build_context: true
''';
      expect(removedRuleKeysIn(yaml), isEmpty);
    });
  });
}
