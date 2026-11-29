// Edge cases of require_subscription_status_check's status-read detection:
// wrapped or late-assigned locals, relational decisions, DI lookups, holder
// naming, and the reads that must NOT silence the rule.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:saropa_lints/src/rules/commerce/iap_rules.dart';
import 'package:saropa_lints/src/subscription_status_utils.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Local stand-ins; Flutter and DI packages do not resolve in the harness.
const String _preamble = '''
class Info { bool isActive = false; String title = ''; }
class EntitlementService {
  bool isPro = false;
  bool? maybePro;
  int tier = 0;
  Object plan = 0;
  Info info = Info();
  List<String> entitlements = [];
  String title = '';
  Future<bool> hasAccess() async => false;
}
class IAPManager { static bool isPro = false; }
class IapService { static bool isPro = false; }
class RevenueCatService { static bool isPro = false; }
class SubscriptionBloc { Info state = Info(); }
class Widget0 { Info subscription = Info(); }
class Button { Button({Object? onTap, Object? builder}); }
final EntitlementService entitlementService = EntitlementService();
final Widget0 widget = Widget0();
final Object subscriptionProvider = 0;
dynamic context, ref, Provider;
T getIt<T>() => throw 0;
''';

/// Number of diagnostics for a `build` method with [body]. The leading string
/// supplies the premium keyword that makes the rule look at the method.
Future<int> _count(String body) async => (await runRuleResolved(
  RequireSubscriptionStatusCheckRule(),
  '$_preamble\nclass Menu {\n  Future<Object?> build() async {\n'
  "    'premium';\n$body\n  }\n}\n",
)).length;

/// Runs the detector on an unresolved parse, as the default scan does.
bool _readsUnresolved(String body) {
  final CompilationUnit unit = parseString(
    content: 'void build() {\n$body\n}\n',
  ).unit;
  final FunctionDeclaration function =
      unit.declarations.single as FunctionDeclaration;
  return readsSubscriptionStatus(function.functionExpression.body);
}

void main() {
  group('require_subscription_status_check - accepted decisions', () {
    const Map<String, String> good = <String, String>{
      'awaited local':
          'final p = await entitlementService.hasAccess();\n'
          "return p ? 'a' : '';",
      'null-coalesced local':
          'final p = entitlementService.maybePro ?? false;\n'
          "return p ? 'a' : '';",
      'null-asserted, parenthesized local':
          'final p = (entitlementService.maybePro!);\n'
          "return p ? 'a' : '';",
      'assigned later':
          'bool p;\np = entitlementService.isPro;\n'
          "return p ? 'a' : '';",
      'member of a stored status object':
          'final info = entitlementService.info;\n'
          "if (info.isActive) return 'a';\nreturn '';",
      'greater than': "return entitlementService.tier > 0 ? 'a' : '';",
      'less than': "return entitlementService.tier < 1 ? 'a' : '';",
      'at least': "return entitlementService.tier >= 1 ? 'a' : '';",
      'at most': "return entitlementService.tier <= 0 ? 'a' : '';",
      'type test': "return entitlementService.plan is int ? 'a' : '';",
      'collection of entitlements':
          'return entitlementService.entitlements.isNotEmpty '
          "? 'a' : '';",
      'context.read lookup':
          "return context.read<SubscriptionBloc>().state.isActive ? 'a' : '';",
      'Provider.of lookup':
          'return Provider.of<EntitlementService>(context).isPro '
          "? 'a' : '';",
      'service locator lookup':
          "return getIt<EntitlementService>().isPro ? 'a' : '';",
      'riverpod ref.read':
          "return ref.read(subscriptionProvider).isActive ? 'a' : '';",
      'IAPManager': "return IAPManager.isPro ? 'a' : '';",
      'IapService': "return IapService.isPro ? 'a' : '';",
      'RevenueCatService': "return RevenueCatService.isPro ? 'a' : '';",
      'test inside a builder closure':
          'return Button(builder: () {\n'
          "  if (entitlementService.isPro) return 'a';\n  return '';\n});",
    };

    good.forEach((String name, String body) {
      test(name, () async => expect(await _count(body), 0));
    });
  });

  group('require_subscription_status_check - not a status check', () {
    const Map<String, String> bad = <String, String>{
      'test only inside an event handler':
          'return Button(onTap: () {\n'
          '  if (entitlementService.isPro) {}\n});',
      'handler reached through a conditional':
          'Object? x;\nreturn Button(onTap: x == null ? () {\n'
          '  if (entitlementService.isPro) {}\n} : null);',
      'non-status member of a holder field':
          "return widget.subscription.title.isEmpty ? '' : 'a';",
      'non-status member of a service':
          "return entitlementService.title == '' ? '' : 'a';",
      'non-status member of a stored object':
          'final info = entitlementService.info;\n'
          "return info.title.isEmpty ? '' : 'a';",
      'lookup that only locates the service':
          "return getIt<EntitlementService>() != null ? 'a' : '';",
    };

    bad.forEach((String name, String body) {
      test(name, () async => expect(await _count(body), 1));
    });
  });

  group('require_subscription_status_check - unresolved parse', () {
    test('constructed service is a holder', () {
      expect(_readsUnresolved('if (EntitlementService().isPro) {}'), isTrue);
    });

    test('enum constant is not a runtime holder', () {
      expect(_readsUnresolved('if (x == Subscription.premium) {}'), isFalse);
    });

    test('prefixed enum constant is not a runtime holder', () {
      expect(_readsUnresolved('if (x == m.Subscription.premium) {}'), isFalse);
    });

    test('instance named subscription stays a holder', () {
      expect(_readsUnresolved('if (subscription.isActive) {}'), isTrue);
    });
  });
}
