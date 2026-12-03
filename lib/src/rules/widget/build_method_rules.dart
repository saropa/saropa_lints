// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Build method anti-pattern rules for Flutter applications.
///
/// These rules detect expensive or side-effect operations
/// that should not be performed inside build() methods.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:meta/meta.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../core/compound_performance_patterns.dart';
import '../../saropa_lint_rule.dart';
// Container layer-order analysis for prefer_single_container.
import 'single_container_analysis.dart';

/// Warns when Gradient objects are created inside build().
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: gradient_in_build, no_gradient_in_build, cache_gradient
///
/// Creating Gradient objects in build() prevents Flutter from reusing them,
/// causing unnecessary object allocations on every rebuild.
///
/// **BAD:**
/// ```dart
/// @override
/// Widget build(BuildContext context) {
///   return Container(
///     decoration: BoxDecoration(
///       gradient: LinearGradient(colors: [Colors.red, Colors.blue]),
///     ),
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// static const _gradient = LinearGradient(colors: [Colors.red, Colors.blue]);
///
/// @override
/// Widget build(BuildContext context) {
///   return Container(
///     decoration: const BoxDecoration(gradient: _gradient),
///   );
/// }
/// ```
class AvoidGradientInBuildRule extends SaropaLintRule {
  AvoidGradientInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  // Uses .constructorName.type.element for type resolution.
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_gradient_in_build',
    '[avoid_gradient_in_build] Creating Gradient in build() prevents reuse and causes allocations. This leads to unnecessary memory usage, slower UI performance, and increased battery drain. {v3}',
    correctionMessage:
        'Store gradient as a static const field or create outside build(). Use DevTools widget inspector to verify that rebuild counts decrease.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _gradientTypes = <String>{
    'LinearGradient',
    'RadialGradient',
    'SweepGradient',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Only process build methods
      if (node.name.lexeme != 'build') return;

      // Visit all nodes in the build method body
      node.body.visitChildren(_GradientVisitor(reporter, code, _gradientTypes));
    });
  }
}

class _GradientVisitor extends GeneralizingAstVisitor<void> {
  _GradientVisitor(this.reporter, this.code, this.gradientTypes);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final Set<String> gradientTypes;

  // Closures whose body runs at paint time, not build time.
  //
  // Why: gradients allocated inside these closures are not recreated on every
  // build — the framework stores the closure on the render object and invokes
  // it when painting, with arguments (e.g. `Rect bounds`) that are only known
  // at paint time. There is no "outside build()" location to hoist them to.
  //
  // How to apply: when visiting a `FunctionExpression` passed as a named
  // argument with one of these names, do not recurse into its body — any
  // gradient construction inside is paint-time, not build-time.
  //
  // Sources: ShaderMask.shaderCallback, ImageFiltered/ColorFiltered shader
  // builders, RawImage.shaderCallback, custom widgets that follow the
  // ShaderCallback (Shader Function(Rect)) signature convention.
  static const Set<String> _paintTimeCallbackNames = <String>{'shaderCallback'};

