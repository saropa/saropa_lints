// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Scroll and list-related rules for Flutter applications.
///
/// These rules detect performance anti-patterns and common mistakes
/// related to scrollable widgets and lists.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../../saropa_lint_rule.dart';
import '../../target_matcher_utils.dart';
import '../../widget_ancestor_utils.dart';
import '../../fixes/scroll/replace_sliver_to_box_adapter_fix.dart';

/// Warns when shrinkWrap: true is used inside a ScrollView.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v6
///
/// Using shrinkWrap: true in a ListView inside another scrollable
/// disables virtualization, causing all items to be built immediately.
///
/// **BAD:**
/// ```dart
/// SingleChildScrollView(
///   child: Column(
///     children: [
///       ListView(
///         shrinkWrap: true, // Disables virtualization!
///         children: items,
///       ),
///     ],
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// CustomScrollView(
///   slivers: [
///     SliverList(delegate: SliverChildListDelegate(items)),
///   ],
/// )
/// ```
class AvoidShrinkWrapInScrollViewRule extends SaropaLintRule {
  AvoidShrinkWrapInScrollViewRule() : super(code: _code);

  // Deprecated: this rule targets only the nested-scrollable case, which is a
  // strict subset of the canonical avoid_shrink_wrap_expensive (that rule
  // covers nested AND non-nested shrinkWrap while applying the same
  // NeverScrollableScrollPhysics exemption). Keeping both made one
  // shrinkWrap: true double-report under two names, forcing per-rule-name
  // suppression churn downstream. Deprecation excludes this rule from freshly
  // generated tier configs (see lifecycleFilteredRules).
  @override
  RuleStatus get ruleStatus => RuleStatus.deprecated;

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
    'avoid_shrinkwrap_in_scrollview',
    '[avoid_shrinkwrap_in_scrollview] shrinkWrap: true on a scrollable list disables virtualization, forcing Flutter to lay out and render every child widget immediately regardless of visibility. This causes severe jank, high memory usage, and slow initial rendering for lists with more than a few dozen items, degrading the user experience. {v6}',
    correctionMessage:
        'Use CustomScrollView with SliverList for nested scrollables, or add NeverScrollableScrollPhysics() and let the parent scrollable manage scrolling behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _scrollableTypes = <String>{
    'ListView',
    'GridView',
    'SingleChildScrollView',
    'CustomScrollView',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Look for shrinkWrap: true arguments directly
    context.addNamedArgument((NamedArgument node) {
      if (node.name.lexeme != 'shrinkWrap') return;

      final Expression value = node.argumentExpression;
      if (value is! BooleanLiteral || !value.value) return;

      // Check if this shrinkWrap is on a scrollable widget
      final AstNode? scrollableWidget = _findParentScrollable(node);
      if (scrollableWidget == null) return;

      // Skip if the scrollable has NeverScrollableScrollPhysics
      // Check the siblings of shrinkWrap for physics argument
      if (_hasNeverScrollablePhysicsInSiblings(node)) return;

      // Check if that scrollable is inside another scrollable
      if (_isInsideScrollable(scrollableWidget)) {
        reporter.atNode(node);
      }
    });
  }

  /// Check if sibling arguments include physics: NeverScrollableScrollPhysics()
  bool _hasNeverScrollablePhysicsInSiblings(NamedArgument shrinkWrapNode) {
    final AstNode? argumentList = shrinkWrapNode.parent;
    if (argumentList is! ArgumentList) return false;

    for (final Argument arg in argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'physics') {
        final Expression physicsValue = arg.argumentExpression;
        if (physicsValue is InstanceCreationExpression) {
          final String typeName = physicsValue.constructorName.type.name.lexeme;
          if (typeName == 'NeverScrollableScrollPhysics') {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Find the parent scrollable widget (ListView, GridView, etc.)
  AstNode? _findParentScrollable(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String? typeName =
            current.constructorName.type.element?.name ?? _getTypeName(current);
        if (typeName != null && _scrollableTypes.contains(typeName)) {
          return current;
        }
      } else if (current is MethodInvocation) {
        // Handle implicit constructor calls
        final String methodName = current.methodName.name;
        if (_scrollableTypes.contains(methodName)) {
          return current;
        }
      }
      current = current.parent;
    }
    return null;
  }

  String? _getTypeName(InstanceCreationExpression node) {
    return node.constructorName.type.name.lexeme;
  }

  bool _isInsideScrollable(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String? typeName =
            current.constructorName.type.element?.name ?? _getTypeName(current);
        if (typeName != null && _scrollableTypes.contains(typeName)) {
          return true;
        }
      } else if (current is MethodInvocation) {
        final String methodName = current.methodName.name;
        if (_scrollableTypes.contains(methodName)) {
          return true;
        }
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when same-axis nested scrollables omit an explicit `physics`
/// argument.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v4
///
/// Nesting scrollables on the **same** axis (e.g. vertical inside
/// vertical) can cause gesture conflicts unless the inner scrollable
/// sets explicit `physics`. Cross-axis nesting (e.g. horizontal inside vertical)
/// does not have that conflict: Flutter routes drags by axis.
///
/// **BAD:**
/// ```dart
/// SingleChildScrollView(
///   child: ListView(...), // Same axis as parent — conflicts!
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// SingleChildScrollView(
///   child: ListView(
///     physics: NeverScrollableScrollPhysics(),
///     shrinkWrap: true,
///     ...
///   ),
/// )
/// ```
///
/// **OK (cross-axis):**
/// ```dart
/// SingleChildScrollView(
///   child: SingleChildScrollView(
///     scrollDirection: Axis.horizontal,
///     child: Text('overflow label'),
///   ),
/// )
/// ```
class AvoidNestedScrollablesConflictRule extends SaropaLintRule {
  AvoidNestedScrollablesConflictRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_nested_scrollables_conflict',
    '[avoid_nested_scrollables_conflict] Same-axis nested scrollable without explicit physics can cause gesture conflicts. When the inner scroll axis matches the nearest outer scrollable, set explicit physics (often NeverScrollableScrollPhysics) on the inner widget. Cross-axis nesting is not reported. {v4}',
    correctionMessage:
        'For same-axis nesting, add explicit physics on the inner scrollable (often NeverScrollableScrollPhysics). Cross-axis nesting does not need this. Verify with tests after changing scroll physics.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _scrollableTypes = <String>{
    'ListView',
    'GridView',
    'SingleChildScrollView',
    'CustomScrollView',
    'PageView',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;
      node.body.visitChildren(
        _NestedScrollableVisitor(reporter, code, _scrollableTypes),
      );
    });
  }
}

