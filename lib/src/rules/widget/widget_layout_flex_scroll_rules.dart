// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Module overview (comment coverage pass).
/// comment-coverage: module overview (batch).
///
/// Saropa lint rule implementations grouped under `widget/`.
///
/// Saropa custom lints: rules register in `lib/src/rules/all_rules.dart`
/// and tiers in `lib/src/tiers.dart` where applicable; see `plans/PLAN_comment_coverage.md`.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:meta/meta.dart';

import '../../flutter_widget_utils.dart';
import '../../saropa_lint_rule.dart';
import '../../widget_ancestor_utils.dart';
import 'listview_item_helper_lookup.dart';
import '../../fixes/widget_layout/add_automatic_keep_alive_client_mixin_fix.dart';
import '../../fixes/widget_layout/add_clamping_scroll_physics_fix.dart';
import '../../fixes/widget_layout/add_item_extent_placeholder_fix.dart';
import '../../fixes/widget_layout/add_never_scrollable_physics_fix.dart';
import '../../fixes/widget_layout/prepend_sliver_to_class_name_fix.dart';
import '../../fixes/widget_layout/replace_expanded_empty_child_with_spacer_fix.dart';
import '../../fixes/widget_layout/replace_row_constructor_with_wrap_fix.dart';
import '../../fixes/widget_layout/replace_sliver_child_list_delegate_with_builder_delegate_fix.dart';
import '../../fixes/widget_layout/replace_shrink_wrap_true_with_false_fix.dart';
import '../../fixes/widget_layout/single_child_scrollview_column_to_listview_fix.dart';
import '../../fixes/widget_layout/unwrap_expanded_or_flexible_child_fix.dart';
import '../../fixes/widget_layout/unwrap_single_child_column_or_row_fix.dart';
import '../../fixes/widget_layout/wrap_listview_in_sliver_to_box_adapter_fix.dart';
import '../../fixes/widget_layout/wrap_scrollable_in_expanded_fix.dart';
import '../../fixes/widget_layout/wrap_scrollable_in_sized_box_height_fix.dart';

class AvoidExpandedAsSpacerRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceExpandedEmptyChildWithSpacerFix(context: context),
  ];
  AvoidExpandedAsSpacerRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_expanded_as_spacer',
    '[avoid_expanded_as_spacer] Use Spacer() instead of Expanded with empty child. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Replace Expanded(child: SizedBox/Container()) with Spacer(). Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorName = node.constructorName.type.name.lexeme;
      if (constructorName != 'Expanded') return;

      // Find the child argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'child') {
          final Expression childExpr = arg.argumentExpression;

          // Check if child is SizedBox() or Container() with no meaningful content
          if (childExpr is InstanceCreationExpression) {
            final String childType = childExpr.constructorName.type.name.lexeme;
            if (childType == 'SizedBox' || childType == 'Container') {
              // Check if it has no child argument (empty)
              final bool hasChild = childExpr.argumentList.arguments.any(
                (Argument e) => e is NamedArgument && e.name.lexeme == 'child',
              );
              if (!hasChild) {
                reporter.atNode(node);
              }
            }
          }
        }
      }
    });
  }
}

/// Warns when Flexible or Expanded is used outside of a Flex widget.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Flexible and Expanded widgets only work inside Row, Column, or Flex.
/// Using them elsewhere has no effect and indicates a bug.
///
/// Example of **bad** code:
/// ```dart
/// Stack(
///   children: [
///     Expanded(child: Text('Hello')),  // Expanded does nothing here
///   ],
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// Column(
///   children: [
///     Expanded(child: Text('Hello')),  // Correct usage
///   ],
/// )
/// ```
class AvoidFlexibleOutsideFlexRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapExpandedOrFlexibleChildFix(context: context),
  ];
  AvoidFlexibleOutsideFlexRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_flexible_outside_flex',
    '[avoid_flexible_outside_flex] The Flexible or Expanded widget is being used outside of a Row, Column, or Flex parent. This breaks layout expectations and can cause runtime errors or unexpected UI behavior, as Flexible/Expanded are only designed to work within Flex-based widgets. Using them elsewhere will not provide the intended flexible sizing and may result in layout exceptions. {v6}',
    correctionMessage:
        'Wrap Flexible or Expanded widgets only inside Row, Column, or Flex parents. Refactor your widget tree so that Flexible/Expanded are direct children of a Flex-based widget, ensuring proper layout behavior and avoiding runtime errors. See Flutter documentation on Flex widgets for correct usage patterns.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _flexibleWidgets = <String>{'Flexible', 'Expanded'};
  static const Set<String> _flexWidgets = <String>{'Row', 'Column', 'Flex'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName == null ||
          !_flexibleWidgets.contains(constructorName)) {
        return;
      }

      // Walk up the tree to find the parent widget
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String? parentName = current.constructorName.type.element?.name;
          if (parentName != null && _flexWidgets.contains(parentName)) {
            return; // Found valid Flex parent
          }
          // Found another widget that's not a Flex, warn
          reporter.atNode(node);
          return;
        }
        current = current.parent;
      }

      // Reached top without finding Flex parent
      reporter.atNode(node);
    });
  }
}

/// Warns when an Image widget is wrapped in Opacity instead of using Image.color.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Example of **bad** code:
/// ```dart
/// Opacity(
///   opacity: 0.5,
///   child: Image.asset('icon.png'),
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// Image.asset(
///   'icon.png',
///   color: Colors.white.withOpacity(0.5),
///   colorBlendMode: BlendMode.modulate,
/// )
/// ```
class AvoidShrinkWrapInListsRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceShrinkWrapTrueWithFalseFix(context: context),
  ];
  AvoidShrinkWrapInListsRule() : super(code: _code);
  @override
  bool get usesTypeResolution => true;

  // Deprecated: this rule flags shrinkWrap: true on a scrollable nested in
  // another scrollable but does NOT exempt physics: NeverScrollableScrollPhysics,
  // so it false-positives on the safe nested-with-NeverScrollable pattern that
  // avoid_shrink_wrap_expensive correctly stays quiet on. It is a strictly
  // worse duplicate of the canonical avoid_shrink_wrap_expensive. Deprecation
  // excludes it from freshly generated tier configs (see lifecycleFilteredRules).
  @override
  RuleStatus get ruleStatus => RuleStatus.deprecated;

  static const LintCode _code = LintCode(
    'avoid_shrink_wrap_in_lists',
    "[avoid_shrink_wrap_in_lists] Using 'shrinkWrap: true' inside a nested scrollable (such as a ListView within another scrollable) can cause significant performance issues. It forces the inner list to compute the size of all its children, leading to poor scroll performance and increased memory usage, especially with large or dynamic lists. {v4}",
    correctionMessage:
        'Avoid using shrinkWrap: true in nested scrollables. Instead, provide a fixed height for the inner list using SizedBox, or use Expanded/Flexible within a Flex parent. This ensures efficient rendering and smooth scrolling. See Flutter documentation for guidance on nested scrollables and performance best practices.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _scrollableWidgets = <String>{
    'ListView',
    'GridView',
    'CustomScrollView',
    'SingleChildScrollView',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName == null) return;

      if (!_scrollableWidgets.contains(constructorName)) return;

      // Check for shrinkWrap: true
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'shrinkWrap') {
          final expr = arg.argumentExpression;
          if (expr is BooleanLiteral && expr.value) {
            // Check if inside another scrollable
            AstNode? parent = node.parent;
            while (parent != null) {
              if (parent is InstanceCreationExpression) {
                final String? parentConstructor =
                    parent.constructorName.type.element?.name;
                if (parentConstructor != null &&
                    _scrollableWidgets.contains(parentConstructor)) {
                  reporter.atNode(arg);
                  return;
                }
              }
              parent = parent.parent;
            }
          }
        }
      }
    });
  }
}

/// Warns when a Column or Row has only a single child.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// Column(children: [Text('Hello')])
/// ```
///
/// Example of **good** code:
/// ```dart
/// Text('Hello')  // or use Align/Center if alignment needed
/// ```
class AvoidSingleChildColumnRowRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapSingleChildColumnOrRowFix(context: context),
  ];
  AvoidSingleChildColumnRowRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_single_child_column_row',
    '[avoid_single_child_column_row] Column/Row with single child is unnecessary. A Column or Row has only a single child. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v5}',
    correctionMessage:
        'Use the child directly or Align/Center for alignment. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorName = node.constructorName.type.name.lexeme;
      if (constructorName != 'Column' && constructorName != 'Row') return;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'children') {
          final Expression value = arg.argumentExpression;
          if (value is ListLiteral) {
            // Only flag if there's exactly one static element and no
            // dynamic elements. Spreads, collection-if, and collection-for
            // can all produce varying child counts at runtime.
            int staticCount = 0;
            bool hasDynamicElement = false;

            for (final CollectionElement element in value.elements) {
              if (element is SpreadElement ||
                  element is IfElement ||
                  element is ForElement) {
                hasDynamicElement = true;
              } else {
                staticCount++;
              }
            }

            // Only report if: single static element AND no dynamic elements
            if (staticCount == 1 && !hasDynamicElement) {
              reporter.atNode(node.constructorName, code);
            }
          }
        }
      }
    });
  }
}

/// Warns when a State class has a constructor body.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Example of **bad** code:
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   _MyWidgetState() {
///     // initialization code
///   }
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void initState() {
///     super.initState();
///     // initialization code
///   }
/// }
/// ```
class PreferSliverPrefixRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PrependSliverToClassNameFix(context: context),
  ];
  PreferSliverPrefixRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  @override
  String get exampleBad =>
      'class Header extends SliverPersistentHeaderDelegate {\n'
      '  // missing Sliver prefix\n'
      '}';

  @override
  String get exampleGood =>
      'class SliverHeader extends SliverPersistentHeaderDelegate {\n'
      '  // clear sliver intent\n'
      '}';

  static const LintCode _code = LintCode(
    'prefer_sliver_prefix',
    '[prefer_sliver_prefix] Prefixing sliver widget class names with Sliver is a naming convention. It does not affect widget behavior or performance. Enable via the stylistic tier. {v5}',
    correctionMessage:
        'Rename the class to start with "Sliver" (e.g., SliverHeader instead of Header) to communicate its sliver layout protocol.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _sliverBaseClasses = <String>{
    'SliverChildDelegate',
    'SliverChildBuilderDelegate',
    'SliverChildListDelegate',
    'SliverGridDelegate',
    'SliverGridDelegateWithFixedCrossAxisCount',
    'SliverGridDelegateWithMaxCrossAxisExtent',
    'SliverPersistentHeaderDelegate',
    'SliverMultiBoxAdaptorWidget',
    'RenderSliver',
    'RenderSliverBoxChildManager',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final String className = node.nameToken.lexeme;

      // Skip if already has Sliver prefix
      if (className.startsWith('Sliver')) return;

      // Check extends clause
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause != null) {
        final String superclass = extendsClause.superclass.name.lexeme;
        if (_sliverBaseClasses.contains(superclass) ||
            superclass.startsWith('Sliver')) {
          reporter.atNode(node);
          return;
        }
      }

      // Check implements clause
      final ImplementsClause? implementsClause = node.implementsClause;
      if (implementsClause != null) {
        for (final NamedType interface in implementsClause.interfaces) {
          final String interfaceName = interface.name.lexeme;
          if (_sliverBaseClasses.contains(interfaceName) ||
              interfaceName.startsWith('Sliver')) {
            reporter.atNode(node);
            return;
          }
        }
      }

      // Check with clause (mixins)
      final WithClause? withClause = node.withClause;
      if (withClause != null) {
        for (final NamedType mixin in withClause.mixinTypes) {
          final String mixinName = mixin.name.lexeme;
          if (_sliverBaseClasses.contains(mixinName) ||
              mixinName.startsWith('Sliver')) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });
  }
}