  // Known limitation: `AnimatedWidget` subclasses override `build()` directly
  // (no `builder:` closure), so their gradient construction is still flagged.
  // Exempting those requires type-hierarchy resolution, not just AST names.
  //
  // Bug: plans/history/2026.08/2026.08.16/avoid_gradient_in_build_fp_animated_builder_closure.md

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Stop the walk at paint-time callback boundaries. Without this gate,
    // any LinearGradient/RadialGradient/SweepGradient constructed inside a
    // ShaderMask.shaderCallback closure (which depends on per-paint `bounds`
    // and per-frame animation values) would be flagged with a correction
    // message that is impossible to satisfy.
    final AstNode? parent = node.parent;
    if (parent is NamedArgument) {
      final String argName = parent.name.lexeme;

      // Gate 1: paint-time callbacks (e.g. shaderCallback)
      if (_paintTimeCallbackNames.contains(argName)) {
        return;
      }

      // Gate 2: `builder:` closures on animation widgets — these re-run
      // every frame with animation-dependent values, so the gradient must
      // be constructed inside the closure.
      if (argName == 'builder' && _isAnimationBuilderArg(parent)) {
        return;
      }
    }
    super.visitFunctionExpression(node);
  }

  /// Checks whether a `builder:` [NamedArgument] belongs to a constructor
  /// call for a known animation builder widget.
  ///
  /// Handles both [InstanceCreationExpression] (resolved / `const` / `new`)
  /// and [MethodInvocation] (how the parser represents implicit-`new`
  /// constructor calls before type resolution).
  static bool _isAnimationBuilderArg(NamedArgument namedExpr) {
    // Walk up: NamedArgument → ArgumentList → constructor/call
    final AstNode? argList = namedExpr.parent;
    if (argList is! ArgumentList) return false;
    final AstNode? call = argList.parent;

    // Resolved constructor or explicit `const`/`new`
    if (call is InstanceCreationExpression) {
      final String typeName =
          call.constructorName.type.element?.name ??
          call.constructorName.type.name.lexeme;
      return kAnimatedRebuilders.contains(typeName);
    }

    // Unresolved implicit-new: the Dart parser emits MethodInvocation for
    // `Foo(...)` when it can't resolve `Foo` as a type at parse time. Both
    // branches are needed because custom_lint provides resolved analysis
    // (InstanceCreationExpression) while parseString-based tests don't.
    if (call is MethodInvocation) {
      return kAnimatedRebuilders.contains(call.methodName.name);
    }

    return false;
  }

  // Parameters that are also available at the build() method level, so
  // referencing them does not prove the gradient depends on closure-unique
  // data. Excluded from the closure-parameter-reference heuristic.
  static const Set<String> _standardBuilderParams = <String>{
    'context',
    'child',
    '_',
  };

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String typeName =
        node.constructorName.type.element?.name ??
        node.constructorName.type.name.lexeme;

    if (gradientTypes.contains(typeName)) {
      // Skip const gradients — they're properly reused
      if (node.keyword?.lexeme != 'const' &&
          !_gradientDependsOnClosureParams(node)) {
        reporter.atNode(node);
      }
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Implicit constructor calls may appear as method invocations
    final String methodName = node.methodName.name;
    if (gradientTypes.contains(methodName) &&
        !_gradientDependsOnClosureParams(node)) {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }

  /// Gate 3: checks whether a gradient's arguments reference a parameter
  /// unique to the enclosing `builder:` closure.
  ///
  /// If the gradient depends on closure-unique data (e.g. the `value`
  /// parameter of `TweenAnimationBuilder.builder`), it can't be hoisted
  /// to a field — the rule's correction message is impossible to satisfy.
  /// This gate is widget-name-independent: it catches custom animation
  /// builders that aren't in [kAnimatedRebuilders].
  static bool _gradientDependsOnClosureParams(AstNode gradientNode) {
    // Walk up to find the nearest enclosing builder: closure
    final FunctionExpression? closure = _findBuilderClosure(gradientNode);
    if (closure == null) return false;

    // Collect parameter names unique to the closure (not available at
    // build-method level)
    final Set<String> uniqueParams = _closureUniqueParams(closure);
    if (uniqueParams.isEmpty) return false;

    // Check if any gradient argument references those parameters
    final _ParamRefChecker checker = _ParamRefChecker(uniqueParams);
    gradientNode.visitChildren(checker);
    return checker.found;
  }

  /// Walks up the AST to find the nearest [FunctionExpression] that is
  /// passed as a `builder:` named argument.
  static FunctionExpression? _findBuilderClosure(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionExpression) {
        final AstNode? parent = current.parent;
        if (parent is NamedArgument && parent.name.lexeme == 'builder') {
          return current;
        }
      }
      current = current.parent;
    }
    return null;
  }

  /// Returns the parameter names of [closure] that are NOT standard builder
  /// params (context, child, _).
  static Set<String> _closureUniqueParams(FunctionExpression closure) {
    final NodeList<FormalParameter>? params = closure.parameters?.parameters;
    if (params == null) return const <String>{};

    final Set<String> unique = <String>{};
    for (final FormalParameter param in params) {
      final String? name = param.name?.lexeme;
      if (name != null && !_standardBuilderParams.contains(name)) {
        unique.add(name);
      }
    }
    return unique;
  }
}

/// Walks an AST subtree looking for [SimpleIdentifier] nodes whose name
/// matches one of the target parameter names.
class _ParamRefChecker extends RecursiveAstVisitor<void> {
  _ParamRefChecker(this._paramNames);

