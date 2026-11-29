# BUG: `require_subscription_status_check` — Flags a build that reads status from a static entitlement service

**Status: Fixed**

Created: 2026-11-28
Rule: `require_subscription_status_check`
File: `lib/src/rules/commerce/iap_rules.dart` (line ~205; `_statusCheckPatterns` ~239)
Severity: False positive
Downstream project: contacts app

---

## Attribution Evidence

```bash
grep -rn "'require_subscription_status_check'" lib/src/rules/
# lib/src/rules/commerce/iap_rules.dart:205:    'require_subscription_status_check',
```

---

## Details

File: `lib/components/user/pro/pro_screen_account_legal_section.dart:68-156`, `ProScreenHeaderMenu.build`.

The build reads `EntitlementService.isPurchasingEnabled` and `EntitlementService.status == EntitlementStatus.subscribed` and uses them to decide which menu items appear. Status IS verified. The rule (`iap_rules.dart` ~205) matches premium keywords in the body source (`subscribed`) and then looks for a fixed list of `_statusCheckPatterns` (`FutureBuilder`, `StreamBuilder`, `checkStatus`, `getEntitlements`, `customerInfo`, `purchaseStream`, `Consumer<`, `watch(`). A read of a static entitlement service is not in the list, so a build that does check status is reported.

Reproducer:

```dart
class Menu extends StatelessWidget {
  const Menu({super.key});
  @override
  Widget build(BuildContext context) { // LINT — but should NOT lint
    final bool paying = EntitlementService.status == EntitlementStatus.subscribed;
    return paying ? const Text('Manage subscription') : const SizedBox.shrink();
  }
}
```

Suggested fix: accept any identifier whose name matches `(?i)entitlement|subscriptionStatus|isSubscribed|customerInfo` being read in a comparison or condition as a status check, or accept a `ValueListenableBuilder` over an entitlement notifier.

---

## Fixture Gap

A `build` method that reads a static entitlement status into a condition — expect NO lint.

---

## Finish Report (2026-11-29)

**Root cause.** The rule accepted only a fixed list of API names (`_statusCheckPatterns`) as proof of a status check, which cannot cover app-defined entitlement or subscription services.

**Change.** `lib/src/rules/commerce/iap_rules.dart` (v4) also accepts a status read that takes part in a decision, directly or through a local, or a holder passed as `listenable:` / `valueListenable:`. Detection is in `lib/src/subscription_status_utils.dart` (decisions) and `lib/src/subscription_holder_utils.dart` (holder and status-member naming). A code review of the first version led to these additions:

- locals wrapped in `await`, `??`, `!` or parentheses, or assigned later;
- decisions on a member of a stored status object;
- `>`, `<`, `>=`, `<=` and `is`;
- DI lookups (`context.read<X>()`, `Provider.of<X>()`, `getIt<X>()`, `ref.read(provider)`) and unresolved construction;
- `IAPManager`, `IapService`, `RevenueCatService`;
- no credit for tests inside `on...:` handlers or on non-status members;
- unresolved `Subscription.premium` is treated as a constant.

The fixture case `_bad419_PremiumFeature` never fired because `PremiumContent` does not match the whole-word keyword; it now contains the keyword. Keyword behavior is unchanged.

**Tests.** `test/rules/commerce/require_subscription_status_check_resolved_test.dart` and `require_subscription_status_check_decision_test.dart`; targeted run with `test/integrity` passed (2928 tests). A resolved scan of the fixture reports exactly the five `expect_lint` lines.

**Known limits.**

- Detection is name based. A status member whose name has no word in the allow-list is not credited, and an unrelated member that has one is.
- A DI-obtained holder stored in a local with a neutral name (`final bloc = context.read<SubscriptionBloc>()`) is not traced.
- Event handlers passed as a method tear-off or local function are not identified, so a test in a local function inside `build` still counts.
- Locals are matched by name, without scope analysis.
- The decision is not checked to guard the premium content itself.
- The pre-existing textual patterns (`FutureBuilder`, `watch(`, and others) still silence the rule anywhere in the body.

**Analyze.** `dart analyze --fatal-infos`: no issues.