/// Warns when a Column is used inside SingleChildScrollView instead of ListView.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Example of **bad** code:
/// ```dart
/// SingleChildScrollView(
///   child: Column(children: items),
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// ListView(children: items)
/// ```
class PreferUsingListViewRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        SingleChildScrollViewColumnToListViewFix(context: context),
  ];
  PreferUsingListViewRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'prefer_using_list_view',
    '[prefer_using_list_view] Column inside SingleChildScrollView. A "Column" is being used inside a "SingleChildScrollView" Flutter to pre-render the entire list, bypassing "Lazy Loading" optimizations. This layout configuration can also trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Refactor this layout into a single "ListView" to leverage viewport-based optimizations and memory management. To maintain the layout logic of a "Column" with a "spacing" property, use the "ListView.separated" constructor; this allows you to define a "separatorBuilder" that injects consistent spacing only between elements, effectively replacing manual "SizedBox" additions or the "spacing" attribute. Ensure the new "ListView" is wrapped in a "Flexible" or "Expanded" widget if it resides within a "Flex" container to avoid unbounded height errors. This transition ensures that off-screen items are lazily loaded and disposed of, preventing "RenderFlex" overflows and significantly improving scrolling performance on resource-constrained devices.',
    severity: DiagnosticSeverity.WARNING,
  );
  @override
  bool get usesTypeResolution => true;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'SingleChildScrollView') return;

      // Find the child argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'child') {
          final Expression childExpr = arg.argumentExpression;
          if (_isColumnOrRow(childExpr)) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });
  }

  bool _isColumnOrRow(Expression expr) {
    if (expr is InstanceCreationExpression) {
      final String typeName = expr.constructorName.type.name.lexeme;
      return typeName == 'Column';
    }
    return false;
  }
}

/// Warns when ListView.builder omits scroll extent hints.
///
/// Since: v0.1.4 | Updated: v17.13.0 | Rule version: v8
///
/// Prefer `itemExtent` when every row has the same height, `prototypeItem`
/// when a single widget represents typical sizing, or `itemExtentBuilder`
/// (Flutter 3.16+, PR #131393) when each index may have a different extent.
///
/// `ListView.separated` is intentionally NOT targeted: its constructor
/// signature does not declare `itemExtent`, `prototypeItem`, or
/// `itemExtentBuilder` (an extent applied to items would also apply to
/// separators, which never share a uniform extent), so any diagnostic on
/// `.separated` would be unfixable. See archived bug
/// `avoid_listview_without_item_extent_false_positive_listview_separated_unfixable.md`.
///
/// Not reported: `shrinkWrap: true`, and lists whose rows size themselves
/// (`*ListTile`, `Expansion*`, `*Expandable`, including named constructors such
/// as `SwitchListTile.adaptive`). The row may be built directly, held in a local
/// variable, or returned by a method, function, or tear-off declared in the same
/// file (own, inherited, or static on another in-file type), or by any
/// expression whose static type is such a widget.
///
/// Still reported although the row may be self-sizing: rows from getters;
/// instance methods on another object (without a self-sizing static type);
/// closures held in fields or top-level variables; locals assigned after their
/// declaration; `??` and other operators; members reached through mixin
/// application classes, extension `on` types, or other files (including `part`
/// files) whose static return type is only `Widget`. Conversely, a top-level
/// function is matched even if a supertype from another file declares the same
/// name.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: 100,
///   itemBuilder: (c, i) => ListTile(title: Text('$i')),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: 100,
///   itemExtentBuilder: (index, _) => index.isEven ? 56.0 : 72.0,
///   itemBuilder: (c, i) => ListTile(title: Text('$i')),
/// )
/// ```
class AvoidListViewWithoutItemExtentRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddItemExtentPlaceholderFix(context: context),
  ];
  AvoidListViewWithoutItemExtentRule() : super(code: _code);
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_listview_without_item_extent',
    '[avoid_listview_without_item_extent] ListView.builder should specify itemExtent, prototypeItem, or itemExtentBuilder for predictable scroll layout. Omitting all three forces per-child layout measurement, which hurts jump/scrollbar accuracy and large-list performance (Flutter 3.16+ adds itemExtentBuilder for varying per-index heights). ListView.separated is excluded because its constructor does not accept these parameters. {v8}',
    correctionMessage:
        'Add itemExtent for uniform height, prototypeItem for a single representative size, or itemExtentBuilder when each index can have a different extent. Test on multiple screen sizes.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Resolved analysis (the IDE plugin) parses `ListView.builder(...)` as an
    // InstanceCreationExpression. Unresolved analysis (the scan CLI / tests,
    // which use parseString) parses the SAME source as a MethodInvocation —
    // the instance-creation rewrite only happens during resolution. Handle both
    // so the rule fires identically in either context; in resolved mode the
    // MethodInvocation hook never sees the constructor, so there is no double
    // report.
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (_shouldReportParts(
        node.constructorName.type.name.lexeme,
        node.constructorName.name?.name,
        node.argumentList,
      )) {
        reporter.atNode(node.constructorName, code);
      }
    });
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.realTarget;
      if (target is! SimpleIdentifier) return;
      if (_shouldReportParts(
        target.name,
        node.methodName.name,
        node.argumentList,
      )) {
        reporter.atNode(node.methodName, code);
      }
    });
  }

  /// Exposed for unit tests: the report decision from the unresolved
  /// `ListView.builder(...)` MethodInvocation shape (what parseString produces).
  @visibleForTesting
  static bool shouldReportForTesting(MethodInvocation node) {
    final Expression? target = node.realTarget;
    if (target is! SimpleIdentifier) return false;
    return _shouldReportParts(
      target.name,
      node.methodName.name,
      node.argumentList,
    );
  }

  /// Self-sizing item widgets for which no constant `itemExtent` can exist
  /// (optional subtitle = 1 vs 2 lines, expand/collapse changes height).
  static const Set<String> _selfSizingItemWidgets = <String>{
    'ListTile',
    'CheckboxListTile',
    'RadioListTile',
    'SwitchListTile',
    'AboutListTile',
    'ExpansionTile',
    'ExpansionPanel',
    'ExpansionPanelList',
  };

  static bool _shouldReportParts(
    String typeName,
    String? constructorName,
    ArgumentList argumentList,
  ) {
    // ListView.separated deliberately omitted: its constructor does not accept
    // itemExtent/prototypeItem/itemExtentBuilder (an extent would apply to items
    // AND separators, which never share one), so firing on .separated produced
    // an unfixable diagnostic.
    if (typeName != 'ListView' || constructorName != 'builder') return false;

    bool hasItemExtent = false;
    bool hasPrototypeItem = false;
    bool hasItemExtentBuilder = false;
    bool shrinkWrapTrue = false;
    Expression? itemBuilder;

    for (final Argument arg in argumentList.arguments) {
      if (arg is! NamedArgument) continue;
      final String name = arg.name.lexeme;
      if (name == 'itemExtent') hasItemExtent = true;
      if (name == 'prototypeItem') hasPrototypeItem = true;
      if (name == 'itemExtentBuilder') hasItemExtentBuilder = true;
      if (name == 'itemBuilder') itemBuilder = arg.argumentExpression;
      if (name == 'shrinkWrap') {
        final Expression v = arg.argumentExpression;
        if (v is BooleanLiteral && v.value) shrinkWrapTrue = true;
      }
    }

    // Any extent hint satisfies the rule, so skip the row inspection (and its
    // helper walk) entirely.
    if (hasItemExtent || hasPrototypeItem || hasItemExtentBuilder) return false;

    // shrinkWrap forces eager layout of every child REGARDLESS of physics, so
    // itemExtent's lazy-extent benefit is unobtainable. The earlier
    // `&& neverScrollablePhysics` over-narrowed this — a shrink-wrapped list
    // with default physics pays the same eager cost. (NeverScrollableScrollPhysics
    // is now sufficient-but-not-required; it is implied by shrinkWrap here.)
    if (shrinkWrapTrue) return false;

    // The item widget is self-sizing (ListTile with optional subtitle,
    // ExpansionTile, a Common*ListTile/PanelExpandable wrapper, …): there is no
    // correct constant extent, so the diagnostic would be unactionable.
    return !_buildsSelfSizingItem(itemBuilder);
  }

  /// True when [itemBuilder] returns (or branches to) a self-sizing item
  /// widget, for which no constant `itemExtent` is correct. Handles both an
  /// inline closure and a tear-off (`itemBuilder: _buildRow`).
  static bool _buildsSelfSizingItem(Expression? itemBuilder) {
    if (itemBuilder == null) return false;
    // Shared across the whole walk so recursive helpers cannot loop forever.
    final Set<AstNode> visited = <AstNode>{};
    if (itemBuilder is FunctionExpression) {
      return _bodyBuildsSelfSizing(itemBuilder.body, visited);
    }
    // A tear-off has no closure to inspect, so follow it to its declaration.
    final SameFileHelper? helper = _tearOffTarget(itemBuilder);
    return helper != null && _helperBuildsSelfSizing(helper, visited);
  }

  /// The same-file declaration behind `row`, `this.row`, or `Type.row`.
  static SameFileHelper? _tearOffTarget(Expression expr) {
    if (expr is SimpleIdentifier) {
      return SameFileHelper.lookUp(expr, expr.name)?.helper;
    }
    if (expr is PrefixedIdentifier) {
      return SameFileHelper.member(expr.prefix, expr.identifier.name);
    }
    if (expr is PropertyAccess) {
      return SameFileHelper.member(expr.realTarget, expr.propertyName.name);
    }
    return null;
  }

  /// True when any value returned by [body] is self-sizing. `any` (not `every`)
  /// because one variable-height row already rules out a constant extent.
  static bool _bodyBuildsSelfSizing(FunctionBody body, Set<AstNode> visited) {
    if (body is ExpressionFunctionBody) {
      return _expressionBuildsSelfSizing(body.expression, visited);
    }
    if (body is BlockFunctionBody) {
      final _ReturnExpressionFinder finder = _ReturnExpressionFinder();
      body.block.accept(finder);
      return finder.returnedExpressions.any(
        (Expression e) => _expressionBuildsSelfSizing(e, visited),
      );
    }
    return false;
  }

  /// A helper is self-sizing when it declares such a return type, or when its
  /// body returns such a widget (the usual `Widget _buildRow()` signature).
  static bool _helperBuildsSelfSizing(
    SameFileHelper helper,
    Set<AstNode> visited,
  ) {
    final TypeAnnotation? returnType = helper.returnType;
    if (returnType is NamedType &&
        _isSelfSizingTypeName(returnType.name.lexeme)) {
      return true;
    }
    // `add` is false for an already-inspected body: breaks recursion cycles.
    return visited.add(helper.body) &&
        _bodyBuildsSelfSizing(helper.body, visited);
  }

  /// True when the value [expr] produces is a self-sizing widget, judged by its
  /// static type (resolved ASTs) or by following its syntax (any AST).
  static bool _expressionBuildsSelfSizing(
    Expression expr,
    Set<AstNode> visited,
  ) {
    // Covers variables, function-typed values and helpers in other files; null
    // on unresolved ASTs.
    final String? typeName = expr.staticType?.element?.name;
    if (typeName != null && _isSelfSizingTypeName(typeName)) return true;

    if (expr is InstanceCreationExpression) {
      return _isSelfSizingTypeName(expr.constructorName.type.name.lexeme);
    }
    if (expr is MethodInvocation) {
      return _invocationBuildsSelfSizing(expr, visited);
    }
    // `final tile = ListTile(); return tile;` — follow the local's value.
    if (expr is SimpleIdentifier) {
      final Expression? value = SameFileHelper.lookUp(
        expr,
        expr.name,
      )?.initializer;
      return value != null &&
          visited.add(value) &&
          _expressionBuildsSelfSizing(value, visited);
    }
    // `r.subtitle == null ? OneLine(...) : TwoLine(...)` — either branch.
    if (expr is ConditionalExpression) {
      return _expressionBuildsSelfSizing(expr.thenExpression, visited) ||
          _expressionBuildsSelfSizing(expr.elseExpression, visited);
    }
    // Parentheses and switch expressions only wrap or select the real widget.
    if (expr is ParenthesizedExpression) {
      return _expressionBuildsSelfSizing(expr.expression, visited);
    }
    if (expr is SwitchExpression) {
      return expr.cases.any(
        (SwitchExpressionCase c) =>
            _expressionBuildsSelfSizing(c.expression, visited),
      );
    }
    return false;
  }

  /// Decides a call in return position: constructor-style build, same-file
  /// helper, or named constructor of a self-sizing widget.
  static bool _invocationBuildsSelfSizing(
    MethodInvocation call,
    Set<AstNode> visited,
  ) {
    // Unresolved ASTs parse a constructor call `ListTile(...)` as a
    // MethodInvocation, so a capitalized un-targeted callee is tested by name.
    final Expression? target = call.realTarget;
    final String name = call.methodName.name;
    if (target == null && _isCapitalized(name)) {
      return _isSelfSizingTypeName(name);
    }
    // `Widget _buildRow()` hides the tile behind a broad type: read the body.
    // A shadowing parameter or variable yields no helper.
    final SameFileHelper? helper = target == null
        ? SameFileHelper.lookUp(call, name)?.helper
        : SameFileHelper.member(target, name);
    if (helper != null) return _helperBuildsSelfSizing(helper, visited);

    // Unresolved `SwitchListTile.adaptive(...)` looks like a method call on the
    // type name.
    return target is SimpleIdentifier &&
        _isCapitalized(target.name) &&
        _isSelfSizingTypeName(target.name);
  }

  /// True for type-style names (leading uppercase letter).
  static bool _isCapitalized(String name) =>
      name.isNotEmpty &&
      name[0] == name[0].toUpperCase() &&
      name[0] != name[0].toLowerCase();

  static bool _isSelfSizingTypeName(String name) {
    if (_selfSizingItemWidgets.contains(name)) return true;
    // Project wrappers around self-sizing tiles/panels stay variable-height:
    // `CommonListTile` (optional subtitle), `CommonPanelExpandable` (expands).
    return name.endsWith('ListTile') ||
        name.contains('Expansion') ||
        name.endsWith('Expandable');
  }
}