class _NestedScrollableVisitor extends RecursiveAstVisitor<void> {
  _NestedScrollableVisitor(this.reporter, this.code, this.scrollableTypes);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final Set<String> scrollableTypes;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _checkScrollable(
      node,
      node.constructorName.type.name.lexeme,
      node.argumentList,
    );
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Handle implicit constructor calls
    _checkScrollable(node, node.methodName.name, node.argumentList);
    super.visitMethodInvocation(node);
  }

  void _checkScrollable(AstNode node, String typeName, ArgumentList args) {
    if (!scrollableTypes.contains(typeName)) return;

    final AstNode? outerScrollable = _findNearestScrollableAncestor(node);
    if (outerScrollable == null) return;

    final bool? innerHorizontal = _horizontalAxisOrUnknown(typeName, args);
    final bool? outerHorizontal = _horizontalAxisOfScrollableNode(
      outerScrollable,
    );
    if (innerHorizontal != null &&
        outerHorizontal != null &&
        innerHorizontal != outerHorizontal) {
      return;
    }

    var hasPhysics = false;
    for (final Argument arg in args.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'physics') {
        hasPhysics = true;
        break;
      }
    }

    if (!hasPhysics) {
      reporter.atNode(node);
    }
  }

  /// Nearest scrollable strictly above [node] in the parent chain.
  AstNode? _findNearestScrollableAncestor(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String ancestorType = current.constructorName.type.name.lexeme;
        if (scrollableTypes.contains(ancestorType)) {
          return current;
        }
      } else if (current is MethodInvocation) {
        if (scrollableTypes.contains(current.methodName.name)) {
          return current;
        }
      }
      current = current.parent;
    }
    return null;
  }

  /// `true` = horizontal, `false` = vertical, `null` = unknown (caller
  /// treats as potential same-axis conflict).
  bool? _horizontalAxisOfScrollableNode(AstNode node) {
    if (node is InstanceCreationExpression) {
      return _horizontalAxisOrUnknown(
        node.constructorName.type.name.lexeme,
        node.argumentList,
      );
    }
    if (node is MethodInvocation) {
      return _horizontalAxisOrUnknown(node.methodName.name, node.argumentList);
    }
    return null;
  }

  static bool _defaultHorizontalForType(String typeName) =>
      typeName == 'PageView';

  /// Resolves `scrollDirection` when it is `Axis.horizontal` /
  /// `Axis.vertical`; otherwise returns `null` so the rule stays conservative.
  static bool? _horizontalAxisOrUnknown(String typeName, ArgumentList args) {
    for (final Argument arg in args.arguments) {
      if (arg is! NamedArgument) continue;
      if (arg.name.lexeme != 'scrollDirection') continue;
      return _literalHorizontalFromAxisExpression(arg.argumentExpression);
    }
    return _defaultHorizontalForType(typeName);
  }

  static bool? _literalHorizontalFromAxisExpression(Expression expr) {
    if (expr is PrefixedIdentifier && expr.prefix.name == 'Axis') {
      if (expr.identifier.name == 'horizontal') return true;
      if (expr.identifier.name == 'vertical') return false;
    }
    return null;
  }
}

/// Warns when ListView uses children property with many items.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v2
///
/// `ListView(children: [...])` builds all children immediately.
/// For lists with more than 20 items, use ListView.builder for
/// better performance through virtualization.
///
/// **BAD:**
/// ```dart
/// ListView(
///   children: List.generate(100, (i) => ListTile(title: Text('$i'))),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: 100,
///   itemBuilder: (context, i) => ListTile(title: Text('$i')),
/// )
/// ```
class AvoidListViewChildrenForLargeListsRule extends SaropaLintRule {
  AvoidListViewChildrenForLargeListsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_listview_children_for_large_lists',
    '[avoid_listview_children_for_large_lists] ListView with many children loads all items. Use ListView.builder. ListView(children: [..]) builds all children immediately. For lists with more than 20 items, use ListView.builder to improve performance through virtualization. {v2}',
    correctionMessage:
        'Replace ListView(children: [..]) with ListView.builder to improve performance. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const int _maxChildrenCount = 20;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName != 'ListView' && typeName != 'GridView') return;

      // Check if using default constructor (not .builder, .separated, etc.)
      final String? constructorName = node.constructorName.name?.name;
      if (constructorName != null) {
        return; // Using named constructor
      }

      // Check for children argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'children') {
          final Expression value = arg.argumentExpression;
          if (value is ListLiteral &&
              value.elements.length > _maxChildrenCount) {
            reporter.atNode(node.constructorName, code);
          }
        }
      }
    });
  }
}

/// Warns when BottomNavigationBar has more than 5 items.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v3
///
/// More than 5 bottom navigation items crowds the UI and makes
/// tap targets too small for comfortable use.
///
/// **BAD:**
/// ```dart
/// BottomNavigationBar(
///   items: [item1, item2, item3, item4, item5, item6], // Too many!
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// BottomNavigationBar(
///   items: [item1, item2, item3, item4, item5], // Max 5
/// )
/// // Or use a Drawer for additional navigation
/// ```
class AvoidExcessiveBottomNavItemsRule extends SaropaLintRule {
  AvoidExcessiveBottomNavItemsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_excessive_bottom_nav_items',
    '[avoid_excessive_bottom_nav_items] BottomNavigationBar with more than 5 items crowds the UI. More than 5 bottom navigation items crowds the UI and makes tap targets too small for comfortable use. {v3}',
    correctionMessage:
        'Limit to 5 items or use a navigation drawer for additional options. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  static const int _maxItems = 5;

  static const Set<String> _navTypes = <String>{
    'BottomNavigationBar',
    'NavigationBar',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Look for items/destinations arguments directly
    context.addNamedArgument((NamedArgument node) {
      final String argName = node.name.lexeme;
      if (argName != 'items' && argName != 'destinations') return;

      // Check if the value is a list with too many items
      final Expression value = node.argumentExpression;
      if (value is! ListLiteral || value.elements.length <= _maxItems) return;

      // Check if this is on a nav bar widget
      if (_isOnNavBar(node)) {
        reporter.atNode(node);
      }
    });
  }

