// ignore_for_file: depend_on_referenced_packages

/// Lifecycle rules for Flutter applications.
///
/// These rules ensure proper handling of app lifecycle states, including
/// pausing background work and refreshing data when the app resumes.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../../saropa_lint_rule.dart';
import '../../target_matcher_utils.dart';

/// Warns when Timer or periodic work runs without AppLifecycleState check.
///
/// Since: v2.1.0 | Updated: v14.5.10 | Rule version: v3
///
/// Timers and periodic callbacks should pause when the app is backgrounded
/// to save battery and avoid unexpected behavior — OR the field they are
/// assigned to must be canceled/closed in dispose(), which is independently
/// sufficient for a foreground-only ticker torn down with the widget.
///
/// **BAD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   Timer? _timer;
///
///   @override
///   void initState() {
///     super.initState();
///     _timer = Timer.periodic(Duration(seconds: 1), (_) => refresh());
///   }
///   // No dispose() cancellation and no lifecycle observer.
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyState extends State<MyWidget> with WidgetsBindingObserver {
///   Timer? _timer;
///
///   @override
///   void didChangeAppLifecycleState(AppLifecycleState state) {
///     if (state == AppLifecycleState.paused) {
///       _timer?.cancel();
///     } else if (state == AppLifecycleState.resumed) {
///       _startTimer();
///     }
///   }
/// }
/// ```
///
/// **Also Good:** foreground-only ticker, canceled in dispose():
/// ```dart
/// class _MyState extends State<MyWidget> {
///   Timer? _timer;
///   @override
///   void initState() {
///     super.initState();
///     _timer = Timer.periodic(Duration(seconds: 1), (_) => setState(() {}));
///   }
///   @override
///   void dispose() {
///     _timer?.cancel();
///     super.dispose();
///   }
/// }
/// ```
class AvoidWorkInPausedStateRule extends SaropaLintRule {
  AvoidWorkInPausedStateRule() : super(code: _code);

  /// Battery drain and unexpected behavior in background.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_work_in_paused_state',
    '[avoid_work_in_paused_state] Timer.periodic or Stream.periodic without lifecycle handling or a matching dispose() cancellation. Will run when app is backgrounded. Timers and periodic callbacks should pause when the app is backgrounded to save battery, or be canceled/closed in dispose() if they are a foreground-only ticker. {v3}',
    correctionMessage:
        'Add WidgetsBindingObserver and pause timer in didChangeAppLifecycleState, or cancel/close the field in dispose() if the app-lifecycle state does not matter for this work.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((node) {
      // Check for Timer.periodic
      final target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Timer') {
        return;
      }

      if (node.methodName.name != 'periodic') {
        return;
      }

      // Find enclosing class
      AstNode? current = node.parent;
      ClassDeclaration? enclosingClass;

      while (current != null) {
        if (current is ClassDeclaration) {
          enclosingClass = current;
          break;
        }
        current = current.parent;
      }

      if (enclosingClass == null) {
        return;
      }

      // Check if class has WidgetsBindingObserver
      final classSource = enclosingClass.toSource();
      if (classSource.contains('WidgetsBindingObserver') &&
          classSource.contains('didChangeAppLifecycleState')) {
        return;
      }

      // "Canceled in dispose()" is independently sufficient: a Timer.periodic
      // torn down alongside the widget doesn't also need to pause/resume.
      // See plans/history/2026.08/2026.08.15/require_app_lifecycle_handling_false_positive_dispose_cancels_timer.md
      if (isBackgroundWorkCanceledInDispose(node, enclosingClass)) return;

      reporter.atNode(node);
    });

    // Also check Stream.periodic
    context.addInstanceCreationExpression((node) {
      final typeName = node.constructorName.type.name.lexeme;
      final constructorName = node.constructorName.name?.name;

      if (typeName != 'Stream' || constructorName != 'periodic') {
        return;
      }

      // Find enclosing class
      AstNode? current = node.parent;
      ClassDeclaration? enclosingClass;

      while (current != null) {
        if (current is ClassDeclaration) {
          enclosingClass = current;
          break;
        }
        current = current.parent;
      }

      if (enclosingClass == null) {
        return;
      }

      // Check if class has WidgetsBindingObserver
      final classSource = enclosingClass.toSource();
      if (classSource.contains('WidgetsBindingObserver') &&
          classSource.contains('didChangeAppLifecycleState')) {
        return;
      }

      if (isBackgroundWorkCanceledInDispose(node, enclosingClass)) return;

      reporter.atNode(node);
    });
  }
}