/// Collects the expressions returned by a block function body (used to inspect
/// what an `itemBuilder` produces).
class _ReturnExpressionFinder extends RecursiveAstVisitor<void> {
  final List<Expression> returnedExpressions = <Expression>[];

  @override
  void visitReturnStatement(ReturnStatement node) {
    final Expression? value = node.expression;
    if (value != null) returnedExpressions.add(value);
    super.visitReturnStatement(node);
  }

  // Do not descend into nested closures — their returns are not the
  // itemBuilder's return.
  @override
  void visitFunctionExpression(FunctionExpression node) {}
}

/// Future rule: avoid-mediaquery-in-build
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Warns when MediaQuery.of is called directly in build method.
///
/// Example of **bad** code:
/// ```dart
/// Widget build(BuildContext context) {
///   final width = MediaQuery.of(context).size.width;  // Rebuilds on any MediaQuery change
///   return Container(width: width);
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// Widget build(BuildContext context) {
///   final width = MediaQuery.sizeOf(context).width;  // Only rebuilds on size change
///   return Container(width: width);
/// }
/// ```
class PreferSliverListDelegateRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceSliverChildListDelegateWithBuilderDelegateFix(context: context),
  ];
  PreferSliverListDelegateRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_sliver_list_delegate',
    '[prefer_sliver_list_delegate] Use SliverChildBuilderDelegate to improve performance with large lists. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Replace SliverChildListDelegate with SliverChildBuilderDelegate. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName == 'SliverChildListDelegate') {
        // Check if the list has many items
        final NodeList<Argument> args = node.argumentList.arguments;
        if (args.isNotEmpty) {
          final first = args.first;
          if (first is ListLiteral && first.elements.length > 10) {
            reporter.atNode(node.constructorName, code);
          }
        }
      }
    });
  }
}

/// Future rule: avoid-layout-builder-in-build
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Warns when LayoutBuilder is used inefficiently.
///
/// Example of **bad** code:
/// ```dart
/// LayoutBuilder(
///   builder: (context, constraints) {
///     return ExpensiveWidget();  // Rebuilds on every layout
///   },
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// LayoutBuilder(
///   builder: (context, constraints) {
///     return constraints.maxWidth > 600
///         ? const WideLayout()
///         : const NarrowLayout();
///   },
/// )
/// ```
class AvoidSingleChildScrollViewWithColumnRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddNeverScrollablePhysicsFix(context: context),
  ];
  AvoidSingleChildScrollViewWithColumnRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  // cspell:ignore singlechildscrollview
  static const LintCode _code = LintCode(
    'avoid_singlechildscrollview_with_column',
    '[avoid_singlechildscrollview_with_column] SingleChildScrollView with Column may cause layout issues. SingleChildScrollView wraps a Column with Expanded children. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Use ListView instead, or remove Expanded/Flexible children. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName == 'SingleChildScrollView') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'child') {
            final Expression child = arg.argumentExpression;
            if (child is InstanceCreationExpression) {
              final String childType = child.constructorName.type.name.lexeme;
              if (childType == 'Column' || childType == 'Row') {
                // Check for Expanded/Flexible children
                if (_hasFlexibleChildren(child)) {
                  reporter.atNode(node.constructorName, code);
                }
              }
            }
          }
        }
      }
    });
  }

  bool _hasFlexibleChildren(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'children') {
        final Expression childrenExpr = arg.argumentExpression;
        if (childrenExpr is ListLiteral) {
          for (final CollectionElement element in childrenExpr.elements) {
            if (element is InstanceCreationExpression) {
              final String name = element.constructorName.type.name.lexeme;
              if (name == 'Expanded' || name == 'Flexible') {
                return true;
              }
            }
          }
        }
      }
    }
    return false;
  }
}

/// Future rule: prefer-cached-network-image
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Warns when Image.network is used instead of CachedNetworkImage.
///
/// Example of **bad** code:
/// ```dart
/// Image.network('https://example.com/image.png')
/// ```
///
/// Example of **good** code:
/// ```dart
/// CachedNetworkImage(imageUrl: 'https://example.com/image.png')
/// ```
class PreferListViewBuilderRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddItemExtentPlaceholderFix(context: context),
  ];
  PreferListViewBuilderRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_listview_builder',
    '[prefer_listview_builder] Use ListView.builder to improve performance. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v3}',
    correctionMessage:
        'Replace ListView(children:) with ListView.builder. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const int _childThreshold = 10;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'ListView') return;
      if (node.constructorName.name != null) return; // Skip named constructors

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'children') {
          final Expression childrenExpr = arg.argumentExpression;

          if (childrenExpr is MethodInvocation &&
              childrenExpr.methodName.name == 'generate') {
            reporter.atNode(node.constructorName, code);
            return;
          }

          if (childrenExpr is ListLiteral &&
              childrenExpr.elements.length >= _childThreshold) {
            reporter.atNode(node.constructorName, code);
            return;
          }
        }
      }
    });
  }
}