  bool _isOnNavBar(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (_navTypes.contains(typeName)) return true;
      } else if (current is MethodInvocation) {
        if (_navTypes.contains(current.methodName.name)) return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when TabController length doesn't match TabBar children count.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v2
///
/// TabController length must exactly match the number of tabs.
/// Mismatches cause runtime errors.
///
/// **BAD:**
/// ```dart
/// TabController(length: 3, vsync: this);
/// TabBar(tabs: [tab1, tab2]); // Only 2 tabs!
/// ```
///
/// **GOOD:**
/// ```dart
/// TabController(length: 2, vsync: this);
/// TabBar(tabs: [tab1, tab2]);
/// ```
class RequireTabControllerLengthSyncRule extends SaropaLintRule {
  RequireTabControllerLengthSyncRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'require_tab_controller_length_sync',
    '[require_tab_controller_length_sync] TabController length mismatch '
        'throws RangeError when switching tabs, crashing the app. {v2}',
    correctionMessage: 'Ensure TabController length equals the number of tabs.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Check if extends State<T>
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause == null) return;

      final String superName = extendsClause.superclass.name.lexeme;
      if (superName != 'State') return;

      // Find TabController initialization
      int? controllerLength;
      int? tabBarTabCount;
      int? tabBarViewChildCount;

      final String classSource = node.toSource();

      // Look for TabController(length: N)
      final RegExp controllerPattern = RegExp(
        r'TabController\s*\(\s*length\s*:\s*(\d+)',
      );
      final Match? controllerMatch = controllerPattern.firstMatch(classSource);
      if (controllerMatch != null) {
        controllerLength = int.tryParse(controllerMatch.group(1) ?? '');
      }

      // Look for TabBar(tabs: [...])
      final RegExp tabBarPattern = RegExp(
        r'TabBar\s*\([^)]*tabs\s*:\s*\[([^\]]*)\]',
      );
      final Match? tabBarMatch = tabBarPattern.firstMatch(classSource);
      if (tabBarMatch != null) {
        // Count commas + 1 for number of items
        final String tabsContent = tabBarMatch.group(1) ?? '';
        if (tabsContent.trim().isNotEmpty) {
          tabBarTabCount = tabsContent
              .split(',')
              .where((s) => s.trim().isNotEmpty)
              .length;
        } else {
          tabBarTabCount = 0;
        }
      }

      // Look for TabBarView(children: [...])
      final RegExp tabBarViewPattern = RegExp(
        r'TabBarView\s*\([^)]*children\s*:\s*\[([^\]]*)\]',
      );
      final Match? tabBarViewMatch = tabBarViewPattern.firstMatch(classSource);
      if (tabBarViewMatch != null) {
        final String childrenContent = tabBarViewMatch.group(1) ?? '';
        if (childrenContent.trim().isNotEmpty) {
          tabBarViewChildCount = childrenContent
              .split(',')
              .where((s) => s.trim().isNotEmpty)
              .length;
        } else {
          tabBarViewChildCount = 0;
        }
      }

      // Check for mismatches
      if (controllerLength != null) {
        if (tabBarTabCount != null && controllerLength != tabBarTabCount) {
          reporter.atNode(node);
        }
        if (tabBarViewChildCount != null &&
            controllerLength != tabBarViewChildCount) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when RefreshIndicator onRefresh doesn't return Future.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v4
///
/// RefreshIndicator needs the onRefresh callback to return a Future
/// so it knows when to stop showing the loading indicator.
///
/// **BAD:**
/// ```dart
/// RefreshIndicator(
///   onRefresh: () {
///     loadData(); // Returns void!
///   },
///   child: ListView(...),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// RefreshIndicator(
///   onRefresh: () async {
///     await loadData();
///   },
///   child: ListView(...),
/// )
/// ```
class AvoidRefreshWithoutAwaitRule extends SaropaLintRule {
  AvoidRefreshWithoutAwaitRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_refresh_without_await',
    '[avoid_refresh_without_await] RefreshIndicator onRefresh callback must return a Future that completes when data loading finishes. Without awaiting async operations, the refresh spinner dismisses immediately while data is still loading, leaving users confused about whether the refresh succeeded or failed and showing stale content. {v4}',
    correctionMessage:
        'Make the onRefresh callback async and await all asynchronous data-fetching operations so the refresh indicator stays visible until loading completes.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName != 'RefreshIndicator') return;

      // Check for onRefresh argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'onRefresh') {
          final Expression value = arg.argumentExpression;
          if (value is FunctionExpression) {
            // Check if it's async
            final bool isAsync = value.body.isAsynchronous;
            if (!isAsync) {
              reporter.atNode(arg);
            }
          }
        }
      }
    });
  }
}

/// Warns when multiple widgets have autofocus: true.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v2
///
/// Only one widget can have autofocus at a time. Multiple autofocus
/// widgets cause unpredictable focus behavior.
///
/// Alias: autofocus
///
/// **BAD:**
/// ```dart
/// Column(
///   children: [
///     TextField(autofocus: true),
///     TextField(autofocus: true), // Which one gets focus?
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Column(
///   children: [
///     TextField(autofocus: true),
///     TextField(), // No autofocus
///   ],
/// )
/// ```
class AvoidMultipleAutofocusRule extends SaropaLintRule {
  AvoidMultipleAutofocusRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_multiple_autofocus',
    '[avoid_multiple_autofocus] Multiple widgets with autofocus: true causes unpredictable behavior. Only one widget can have autofocus at a time. Multiple autofocus widgets cause unpredictable focus behavior. {v2}',
    correctionMessage:
        'Only one widget must have autofocus: true. Verify the change works correctly with existing tests and add coverage for the new behavior.',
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

      // Count autofocus: true occurrences
      final List<AstNode> autofocusNodes = <AstNode>[];
      node.body.visitChildren(_AutofocusVisitor(autofocusNodes));

      // Report all but the first one
      if (autofocusNodes.length > 1) {
        for (int i = 1; i < autofocusNodes.length; i++) {
          reporter.atNode(autofocusNodes[i], code);
        }
      }
    });
  }
}

class _AutofocusVisitor extends RecursiveAstVisitor<void> {
  _AutofocusVisitor(this.autofocusNodes);

  final List<AstNode> autofocusNodes;

  @override
  void visitNamedArgument(NamedArgument node) {
    if (node.name.lexeme == 'autofocus') {
      final Expression value = node.argumentExpression;
      if (value is BooleanLiteral && value.value) {
        autofocusNodes.add(node);
      }
    }
    super.visitNamedArgument(node);
  }
}

