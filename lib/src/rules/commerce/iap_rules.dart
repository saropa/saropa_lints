// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// In-App Purchase lint rules for Flutter applications.
///
/// These rules help ensure proper IAP implementation including sandbox/production
/// environment handling, subscription status checking, and price localization.
library;

import 'package:analyzer/dart/ast/ast.dart';

import '../../fixes/packages/package_specific/add_subscription_check_todo_fix.dart';
import '../../mode_constants_utils.dart';
import '../../saropa_lint_rule.dart';
import '../../subscription_status_utils.dart';

// =============================================================================
// avoid_purchase_in_sandbox_production
// =============================================================================

/// Warns when sandbox/production environment handling may be incorrect.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: iap_environment, sandbox_production_mismatch
///
/// Sandbox purchases in production or vice versa fail validation. Use correct
/// environment configuration and verify receipts against the right server.
///
/// **BAD:**
/// ```dart
/// // Hardcoded sandbox URL in production code
/// final response = await http.post(
///   Uri.parse('https://sandbox.itunes.apple.com/verifyReceipt'),
///   body: receiptData,
/// );
///
/// // No environment check for purchases
/// await InAppPurchase.instance.buyNonConsumable(purchaseParam: param);
/// ```
///
/// **GOOD:**
/// ```dart
/// final verifyUrl = kReleaseMode
///     ? 'https://buy.itunes.apple.com/verifyReceipt'
///     : 'https://sandbox.itunes.apple.com/verifyReceipt';
///
/// // Or use RevenueCat/other SDK that handles this automatically
/// await Purchases.purchaseProduct(productId);
/// ```
class AvoidPurchaseInSandboxProductionRule extends SaropaLintRule {
  AvoidPurchaseInSandboxProductionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'commerce'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_purchase_in_sandbox_production',
    '[avoid_purchase_in_sandbox_production] Hardcoded IAP environment URL '
        'detected. Sandbox receipts fail in production and vice versa. {v3}',
    correctionMessage:
        'Use kReleaseMode or kDebugMode to select the correct verification URL.',
    severity: DiagnosticSeverity.ERROR,
  );

  static final List<RegExp> _envCheckPatterns = <RegExp>[
    RegExp(r'\bEnvironment\.'),
    RegExp(r'\bisProduction\b'),
    RegExp(r'\bisSandbox\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for hardcoded Apple sandbox/production URLs
      final String nodeSource = node.toSource();

      if (nodeSource.contains('sandbox.itunes.apple.com') ||
          nodeSource.contains('buy.itunes.apple.com')) {
        // Check if there's environment checking nearby
        AstNode? functionBody;
        AstNode? current = node.parent;

        while (current != null) {
          if (current is FunctionBody) {
            functionBody = current;
            break;
          }
          current = current.parent;
        }

        if (functionBody != null) {
          final String bodySource = functionBody.toSource();
          if (usesFlutterModeConstants(bodySource) ||
              _envCheckPatterns.any((re) => re.hasMatch(bodySource))) {
            return;
          }
        }

        reporter.atNode(node);
      }
    });

    // Also check for string literals with these URLs
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;
      if (value.contains('sandbox.itunes.apple.com') ||
          value.contains('buy.itunes.apple.com')) {
        // Check context for environment handling
        AstNode? functionBody;
        AstNode? current = node.parent;

        while (current != null) {
          if (current is FunctionBody) {
            functionBody = current;
            break;
          }
          if (current is ConditionalExpression) {
            // Already in a conditional, likely handled
            return;
          }
          current = current.parent;
        }

        if (functionBody != null) {
          final String bodySource = functionBody.toSource();
          if (!usesFlutterModeConstants(bodySource) &&
              !_envCheckPatterns.any((re) => re.hasMatch(bodySource))) {
            reporter.atNode(node);
          }
        }
      }
    });
  }
}

// =============================================================================
// require_subscription_status_check
// =============================================================================

