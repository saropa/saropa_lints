// Resolved-analyzer tests for require_subscription_status_check: a `build`
// that decides on an app-defined entitlement/subscription holder verifies
// status; mentioning premium content or a holder without deciding does not.
library;

import 'package:saropa_lints/src/rules/commerce/iap_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Local stand-ins; Flutter does not resolve in the harness.
const String _preamble = '''
enum EntitlementStatus { subscribed, none }
class EntitlementService {
  static EntitlementStatus status = EntitlementStatus.none;
  static bool isPurchasingEnabled = true;
  static const bool premiumEnabled = true;
  static final EntitlementService instance = EntitlementService();
  bool isPro = false;
  static bool hasAccess() => false;
  static void log(String s) {}
}
class Notifier {}
class ValueListenableBuilder {
  ValueListenableBuilder({Object? valueListenable, Object? builder});
}
final Notifier subscriptionNotifier = Notifier();
''';

/// Number of diagnostics for a `build` method with [body].
Future<int> _count(String body) async => (await runRuleResolved(
  RequireSubscriptionStatusCheckRule(),
  '$_preamble\nclass Menu {\n  Object build() {\n$body\n  }\n}\n',
)).length;

void main() {
  group('require_subscription_status_check - status reads are accepted', () {
    const Map<String, String> good = <String, String>{
      'static status compared into a local':
          'final bool paying = '
          'EntitlementService.status == EntitlementStatus.subscribed;\n'
          "return paying ? 'Manage subscription' : '';",
      'bool getter as an if condition':
          'if (EntitlementService.isPurchasingEnabled) '
          "return 'premium';\nreturn '';",
      'singleton flag stored then tested':
          'final paying = EntitlementService.instance.isPro;\n'
          "return paying ? 'premium' : '';",
      'negated method call':
          "if (!EntitlementService.hasAccess()) return '';\n"
          "return 'premium';",
      'switch on the status':
          'return switch (EntitlementService.status) {\n'
          "  EntitlementStatus.subscribed => 'premium',\n"
          "  _ => '',\n};",
      'listenable over a subscription notifier':
          'return ValueListenableBuilder(\n'
          '  valueListenable: subscriptionNotifier,\n'
          "  builder: () => 'premium',\n);",
    };

    good.forEach((String name, String body) {
      test(name, () async => expect(await _count(body), 0));
    });
  });

  group('require_subscription_status_check - still reported', () {
    const Map<String, String> bad = <String, String>{
      'premium content with no read': "return 'premium';",
      'service call that decides nothing':
          "EntitlementService.log('premium');\nreturn 'premium';",
      'status displayed but not decided on':
          r"return 'premium ${EntitlementService.status}';",
      'enum constant compared with an unrelated value':
          'Object? tab;\n'
          'final on = tab == EntitlementStatus.subscribed;\n'
          r"return '$on';",
      'const member is not a runtime read':
          "return EntitlementService.premiumEnabled ? 'premium' : '';",
      'local flag with no service behind it':
          "const isPro = true;\nreturn isPro ? 'premium' : '';",
    };

    bad.forEach((String name, String body) {
      test(name, () async => expect(await _count(body), 1));
    });
  });
}
