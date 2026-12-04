/// Resolved-analyzer regression tests for `require_test_description_convention`:
/// short descriptions that state a behavior pass, vague ones are reported.
library;

import 'package:saropa_lints/src/rules/testing/testing_best_practices_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Number of findings for a test file with one test named [description].
Future<int> _findings(String description) async {
  final diags = await runRuleResolved(
    RequireTestDescriptionConventionRule(),
    '''
void test(String name, void Function() body) {}

void main() {
  test('$description', () {});
}
''',
    fileStem: 'description_convention_test',
  );
  return diags.length;
}

void main() {
  group('require_test_description_convention', () {
    for (final description in [
      'rewrites to ~/',
      'adds on Object',
      'unwraps .toJS',
      'removes it',
      'keeps the BOM',
    ]) {
      test('accepts the short behavior "$description"', () async {
        expect(await _findings(description), 0);
      });
    }

    for (final description in ['titles', 'works', 'address', 'basic case']) {
      test('still reports the vague "$description"', () async {
        expect(await _findings(description), 1);
      });
    }

    // An indicator word on its own names neither subject nor expectation:
    // it only counts alongside other text.
    for (final description in ['adds', 'wraps', 'keeps', 'throws', ' adds ']) {
      test('reports the bare indicator word "$description"', () async {
        expect(await _findings(description), 1);
      });
    }
  });
}