/// Warns when Opacity widget is animated instead of FadeTransition.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: avoid_opacity_widget_animation
///
/// Animating Opacity causes rebuilds. FadeTransition is more performant.
///
/// Example of **bad** code:
/// ```dart
/// AnimatedBuilder(
///   builder: (ctx, child) => Opacity(opacity: _ctrl.value, child: child),
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// FadeTransition(opacity: _ctrl, child: child)
/// ```
class AvoidNestedScrollablesRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddNeverScrollablePhysicsFix(context: context),
  ];
  AvoidNestedScrollablesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_nested_scrollables',
    '[avoid_nested_scrollables] Nested scrollable widgets can cause scroll conflicts. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v2}',
    correctionMessage:
        'Use NestedScrollView, or add shrinkWrap: true and NeverScrollableScrollPhysics().',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _scrollableWidgets = <String>{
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
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_scrollableWidgets.contains(typeName)) return;

      // Check if this scrollable has shrinkWrap + NeverScrollableScrollPhysics
      bool hasShrinkWrap = false;
      bool hasNeverScrollPhysics = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'shrinkWrap') {
            final String value = arg.argumentExpression.toSource();
            if (value == 'true') hasShrinkWrap = true;
          }
          if (argName == 'physics') {
            final String value = arg.argumentExpression.toSource();
            if (value.contains('NeverScrollableScrollPhysics')) {
              hasNeverScrollPhysics = true;
            }
          }
        }
      }

      // If properly configured, it's fine
      if (hasShrinkWrap && hasNeverScrollPhysics) return;

      // Check if inside another scrollable
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String parentType = current.constructorName.type.name.lexeme;
          if (_scrollableWidgets.contains(parentType) &&
              parentType != 'NestedScrollView') {
            reporter.atNode(node.constructorName, code);
            return;
          }
          // NestedScrollView is the proper solution
          if (parentType == 'NestedScrollView') {
            return;
          }
        }
        current = current.parent;
      }
    });
  }
}

// ============================================================================
// NEW RULES FROM ROADMAP
// ============================================================================

/// Warns when hardcoded numeric values are used in layout widgets.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v6
///
/// Magic numbers in layout make responsive design difficult and
/// reduce code maintainability.
///
/// **BAD:**
/// ```dart
/// SizedBox(width: 100, height: 50);
/// Padding(padding: EdgeInsets.all(16));
/// Container(margin: EdgeInsets.only(left: 24));
/// ```
///
/// **GOOD:**
/// ```dart
/// SizedBox(width: AppDimensions.buttonWidth);
/// Padding(padding: EdgeInsets.all(AppSpacing.medium));
/// Container(margin: EdgeInsets.only(left: context.spacing.large));
/// ```
class RequireScrollPhysicsRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddClampingScrollPhysicsFix(context: context),
  ];
  RequireScrollPhysicsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_scroll_physics',
    '[require_scroll_physics] Scrollable widget should specify scroll physics. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v5}',
    correctionMessage:
        'Add physics: BouncingScrollPhysics() or ClampingScrollPhysics(). Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _scrollableWidgets = <String>{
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
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_scrollableWidgets.contains(typeName)) return;

      bool hasPhysics = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'physics') {
          hasPhysics = true;
          break;
        }
      }

      if (!hasPhysics) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when ListView is used inside CustomScrollView instead of SliverList.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v6
///
/// Using ListView inside CustomScrollView creates nested scrollables.
/// Use SliverList for proper sliver composition.
///
/// **BAD:**
/// ```dart
/// CustomScrollView(
///   slivers: [
///     SliverAppBar(...),
///     SliverToBoxAdapter(child: ListView(...)), // Wrong!
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// CustomScrollView(
///   slivers: [
///     SliverAppBar(...),
///     SliverList(delegate: SliverChildBuilderDelegate(...)),
///   ],
/// )
/// ```
class PreferSliverListRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        WrapListViewInSliverToBoxAdapterFix(context: context),
  ];
  PreferSliverListRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_sliver_list',
    '[prefer_sliver_list] Use SliverList instead of ListView inside CustomScrollView. Using ListView inside CustomScrollView creates nested scrollables. Use SliverList for proper sliver composition. {v6}',
    correctionMessage:
        'Replace ListView with SliverList for proper sliver composition. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'ListView' && typeName != 'GridView') return;

      // Check if inside CustomScrollView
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

/// Warns when StatefulWidget doesn't use AutomaticKeepAliveClientMixin
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// for preserving state in TabView/PageView.
///
/// Without AutomaticKeepAliveClientMixin, tab content is rebuilt when
/// switching tabs, losing scroll position and state.
///
/// **BAD:**
/// ```dart
/// class _TabContentState extends State<TabContent> {
///   @override
///   Widget build(BuildContext context) => ListView(...);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _TabContentState extends State<TabContent>
///     with AutomaticKeepAliveClientMixin {
///   @override
///   bool get wantKeepAlive => true;
///
///   @override
///   Widget build(BuildContext context) {
///     super.build(context);
///     return ListView(...);
///   }
/// }
/// ```
class PreferKeepAliveRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddAutomaticKeepAliveClientMixinFix(context: context),
  ];
  PreferKeepAliveRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_keep_alive',
    '[prefer_keep_alive] Use AutomaticKeepAliveClientMixin to preserve state. Without AutomaticKeepAliveClientMixin, tab content is rebuilt when switching tabs, losing scroll position and state. {v5}',
    correctionMessage:
        'Add "with AutomaticKeepAliveClientMixin" to preserve state in tabs. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  static final RegExp _tabPageViewPattern = RegExp(
    r'\b(TabBarView|PageView)\b',
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Check if it's a State class
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause == null) return;

      final String superclassName = extendsClause.superclass.name.lexeme;
      if (superclassName != 'State') return;

      // Check if already has AutomaticKeepAliveClientMixin
      final WithClause? withClause = node.withClause;
      if (withClause != null) {
        for (final NamedType mixin in withClause.mixinTypes) {
          if (mixin.name.lexeme == 'AutomaticKeepAliveClientMixin') {
            return; // Already has the mixin
          }
        }
      }

      // Check if this State builds a scrollable inside a tabbed/paged context.
      // Use word boundary so we match TabBarView/PageView as tokens, not
      // substrings (e.g. avoids matching "Tab" in HomeTab.icon).
      final String classSource = node.toSource();
      if (classSource.contains('ListView') ||
          classSource.contains('GridView') ||
          classSource.contains('CustomScrollView')) {
        if (_tabPageViewPattern.hasMatch(classSource)) {
          reporter.atToken(node.nameToken, code);
        }
      }
    });
  }
}

/// Warns when Text widgets are not wrapped with DefaultTextStyle.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// DefaultTextStyle provides consistent typography without repeating styles.
///
/// **BAD:**
/// ```dart
/// Column(
///   children: [
///     Text('Title', style: TextStyle(fontSize: 24)),
///     Text('Subtitle', style: TextStyle(fontSize: 24)),
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// DefaultTextStyle(
///   style: TextStyle(fontSize: 24),
///   child: Column(
///     children: [Text('Title'), Text('Subtitle')],
///   ),
/// )
/// ```
class PreferWrapOverOverflowRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceRowConstructorWithWrapFix(context: context),
  ];
  PreferWrapOverOverflowRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_wrap_over_overflow',
    '[prefer_wrap_over_overflow] Row with many children may overflow - Use Wrap. DefaultTextStyle provides consistent typography without repeating styles. Text widgets are not wrapped with DefaultTextStyle. {v5}',
    correctionMessage:
        'Replace Row with Wrap for automatic wrapping. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Row') return;

      // Count children
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'children') {
          final Expression childrenExpr = arg.argumentExpression;
          if (childrenExpr is ListLiteral) {
            // If row has many small widgets, suggest Wrap
            if (childrenExpr.elements.length >= 5) {
              // Check if children are small widgets like Chip, Icon, etc.
              bool hasSmallWidgets = childrenExpr.elements.any((element) {
                if (element is InstanceCreationExpression) {
                  final String childType =
                      element.constructorName.type.name.lexeme;
                  return childType == 'Chip' ||
                      childType == 'Icon' ||
                      childType == 'Tag' ||
                      childType == 'Badge';
                }
                return false;
              });

              if (hasSmallWidgets) {
                reporter.atNode(node.constructorName, code);
              }
            }
          }
        }
      }
    });
  }
}

/// Warns when FileImage is used for bundled assets instead of AssetImage.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v6
///
/// AssetImage is optimized for bundled assets and handles resolution properly.
///
/// **BAD:**
/// ```dart
/// Image(image: FileImage(File('assets/logo.png')))
/// ```
///
/// **GOOD:**
/// ```dart
/// Image(image: AssetImage('assets/logo.png'))
/// // Or simply:
/// Image.asset('assets/logo.png')
/// ```
class AvoidLayoutBuilderInScrollableRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        WrapScrollableInSizedBoxHeightFix(context: context),
  ];
  AvoidLayoutBuilderInScrollableRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_layout_builder_in_scrollable',
    '[avoid_layout_builder_in_scrollable] LayoutBuilder inside scrollable causes performance issues. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Move LayoutBuilder outside the scrollable widget. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _scrollableWidgets = <String>{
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
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'LayoutBuilder') return;

      // Check if inside a scrollable
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String parentType = current.constructorName.type.name.lexeme;
          if (_scrollableWidgets.contains(parentType)) {
            reporter.atNode(node.constructorName, code);
            return;
          }
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when IntrinsicWidth/Height could improve layout.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// IntrinsicWidth/Height can help with sizing widgets to their content.
///
/// **BAD:**
/// ```dart
/// Row(
///   children: [
///     Expanded(child: TextField()),
///     ElevatedButton(child: Text('Submit')),
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// IntrinsicWidth(
///   child: Column(
///     crossAxisAlignment: CrossAxisAlignment.stretch,
///     children: [...],
///   ),
/// )
/// ```
class RequireScrollControllerRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddClampingScrollPhysicsFix(context: context),
  ];
  RequireScrollControllerRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'require_scroll_controller',
    '[require_scroll_controller] Add ScrollController for scroll tracking. ScrollController is needed for infinite scroll and scroll position tracking. Scrollable lists must have a ScrollController. {v3}',
    correctionMessage:
        'Add controller: _scrollController for infinite scroll. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );
  @override
  bool get usesTypeResolution => true;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      final String? constructorName = node.constructorName.name?.name;

      // Only check ListView.builder for paginated content
      if (typeName != 'ListView' || constructorName != 'builder') return;

      // FP fix: a list that never scrolls itself, or lives in a dialog/popup
      // of local toggles, has no scroll position worth tracking.
      if (hasNeverScrollablePhysics(node.argumentList)) return;
      if (isInsideTransientOverlay(node)) return;

      bool hasController = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'controller') {
          hasController = true;
          break;
        }
      }

      if (!hasController) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when Positioned is used instead of PositionedDirectional.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v3