/// Warns when ListView/GridView doesn't have RefreshIndicator.
///
/// Since: v2.0.0 | Updated: v17.15.1 | Rule version: v4
///
/// Pull-to-refresh is a standard mobile UX pattern. Lists with
/// dynamic content should support manual refresh. A list inside a dialog or
/// sheet, including one opened by a project wrapper such as
/// `showDialogCommon`, is not reported.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   itemBuilder: (ctx, i) => ListTile(title: Text(items[i])),
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// RefreshIndicator(
///   onRefresh: () => fetchItems(),
///   child: ListView.builder(
///     itemCount: items.length,
///     itemBuilder: (ctx, i) => ListTile(title: Text(items[i])),
///   ),
/// );
/// ```
class RequireRefreshIndicatorOnListsRule extends SaropaLintRule {
  RequireRefreshIndicatorOnListsRule() : super(code: _code);

  /// UX improvement - standard mobile pattern.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_refresh_indicator_on_lists',
    '[require_refresh_indicator_on_lists] ListView without RefreshIndicator. Users can\'t pull to refresh. Pull-to-refresh is a standard mobile UX pattern. Lists with dynamic content should support manual refresh. {v4}',
    correctionMessage:
        'Wrap with RefreshIndicator for pull-to-refresh support. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  static final RegExp _listViewGridViewPattern = RegExp(
    r'\b(?:ListView|GridView)\b',
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (!_listViewGridViewPattern.hasMatch(typeName)) {
        return;
      }

      // FP fix: a non-scrolling list (NeverScrollableScrollPhysics) cannot
      // be pulled, and the parent scrollable owns refresh. A list inside a
      // dialog/popup holds local toggles, not refreshable remote data.
      if (hasNeverScrollablePhysics(node.argumentList)) return;
      if (isInsideTransientOverlay(node)) return;
      // Same dialog case when the body is its own private widget class,
      // and constant data has nothing to reload on any surface.
      if (isHostedOnlyInOverlay(node)) return;
      if (isConstBackedList(node.argumentList)) return;

      // Check if already wrapped in RefreshIndicator
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final parentType = current.constructorName.type.name.lexeme;
          if (parentType == 'RefreshIndicator') {
            return;
          }
        }
        // Stop at method boundary
        if (current is MethodDeclaration) {
          break;
        }
        current = current.parent;
      }

      // Check method/class for RefreshIndicator
      current = node.parent;
      while (current != null) {
        if (current is MethodDeclaration) {
          final methodSource = current.toSource();
          if (methodSource.contains('RefreshIndicator')) {
            return;
          }
          break;
        }
        current = current.parent;
      }

      reporter.atNode(node.constructorName, code);
    });
  }
}

/// Warns when shrinkWrap: true is used in scrollables (expensive operation).
///
/// Since: v2.3.7 | Updated: v17.15.1 | Rule version: v6
///
/// Using shrinkWrap: true forces the scrollable to calculate the size of all
/// its children immediately, disabling virtualization and causing performance
/// issues with large lists.
///
/// Not reported: `physics: NeverScrollableScrollPhysics`, and a literal
/// `children:` list of at most five entries with no spread or `for`.
///
/// **BAD:**
/// ```dart
/// ListView(
///   shrinkWrap: true, // Forces all children to be built
///   children: items,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   itemBuilder: (context, i) => items[i],
/// )
/// // Or use a SliverList in a CustomScrollView
/// ```
class AvoidShrinkWrapExpensiveRule extends SaropaLintRule {
  AvoidShrinkWrapExpensiveRule() : super(code: _code);

  // Canonical shrinkWrap rule. It is the superset of the three deprecated
  // duplicates: it flags shrinkWrap: true on any scrollable (nested or not)
  // while exempting the safe physics: NeverScrollableScrollPhysics pattern, so
  // a single acknowledgment covers the concern instead of one site being
  // re-flagged under four different rule names.
  @override
  List<String> get supersedesRules => const <String>[
    'avoid_shrink_wrap_in_scroll',
    'avoid_shrink_wrap_in_lists',
    'avoid_shrinkwrap_in_scrollview',
  ];

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_shrink_wrap_expensive',
    '[avoid_shrink_wrap_expensive] shrinkWrap: true disables list virtualization, forcing Flutter to measure and lay out every item upfront instead of lazily building only visible items. For lists with many children, this causes slow initial rendering, high memory consumption, and jank during scrolling as the framework processes the entire list eagerly. {v6}',
    correctionMessage:
        'Use a fixed-height parent container, replace with CustomScrollView and Slivers, or reconsider the layout to avoid disabling list virtualization.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _scrollableTypes = <String>{
    'ListView',
    'GridView',
    'SingleChildScrollView',
  };

  static final RegExp _neverScrollablePhysicsPattern = RegExp(
    r'neverscrollablescrollphysics',
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedArgument((NamedArgument node) {
      if (node.name.lexeme != 'shrinkWrap') return;

      final Expression value = node.argumentExpression;
      if (value is! BooleanLiteral || !value.value) return;

      // Check if this shrinkWrap is on a scrollable widget
      final scrollableNode = _findScrollableWidget(node);
      if (scrollableNode == null) return;

      // Skip if NeverScrollableScrollPhysics is used - this is intentional
      // for nested non-scrolling lists inside another scrollable
      if (_hasNeverScrollablePhysics(scrollableNode)) return;

      // A handful of children written out in place costs the same to lay out
      // eagerly or lazily, so there is no virtualization to lose.
      if (_hasShortLiteralChildren(scrollableNode)) return;

      reporter.atNode(node);
    });
  }

  /// Most entries a literal `children:` list can hold and still be exempt.
  static const int _maxFixedChildren = 5;

  /// True when the scrollable's `children:` is a list literal whose length is
  /// bounded by what is written: at most [_maxFixedChildren] entries, none of
  /// them a spread or `for` that can expand to any number of widgets.
  bool _hasShortLiteralChildren(AstNode scrollableNode) {
    final ArgumentList? argList = widgetArguments(scrollableNode);
    if (argList == null) return false;

    for (final arg in argList.arguments) {
      if (arg is! NamedArgument || arg.name.lexeme != 'children') continue;
      final Expression children = arg.argumentExpression;
      return children is ListLiteral &&
          children.elements.length <= _maxFixedChildren &&
          children.elements.every(_isSingleChild);
    }
    return false;
  }

  /// True when [element] contributes at most one widget.
  static bool _isSingleChild(CollectionElement element) {
    if (element is IfElement) {
      final CollectionElement? otherwise = element.elseElement;
      return _isSingleChild(element.thenElement) &&
          (otherwise == null || _isSingleChild(otherwise));
    }
    return element is Expression || element is NullAwareElement;
  }

  /// Finds the scrollable widget containing this shrinkWrap argument.
  AstNode? _findScrollableWidget(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (_scrollableTypes.contains(typeName)) return current;
      } else if (current is MethodInvocation) {
        if (_scrollableTypes.contains(current.methodName.name)) return current;
      }
      // Stop at widget boundary (another widget or method declaration)
      if (current is MethodDeclaration) break;
      current = current.parent;
    }
    return null;
  }

  /// Checks if the scrollable widget has physics: NeverScrollableScrollPhysics.
  bool _hasNeverScrollablePhysics(AstNode scrollableNode) {
    ArgumentList? argList;

    if (scrollableNode is InstanceCreationExpression) {
      argList = scrollableNode.argumentList;
    } else if (scrollableNode is MethodInvocation) {
      argList = scrollableNode.argumentList;
    }

    if (argList == null) return false;

    for (final arg in argList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'physics') {
        final String exprSource = arg.argumentExpression
            .toSource()
            .toLowerCase();
        if (_neverScrollablePhysicsPattern.hasMatch(exprSource)) {
          return true;
        }
      }
    }
    return false;
  }
}