/// Warns when WidgetsBindingObserver doesn't handle resumed state.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// When app returns from background, data may be stale and should be
/// refreshed. Missing resumed handling leads to outdated UI.
///
/// **BAD:**
/// ```dart
/// class _MyState extends State<MyWidget> with WidgetsBindingObserver {
///   @override
///   void didChangeAppLifecycleState(AppLifecycleState state) {
///     if (state == AppLifecycleState.paused) {
///       saveData();
///     }
///     // Missing resumed handling!
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyState extends State<MyWidget> with WidgetsBindingObserver {
///   @override
///   void didChangeAppLifecycleState(AppLifecycleState state) {
///     if (state == AppLifecycleState.paused) {
///       saveData();
///     } else if (state == AppLifecycleState.resumed) {
///       refreshData();
///     }
///   }
/// }
/// ```
class RequireResumeStateRefreshRule extends SaropaLintRule {
  RequireResumeStateRefreshRule() : super(code: _code);

  /// Stale data after returning from background.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'require_resume_state_refresh',
    '[require_resume_state_refresh] App handles paused state but not resumed, leaving UI stale after returning from background. When app returns from background, data may be stale and must be refreshed. Missing resumed handling leads to outdated UI. {v2}',
    correctionMessage:
        'Handle AppLifecycleState.resumed to refresh data when app returns to foreground.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((node) {
      if (node.name.lexeme != 'didChangeAppLifecycleState') {
        return;
      }

      final methodSource = node.toSource();

      // Check if it handles paused
      final handlesPaused =
          methodSource.contains('AppLifecycleState.paused') ||
          methodSource.contains('.paused');

      if (!handlesPaused) {
        return;
      }

      // Check if it handles resumed
      final handlesResumed =
          methodSource.contains('AppLifecycleState.resumed') ||
          methodSource.contains('.resumed');

      if (!handlesResumed) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when didUpdateWidget doesn't compare oldWidget.
///
/// Since: v2.3.10 | Updated: v17.15.1 | Rule version: v4
///
/// Comparing a `widget.` property with a mutable State field that caches it
/// also counts as a change check.
///
/// Alias: did_update_widget_compare, compare_old_widget
///
/// didUpdateWidget receives the old widget for comparison. Without comparing
/// oldWidget to widget, you might trigger unnecessary updates.
///
/// **BAD:**
/// ```dart
/// @override
/// void didUpdateWidget(MyWidget oldWidget) {
///   super.didUpdateWidget(oldWidget);
///   _updateState(); // Always updates, even if nothing changed
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// @override
/// void didUpdateWidget(MyWidget oldWidget) {
///   super.didUpdateWidget(oldWidget);
///   if (oldWidget.value != widget.value) {
///     _updateState(); // Only updates when value changed
///   }
/// }
/// ```
class RequireDidUpdateWidgetCheckRule extends SaropaLintRule {
  RequireDidUpdateWidgetCheckRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_did_update_widget_check',
    '[require_did_update_widget_check] didUpdateWidget triggers updates without checking if properties changed, causing unnecessary rebuilds. didUpdateWidget receives the old widget for comparison. Without comparing oldWidget to widget, you might trigger unnecessary updates. {v4}',
    correctionMessage:
        'Compare properties using operators (oldWidget.x != widget.x) or functions (listEquals, setEquals, mapEquals) before updating state.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'didUpdateWidget') return;

      final FunctionBody body = node.body;
      if (body is EmptyFunctionBody) return;

      // Get the actual parameter name (usually 'oldWidget' but could vary)
      final NodeList<FormalParameter>? params = node.parameters?.parameters;
      if (params == null || params.isEmpty) return;

      String paramName = 'oldWidget';
      final FormalParameter firstParam = params.first;
      if (firstParam is RegularFormalParameter) {
        paramName = firstParam.name?.lexeme ?? 'oldWidget';
      }

      final String bodySource = body.toSource();

      // Strip super.didUpdateWidget(paramName) and check if paramName
      // is still referenced anywhere in the body. This catches operator-based
      // comparisons (!=, ==) and function-based comparisons (listEquals,
      // setEquals, mapEquals, identical) without maintaining a regex.
      final RegExp superCallPattern = RegExp(
        r'super\s*\.\s*didUpdateWidget\s*\(\s*' +
            RegExp.escape(paramName) +
            r'\s*\)',
      );
      final String bodyWithoutSuper = bodySource.replaceAll(
        superCallPattern,
        '',
      );

      if (!bodyWithoutSuper.contains(paramName) &&
          !_comparesWidgetToCache(node)) {
        reporter.atNode(node);
      }
    });
  }

  /// True when [method] compares a `widget.` property with a mutable instance
  /// field of its class. A State that caches the value it last used detects
  /// changes that way without ever reading the old widget.
  static bool _comparesWidgetToCache(MethodDeclaration method) {
    final ClassDeclaration? owner = method
        .thisOrAncestorOfType<ClassDeclaration>();
    if (owner == null) return false;
    // Only a reassignable instance field can be a cache; comparing with a
    // constant or static value says nothing about whether the widget changed.
    final Set<String> caches = <String>{
      for (final ClassMember member in owner.bodyMembers)
        if (member is FieldDeclaration &&
            !member.isStatic &&
            !member.fields.isFinal &&
            !member.fields.isConst)
          for (final VariableDeclaration v in member.fields.variables)
            v.name.lexeme,
    };
    if (caches.isEmpty) return false;
    final _WidgetCacheComparisonFinder finder = _WidgetCacheComparisonFinder(
      caches,
    );
    method.body.accept(finder);
    return finder.found;
  }
}