///
/// PositionedDirectional respects text direction for RTL languages.
///
/// **BAD:**
/// ```dart
/// Stack(
///   children: [
///     Positioned(left: 10, child: Icon(Icons.arrow_back)),
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Stack(
///   children: [
///     PositionedDirectional(start: 10, child: Icon(Icons.arrow_back)),
///   ],
/// )
/// ```
class AvoidShrinkWrapInScrollRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceShrinkWrapTrueWithFalseFix(context: context),
  ];
  AvoidShrinkWrapInScrollRule() : super(code: _code);

  // Deprecated: this rule fires on EVERY shrinkWrap: true with no exemption,
  // including the safe ListView(shrinkWrap: true, physics:
  // NeverScrollableScrollPhysics()) inside a Column pattern. That produced
  // repeated low-value suppression churn for code already acknowledged under
  // another shrinkWrap rule name. avoid_shrink_wrap_expensive is the canonical
  // successor: it covers the same concern (nested and non-nested) while
  // exempting the NeverScrollableScrollPhysics pattern. Deprecation excludes
  // this rule from freshly generated tier configs (see lifecycleFilteredRules).
  @override
  RuleStatus get ruleStatus => RuleStatus.deprecated;

  /// Stylistic preference. Large counts are acceptable.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  @override
  String get exampleBad =>
      'ListView(\n'
      '  shrinkWrap: true, // O(n) layout cost\n'
      '  children: items,\n'
      ')';

  @override
  String get exampleGood =>
      'CustomScrollView(\n'
      '  slivers: [SliverList(delegate: ...)],\n'
      ')';

  static const LintCode _code = LintCode(
    'avoid_shrink_wrap_in_scroll',
    '[avoid_shrink_wrap_in_scroll] shrinkWrap: true causes O(n) layout cost and defeats lazy loading. shrinkWrap: true causes O(n) layout cost and defeats lazy loading. However, shrinkWrap is sometimes required (e.g. ListView inside a Column) and is safe when paired with NeverScrollableScrollPhysics and a small bounded itemCount. This is a stylistic preference for Slivers over shrinkWrap — see avoid_shrinkwrap_in_scrollview for the context-aware rule that targets the genuinely dangerous nested-scrollable case. {v6}',
    correctionMessage:
        'Use CustomScrollView with Slivers for efficient lazy loading. If this ListView is inside a Column/Row with a small bounded itemCount and NeverScrollableScrollPhysics, shrinkWrap: true is acceptable.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _scrollableWidgets = <String>{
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
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      // Only check scrollable widgets
      if (!_scrollableWidgets.contains(typeName)) return;

      // Check for shrinkWrap: true
      bool hasShrinkWrapTrue = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'shrinkWrap') {
          final String value = arg.argumentExpression.toSource();
          if (value == 'true') {
            hasShrinkWrapTrue = true;
            break;
          }
        }
      }

      if (hasShrinkWrapTrue) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when widget nesting exceeds 15 levels in a build method.
///
/// Since: v1.4.3 | Updated: v4.13.0 | Rule version: v5
///
/// Deeply nested widget trees are hard to read, maintain, and debug.
/// They often indicate a need to extract widgets into separate components.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return A(child: B(child: C(child: D(child: E(child: F(child: G(
///     child: H(child: I(child: J(child: K(child: L(child: M(child: N(
///       child: O(child: P()), // 16 levels deep!
///     ))))))))))))));
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return A(
///     child: B(
///       child: _buildContent(),
///     ),
///   );
/// }
///
/// Widget _buildContent() {
///   return C(child: D(child: E()));
/// }
/// ```
class RequirePhysicsForNestedScrollRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddNeverScrollablePhysicsFix(context: context),
  ];
  RequirePhysicsForNestedScrollRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_physics_for_nested_scroll',
    '[require_physics_for_nested_scroll] Nested scrollable widget lacks NeverScrollableScrollPhysics, causing competing scroll gestures between parent and child. This produces unpredictable scroll behavior, jank, and a confusing user experience where swipes affect the wrong scrollable. {v3}',
    correctionMessage:
        'Add physics: NeverScrollableScrollPhysics() to the inner scrollable so only the parent scrollable responds to user gestures.',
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
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final typeName = node.constructorName.type.name.lexeme;
      if (!_scrollableTypes.contains(typeName)) return;

      // Check if has physics parameter
      bool hasPhysics = false;
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'physics') {
          hasPhysics = true;
          break;
        }
      }

      if (hasPhysics) return;

      // Check if inside another scrollable
      AstNode? current = node.parent;
      int depth = 0;
      const maxDepth = 30;

      while (current != null && depth < maxDepth) {
        if (current is InstanceCreationExpression) {
          final parentType = current.constructorName.type.name.lexeme;
          if (_scrollableTypes.contains(parentType)) {
            reporter.atNode(node.constructorName, code);
            return;
          }
        }
        current = current.parent;
        depth++;
      }
    });
  }
}

/// Warns when Expanded or Flexible is used outside Row, Column, or Flex.
///
/// Since: v2.3.10 | Updated: v17.11.0 | Rule version: v8
///
/// Alias: expanded_outside_flex, flexible_parent
///
/// Expanded and Flexible only work inside Flex widgets (Row, Column, Flex).
/// Using them elsewhere causes runtime errors.
///
/// ## Why This Crashes
///
/// Expanded, Flexible, and Spacer work by writing `FlexParentData` onto their
/// child's render object. Only `RenderFlex` — the render object behind Row,
/// Column, and Flex — reads that data during layout. Every other parent render
/// object either ignores or rejects it. When Flutter detects the mismatch it
/// throws an unrecoverable `ParentDataWidget` error that cannot be caught by
/// try-catch.
///
/// The most dangerous variant is when a reusable widget returns Expanded from
/// its `build()` method. The widget appears to work when placed directly in a
/// Row, but the moment anyone wraps it — with Padding, LimitedBox,
/// GestureDetector, or any other widget — the Flex→Expanded parent chain
/// breaks and the app crashes at runtime.
///
/// **BAD - Inside non-Flex container:**
/// ```dart
/// Stack(
///   children: [
///     Expanded(child: Container()), // CRASH!
///   ],
/// )
/// ```
///
/// **BAD - Wrapped by RenderObject widgets:**
/// ```dart
/// class _MyWidget extends StatelessWidget {
///   Widget build(BuildContext context) => Expanded(child: Text('Hi'));
/// }
/// // Usage: Row(children: [Padding(child: _MyWidget())]) // CRASH!
/// // The Padding breaks the Flex→Expanded parent chain.
/// ```
///
/// **GOOD - Direct child of Flex:**
/// ```dart
/// Column(
///   children: [
///     Expanded(child: Container()),
///   ],
/// )
/// ```
///
/// **GOOD - Assigned to variable, used in Flex:**
/// ```dart
/// final content = Expanded(child: Text('Hi'));
/// return Column(children: [content]); // OK - lint trusts variable usage
/// ```
///
/// **GOOD - Helper method returning Expanded:**
/// ```dart
/// List<Widget> _buildChildren() {
///   return [Expanded(child: Text('Hi'))]; // OK - trusts helper methods
/// }
/// Widget build(BuildContext context) => Row(children: _buildChildren());
/// ```
///
/// **GOOD - Collection builders (List.generate, .map):**
/// ```dart
/// Column(
///   children: List.generate(3, (i) => Expanded(child: Text('$i'))), // OK
/// )
/// Row(
///   children: items.map((i) => Expanded(child: Text(i))).toList(), // OK
/// )
/// ```
///
/// ## Trusted Patterns (No False Positives)
///
/// The rule trusts these patterns and does not report them:
/// - **Variable assignment**: `final x = Expanded(...);`
/// - **Helper method returns**: Expanded in return statements of non-build methods
/// - **Collection builders**: Expanded inside `List.generate()` or `.map()` callbacks
/// - **Custom `children` wrappers**: Expanded listed in the `children`
///   (through list literals, spreads, collection `if`/`for`, conditionals and
///   parentheses only) of a custom widget that may forward the list to a flex:
///   its nearest SDK superclass is `Widget`, `StatelessWidget`,
///   `StatefulWidget`, `Row`, `Column` or `Flex`, or it has none
///
/// ## When to Ignore
///
/// Use `// ignore: avoid_expanded_outside_flex` if the widget's `build()`
/// returns Expanded and you're certain it's only used as a direct Flex child.
///
/// ## Design Guidance
///
/// Prefer adding Expanded at the **call site** rather than inside widget
/// definitions. This makes the flex behavior explicit and avoids crashes
/// when the widget is wrapped with Padding, GestureDetector, etc.
class AvoidExpandedOutsideFlexRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapExpandedOrFlexibleChildFix(context: context),
  ];
  AvoidExpandedOutsideFlexRule() : super(code: _code);

  /// Expanded/Flexible outside Flex causes runtime crash.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_expanded_outside_flex',
    '[avoid_expanded_outside_flex] Expanded, Flexible, and Spacer set '
        'FlexParentData on their child, which only RenderFlex (Row, Column, '
        'Flex) can read during layout. Placing them inside any other parent '
        '— Stack, Center, Padding, LimitedBox, SizedBox, etc. — throws an '
        'unrecoverable "Incorrect use of ParentDataWidget" FlutterError at '
        'runtime. This also happens indirectly when a widget\'s build() '
        'returns Expanded and the widget is later wrapped by a non-Flex '
        'container, breaking the Flex→Expanded parent chain. {v8}',
    correctionMessage:
        'Move Expanded/Flexible/Spacer so it is a direct child of Row, '
        'Column, or Flex. If a reusable widget needs to expand, remove '
        'Expanded from its build() method and let the caller wrap it at '
        'the call site where the Flex parent is visible.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _flexTypes = <String>{'Row', 'Column', 'Flex'};

  static const Set<String> _flexChildTypes = <String>{
    'Expanded',
    'Flexible',
    'Spacer',
  };

  /// SDK superclasses that leave a widget's layout open (it is decided by what
  /// `build` returns) or are themselves a flex. Any other SDK superclass fixes
  /// a non-flex layout that a subclass inherits.
  static const Set<String> _forwardingSdkBases = <String>{
    'Widget',
    'StatelessWidget',
    'StatefulWidget',
    ..._flexTypes,
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_flexChildTypes.contains(typeName)) return;

      // Walk up to find parent widget
      AstNode? current = node.parent;
      bool foundFlexParent = false;
      bool assignedToVariable = false;
      bool passedThroughWidget = false;
      int depth = 0;

      while (current != null && depth < 20) {
        // If Expanded/Flexible is assigned to a variable, we can't track where
        // it's used - assume the developer will place it in a Flex widget.
        // Common pattern: final Widget x = condition ? Expanded(...) : Flexible(...);
        if (current is VariableDeclaration) {
          assignedToVariable = true;
          break;
        }

        // Trust Expanded in return statements of helper methods (not build).
        // Pattern: List<Widget> _buildChildren() => [Expanded(child: ...)];
        // These are typically used as children of Flex widgets at the call site.
        if (current is ReturnStatement) {
          final method = current.thisOrAncestorOfType<MethodDeclaration>();
          if (method != null && method.name.lexeme != 'build') {
            assignedToVariable = true;
            break;
          }
        }

        // Trust Expanded inside collection-building patterns like List.generate
        // or .map() - these almost always build children for Flex widgets.
        if (current is MethodInvocation) {
          final methodName = current.methodName.name;
          if (methodName == 'generate' || methodName == 'map') {
            assignedToVariable = true;
            break;
          }
        }

        // Trust Expanded returned from callbacks of collection builders
        // and named-parameter callbacks (e.g. builder: (ctx) => Expanded(...)).
        if (current is FunctionExpression) {
          final feParent = current.parent;

          // Named-parameter callbacks — placement depends on the call site.
          if (feParent is NamedArgument) {
            assignedToVariable = true;
            break;
          }

          // Positional args in .generate() / .map().
          if (feParent is ArgumentList) {
            final grandparent = feParent.parent;
            if (grandparent is MethodInvocation) {
              final methodName = grandparent.methodName.name;
              if (methodName == 'generate' || methodName == 'map') {
                assignedToVariable = true;
                break;
              }
            }
          }
        }

        if (current is InstanceCreationExpression) {
          // Captured before the flag flips: only the first widget above the
          // flex child decides what its actual layout parent is.
          final bool isNearestWidget = !passedThroughWidget;
          passedThroughWidget = true;
          final String parentType = current.constructorName.type.name.lexeme;
          if (_flexTypes.contains(parentType)) {
            foundFlexParent = true;
            break;
          }
          // If we find a non-flex container, it might be wrong
          if (_isNonFlexContainer(parentType)) {
            break;
          }
          // A custom wrapper may hand its `children` to a real Row/Column, so
          // a violation cannot be proven. Not applied to deeper ancestors:
          // in `Wrapper(children: [Padding(child: Expanded())])` the Padding
          // is the real parent and the report must stand.
          if (isNearestWidget && _mayForwardChildrenToFlex(current, node)) {
            foundFlexParent = true;
            break;
          }
        }
        // Stop at method/function boundaries.
        // Trust non-build methods and standalone functions — these
        // are helper methods that typically build children for Flex
        // widgets at the call site.
        // For build() with no intermediate widget wrapper,
        // prefer_expanded_at_call_site provides specific guidance.
        if (current is MethodDeclaration) {
          if (current.name.lexeme != 'build') {
            assignedToVariable = true;
          } else if (!passedThroughWidget) {
            assignedToVariable = true;
          }
          break;
        }
        if (current is FunctionDeclaration) {
          assignedToVariable = true;
          break;
        }
        current = current.parent;
        depth++;
      }

      // Only report if not inside a Flex AND not assigned to a variable
      if (!foundFlexParent && !assignedToVariable) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  /// Whether [flexChild] is listed in the `children` argument of [parent] and
  /// [parent] is a widget whose layout this rule cannot know.
  ///
  /// SDK widgets and their subclasses have a fixed layout (so `Wrap`,
  /// `IndexedStack` and `class TagWrap extends Wrap` are still reported); see
  /// [_forwardingSdkBases] for the exceptions. An unresolved parent counts as
  /// unknown so that missing type information never produces an ERROR.
  bool _mayForwardChildrenToFlex(
    InstanceCreationExpression parent,
    AstNode flexChild,
  ) {
    // Single-child slots (`child:`, `title:`) keep being reported; only a
    // forwarded list matches how Row/Column wrappers are written.
    if (!_isListedInChildren(parent, flexChild)) return false;

    InterfaceElement? type = unwrapToInterface(
      parent.constructorName.type.element,
    );
    // The first SDK class up the superclass chain decides. Mixins and
    // interfaces are skipped: they do not supply the layout. The visited set
    // guards against cyclic hierarchies in code that does not compile.
    final Set<InterfaceElement> visited = <InterfaceElement>{};
    while (type != null && visited.add(type)) {
      if (isFlutterSdkInterface(type)) {
        return _forwardingSdkBases.contains(type.name);
      }
      type = type.supertype?.element;
    }
    // No SDK class found (unresolved): no evidence of a non-flex layout.
    return true;
  }

  /// Whether [flexChild] is an element of [parent]'s `children` argument,
  /// separated from it only by syntax that places the widget itself into the
  /// list. A call in between (`padded(Expanded())`, `Expanded().padded()`)
  /// can wrap the widget in a non-flex parent, so it fails the test.
  static bool _isListedInChildren(
    InstanceCreationExpression parent,
    AstNode flexChild,
  ) {
    AstNode? current = flexChild.parent;
    while (current is ListLiteral ||
        current is SpreadElement ||
        current is IfElement ||
        current is ForElement ||
        current is ConditionalExpression ||
        current is ParenthesizedExpression) {
      current = current?.parent;
    }
    return current is NamedArgument &&
        current.name.lexeme == 'children' &&
        identical(current.parent, parent.argumentList);
  }

  bool _isNonFlexContainer(String name) {
    return name == 'Stack' ||
        name == 'ListView' ||
        name == 'GridView' ||
        name == 'CustomScrollView';
  }
}

