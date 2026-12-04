// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// BuildContext safety rules for Flutter applications.
///
/// These rules detect common misuses of BuildContext that can lead to
/// runtime crashes, memory leaks, or unpredictable behavior.
///
/// See also: `async_context_utils.dart` for shared mounted-check utilities.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../async_context_utils.dart';
import '../../fixes/context/use_closest_build_context_fix.dart';
import '../../flutter_widget_utils.dart';
import '../../saropa_lint_rule.dart';

/// Warns when BuildContext is stored in a field.
///
/// Since: v2.3.10 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: store_context, context_field, cache_context
///
/// BuildContext is tied to the widget tree lifecycle. Storing it in a field
/// can lead to using an invalid context after the widget is disposed,
/// causing crashes or incorrect behavior.
///
/// **BAD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   late BuildContext _savedContext; // DANGEROUS!
///
///   @override
///   void initState() {
///     super.initState();
///     _savedContext = context; // Storing context
///   }
///
///   void doSomething() {
///     Navigator.of(_savedContext).push(...); // May crash!
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   void doSomething() {
///     if (!mounted) return;
///     Navigator.of(context).push(...); // Use context directly
///   }
/// }
/// ```
class AvoidStoringContextRule extends SaropaLintRule {
  AvoidStoringContextRule() : super(code: _code);

  /// Storing context can cause crashes when widget is disposed.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_storing_context',
    '[avoid_storing_context] Storing a BuildContext in a field or variable for later use is dangerous because the context may become invalid after the widget is disposed or rebuilt. Using a stale context can cause exceptions, show dialogs on the wrong screen, or trigger subtle bugs. This is a common source of crashes and hard-to-diagnose UI issues in Flutter apps. {v4}',
    correctionMessage:
        'Always use BuildContext directly where needed, and avoid storing it in fields or long-lived variables. If you must use context asynchronously, check if the widget is still mounted before using it. Audit your codebase for stored BuildContext references and refactor to use context safely.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Detect field declarations with BuildContext type
    context.addFieldDeclaration((node) {
      // Function types with BuildContext parameters are fine - they declare
      // callback signatures, not store actual context instances.
      // e.g., `Widget Function({required BuildContext context})` is safe.
      // Check the AST node type directly rather than relying on toSource()
      // string matching, which can fail for named-parameter function types.
      if (node.fields.type is GenericFunctionType) return;

      final AstNode? owner = node.parent?.parent;
      final ClassDeclaration? cls = owner is ClassDeclaration ? owner : null;
      // Render-time delegates are recreated with their owning widget.
      final String? base = cls?.extendsClause?.superclass.name.lexeme;
      if (base != null && _renderDelegateBases.contains(base)) return;

      for (final variable in node.fields.variables) {
        final type = node.fields.type?.toSource() ?? '';
        if (_isContextType(type)) {
          if (cls != null &&
              node.fields.isFinal &&
              _allUsesMountedGuarded(cls, variable.name.lexeme)) {
            continue;
          }
          reporter.atNode(variable);
        }
      }
    });

    // Detect assignments to fields with context
    context.addAssignmentExpression((node) {
      // Check if the right side is 'context'
      final rightSource = node.rightHandSide.toSource();
      if (rightSource != 'context') return;

      // Check if left side is a field (prefixed with this. or just a field)
      final left = node.leftHandSide;
      if (left is PrefixedIdentifier && left.prefix.name == 'this') {
        // this._context = context
        reporter.atNode(node);
      } else if (left is SimpleIdentifier) {
        // Check if it's assigning to a field (starts with _ or is a known field)
        final name = left.name;
        if (name.startsWith('_') || name.contains('context')) {
          // This is likely a field assignment
          // We need to verify it's inside a class method
          if (_isInsideClassMethod(node)) {
            reporter.atNode(node);
          }
        }
      }
    });
  }

  static const Set<String> _renderDelegateBases = <String>{
    'FlowDelegate',
    'CustomPainter',
    'CustomClipper',
    'SingleChildLayoutDelegate',
    'MultiChildLayoutDelegate',
  };

  /// True when the field is read at least once and every read other than a
  /// `.mounted` check sits in a function body that tests `<field>.mounted`
  /// earlier.
  bool _allUsesMountedGuarded(ClassDeclaration cls, String name) {
    final _FieldUseCollector c = _FieldUseCollector(name);
    cls.accept(c);
    if (c.uses.isEmpty) return false;
    for (final SimpleIdentifier use in c.uses) {
      if (_isMountedAccess(use)) continue;
      final FunctionBody? body = use.thisOrAncestorOfType<FunctionBody>();
      if (body == null) return false;
      final bool guarded = c.uses.any(
        (SimpleIdentifier m) =>
            _isMountedAccess(m) &&
            m.offset < use.offset &&
            m.thisOrAncestorOfType<FunctionBody>() == body,
      );
      if (!guarded) return false;
    }
    return true;
  }

  bool _isMountedAccess(SimpleIdentifier id) {
    final AstNode? p = id.parent;
    if (p is PrefixedIdentifier) {
      return p.prefix == id && p.identifier.name == 'mounted';
    }
    if (p is PropertyAccess) {
      return p.target == id && p.propertyName.name == 'mounted';
    }
    return false;
  }

  bool _isContextType(String type) {
    // Function types with BuildContext parameters are fine - they declare
    // callback signatures, not store actual context instances
    // e.g., `void Function(BuildContext context)` is safe
    if (type.contains('Function')) {
      return false;
    }

    return type == 'BuildContext' ||
        type == 'BuildContext?' ||
        type == 'late BuildContext' ||
        type.contains('BuildContext');
  }

  bool _isInsideClassMethod(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodDeclaration) {
        // Check if method is inside a class
        AstNode? methodParent = current.parent;
        while (methodParent != null) {
          if (methodParent is ClassDeclaration) {
            return true;
          }
          methodParent = methodParent.parent;
        }
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when BuildContext is used after an await without a mounted check.
///
/// Since: v2.3.10 | Updated: v13.0.0 | Rule version: v7
///
/// Alias: async_context, stale_context,
///        avoid_using_context_after_dispose
///
/// ## Why This Matters
///
/// After an `await`, the widget may have been unmounted (disposed). If you use
/// `context` without checking `mounted`, you risk:
/// - **Crashes**: `Looking up a deactivated widget's ancestor` exceptions
/// - **Memory leaks**: Keeping references to disposed widgets
/// - **Undefined behavior**: Actions on non-existent UI elements
///
/// ## Detection Patterns
///
/// This rule tracks await expressions and mounted guards at the block level:
/// - Resets protection after each `await` (new async gap = new risk)
/// - Recognizes `if (!mounted) return;` as protection for subsequent code
/// - Recognizes `if (mounted) { ... }` as protection for code inside the block
/// - Skips nested callbacks (they have their own valid context scope)
///
/// ## Recognized Mounted Guards
///
/// ```dart
/// if (!mounted) return;                                // Early exit guard
/// if (!context.mounted) return;                        // Flutter 3.7+ style
/// if (mounted == false) return;                        // Explicit comparison
/// if (mounted) { ... }                                 // Positive block guard
/// if (context != null && context.mounted) { ... }      // Compound `&&` guard
/// context.mounted ? context : null                     // Guarded ternary
/// context != null && context.mounted ? context : null  // Compound ternary
/// ```
///
/// The compound `&&` ternary form is the idiomatic safe pattern for nullable
/// `BuildContext?` parameters (extension methods, helpers). The rule treats
/// `context != null` inside such a compound as a guard, not a usage — neither
/// the LHS nor the then-branch `context` is reported.
///
/// **BAD:**
/// ```dart
/// Future<void> loadData() async {
///   final data = await fetchData();
///   Navigator.of(context).push(...); // LINT: Context may be invalid!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> loadData() async {
///   final data = await fetchData();
///   if (!mounted) return;  // Guard against disposed widget
///   Navigator.of(context).push(...);
/// }
/// ```
///
/// **ALSO GOOD:**
/// ```dart
/// Future<void> loadData() async {
///   final data = await fetchData();
///   if (mounted) {
///     Navigator.of(context).push(...);  // Safe inside mounted block
///   }
/// }
/// ```
///
/// See also:
/// - `use_setstate_synchronously` - Similar rule for setState calls
/// - `avoid_scaffold_messenger_after_await` - Similar rule for ScaffoldMessenger
class AvoidContextAcrossAsyncRule extends SaropaLintRule {
  AvoidContextAcrossAsyncRule() : super(code: _code);

  /// Context after await can crash when widget is disposed.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;

  /// Alias: require_build_context_scope (deprecated, use avoid_context_across_async)
  @override
  List<String> get configAliases => const <String>[
    'require_build_context_scope',
  ];

  static const LintCode _code = LintCode(
    'avoid_context_across_async',
    '[avoid_context_across_async] BuildContext used after await crashes '
        'if widget was disposed during the async gap. Check mounted first. {v7}',
    correctionMessage: 'Check "if (!mounted) return;" before using context.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check async method declarations
    context.addMethodDeclaration((node) {
      if (node.body case BlockFunctionBody body) {
        if (!body.isAsynchronous) return;
        _checkAsyncBody(body.block, reporter);
      }
    });

    // Check async function expressions (lambdas, callbacks)
    context.addFunctionExpression((node) {
      if (node.body case BlockFunctionBody body) {
        if (!body.isAsynchronous) return;
        _checkAsyncBody(body.block, reporter);
      }
    });
  }

  /// Analyzes async block for context usage after await without guards.
  ///
  /// Algorithm:
  /// 1. Track when we've seen an await (starts the "danger zone")
  /// 2. Reset guard flag after each await (need fresh guard per async gap)
  /// 3. Detect mounted guards that protect subsequent code
  /// 4. Report unguarded context usage after await
  /// 5. Recurse into try-catch sub-blocks with proper state propagation
  void _checkAsyncBody(
    Block block,
    SaropaDiagnosticReporter reporter, {
    bool initialSeenAwait = false,
    bool initialHasGuard = false,
  }) {
    bool seenAwait = initialSeenAwait;
    bool hasGuard = initialHasGuard;

    for (final statement in block.statements) {
      // Try-catch: recurse into sub-blocks with proper await tracking
      if (statement is TryStatement) {
        if (_checkTryBody(
          statement,
          reporter,
          seenAwait: seenAwait,
          hasGuard: hasGuard,
        )) {
          seenAwait = true;
          hasGuard = false;
        }
        continue;
      }

      // Await found: enter danger zone, reset any previous guard
      if (containsAwait(statement)) {
        // `if (c) { return await x; }`: the await only runs on a path that
        // exits, so code after the `if` is not after an async gap.
        if (awaitConfinedToExitingBranches(statement)) continue;
        seenAwait = true;
        hasGuard = false;
        // Context in same statement as await is OK (e.g., `await foo(context)`)
        continue;
      }

      // Early-exit guard: `if (!mounted) return;` protects all code after
      if (seenAwait && isNegatedMountedGuard(statement)) {
        hasGuard = true;
        continue;
      }

      // Positive guard: `if (mounted) { ... }` - code inside is safe
      // But else-branch and code after are NOT protected
      if (seenAwait &&
          statement is IfStatement &&
          isPositiveMountedGuard(statement)) {
        // Report context in else-branch (not protected)
        if (statement.elseStatement != null) {
          _reportContextUsage(statement.elseStatement!, reporter);
        }
        continue;
      }

      // In danger zone without guard: report any context usage
      if (seenAwait && !hasGuard) {
        _reportContextUsage(statement, reporter);
      }
    }
  }

  /// Analyzes try-catch for context usage after await.
  ///
  /// Recurses into the try body with inherited await/guard state, then
  /// analyzes catch and finally blocks as danger zones (if any await was
  /// seen). Guards inside the try body do not protect catch/finally blocks
  /// because exceptions may be thrown before the guard executes.
  ///
  /// Returns true if the try body contains await expressions.
  bool _checkTryBody(
    TryStatement statement,
    SaropaDiagnosticReporter reporter, {
    bool seenAwait = false,
    bool hasGuard = false,
  }) {
    final tryHasAwait = containsAwait(statement.body);

    _checkAsyncBody(
      statement.body,
      reporter,
      initialSeenAwait: seenAwait,
      initialHasGuard: hasGuard,
    );

    final catchInDanger = seenAwait || tryHasAwait;
    if (catchInDanger) {
      for (final clause in statement.catchClauses) {
        _checkAsyncBody(clause.body, reporter, initialSeenAwait: true);
      }
      if (statement.finallyBlock != null) {
        _checkAsyncBody(
          statement.finallyBlock!,
          reporter,
          initialSeenAwait: true,
        );
      }
    }

    return tryHasAwait;
  }

  /// Finds and reports all context usages in the given statement.
  void _reportContextUsage(Statement stmt, SaropaDiagnosticReporter reporter) {
    stmt.visitChildren(
      ContextUsageFinder(onContextFound: (node) => reporter.atNode(node)),
    );
  }
}

/// Quick fix that inserts `if (!mounted) return;` before context usage.

// =============================================================================
// STATIC METHOD CONTEXT RULES (3 tiers)
// =============================================================================
//
// These rules address BuildContext usage in static methods at different
// strictness levels:
//
// 1. avoid_context_after_await_in_static (Essential/ERROR)
//    - Flags context used AFTER await in async static method
//    - This is the truly dangerous case - context may be invalid
//
// 2. avoid_context_in_async_static (Recommended/WARNING)
//    - Flags any async static method with BuildContext parameter
//    - Even if context is used before await, pattern is risky
//
// 3. avoid_context_in_static_methods (Comprehensive/INFO)
//    - Flags any static method with BuildContext parameter
//    - Sync methods are generally safe but pattern is discouraged

/// Warns when BuildContext is used after await in async static methods.
///
/// Since: v2.4.0 | Updated: v13.0.0 | Rule version: v5
///
/// Alias: context_after_await_static, async_static_context_danger
///
/// This is the most dangerous pattern: after an await, the widget may have
/// been disposed, making the context invalid. Using it will crash the app.
///
/// ## Recognized Mounted Guards
///
/// The rule recognizes `context.mounted` guards and won't report false positives
/// when context is properly guarded:
///
/// ```dart
/// if (!context.mounted) return;                          // Early exit guard
/// if (context.mounted == false) return;                  // Explicit comparison
/// if (context.mounted) { ... }                           // Positive block guard
/// if (context.mounted && other) { ... }                  // Compound conditions
/// context.mounted ? context : null                       // Guarded ternary
/// context != null && context.mounted ? context : null    // Compound ternary
/// ```
///
/// The compound `&&` ternary is the idiomatic safe pattern for nullable
/// `BuildContext?` static-method parameters: `context != null` inside such
/// a compound is treated as a guard, not a usage — neither the LHS nor the
/// then-branch `context` is reported.
///
/// See also:
/// - [AvoidContextInAsyncStaticRule] for any async static with context
/// - [AvoidContextInStaticMethodsRule] for any static with context
///
/// **BAD - Context used after await (CRASH RISK!):**
/// ```dart
/// class MyHelper {
///   static Future<void> fetchAndShow(BuildContext context) async {
///     final data = await fetchData();  // Widget may dispose during await
///     ScaffoldMessenger.of(context).showSnackBar(...);  // CRASH!
///   }
/// }
/// ```
///
/// **GOOD - Check mounted before using context:**
/// ```dart
/// static Future<void> fetchAndShow(BuildContext context) async {
///   final data = await fetchData();
///   if (!context.mounted) return;  // Guard protects subsequent code
///   ScaffoldMessenger.of(context).showSnackBar(...);  // Safe!
/// }
/// ```
///
/// **ALSO GOOD - Use callback or navigator key:**
/// ```dart
/// // Option 1: Pass mounted check callback
/// static Future<void> fetchAndShow(
///   BuildContext context,
///   bool Function() isMounted,
/// ) async {
///   final data = await fetchData();
///   if (!isMounted()) return;
///   ScaffoldMessenger.of(context).showSnackBar(...);
/// }
///
/// // Option 2: Use navigator key (no context needed)
/// static Future<void> fetchAndShow() async {
///   final data = await fetchData();
///   navigatorKey.currentState?.showSnackBar(...);
/// }
/// ```
class AvoidContextAfterAwaitInStaticRule extends SaropaLintRule {
  AvoidContextAfterAwaitInStaticRule() : super(code: _code);

  /// Using BuildContext after an await in a static method causes crashes when the widget unmounts mid-await.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_context_after_await_in_static',
    '[avoid_context_after_await_in_static] BuildContext used after await in static method. Context may be '
        'invalid after async gap. {v5}',
    correctionMessage:
        'Pass an isMounted callback, use a navigator key, or restructure '
        'to avoid context after await.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((node) {
      // Only check async static methods
      if (!node.isStatic) return;
      if (node.body case BlockFunctionBody body) {
        if (!body.isAsynchronous) return;

        // Get BuildContext parameter names
        final contextParamNames = <String>[];
        for (final param
            in node.parameters?.parameters ?? <FormalParameter>[]) {
          final name = getBuildContextParamName(param);
          if (name != null) contextParamNames.add(name);
        }
        if (contextParamNames.isEmpty) return;

        // Analyze block for context usages after await without guards
        checkAsyncStaticBody(
          body.block,
          contextParamNames,
          (node) => reporter.atNode(node),
        );
      }
    });
  }

  /// Analyzes async static method body for context usage after await.
  ///
  /// Similar to [AvoidContextAcrossAsyncRule._checkAsyncBody] but tracks
  /// context parameter names instead of just 'context', and recognizes
  /// `context.mounted` guards in static methods.
  ///
  /// Public because [AvoidContextInAsyncStaticRule] reuses it: that rule must
  /// only flag a BuildContext parameter when the body has an unguarded
  /// post-await use, so both rules share one definition of "guarded".
  static void checkAsyncStaticBody(
    Block block,
    List<String> contextParamNames,
    void Function(AstNode) onUnguardedUsage, {
    bool initialSeenAwait = false,
    bool initialHasGuard = false,
  }) {
    bool seenAwait = initialSeenAwait;
    bool hasGuard = initialHasGuard;

    for (final statement in block.statements) {
      // Try-catch: recurse into sub-blocks with proper await tracking
      if (statement is TryStatement) {
        if (_checkTryStaticBody(
          statement,
          contextParamNames,
          onUnguardedUsage,
          seenAwait: seenAwait,
          hasGuard: hasGuard,
        )) {
          seenAwait = true;
          hasGuard = false;
        }
        continue;
      }

      // Await found: enter danger zone, reset any previous guard
      if (containsAwait(statement)) {
        // `if (c) { return await x; }`: the await only runs on a path that
        // exits, so code after the `if` is not after an async gap.
        if (awaitConfinedToExitingBranches(statement)) continue;
        seenAwait = true;
        hasGuard = false;
        // Context in same statement as await is OK (e.g., `await foo(context)`)
        continue;
      }

      // Early-exit guard: `if (!context.mounted) return;` protects all code after
      if (seenAwait && _isContextMountedGuard(statement, contextParamNames)) {
        hasGuard = true;
        continue;
      }

      // Positive guard: `if (context.mounted) { ... }` - code inside is safe
      // But code after the if-statement is NOT protected
      if (seenAwait &&
          statement is IfStatement &&
          _isPositiveContextMountedGuard(statement, contextParamNames)) {
        // Report context in else-branch (not protected)
        if (statement.elseStatement != null) {
          _reportContextUsageInStatic(
            statement.elseStatement!,
            contextParamNames,
            onUnguardedUsage,
          );
        }
        continue;
      }

      // In danger zone without guard: report any context usage
      if (seenAwait && !hasGuard) {
        _reportContextUsageInStatic(
          statement,
          contextParamNames,
          onUnguardedUsage,
        );
      }
    }
  }

  /// Analyzes try-catch for context usage after await in static methods.
  ///
  /// Recurses into the try body with inherited await/guard state, then
  /// analyzes catch and finally blocks as danger zones (if any await was
  /// seen). Guards inside the try body do not protect catch/finally blocks
  /// because exceptions may be thrown before the guard executes.
  ///
  /// Returns true if the try body contains any await expressions.
  static bool _checkTryStaticBody(
    TryStatement statement,
    List<String> contextParamNames,
    void Function(AstNode) onUnguardedUsage, {
    bool seenAwait = false,
    bool hasGuard = false,
  }) {
    final tryHasAwait = containsAwait(statement.body);

    // Analyze try body with inherited state
    checkAsyncStaticBody(
      statement.body,
      contextParamNames,
      onUnguardedUsage,
      initialSeenAwait: seenAwait,
      initialHasGuard: hasGuard,
    );

    // Catch/finally: danger zone if any prior await was seen
    final catchInDanger = seenAwait || tryHasAwait;
    if (catchInDanger) {
      for (final clause in statement.catchClauses) {
        checkAsyncStaticBody(
          clause.body,
          contextParamNames,
          onUnguardedUsage,
          initialSeenAwait: true,
        );
      }
      if (statement.finallyBlock != null) {
        checkAsyncStaticBody(
          statement.finallyBlock!,
          contextParamNames,
          onUnguardedUsage,
          initialSeenAwait: true,
        );
      }
    }

    return tryHasAwait;
  }

  /// Checks if statement is `if (!context.mounted) return;` for static methods.
  static bool _isContextMountedGuard(
    Statement stmt,
    List<String> contextParamNames,
  ) {
    if (stmt is! IfStatement) return false;

    // Must be a negated context.mounted check
    if (!_checksNotContextMounted(stmt.expression, contextParamNames)) {
      return false;
    }

    // Then branch must contain early exit (return or throw)
    return containsEarlyExit(stmt.thenStatement);
  }

  /// Checks if statement is `if (context.mounted) { ... }` for static methods.
  static bool _isPositiveContextMountedGuard(
    Statement stmt,
    List<String> contextParamNames,
  ) {
    if (stmt is! IfStatement) return false;
    return _checksContextMounted(stmt.expression, contextParamNames);
  }

  /// Checks if expression is `context.mounted` where context is a param name.
  static bool _checksContextMounted(
    Expression expr,
    List<String> contextParamNames,
  ) {
    // context.mounted
    if (expr is PrefixedIdentifier &&
        expr.identifier.name == 'mounted' &&
        contextParamNames.contains(expr.prefix.name)) {
      return true;
    }

    // context.mounted == true or true == context.mounted
    if (expr is BinaryExpression && expr.operator.type == TokenType.EQ_EQ) {
      final left = expr.leftOperand;
      final right = expr.rightOperand;
      if (left is BooleanLiteral && left.value == true) {
        return _checksContextMounted(right, contextParamNames);
      }
      if (right is BooleanLiteral && right.value == true) {
        return _checksContextMounted(left, contextParamNames);
      }
    }

    // Compound && conditions
    if (expr is BinaryExpression &&
        expr.operator.type == TokenType.AMPERSAND_AMPERSAND) {
      return _checksContextMounted(expr.leftOperand, contextParamNames) ||
          _checksContextMounted(expr.rightOperand, contextParamNames);
    }

    return false;
  }

  /// Checks if expression is `!context.mounted` where context is a param name.
  static bool _checksNotContextMounted(
    Expression expr,
    List<String> contextParamNames,
  ) {
    // !context.mounted
    if (expr is PrefixExpression && expr.operator.type == TokenType.BANG) {
      return _checksContextMounted(expr.operand, contextParamNames);
    }

    // context.mounted == false or false == context.mounted
    if (expr is BinaryExpression && expr.operator.type == TokenType.EQ_EQ) {
      final left = expr.leftOperand;
      final right = expr.rightOperand;
      if (left is BooleanLiteral && left.value == false) {
        return _checksContextMounted(right, contextParamNames);
      }
      if (right is BooleanLiteral && right.value == false) {
        return _checksContextMounted(left, contextParamNames);
      }
    }

    // `cond || !context.mounted` / `!context.mounted || cond`: for an
    // early-exit `if (X) return;` the fall-through proves !X, so any
    // not-mounted operand of the `||` proves mounted. (`||` is NOT valid for
    // the positive form, which is why this lives only on the negated side.)
    if (expr is BinaryExpression && expr.operator.type == TokenType.BAR_BAR) {
      return _checksNotContextMounted(expr.leftOperand, contextParamNames) ||
          _checksNotContextMounted(expr.rightOperand, contextParamNames);
    }

    return false;
  }

  /// Reports context usage in a statement for static methods.
  static void _reportContextUsageInStatic(
    Statement stmt,
    List<String> contextParamNames,
    void Function(AstNode) onUnguardedUsage,
  ) {
    stmt.visitChildren(
      _StaticContextUsageFinder(
        contextParamNames: contextParamNames,
        onContextFound: onUnguardedUsage,
      ),
    );
  }
}