/// Finds `widget.x != _cached` (or `identical`/`listEquals`/`setEquals`/
/// `mapEquals` over the same two shapes).
class _WidgetCacheComparisonFinder extends RecursiveAstVisitor<void> {
  _WidgetCacheComparisonFinder(this.caches);

  /// Names of the fields that may serve as a cache.
  final Set<String> caches;
  bool found = false;

  /// Equality helpers whose two arguments are compared like `==` operands.
  static const Set<String> _equalityFunctions = <String>{
    'identical',
    'listEquals',
    'setEquals',
    'mapEquals',
  };

  /// True for `widget.x` (either AST shape): the new configuration value.
  static bool _isWidgetProperty(AstNode expr) {
    if (expr is PrefixedIdentifier) return expr.prefix.name == 'widget';
    return expr is PropertyAccess && expr.target?.toSource() == 'widget';
  }

  /// True for `_cache` or `this._cache` naming one of [caches]: the state's
  /// copy of the previous configuration value.
  bool _isCache(AstNode expr) {
    if (expr is SimpleIdentifier) return caches.contains(expr.name);
    return expr is PropertyAccess &&
        expr.target is ThisExpression &&
        caches.contains(expr.propertyName.name);
  }

  /// Records a comparison between a widget property and a cache, either order.
  void _compare(AstNode a, AstNode b) {
    if ((_isWidgetProperty(a) && _isCache(b)) ||
        (_isWidgetProperty(b) && _isCache(a))) {
      found = true;
    }
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final String op = node.operator.lexeme;
    if (op == '==' || op == '!=') {
      _compare(node.leftOperand, node.rightOperand);
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final NodeList<Argument> args = node.argumentList.arguments;
    if (_equalityFunctions.contains(node.methodName.name) && args.length == 2) {
      _compare(args[0], args[1]);
    }
    super.visitMethodInvocation(node);
  }
}

// =============================================================================
// v4.1.6 Rules - Late Initialization
// =============================================================================

/// Warns when late widget fields are initialized in build() instead of initState().
///
/// Since: v4.1.6 | Updated: v4.13.0 | Rule version: v3
///
/// Late fields in StatefulWidget State classes should be initialized in
/// initState(), not build(). build() can be called multiple times, causing
/// redundant initialization or state loss.
///
/// **BAD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   late TextEditingController _controller;
///
///   @override
///   Widget build(BuildContext context) {
///     _controller = TextEditingController(); // Wrong! Recreated on every build!
///     return TextField(controller: _controller);
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   late TextEditingController _controller;
///
///   @override
///   void initState() {
///     super.initState();
///     _controller = TextEditingController(); // Correct!
///   }
///
///   @override
///   Widget build(BuildContext context) {
///     return TextField(controller: _controller);
///   }
/// }
/// ```
class RequireLateInitializationInInitStateRule extends SaropaLintRule {
  RequireLateInitializationInInitStateRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_late_initialization_in_init_state',
    '[require_late_initialization_in_init_state] Late field initialized in build() recreates the object on every setState() call. AnimationController instances restart their animations, StreamSubscription objects create duplicate listeners, and the resulting UI jank becomes visible to users. This also wastes memory by allocating new objects on every widget rebuild cycle. {v3}',
    correctionMessage:
        'Move late field initialization into initState(), which executes only once when the State object is first created, ensuring stable object lifecycle and preventing duplicate allocations.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Only check State classes
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause == null) return;