/// Warns when a widget's build() method returns Expanded/Flexible/Spacer.
///
/// Since: v3.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: expanded_in_build, flexible_in_build
///
/// Returning Expanded/Flexible/Spacer from build() couples the widget to Flex
/// parents. If the widget is later wrapped (e.g., with Padding), it will crash
/// at runtime with a ParentDataWidget error.
/// Better design: let the caller add Expanded where needed.
///
/// **BAD:**
/// ```dart
/// class _MyWidget extends StatelessWidget {
///   Widget build(BuildContext context) => Expanded(
///     child: Column(children: [...]),
///   );
/// }
/// // Risk: Row(children: [_MyWidget().withPadding(...)]) crashes!
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyWidget extends StatelessWidget {
///   Widget build(BuildContext context) => Column(
///     mainAxisSize: MainAxisSize.min,
///     children: [...],
///   );
/// }
/// // Caller controls: Row(children: [Expanded(child: _MyWidget())])
/// ```
///
/// **Quick fix available:** Unwraps Expanded/Flexible and returns the child
/// directly. Not available for Spacer (no child to extract).
///
/// ## When to Ignore
///
/// Use `// ignore: prefer_expanded_at_call_site` if the widget is intentionally
/// designed to always be a direct Flex child and will never be wrapped.
class PreferExpandedAtCallSiteRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapExpandedOrFlexibleChildFix(context: context),
  ];
  PreferExpandedAtCallSiteRule() : super(code: _code);

  /// Expanded/Flexible/Spacer in build() causes runtime crash if misused.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => <FileType>{FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_expanded_at_call_site',
    '[prefer_expanded_at_call_site] Expanded/Flexible/Spacer returned from build() forces flex layout on all callers, breaking reuse in non-flex contexts. '
        'If this widget is placed inside a Stack, SingleChildScrollView, or any non-flex parent, the Expanded wrapper triggers a runtime ParentDataWidget error and crashes the app. {v4}',
    correctionMessage:
        'Return the child widget directly and let the caller wrap with Expanded or Flexible as needed. '
        'This keeps the widget reusable in any layout context (Row, Column, Stack, etc.) and follows the principle of letting the parent control how its children are sized and positioned.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _flexChildTypes = <String>{
    'Expanded',
    'Flexible',
    'Spacer',
  };
  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Only check build() methods
      if (node.name.lexeme != 'build') return;

      // Check all return expressions in the method
      _checkReturnExpressions(node, reporter);
    });
  }

  /// Checks all return expressions in a method for Expanded/Flexible.
  void _checkReturnExpressions(
    MethodDeclaration node,
    SaropaDiagnosticReporter reporter,
  ) {
    final FunctionBody body = node.body;

    // Expression body: Widget build(context) => Expanded(...);
    if (body is ExpressionFunctionBody) {
      _checkExpression(body.expression, reporter);
      return;
    }

    // Block body: check ALL return statements
    if (body is BlockFunctionBody) {
      _visitStatements(body.block.statements, reporter);
    }
  }

  /// Recursively visits statements to find all return statements.
  void _visitStatements(
    NodeList<Statement> statements,
    SaropaDiagnosticReporter reporter,
  ) {
    for (final Statement statement in statements) {
      if (statement is ReturnStatement && statement.expression != null) {
        _checkExpression(statement.expression!, reporter);
      } else if (statement is IfStatement) {
        // Check both branches of if statements
        final thenStmt = statement.thenStatement;
        final elseStmt = statement.elseStatement;
        if (thenStmt is Block) {
          _visitStatements(thenStmt.statements, reporter);
        } else if (thenStmt is ReturnStatement && thenStmt.expression != null) {
          _checkExpression(thenStmt.expression!, reporter);
        }
        if (elseStmt is Block) {
          _visitStatements(elseStmt.statements, reporter);
        } else if (elseStmt is ReturnStatement && elseStmt.expression != null) {
          _checkExpression(elseStmt.expression!, reporter);
        }
      }
    }
  }

  /// Checks an expression for direct Expanded/Flexible usage.
  void _checkExpression(Expression expr, SaropaDiagnosticReporter reporter) {
    // Direct Expanded/Flexible construction
    if (expr is InstanceCreationExpression) {
      final String typeName = expr.constructorName.type.name.lexeme;
      if (_flexChildTypes.contains(typeName)) {
        reporter.atNode(expr.constructorName, code);
      }
    }
    // Conditional: return cond ? Expanded(...) : Other(...)
    else if (expr is ConditionalExpression) {
      _checkExpression(expr.thenExpression, reporter);
      _checkExpression(expr.elseExpression, reporter);
    }
  }
}

/// Quick fix for prefer_expanded_at_call_site.
///
/// Unwraps the Expanded/Flexible and returns the child directly.
/// For Spacer (no child argument), no fix is offered.

// =============================================================================
// NEW RULES v2.3.11
// =============================================================================

// cspell:ignore itembuilder