/// Warns when subscription features are accessed without status verification.
///
/// Since: v4.2.0 | Updated: v17.11.0 | Rule version: v4
///
/// Alias: check_subscription, verify_subscription_status
///
/// Subscriptions can be canceled, refunded, or expired. Check status on app
/// launch, not just after purchase. Users may have canceled via App Store.
///
/// Detection uses word boundary matching to avoid false positives. For example,
/// `isProportional` will NOT trigger this rule even though it contains `isPro`
/// as a substring.
///
/// A read of state from an entitlement or subscription holder
/// (`EntitlementService.status`, `subscriptionManager.isActive`) that takes
/// part in a condition also counts as a status check.
///
/// **BAD:**
/// ```dart
/// // Only checking once after purchase
/// class PremiumFeature extends StatelessWidget {
///   Widget build(context) {
///     // Just assuming subscription is still valid
///     return PremiumContent();
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class PremiumFeature extends StatelessWidget {
///   Widget build(context) {
///     return FutureBuilder<bool>(
///       future: SubscriptionService.checkStatus(),
///       builder: (context, snapshot) {
///         if (snapshot.data == true) return PremiumContent();
///         return UpgradePrompt();
///       },
///     );
///   }
/// }
/// ```
class RequireSubscriptionStatusCheckRule extends SaropaLintRule {
  RequireSubscriptionStatusCheckRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'commerce'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'require_subscription_status_check',
    '[require_subscription_status_check] Premium/subscription content '
        'displayed without status verification. Subscription may have expired. {v4}',
    correctionMessage:
        'Check subscription status before showing premium content. Use RevenueCat '
        'or InAppPurchase.instance.purchaseStream to verify entitlements.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Keywords that suggest premium/subscription-gated content
  static const Set<String> _premiumIndicators = <String>{
    'premium',
    'pro',
    'subscription',
    'subscribed',
    'isPremium',
    'is_premium',
    'isPro',
    'is_pro',
    'hasSubscription',
    'has_subscription',
    'isSubscribed',
    'is_subscribed',
    'entitlement',
    'unlocked',
    'purchased',
  };

  static final List<RegExp> _premiumIndicatorPatterns = _premiumIndicators
      .map(
        (s) => RegExp(r'\b' + RegExp.escape(s) + r'\b', caseSensitive: false),
      )
      .toList();

  static final List<RegExp> _statusCheckPatterns = <RegExp>[
    RegExp(r'\bFutureBuilder\b'),
    RegExp(r'\bStreamBuilder\b'),
    RegExp(r'\bcheckStatus\b'),
    RegExp(r'\bcheckSubscription\b'),
    RegExp(r'\bverifyPurchase\b'),
    RegExp(r'\bgetEntitlements\b'),
    RegExp(r'\bcustomerInfo\b'),
    RegExp(r'\bpurchaseStream\b'),
    RegExp(r'\bConsumer\s*<'),
    RegExp(r'\bBlocBuilder\b'),
    RegExp(r'\bwatch\s*\('),
    RegExp(r'\bref\.watch\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      final FunctionBody body = node.body;
      final String bodySource = body.toSource();

      bool hasPremiumReference = false;
      for (final RegExp pattern in _premiumIndicatorPatterns) {
        if (pattern.hasMatch(bodySource)) {
          hasPremiumReference = true;
          break;
        }
      }

      if (!hasPremiumReference) return;

      if (_statusCheckPatterns.any((re) => re.hasMatch(bodySource))) {
        return;
      }

      // App-defined services match none of the fixed API names above, so
      // also accept an entitlement read that drives a condition.
      if (readsSubscriptionStatus(body)) return;

      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddSubscriptionCheckTodoFix(context: context),
  ];
}

// =============================================================================
// require_price_localization
// =============================================================================

/// Warns when hardcoded prices are used instead of store-provided prices.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: localize_price, store_price
///
/// Show prices from store (with currency) not hardcoded. $4.99 in US might be
/// €5.49 in EU. Use productDetails.price for correct localized formatting.
///
/// **BAD:**
/// ```dart
/// Text('Only \$4.99/month!')
/// Text('Price: \$9.99')
/// ```
///
/// **GOOD:**
/// ```dart
/// Text('Only ${productDetails.price}/month!')
/// Text('Price: ${product.priceString}')
/// ```
class RequirePriceLocalizationRule extends SaropaLintRule {
  RequirePriceLocalizationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'commerce'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_price_localization',
    '[require_price_localization] Hardcoded price detected. Prices vary by '
        'region and currency. Users may see incorrect amounts. {v3}',
    correctionMessage:
        'Use productDetails.price or priceString from the store SDK.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Pattern to match hardcoded prices like $4.99, €9.99, £19.99
  static final RegExp _pricePattern = RegExp(r'[\$€£¥₹]\s*\d+[.,]\d{2}');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;

      // Check for hardcoded price patterns
      if (_pricePattern.hasMatch(value)) {
        // Check context to see if this is in a UI context
        AstNode? current = node.parent;
        bool isInUiContext = false;

        while (current != null) {
          if (current is InstanceCreationExpression) {
            final String typeName = current.constructorName.type.name.lexeme;
            if (typeName == 'Text' ||
                typeName == 'RichText' ||
                typeName == 'TextSpan') {
              isInUiContext = true;
              break;
            }
          }
          if (current is MethodDeclaration && current.name.lexeme == 'build') {
            isInUiContext = true;
            break;
          }
          current = current.parent;
        }

        if (isInUiContext) {
          reporter.atNode(node);
        }
      }
    });

    // Also check string interpolations
    context.addStringInterpolation((StringInterpolation node) {
      final String fullString = node.toSource();

      if (_pricePattern.hasMatch(fullString)) {
        // Check if it's in a UI context
        AstNode? current = node.parent;
        while (current != null) {
          if (current is MethodDeclaration && current.name.lexeme == 'build') {
            reporter.atNode(node);
            return;
          }
          current = current.parent;
        }
      }
    });
  }
}