  final Set<String> _paramNames;

  /// Whether any matching identifier was found.
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_paramNames.contains(node.name)) {
      found = true;
    }
    // No short-circuit needed: gradient argument subtrees are small (a few
    // nodes), so the overhead of continuing after a match is negligible.
  }
}

/// Warns when showDialog is called inside build().
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: dialog_in_build, no_show_dialog_in_build, infinite_dialog_loop
///
/// Calling showDialog in build() causes infinite dialog loops because
/// build() is called repeatedly and each call opens a new dialog.
///
/// **BAD:**
/// ```dart
/// @override
/// Widget build(BuildContext context) {
///   if (hasError) {
///     showDialog(...); // Opens infinite dialogs!
///   }
///   return Container();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void _showErrorDialog() {
///   showDialog(...);
/// }
///
/// @override
/// Widget build(BuildContext context) {
///   return ElevatedButton(
///     onPressed: hasError ? _showErrorDialog : null,
///     child: Text('Check'),
///   );
/// }
/// ```
class AvoidDialogInBuildRule extends SaropaLintRule {
  AvoidDialogInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_dialog_in_build',
    '[avoid_dialog_in_build] Calling showDialog (or similar) inside build() will cause your app to enter an infinite loop, repeatedly showing dialogs and freezing the UI. This results in a poor user experience and may crash the app. {v2}',
    correctionMessage:
        'Move all dialog calls out of build() and into event handlers (e.g., onPressed) or lifecycle methods (e.g., initState) to prevent infinite loops and keep your app responsive.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _dialogMethods = <String>{
    'showDialog',
    'showModalBottomSheet',
    'showBottomSheet',
    'showCupertinoDialog',
    'showCupertinoModalPopup',
    'showGeneralDialog',
    'showMenu',
    'showTimePicker',
    'showDatePicker',
    'showDateRangePicker',
    'showSearch',
    'showLicensePage',
    'showAboutDialog',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      final String? returnType = node.returnType?.toSource();
      if (returnType != 'Widget') return;

      node.body.visitChildren(_DialogVisitor(reporter, code, _dialogMethods));
    });
  }
}

class _DialogVisitor extends RecursiveAstVisitor<void> {
  _DialogVisitor(this.reporter, this.code, this.dialogMethods);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final Set<String> dialogMethods;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Skip if inside a callback (onPressed, onTap, etc.)
    if (_isInsideCallback(node)) {
      super.visitMethodInvocation(node);
      return;
    }

    if (dialogMethods.contains(node.methodName.name)) {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }

  bool _isInsideCallback(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionExpression) {
        // Check if this is a callback parameter
        final parent = current.parent;
        if (parent is NamedArgument) {
          final String name = parent.name.lexeme;
          if (_callbackNames.contains(name)) {
            return true;
          }
        }
        if (parent is ArgumentList) {
          return true;
        }
      }
      current = current.parent;
    }
    return false;
  }

  static const Set<String> _callbackNames = <String>{
    'onPressed',
    'onTap',
    'onLongPress',
    'onDoubleTap',
    'onChanged',
    'onSubmitted',
    'onComplete',
    'onDismissed',
    'builder',
    'itemBuilder',
  };
}

/// Warns when showSnackBar is called inside build().
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: snackbar_in_build, no_snackbar_in_build, repeated_snackbar
///
/// Calling showSnackBar in build() causes repeated snackbars on every
/// rebuild, flooding the snackbar queue.
///
/// **BAD:**
/// ```dart
/// @override
/// Widget build(BuildContext context) {
///   if (hasError) {
///     ScaffoldMessenger.of(context).showSnackBar(...);
///   }
///   return Container();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void _showError() {
///   ScaffoldMessenger.of(context).showSnackBar(...);
/// }
///
/// @override
/// Widget build(BuildContext context) {
///   return ElevatedButton(
///     onPressed: _showError,
///     child: Text('Show Error'),
///   );
/// }
/// ```
class AvoidSnackbarInBuildRule extends SaropaLintRule {
  AvoidSnackbarInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_snackbar_in_build',
    '[avoid_snackbar_in_build] Calling showSnackBar inside build() causes a snackbar to be shown on every rebuild, flooding the user with duplicate messages and overwhelming the snackbar queue. This leads to poor user experience, lost context, and can make the app feel buggy or unresponsive. It may also result in app store rejection for UX violations and negative user reviews due to notification spam. {v3}',
    correctionMessage:
        'Move all snackbar calls out of build() and into event handlers (e.g., onPressed) or lifecycle methods (e.g., initState). Ensure snackbars are only shown in response to user actions or specific events. Audit your codebase for accidental snackbar triggers in build() and add tests to verify correct notification behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      final String? returnType = node.returnType?.toSource();
      if (returnType != 'Widget') return;