      final String superclass = extendsClause.superclass.toSource();
      if (!superclass.startsWith('State<')) return;

      // Collect late fields
      final Set<String> lateFields = <String>{};
      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration && member.fields.isLate) {
          for (final VariableDeclaration variable in member.fields.variables) {
            // Only track uninitialized late fields
            if (variable.initializer == null) {
              lateFields.add(variable.name.lexeme);
            }
          }
        }
      }

      if (lateFields.isEmpty) return;

      // Pre-pass: remove fields that initState already initializes. A late
      // field that gets its value in initState is no longer "uninitialized"
      // by the time build runs, so a subsequent reassignment in build (e.g.
      // inside an onPressed/setState callback that resets the field) is not
      // the failure mode this rule targets. Without this filter, the rule
      // flags every "View All / load more" style reassignment as a violation.
      // See plans/history/2026.05/2026.05.31/require_late_initialization_in_init_state_false_positive_callback_reassignment.md.
      final Set<String> initStateAssigned = <String>{};
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration && member.name.lexeme == 'initState') {
          final FunctionBody initStateBody = member.body;
          final _AssignmentTargetCollector collector =
              _AssignmentTargetCollector(initStateAssigned);
          initStateBody.visitChildren(collector);
        }
      }
      lateFields.removeAll(initStateAssigned);

      if (lateFields.isEmpty) return;

      // Find build method and check for late field assignments
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration && member.name.lexeme == 'build') {
          _checkBuildMethodForLateAssignments(member, lateFields, reporter);
        }
      }
    });
  }

  void _checkBuildMethodForLateAssignments(
    MethodDeclaration buildMethod,
    Set<String> lateFields,
    SaropaDiagnosticReporter reporter,
  ) {
    final FunctionBody body = buildMethod.body;

    // Walk the AST for direct (non-closure) assignments to late fields.
    // Assignments inside nested FunctionExpression closures — onPressed,
    // onTap, setState callbacks, builder lambdas, async then callbacks —
    // run on user action or deferred events, NOT on every rebuild, so they
    // are not the build-path re-initialization this rule targets. The
    // previous implementation matched a regex against the body's source
    // text and could not distinguish synchronous build-path assignments
    // from assignments lexically nested inside callbacks. See
    // plans/history/2026.05/2026.05.31/require_late_initialization_in_init_state_false_positive_callback_reassignment.md.
    final _BuildLateAssignmentVisitor visitor = _BuildLateAssignmentVisitor(
      lateFields,
    );
    body.visitChildren(visitor);

    if (visitor.found) {
      reporter.atNode(buildMethod);
    }
  }
}

/// Collects names of fields assigned anywhere within a method body.
///
/// Used to detect which late fields are initialized in `initState` so the
/// build-method check can skip them. Recurses into nested expressions to
/// catch assignments wrapped in conditionals or callbacks within initState.
class _AssignmentTargetCollector extends RecursiveAstVisitor<void> {
  _AssignmentTargetCollector(this.assigned);

  final Set<String> assigned;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final String? fieldName = _assignmentTargetFieldName(node);
    if (fieldName != null) {
      assigned.add(fieldName);
    }
    super.visitAssignmentExpression(node);
  }
}

/// Finds direct (non-closure) assignments to any of [lateFields] inside the
/// build method body. Skips nested FunctionExpression closures because
/// assignments there fire on user interaction or deferred events, not on
/// every rebuild.
class _BuildLateAssignmentVisitor extends RecursiveAstVisitor<void> {
  _BuildLateAssignmentVisitor(this.lateFields);