/// Warns when ListView with uniform items doesn't specify itemExtent.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v4
///
/// When all items have the same height, specifying itemExtent improves
/// scroll performance by avoiding per-item layout calculations.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: 100,
///   itemBuilder: (context, i) => ListTile(...), // All same height
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: 100,
///   itemExtent: 56.0, // Standard ListTile height
///   itemBuilder: (context, i) => ListTile(...),
/// )
/// ```
class PreferItemExtentRule extends SaropaLintRule {
  PreferItemExtentRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_item_extent',
    '[prefer_item_extent] ListView without itemExtent recalculates layout on every scroll. When all items have the same height, specifying itemExtent improves scroll performance by avoiding per-item layout calculations. If heights differ by index, use itemExtentBuilder (Flutter 3.16+) instead of omitting extent metadata. {v4}',
    correctionMessage:
        'Add itemExtent when every row has the same height, or itemExtentBuilder when extents vary by index. Verify with tests.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName != 'ListView') return;

      // Check if using builder constructor
      final String? constructorName = node.constructorName.name?.name;
      if (constructorName != 'builder' && constructorName != 'separated') {
        return;
      }

      // Check if itemExtent, prototypeItem, or itemExtentBuilder is specified
      bool hasItemExtent = false;
      bool hasPrototypeItem = false;
      bool hasItemExtentBuilder = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'itemExtent') hasItemExtent = true;
          if (argName == 'prototypeItem') hasPrototypeItem = true;
          if (argName == 'itemExtentBuilder') hasItemExtentBuilder = true;
        }
      }

      if (!hasItemExtent && !hasPrototypeItem && !hasItemExtentBuilder) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when ListView doesn't use prototypeItem for consistent sizing.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v4
///
/// prototypeItem allows Flutter to determine item sizes from a single
/// prototype widget, which is more efficient than calculating each item.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   itemBuilder: (context, i) => MyCard(items[i]),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   prototypeItem: MyCard(items.first), // For consistent sizing
///   itemBuilder: (context, i) => MyCard(items[i]),
/// )
/// ```
class PreferPrototypeItemRule extends SaropaLintRule {
  PreferPrototypeItemRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_prototype_item',
    '[prefer_prototype_item] ListView.builder without prototypeItem measures each child separately. prototypeItem allows Flutter to determine item sizes from a single prototype widget, which is more efficient than calculating each item. When row heights differ by index, prefer itemExtentBuilder over prototypeItem. {v4}',
    correctionMessage:
        'Add prototypeItem if rows share one layout shape, or itemExtentBuilder when each index needs a different extent.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName != 'ListView') return;

      // Check if using builder or separated constructor
      final String? constructorName = node.constructorName.name?.name;
      if (constructorName != 'builder' && constructorName != 'separated') {
        return;
      }

      // Check if prototypeItem, itemExtent, or itemExtentBuilder is specified
      bool hasPrototypeItem = false;
      bool hasItemExtent = false;
      bool hasItemExtentBuilder = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'prototypeItem') hasPrototypeItem = true;
          if (argName == 'itemExtent') hasItemExtent = true;
          if (argName == 'itemExtentBuilder') hasItemExtentBuilder = true;
        }
      }

      if (!hasPrototypeItem && !hasItemExtent && !hasItemExtentBuilder) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when ReorderableListView items don't have keys.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v3
///
/// ReorderableListView requires each item to have a unique key to properly
/// track items during reordering. Without keys, reordering will not work
/// correctly and may cause visual glitches or data corruption.
///
/// **BAD:**
/// ```dart
/// ReorderableListView(
///   children: items.map((item) => ListTile(
///     title: Text(item.name), // Missing key!
///   )).toList(),
///   onReorder: (old, new) => ...,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ReorderableListView(
///   children: items.map((item) => ListTile(
///     key: ValueKey(item.id),
///     title: Text(item.name),
///   )).toList(),
///   onReorder: (old, new) => ...,
/// )
/// ```
class RequireKeyForReorderableRule extends SaropaLintRule {
  RequireKeyForReorderableRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'require_key_for_reorderable',
    '[require_key_for_reorderable] Without unique keys, reordering fails '
        'silently or shows wrong items after drag-and-drop. {v3}',
    correctionMessage: 'Add a key parameter (e.g., ValueKey) to each item.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _reorderableTypes = <String>{
    'ReorderableListView',
    'ReorderableList',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (!_reorderableTypes.contains(typeName)) return;

      // Check for children argument or itemBuilder
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;