      node.body.visitChildren(_SnackbarVisitor(reporter, code));
    });
  }
}

class _SnackbarVisitor extends RecursiveAstVisitor<void> {
  _SnackbarVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Skip if inside a callback
    if (_isInsideCallback(node)) {
      super.visitMethodInvocation(node);
      return;
    }

    if (node.methodName.name == 'showSnackBar') {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }

  bool _isInsideCallback(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionExpression) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when analytics calls are made inside build().
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: analytics_in_build, no_tracking_in_build, duplicate_analytics_events
///
/// Analytics calls in build() fire on every rebuild, causing duplicate
/// events and inaccurate tracking data.
///
/// **BAD:**
/// ```dart
/// @override
/// Widget build(BuildContext context) {
///   analytics.logEvent('page_view'); // Fires repeatedly!
///   return Container();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   analytics.logEvent('page_view');
/// }
/// ```
class AvoidAnalyticsInBuildRule extends SaropaLintRule {
  AvoidAnalyticsInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_analytics_in_build',
    '[avoid_analytics_in_build] Analytics calls inside build() are triggered on every rebuild, resulting in duplicate events, inaccurate tracking data, degraded app performance, and inflated backend costs. This can skew business metrics, produce misleading dashboards, and make it difficult to analyze real user behavior. Persistent analytics spam may also trigger rate limits or data quality flags in analytics platforms. {v3}',
    correctionMessage:
        'Move analytics calls to initState(), event handlers, or lifecycle methods triggered once per user action or screen view. Audit analytics logic for duplicate events and add tests to verify correct event tracking. Document analytics integration for maintainability.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _analyticsMethods = <String>{
    'logEvent',
    'logScreenView',
    'trackEvent',
    'track',
    'logPageView',
    'setCurrentScreen',
    'setUserProperty',
    'logLogin',
    'logPurchase',
    'logShare',
    'logSearch',
    'logSelectContent',
    'logSignUp',
    'logBeginCheckout',
    'logViewItem',
    'logAddToCart',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      final String? returnType = node.returnType?.toSource();
      if (returnType != 'Widget') return;

      node.body.visitChildren(
        _AnalyticsVisitor(reporter, code, _analyticsMethods),
      );
    });
  }
}

class _AnalyticsVisitor extends RecursiveAstVisitor<void> {
  _AnalyticsVisitor(this.reporter, this.code, this.analyticsMethods);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final Set<String> analyticsMethods;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Skip if inside a callback
    if (_isInsideCallback(node)) {
      super.visitMethodInvocation(node);
      return;
    }

    if (analyticsMethods.contains(node.methodName.name)) {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }

  bool _isInsideCallback(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionExpression) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when jsonEncode is called inside build().
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: json_in_build, no_json_encode_in_build, expensive_build_operation
///
/// JSON encoding is expensive. Doing it in build() causes performance issues
/// because build() is called frequently (60fps during animations).
///
/// **BAD:**
/// ```dart
/// @override
/// Widget build(BuildContext context) {
///   final json = jsonEncode(largeObject); // Expensive!
///   return Text(json);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// String? _cachedJson;
///
/// @override
/// void initState() {
///   super.initState();
///   _cachedJson = jsonEncode(largeObject);
/// }
///
/// @override
/// Widget build(BuildContext context) {
///   return Text(_cachedJson ?? '');
/// }
/// ```
class AvoidJsonEncodeInBuildRule extends SaropaLintRule {
  AvoidJsonEncodeInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_json_encode_in_build',
    '[avoid_json_encode_in_build] jsonEncode in build() is expensive and causes jank. JSON encoding is expensive. Doing it in build() causes performance issues because build() is called frequently (60fps during animations). {v2}',
    correctionMessage:
        'Cache JSON encoding result outside of build(). Use DevTools widget inspector to verify that rebuild counts decrease.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      final String? returnType = node.returnType?.toSource();
      if (returnType != 'Widget') return;