/// Visitor that finds context usage in static methods by parameter name.
///
/// Similar to [ContextUsageFinder] but tracks named context parameters
/// instead of just the literal 'context' identifier. Also checks for
/// ancestor mounted guards using `context.mounted`.
class _StaticContextUsageFinder extends RecursiveAstVisitor<void> {
  _StaticContextUsageFinder({
    required this.contextParamNames,
    required this.onContextFound,
  });

  final List<String> contextParamNames;
  final void Function(AstNode) onContextFound;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (contextParamNames.contains(node.name)) {
      // Skip if this is a parameter declaration or variable declaration
      final parent = node.parent;
      if (parent is FormalParameter || parent is VariableDeclaration) {
        super.visitSimpleIdentifier(node);
        return;
      }

      // Skip if this is a named argument label (e.g., `foo(context: value)`)
      if (parent is Label) {
        super.visitSimpleIdentifier(node);
        return;
      }

      // Safe: context.mounted check (context is receiver of .mounted)
      if (parent is PrefixedIdentifier && parent.identifier.name == 'mounted') {
        super.visitSimpleIdentifier(node);
        return;
      }

      // Safe: context?.mounted check (nullable-aware mounted check)
      if (parent is PropertyAccess && parent.propertyName.name == 'mounted') {
        super.visitSimpleIdentifier(node);
        return;
      }

      // Safe: `param != null` (or `null != param`) inside the condition of
      // an enclosing mounted-guarded ternary or `if`. The null check there
      // is part of the compound guard for nullable `BuildContext?` params,
      // not a usage. Without this skip the LHS `param` is misreported even
      // though no dereference happens — same FP as
      // `avoid_context_across_async`'s compound-ternary guard fix.
      // The structural test lives in the shared helpers; we only have to
      // confirm the identifier is one of our tracked context param names
      // (the shared helper is param-name agnostic by design — its callers
      // own that filter).
      if (parent is BinaryExpression &&
          contextParamNames.contains(node.name) &&
          isNullCheckOperand(node, parent) &&
          isInsideMountedGuardedCondition(parent, _isMountedCheck)) {
        super.visitSimpleIdentifier(node);
        return;
      }

      // Safe: context in then-branch of `context.mounted ? context : ...`
      if (_isInMountedGuardedTernary(node)) {
        super.visitSimpleIdentifier(node);
        return;
      }

      // Safe: inside a mounted guard: if (context.mounted) { ... }
      if (_hasAncestorContextMountedCheck(node)) {
        super.visitSimpleIdentifier(node);
        return;
      }

      onContextFound(node);
    }
    super.visitSimpleIdentifier(node);
  }

  /// Checks if node has an ancestor if-statement with context.mounted check.
  bool _hasAncestorContextMountedCheck(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is IfStatement) {
        if (AvoidContextAfterAwaitInStaticRule._checksContextMounted(
          current.expression,
          contextParamNames,
        )) {
          // Verify node is in THEN branch (protected), not ELSE branch
          if (_isInThenBranch(node, current)) return true;
        }
      }
      // Stop at function boundaries
      if (current is FunctionExpression || current is MethodDeclaration) break;
      current = current.parent;
    }
    return false;
  }

  /// Checks if node is in the then-branch of an if-statement.
  bool _isInThenBranch(AstNode node, IfStatement ifStmt) {
    AstNode? current = node;
    while (current != null && current != ifStmt) {
      if (current == ifStmt.thenStatement) return true;
      if (current == ifStmt.elseStatement) return false;
      current = current.parent;
    }
    return false;
  }

  /// Checks if node is in the then-branch of a mounted-guarded ternary.
  bool _isInMountedGuardedTernary(SimpleIdentifier node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ConditionalExpression) {
        // Check if this node is in the then-expression
        if (isAstDescendant(node, current.thenExpression)) {
          // Check if condition is a mounted check
          if (_isMountedCheck(current.condition)) {
            return true;
          }
        }
        return false;
      }
      current = current.parent;
    }
    return false;
  }

  /// Checks if expression is context.mounted or mounted.
  ///
  /// Recognizes patterns:
  /// - `context.mounted` (PrefixedIdentifier)
  /// - `mounted` (SimpleIdentifier in State class)
  /// - `context?.mounted ?? false` (nullable-safe pattern)
  /// - `A && B` where either operand recurses to a mounted check
  ///   (e.g. `context != null && context.mounted` — idiomatic guard for
  ///   nullable `BuildContext?` parameters in static helpers)
  bool _isMountedCheck(Expression expr) {
    if (expr is PrefixedIdentifier && expr.identifier.name == 'mounted') {
      return contextParamNames.contains(expr.prefix.name);
    }
    if (expr is SimpleIdentifier && expr.name == 'mounted') {
      return true;
    }
    // context?.mounted ?? false (nullable-safe pattern)
    if (expr is BinaryExpression &&
        expr.operator.type == TokenType.QUESTION_QUESTION) {
      final left = expr.leftOperand;
      // Check if left side is context?.mounted (PropertyAccess)
      if (left is PropertyAccess) {
        if (left.propertyName.name == 'mounted' && left.isNullAware) {
          // Verify the target is one of our context parameters
          final target = left.target;
          if (target is SimpleIdentifier) {
            return contextParamNames.contains(target.name);
          }
        }
      }
    }
    // Compound `&&`: any operand being a mounted check is sufficient. Mirrors
    // the statement-level `_checksContextMounted` recursion so ternary
    // detection matches if-form detection. Required to recognize
    // `param != null && param.mounted ? param : null` for nullable
    // `BuildContext?` static-method parameters.
    if (expr is BinaryExpression &&
        expr.operator.type == TokenType.AMPERSAND_AMPERSAND) {
      return _isMountedCheck(expr.leftOperand) ||
          _isMountedCheck(expr.rightOperand);
    }
    return false;
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Don't descend into callbacks — they have their own valid context scope.
    return;
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    // Don't descend into local named functions — they create a new scope
    // just like closures. A context usage inside a local function is not
    // a usage in the enclosing static method's flow.
    return;
  }
}