          if (argName == 'children') {
            _checkChildrenForKeys(arg.argumentExpression, reporter);
          } else if (argName == 'itemBuilder') {
            _checkItemBuilderForKeys(arg.argumentExpression, reporter);
          }
        }
      }
    });
  }

  void _checkChildrenForKeys(
    Expression childrenExpr,
    SaropaDiagnosticReporter reporter,
  ) {
    if (childrenExpr is ListLiteral) {
      for (final CollectionElement element in childrenExpr.elements) {
        if (element is InstanceCreationExpression) {
          if (!_hasKeyArgument(element.argumentList)) {
            reporter.atNode(element);
          }
        }
      }
    } else if (childrenExpr is MethodInvocation) {
      // Check for .map(...).toList() pattern
      if (childrenExpr.methodName.name == 'toList') {
        final Expression? target = childrenExpr.target;
        if (target is MethodInvocation && target.methodName.name == 'map') {
          _checkMapCallback(target, reporter);
        }
      } else if (childrenExpr.methodName.name == 'map') {
        _checkMapCallback(childrenExpr, reporter);
      }
    }
  }

  void _checkMapCallback(
    MethodInvocation mapInvocation,
    SaropaDiagnosticReporter reporter,
  ) {
    if (mapInvocation.argumentList.arguments.isNotEmpty) {
      final Expression callback =
          mapInvocation.argumentList.arguments.first.argumentExpression;
      if (callback is FunctionExpression) {
        _checkBuilderBodyForKey(callback.body, reporter);
      }
    }
  }

  void _checkItemBuilderForKeys(
    Expression builderExpr,
    SaropaDiagnosticReporter reporter,
  ) {
    if (builderExpr is FunctionExpression) {
      _checkBuilderBodyForKey(builderExpr.body, reporter);
    }
  }

  void _checkBuilderBodyForKey(
    FunctionBody body,
    SaropaDiagnosticReporter reporter,
  ) {
    if (body is ExpressionFunctionBody) {
      final Expression expr = body.expression;
      if (expr is InstanceCreationExpression) {
        if (!_hasKeyArgument(expr.argumentList)) {
          reporter.atNode(expr);
        }
      }
    } else if (body is BlockFunctionBody) {
      body.block.visitChildren(_ReturnKeyVisitor(reporter, code));
    }
  }

  bool _hasKeyArgument(ArgumentList args) {
    for (final Argument arg in args.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'key') {
        return true;
      }
    }
    return false;
  }
}

class _ReturnKeyVisitor extends RecursiveAstVisitor<void> {
  _ReturnKeyVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitReturnStatement(ReturnStatement node) {
    final Expression? expr = node.expression;
    if (expr is InstanceCreationExpression) {
      bool hasKey = false;
      for (final Argument arg in expr.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'key') {
          hasKey = true;
          break;
        }
      }
      if (!hasKey) {
        reporter.atNode(expr);
      }
    }
    super.visitReturnStatement(node);
  }
}

/// Warns when long lists have addAutomaticKeepAlives enabled (default).
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v3
///
/// addAutomaticKeepAlives: true (the default) keeps list items alive in
/// memory even when scrolled off-screen. For long lists, this can cause
/// excessive memory usage. Set it to false for better memory efficiency.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: 1000, // Long list with automatic keep-alives
///   itemBuilder: (context, i) => ExpensiveWidget(items[i]),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: 1000,
///   addAutomaticKeepAlives: false, // Better memory usage
///   itemBuilder: (context, i) => ExpensiveWidget(items[i]),
/// )
/// ```
class RequireAddAutomaticKeepAlivesOffRule extends SaropaLintRule {
  RequireAddAutomaticKeepAlivesOffRule() : super(code: _code);

  @override
  List<String> get configAliases => const <String>[
    'require_addAutomaticKeepAlives_off',
  ];

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_add_automatic_keep_alives_off',
    '[require_add_automatic_keep_alives_off] Long lists with addAutomaticKeepAlives: true (default) can cause memory issues. addAutomaticKeepAlives: true (the default) keeps list items alive in memory even when scrolled off-screen. For long lists, this can cause excessive memory usage. Set it to false to improve memory efficiency. {v3}',
    correctionMessage:
        'Add addAutomaticKeepAlives: false to improve memory efficiency. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _listTypes = <String>{'ListView', 'GridView'};

  /// Threshold for considering a list "long"
  static const int _longListThreshold = 50;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (!_listTypes.contains(typeName)) return;

      // Check if using builder constructor (implies potentially large list)
      final String? constructorName = node.constructorName.name?.name;
      if (constructorName != 'builder') return;

      // Check arguments
      bool hasAddAutomaticKeepAlives = false;
      int? itemCount;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'addAutomaticKeepAlives') {
            hasAddAutomaticKeepAlives = true;
          } else if (argName == 'itemCount') {
            final Expression countExpr = arg.argumentExpression;
            if (countExpr is IntegerLiteral) {
              itemCount = countExpr.value;
            }
          }
        }
      }

      // Only warn if itemCount is known and large, or if using builder pattern
      // (which typically implies dynamic/large lists)
      if (!hasAddAutomaticKeepAlives) {
        if (itemCount != null && itemCount >= _longListThreshold) {
          reporter.atNode(node.constructorName, code);
        }
      }
    });
  }
}

// =============================================================================
// QUICK FIXES
// =============================================================================

// =============================================================================
// prefer_sliverfillremaining_for_empty
// =============================================================================

/// Warns when empty state widgets in CustomScrollView are not wrapped in
/// SliverFillRemaining.
///
/// Since: v4.15.0 | Rule version: v1
///
/// When displaying empty state content (Center, "no items", "empty") inside
/// a CustomScrollView, you must wrap it in SliverFillRemaining so it fills
/// the remaining viewport space. Using SliverToBoxAdapter for empty states
/// results in the message sitting at the top of the scroll area rather than
/// being vertically centered.
///
/// **BAD:**
/// ```dart
/// CustomScrollView(
///   slivers: [
///     SliverToBoxAdapter(child: Center(child: Text('No items'))),
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// CustomScrollView(
///   slivers: [
///     SliverFillRemaining(child: Center(child: Text('No items'))),
///   ],
/// )
/// ```
class PreferSliverFillRemainingForEmptyRule extends SaropaLintRule {
  PreferSliverFillRemainingForEmptyRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceSliverToBoxAdapterFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'prefer_sliverfillremaining_for_empty',
    '[prefer_sliverfillremaining_for_empty] Empty state widget in '
        'CustomScrollView uses SliverToBoxAdapter instead of '
        'SliverFillRemaining. The empty state content will sit at the top '
        'of the scroll area rather than being centered in the viewport. '
        'SliverFillRemaining expands to fill remaining space, giving a '
        'proper centered empty state experience. {v1}',
    correctionMessage:
        'Wrap empty state content in SliverFillRemaining instead of '
        'SliverToBoxAdapter for proper vertical centering.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Keywords in child content that suggest an empty state.
  static const Set<String> _emptyStateIndicators = <String>{
    'empty',
    'no items',
    'no results',
    'nothing',
    'no data',
    'not found',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'SliverToBoxAdapter') return;