      node.body.visitChildren(_JsonEncodeVisitor(reporter, code));
    });
  }
}

class _JsonEncodeVisitor extends RecursiveAstVisitor<void> {
  _JsonEncodeVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'jsonEncode' ||
        node.methodName.name == 'json.encode') {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    final String source = node.function.toSource();
    if (source == 'jsonEncode') {
      reporter.atNode(node);
    }
    super.visitFunctionExpressionInvocation(node);
  }
}

/// Warns when Canvas operations are used outside of CustomPainter.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: canvas_in_build, no_canvas_in_build, use_custom_painter
///
/// Canvas operations should only be in CustomPainter.paint(), not in
/// build methods or other locations.
///
/// **BAD:**
/// ```dart
/// @override
/// Widget build(BuildContext context) {
///   final canvas = Canvas(recorder);
///   canvas.drawRect(...); // Wrong place!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class MyPainter extends CustomPainter {
///   @override
///   void paint(Canvas canvas, Size size) {
///     canvas.drawRect(...);
///   }
/// }
/// ```
class AvoidCanvasInBuildRule extends SaropaLintRule {
  AvoidCanvasInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_canvas_operations_in_build',
    '[avoid_canvas_operations_in_build] Canvas operations (drawing, painting) should only be performed in CustomPainter.paint(), not in build() or other widget methods. Doing this in build() can cause severe performance issues, unpredictable rendering, visual glitches, and broken platform optimizations. This may result in app store rejection for poor graphics handling and negative user feedback due to laggy or broken UI. {v3}',
    correctionMessage:
        'Move all canvas operations to a CustomPainter subclass and override the paint() method. Trigger repaints using setState or notifier patterns, not by calling canvas methods in build(). Audit your codebase for accidental canvas calls in build() and add tests for rendering correctness.',
    severity: DiagnosticSeverity.WARNING,
  );

  static final List<RegExp> _canvasInBuildPatterns = <RegExp>[
    RegExp(r'\bCanvas\s*\('),
    RegExp(r'\.drawRect\s*\('),
    RegExp(r'\.drawCircle\s*\('),
    RegExp(r'\.drawPath\s*\('),
    RegExp(r'\.drawLine\s*\('),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      final String? returnType = node.returnType?.toSource();
      if (returnType != 'Widget') return;

      final String bodySource = node.body.toSource();
      if (_canvasInBuildPatterns.any((re) => re.hasMatch(bodySource))) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when hardcoded feature flags (if true/false) are used.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: literal_boolean_condition, if_true_if_false, dead_code_condition
///
/// Hardcoded conditions like `if (true)` or `if (false)` suggest
/// incomplete feature flag implementation or dead code.
///
/// **BAD:**
/// ```dart
/// if (true) {
///   // This always runs - is this intentional?
///   showNewFeature();
/// }
///
/// if (false) {
///   // Dead code - remove or use proper feature flag
///   showOldFeature();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// if (FeatureFlags.newFeatureEnabled) {
///   showNewFeature();
/// }
/// ```
class AvoidHardcodedFeatureFlagsRule extends SaropaLintRule {
  AvoidHardcodedFeatureFlagsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_hardcoded_feature_flags',
    '[avoid_hardcoded_feature_flags] Hardcoded if(true)/if(false) suggests incomplete feature flag. Hardcoded conditions like if (true) or if (false) suggest incomplete feature flag implementation or dead code. {v2}',
    correctionMessage:
        'Use a proper feature flag system or remove dead code. Use DevTools widget inspector to verify that rebuild counts decrease.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      final Expression condition = node.expression;
      if (condition is BooleanLiteral) {
        reporter.atNode(condition);
      }
    });
  }
}