/// Warns when BuildContext parameter is used in async static methods.
///
/// Since: v2.4.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: async_static_context, context_in_async_static
///
/// Async static methods with BuildContext are risky because the widget
/// may dispose during any async gap. Even if context is used before the
/// first await, the pattern encourages unsafe code additions later.
///
/// See also:
/// - [AvoidContextAfterAwaitInStaticRule] for the most dangerous case
/// - [AvoidContextInStaticMethodsRule] for sync static methods
///
/// **BAD - Async static with context:**
/// ```dart
/// class MyHelper {
///   static Future<void> showConfirmation(BuildContext context) async {
///     final confirmed = await showDialog(...);  // async gap
///     if (confirmed) Navigator.of(context).pop();  // risky!
///   }
/// }
/// ```
///
/// **GOOD - Pass mounted callback:**
/// ```dart
/// static Future<void> showConfirmation(
///   BuildContext context,
///   bool Function() isMounted,
/// ) async {
///   final confirmed = await showDialog(...);
///   if (!isMounted()) return;
///   Navigator.of(context).pop();
/// }
/// ```
///
/// **Quick fix available:** Adds `bool Function() isMounted` parameter.
class AvoidContextInAsyncStaticRule extends SaropaLintRule {
  AvoidContextInAsyncStaticRule() : super(code: _code);