      // Check if child contains empty state indicators
      final String childSource = node.toSource().toLowerCase();

      bool hasEmptyIndicator = false;
      for (final String indicator in _emptyStateIndicators) {
        if (childSource.contains(indicator)) {
          hasEmptyIndicator = true;
          break;
        }
      }

      // Also check for Center wrapping text (common empty state)
      if (!hasEmptyIndicator) {
        if (childSource.contains('center(') && childSource.contains('text(')) {
          // Only flag if inside a CustomScrollView slivers list
          AstNode? current = node.parent;
          while (current != null) {
            if (current is InstanceCreationExpression) {
              final String parentType =
                  current.constructorName.type.name.lexeme;
              if (parentType == 'CustomScrollView') {
                hasEmptyIndicator = true;
                break;
              }
            }
            current = current.parent;
          }
        }
      }

      if (!hasEmptyIndicator) return;

      // Verify it's inside a CustomScrollView
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String parentType = current.constructorName.type.name.lexeme;
          if (parentType == 'CustomScrollView') {
            reporter.atNode(node.constructorName, code);
            return;
          }
        }
        current = current.parent;
      }
    });
  }
}

// =============================================================================
// avoid_infinite_scroll_duplicate_requests
// =============================================================================

/// Warns when scroll listeners load data without a loading guard.
///
/// Since: v4.15.0 | Rule version: v1
///
/// Infinite scroll implementations that trigger data loading from a scroll
/// listener without checking an `isLoading` flag will fire multiple
/// simultaneous requests as the user scrolls. This wastes bandwidth,
/// causes duplicate items, and may trigger API rate limits. Always check
/// a loading flag before requesting the next page.
///
/// **BAD:**
/// ```dart
/// _scrollController.addListener(() {
///   if (_scrollController.position.pixels >=
///       _scrollController.position.maxScrollExtent) {
///     loadNextPage();
///   }
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// _scrollController.addListener(() {
///   if (!_isLoading &&
///       _scrollController.position.pixels >=
///           _scrollController.position.maxScrollExtent) {
///     loadNextPage();
///   }
/// });
/// ```
class AvoidInfiniteScrollDuplicateRequestsRule extends SaropaLintRule {
  AvoidInfiniteScrollDuplicateRequestsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_infinite_scroll_duplicate_requests',
    '[avoid_infinite_scroll_duplicate_requests] Scroll listener triggers '
        'data loading without a loading guard. When the user scrolls to the '
        'bottom, this fires multiple simultaneous requests because the '
        'listener fires continuously while at max extent. This wastes '
        'bandwidth, causes duplicate items in the list, and may trigger API '
        'rate limits. Check an isLoading flag before loading. {v1}',
    correctionMessage:
        'Add an isLoading/isFetching guard check before calling the load '
        'function in your scroll listener.',
    severity: DiagnosticSeverity.WARNING,
  );

  static final RegExp _scrollControllerTargetPattern = RegExp(
    r'scroll|controller',
    caseSensitive: false,
  );
  static final RegExp _maxScrollExtentPattern = RegExp(r'\bmaxScrollExtent\b');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'addListener') return;

      final Expression? target = node.target;
      if (target == null ||
          !_scrollControllerTargetPattern.hasMatch(extractTargetName(target))) {
        return;
      }

      // Check callback body for maxScrollExtent without loading guard
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final String callbackSource = args.first.toSource();
      if (!_maxScrollExtentPattern.hasMatch(callbackSource)) return;

      // Check for loading guard patterns
      if (callbackSource.contains('isLoading') ||
          callbackSource.contains('_isLoading') ||
          callbackSource.contains('isFetching') ||
          callbackSource.contains('_isFetching') ||
          callbackSource.contains('loading') ||
          callbackSource.contains('hasMore') ||
          callbackSource.contains('_hasMore')) {
        return; // Has loading guard, OK
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// prefer_infinite_scroll_preload
// =============================================================================

/// Warns when infinite scroll triggers loading only at 100% scroll extent.
///
/// Since: v4.15.0 | Rule version: v1
///
/// Loading the next page only when the user reaches the very bottom of the
/// list causes a visible pause while data loads. Preload the next page at
/// 70-80% scroll progress so content is ready before the user reaches the
/// end. This creates a seamless infinite scroll experience.
///
/// **BAD:**
/// ```dart
/// if (position.pixels == position.maxScrollExtent) {
///   loadNextPage();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// if (position.pixels >= position.maxScrollExtent * 0.8) {
///   loadNextPage();
/// }
/// ```
class PreferInfiniteScrollPreloadRule extends SaropaLintRule {
  PreferInfiniteScrollPreloadRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_infinite_scroll_preload',
    '[prefer_infinite_scroll_preload] Infinite scroll loads next page '
        'only at 100%% scroll extent. Users see a loading spinner and must '
        'wait for content. Preload the next page at 70-80%% scroll progress '
        'so data arrives before the user reaches the end. This creates a '
        'seamless experience without visible pauses. Use '
        'position.pixels >= position.maxScrollExtent * 0.8 as threshold. {v1}',
    correctionMessage:
        'Trigger loading at 70-80%% scroll extent (e.g., '
        'position.pixels >= position.maxScrollExtent * 0.8) instead of '
        'waiting for the exact bottom.',
    severity: DiagnosticSeverity.INFO,
  );

  static final RegExp _maxScrollExtentInSourcePattern = RegExp(
    r'\bmaxScrollExtent\b',
  );
  static final RegExp _thresholdPattern = RegExp(r'\*|-\s*');
  static final List<RegExp> _scrollListenerContextPatterns = <RegExp>[
    RegExp(r'\baddListener\b'),
    RegExp(r'\bonNotification\b'),
    RegExp(r'\bScrollNotification\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final String nodeSource = node.toSource();

      if (!_maxScrollExtentInSourcePattern.hasMatch(nodeSource)) return;

      if (node.operator.lexeme != '==' && node.operator.lexeme != '>=') {
        return;
      }

      if (node.operator.lexeme == '>=') {
        if (_thresholdPattern.hasMatch(nodeSource)) return;
      }

      AstNode? current = node.parent;
      while (current != null) {
        if (current is FunctionBody) {
          final String bodySource = current.toSource();
          if (_scrollListenerContextPatterns.any(
            (re) => re.hasMatch(bodySource),
          )) {
            reporter.atNode(node);
            return;
          }
          break;
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when ListView.builder or GridView.builder uses a bulk-loaded list
/// length as itemCount without pagination.
///
/// **Category:** Scroll & list performance (OOM prevention).
/// **Since:** v4.14.0 | **Rule version:** v1
///
/// Loading all items and passing length to itemCount keeps the full list in
/// memory and can cause OOM and jank. Prefer PagedListView or cursor-based
/// pagination. Uses a heuristic: variable names like `allProducts`, `items`,
/// or names starting with `all` are treated as potentially bulk-loaded; small
/// lists (e.g. categories) may be false positives. Suppressed when the project
/// uses `infinite_scroll_pagination` or when pagination is detected in scope.
///
/// **Bad:**
/// ```dart
/// ListView.builder(
///   itemCount: allProducts.length,
///   itemBuilder: (context, i) => ProductCard(allProducts[i]),
/// );
/// ```
///
/// **Good:**
/// ```dart
/// PagedListView<int, Product>(
///   pagingController: _pagingController,
///   builderDelegate: PagedChildBuilderDelegate<Product>(
///     itemBuilder: (context, item, index) => ProductCard(item),
///   ),
/// );
/// ```
class RequirePaginationForLargeListsRule extends SaropaLintRule {
  RequirePaginationForLargeListsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'require_pagination_for_large_lists',
    '[require_pagination_for_large_lists] ListView/GridView builder uses '
        'itemCount from a list that may be bulk-loaded, risking OOM and slow '
        'UI. Use PagedListView (infinite_scroll_pagination) or cursor-based '
        'pagination to load items in pages. {v1}',
    correctionMessage:
        'Use PagedListView with PagingController (package:infinite_scroll_pagination) '
        'or implement cursor-based pagination to avoid loading all items at once.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _builderTypes = <String>{'ListView', 'GridView'};

  /// Variable names that commonly denote bulk-loaded data (heuristic).
  static const Set<String> _bulkListNames = <String>{
    'allProducts',
    'allItems',
    'allPosts',
    'allUsers',
    'allData',
    'products',
    'items',
    'posts',
    'entries',
    'list',
    'data',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final path = context.filePath;
    if (ProjectContext.hasDependency(path, 'infinite_scroll_pagination')) {
      return;
    }

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final typeName = node.constructorName.type.name.lexeme;
      if (!_builderTypes.contains(typeName)) return;
      if (node.constructorName.name?.name != 'builder') return;

      final itemCountArg = _getItemCountArgument(node);
      if (itemCountArg == null) return;
      if (!_isLengthFromBulkList(itemCountArg)) return;
      if (_hasPaginationPattern(context.fileContent, node)) return;

      reporter.atNode(node);
    });
  }

  NamedArgument? _getItemCountArgument(InstanceCreationExpression node) {
    for (final arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'itemCount') {
        return arg;
      }
    }
    return null;
  }

  bool _isLengthFromBulkList(NamedArgument itemCountArg) {
    final expr = itemCountArg.argumentExpression;
    if (expr is! PropertyAccess) return false;
    if (expr.propertyName.name != 'length') return false;
    final target = expr.target;
    if (target is SimpleIdentifier) {
      final name = target.name;
      if (_bulkListNames.contains(name)) return true;
      if (name.startsWith('all') && name.length > 3) return true;
    }
    return false;
  }

  bool _hasPaginationPattern(String content, InstanceCreationExpression node) {
    // Check if this list is inside a PagedListView or has pagination in scope.
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final typeName = current.constructorName.type.name.lexeme;
        if (typeName == 'PagedListView' || typeName == 'PagingController') {
          return true;
        }
        for (final arg in current.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'pagingController') {
            return true;
          }
        }
      }
      current = current.parent;
    }
    return content.contains('PagingController') ||
        content.contains('PagedListView');
  }
}