// =============================================================================
// GRACE PERIOD HANDLING RULES
// =============================================================================

/// Warns when IAP purchase verification ignores grace period status.
///
/// Since: v4.15.0 | Rule version: v1
///
/// Users with expired cards get a billing grace period from Apple/Google
/// before their subscription is canceled. If your app only checks for
/// `PurchaseStatus.purchased`, users in the grace period lose access
/// even though they intend to pay. Handle pending and grace period
/// statuses to avoid locking out paying customers.
///
/// **BAD:**
/// ```dart
/// if (purchaseDetails.status == PurchaseStatus.purchased) {
///   grantAccess();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// if (purchaseDetails.status == PurchaseStatus.purchased ||
///     purchaseDetails.status == PurchaseStatus.pending) {
///   grantAccess();
/// }
/// ```
class PreferGracePeriodHandlingRule extends SaropaLintRule {
  PreferGracePeriodHandlingRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'commerce'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_grace_period_handling',
    '[prefer_grace_period_handling] Purchase status check only handles PurchaseStatus.purchased without considering pending or grace period states. Apple and Google give users a billing grace period (typically 3-16 days) when their payment method fails. During this time, the subscription is still active but in a grace state. Locking out these users causes churn — they intend to pay but lose access, often uninstalling the app instead of fixing payment. {v1}',
    correctionMessage:
        'Also handle PurchaseStatus.pending (and restored) in your purchase verification logic to support billing grace periods.',
    severity: DiagnosticSeverity.INFO,
  );

  static final RegExp _purchasedPattern = RegExp(r'PurchaseStatus\.purchased');
  static final RegExp _statusPattern = RegExp(r'\bstatus\b');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final String nodeSource = node.toSource();
      if (!_purchasedPattern.hasMatch(nodeSource)) return;
      if (!_statusPattern.hasMatch(nodeSource)) return;

      // Check if the enclosing if/switch also checks for pending
      AstNode? current = node.parent;
      while (current != null) {
        if (current is IfStatement) {
          final String condition = current.expression.toSource();
          if (condition.contains('pending') ||
              condition.contains('grace') ||
              condition.contains('restored')) {
            return; // Handles grace period, OK
          }
          break;
        }
        if (current is SwitchStatement || current is SwitchExpression) {
          final String switchSource = current.toSource();
          if (switchSource.contains('pending')) {
            return; // Switch handles pending, OK
          }
          break;
        }
        current = current.parent;
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// avoid_entitlement_without_server
// =============================================================================

/// Warns when IAP purchase status is checked client-side without server
/// verification.
///
/// Since: v5.1.0 | Rule version: v1
///
/// Alias: iap_server_verify, require_receipt_validation
///
/// Client-side purchase verification (checking `PurchaseStatus.purchased`
/// directly) can be bypassed on rooted/jailbroken devices. Server-side
/// receipt validation is required for secure entitlement management.
/// RevenueCat and Qonversion handle this automatically.
///
/// **OWASP:** `M1:Improper-Platform-Usage` `M4:Insecure-Authentication`
///
/// **BAD:**
/// ```dart
/// if (purchaseDetails.status == PurchaseStatus.purchased) {
///   // Unlock premium features directly — bypassable!
///   setState(() => _isPremium = true);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// if (purchaseDetails.status == PurchaseStatus.purchased) {
///   // Verify with your server first
///   final verified = await api.verifyReceipt(
///     purchaseDetails.verificationData.serverVerificationData,
///   );
///   if (verified) {
///     setState(() => _isPremium = true);
///   }
/// }
/// ```
class AvoidEntitlementWithoutServerRule extends SaropaLintRule {
  AvoidEntitlementWithoutServerRule() : super(code: _code);

  /// Client-only IAP verification lets attackers grant entitlements without paying — server-side validation is mandatory.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'commerce'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<String>? get requiredPatterns => const <String>{
    'PurchaseStatus',
    'PurchaseDetails',
  };

  static const LintCode _code = LintCode(
    'avoid_entitlement_without_server',
    '[avoid_entitlement_without_server] Client-side IAP entitlement check '
        'without server-side receipt verification. PurchaseStatus.purchased '
        'can be spoofed on rooted or jailbroken devices, allowing users to '
        'unlock premium features without paying. Server-side receipt '
        'validation via your backend or a service like RevenueCat is '
        'required for secure in-app purchase verification (OWASP M1/M4). '
        '{v1}',
    correctionMessage:
        'Send the receipt (serverVerificationData) to your backend '
        'for verification before unlocking premium features. '
        'RevenueCat and Qonversion handle this automatically.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Suppression patterns: any of these in the enclosing scope is taken as
  // evidence the developer performs server / SDK-side verification, so the
  // client-side `==` is not the sole gate. Broadening this list only REDUCES
  // reports, which is the safe direction for an ERROR-candidate rule — every
  // added pattern can suppress a false positive but can never create one.
  // Coverage includes the major receipt-validation SDKs (RevenueCat,
  // Qonversion, Adapty, Glassfy, Superwall) plus generic backend verbs that
  // unambiguously denote server validation of a receipt/purchase/entitlement.
  static final List<RegExp> _serverPatternRegexes = <RegExp>[
    RegExp(r'\bverifyReceipt\b'),
    RegExp(r'\bserverVerificationData\b'),
    RegExp(r'\bvalidatePurchase\b'),
    RegExp(r'\bverifyPurchase\b'),
    RegExp(r'\bvalidateReceipt\b'),
    RegExp(r'\bRevenueCat\b'),
    RegExp(r'\bPurchases\.instance\b'),
    RegExp(r'\bcustomerInfo\b'),
    RegExp(r'\bQonversion\b'),
    RegExp(r'\bAdapty\b'),
    RegExp(r'\bGlassfy\b'),
    RegExp(r'\bSuperwall\b'),
    // Generic server-side entitlement/receipt verification verbs. Word-anchored
    // and require the receipt/purchase/entitlement noun so unrelated names like
    // `verifyEmail` or `validateForm` do not count as IAP server validation.
    RegExp(
      r'\b(?:verify|validate|confirm|check)[A-Za-z]*'
      r'(?:Receipt|Purchase|Entitlement|Subscription)\b',
    ),
  ];
  static final RegExp _purchaseStatusPattern = RegExp(
    r'PurchaseStatus\.(?:purchased|restored)',
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final String op = node.operator.lexeme;
      if (op != '==') return;

      final String nodeSource = node.toSource();
      if (!_purchaseStatusPattern.hasMatch(nodeSource)) return;

      final String? bodySource = _findEnclosingBodySource(node);
      if (bodySource == null) return;

      if (_serverPatternRegexes.any((re) => re.hasMatch(bodySource))) return;

      reporter.atNode(node);
    });
  }

  /// Returns the widest practical source scope to search for a server-side
  /// verification call.
  ///
  /// Prefer the enclosing CLASS over the immediate FunctionBody. A purchase
  /// handler is almost always a `purchaseStream.listen((details) { ... })`
  /// closure, whose FunctionBody is just the `if` block — the actual
  /// `verifyReceipt` / backend call lives in the surrounding method or a
  /// sibling method/field of the same widget-state or service class. Stopping
  /// at the first (closure) FunctionBody therefore mis-flagged correctly
  /// server-validated code, which is intolerable at ERROR severity. Widening
  /// to the class can only SUPPRESS reports (it strictly grows the searched
  /// text), so it removes false positives without adding any.
  String? _findEnclosingBodySource(AstNode node) {
    AstNode? current = node.parent;
    FunctionBody? firstBody;
    while (current != null) {
      // Remember the innermost function body as a fallback for top-level
      // (non-class) code where no enclosing class exists.
      if (firstBody == null && current is FunctionBody) {
        firstBody = current;
      }
      // The class subsumes the method body and every sibling helper/field, so
      // a verification call anywhere in the class counts as "server-validated".
      if (current is ClassDeclaration) {
        return current.toSource();
      }
      current = current.parent;
    }
    return firstBody?.toSource();
  }
}