  /// Risky pattern that can lead to crashes.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_context_in_async_static',
    '[avoid_context_in_async_static] BuildContext in async static method may become invalid during '
        'async operations. {v3}',
    correctionMessage:
        'Pass an isMounted callback, use a navigator key, or convert to '
        'instance method.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((node) {
      // Only check async static methods
      if (!node.isStatic) return;
      final body = node.body;
      if (body is! BlockFunctionBody) return;
      if (!body.isAsynchronous) return;

      // Collect the BuildContext parameters and their names.
      final contextParams = <FormalParameter>[];
      final contextParamNames = <String>[];
      for (final param in node.parameters?.parameters ?? <FormalParameter>[]) {
        if (!isBuildContextParam(param)) continue;
        final name = getBuildContextParamName(param);
        if (name == null) continue;
        contextParams.add(param);
        contextParamNames.add(name);
      }
      if (contextParams.isEmpty) return;

      // Fast path: when every context usage in the body is consumed
      // synchronously as an argument to an awaited call (and never read
      // after the await resumes), the context cannot become stale — the
      // callee receives it before any suspension point. This covers the
      // most common pattern: `await showDialog(context: context)` with no
      // post-await context reads. Checking this first avoids the heavier
      // statement-level flow analysis for the ~80 % of methods that only
      // forward context into the awaited call.
      if (_allContextUsagesInAwaitedArgs(body.block, contextParamNames)) {
        return;
      }