/// Warns when multiple setState calls are made in the same execution scope.
///
/// Since: v2.0.0 | Updated: v13.12.2 | Rule version: v4
///
/// Alias: combine_setstate, multiple_setstate, batch_setstate
///
/// Multiple setState calls on one straight-line path cause multiple rebuilds.
/// Combine them for better performance. setState calls in separate closures
/// (e.g. two buttons' onPressed handlers) run on different events and cannot
/// be merged, so they are not flagged. setState calls in mutually-exclusive
/// branches (if/else arms, switch cases, try body vs. catch) can never both
/// run in a single pass, so they are not flagged either.
///
/// **BAD:**
/// ```dart
/// void updateData() {
///   setState(() { _name = 'John'; });
///   setState(() { _age = 30; });
///   setState(() { _email = 'j@e.com'; });
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void updateData() {
///   setState(() {
///     _name = 'John';
///     _age = 30;
///     _email = 'j@e.com';
///   });
/// }
///
/// // Separate closures - cannot be merged, not flagged:
/// Widget buildButtons() {
///   return Column(children: <Widget>[
///     ElevatedButton(onPressed: () => setState(() => _a = false), child: a),
///     ElevatedButton(onPressed: () => setState(() => _b = false), child: b),
///   ]);
/// }
/// ```
class PreferSingleSetStateRule extends SaropaLintRule {
  PreferSingleSetStateRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_single_setstate',
    '[prefer_single_setstate] Multiple setState calls cause unnecessary rebuilds. Two or more setState calls are made on the same straight-line execution path. This increases build() cost, causing unnecessary widget rebuilds that degrade scroll performance. setState calls in separate closures (e.g. distinct onPressed handlers) or in mutually-exclusive branches (if/else arms, switch cases, try/catch) are not flagged because they can never both run in a single pass and cannot be merged. {v4}',
    correctionMessage:
        'Combine setState calls into a single call. Use DevTools widget inspector to verify that rebuild counts decrease.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Skip build methods - this rule is for other methods
      if (node.name.lexeme == 'build') return;

      final MethodInvocation? firstMergeable = _findMergeableSetState(
        node.body,
      );
      if (firstMergeable != null) {
        reporter.atNode(firstMergeable, code);
      }
    });
  }

  /// Exposed for unit tests: the mergeable-setState scan for one method [body].
  /// Pure-AST segment analysis (no resolved types), verifiable on `parseString`
  /// ASTs. Returns non-null when two setState calls would be reported as
  /// mergeable.
  @visibleForTesting
  static MethodInvocation? findMergeableSetStateForTesting(AstNode body) =>
      _findMergeableSetState(body);
}

/// Returns the first setState call that shares a synchronous straight-line
/// segment with another setState (and is therefore mergeable), or null.
///
/// Each closure and each mutually-exclusive control-flow branch (if/else arms,
/// switch cases, try body vs. catch vs. finally) is analyzed as its own scope:
/// two setState calls that can never both run in a single pass are never
/// counted together. Within a scope an `await` ends the current segment —
/// calls on opposite sides of a suspension fire in different frames (the
/// loading-state idiom: `setState(busy=true); await …; setState(busy=false)`)
/// and cannot be combined. Only ≥2 setState calls in one synchronous segment
/// are reported.
MethodInvocation? _findMergeableSetState(AstNode methodBody) {
  final List<AstNode> scopes = <AstNode>[methodBody];

  while (scopes.isNotEmpty) {
    final AstNode scope = scopes.removeLast();
    final MethodInvocation? hit = _scanScopeSegments(scope, scopes.add);
    if (hit != null) return hit;
  }
  return null;
}

/// Walks the statements of [scope] in order, accumulating setState calls into
/// the current straight-line segment. An `await` resets the segment; a branch
/// or closure is handed to [defer] to be scanned as its own scope. Returns the
/// first setState of the first segment that reaches two calls, else null.
MethodInvocation? _scanScopeSegments(
  AstNode scope,
  void Function(AstNode) defer,
) {
  int count = 0;
  MethodInvocation? firstInSegment;

  for (final Statement statement in _statementsOf(scope)) {
    final _StatementScan scan = _StatementScan();
    statement.accept(_SegmentVisitor(scan, defer));

    if (scan.firstSetState != null) {
      firstInSegment ??= scan.firstSetState;
      count += scan.setStateCount;
      if (count >= 2) return firstInSegment;
    }

    // An await suspends execution: later setState calls land in a different
    // frame and can no longer merge with calls before the suspension.
    if (scan.hasAwait) {
      count = 0;
      firstInSegment = null;
    }
  }
  return null;
}