  final Set<String> lateFields;
  bool found = false;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do NOT recurse into nested closures: assignments inside onPressed,
    // setState, builder lambdas, etc. are not part of the synchronous
    // build path, so they are not the failure mode targeted by this rule.
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (found) return;
    final String? fieldName = _assignmentTargetFieldName(node);
    if (fieldName != null && lateFields.contains(fieldName)) {
      found = true;
      return;
    }
    super.visitAssignmentExpression(node);
  }
}

/// Delegates to the canonical implementation in `target_matcher_utils.dart`
/// so this file's several visitors share one source of truth for how a
/// field-assignment target is extracted.
String? _assignmentTargetFieldName(AssignmentExpression node) =>
    assignmentTargetFieldName(node);

/// Warns when State subclasses use Timer or stream subscriptions without
///
/// Since: v2.4.0 | Updated: v17.15.1 | Rule version: v6
///
/// lifecycle handling.
///
/// Timer.periodic, Timer() constructor, and .listen() calls in State
/// subclasses should have corresponding lifecycle handling to pause or
/// stop background work when the app is not active, OR the field they are
/// assigned to must be canceled/closed in dispose() — a foreground-only
/// ticker that is torn down when the widget unmounts does not need to pause
/// on backgrounding, since it simply stops existing.
///
/// **Note:** StreamBuilder is intentionally not flagged. Flutter's
/// StreamBuilder manages its own subscription lifecycle through
/// State.dispose(), so it does not require manual lifecycle handling.
///
/// ## Lifecycle Methods
///
/// - WidgetsBindingObserver: didChangeAppLifecycleState
/// - AppLifecycleListener: onStateChange
/// - dispose(): `<field>?.cancel()` / `<field>?.close()` on the field the
///   Timer/subscription was assigned to
/// - `StreamController.onCancel`: cancels the subscription (or list of
///   subscriptions) held for that controller
///
/// **Bad:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   Timer? _timer;
///   void initState() {
///     super.initState();
///     _timer = Timer.periodic(Duration(seconds: 1), (_) => refresh());
///   }
///   // No dispose() cancellation and no lifecycle observer — the timer
///   // leaks if the widget is disposed and keeps running in the background.
/// }
/// ```
///
/// **Good:**
/// ```dart
/// class _MyState extends State<MyWidget> with WidgetsBindingObserver {
///   Timer? _timer;
///   void didChangeAppLifecycleState(AppLifecycleState state) {
///     if (state == AppLifecycleState.paused) _timer?.cancel();
///     else if (state == AppLifecycleState.resumed) _startTimer();
///   }
/// }
/// ```
///
/// **Also Good:** foreground-only ticker, torn down with the widget:
/// ```dart
/// class _MyState extends State<MyWidget> {
///   Timer? _timer;
///   void initState() {
///     super.initState();
///     _timer = Timer.periodic(Duration(seconds: 1), (_) => setState(() {}));
///   }
///   @override
///   void dispose() {
///     _timer?.cancel();
///     super.dispose();
///   }
/// }
/// ```
class RequireAppLifecycleHandlingRule extends SaropaLintRule {
  /// Creates a new instance of [RequireAppLifecycleHandlingRule].
  RequireAppLifecycleHandlingRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get requiresWidgets => true;

  @override
  List<String> get configAliases => const <String>[
    'require_ios_lifecycle_handling',
  ];