      // Full flow analysis: a BuildContext parameter is only stale-prone
      // when the body uses it AFTER an await without a mounted guard.
      // Using it solely before the first await (no async gap) or behind a
      // `if (!context.mounted) return;` / `if (context.mounted) { ... }`
      // guard is safe. Reuses the same analysis the sibling
      // avoid_context_after_await_in_static rule applies so both agree on
      // what "guarded" means.
      bool hasUnguardedUsage = false;
      AvoidContextAfterAwaitInStaticRule.checkAsyncStaticBody(
        body.block,
        contextParamNames,
        (_) => hasUnguardedUsage = true,
      );
      if (!hasUnguardedUsage) return;

      for (final param in contextParams) {
        reporter.atNode(param);
      }
    });
  }
}

/// Returns true when every usage of [contextParamNames] in [block] appears
/// exclusively inside the argument list of an awaited invocation — meaning
/// the context is consumed synchronously before any suspension point and
/// cannot become stale.
///
/// A "usage" is a [SimpleIdentifier] whose name matches one of the tracked
/// context parameters. Declarations (formal parameters, variable
/// declarations) and label positions (`context:`) are not usages.
///
/// The check walks the entire block once. If ANY usage falls outside an
/// awaited call's argument list (e.g., `context.size` after an `await`, or
/// a standalone `useContext(context)` call that is not itself awaited), the
/// method returns false and the caller falls through to the full flow
/// analysis in [AvoidContextAfterAwaitInStaticRule.checkAsyncStaticBody].
bool _allContextUsagesInAwaitedArgs(
  Block block,
  List<String> contextParamNames,
) {
  // Visitor collects every usage of the context parameter names.
  final usages = <SimpleIdentifier>[];
  block.visitChildren(_ContextUsageCollector(contextParamNames, usages));

  // No usages at all → nothing to flag.
  if (usages.isEmpty) return true;

  // Every usage must be safely consumed inside an awaited call's args.
  for (final usage in usages) {
    if (!_isInsideAwaitedCallArgs(usage)) {
      return false;
    }
  }
  return true;
}