/// Warns when ListView.builder itemBuilder may access index out of bounds.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v6
///
/// Alias: builder_bounds, itembuilder_bounds, list_index_check
///
/// When itemCount is based on a variable that might change, accessing
/// the underlying list directly in itemBuilder can cause index out of bounds.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   itemBuilder: (context, index) {
///     return Text(items[index].name); // items might change!
///   },
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   itemBuilder: (context, index) {
///     if (index >= items.length) return SizedBox.shrink();
///     return Text(items[index].name);
///   },
/// );
/// ```
///
/// **Note:** When using multiple lists of the same length in itemBuilder, ensure
/// each list access has a visible bounds check, or use an ignore comment if
/// you've ensured the lists are synchronized. The lint cannot detect cross-method
/// relationships like `List.generate(otherList.length, ...)`.
// =========================================================================
// Shared helper: Widget ancestor walking
// =========================================================================

enum _AncestorResult { found, wrongParent, indeterminate, notFound }

_AncestorResult _findWidgetAncestor(
  AstNode startNode, {
  required Set<String> targetParents,
  Set<String> stopAt = const <String>{},
  bool checkSuperTypes = false,
  int maxDepth = 20,
}) {
  AstNode? current = startNode.parent;
  int depth = 0;
  bool passedThroughWidget = false;

  while (current != null && depth < maxDepth) {
    if (current is VariableDeclaration) return _AncestorResult.indeterminate;
    if (current is AssignmentExpression) return _AncestorResult.indeterminate;
    if (current is ReturnStatement) {
      final method = current.thisOrAncestorOfType<MethodDeclaration>();
      if (method != null && method.name.lexeme != 'build') {
        return _AncestorResult.indeterminate;
      }
    }
    if (current is MethodInvocation) {
      final name = current.methodName.name;
      if (name == 'generate' || name == 'map') {
        return _AncestorResult.indeterminate;
      }
    }
    if (current is FunctionExpression) {
      final feParent = current.parent;
      if (feParent is NamedArgument) return _AncestorResult.indeterminate;
      if (feParent is ArgumentList) {
        final grandparent = feParent.parent;
        if (grandparent is MethodInvocation) {
          final name = grandparent.methodName.name;
          if (name == 'generate' || name == 'map') {
            return _AncestorResult.indeterminate;
          }
        }
      }
    }
    if (current is InstanceCreationExpression) {
      final String parentType = current.constructorName.type.name.lexeme;
      if (targetParents.contains(parentType)) return _AncestorResult.found;
      if (stopAt.contains(parentType)) return _AncestorResult.wrongParent;
      if (checkSuperTypes) {
        if (_isSubtypeOfAny(current.staticType, targetParents)) {
          return _AncestorResult.found;
        }
      }
      passedThroughWidget = true;
    }
    if (current is MethodDeclaration) {
      if (current.name.lexeme != 'build') {
        return _AncestorResult.indeterminate;
      }
      if (!passedThroughWidget) return _AncestorResult.indeterminate;
      break;
    }
    if (current is FunctionDeclaration) return _AncestorResult.indeterminate;
    current = current.parent;
    depth++;
  }
  return _AncestorResult.notFound;
}

bool _isSubtypeOfAny(DartType? type, Set<String> targetNames) {
  if (type is! InterfaceType) return false;
  for (final InterfaceType supertype in type.allSupertypes) {
    if (targetNames.contains(supertype.element.name)) return true;
  }
  return false;
}

const Set<String> _constraintWrappers = <String>{
  'Expanded',
  'Flexible',
  'SizedBox',
  'ConstrainedBox',
  'LimitedBox',
};

class AvoidSpacerInWrapRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapExpandedOrFlexibleChildFix(context: context),
  ];
  AvoidSpacerInWrapRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_spacer_in_wrap',
    '[avoid_spacer_in_wrap] Spacer/Expanded inside Wrap causes a '
        'flex paradox crash. Wrap does not support flex-based sizing. {v3}',
    correctionMessage: 'Use SizedBox or Padding for spacing inside Wrap.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _triggerWidgets = <String>{
    'Spacer',
    'Expanded',
    'Flexible',
  };

  static const Set<String> _validFlexParents = <String>{
    'Row',
    'Column',
    'Flex',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_triggerWidgets.contains(typeName)) return;

      // Walk up: if we find Wrap before Row/Column/Flex, it's a violation.
      final result = _findWidgetAncestor(
        node,
        targetParents: _validFlexParents,
        stopAt: const <String>{'Wrap'},
      );

      if (result == _AncestorResult.wrongParent) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

// =========================================================================
// Rule: avoid_animated_size_in_wrap
// =========================================================================

/// Flags `AnimatedSize` placed as a *direct* child of `Wrap` (or `Flow`).
///
/// Since: v14.3.0 | Rule version: v1
///
/// `RenderWrap` lays every child out during its own measurement pass
/// (`_computeRuns` calls `layoutChild(..., parentUsesSize: true)`). When a
/// wrapped child's size changes, `RenderAnimatedSize.performLayout` restarts
/// its animation, whose controller listener calls `markNeedsLayout()` on the
/// same render object while it is still mid-layout. The framework then asserts
/// every frame: "A RenderAnimatedSize was mutated in its own performLayout
/// implementation." `Column`/`ListView`/`Flex` lay each child out exactly once,
/// so the restart defers to the next frame and is safe.
///
/// Placing a bounded box (`SizedBox`/`ConstrainedBox`) between the `Wrap` and
/// the `AnimatedSize` fixes the crash, so an intervening widget is a valid
/// escape hatch and is NOT flagged.
///
/// **BAD:**
/// ```dart
/// Wrap(
///   children: [
///     AnimatedSize(duration: d, child: card), // throws once the size animates
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Column(
///   children: [
///     AnimatedSize(duration: d, child: card), // Column lays out once — safe
///   ],
/// )
/// ```
class AvoidAnimatedSizeInWrapRule extends SaropaLintRule {
  AvoidAnimatedSizeInWrapRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_animated_size_in_wrap',
    '[avoid_animated_size_in_wrap] AnimatedSize cannot be a direct child of '
        'Wrap/Flow — it re-dirties itself during the parent layout pass and '
        'throws "RenderAnimatedSize was mutated in its own performLayout" at '
        'runtime, every frame, once its size animates. {v1}',
    correctionMessage:
        'Use Column / ListView, or place a bounded box '
        '(SizedBox/ConstrainedBox) between the Wrap and the AnimatedSize.',
    severity: DiagnosticSeverity.ERROR,
  );

  // Parents that lay a child out within their own measurement pass, re-entering
  // it when the child re-dirties — the specific incompatibility with
  // AnimatedSize. Flex-based parents (Column/Row/Flex) and slivers are safe.
  static const Set<String> _unsafeParents = <String>{'Wrap', 'Flow'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (node.constructorName.type.name.lexeme != 'AnimatedSize') return;

      if (_isDirectChildOfUnsafeParent(node)) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  // Walk up from the AnimatedSize node through collection elements
  // (ForElement/IfElement/SpreadElement) and the enclosing ListLiteral to the
  // owning `children:` argument. Flag only when the immediate enclosing widget
  // is Wrap/Flow with no intervening widget: the first InstanceCreationExpression
  // ancestor would be the intervening box (escape hatch), and a non-`children`
  // NamedArgument (e.g. `child:` of a SizedBox) means it is not a direct
  // child either.
  static bool _isDirectChildOfUnsafeParent(InstanceCreationExpression node) {
    AstNode? current = node.parent;
    while (current != null) {
      // An intervening widget (e.g. SizedBox via a positional child) sits
      // between the AnimatedSize and any children list — bounded parent, safe.
      if (current is InstanceCreationExpression) return false;

      if (current is NamedArgument) {
        // Reached an argument boundary. Only a `children:` list of Wrap/Flow
        // qualifies; `child:`/other names mean an intervening single-child
        // widget, which is the escape hatch.
        if (current.name.lexeme != 'children') return false;
        final AstNode? argList = current.parent;
        if (argList is! ArgumentList) return false;
        final AstNode? owner = argList.parent;
        if (owner is! InstanceCreationExpression) return false;
        return _unsafeParents.contains(owner.constructorName.type.name.lexeme);
      }

      // Stop at function/declaration boundaries: beyond these the call site
      // controls the parent, so the relationship is indeterminate.
      if (current is FunctionBody || current is Declaration) return false;

      current = current.parent;
    }
    return false;
  }
}

// =========================================================================
// Rule: avoid_scrollable_in_intrinsic
// =========================================================================

/// Warns when a scrollable widget is placed inside `IntrinsicHeight` or
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v2
///
/// `IntrinsicWidth`.
///
/// `IntrinsicHeight`/`IntrinsicWidth` require children to report their
/// "natural" size. Scrollable widgets have no natural size (they are
/// potentially infinite), causing a geometry loop crash.
///
/// **BAD:**
/// ```dart
/// IntrinsicHeight(child: ListView(...)) // Crash!
/// ```
///
/// **GOOD:**
/// ```dart
/// SizedBox(height: 200, child: ListView(...))
/// ```
class AvoidScrollableInIntrinsicRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        WrapScrollableInSizedBoxHeightFix(context: context),
  ];
  AvoidScrollableInIntrinsicRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_scrollable_in_intrinsic',
    '[avoid_scrollable_in_intrinsic] Scrollable widget inside '
        'IntrinsicHeight/IntrinsicWidth causes a geometry loop crash. '
        'Scrollables have no natural size. {v2}',
    correctionMessage:
        'Use SizedBox with explicit dimensions instead of '
        'IntrinsicHeight/IntrinsicWidth around scrollable widgets.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _scrollableTypes = <String>{
    'ListView',
    'GridView',
    'CustomScrollView',
    'SingleChildScrollView',
    'PageView',
  };

  static const Set<String> _intrinsicTypes = <String>{
    'IntrinsicHeight',
    'IntrinsicWidth',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_scrollableTypes.contains(typeName)) return;

      final result = _findWidgetAncestor(node, targetParents: _intrinsicTypes);

      // Here, finding the target parent means BAD (scrollable inside intrinsic).
      if (result == _AncestorResult.found) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

// =========================================================================
// Rule: require_baseline_text_baseline
// =========================================================================