  static const LintCode _code = LintCode(
    'require_app_lifecycle_handling',
    '[require_app_lifecycle_handling] Timer or subscription detected '
        'without lifecycle handling or a matching dispose() cancellation. '
        'Stop background work when app is inactive to save battery, or '
        'cancel/close it in dispose() if it is a foreground-only ticker. '
        '{v6}',
    correctionMessage:
        'Implement WidgetsBindingObserver and pause/resume in '
        'didChangeAppLifecycleState, use AppLifecycleListener, or cancel/'
        'close the field in dispose() if the app-lifecycle state does not '
        'matter for this work.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      if (!_extendsState(node)) return;
      if (_hasLifecycleHandling(node)) return;
      if (!_hasBackgroundWork(node)) return;
      // "Canceled in dispose()" and "paused via app-lifecycle hook" are two
      // independently sufficient answers — a foreground-only ticker that is
      // torn down with the widget does not need to also pause/resume.
      // See plans/history/2026.08/2026.08.15/require_app_lifecycle_handling_false_positive_dispose_cancels_timer.md
      if (_isCleanedUpInDispose(node)) return;
      reporter.atToken(node.nameToken, code);
    });
  }

  static bool _extendsState(ClassDeclaration node) {
    final ExtendsClause? extendsClause = node.extendsClause;
    if (extendsClause == null) return false;
    return extendsClause.superclass.name.lexeme == 'State';
  }

  static bool _hasLifecycleHandling(ClassDeclaration node) {
    final WithClause? withClause = node.withClause;
    if (withClause != null) {
      for (final NamedType mixin in withClause.mixinTypes) {
        if (mixin.name.lexeme == 'WidgetsBindingObserver') return true;
      }
    }

    final ImplementsClause? implementsClause = node.implementsClause;
    if (implementsClause != null) {
      for (final NamedType interface in implementsClause.interfaces) {
        if (interface.name.lexeme == 'WidgetsBindingObserver') return true;
      }
    }

    for (final ClassMember member in node.bodyMembers) {
      if (member is MethodDeclaration &&
          member.name.lexeme == 'didChangeAppLifecycleState') {
        return true;
      }
      if (member is FieldDeclaration) {
        final String? typeName = member.fields.type?.toSource();
        if (typeName == 'AppLifecycleListener') {
          return true;
        }
      }
    }

    return false;
  }

  static final RegExp _timerConstructorPattern = RegExp(r'\bTimer\(');
  static final RegExp _timerPeriodicPattern = RegExp(r'\bTimer\.periodic\b');
  static final RegExp _listenCallPattern = RegExp(r'\.listen\s*\(');

  static bool _hasBackgroundWork(ClassDeclaration node) {
    for (final ClassMember member in node.bodyMembers) {
      // dispose() is where cleanup calls live, not where background work is
      // started; scanning it here could false-positive on a teardown helper
      // that itself contains the word "listen" (e.g. `_sub?.cancel()` inside
      // a block that also calls some other `.listen(...)` for a *different*
      // resource). Background work is always established elsewhere
      // (initState, didChangeDependencies, build, etc.).
      if (member is MethodDeclaration && member.name.lexeme != 'dispose') {
        final String bodySource = member.body.toSource();
        if (_timerPeriodicPattern.hasMatch(bodySource)) return true;
        if (_timerConstructorPattern.hasMatch(bodySource)) return true;
        if (_listenCallPattern.hasMatch(bodySource)) return true;
      }
    }
    return false;
  }

  /// Returns true when every Timer/subscription this class creates (outside
  /// of dispose()) is provably canceled or closed inside dispose().
  ///
  /// Only background-work expressions assigned to a class field we can name
  /// (`_field = Timer.periodic(...)`, `_field = stream.listen(...)`, or an
  /// inline `Timer? _field = Timer.periodic(...)` initializer) can be
  /// checked against dispose(). Anything else — a local variable, a
  /// fire-and-forget call with no assignment — is "unattributed": we cannot
  /// point at anything in dispose() to prove it was cleaned up, so its mere
  /// presence forces this to return false, even if every *other*,
  /// field-tracked Timer in the same class IS properly canceled. Without
  /// this, a class mixing one well-behaved field-tracked Timer with a second,
  /// untracked leaking one would wrongly pass as "cleaned up" on the
  /// strength of the first alone.
  ///
  /// Known limitation, accepted rather than fixed: only `dispose()`'s own
  /// body is inspected, not methods it calls — `dispose() { _teardown(); }`
  /// where `_teardown()` does the actual `.cancel()` still false-positives.
  /// Fixing that needs call-graph analysis, out of scope for this check.
  /// Also, `dispose()` is matched by name only (no `@override` check); an
  /// unrelated same-named method would be misread as the cleanup site, but
  /// that shape is vanishingly rare in a `State` subclass in practice.
  static bool _isCleanedUpInDispose(ClassDeclaration node) {
    MethodDeclaration? disposeMethod;
    for (final ClassMember member in node.bodyMembers) {
      if (member is MethodDeclaration && member.name.lexeme == 'dispose') {
        disposeMethod = member;
        break;
      }
    }
    if (disposeMethod == null) return false;

    final _BackgroundWorkVisitor visitor = _BackgroundWorkVisitor();
    for (final ClassMember member in node.bodyMembers) {
      if (member is MethodDeclaration && member.name.lexeme != 'dispose') {
        member.body.accept(visitor);
      } else if (member is FieldDeclaration) {
        // Inline field initializer: `Timer? _t = Timer.periodic(...)`.
        for (final VariableDeclaration variable in member.fields.variables) {
          final Expression? initializer = variable.initializer;
          if (initializer != null &&
              _BackgroundWorkVisitor._isBackgroundWorkExpression(initializer)) {
            visitor.fieldNames.add(variable.name.lexeme);
          }
        }
      }
    }
    if (visitor.hasUnattributedWork) return false;
    // Nothing provably cleaned up at all: neither a field to check below nor a
    // subscription already canceled by a stream controller's `onCancel`.
    if (visitor.fieldNames.isEmpty && !visitor.hasOnCancelWork) return false;

    final FunctionBody disposeBody = disposeMethod.body;
    return visitor.fieldNames.every(
      (String field) =>
          isFieldCleanedUp(field, 'cancel', disposeBody) ||
          isFieldCleanedUp(field, 'close', disposeBody),
    );
  }
}