/// Checks whether [usage] sits inside the argument list of an invocation
/// that is the direct expression of an [AwaitExpression].
///
/// Walking up the ancestor chain from [usage]:
/// 1. Stop at function boundaries (closures have their own async scope —
///    a context captured into a `.then()` callback is NOT consumed
///    synchronously).
/// 2. If we hit an [AwaitExpression], and the path from [usage] went
///    through the `expression` child (the thing being awaited), the
///    context is evaluated synchronously before the await suspends.
///
/// This deliberately does NOT require the usage to be in a
/// [MethodInvocation]'s [ArgumentList] specifically — any position inside
/// the awaited expression (e.g., `await (condition ? foo(ctx) : bar())`)
/// is consumed before the suspension point.
bool _isInsideAwaitedCallArgs(SimpleIdentifier usage) {
  AstNode? current = usage;
  while (current != null) {
    // Closures and nested methods own their own async scope — context
    // captured into a callback (e.g., `.then((x) => use(context))`) is
    // NOT consumed synchronously by the outer await.
    if (current is FunctionExpression || current is MethodDeclaration) {
      return false;
    }

    final parent = current.parent;

    // Found an AwaitExpression: the usage is safe only if it is inside
    // the `expression` subtree (the thing being awaited), not in a
    // position evaluated after the await resumes.
    if (parent is AwaitExpression && current == parent.expression) {
      return true;
    }

    current = parent;
  }
  return false;
}

/// Collects every [SimpleIdentifier] in a subtree whose name matches one
/// of the tracked context parameter names — skipping declarations, labels,
/// and nested function bodies (which have their own scope).
class _ContextUsageCollector extends RecursiveAstVisitor<void> {
  _ContextUsageCollector(this._names, this._usages);

  final List<String> _names;
  final List<SimpleIdentifier> _usages;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (!_names.contains(node.name)) {
      super.visitSimpleIdentifier(node);
      return;
    }

    final parent = node.parent;

    // Parameter declaration — not a usage.
    if (parent is FormalParameter || parent is VariableDeclaration) {
      super.visitSimpleIdentifier(node);
      return;
    }

    // Named argument label (`context:`) — not a usage of the value.
    if (parent is Label) {
      super.visitSimpleIdentifier(node);
      return;
    }

    _usages.add(node);
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Don't descend into closures — they have their own async scope.
    return;
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    // Don't descend into local named functions defined inside the method
    // body — they create a new scope just like closures do. Without this
    // skip, a context usage inside a local function would be collected as
    // if it were in the enclosing async static method, causing a false
    // negative (the usage would appear "consumed in awaited args" when it
    // is actually captured into a separate call site).
    return;
  }
}

/// Quick fix that adds an isMounted callback parameter after BuildContext.

/// Warns when BuildContext is used in any static method.
///
/// Since: v2.3.10 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: static_context, context_in_static
///
/// Static methods don't have access to widget instance state, so they
/// can't check `mounted`. While synchronous static methods are generally
/// safe (context is used immediately), the pattern is discouraged as it
/// makes code harder to maintain and test.
///
/// See also:
/// - [AvoidContextAfterAwaitInStaticRule] for the most dangerous case
/// - [AvoidContextInAsyncStaticRule] for async static methods
///
/// **BAD:**
/// ```dart
/// class MyHelper {
///   static void showError(BuildContext context, String message) {
///     ScaffoldMessenger.of(context).showSnackBar(...);
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// // Option 1: Use instance methods with mounted check
/// void showError(String message) {
///   if (!mounted) return;
///   ScaffoldMessenger.of(context).showSnackBar(...);
/// }
///
/// // Option 2: Use extension method
/// extension ScaffoldMessengerExt on BuildContext {
///   void showError(String message) {
///     ScaffoldMessenger.of(this).showSnackBar(...);
///   }
/// }
///
/// // Option 3: Use global navigator key for navigation
/// class AppNavigator {
///   static final navigatorKey = GlobalKey<NavigatorState>();
///   static void push(Widget page) {
///     navigatorKey.currentState?.push(...);
///   }
/// }
/// ```
class AvoidContextInStaticMethodsRule extends SaropaLintRule {
  AvoidContextInStaticMethodsRule() : super(code: _code);

  /// Discouraged pattern but generally safe for sync methods.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_context_in_static_methods',
    '[avoid_context_in_static_methods] BuildContext in static method. Consider instance method or '
        'extension instead. {v3}',
    correctionMessage:
        'Use instance methods, extension methods, or a navigator key.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((node) {
      // Only check static methods
      if (!node.isStatic) return;
      final body = node.body;
      // Skip async methods - handled by more specific rules
      if (body is BlockFunctionBody) {
        if (body.isAsynchronous) return;
      }

      // Check parameters for BuildContext
      for (final param in node.parameters?.parameters ?? <FormalParameter>[]) {
        if (isBuildContextParam(param)) {
          reporter.atNode(param);
        }
      }
    });
  }
}

// =============================================================================
// Context Dependency in Callback Rules
// =============================================================================

/// Warns when BuildContext-dependent calls (Theme.of, MediaQuery.of,
///
/// Since: v4.12.0 | Updated: v4.13.0 | Rule version: v2
///
/// Navigator.of, etc.) are used inside asynchronous callbacks such as
/// Future.then(), Future.delayed(), or Timer callbacks.
///
/// After an async gap the widget may have been disposed, making the
/// captured BuildContext stale. Using a stale context causes
/// "Looking up a deactivated widget's ancestor" exceptions at runtime.
///
/// **BAD:**
/// ```dart
/// Future.delayed(Duration(seconds: 1), () {
///   final theme = Theme.of(context); // context may be stale
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// final theme = Theme.of(context); // capture before async gap
/// Future.delayed(Duration(seconds: 1), () {
///   // use captured theme
/// });
/// ```
class AvoidContextDependencyInCallbackRule extends SaropaLintRule {
  AvoidContextDependencyInCallbackRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_context_dependency_in_callback',
    '[avoid_context_dependency_in_callback] BuildContext-dependent call (Theme.of, MediaQuery.of, Navigator.of, ScaffoldMessenger.of, etc.) is used inside an asynchronous callback such as Future.then(), Future.delayed(), or Timer. After an async gap the originating widget may have been unmounted, making the captured BuildContext stale and causing a "Looking up a deactivated widget\'s ancestor" exception at runtime. {v2}',
    correctionMessage:
        'Capture the context-dependent value (e.g., final theme = Theme.of(context)) before the async gap and use the captured value inside the callback instead of accessing context directly.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Known context-dependent static accessor methods.
  static const Set<String> _contextOfMethods = <String>{
    'Theme',
    'MediaQuery',
    'Navigator',
    'ScaffoldMessenger',
    'Scaffold',
    'DefaultTextStyle',
    'IconTheme',
    'Directionality',
    'Localizations',
    'FocusScope',
    'ModalRoute',
    'InheritedTheme',
  };