/// Flattens [scope] to the ordered statement list whose segments are counted.
/// Closures and branch bodies arrive here (via the worklist) as their own
/// scopes; an expression-bodied function holds at most one setState and so
/// needs no segment analysis.
List<Statement> _statementsOf(AstNode scope) {
  if (scope is BlockFunctionBody) return scope.block.statements;
  if (scope is FunctionExpression) return _statementsOf(scope.body);
  if (scope is Block) return scope.statements;
  if (scope is SwitchMember) return scope.statements;
  if (scope is Statement) return <Statement>[scope];
  return const <Statement>[];
}

/// Accumulator for a single statement's scan: how many setState calls it makes
/// on its own straight-line path, the first of them, and whether it suspends.
class _StatementScan {
  int setStateCount = 0;
  MethodInvocation? firstSetState;
  bool hasAwait = false;
}

class _SegmentVisitor extends RecursiveAstVisitor<void> {
  _SegmentVisitor(this.result, this.defer);

  final _StatementScan result;

  /// Hands a separate execution scope (a closure, or a mutually-exclusive
  /// control-flow branch) back to the worklist so its setState calls are
  /// counted on their own instead of merged into the current segment.
  final void Function(AstNode) defer;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'setState') {
      result.setStateCount++;
      result.firstSetState ??= node;
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitAwaitExpression(AwaitExpression node) {
    // Marks this statement as a segment boundary for the enclosing scope.
    result.hasAwait = true;
    super.visitAwaitExpression(node);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Distinct execution scope (e.g. an onPressed handler): defer rather than
    // merging its setState calls — or its awaits — into the current segment.
    defer(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    // The then/else arms are mutually exclusive: at most one runs per pass, so
    // a setState in one arm can never merge with one in the other arm or with
    // surrounding straight-line code. The condition stays on the current path.
    node.expression.accept(this);
    defer(node.thenStatement);
    final Statement? elseStatement = node.elseStatement;
    if (elseStatement != null) {
      defer(elseStatement);
    }
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    // Each case/default body is a distinct, mutually-exclusive path; setState
    // calls in different cases never both run. Sequential setState calls WITHIN
    // one case are still counted together (that case becomes its own scope).
    node.expression.accept(this);
    for (final SwitchMember member in node.members) {
      defer(member);
    }
  }

  @override
  void visitForStatement(ForStatement node) {
    // The loop body runs an indeterminate number of times and commonly awaits
    // per iteration: a setState inside it lands in a different frame from any
    // setState OUTSIDE the loop, so it must not merge with them. Scan the body
    // as its own scope (two consecutive setState calls inside one iteration,
    // with no await between them, still merge there).
    node.forLoopParts.accept(this);
    defer(node.body);
  }

  @override
  void visitWhileStatement(WhileStatement node) {
    node.condition.accept(this);
    defer(node.body);
  }

  @override
  void visitDoStatement(DoStatement node) {
    node.condition.accept(this);
    defer(node.body);
  }

  @override
  void visitForElement(ForElement node) {
    // Collection-for inside a build list — same reasoning as a loop statement.
    defer(node.body);
  }

  @override
  void visitTryStatement(TryStatement node) {
    // The try body, each catch block, and finally run on separate segments: a
    // throw diverts the success path into catch, so success and error setState
    // calls can never both execute. (finally runs on every path; counting it
    // separately only under-reports and never yields a false positive.)
    defer(node.body);
    for (final CatchClause clause in node.catchClauses) {
      defer(clause.body);
    }
    final Block? finallyBlock = node.finallyBlock;
    if (finallyBlock != null) {
      defer(finallyBlock);
    }
  }
}

/// Warns when Isolate.run is used for simple computations.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: use_compute, isolate_run_overhead, prefer_compute_function
///
/// For simple, quick operations, the overhead of spawning an isolate
/// is greater than running inline. Use compute() for heavy work.
///
/// **BAD:**
/// ```dart
/// final result = await Isolate.run(() => a + b); // Too simple
/// ```
///
/// **GOOD:**
/// ```dart
/// final result = a + b; // Simple math - no isolate needed
///
/// // For heavy computation:
/// final result = await compute(parseJson, jsonString);
/// ```
class PreferComputeOverIsolateRunRule extends SaropaLintRule {
  PreferComputeOverIsolateRunRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_compute_over_isolate_run',
    '[prefer_compute_over_isolate_run] Use compute() instead of Isolate.run(). For simple, quick operations, the overhead of spawning an isolate is greater than running inline. Use compute() for heavy work. {v2}',
    correctionMessage:
        'compute() provides better error handling and typing. Use DevTools widget inspector to verify that rebuild counts decrease.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'run') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'Isolate') return;

      reporter.atNode(node);
    });
  }
}