/// Walks every `Timer(...)`, `Timer.periodic(...)`, and `.listen(...)` call
/// site so [RequireAppLifecycleHandlingRule._isCleanedUpInDispose] can check
/// dispose() cancels/closes each one specifically, rather than just checking
/// for the presence of a `.cancel()`/`.close()` call anywhere in the class.
///
/// Each call site is either attributed to a class field name (recorded in
/// [fieldNames]) or, if it can't be tied to any field the caller could point
/// at inside dispose() — a local variable, a fire-and-forget call with no
/// assignment — flips [hasUnattributedWork]. The caller must treat
/// [hasUnattributedWork] as "cannot prove cleanup" regardless of how many
/// fields in [fieldNames] ARE cleaned up.
class _BackgroundWorkVisitor extends RecursiveAstVisitor<void> {
  final Set<String> fieldNames = <String>{};
  bool hasUnattributedWork = false;

  /// True when a subscription is canceled by a `StreamController.onCancel`.
  bool hasOnCancelWork = false;

  void _recordIfBackgroundWork(Expression node) {
    if (!_isBackgroundWorkExpression(node)) return;
    final AstNode? parent = node.parent;
    // Checked before field attribution: an inner subscription held in a local
    // would otherwise be treated as a field that dispose() fails to cancel.
    if (node is MethodInvocation &&
        node.methodName.name == 'listen' &&
        _isCanceledByOnCancel(node)) {
      hasOnCancelWork = true;
      return;
    }
    if (parent is AssignmentExpression && parent.rightHandSide == node) {
      final String? fieldName = _assignmentTargetFieldName(parent);
      if (fieldName != null) {
        fieldNames.add(fieldName);
        return;
      }
    } else if (parent is VariableDeclaration &&
        parent.initializer == node &&
        parent.parent?.parent is FieldDeclaration) {
      fieldNames.add(parent.name.lexeme);
      return;
    }
    hasUnattributedWork = true;
  }

  /// True when the subscription made by [listen] is stored (`sub = ...` or
  /// `subs.add(...)`) and an `onCancel` callback in an enclosing function body
  /// cancels that same variable or iterates that same list to cancel it.
  static bool _isCanceledByOnCancel(MethodInvocation listen) {
    final AstNode? parent = listen.parent;
    String? single;
    String? list;
    if (parent is AssignmentExpression && parent.rightHandSide == listen) {
      single = _assignmentTargetFieldName(parent);
    } else if (parent is VariableDeclaration && parent.initializer == listen) {
      single = parent.name.lexeme;
    } else if (parent is ArgumentList) {
      final AstNode? add = parent.parent;
      if (add is MethodInvocation && add.methodName.name == 'add') {
        list = add.realTarget?.toSource();
      }
    }
    if (single == null && list == null) return false;
    AstNode? current = listen.parent;
    while (current != null) {
      if (current is FunctionBody) {
        final _OnCancelFinder finder = _OnCancelFinder();
        current.accept(finder);
        for (final AstNode callback in finder.callbacks) {
          if (_callbackCancels(callback, single: single, list: list)) {
            return true;
          }
        }
      }
      current = current.parent;
    }
    return false;
  }