  /// Async callback creator method names.
  static const Set<String> _asyncCallbackMethods = <String>{
    'then',
    'whenComplete',
    'catchError',
    'delayed',
    'periodic',
    'run',
    'schedule',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Look for Xxx.of(context) pattern
      if (node.methodName.name != 'of') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (!_contextOfMethods.contains(target.name)) return;

      // Walk up to find if we're inside an async callback
      AstNode? current = node.parent;
      while (current != null) {
        if (current is FunctionExpression) {
          final AstNode? funcParent = current.parent;
          // Check if this function is an argument to an async method
          if (funcParent is ArgumentList) {
            final AstNode? callParent = funcParent.parent;
            if (callParent is MethodInvocation) {
              final String methodName = callParent.methodName.name;
              if (_asyncCallbackMethods.contains(methodName)) {
                reporter.atNode(node);
                return;
              }
            }
          }
        }
        current = current.parent;
      }
    });
  }
}

// =============================================================================
// prefer_closest_context
// =============================================================================

/// Prefer using the closest BuildContext (e.g. from the widget that owns the action).
class PreferClosestContextRule extends SaropaLintRule {
  PreferClosestContextRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_closest_context',
    '[prefer_closest_context] Prefer the closest BuildContext to the '
        'widget that needs it to avoid using a context that may be unmounted.',
    correctionMessage:
        'Use context from the widget that owns the action, or check mounted.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// require_context_in_build_descendants
// =============================================================================

/// Warns when `X.of(context)` is called with a context that sits above the `X`
/// the same function constructs around the call.
///
/// Since: v6.1.3 | Updated: v17.15.1 | Rule version: v2
///
/// A [BuildContext] only sees ancestors of its own widget. A widget built
/// inside `build` is a descendant of that context, never an ancestor, so the
/// lookup skips it: it throws, returns null, or silently returns an unrelated
/// instance higher in the tree.
///
/// Detection is limited to calls that sit in a widget-typed argument (such as
/// `child:` or `body:`) of a constructor of the looked-up class. Arguments like
/// `data: Theme.of(context)` are evaluated to configure the new widget and are
/// meant to read the outer instance, so they are not reported.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return Scaffold(
///     body: TextButton(
///       onPressed: () => Scaffold.of(context).openDrawer(),
///       child: const Text('Menu'),
///     ),
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return Scaffold(
///     body: Builder(
///       builder: (context) => TextButton(
///         onPressed: () => Scaffold.of(context).openDrawer(),
///         child: const Text('Menu'),
///       ),
///     ),
///   );
/// }
/// ```
class RequireContextInBuildDescendantsRule extends SaropaLintRule {
  RequireContextInBuildDescendantsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;

  // The detection reads static types and elements, which need a resolved unit.
  @override
  bool get usesTypeResolution => true;

  // Cheap text pre-filter: the rule can only fire on `of` / `maybeOf` calls.
  @override
  Set<String>? get requiredPatterns => const {'.of', '.maybeOf'};

  static const LintCode _code = LintCode(
    'require_context_in_build_descendants',
    '[require_context_in_build_descendants] This of() lookup uses a '
        'BuildContext that is above the widget it is looking for, because '
        'that widget is constructed by the same function around this call. '
        'The lookup cannot see it, so it throws, returns null, or returns an '
        'unrelated instance higher in the tree. {v2}',
    correctionMessage:
        'Wrap the subtree in a Builder (or move it to its own widget) and '
        'pass that new context to of().',
    severity: DiagnosticSeverity.INFO,
  );

  /// Static lookup method names that walk the ancestors of a context.
  static const Set<String> _lookupNames = <String>{'of', 'maybeOf'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (!_lookupNames.contains(node.methodName.name)) return;

      // Only static lookups declared on a class qualify; an instance method
      // that happens to be called `of` says nothing about the widget tree.
      final Element? method = node.methodName.element;
      if (method is! MethodElement || !method.isStatic) return;
      final Element? target = method.enclosingElement;
      if (target is! InterfaceElement) return;

      // The context argument must be a BuildContext parameter, so that its
      // declaring function marks where that context sits in the tree.
      final Element? contextElement = _contextArgumentElement(node);
      if (contextElement == null) return;

      if (_isBuiltBelow(node, target, contextElement)) reporter.atNode(node);
    });
  }

  /// The BuildContext parameter passed as the first positional argument.
  static Element? _contextArgumentElement(MethodInvocation node) {
    final arguments = node.argumentList.arguments;
    if (arguments.isEmpty || arguments.first is NamedArgument) return null;
    final Expression first = arguments.first.argumentExpression;
    if (first is! SimpleIdentifier) return null;
    final Element? element = first.element;
    if (element is! FormalParameterElement) return null;
    return _isBuildContextType(element.type) ? element : null;
  }

  /// True when, between [node] and the function declaring [contextElement],
  /// [node] sits in a widget slot of a constructor that provides [target].
  static bool _isBuiltBelow(
    MethodInvocation node,
    InterfaceElement target,
    Element contextElement,
  ) {
    bool found = false;
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression &&
          _provides(current, target, node) &&
          _isInWidgetSlot(current, node)) {
        found = true;
      }
      // Reaching the declaring function ends the walk: constructors outside it
      // are above the context and therefore visible to the lookup.
      if (_declaresParameter(current, contextElement)) return found;
      current = current.parent;
    }
    return false;
  }

  /// True when [creation] constructs the thing [lookup] searches for.
  static bool _provides(
    InstanceCreationExpression creation,
    InterfaceElement target,
    MethodInvocation lookup,
  ) {
    final DartType? type = creation.staticType;
    if (type is! InterfaceType) return false;
    final wanted = lookup.typeArgumentTypes ?? const <DartType>[];
    if (type.element == target) return _sameTypes(wanted, type.typeArguments);

    // `Provider.of<T>` is satisfied by any InheritedProvider<T> subclass
    // (ChangeNotifierProvider<T> and friends do not extend Provider itself).
    if (target.name != 'Provider' || !_isFromProvider(target)) return false;
    return type.allSupertypes.any(
      (InterfaceType t) =>
          t.element.name == 'InheritedProvider' &&
          _isFromProvider(t.element) &&
          _sameTypes(wanted, t.typeArguments),
    );
  }

  static bool _isFromProvider(InterfaceElement element) =>
      element.library.uri.toString().startsWith('package:provider/');

  /// Generic lookups only match when the type arguments are identical; a
  /// `Provider<A>` does not satisfy `Provider.of<B>`. `dynamic` proves nothing.
  static bool _sameTypes(List<DartType> wanted, List<DartType> actual) {
    if (wanted.length != actual.length) return false;
    for (int i = 0; i < wanted.length; i++) {
      if (wanted[i] is DynamicType || wanted[i] != actual[i]) return false;
    }
    return true;
  }

  /// True when [lookup] is inside an argument of
  /// [creation] that becomes part of its subtree: a widget or list of widgets.
  static bool _isInWidgetSlot(
    InstanceCreationExpression creation,
    AstNode lookup,
  ) {
    for (final argument in creation.argumentList.arguments) {
      if (lookup.offset < argument.offset || lookup.end > argument.end) {
        continue;
      }
      final DartType? type = argument.correspondingParameter?.type;
      if (_isWidgetType(type)) return true;
      // `children: <Widget>[...]` is a subtree slot as well.
      return type is InterfaceType &&
          type.isDartCoreList &&
          _isWidgetType(type.typeArguments.first);
    }
    return false;
  }
}