/// Warns when List.generate is used in widget children.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: no_list_generate_in_children, collection_for_children, prefer_collection_for
///
/// For building widget lists, prefer for-in collection or spread
/// for better readability and performance.
///
/// **BAD:**
/// ```dart
/// Column(
///   children: List.generate(items.length, (i) => Text(items[i])),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Column(
///   children: [for (final item in items) Text(item)],
/// )
/// // Or:
/// Column(
///   children: items.map((item) => Text(item)).toList(),
/// )
/// ```
class PreferForLoopInChildrenRule extends SaropaLintRule {
  PreferForLoopInChildrenRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_for_loop_in_children',
    '[prefer_for_loop_in_children] Prefer collection-for over List.generate in children. For building widget lists, prefer for-in collection or spread to improve readability and performance. {v2}',
    correctionMessage:
        'Use [for (final item in items) Widget(item)]. Use DevTools widget inspector to verify that rebuild counts decrease.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'generate') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'List') return;

      // Check if inside a children argument
      AstNode? current = node.parent;
      while (current != null) {
        if (current is NamedArgument && current.name.lexeme == 'children') {
          reporter.atNode(node);
          return;
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when a widget and its direct child could be one Container.
///
/// Since: v4.1.3 | Updated: v17.14.2 | Rule version: v3
///
/// Alias: combine_decoration_widgets, nested_padding_decoratedbox, use_container
///
/// Reports a parent/child pair of Padding, DecoratedBox, SizedBox, ColoredBox,
/// Align, or Center only when one Container reproduces it with identical layout
/// and paint. Container nests, outermost first: margin, constraints,
/// foregroundDecoration, decoration, color, padding, alignment, child.
///
/// Not reported: pairs in any other order (e.g. Align > SizedBox), color with
/// decoration, Align size factors, a DecoratedBox whose decoration may add
/// padding (a border or a non-inline BoxDecoration), a keyed inner widget, or a
/// possibly childless pair whose size is not fixed in both dimensions.
///
/// **BAD:**
/// ```dart
/// Padding(
///   padding: EdgeInsets.all(8), // becomes `margin`
///   child: DecoratedBox(
///     decoration: BoxDecoration(color: Colors.red),
///     child: SizedBox(width: 100, height: 100, child: child),
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Container(
///   margin: EdgeInsets.all(8),
///   decoration: BoxDecoration(color: Colors.red),
///   child: SizedBox(width: 100, height: 100, child: child),
/// )
///
/// // Also fine: Container cannot put alignment outside a fixed size.
/// Align(child: SizedBox(width: 100, child: child))
/// ```
class PreferContainerRule extends SaropaLintRule {
  PreferContainerRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  // Uses .constructorName.type.element for type resolution.
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_single_container',
    '[prefer_single_container] This widget and its child could be a single Container. Their nesting order and arguments match Container layers, so the extra level of nesting adds verbosity without changing layout or paint. {v3}',
    correctionMessage:
        'Replace both widgets with one Container, mapping them to margin, padding, color, decoration, alignment, or size.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      // Only a direct constructor call as `child` forms a mergeable pair.
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument || arg.name.lexeme != 'child') continue;
        final Expression child = arg.argumentExpression;
        // Order and argument checks live in the helper; mere co-occurrence of
        // two related widgets caused false positives (Align > SizedBox).
        if (child is InstanceCreationExpression &&
            canMergeIntoContainer(node, child)) {
          // Highlight just the outer constructor, not the whole subtree.
          reporter.atNode(node.constructorName);
        }
      }
    });
  }
}