  /// Whether [callback]'s source cancels [single], or loops over [list] and
  /// cancels the loop variable.
  static bool _callbackCancels(
    AstNode callback, {
    String? single,
    String? list,
  }) {
    final String source = callback.toSource();
    if (single != null) return _cancels(source, single);
    if (list == null) return false;
    final String name = RegExp.escape(list);
    final RegExpMatch? loop = RegExp(
      '(?:(\\w+)\\s+in\\s+$name\\b)|'
      '(?:\\b$name\\.forEach\\(\\(\\s*(?:[\\w<>?]+\\s+)?(\\w+))',
    ).firstMatch(source);
    final String? item = loop?.group(1) ?? loop?.group(2);
    return item != null && _cancels(source, item);
  }

  /// Whether [source] calls `cancel()` on the variable [name].
  static bool _cancels(String source, String name) => RegExp(
    '(?<![\\w.])${RegExp.escape(name)}\\s*[?!]?\\.\\s*cancel\\s*\\(',
  ).hasMatch(source);

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _recordIfBackgroundWork(node);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _recordIfBackgroundWork(node);
    super.visitMethodInvocation(node);
  }

  static bool _isBackgroundWorkExpression(Expression expr) {
    if (expr is InstanceCreationExpression) {
      return expr.constructorName.type.name.lexeme == 'Timer';
    }
    if (expr is MethodInvocation) {
      if (expr.methodName.name == 'listen') return true;
      if (expr.methodName.name == 'periodic') {
        final Expression? target = expr.target;
        return target is SimpleIdentifier && target.name == 'Timer';
      }
    }
    return false;
  }
}

/// Collects stream-controller cancel callbacks: `x.onCancel = ...` assignments
/// and `onCancel:` constructor arguments.
class _OnCancelFinder extends RecursiveAstVisitor<void> {
  final List<AstNode> callbacks = <AstNode>[];

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression left = node.leftHandSide;
    final String? property = switch (left) {
      PrefixedIdentifier() => left.identifier.name,
      PropertyAccess() => left.propertyName.name,
      _ => null,
    };
    if (property == 'onCancel') callbacks.add(node.rightHandSide);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitNamedArgument(NamedArgument node) {
    if (node.name.lexeme == 'onCancel') callbacks.add(node);
    super.visitNamedArgument(node);
  }
}

// =============================================================================
// require_conflict_resolution_strategy
// =============================================================================

/// Warns when sync methods may overwrite data without conflict resolution.
///
/// Offline-first sync (push/upload/reconcile) should compare timestamps or
/// versions, or show a conflict UI, instead of blindly overwriting.
///
/// **BAD:**
/// ```dart
/// Future<void> syncToServer(Item localItem) async {
///   await api.put('/items/${localItem.id}', localItem.toJson());
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> syncToServer(Item localItem) async {
///   final remote = await api.get('/items/${localItem.id}');
///   if (localItem.updatedAt.isAfter(remote.updatedAt)) {
///     await api.put('/items/${localItem.id}', localItem.toJson());
///   }
/// }
/// ```
class RequireConflictResolutionStrategyRule extends SaropaLintRule {
  RequireConflictResolutionStrategyRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'architecture'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<String>? get requiredPatterns => const <String>{
    'sync',
    'upload',
    'push',
    'reconcile',
    'pull',
    '.put',
    'putAll',
  };

  static const LintCode _code = LintCode(
    'require_conflict_resolution_strategy',
    '[require_conflict_resolution_strategy] Sync method may overwrite remote data without conflict check. Define last-write-wins, merge, or user prompt.',
    correctionMessage:
        'Compare timestamps (updatedAt/createdAt/version) or show conflict dialog before overwriting.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _syncMethodNames = <String>{
    'sync',
    'push',
    'upload',
    'reconcile',
    'pull',
  };
  static const Set<String> _conflictIndicators = <String>{
    'updatedat',
    'createdat',
    'modifiedat',
    'version',
    'revision',
    'conflict',
  };

  static final RegExp _putPattern = RegExp(r'\.put\b|\bputall\b');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      final String name = node.name.lexeme.toLowerCase();
      if (!_syncMethodNames.any((s) => name.contains(s))) return;

      final String bodySource = node.body.toSource().toLowerCase();
      if (!_putPattern.hasMatch(bodySource)) {
        return;
      }
      if (_conflictIndicators.any(
        (s) => RegExp(r'\b' + RegExp.escape(s) + r'\b').hasMatch(bodySource),
      )) {
        return;
      }

      reporter.atNode(node);
    });
  }
}