// =============================================================================
// use_closest_build_context
// =============================================================================

/// Warns when a widget builder callback uses an outer [BuildContext] instead of
/// the one it was handed.
///
/// Since: v6.1.3 | Updated: v17.15.1 | Rule version: v2
///
/// The context passed to a builder (`Builder`, `LayoutBuilder`,
/// `StatefulBuilder`, `showDialog`, list item builders) is the closest one to
/// the widgets being built. Using an outer parameter or `State.context`
/// instead looks up inherited widgets from the wrong position and does not
/// register a rebuild dependency for the builder.
///
/// Not reported: `.mounted` checks, and nested non-builder closures that use
/// both contexts (the outer one is then a deliberate choice, such as showing a
/// snack bar on the page after popping a dialog).
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return Builder(
///     builder: (innerContext) => Text('${Theme.of(context)}'),
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return Builder(
///     builder: (innerContext) => Text('${Theme.of(innerContext)}'),
///   );
/// }
/// ```
///
/// **Quick fix available:** Uses the builder's own context.
class UseClosestBuildContextRule extends SaropaLintRule {
  UseClosestBuildContextRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;

  // The detection reads static types and elements, which need a resolved unit.
  @override
  bool get usesTypeResolution => true;

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseClosestBuildContextFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'use_closest_build_context',
    '[use_closest_build_context] This widget builder receives its own '
        'BuildContext but uses an outer one. Inherited widget lookups then '
        'start from the wrong position in the tree, can miss providers or '
        'themes in between, and do not rebuild the builder when they change. '
        '{v2}',
    correctionMessage:
        'Use the BuildContext parameter of the enclosing builder callback.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleIdentifier((SimpleIdentifier node) {
      final Expression? reference = outerContextReference(node);
      if (reference == null) return;
      if (closestBuilderFor(reference) != null) reporter.atNode(reference);
    });
  }
}

/// Returns the expression reading a BuildContext through [node] when it is a
/// parameter or a `context` getter (`State.context`); otherwise null. Locals
/// and fields are skipped: capturing one under another name is deliberate.
Expression? outerContextReference(SimpleIdentifier node) {
  if (node.inDeclarationContext()) return null;
  final Element? element = node.element;
  final bool isParameter = element is FormalParameterElement;
  // Only Flutter's own `State.context` counts; a class that merely stores or
  // exposes a `context` of its own is not "the outer widget's context".
  final bool isStateGetter =
      element is GetterElement &&
      element.name == 'context' &&
      isFlutterWidgetNamed(element.enclosingElement, 'State');
  if (!isParameter && !isStateGetter) return null;
  if (!_isBuildContextType(node.staticType)) return null;

  final AstNode? parent = node.parent;
  // `this.context` is the State getter spelled out; any other `a.context`
  // reads a different object's property and is not an outer context.
  if (parent is PropertyAccess && parent.propertyName == node) {
    return parent.target is ThisExpression ? parent : null;
  }
  if (parent is PrefixedIdentifier && parent.identifier == node) return null;
  return node;
}

/// The innermost widget builder that hands out a BuildContext closer than the
/// one read by [reference], or null when [reference] already is the closest or
/// the use is exempt.
FunctionExpression? closestBuilderFor(Expression reference) {
  final Element? element = _referencedElement(reference);
  if (element == null || _isMountedRead(reference)) return null;

  final closures = <FunctionExpression>[];
  AstNode? current = reference.parent;
  while (current != null && current is! ClassMember) {
    // The context belongs to this scope, so no builder lies in between.
    if (_declaresParameter(current, element)) return null;
    if (current is FunctionExpression) {
      final FormalParameter? own = builderContextParameter(current);
      if (own != null) {
        return _usesBoth(closures, own) ? null : current;
      }
      closures.add(current);
    }
    current = current.parent;
  }
  return null;
}

/// The BuildContext parameter of [function] when it is a widget builder: a
/// function expression that takes a context and returns a widget.
FormalParameter? builderContextParameter(FunctionExpression function) {
  if (function.parent is FunctionDeclaration) return null;
  final DartType? type = function.staticType;
  if (type is! FunctionType || !_isWidgetType(type.returnType)) return null;
  for (final FormalParameter parameter
      in function.parameters?.parameters ?? const <FormalParameter>[]) {
    final DartType? t = parameter.declaredFragment?.element.type;
    if (_isBuildContextType(t)) return parameter;
  }
  return null;
}

/// True when a closure between the reference and the builder also reads the
/// builder's own context, showing the author chose between the two.
bool _usesBoth(List<FunctionExpression> closures, FormalParameter own) {
  final Element? element = own.declaredFragment?.element;
  if (element == null) return false;
  return closures.any((FunctionExpression closure) {
    final finder = _ElementReadFinder(element);
    closure.body.accept(finder);
    return finder.found;
  });
}

/// The element read by a reference returned from [outerContextReference].
Element? _referencedElement(Expression reference) {
  if (reference is SimpleIdentifier) return reference.element;
  if (reference is PropertyAccess) return reference.propertyName.element;
  return null;
}

/// `context.mounted` asks about that exact element; swapping it for the
/// builder context would change which widget is being checked.
bool _isMountedRead(Expression reference) {
  final AstNode? parent = reference.parent;
  if (parent is PrefixedIdentifier) return parent.identifier.name == 'mounted';
  if (parent is PropertyAccess) return parent.propertyName.name == 'mounted';
  return false;
}

/// True when [node] is a function or method whose parameters include [element].
bool _declaresParameter(AstNode node, Element element) {
  final FormalParameterList? list = switch (node) {
    FunctionExpression() => node.parameters,
    MethodDeclaration() => node.parameters,
    _ => null,
  };
  return list?.parameters.any(
        (FormalParameter p) => p.declaredFragment?.element == element,
      ) ??
      false;
}

/// True for Flutter's `BuildContext` (nullable or not).
bool _isBuildContextType(DartType? type) =>
    type is InterfaceType && isFlutterWidgetNamed(type.element, 'BuildContext');

/// True when [type] is Flutter's `Widget` or a subtype of it.
bool _isWidgetType(DartType? type) {
  if (type is! InterfaceType) return false;
  if (isFlutterWidgetNamed(type.element, 'Widget')) return true;
  return type.allSupertypes.any(
    (InterfaceType t) => isFlutterWidgetNamed(t.element, 'Widget'),
  );
}

/// Records whether a subtree reads a given element.
class _ElementReadFinder extends RecursiveAstVisitor<void> {
  _ElementReadFinder(this.element);

  final Element element;
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element == element) found = true;
  }
}

class _FieldUseCollector extends RecursiveAstVisitor<void> {
  _FieldUseCollector(this.name);

  final String name;
  final List<SimpleIdentifier> uses = <SimpleIdentifier>[];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == name && !node.inDeclarationContext()) uses.add(node);
  }
}