/// Warns when ListView.builder or GridView.builder does not specify cacheExtent.
///
/// Since: v4.13.0 | Rule version: v1
///
/// **Purpose for developers:** Tuning [cacheExtent](https://api.flutter.dev/flutter/widgets/ScrollView/cacheExtent.html)
/// controls how many off-screen items are kept in memory. The default (viewport-based)
/// may be suboptimal for long lists or large items; setting it explicitly improves
/// predictable scroll performance and can reduce jank. Applies to ListView.builder
/// and ListView.separated, and GridView.builder / GridView.separated only (not
/// default constructors). No heuristics: exact type and constructor name checks only.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: 1000,
///   itemBuilder: (context, i) => ListTile(title: Text('$i')),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: 1000,
///   cacheExtent: 500,
///   itemBuilder: (context, i) => ListTile(title: Text('$i')),
/// )
/// ```
class PreferCacheExtentRule extends SaropaLintRule {
  PreferCacheExtentRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_cache_extent',
    '[prefer_cache_extent] ListView/GridView builder should specify cacheExtent for predictable scroll performance. Default cacheExtent may be suboptimal for long lists. {v1}',
    correctionMessage:
        'Add cacheExtent to tune how many off-screen items are cached. Use a value appropriate for your item size and viewport.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _builderTypes = <String>{'ListView', 'GridView'};
  static const Set<String> _builderConstructors = <String>{
    'builder',
    'separated',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_builderTypes.contains(typeName)) return;

      final String? constructorName = node.constructorName.name?.name;
      if (constructorName == null ||
          !_builderConstructors.contains(constructorName)) {
        return;
      }

      bool hasCacheExtent = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'cacheExtent') {
          hasCacheExtent = true;
          break;
        }
      }

      if (!hasCacheExtent) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

// =============================================================================
// prefer_sliver_for_mixed_scroll
// =============================================================================

/// Suggests CustomScrollView with slivers when mixing scroll and non-scroll content.
///
/// **Bad:** ListView/GridView inside Column with other widgets (shrinkWrap).
///
/// **Good:** `CustomScrollView(slivers: [SliverList(...), SliverToBoxAdapter(...)])`.
class PreferSliverForMixedScrollRule extends SaropaLintRule {
  PreferSliverForMixedScrollRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_sliver_for_mixed_scroll',
    '[prefer_sliver_for_mixed_scroll] ListView/GridView with shrinkWrap in '
        'Column. Prefer CustomScrollView with slivers for mixed scroll content.',
    correctionMessage:
        'Use CustomScrollView and slivers (SliverList, SliverToBoxAdapter) instead.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String name = node.constructorName.type.name.lexeme;
      if (name != 'ListView' && name != 'GridView') return;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'shrinkWrap') {
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}