/// Warns when `Row` or `Column` uses `CrossAxisAlignment.baseline`
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v2
///
/// without specifying the `textBaseline` property.
///
/// Flutter requires a `textBaseline` value to know whether to use
/// alphabetic or ideographic baseline alignment. Omitting it causes
/// an assertion failure at runtime.
///
/// **BAD:**
/// ```dart
/// Row(
///   crossAxisAlignment: CrossAxisAlignment.baseline,
///   children: [Text('a'), Text('b')],
/// ) // Assertion failure!
/// ```
///
/// **GOOD:**
/// ```dart
/// Row(
///   crossAxisAlignment: CrossAxisAlignment.baseline,
///   textBaseline: TextBaseline.alphabetic,
///   children: [Text('a'), Text('b')],
/// )
/// ```
class AvoidUnboundedListviewInColumnRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        WrapScrollableInExpandedFix(context: context),
  ];
  AvoidUnboundedListviewInColumnRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_unbounded_listview_in_column',
    '[avoid_unbounded_listview_in_column] Scrollable widget inside '
        'a Column without Expanded/Flexible causes an unbounded '
        'constraints crash. {v3}',
    correctionMessage:
        'Wrap the scrollable widget in Expanded or Flexible, or use '
        'shrinkWrap: true (with performance cost).',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _scrollableTypes = <String>{
    'ListView',
    'GridView',
    'CustomScrollView',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_scrollableTypes.contains(typeName)) return;

      // If shrinkWrap: true is set, the scrollable has bounded height.
      if (_hasShrinkWrap(node)) return;

      // Walk up checking for Column, skipping constraint wrappers.
      AstNode? current = node.parent;
      bool wrappedInConstraint = false;
      int depth = 0;

      while (current != null && depth < 20) {
        if (current is VariableDeclaration) return;
        if (current is MethodDeclaration) {
          if (current.name.lexeme != 'build') return;
          break;
        }
        if (current is FunctionDeclaration) return;

        // Stop at callback boundaries — the callback's return value
        // is placed by the receiving widget, not by the widget's own
        // ancestors. Skip 'builder' which is the standard Flutter
        // pass-through pattern (Builder, LayoutBuilder, etc.).
        if (current is FunctionExpression) {
          final feParent = current.parent;
          if (feParent is NamedArgument) {
            final paramName = feParent.name.lexeme;
            if (paramName != 'builder') {
              final argList = feParent.parent;
              if (argList is ArgumentList &&
                  argList.parent is InstanceCreationExpression) {
                return;
              }
            }
          }
        }

        if (current is InstanceCreationExpression) {
          final String parentType = current.constructorName.type.name.lexeme;
          if (_constraintWrappers.contains(parentType)) {
            wrappedInConstraint = true;
          }
          if (parentType == 'Column') {
            if (!wrappedInConstraint) {
              reporter.atNode(node.constructorName, code);
            }
            return;
          }
          // Stop at other scroll containers -- different issue.
          if (parentType == 'Row' || parentType == 'Flex') return;
        }

        current = current.parent;
        depth++;
      }
    });
  }

  static bool _hasShrinkWrap(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'shrinkWrap') {
        final String value = arg.argumentExpression.toSource();
        if (value == 'true') return true;
      }
    }
    return false;
  }
}

// =========================================================================
// Rule: avoid_textfield_in_row
// =========================================================================

/// Warns when `TextField` or `TextFormField` is placed inside a `Row`
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v3
///
/// without width constraints.
///
/// `TextField` tries to expand to fill its parent's width. `Row` provides
/// unbounded width to its children. This causes an unbounded width crash.
///
/// **BAD:**
/// ```dart
/// Row(children: [Icon(Icons.search), TextField()]) // Crash!
/// ```
///
/// **GOOD:**
/// ```dart
/// Row(children: [Icon(Icons.search), Expanded(child: TextField())])
/// ```
class PreferFlexForComplexLayoutRule extends SaropaLintRule {
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddClampingScrollPhysicsFix(context: context),
  ];
  PreferFlexForComplexLayoutRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_flex_for_complex_layout',
    '[prefer_flex_for_complex_layout] Prefer Row/Column (Flex) with '
        'Expanded/Flexible for complex layouts instead of deep nesting.',
    correctionMessage:
        'Use Flex, Expanded, and Flexible for predictable layout behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// prefer_find_child_index_callback
// =============================================================================

/// Warns when keyed lazy-list items have no `findChildIndexCallback`.
///
/// Rule version: v2
///
/// Giving items a `ValueKey`/`ObjectKey` signals that they can move. A lazy
/// list still matches children by index, so without `findChildIndexCallback` a
/// moved item is rebuilt from scratch and loses its state.
///
/// Applies to `ListView.builder`, `ListView.separated`, and
/// `SliverChildBuilderDelegate`. Keys built only from the item index (or from
/// constants) are not reported, because they identify a position, not an item.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   itemBuilder: (context, i) => Tile(key: ValueKey(items[i].id)),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   findChildIndexCallback: (key) {
///     final id = (key as ValueKey<String>).value;
///     final index = items.indexWhere((item) => item.id == id);
///     return index < 0 ? null : index;
///   },
///   itemBuilder: (context, i) => Tile(key: ValueKey(items[i].id)),
/// )
/// ```
class PreferFindChildIndexCallbackRule extends SaropaLintRule {
  PreferFindChildIndexCallbackRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  /// A violation needs one of these list constructs and an explicit key.
  @override
  Set<String>? get requiredPatterns => const <String>{'ValueKey', 'ObjectKey'};

  static const LintCode _code = LintCode(
    'prefer_find_child_index_callback',
    '[prefer_find_child_index_callback] Lazy list items have a ValueKey or '
        'ObjectKey but the list has no findChildIndexCallback. When items are '
        'reordered, inserted, or removed, the list cannot locate a moved child '
        'by its key, so its element and state are discarded and rebuilt. {v2}',
    correctionMessage:
        'Add findChildIndexCallback that returns the current index of the item '
        'with the given key.',
    severity: DiagnosticSeverity.INFO,
  );

  /// `findItemIndexCallback` is the newer `.separated` spelling.
  static const Set<String> _callbackArguments = <String>{
    'findChildIndexCallback',
    'findItemIndexCallback',
  };

  static const Set<String> _listConstructors = <String>{'builder', 'separated'};

  static const Set<String> _keyTypes = <String>{'ValueKey', 'ObjectKey'};

  static const String _delegate = 'SliverChildBuilderDelegate';

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Resolved analysis yields instance creations; unresolved analysis parses
    // the same non-const source as method invocations. Only one shape exists
    // per node, so registering both cannot double-report.
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final NamedType type = node.constructorName.type;
      // Unresolved `const ListView.builder` reads `ListView` as a prefix.
      final String? prefix = type.importPrefix?.name.lexeme;
      final bool unresolvedNamed = prefix == 'ListView';
      if (_isViolation(
        unresolvedNamed ? 'ListView' : type.name.lexeme,
        unresolvedNamed ? type.name.lexeme : node.constructorName.name?.name,
        node.argumentList,
      )) {
        reporter.atNode(node.constructorName);
      }
    });
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.realTarget;
      if (target != null && target is! SimpleIdentifier) return;
      final String name = node.methodName.name;
      if (_isViolation(
        target is SimpleIdentifier ? target.name : name,
        target == null ? null : name,
        node.argumentList,
      )) {
        reporter.atNode(node.methodName);
      }
    });
  }

  /// True for a supported list whose builder returns data-keyed items and
  /// that passes no index lookup callback.
  static bool _isViolation(
    String type,
    String? constructor,
    ArgumentList arguments,
  ) {
    final bool isList =
        type == 'ListView' && _listConstructors.contains(constructor);
    final bool isDelegate = type == _delegate && constructor == null;
    if (!isList && !isDelegate) return false;

    Expression? builder;
    for (final Argument arg in arguments.arguments) {
      if (arg is NamedArgument) {
        final String name = arg.name.lexeme;
        if (_callbackArguments.contains(name)) return false;
        if (isList && name == 'itemBuilder') builder = arg.argumentExpression;
      } else if (isDelegate) {
        // The delegate takes its builder as the only positional argument.
        builder = arg.argumentExpression;
      }
    }
    return builder != null && _returnsKeyedItem(builder);
  }

  /// Inspects an inline closure or a same-file tear-off used as the builder.
  static bool _returnsKeyedItem(Expression builder) {
    FunctionBody? body;
    FormalParameterList? parameters;
    if (builder is FunctionExpression) {
      body = builder.body;
      parameters = builder.parameters;
    } else if (builder is SimpleIdentifier) {
      body = SameFileHelper.lookUp(builder, builder.name)?.helper?.body;
      final AstNode? declaration = body?.parent;
      if (declaration is MethodDeclaration) {
        parameters = declaration.parameters;
      } else if (declaration is FunctionExpression) {
        parameters = declaration.parameters;
      }
    }
    if (body == null) return false;

    // The index is the builder's second parameter.
    final List<FormalParameter> list =
        parameters?.parameters.toList() ?? const <FormalParameter>[];
    final String? index = list.length > 1 ? list[1].name?.lexeme : null;

    final List<Expression> returned = <Expression>[];
    if (body is ExpressionFunctionBody) {
      returned.add(body.expression);
    } else if (body is BlockFunctionBody) {
      final _ReturnExpressionFinder finder = _ReturnExpressionFinder();
      body.block.accept(finder);
      returned.addAll(finder.returnedExpressions);
    }
    return returned.any((Expression e) => _hasDataKey(e, index));
  }

  /// True when [expr] builds a widget whose `key:` identifies the item itself.
  static bool _hasDataKey(Expression expr, String? index) {
    if (expr is ParenthesizedExpression) {
      return _hasDataKey(expr.expression, index);
    }
    if (expr is ConditionalExpression) {
      return _hasDataKey(expr.thenExpression, index) ||
          _hasDataKey(expr.elseExpression, index);
    }
    final ArgumentList? arguments = switch (expr) {
      InstanceCreationExpression() => expr.argumentList,
      MethodInvocation() => expr.argumentList,
      _ => null,
    };
    if (arguments == null) return false;
    for (final Argument arg in arguments.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'key') {
        return _isDataKey(arg.argumentExpression, index);
      }
    }
    return false;
  }

  /// A `ValueKey`/`ObjectKey` whose value depends on something besides the
  /// index; position-only and constant keys gain nothing from a lookup.
  static bool _isDataKey(Expression key, String? index) {
    String? type;
    ArgumentList? arguments;
    if (key is InstanceCreationExpression) {
      type = key.constructorName.type.name.lexeme;
      arguments = key.argumentList;
    } else if (key is MethodInvocation && key.target == null) {
      type = key.methodName.name;
      arguments = key.argumentList;
    }
    if (arguments == null || !_keyTypes.contains(type)) return false;

    final _RootIdentifierCollector roots = _RootIdentifierCollector();
    arguments.accept(roots);
    return roots.names.any((String name) => name != index);
  }
}

/// Collects the identifiers an expression reads from, skipping member and
/// method names (`index.toString()` reads only `index`).
class _RootIdentifierCollector extends RecursiveAstVisitor<void> {
  final Set<String> names = <String>{};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final AstNode? parent = node.parent;
    if (parent is MethodInvocation &&
        parent.methodName == node &&
        parent.target != null) {
      return;
    }
    if (parent is PropertyAccess && parent.propertyName == node) return;
    if (parent is PrefixedIdentifier && parent.identifier == node) return;
    names.add(node.name);
  }
}
