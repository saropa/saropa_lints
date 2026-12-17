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
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
// DartObject: reading evaluated constant insets in PreferClipBehaviorRule.
import 'package:analyzer/dart/constant/value.dart';
// EnumElement / parameter elements: layout-decision and opacity exemptions.
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../fixes/widget_layout/replace_container_with_transform_fix.dart';
import '../../fixes/widget_layout/shorten_edge_insets_constructor_fix.dart';
import '../../fixes/widget_layout/replace_border_all_with_from_border_side_fix.dart';
import '../../saropa_lint_rule.dart';
import '../../fixes/widget_layout/replace_container_with_sized_box_fix.dart';
import '../../fixes/widget_layout/prefer_sized_box_square_fix.dart';
import '../../fixes/widget_layout/prefer_center_over_align_fix.dart';
import '../../fixes/widget_layout/prefer_align_over_container_fix.dart';
import '../../fixes/widget_layout/prefer_padding_over_container_fix.dart';
import '../../fixes/widget_layout/prefer_constrained_box_over_container_fix.dart';
import '../../fixes/widget_layout/prefer_const_border_radius_fix.dart';
import '../../fixes/widget_layout/prefer_const_widgets_in_lists_fix.dart';
import '../../fixes/widget_layout/add_column_text_baseline_fix.dart';
import '../../fixes/widget_layout/add_main_axis_size_min_fix.dart';

class AvoidMisnamedPaddingRule extends SaropaLintRule {
  AvoidMisnamedPaddingRule() : super(code: _code);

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
    'avoid_misnamed_padding',
    '[avoid_misnamed_padding] A parameter or field named "padding" is being used to provide margin (spacing outside a widget) rather than actual padding (spacing inside a widget). This can confuse maintainers and lead to incorrect UI adjustments, as padding and margin serve distinct layout purposes in Flutter. {v3}',
    correctionMessage:
        'Rename the parameter or field to "margin" if it is used to control space outside the widget, or refactor the code to use it for true padding (space inside the widget). Ensure naming accurately reflects the widget’s layout intent to improve code clarity and maintainability. See Flutter layout documentation for guidance.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Check if class extends StatelessWidget or StatefulWidget
      if (!_isWidgetClass(node)) {
        return;
      }

      // Find "padding" fields
      final List<FieldDeclaration> paddingFields = <FieldDeclaration>[];
      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration) {
          for (final VariableDeclaration variable in member.fields.variables) {
            if (variable.name.lexeme == 'padding') {
              paddingFields.add(member);
            }
          }
        }
      }

      if (paddingFields.isEmpty) {
        return;
      }

      // Check build method for misuse patterns
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration && member.name.lexeme == 'build') {
          final _PaddingMisuseVisitor visitor = _PaddingMisuseVisitor();
          member.accept(visitor);

          if (visitor.hasMisuse) {
            // Report on the padding field declaration
            for (final FieldDeclaration paddingField in paddingFields) {
              reporter.atNode(paddingField.fields, code);
            }
          }
        }
      }
    });
  }

  /// Check if a class extends a Widget class
  bool _isWidgetClass(ClassDeclaration node) {
    final ExtendsClause? extendsClause = node.extendsClause;
    if (extendsClause == null) {
      return false;
    }

    final String superclassName = extendsClause.superclass.name.lexeme;
    return superclassName == 'StatelessWidget' ||
        superclassName == 'StatefulWidget' ||
        superclassName.endsWith('Widget');
  }
}

/// Visitor that detects if "padding" parameter is used as margin
class _PaddingMisuseVisitor extends RecursiveAstVisitor<void> {
  bool hasMisuse = false;

  /// Callback arguments that make their widget a tap target.
  static const Set<String> _tapCallbacks = <String>{
    'onTap',
    'onTapDown',
    'onTapUp',
    'onDoubleTap',
    'onLongPress',
    'onPressed',
  };

  /// Number of `child:` slots checked on the way up: the tap target's own
  /// `child:` plus the slots of at most TWO single-child wrappers between the
  /// Padding and the tap target. The loop gives up once this many slots were
  /// checked, so a third wrapper puts the tap target out of reach. Beyond
  /// that the padding no longer shapes the hit area in any way a reader would
  /// associate with the tap target.
  static const int _maxChildHops = 3;

  /// True when [node] is built inside the `child:` of a tappable widget,
  /// reached only through single-child `child:` wrappers.
  ///
  /// Why: spacing inside a tap target enlarges the hit area and the ink, so it
  /// is real padding. Detected from the callback argument rather than a widget
  /// name, so project wrappers around InkWell and buttons count too.
  ///
  /// Bug fix: the walk used to climb to the method boundary, so a whole page
  /// wrapped in a dismiss-keyboard `GestureDetector` exempted every Padding in
  /// it. It now stops at the first slot that is not `child:` (a page `body:`,
  /// a multi-child `children:` list, any other widget slot) and after
  /// [_maxChildHops] `child:` slots, i.e. at most two wrappers in between.
  static bool _isInsideTapTarget(AstNode node) {
    int hops = 0;
    for (
      AstNode? current = node.parent;
      current != null && current is! MethodDeclaration;
      current = current.parent
    ) {
      // A list or set literal means a multi-child parent (`children: [...]`):
      // the padding spaces siblings, not a tap target's content.
      if (current is ListLiteral || current is SetOrMapLiteral) return false;
      if (current is! NamedArgument) continue;
      // Any slot other than `child:` (`body:`, `home:`, `title:`) leaves the
      // single-child chain.
      if (current.name.lexeme != 'child') return false;
      final AstNode? list = current.parent;
      if (list is! ArgumentList) return false;
      if (_hasTapCallback(list)) return true;
      // This slot's widget is a wrapper, not the tap target. Stop at the
      // third wrapper: at most two may sit between the Padding and the target.
      hops++;
      if (hops >= _maxChildHops) return false;
    }
    return false;
  }

  /// True when [list] passes a non-null tap callback, making its widget a tap
  /// target.
  static bool _hasTapCallback(ArgumentList list) => list.arguments.any(
    (Argument a) =>
        a is NamedArgument &&
        _tapCallbacks.contains(a.name.lexeme) &&
        // `onTap: null` can never be tapped.
        a.argumentExpression is! NullLiteral,
  );

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Check for: Padding(padding: padding, ...)
    final String constructorName = node.constructorName.type.name.lexeme;
    if (constructorName == 'Padding' && !_isInsideTapTarget(node)) {
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'padding') {
          final String valueSource = arg.argumentExpression.toSource();
          // Check if it references the "padding" field
          if (valueSource == 'padding' ||
              valueSource.startsWith('padding ') ||
              valueSource.startsWith('padding?') ||
              valueSource.contains('widget.padding')) {
            hasMisuse = true;
          }
        }
      }
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Check for: .withPadding(padding), unless it pads a tap target's content
    if (node.methodName.name == 'withPadding' && !_isInsideTapTarget(node)) {
      for (final Argument arg in node.argumentList.arguments) {
        final String argSource = arg.toSource();
        if (argSource == 'padding' ||
            argSource.startsWith('padding ') ||
            argSource.contains('widget.padding')) {
          hasMisuse = true;
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when Image widget is missing semanticLabel (alt text).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// Image.asset('logo.png')  // No semantic label
/// ```
///
/// Example of **good** code:
/// ```dart
/// Image.asset(
///   'logo.png',
///   semanticLabel: 'Company logo',
/// )
/// ```
class AvoidWrappingInPaddingRule extends SaropaLintRule {
  AvoidWrappingInPaddingRule() : super(code: _code);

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
    'avoid_wrapping_in_padding',
    '[avoid_wrapping_in_padding] Widget has its own padding property, avoid wrapping in Padding. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Use the padding property of the child widget instead. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _widgetsWithPadding = <String>{
    'Container',
    'Card',
    'ListTile',
    'GridTile',
    'Chip',
    'ActionChip',
    'ChoiceChip',
    'FilterChip',
    'InputChip',
    'ElevatedButton',
    'TextButton',
    'OutlinedButton',
    'IconButton',
    'FloatingActionButton',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Padding') return;

      // Find the child argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'child') {
          final Expression childExpr = arg.argumentExpression;
          if (childExpr is InstanceCreationExpression) {
            final String childType = childExpr.constructorName.type.name.lexeme;
            if (_widgetsWithPadding.contains(childType)) {
              reporter.atNode(node);
            }
          }
        }
      }
    });
  }
}

/// Warns when RenderObject setters don't check for equality.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// RenderObject property setters should check if the new value equals
/// the old value before updating and marking needs layout/paint.
///
/// Example of **bad** code:
/// ```dart
/// set color(Color value) {
///   _color = value;
///   markNeedsPaint();
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// set color(Color value) {
///   if (_color == value) return;
///   _color = value;
///   markNeedsPaint();
/// }
/// ```
class CheckForEqualsInRenderObjectSettersRule extends SaropaLintRule {
  CheckForEqualsInRenderObjectSettersRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'check_for_equals_in_render_object_setters',
    '[check_for_equals_in_render_object_setters] RenderObject setter should check equality before updating. RenderObject property setters should check if the new value equals the old value before updating and marking needs layout/paint. {v5}',
    correctionMessage:
        'Add equality check: if (_field == value) return; before assignment. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Check if this class extends RenderObject or similar
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause == null) return;

      final String? superName = extendsClause.superclass.element?.name;
      if (superName == null) return;

      // Common RenderObject subclasses
      if (!superName.startsWith('Render') && superName != 'RenderObject') {
        return;
      }

      // Check each setter
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration && member.isSetter) {
          _checkSetter(member, reporter);
        }
      }
    });
  }

  void _checkSetter(
    MethodDeclaration setter,
    SaropaDiagnosticReporter reporter,
  ) {
    final FunctionBody body = setter.body;

    // Check if setter has markNeeds* call
    bool hasMarkNeeds = false;
    bool hasEqualityCheck = false;

    body.visitChildren(
      _RenderObjectSetterVisitor(
        onMarkNeeds: () => hasMarkNeeds = true,
        onEqualityCheck: () => hasEqualityCheck = true,
      ),
    );

    // If it has markNeeds but no equality check, warn
    if (hasMarkNeeds && !hasEqualityCheck) {
      reporter.atNode(setter);
    }
  }
}

class _RenderObjectSetterVisitor extends RecursiveAstVisitor<void> {
  _RenderObjectSetterVisitor({
    required this.onMarkNeeds,
    required this.onEqualityCheck,
  });

  final void Function() onMarkNeeds;
  final void Function() onEqualityCheck;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = node.methodName.name;
    if (name.startsWith('markNeeds')) {
      onMarkNeeds();
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    // Check for equality comparison in condition
    final Expression condition = node.expression;
    if (condition is BinaryExpression) {
      if (condition.operator.type == TokenType.EQ_EQ) {
        onEqualityCheck();
      }
    }
    super.visitIfStatement(node);
  }
}

/// Warns when updateRenderObject doesn't update all properties set in createRenderObject.
///
/// Since: v1.1.19 | Updated: v4.13.0 | Rule version: v4
///
/// When a RenderObjectWidget creates a RenderObject with properties, the
/// updateRenderObject method should update all those same properties.
///
/// Example of **bad** code:
/// ```dart
/// class MyWidget extends LeafRenderObjectWidget {
///   final Color color;
///   final double size;
///
///   @override
///   RenderObject createRenderObject(BuildContext context) {
///     return MyRenderObject()
///       ..color = color
///       ..size = size;
///   }
///
///   @override
///   void updateRenderObject(BuildContext context, MyRenderObject renderObject) {
///     renderObject.color = color;  // Missing size update!
///   }
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class MyWidget extends LeafRenderObjectWidget {
///   final Color color;
///   final double size;
///
///   @override
///   RenderObject createRenderObject(BuildContext context) {
///     return MyRenderObject()
///       ..color = color
///       ..size = size;
///   }
///
///   @override
///   void updateRenderObject(BuildContext context, MyRenderObject renderObject) {
///     renderObject
///       ..color = color
///       ..size = size;
///   }
/// }
/// ```
class ConsistentUpdateRenderObjectRule extends SaropaLintRule {
  ConsistentUpdateRenderObjectRule() : super(code: _code);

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
    'consistent_update_render_object',
    '[consistent_update_render_object] updateRenderObject may be missing property updates from createRenderObject. When a RenderObjectWidget creates a RenderObject with properties, the updateRenderObject method should update all those same properties. {v4}',
    correctionMessage:
        'Ensure all properties set in createRenderObject are also updated in updateRenderObject.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _renderObjectWidgetBases = <String>{
    'LeafRenderObjectWidget',
    'SingleChildRenderObjectWidget',
    'MultiChildRenderObjectWidget',
    'RenderObjectWidget',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Check if this is a RenderObjectWidget subclass
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause == null) return;

      final String? superName = extendsClause.superclass.element?.name;
      if (superName == null || !_renderObjectWidgetBases.contains(superName)) {
        return;
      }

      // Find createRenderObject and updateRenderObject methods
      MethodDeclaration? createMethod;
      MethodDeclaration? updateMethod;

      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration) {
          if (member.name.lexeme == 'createRenderObject') {
            createMethod = member;
          } else if (member.name.lexeme == 'updateRenderObject') {
            updateMethod = member;
          }
        }
      }

      // If no createRenderObject, nothing to check
      if (createMethod == null) return;

      // Collect properties set in createRenderObject
      final Set<String> createProperties = <String>{};
      createMethod.body.visitChildren(
        _PropertyAssignmentFinder((String name) {
          createProperties.add(name);
        }),
      );

      // If no properties set, nothing to check
      if (createProperties.isEmpty) return;

      // If updateRenderObject is missing, warn
      if (updateMethod == null) {
        reporter.atNode(node);
        return;
      }

      // Collect properties set in updateRenderObject
      final Set<String> updateProperties = <String>{};
      updateMethod.body.visitChildren(
        _PropertyAssignmentFinder((String name) {
          updateProperties.add(name);
        }),
      );

      // Check if any createRenderObject properties are missing in updateRenderObject
      final Set<String> missingProperties = createProperties.difference(
        updateProperties,
      );
      if (missingProperties.isNotEmpty) {
        reporter.atNode(updateMethod);
      }
    });
  }
}

class _PropertyAssignmentFinder extends RecursiveAstVisitor<void> {
  _PropertyAssignmentFinder(this.onProperty);
  final void Function(String) onProperty;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // Look for property assignments like renderObject.color = value
    // or cascades like ..color = value
    final Expression leftSide = node.leftHandSide;
    if (leftSide is PrefixedIdentifier) {
      onProperty(leftSide.identifier.name);
    } else if (leftSide is PropertyAccess) {
      onProperty(leftSide.propertyName.name);
    }
    super.visitAssignmentExpression(node);
  }
}

/// Warns when non-const BorderRadius constructors are used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Example of **bad** code:
/// ```dart
/// BorderRadius.circular(8)  // Not const
/// ```
///
/// Example of **good** code:
/// ```dart
/// const BorderRadius.all(Radius.circular(8))
/// ```
class PreferConstBorderRadiusRule extends SaropaLintRule {
  PreferConstBorderRadiusRule() : super(code: _code);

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
    'prefer_const_border_radius',
    '[prefer_const_border_radius] Prefer const BorderRadius.all for constant border radius. Non-const BorderRadius constructors are used. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Use const BorderRadius.all(Radius.circular(x)) instead. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferConstBorderRadiusFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for BorderRadius.circular
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'BorderRadius') return;
      if (node.methodName.name != 'circular') return;

      // Check if it's already in a const context
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression && current.isConst) {
          return; // Already const
        }
        if (current is VariableDeclaration) {
          final AstNode? parent = current.parent;
          if (parent is VariableDeclarationList && parent.isConst) {
            return; // Variable is const
          }
        }
        current = current.parent;
      }

      reporter.atNode(node);
    });
  }
}

/// Warns when incorrect EdgeInsets constructor is used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Suggests using more specific constructors when appropriate.
///
/// Example of **bad** code:
/// ```dart
/// EdgeInsets.fromLTRB(8, 8, 8, 8)  // Use .all instead
/// EdgeInsets.only(left: 8, right: 8)  // Use .symmetric instead
/// ```
///
/// Example of **good** code:
/// ```dart
/// EdgeInsets.all(8)
/// EdgeInsets.symmetric(horizontal: 8)
/// ```
class PreferCorrectEdgeInsetsConstructorRule extends SaropaLintRule {
  PreferCorrectEdgeInsetsConstructorRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_correct_edge_insets_constructor',
    '[prefer_correct_edge_insets_constructor] EdgeInsets constructor is more verbose than necessary when all values are equal or symmetric. Use .all() or .symmetric() to improve readability and communicate intent more clearly. {v5}',
    correctionMessage:
        'Use .all() for equal values or .symmetric() for symmetric values. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'EdgeInsets') return;

      final String? constructorName = node.constructorName.name?.name;

      if (constructorName == 'fromLTRB') {
        _checkFromLTRB(node, reporter);
      } else if (constructorName == 'only') {
        _checkOnly(node, reporter);
      }
    });
  }

  void _checkFromLTRB(
    InstanceCreationExpression node,
    SaropaDiagnosticReporter reporter,
  ) {
    final NodeList<Argument> args = node.argumentList.arguments;
    if (args.length != 4) return;

    // Get all values as strings
    final List<String> values = args.map((Argument e) => e.toSource()).toList();

    // Check if all values are the same (could use .all)
    if (values.toSet().length == 1) {
      reporter.atNode(node);
    }
    // Check if left==right and top==bottom (could use .symmetric)
    else if (values[0] == values[2] && values[1] == values[3]) {
      reporter.atNode(node);
    }
  }

  void _checkOnly(
    InstanceCreationExpression node,
    SaropaDiagnosticReporter reporter,
  ) {
    final NodeList<Argument> args = node.argumentList.arguments;

    // Extract named arguments
    String? left, right, top, bottom;
    for (final Argument arg in args) {
      if (arg is NamedArgument) {
        final String name = arg.name.lexeme;
        final String value = arg.argumentExpression.toSource();
        switch (name) {
          case 'left':
            left = value;
          case 'right':
            right = value;
          case 'top':
            top = value;
          case 'bottom':
            bottom = value;
        }
      }
    }

    // Check if all present values are the same (could use .all)
    final List<String?> presentValues = <String?>[
      left,
      right,
      top,
      bottom,
    ].where((String? v) => v != null).toList();
    if (presentValues.length == 4 && presentValues.toSet().length == 1) {
      reporter.atNode(node);
    }
    // Check for symmetric patterns
    else if (left != null &&
        right != null &&
        left == right &&
        top == null &&
        bottom == null) {
      reporter.atNode(node);
    } else if (top != null &&
        bottom != null &&
        top == bottom &&
        left == null &&
        right == null) {
      reporter.atNode(node);
    }
  }

  // Offers the quick fix; the producer itself declines unsafe shapes.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ShortenEdgeInsetsConstructorFix(context: context),
  ];
}

/// Warns when Hero widget is used without defining heroTag.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// **Stylistic rule (opt-in only).** Naming convention with no performance or correctness impact.
///
/// Example of **bad** code:
/// ```dart
/// Hero(
///   child: Image.asset('image.png'),
/// )  // Missing heroTag
/// ```
///
/// Example of **good** code:
/// ```dart
/// Hero(
///   tag: 'my-hero-tag',
///   child: Image.asset('image.png'),
/// )
/// ```
class AvoidBorderAllRule extends SaropaLintRule {
  AvoidBorderAllRule() : super(code: _code);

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
    'avoid_border_all',
    '[avoid_border_all] Prefer Border.fromBorderSide for const borders. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Use const Border.fromBorderSide(BorderSide(..)) instead. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for Border.all
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'Border') return;
      if (node.methodName.name != 'all') return;

      reporter.atNode(node);
    });

    // Resolved analysis rewrites `Border.all` into a constructor call;
    // the invocation visitor above only sees unresolved source.
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ConstructorName constructor = node.constructorName;
      if (constructor.type.importPrefix != null) return;
      if (constructor.type.name.lexeme != 'Border') return;
      if (constructor.name?.name != 'all') return;

      reporter.atNode(node);
    });
  }

  // Offers the quick fix; the producer itself declines unsafe shapes.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceBorderAllWithFromBorderSideFix(context: context),
  ];
}

// =============================================================================
// FUTURE RULES
// =============================================================================

/// Future rule: avoid-deeply-nested-widgets
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Warns when widget tree nesting exceeds a reasonable depth.
///
/// Deep nesting makes code hard to read and maintain. Extract subtrees
/// into separate widgets for better readability.
///
/// Example of **bad** code:
/// ```dart
/// return Container(
///   child: Padding(
///     child: Column(
///       children: [
///         Row(
///           children: [
///             Expanded(
///               child: Card(
///                 child: ListTile(
///                   title: Text('...'),  // Too deep!
///                 ),
///               ),
///             ),
///           ],
///         ),
///       ],
///     ),
///   ),
/// );
/// ```
class AvoidDeeplyNestedWidgetsRule extends SaropaLintRule {
  AvoidDeeplyNestedWidgetsRule() : super(code: _code);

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
    'avoid_deeply_nested_widgets',
    '[avoid_deeply_nested_widgets] Widget tree is too deeply nested, exceeding the recommended nesting depth. Deep nesting reduces build method readability and increases the risk of layout overflow errors at runtime. {v6}',
    correctionMessage:
        'Extract subtrees into separate widgets to improve readability. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  static const int _maxDepth = 8;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      // Find nested widget depth
      final _WidgetDepthVisitor visitor = _WidgetDepthVisitor(
        _maxDepth,
        reporter,
        code,
      );
      node.body.accept(visitor);
    });
  }
}

class _WidgetDepthVisitor extends RecursiveAstVisitor<void> {
  _WidgetDepthVisitor(this.maxDepth, this.reporter, this.code);

  final int maxDepth;
  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  int _currentDepth = 0;
  bool _hasReported = false;

  // Cached patterns for performance - avoids 19 string comparisons per widget
  static const Set<String> _exactWidgetNames = <String>{
    'Text',
    'Icon',
    'Image',
  };

  static final RegExp _widgetSuffixPattern = RegExp(
    r'(Widget|Button|Text|Container|Card|Row|Column|Padding|Center|'
    r'Expanded|Flexible|SizedBox|Scaffold|AppBar|ListView|GridView|Stack)$',
  );

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Check if this looks like a widget (PascalCase name)
    final String typeName = node.constructorName.type.name.lexeme;
    if (_looksLikeWidget(typeName)) {
      _currentDepth++;

      if (_currentDepth > maxDepth && !_hasReported) {
        reporter.atNode(node);
        _hasReported = true;
      }

      super.visitInstanceCreationExpression(node);
      _currentDepth--;
    } else {
      super.visitInstanceCreationExpression(node);
    }
  }

  bool _looksLikeWidget(String name) {
    // O(1) lookup for exact matches, then single regex check for suffixes
    return _exactWidgetNames.contains(name) ||
        _widgetSuffixPattern.hasMatch(name);
  }
}

/// Warns when AnimationController is created without proper disposal.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: require_animation_controller_dispose
///
/// Example of **bad** code:
/// ```dart
/// late AnimationController _controller;
/// @override
/// void initState() {
///   _controller = AnimationController(vsync: this);
/// }
/// // Missing dispose!
/// ```
///
/// Example of **good** code:
/// ```dart
/// late AnimationController _controller;
/// @override
/// void initState() {
///   _controller = AnimationController(vsync: this);
/// }
/// @override
/// void dispose() {
///   _controller.dispose();
///   super.dispose();
/// }
/// ```
class PreferConstWidgetsInListsRule extends SaropaLintRule {
  PreferConstWidgetsInListsRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_const_widgets_in_lists',
    '[prefer_const_widgets_in_lists] Widget list recreated on every rebuild. If elements are constant, the entire list can be const. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v4}',
    correctionMessage:
        'Add const keyword: const [Text("a"), Text("b")]. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferConstWidgetsInListsFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addListLiteral((ListLiteral node) {
      // Skip if already explicitly const
      if (node.constKeyword != null) return;

      // Skip if implicitly const (const declaration, enum, etc.)
      if (_isInConstContext(node)) return;

      // Skip if the list element type is not a Widget subclass
      if (!_isWidgetListType(node)) return;

      // Check if all elements are potentially const widgets
      bool allPotentiallyConst = true;
      bool hasWidgets = false;

      for (final CollectionElement element in node.elements) {
        if (element is InstanceCreationExpression) {
          hasWidgets = true;
          // Check if it's already marked const
          if (element.keyword?.type != Keyword.CONST) {
            // Check if constructor could be const
            if (!_couldBeConst(element)) {
              allPotentiallyConst = false;
              break;
            }
          }
        } else if (element is! SpreadElement) {
          allPotentiallyConst = false;
          break;
        }
      }

      if (hasWidgets && allPotentiallyConst && node.elements.isNotEmpty) {
        reporter.atNode(node);
      }
    });
  }

  /// Check if the list's element type is a Widget subclass.
  bool _isWidgetListType(ListLiteral node) {
    final TypeArgumentList? typeArgs = node.typeArguments;
    if (typeArgs != null && typeArgs.arguments.isNotEmpty) {
      final DartType? listElementType = typeArgs.arguments.first.type;
      if (listElementType != null) {
        return _isWidgetType(listElementType);
      }
    }

    // No explicit type argument — check first element's static type
    for (final CollectionElement element in node.elements) {
      if (element is InstanceCreationExpression) {
        final DartType? type = element.staticType;
        if (type != null) return _isWidgetType(type);
      }
    }

    return false;
  }

  /// Returns true if [type] is or extends Widget from Flutter.
  bool _isWidgetType(DartType type) {
    if (type is! InterfaceType) return false;
    for (InterfaceType? t = type; t != null;) {
      if (t.element.name == 'Widget' &&
          t.element.library.identifier.startsWith('package:flutter/')) {
        return true;
      }
      t = t.element.supertype;
    }
    return false;
  }

  /// Check if a node is within a const context (const declaration,
  /// const constructor, enum body, annotation, or const collection).
  bool _isInConstContext(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is VariableDeclarationList && current.isConst) {
        return true;
      }
      if (current is InstanceCreationExpression && current.isConst) {
        return true;
      }
      if (current is EnumDeclaration) return true;
      if (current is Annotation) return true;
      if (current is ListLiteral && current.constKeyword != null) {
        return true;
      }
      if (current is SetOrMapLiteral && current.constKeyword != null) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  bool _couldBeConst(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument) {
        if (!_isConstExpression(arg.argumentExpression)) return false;
      } else if (!_isConstExpression(arg.argumentExpression)) {
        return false;
      }
    }
    return true;
  }

  bool _isConstExpression(Expression expr) {
    return expr is IntegerLiteral ||
        expr is DoubleLiteral ||
        expr is StringLiteral ||
        expr is BooleanLiteral ||
        expr is NullLiteral ||
        expr is SymbolLiteral ||
        (expr is InstanceCreationExpression &&
            expr.keyword?.type == Keyword.CONST);
  }
}

/// Future rule: avoid-scaffold-messenger-of-context
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Warns when using ScaffoldMessenger.of(context) directly instead of storing it.
///
/// Example of **bad** code:
/// ```dart
/// onPressed: () async {
///   await someAsyncWork();
///   ScaffoldMessenger.of(context).showSnackBar(...);
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// onPressed: () async {
///   final messenger = ScaffoldMessenger.of(context);
///   await someAsyncWork();
///   messenger.showSnackBar(...);
/// }
/// ```
class AvoidLayoutBuilderMisuseRule extends SaropaLintRule {
  AvoidLayoutBuilderMisuseRule() : super(code: _code);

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
    'avoid_layout_builder_misuse',
    '[avoid_layout_builder_misuse] LayoutBuilder should use constraints in its builder. LayoutBuilder is used inefficiently. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Ensure the builder actually uses the constraints parameter. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName == 'LayoutBuilder') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'builder') {
            final Expression builderExpr = arg.argumentExpression;
            if (builderExpr is FunctionExpression) {
              final FormalParameterList? params = builderExpr.parameters;
              if (params != null && params.parameters.length >= 2) {
                final String? constraintsName =
                    params.parameters[1].name?.lexeme;
                if (constraintsName != null &&
                    !constraintsName.startsWith('_')) {
                  // Check if constraints is used in body
                  final Set<String> usedIds = <String>{};
                  builderExpr.body.visitChildren(
                    _SimpleIdentifierCollector(usedIds),
                  );
                  if (!usedIds.contains(constraintsName)) {
                    reporter.atNode(node.constructorName, code);
                  }
                }
              }
            }
          }
        }
      }
    });
  }
}

class _SimpleIdentifierCollector extends RecursiveAstVisitor<void> {
  _SimpleIdentifierCollector(this.identifiers);
  final Set<String> identifiers;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    identifiers.add(node.name);
    super.visitSimpleIdentifier(node);
  }
}

/// Future rule: avoid-repainting-boundary-misuse
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Warns when RepaintBoundary is used around static content.
///
/// Example of **bad** code:
/// ```dart
/// RepaintBoundary(
///   child: const Text('Static text'),  // No benefit for static content
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// RepaintBoundary(
///   child: AnimatedWidget(),  // Isolates frequently changing content
/// )
/// ```
class AvoidRepaintBoundaryMisuseRule extends SaropaLintRule {
  AvoidRepaintBoundaryMisuseRule() : super(code: _code);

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
    'avoid_repaint_boundary_misuse',
    '[avoid_repaint_boundary_misuse] RepaintBoundary around const/static content provides no benefit. RepaintBoundary is used around static content. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Use RepaintBoundary for frequently repainting content. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName == 'RepaintBoundary') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'child') {
            final Expression child = arg.argumentExpression;
            // Check if child is const
            if (child is InstanceCreationExpression &&
                child.keyword?.type == Keyword.CONST) {
              reporter.atNode(node.constructorName, code);
            }
          }
        }
      }
    });
  }
}

/// Future rule: avoid-singlechildscrollview-with-column
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Warns when SingleChildScrollView wraps a Column with Expanded children.
///
/// Alias: avoid_single_child_scroll_view_list
///
/// Example of **bad** code:
/// ```dart
/// SingleChildScrollView(
///   child: Column(
///     children: [
///       Expanded(child: Container()),  // Expanded won't work!
///     ],
///   ),
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// ListView(
///   children: [...],
/// )
/// ```
class AvoidGestureDetectorInScrollViewRule extends SaropaLintRule {
  AvoidGestureDetectorInScrollViewRule() : super(code: _code);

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
    'avoid_gesture_detector_in_scrollview',
    '[avoid_gesture_detector_in_scrollview] GestureDetector around scrollable can cause gesture conflicts. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Move GestureDetector to individual items inside the scrollable. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _scrollableWidgets = <String>{
    'ListView',
    'GridView',
    'SingleChildScrollView',
    'CustomScrollView',
    'PageView',
    'NestedScrollView',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName == 'GestureDetector' || typeName == 'InkWell') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'child') {
            final Expression child = arg.argumentExpression;
            if (child is InstanceCreationExpression) {
              final String childType = child.constructorName.type.name.lexeme;
              if (_scrollableWidgets.contains(childType)) {
                reporter.atNode(node.constructorName, code);
              }
            }
          }
        }
      }
    });
  }
}

/// Future rule: avoid-stateful-widget-in-list
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Warns when StatefulWidget is created inline in a list builder.
///
/// Example of **bad** code:
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) => StatefulWidget(),  // Creates new instance each rebuild
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) => StatelessWidget(key: ValueKey(index)),
/// )
/// ```
class PreferOpacityWidgetRule extends SaropaLintRule {
  PreferOpacityWidgetRule() : super(code: _code);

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
    'prefer_opacity_widget',
    '[prefer_opacity_widget] Use Opacity widget for complex child widgets. StatefulWidget is created inline in a list builder. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v6}',
    correctionMessage:
        'Opacity widget can optimize rendering of transparent content. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name == 'withOpacity' ||
          node.methodName.name == 'withAlpha') {
        // Check if this is part of a color argument to a container-like widget
        final AstNode? parent = node.parent;
        if (parent is NamedArgument && parent.name.lexeme == 'color') {
          final AstNode? grandparent = parent.parent?.parent;
          if (grandparent is InstanceCreationExpression) {
            final String typeName =
                grandparent.constructorName.type.name.lexeme;
            if (typeName == 'Container' || typeName == 'DecoratedBox') {
              // Check if it has a child that might be expensive
              for (final Argument arg in grandparent.argumentList.arguments) {
                if (arg is NamedArgument && arg.name.lexeme == 'child') {
                  reporter.atNode(node);
                  break;
                }
              }
            }
          }
        }
      }
    });
  }
}

/// Warns when dependOnInheritedWidgetOfExactType is called in initState.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v3
///
/// **Performance benefit:** Container internally creates DecoratedBox, ConstrainedBox, and other widgets. SizedBox is a single lightweight widget with fewer allocations.
///
/// Example of **bad** code:
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   final theme = Theme.of(context); // BAD
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// @override
/// void didChangeDependencies() {
///   super.didChangeDependencies();
///   final theme = Theme.of(context); // OK
/// }
/// ```
class PreferSizedBoxForWhitespaceRule extends SaropaLintRule {
  PreferSizedBoxForWhitespaceRule() : super(code: _code);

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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceContainerWithSizedBoxFix(context: context),
  ];

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_sized_box_for_whitespace',
    '[prefer_sized_box_for_whitespace] Container creates unnecessary intermediate widgets (DecoratedBox, ConstrainedBox) when used only for whitespace. SizedBox is a single lightweight widget with fewer allocations and faster layout. {v3}',
    correctionMessage:
        'SizedBox is more efficient for spacing. Use SizedBox(width:) or SizedBox(height:).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Container') return;

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      // Check if Container only has width/height arguments (and optionally key)
      bool hasWidth = false;
      bool hasHeight = false;
      bool hasOtherArgs = false;

      for (final Argument arg in args) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'width') {
            hasWidth = true;
          } else if (name == 'height') {
            hasHeight = true;
          } else if (name == 'key') {
            // key is fine
          } else {
            hasOtherArgs = true;
          }
        } else {
          // Positional argument means child
          hasOtherArgs = true;
        }
      }

      // Warn if Container only has width/height and no other properties
      if ((hasWidth || hasHeight) && !hasOtherArgs) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Scaffold widgets are nested inside other Scaffolds.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v5
///
/// Nested Scaffolds can cause layout issues, unexpected behavior with
/// drawers, snackbars, and other Scaffold features.
///
/// Example of **bad** code:
/// ```dart
/// Scaffold(
///   body: Scaffold(  // Nested Scaffold
///     appBar: AppBar(),
///     body: Container(),
///   ),
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// Scaffold(
///   appBar: AppBar(),
///   body: CustomScrollView(...),
/// )
/// ```
class AvoidNestedScaffoldsRule extends SaropaLintRule {
  AvoidNestedScaffoldsRule() : super(code: _code);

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
    'avoid_nested_scaffolds',
    '[avoid_nested_scaffolds] Nested Scaffold widget detected inside another Scaffold. This creates duplicate app bars, floating action buttons, and bottom navigation, leading to broken layout, gesture conflicts, and a confusing user experience. {v5}',
    correctionMessage:
        'Remove the inner Scaffold and use its body content directly. Share app bars and bottom navigation from the outer Scaffold.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Scaffold') return;

      // Check if any parent is also a Scaffold
      if (_hasScaffoldAncestor(node)) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  bool _hasScaffoldAncestor(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (typeName == 'Scaffold') {
          return true;
        }
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when multiple MaterialApp widgets exist in the widget tree.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v3
///
/// Having multiple MaterialApp widgets can cause routing issues,
/// theme inconsistencies, and memory problems. There should be only
/// one MaterialApp at the root of your application.
///
/// Example of **bad** code:
/// ```dart
/// MaterialApp(
///   home: MaterialApp(  // Multiple MaterialApp!
///     home: MyHomePage(),
///   ),
/// )
/// ```
///
/// Example of **good** code:
/// ```dart
/// MaterialApp(
///   home: MyHomePage(),
/// )
/// ```
class AvoidSizedBoxExpandRule extends SaropaLintRule {
  AvoidSizedBoxExpandRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_sized_box_expand',
    '[avoid_sized_box_expand] SizedBox.expand() fills all available space unconditionally, causing unpredictable layout overflow in constrained parents. '
        'Inside a Column, Row, or other flex widget without explicit constraints, expand() can trigger unbounded height/width errors or silently push sibling widgets off-screen. {v3}',
    correctionMessage:
        'Use SizedBox with explicit width and height values for predictable sizing, or use Expanded/Flexible inside flex widgets to share space proportionally. '
        'If you need to fill available space, use LayoutBuilder to measure constraints before deciding dimensions.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'SizedBox') return;

      if (node.constructorName.name?.name == 'expand') {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when long Text could be SelectableText.
///
/// Long text that users might want to copy should use SelectableText.
///
/// Example of **bad** code:
/// ```dart
/// Text('Very long paragraph that users might want to copy...')
/// ```
///
/// Example of **good** code:
/// ```dart
/// SelectableText('Very long paragraph...')
/// ```

/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v4
///
/// Warns when Row or Column children alternate between content widgets and
/// identical spacer widgets (SizedBox or Spacer), suggesting the `spacing`
/// parameter instead.
///
/// Modern Flutter's Row and Column support a `spacing` parameter that adds
/// uniform space between children automatically, eliminating manual spacers.
///
/// Only flags when the children follow an alternating pattern:
/// `[content, spacer, content, spacer, content, ...]` where all spacers are
/// identical (same type and same size value).
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// Column(
///   children: [
///     Text('Hello'),
///     SizedBox(height: 8),
///     Text('World'),
///     SizedBox(height: 8),
///     Text('!'),
///   ],
/// )
/// ```
///
/// #### GOOD:
/// ```dart
/// Column(
///   spacing: 8,
///   children: [
///     Text('Hello'),
///     Text('World'),
///     Text('!'),
///   ],
/// )
/// ```
class PreferSpacingOverSizedBoxRule extends SaropaLintRule {
  PreferSpacingOverSizedBoxRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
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
      'Column(\n'
      '  children: [\n'
      '    Text("A"),\n'
      '    SizedBox(height: 8),\n'
      '    Text("B"),\n'
      '  ],\n'
      ')';

  @override
  String get exampleGood =>
      'Column(\n'
      '  spacing: 8,\n'
      '  children: [Text("A"), Text("B")],\n'
      ')';

  static const LintCode _code = LintCode(
    'prefer_spacing_over_sizedbox',
    '[prefer_spacing_over_sizedbox] Using SizedBox for gaps instead of the spacing parameter is a stylistic API choice. Both achieve the same layout with no performance difference. Enable via the stylistic tier. {v4}',
    correctionMessage:
        'Remove spacer children and add spacing: <value> to the '
        'Row/Column constructor. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _flexWidgets = <String>{'Row', 'Column'};
  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_flexWidgets.contains(typeName)) return;

      if (_hasSpacingParam(node) || !_hasAlternatingSpacers(node, typeName)) {
        return;
      }

      reporter.atNode(node.constructorName, code);
    });
  }

  static bool _hasSpacingParam(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'spacing') {
        return true;
      }
    }
    return false;
  }

  /// Checks if children follow [content, spacer, content, spacer, ...] pattern
  /// with all spacers being identical.
  static bool _hasAlternatingSpacers(
    InstanceCreationExpression node,
    String typeName,
  ) {
    final ListLiteral? childrenList = _getChildrenList(node);
    if (childrenList == null) return false;

    final List<CollectionElement> elements = childrenList.elements;

    // Need at least 3 elements: content, spacer, content
    if (elements.length < 3 || elements.length.isEven) return false;

    String? spacerSource;

    for (int i = 0; i < elements.length; i++) {
      final CollectionElement element = elements[i];

      // Spread elements break the pattern
      if (element is! Expression) return false;

      if (i.isOdd) {
        // Odd-indexed: must be a spacer
        final String? source = _getSpacerKey(element, typeName);
        if (source == null) return false;

        if (spacerSource == null) {
          spacerSource = source;
        } else if (spacerSource != source) {
          return false; // Different spacers
        }
      } else {
        // Even-indexed: must NOT be a spacer
        if (_getSpacerKey(element, typeName) != null) return false;
      }
    }

    return spacerSource != null;
  }

  static ListLiteral? _getChildrenList(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'children') {
        final Expression value = arg.argumentExpression;
        if (value is ListLiteral) return value;
      }
    }
    return null;
  }

  /// Returns a comparison key for a spacer expression, or null if the
  /// expression is not a spacer. Equal keys mean "the same spacer".
  ///
  /// The key normalizes the spacer's relevant dimension by its numeric VALUE,
  /// not its rendered source text. Comparing `toSource()` treated
  /// `SizedBox(height: 8)` and `SizedBox(height: 8.0)` as different spacers
  /// (so the alternating-spacer pattern was missed) even though both produce an
  /// identical 8-pixel gap. Normalizing IntegerLiteral/DoubleLiteral to a single
  /// numeric value makes `8` and `8.0` compare equal, while genuinely different
  /// gaps (8 vs 16) still differ.
  static String? _getSpacerKey(Expression expr, String parentType) {
    if (expr is! InstanceCreationExpression) return null;

    final String name = expr.constructorName.type.name.lexeme;

    if (name == 'Spacer') {
      // Spacer() with no arguments or only default flex
      return expr.toSource();
    }

    if (name == 'SizedBox') {
      // Must not have a child
      bool hasChild = false;
      Expression? dimensionValue;

      final String expectedArg = parentType == 'Column' ? 'height' : 'width';

      for (final Argument arg in expr.argumentList.arguments) {
        if (arg is NamedArgument) {
          if (arg.name.lexeme == 'child') {
            hasChild = true;
          } else if (arg.name.lexeme == expectedArg) {
            dimensionValue = arg.argumentExpression;
          }
        }
      }

      if (hasChild || dimensionValue == null) return null;

      // Key by numeric value when the dimension is a numeric literal so that
      // `8` and `8.0` collapse to the same spacer; fall back to source text for
      // non-literal dimensions (named constants, expressions) where two equal
      // values cannot be proven without resolution.
      final double? numeric = _numericLiteralValue(dimensionValue);
      if (numeric != null) {
        return 'SizedBox:$expectedArg:$numeric';
      }
      return 'SizedBox:$expectedArg:${dimensionValue.toSource()}';
    }

    return null;
  }

  /// Returns the numeric value of an Integer/DoubleLiteral, or null otherwise.
  /// Integers are widened to double so `8` and `8.0` produce the same value.
  static double? _numericLiteralValue(Expression expr) {
    if (expr is IntegerLiteral) return expr.value?.toDouble();
    if (expr is DoubleLiteral) return expr.value;
    return null;
  }
}

/// Warns when Material 2 is explicitly enabled via useMaterial3: false.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Material 3 is the default since Flutter 3.16. Explicitly disabling it
/// prevents access to M3 features and may cause issues in future Flutter
/// versions.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// ThemeData(
///   useMaterial3: false,  // Explicitly disabling M3
/// )
/// ```
///
/// #### GOOD:
/// ```dart
/// ThemeData(
///   // M3 is default, no need to specify
/// )
///
/// ThemeData(
///   useMaterial3: true,  // Explicitly enabling is fine
/// )
/// ```
class AvoidHardcodedLayoutValuesRule extends SaropaLintRule {
  AvoidHardcodedLayoutValuesRule() : super(code: _code);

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
    'avoid_hardcoded_layout_values',
    '[avoid_hardcoded_layout_values] Hardcoded numeric value in layout widget prevents responsive adaptation across screen sizes and text scales. '
        'Fixed pixel values that look correct on one device may cause overflow, clipping, or wasted space on devices with different screen densities, orientations, or accessibility font size settings. {v6}',
    correctionMessage:
        'Extract layout values to named constants in a spacing/dimension system (e.g., AppSpacing.medium, AppDimensions.buttonHeight) or use MediaQuery-based calculations for responsive sizing. '
        'Named constants centralize layout decisions and enable consistent updates across the entire app.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Layout widgets where we check for hardcoded values
  static const Set<String> _layoutWidgets = <String>{
    'SizedBox',
    'Container',
    'Padding',
    'Margin',
    'ConstrainedBox',
    'LimitedBox',
    'FractionallySizedBox',
    'AspectRatio',
  };

  /// Properties that commonly use numeric layout values
  static const Set<String> _layoutProperties = <String>{
    'width',
    'height',
    'padding',
    'margin',
    'constraints',
    'minWidth',
    'maxWidth',
    'minHeight',
    'maxHeight',
  };

  /// Small values that are commonly acceptable (0, 1, 2)
  static const Set<int> _acceptableValues = <int>{0, 1, 2};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_layoutWidgets.contains(typeName)) return;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (_layoutProperties.contains(argName)) {
            _checkForHardcodedValue(arg.argumentExpression, reporter);
          }
        }
      }
    });

    // Also check EdgeInsets constructors
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'EdgeInsets') return;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          _checkForHardcodedValue(arg.argumentExpression, reporter);
        } else {
          _checkForHardcodedValue(arg.argumentExpression, reporter);
        }
      }
    });
  }

  void _checkForHardcodedValue(
    Expression expr,
    SaropaDiagnosticReporter reporter,
  ) {
    if (expr is IntegerLiteral) {
      final int? value = expr.value;
      if (value != null && !_acceptableValues.contains(value) && value > 4) {
        reporter.atNode(expr);
      }
    } else if (expr is DoubleLiteral) {
      // Both arms of the previous if/else-if reported identically, so the
      // intended non-integer carve-out was dead code. The threshold for doubles
      // is the same as for integers: any hardcoded layout value above 4.0 is
      // flagged regardless of whether it is integer-valued (8.0) or fractional
      // (12.5). Collapsed to a single condition so the behavior is explicit and
      // the dead branch can never mislead a future reader into thinking
      // fractional doubles are treated differently.
      final double value = expr.value;
      if (value > 4.0) {
        reporter.atNode(expr);
      }
    }
  }
}

/// Suggests IgnorePointer when AbsorbPointer may not be needed.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v4
///
/// - **AbsorbPointer**: Absorbs events and prevents them from reaching
///   widgets behind it. Use when you need to block underlying interactions.
/// - **IgnorePointer**: Lets events pass through completely. Use when you
///   just want to disable this widget's interaction.
///
/// Choose based on whether you need to block underlying widgets.
///
/// **Use AbsorbPointer when:**
/// ```dart
/// // Overlay that should block clicks on background
/// AbsorbPointer(
///   absorbing: isOverlayVisible,
///   child: OverlayContent(),
/// )
/// ```
///
/// **Use IgnorePointer when:**
/// ```dart
/// // Disabled widget that shouldn't block background clicks
/// IgnorePointer(
///   ignoring: isDisabled,
///   child: MyWidget(),
/// )
/// ```
class PreferIgnorePointerRule extends SaropaLintRule {
  PreferIgnorePointerRule() : super(code: _code);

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
    'prefer_ignore_pointer',
    '[prefer_ignore_pointer] AbsorbPointer blocks underlying widgets - is IgnorePointer better? - AbsorbPointer: Absorbs events and prevents them from reaching widgets behind it. Use when you need to block underlying interactions. - IgnorePointer: Lets events pass through completely. Use when you just want to disable this widget\'s interaction. {v4}',
    correctionMessage:
        'Use IgnorePointer if you don\'t need to block background interactions. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName == 'AbsorbPointer') {
        // FP fix: AbsorbPointer stacked above a sibling hit target exists to
        // stop taps reaching that sibling; IgnorePointer would let them
        // through, so the suggestion is wrong there.
        if (isAbsorbingSiblingHitTarget(node)) return;
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  /// Widget types that handle pointer input.
  static const Set<String> _hitTargetTypes = <String>{
    'GestureDetector',
    'InkWell',
    'InkResponse',
    'TextButton',
    'ElevatedButton',
    'OutlinedButton',
    'FilledButton',
    'IconButton',
    'Listener',
  };

  /// Callback arguments that mark a widget as handling pointer input.
  static const Set<String> _handlerArgs = <String>{
    'onTap',
    'onTapDown',
    'onTapUp',
    'onDoubleTap',
    'onLongPress',
    'onPressed',
    'onPanUpdate',
    'onPointerDown',
    'onPointerUp',
  };

  /// True when [node] (an `AbsorbPointer` creation, in either its resolved
  /// InstanceCreationExpression or unresolved MethodInvocation shape) is a
  /// child of a `Stack` and has an earlier Stack sibling containing a
  /// gesture/tap handler. Stack paints later children above earlier ones, so
  /// the absorber sits over that handler and blocks it on purpose.
  static bool isAbsorbingSiblingHitTarget(AstNode node) {
    AstNode current = node;
    // Climb through single-child wrappers such as Positioned(child: ...).
    while (true) {
      final AstNode? parent = current.parent;
      if (parent is ListLiteral) {
        final AstNode? named = parent.parent;
        if (named is! NamedArgument || named.name.lexeme != 'children') {
          return false;
        }
        final AstNode? creation = named.parent?.parent;
        if (_creationName(creation) != 'Stack') return false;
        final int index = parent.elements.indexOf(current as CollectionElement);
        for (int i = 0; i < index; i++) {
          if (_containsHitTarget(parent.elements[i])) return true;
        }
        return false;
      }
      // Wrapper hop: current -> NamedArgument(child) -> ArgumentList -> call.
      if (parent is NamedArgument && parent.name.lexeme == 'child') {
        final AstNode? call = parent.parent?.parent;
        if (call == null || _creationName(call) == null) return false;
        current = call;
        continue;
      }
      return false;
    }
  }

  /// Type name of a constructor-style call in either AST shape, else null.
  static String? _creationName(AstNode? n) {
    if (n is InstanceCreationExpression) {
      return n.constructorName.type.name.lexeme;
    }
    if (n is MethodInvocation && n.target == null) return n.methodName.name;
    return null;
  }

  static bool _containsHitTarget(AstNode subtree) {
    final _HitTargetFinder finder = _HitTargetFinder();
    subtree.accept(finder);
    return finder.found;
  }
}

/// Detects any hit-target widget or pointer-callback argument in a subtree.
class _HitTargetFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitNamedArgument(NamedArgument node) {
    if (PreferIgnorePointerRule._handlerArgs.contains(node.name.lexeme)) {
      found = true;
      return;
    }
    super.visitNamedArgument(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (PreferIgnorePointerRule._hitTargetTypes.contains(
      node.constructorName.type.name.lexeme,
    )) {
      found = true;
      return;
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null &&
        PreferIgnorePointerRule._hitTargetTypes.contains(
          node.methodName.name,
        )) {
      found = true;
      return;
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when GestureDetector is used without specifying HitTestBehavior.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// Without explicit behavior, gesture detection may not work as expected,
/// especially with overlapping widgets or transparent areas.
///
/// **BAD:**
/// ```dart
/// GestureDetector(
///   onTap: () => print('tapped'),
///   child: Container(color: Colors.transparent),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// GestureDetector(
///   behavior: HitTestBehavior.opaque,
///   onTap: () => print('tapped'),
///   child: Container(color: Colors.transparent),
/// )
/// ```
class PreferPageStorageKeyRule extends SaropaLintRule {
  PreferPageStorageKeyRule() : super(code: _code);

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
    'prefer_page_storage_key',
    '[prefer_page_storage_key] Use PageStorageKey to preserve scroll position. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v5}',
    correctionMessage:
        'Add key: PageStorageKey("unique_key") to the scrollable. Test on multiple screen sizes to verify the layout adapts correctly.',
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
      if (!_scrollableWidgets.contains(typeName)) return;

      bool hasPageStorageKey = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'key') {
          if (_isPageStorageKey(arg.argumentExpression)) {
            hasPageStorageKey = true;
          }
        }
      }

      // Only warn if no PageStorageKey
      if (!hasPageStorageKey) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  /// True when [keyExpr] is a `PageStorageKey` (or subtype).
  ///
  /// The previous heuristic tested `toSource().contains('PageStorageKey')`,
  /// which both (a) accepted any identifier whose NAME contained the substring,
  /// such as `myPageStorageKeyFactory()` or a const named `notAPageStorageKey`,
  /// treating them as a real PageStorageKey and suppressing the warning (a false
  /// negative), and (b) could be fooled the other way. The reliable signal is
  /// the expression's type: either a direct `PageStorageKey(...)` construction
  /// (name match on the constructor, which holds even when the Flutter type does
  /// not resolve in this context) or a static type that is or extends
  /// `PageStorageKey`.
  static bool _isPageStorageKey(Expression keyExpr) {
    if (keyExpr is InstanceCreationExpression) {
      if (keyExpr.constructorName.type.name.lexeme == 'PageStorageKey') {
        return true;
      }
    }
    return _isTypeOrSubtypeNamed(keyExpr.staticType, 'PageStorageKey');
  }

  /// Walks the supertype chain of [type] looking for an interface whose element
  /// is named [targetName].
  static bool _isTypeOrSubtypeNamed(DartType? type, String targetName) {
    if (type is! InterfaceType) return false;
    for (InterfaceType? t = type; t != null; t = t.element.supertype) {
      if (t.element.name == targetName) return true;
    }
    return false;
  }
}

/// Suggests RefreshIndicator for lists that appear to show remote data.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// Pull-to-refresh is expected for lists showing fetchable content.
/// This rule only triggers when the list name suggests remote data.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return ListView.builder(
///     itemBuilder: (context, index) => ListTile(title: Text(posts[index])),
///     itemCount: posts.length,  // "posts" suggests remote data
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// RefreshIndicator(
///   onRefresh: () => fetchPosts(),
///   child: ListView.builder(
///     itemBuilder: (context, index) => ListTile(title: Text(posts[index])),
///     itemCount: posts.length,
///   ),
/// )
/// ```
class PreferIntrinsicDimensionsRule extends SaropaLintRule {
  PreferIntrinsicDimensionsRule() : super(code: _code);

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
    'prefer_intrinsic_dimensions',
    '[prefer_intrinsic_dimensions] Use IntrinsicWidth/Height for content-based sizing. IntrinsicWidth/Height can help with sizing widgets to their content. IntrinsicWidth/Height could improve layout. {v5}',
    correctionMessage:
        'Wrap with IntrinsicWidth or IntrinsicHeight. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Column') return;

      // Check for CrossAxisAlignment.stretch without IntrinsicWidth parent
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'crossAxisAlignment') {
          final String value = arg.argumentExpression.toSource();
          if (value.contains('stretch')) {
            // FP fix: a stretch Column only needs IntrinsicWidth when its
            // width is unbounded, i.e. it is a direct (non-Expanded) child
            // of a Row. Anywhere else the parent already bounds the width,
            // and IntrinsicWidth would shrink the Column to its widest
            // child (changing layout) plus add a second layout pass.
            if (!_isDirectRowChild(node)) return;

            // Check if already wrapped in IntrinsicWidth
            AstNode? current = node.parent;
            while (current != null) {
              if (current is InstanceCreationExpression) {
                final String parentType =
                    current.constructorName.type.name.lexeme;
                if (parentType == 'IntrinsicWidth') {
                  return; // Already properly wrapped
                }
              }
              current = current.parent;
            }
            reporter.atNode(node.constructorName, code);
          }
        }
      }
    });
  }

  /// True when [column] is a literal element of a Row's `children` list
  /// (wrapping widgets such as Expanded/Flexible break the direct link, which
  /// is correct: they hand the Column a bounded width).
  static bool _isDirectRowChild(InstanceCreationExpression column) {
    final AstNode? list = column.parent;
    if (list is! ListLiteral) return false;
    final AstNode? arg = list.parent;
    if (arg is! NamedArgument || arg.name.lexeme != 'children') return false;
    final AstNode? args = arg.parent;
    final AstNode? owner = args?.parent;
    if (owner == null) return false;
    final String? name = owner is InstanceCreationExpression
        ? owner.constructorName.type.name.lexeme
        : owner is MethodInvocation
        ? owner.methodName.name
        : null;
    return name == 'Row';
  }
}

/// Warns when Column/Row inside SingleChildScrollView may have unbounded
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v8
///
/// constraints.
///
/// Expanded/Flexible children in an unbounded scroll axis throw
/// RenderFlex overflow errors at runtime.
///
/// **BAD:**
/// ```dart
/// SingleChildScrollView(
///   child: Column(
///     children: [
///       Expanded(child: Text('Crash')),
///     ],
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// SingleChildScrollView(
///   child: Column(
///     children: [
///       ConstrainedBox(
///         constraints: BoxConstraints(maxHeight: 200),
///         child: Text('Safe'),
///       ),
///     ],
///   ),
/// )
/// ```
class AvoidUnboundedConstraintsRule extends SaropaLintRule {
  AvoidUnboundedConstraintsRule() : super(code: _code);

  /// Crash path — Expanded/Flexible in unbounded scroll axis throws
  /// RenderFlex overflow. Even 10+ violations need immediate attention.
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
    'avoid_unbounded_constraints',
    '[avoid_unbounded_constraints] Column/Row in SingleChildScrollView may have unbounded constraints. Expanded/Flexible children in an unbounded scroll axis throw RenderFlex overflow errors at runtime. Crash path — Expanded/Flexible in unbounded scroll axis throws RenderFlex overflow. Even 10+ violations need immediate attention. {v8}',
    correctionMessage:
        'Wrap with ConstrainedBox or avoid Expanded/Flexible children. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Column' && typeName != 'Row') return;

      final _ScrollAncestorInfo? scrollInfo = _findScrollAncestor(node);
      if (scrollInfo == null || scrollInfo.hasConstrainedBox) return;

      // Only flag when axes match: Column in vertical scroll,
      // Row in horizontal scroll. Cross-axis is always bounded.
      final bool isVerticalScroll = !scrollInfo.isHorizontalScroll;
      if ((typeName == 'Column') != isVerticalScroll) return;

      if (_hasDirectExpandedOrFlexible(node)) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  /// Walks ancestors to find SingleChildScrollView and any constraint
  /// widgets between the node and the scroll view.
  static _ScrollAncestorInfo? _findScrollAncestor(AstNode node) {
    AstNode? current = node.parent;
    bool hasConstrainedBox = false;

    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String parentType = current.constructorName.type.name.lexeme;
        if (parentType == 'SingleChildScrollView') {
          return _ScrollAncestorInfo(
            isHorizontalScroll: _hasHorizontalScrollDirection(current),
            hasConstrainedBox: hasConstrainedBox,
          );
        }
        if (parentType == 'ConstrainedBox' ||
            parentType == 'SizedBox' ||
            parentType == 'Container') {
          hasConstrainedBox = true;
        }
      }
      current = current.parent;
    }
    return null;
  }

  static final RegExp _horizontalPattern = RegExp(r'\bhorizontal\b');

  /// Whether SingleChildScrollView has scrollDirection: Axis.horizontal.
  static bool _hasHorizontalScrollDirection(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'scrollDirection') {
        return _horizontalPattern.hasMatch(arg.argumentExpression.toSource());
      }
    }
    return false;
  }

  /// Checks only direct children for Expanded/Flexible, not nested
  /// descendants which have their own constraint context.
  static bool _hasDirectExpandedOrFlexible(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'children') {
        final Expression childrenExpr = arg.argumentExpression;
        if (childrenExpr is ListLiteral) {
          return _elementsContainExpandedFlexible(childrenExpr.elements);
        }
        final String childrenSource = childrenExpr.toSource();
        return _expandedFlexibleInSourcePattern.hasMatch(childrenSource);
      }
    }
    return false;
  }

  static final RegExp _expandedFlexibleInSourcePattern = RegExp(
    r'\b(?:Expanded|Flexible)\b',
  );

  /// Checks top-level list elements (including if-branches) for
  /// Expanded/Flexible, without descending into nested widget trees.
  static bool _elementsContainExpandedFlexible(
    NodeList<CollectionElement> elements,
  ) {
    for (final CollectionElement element in elements) {
      if (_isExpandedOrFlexible(element)) return true;
      if (element is IfElement) {
        if (_isExpandedOrFlexible(element.thenElement)) return true;
        final CollectionElement? elseElement = element.elseElement;
        if (elseElement != null && _isExpandedOrFlexible(elseElement)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Whether an element is an Expanded or Flexible constructor call.
  static bool _isExpandedOrFlexible(CollectionElement element) {
    if (element is! InstanceCreationExpression) return false;
    final String name = element.constructorName.type.name.lexeme;
    return name == 'Expanded' || name == 'Flexible';
  }
}

/// Info about a SingleChildScrollView ancestor.
class _ScrollAncestorInfo {
  const _ScrollAncestorInfo({
    required this.isHorizontalScroll,
    required this.hasConstrainedBox,
  });

  final bool isHorizontalScroll;
  final bool hasConstrainedBox;
}

// ============================================================================
// BATCH 3 - MORE WIDGET RULES FROM ROADMAP
// ============================================================================

/// Warns when percentage-based sizing uses hardcoded calculations.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// FractionallySizedBox is cleaner for percentage-based layouts.
///
/// **BAD:**
/// ```dart
/// Container(
///   width: MediaQuery.of(context).size.width * 0.5,
///   child: MyWidget(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// FractionallySizedBox(
///   widthFactor: 0.5,
///   child: MyWidget(),
/// )
/// ```
class PreferFractionalSizingRule extends SaropaLintRule {
  PreferFractionalSizingRule() : super(code: _code);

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
    'prefer_fractional_sizing',
    '[prefer_fractional_sizing] Use FractionallySizedBox for percentage-based sizing. FractionallySizedBox is cleaner for percentage-based layouts. Percentage-based sizing uses hardcoded calculations. {v5}',
    correctionMessage:
        'Replace MediaQuery.size multiplication with FractionallySizedBox. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      // Check for multiplication with a fraction
      if (node.operator.lexeme != '*') return;

      // Match the actual MediaQuery size-dimension read via the AST property
      // chain, not substring text. The old `toSource().contains('MediaQuery')`
      // + `.contains('.size.')` heuristic produced false positives on unrelated
      // user code whose receiver name merely contained "MediaQuery" and whose
      // chain literally contained ".size." (e.g. `fakeMediaQuery.size.width`),
      // because substrings cannot distinguish a real `MediaQuery.of(context)`
      // call from a same-named local variable. Requiring the operand to be a
      // genuine `MediaQuery.of(context).size.{width,height}` /
      // `MediaQuery.sizeOf(context).{width,height}` read removes that class.
      if (!_isMediaQuerySizeDimension(node.leftOperand) &&
          !_isMediaQuerySizeDimension(node.rightOperand)) {
        return;
      }

      // Check if multiplying by a fraction (0 < value < 1)
      if (!_isFractionalLiteral(node.rightOperand) &&
          !_isFractionalLiteral(node.leftOperand)) {
        return;
      }

      // Skip collection contexts (list literal, .add(), etc.) where
      // FractionallySizedBox won't work due to potentially unbounded
      // parent constraints (e.g. inside a horizontal ScrollView).
      if (_isInsideCollectionContext(node)) return;

      reporter.atNode(node);
    });
  }

  /// Returns true if [expr] is a double literal between 0 and 1 exclusive.
  static bool _isFractionalLiteral(Expression expr) {
    if (expr is! DoubleLiteral) return false;
    return expr.value > 0 && expr.value < 1;
  }

  /// True when [expr] reads `width` or `height` off a genuine MediaQuery size,
  /// i.e. `MediaQuery.of(context).size.width|height` or
  /// `MediaQuery.sizeOf(context).width|height`. Matched structurally so a
  /// same-named user variable cannot trip the rule.
  static bool _isMediaQuerySizeDimension(Expression expr) {
    final Expression e = _unwrapParentheses(expr);
    if (e is! PropertyAccess) return false;
    final String prop = e.propertyName.name;
    if (prop != 'width' && prop != 'height') return false;
    final Expression? target = e.target;
    if (target == null) return false;
    // `MediaQuery.of(context).size.width|height`
    if (_isMediaQuerySizeAccess(target)) return true;
    // `MediaQuery.sizeOf(context).width|height`
    return _isMediaQuerySizeOfResult(target);
  }

  /// `MediaQuery.of(context).size` — a `.size` PropertyAccess whose target is a
  /// `MediaQuery.of(...)` / `MediaQuery.sizeOf(...)` invocation.
  static bool _isMediaQuerySizeAccess(Expression target) {
    if (target is! PropertyAccess) return false;
    if (target.propertyName.name != 'size') return false;
    final Expression? rec = target.target;
    return rec != null && _isMediaQueryOf(rec);
  }

  /// `MediaQuery.of(context)` or `MediaQuery.sizeOf(context)`.
  static bool _isMediaQueryOf(Expression target) {
    if (target is! MethodInvocation) return false;
    final String methodName = target.methodName.name;
    if (methodName != 'of' && methodName != 'sizeOf') return false;
    final Expression? rec = target.target;
    return rec is SimpleIdentifier && rec.name == 'MediaQuery';
  }

  /// `MediaQuery.sizeOf(context)` returning a `Size` directly; its `.width` /
  /// `.height` mirror `.of(context).size.width|height`.
  static bool _isMediaQuerySizeOfResult(Expression target) {
    if (target is! MethodInvocation) return false;
    if (target.methodName.name != 'sizeOf') return false;
    final Expression? rec = target.target;
    return rec is SimpleIdentifier && rec.name == 'MediaQuery';
  }

  static Expression _unwrapParentheses(Expression expr) {
    Expression e = expr;
    while (e is ParenthesizedExpression) {
      e = e.expression;
    }
    return e;
  }

  /// Returns true if [node] is inside a collection-building context
  /// where FractionallySizedBox cannot reliably replace MediaQuery-based
  /// sizing due to potentially unbounded parent constraints.
  static bool _isInsideCollectionContext(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ListLiteral) return true;
      if (current is MethodInvocation) {
        final String name = current.methodName.name;
        if (name == 'add' || name == 'insert') return true;
      }
      if (current is FunctionBody) break;
      current = current.parent;
    }
    return false;
  }
}

/// Suggests LayoutBuilder for constraint-aware layout instead of MediaQuery sizing.
///
/// Since: v4.13.0 | Updated: v17.15.1 | Rule version: v3
///
/// Use `LayoutBuilder` when the goal is to size from the parent’s box
/// constraints. `MediaQuery.of`/`sizeOf` **size** (via `.size.width` /
/// `.size.height` or `sizeOf(context).width`/`.height`) is the screen or window
/// extent; it is not interchangeable with `LayoutBuilder` constraints when you
/// intentionally size relative to the screen (for example a dialog width as a
/// fraction of screen width, or a `PageView` page that should leave a peek of
/// the next page). The rule does not flag those dimension reads when used in a
/// multiply or divide (screen fraction — the factor may be a literal or a named
/// value), nor when compared to a numeric literal (responsive breakpoints), and
/// it does not flag `MediaQueryData.viewInsets` or other non-size fields. It
/// also skips non-build scopes such as lifecycle/setup methods and callbacks
/// that are not builder functions taking a `BuildContext`. Finally, it does not
/// flag a `MediaQuery` read that is the fallback branch of a constraint
/// finiteness guard (`constraints.maxWidth.isFinite ? constraints.maxWidth :
/// MediaQuery.sizeOf(context).width`): such code already uses `LayoutBuilder`
/// and only consults `MediaQuery` when the parent passes unbounded constraints,
/// where the LayoutBuilder constraint is `Infinity` and unusable.
///
/// A dimension passed to a call as a positional argument, or as a named
/// argument (other than `width:`/`height:`) of a method returning an `int`,
/// `bool` or enum, feeds a layout decision and is not flagged.
///
/// **Bad:**
/// ```dart
/// width: MediaQuery.of(context).size.width,
/// height: MediaQuery.sizeOf(context).height,
/// ```
///
/// **Good:**
/// ```dart
/// LayoutBuilder(
///   builder: (context, constraints) => SizedBox(
///     width: constraints.maxWidth,
///     height: constraints.maxHeight,
///   ),
/// )
/// ```
class PreferLayoutBuilderForConstraintsRule extends SaropaLintRule {
  PreferLayoutBuilderForConstraintsRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'prefer_layout_builder_for_constraints',
    '[prefer_layout_builder_for_constraints] Use LayoutBuilder for constraint-aware layout instead of MediaQuery for widget sizing. MediaQuery-based sizing rebuilds on any MediaQuery change. {v3}',
    correctionMessage:
        'Consider LayoutBuilder with constraints.maxWidth/maxHeight for constraint-dependent sizing.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPropertyAccess((PropertyAccess node) {
      final Expression? target = node.target;
      if (target == null) return;
      final String name = node.propertyName.name;
      if (name == 'size' && _isMediaQueryOf(target)) {
        final AstNode? parent = node.parent;
        if (parent is PropertyAccess &&
            (parent.propertyName.name == 'width' ||
                parent.propertyName.name == 'height')) {
          return;
        }
        if (_isInNonBuildScope(node)) return;
        reporter.atNode(node, _code);
        return;
      }
      if ((name == 'width' || name == 'height') &&
          (_isMediaQuerySizeAccess(target) ||
              _isMediaQuerySizeOfResult(target))) {
        if (_isMediaQuerySizeDimensionScaledOrBreakpoint(node)) return;
        // The widget already uses LayoutBuilder and only falls back to
        // MediaQuery when the parent passes unbounded constraints (where
        // LayoutBuilder's constraints are Infinity and unusable). Flagging that
        // mandatory fallback is a false positive — there is no LayoutBuilder
        // formulation to switch to. See
        // plans/history/2026.06/2026.06.14/prefer_layout_builder_for_constraints_false_positive_mediaquery_fallback_and_viewport_fraction.md.
        if (_isConstraintFinitenessFallback(node)) return;
        // A width/height passed as a POSITIONAL argument to a call is not
        // widget sizing — it is fed to a helper that decides a layout strategy,
        // e.g. `ResponsiveLayout.isWide(MediaQuery.sizeOf(context).width)`,
        // which returns a device-class bool. LayoutBuilder gives the LOCAL box
        // width, the wrong signal for a window-class breakpoint. Real sizing is
        // written as a `width:`/`height:` NAMED argument (a NamedArgument
        // value, whose parent is not the ArgumentList), so that case still
        // flags.
        if (_isPositionalCallArgument(node)) return;
        // The named-argument form of the same case: the screen width feeds a
        // calculation (a slot or item count), not the size of a child.
        if (_isDecisionHelperNamedArgument(node)) return;
        if (_isInNonBuildScope(node)) return;
        reporter.atNode(node, _code);
      }
    });
  }

  /// True when [node] is a named argument, other than `width:`/`height:`, of a
  /// method whose resolved result is an `int`, `bool` or enum.
  ///
  /// Why: such a result is a layout decision (how many blocks, which mode),
  /// often one that must match another screen-width calculation, and cannot be
  /// a widget extent. Unresolved or other return types still report, because
  /// they may build or size a widget.
  static bool _isDecisionHelperNamedArgument(PropertyAccess node) {
    AstNode cur = node;
    while (cur.parent is ParenthesizedExpression) {
      cur = cur.parent!;
    }
    final AstNode? argument = cur.parent;
    if (argument is! NamedArgument) return false;
    final String name = argument.name.lexeme;
    if (name == 'width' || name == 'height') return false;
    final AstNode? call = argument.parent?.parent;
    if (call is! MethodInvocation) return false;
    final DartType? result = call.staticType;
    if (result == null) return false;
    return result.isDartCoreInt ||
        result.isDartCoreBool ||
        (result is InterfaceType && result.element is EnumElement);
  }

  static const Set<String> _nonBuildLifecycleMethods = <String>{
    'initState',
    'didChangeDependencies',
    'didUpdateWidget',
    'dispose',
    'reassemble',
    'deactivate',
    'activate',
  };

  static bool _isMediaQueryOf(Expression target) {
    if (target is MethodInvocation) {
      final String methodName = target.methodName.name;
      if (methodName != 'of' && methodName != 'sizeOf') return false;
      final Expression? rec = target.target;
      if (rec is SimpleIdentifier && rec.name == 'MediaQuery') return true;
    }
    return false;
  }

  static bool _isMediaQuerySizeAccess(Expression target) {
    if (target is! PropertyAccess) return false;
    if (target.propertyName.name != 'size') return false;
    final Expression? rec = target.target;
    return rec != null && _isMediaQueryOf(rec);
  }

  /// `MediaQuery.sizeOf(context)` returning `Size`; `.width`/`.height` mirror
  /// `.of(context).size.width` for lint purposes.
  static bool _isMediaQuerySizeOfResult(Expression target) {
    if (target is! MethodInvocation) return false;
    if (target.methodName.name != 'sizeOf') return false;
    final Expression? rec = target.target;
    return rec is SimpleIdentifier && rec.name == 'MediaQuery';
  }

  /// True when [node] is a direct operand of a scale (`*`/`/`) or a breakpoint
  /// comparison (`>`/`<`/`>=`/`<=`).
  ///
  /// Scaling the screen/window extent by a factor is viewport-proportional
  /// sizing — the screen-relative use the rule's own dartdoc says is not
  /// interchangeable with `LayoutBuilder` constraints (inside an
  /// unbounded-main-axis parent such as a scroll view, `LayoutBuilder` yields
  /// infinite constraints, the wrong signal). The factor may be a numeric
  /// literal (`* 0.85`) OR a named value (`* fraction`); both express "a
  /// fraction of the screen," so the scale case does not require a literal.
  /// `prefer_fractional_sizing` owns the literal-fraction variant and steers it
  /// to `FractionallySizedBox`; exempting it here also avoids double-flagging.
  ///
  /// A comparison (breakpoint) still requires a numeric literal on the other
  /// side: comparing screen extent to a variable is ambiguous and could be
  /// genuine constraint logic rather than a device-class breakpoint.
  static bool _isMediaQuerySizeDimensionScaledOrBreakpoint(
    PropertyAccess node,
  ) {
    AstNode cur = node;
    while (cur.parent is ParenthesizedExpression) {
      cur = cur.parent!;
    }
    final AstNode? p = cur.parent;
    if (p is! BinaryExpression) return false;
    if (!identical(cur, p.leftOperand) && !identical(cur, p.rightOperand)) {
      return false;
    }
    final TokenType op = p.operator.type;
    if (op == TokenType.STAR || op == TokenType.SLASH) return true;
    final bool isCompare =
        op == TokenType.GT ||
        op == TokenType.LT ||
        op == TokenType.GT_EQ ||
        op == TokenType.LT_EQ;
    if (!isCompare) return false;
    final Expression sibling = identical(cur, p.leftOperand)
        ? p.rightOperand
        : p.leftOperand;
    final Expression unwrapped = _unwrapOuterParentheses(sibling);
    return unwrapped is IntegerLiteral || unwrapped is DoubleLiteral;
  }

  /// Constraint dimensions whose `.isFinite`/`.isInfinite` test marks a
  /// conditional as a guard against unbounded parent constraints.
  static const Set<String> _constraintExtentNames = <String>{
    'maxWidth',
    'maxHeight',
    'minWidth',
    'minHeight',
  };

  /// True when [node] sits on a value branch (`then`/`else`) of a conditional
  /// whose condition tests constraint finiteness (e.g.
  /// `constraints.maxWidth.isFinite ? constraints.maxWidth : MediaQuery…`).
  ///
  /// Such code already uses `LayoutBuilder` and reads `MediaQuery` only for the
  /// unbounded case, where the LayoutBuilder constraint is `Infinity` and
  /// unusable. The MediaQuery read is the mandatory fallback, not a missed
  /// LayoutBuilder opportunity, so it must not flag.
  static bool _isConstraintFinitenessFallback(PropertyAccess node) {
    AstNode cur = node;
    for (AstNode? p = cur.parent; p != null; cur = p, p = p.parent) {
      // Only the value branches qualify; a MediaQuery read inside the condition
      // itself is not a fallback.
      if (p is ConditionalExpression) {
        final bool onBranch =
            identical(cur, p.thenExpression) ||
            identical(cur, p.elseExpression);
        if (onBranch && _conditionTestsConstraintFiniteness(p.condition)) {
          return true;
        }
      }
      // Stop at statement / function boundaries so an unrelated outer ternary
      // higher in the tree cannot match.
      if (p is Statement || p is FunctionBody) break;
    }
    return false;
  }

  /// True when [condition] contains an `.isFinite`/`.isInfinite` read on a
  /// constraint extent (`maxWidth`, `maxHeight`, `minWidth`, `minHeight`).
  static bool _conditionTestsConstraintFiniteness(Expression condition) {
    final _ConstraintFinitenessVisitor visitor = _ConstraintFinitenessVisitor();
    condition.accept(visitor);
    return visitor.found;
  }

  /// True when [expr]'s final identifier names a constraint extent, i.e. the
  /// expression reads `…maxWidth` / `…maxHeight` / `…minWidth` / `…minHeight`.
  /// Used by [_ConstraintFinitenessVisitor] (same library) to confirm a
  /// finiteness test targets a `BoxConstraints` dimension rather than some
  /// unrelated `isFinite` read.
  static bool referencesConstraintExtent(Expression expr) {
    final String? last = switch (expr) {
      PrefixedIdentifier(:final SimpleIdentifier identifier) => identifier.name,
      PropertyAccess(:final SimpleIdentifier propertyName) => propertyName.name,
      SimpleIdentifier(:final String name) => name,
      _ => null,
    };
    return last != null && _constraintExtentNames.contains(last);
  }

  /// True when [node] is a positional argument to a call (its parent, after
  /// unwrapping parentheses, is the call's `ArgumentList`). A `width:`/`height:`
  /// named-argument value does NOT match — its parent is the `NamedArgument`
  /// — so genuine widget sizing still flags.
  static bool _isPositionalCallArgument(PropertyAccess node) {
    AstNode cur = node;
    while (cur.parent is ParenthesizedExpression) {
      cur = cur.parent!;
    }
    final AstNode? parent = cur.parent;
    if (parent is! ArgumentList) return false;
    final AstNode? call = parent.parent;
    return call is MethodInvocation ||
        call is InstanceCreationExpression ||
        call is FunctionExpressionInvocation;
  }

  static Expression _unwrapOuterParentheses(Expression expr) {
    var current = expr;
    while (current is ParenthesizedExpression) {
      current = current.expression;
    }
    return current;
  }

  static bool _isInNonBuildScope(AstNode node) {
    for (AstNode? cur = node; cur != null; cur = cur.parent) {
      if (cur is MethodDeclaration) {
        // Static methods are utilities, not widget builders: they cannot
        // override `build()` (instance-only on Widget) and cannot host a
        // `WidgetBuilder` callback body (those are anonymous closures, not
        // methods). Treat as non-build regardless of `BuildContext`
        // parameter presence — static helpers like
        // `MenuUtils.popupMenuConstraints(BuildContext)` compute absolute
        // viewport-fraction dimensions for non-widget return types, and
        // `LayoutBuilder` is structurally inapplicable. See
        // plans/history/2026.05/2026.05.31/prefer_layout_builder_for_constraints_false_positive_static_utility_with_buildcontext.md.
        if (cur.isStatic) return true;
        final String methodName = cur.name.lexeme;
        if (methodName == 'build') return false;
        if (_nonBuildLifecycleMethods.contains(methodName)) return true;
        return !_declaresBuildContextParameter(cur.parameters);
      }
      if (cur is FunctionExpression) {
        final FormalParameterList? parameters = cur.parameters;
        if (!_declaresBuildContextParameter(parameters)) return true;
      }
    }
    return false;
  }

  static bool _declaresBuildContextParameter(FormalParameterList? parameters) {
    if (parameters == null) return false;
    for (final FormalParameter parameter in parameters.parameters) {
      // Only plain typed parameters can be declared as `BuildContext`.
      if (parameter is! RegularFormalParameter ||
          parameter.functionTypedSuffix != null) {
        continue;
      }
      final TypeAnnotation? type = parameter.type;
      if (type is NamedType && type.name.lexeme == 'BuildContext') {
        return true;
      }
    }
    return false;
  }
}

/// Scans a conditional's condition for an `.isFinite`/`.isInfinite` test on a
/// constraint extent (`maxWidth`/`maxHeight`/`minWidth`/`minHeight`). A match
/// marks the conditional as a guard against unbounded parent constraints, where
/// reading `MediaQuery` on the fallback branch is correct and must not flag in
/// `prefer_layout_builder_for_constraints`.
class _ConstraintFinitenessVisitor extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitPropertyAccess(PropertyAccess node) {
    _check(node.propertyName.name, node.target);
    super.visitPropertyAccess(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    // `constraints.maxWidth.isFinite` reaches here as `<x>.isFinite` only when
    // the receiver is a simple prefix; the receiver itself (`constraints`) is
    // the prefix, so the extent name lives on the parent PropertyAccess. The
    // common `(maxWidth).isFinite` shorthand binds as a PrefixedIdentifier.
    _check(node.identifier.name, node.prefix);
    super.visitPrefixedIdentifier(node);
  }

  void _check(String propertyName, Expression? receiver) {
    if (found) return;
    if (propertyName != 'isFinite' && propertyName != 'isInfinite') return;
    // Library-private static is reachable here — privacy in Dart is per
    // library, not per class, and the visitor lives in the same file.
    if (receiver != null &&
        PreferLayoutBuilderForConstraintsRule.referencesConstraintExtent(
          receiver,
        )) {
      found = true;
    }
  }
}

/// Warns when UnconstrainedBox is used improperly causing overflow.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// UnconstrainedBox removes constraints which can cause overflow.
///
/// **BAD:**
/// ```dart
/// SizedBox(
///   width: 100,
///   child: UnconstrainedBox(
///     child: Image.asset('wide_image.png'), // May overflow!
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// SizedBox(
///   width: 100,
///   child: FittedBox(
///     fit: BoxFit.contain,
///     child: Image.asset('wide_image.png'),
///   ),
/// )
/// ```
class AvoidUnconstrainedBoxMisuseRule extends SaropaLintRule {
  AvoidUnconstrainedBoxMisuseRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unconstrained_box_misuse',
    '[avoid_unconstrained_box_misuse] UnconstrainedBox in constrained parent may cause overflow. UnconstrainedBox removes constraints which can cause overflow. UnconstrainedBox is used improperly causing overflow. {v5}',
    correctionMessage:
        'Use FittedBox or OverflowBox instead. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'UnconstrainedBox') return;

      // Check if inside a constraining widget
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String parentType = current.constructorName.type.name.lexeme;
          if (parentType == 'SizedBox' ||
              parentType == 'Container' ||
              parentType == 'ConstrainedBox' ||
              parentType == 'LimitedBox') {
            reporter.atNode(node.constructorName, code);
            return;
          }
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when AppBar is used inside CustomScrollView instead of SliverAppBar.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// SliverAppBar integrates with CustomScrollView for scroll-based effects
/// like collapsing, floating, and pinning.
///
/// **BAD:**
/// ```dart
/// CustomScrollView(
///   slivers: [
///     SliverToBoxAdapter(child: AppBar(title: Text('Title'))),
///     SliverList(...),
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// CustomScrollView(
///   slivers: [
///     SliverAppBar(title: Text('Title'), floating: true),
///     SliverList(...),
///   ],
/// )
/// ```
class PreferSliverAppBarRule extends SaropaLintRule {
  PreferSliverAppBarRule() : super(code: _code);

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
    'prefer_sliver_app_bar',
    '[prefer_sliver_app_bar] Use SliverAppBar inside CustomScrollView, not AppBar. SliverAppBar integrates with CustomScrollView for scroll-based effects like collapsing, floating, and pinning. {v5}',
    correctionMessage:
        'Replace AppBar with SliverAppBar for scroll effects. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'AppBar') return;

      // Check if inside CustomScrollView
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String parentType = current.constructorName.type.name.lexeme;
          if (parentType == 'CustomScrollView' ||
              parentType == 'NestedScrollView') {
            reporter.atNode(node.constructorName, code);
            return;
          }
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when Opacity is used for animations instead of AnimatedOpacity.
///
/// Since: v1.4.2 | Updated: v17.15.1 | Rule version: v7
///
/// AnimatedOpacity is more performant for opacity animations.
///
/// A ternary `opacity:` is not reported when `AnimatedOpacity` would be wrong:
/// - inside the `builder:` of `AnimatedBuilder` or `TweenAnimationBuilder`,
///   where an animation already drives every frame;
/// - when a branch computes the value from data passed to an enclosing
///   `builder:` (every argument after the context);
/// - for a space reservation: `x == null ? 0 : 1` over a child that renders a
///   placeholder with `x ?? fallback`.
///
/// **BAD:**
/// ```dart
/// Opacity(
///   opacity: _isVisible ? 1.0 : 0.0,
///   child: MyWidget(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// AnimatedOpacity(
///   opacity: _isVisible ? 1.0 : 0.0,
///   duration: Duration(milliseconds: 300),
///   child: MyWidget(),
/// )
/// ```
class AvoidOpacityMisuseRule extends SaropaLintRule {
  AvoidOpacityMisuseRule() : super(code: _code);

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
    'avoid_opacity_misuse',
    '[avoid_opacity_misuse] Use AnimatedOpacity for opacity animations. Opacity is used for animations instead of AnimatedOpacity. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v7}',
    correctionMessage:
        'Replace Opacity with AnimatedOpacity for smoother animations. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Opacity') return;

      // Animation intent is detected from the expression node type, not from
      // string substrings. The old heuristic flagged any source containing `?`
      // or `_` (and any non-literal), which produced false positives on static
      // const identifiers such as `opacity: _kDisabledOpacity` — a private
      // const that is never animated — purely because the name contains an
      // underscore. The canonical "should be AnimatedOpacity" smell, and the
      // rule's own documented BAD example, is a state-toggled ternary
      // (`_isVisible ? 1.0 : 0.0`), which is a ConditionalExpression. Match that
      // node type directly so a plain const/variable reference no longer trips.
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'opacity') {
          final Expression value = arg.argumentExpression;
          // Only a ternary that a state change can toggle is worth animating.
          if (value is ConditionalExpression &&
              !_isFrameDriven(node, value) &&
              !_isSpaceReservation(node, value)) {
            reporter.atNode(node.constructorName, code);
          }
        }
      }
    });
  }

  /// Widgets whose `builder:` re-runs on every animation frame.
  static const Set<String> _animationBuilders = <String>{
    'AnimatedBuilder',
    'TweenAnimationBuilder',
  };

  /// True when the opacity already changes frame by frame.
  ///
  /// Why: wrapping such a value in `AnimatedOpacity` restarts an implicit
  /// animation on each frame and lags behind the real driver. A builder fed
  /// only a toggle (`visible ? 1 : 0`) is not exempt: its branches compute
  /// nothing from the builder data.
  static bool _isFrameDriven(AstNode node, ConditionalExpression value) {
    final Set<Element> builderData = <Element>{};
    for (
      AstNode? current = node.parent;
      current != null;
      current = current.parent
    ) {
      if (current is! FunctionExpression) continue;
      final AstNode? argument = current.parent;
      if (argument is! NamedArgument || argument.name.lexeme != 'builder') {
        continue;
      }
      final AstNode? owner = argument.parent?.parent;
      if (owner is InstanceCreationExpression &&
          _animationBuilders.contains(owner.constructorName.type.name.lexeme)) {
        return true;
      }
      // The first builder parameter is the BuildContext, which feeds lookups
      // such as Theme.of rather than per-rebuild data.
      for (final FormalParameter parameter
          in current.parameters?.parameters.skip(1) ??
              const <FormalParameter>[]) {
        final Element? element = parameter.declaredFragment?.element;
        if (element != null) builderData.add(element);
      }
    }
    if (builderData.isEmpty) return false;
    final _ElementReferenceVisitor visitor = _ElementReferenceVisitor(
      builderData,
    );
    value.thenExpression.accept(visitor);
    value.elseExpression.accept(visitor);
    return visitor.found;
  }

  /// True for `x == null ? 0 : 1` (or the `!=` mirror) over a `child:` that
  /// renders a stand-in with `x ?? fallback`.
  ///
  /// Why: the hidden child exists only to hold the space the real value will
  /// take. Fading it would show the stand-in text during the transition.
  static bool _isSpaceReservation(
    InstanceCreationExpression node,
    ConditionalExpression value,
  ) {
    final Expression condition = value.condition;
    if (condition is! BinaryExpression) return false;
    final TokenType op = condition.operator.type;
    if (op != TokenType.EQ_EQ && op != TokenType.BANG_EQ) return false;
    final Expression tested = condition.leftOperand;
    if (condition.rightOperand is! NullLiteral || tested is! SimpleIdentifier) {
      return false;
    }
    final Element? element = tested.element;
    if (element == null) return false;

    // The branch taken for a missing value must hide, the other must show.
    final bool isEquals = op == TokenType.EQ_EQ;
    final Expression whenNull = isEquals
        ? value.thenExpression
        : value.elseExpression;
    final Expression whenSet = isEquals
        ? value.elseExpression
        : value.thenExpression;
    if (_literalNumber(whenNull) != 0 || _literalNumber(whenSet) != 1) {
      return false;
    }

    final _NullFallbackVisitor visitor = _NullFallbackVisitor(element);
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'child') {
        arg.argumentExpression.accept(visitor);
      }
    }
    return visitor.found;
  }

  /// Value of a numeric literal (`0`, `1.0`), or null for anything else, so
  /// the 0/1 opacity check compares values rather than source text.
  static num? _literalNumber(Expression expression) => switch (expression) {
    IntegerLiteral(:final int? value) => value,
    DoubleLiteral(:final double value) => value,
    _ => null,
  };
}

/// Finds any read of one of [elements].
class _ElementReferenceVisitor extends RecursiveAstVisitor<void> {
  _ElementReferenceVisitor(this.elements);

  final Set<Element> elements;
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (elements.contains(node.element)) found = true;
  }
}

/// Finds `x ?? fallback` where `x` is [element].
class _NullFallbackVisitor extends RecursiveAstVisitor<void> {
  _NullFallbackVisitor(this.element);

  final Element element;
  bool found = false;

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final Expression left = node.leftOperand;
    if (node.operator.type == TokenType.QUESTION_QUESTION &&
        left is SimpleIdentifier &&
        left.element == element) {
      found = true;
    }
    super.visitBinaryExpression(node);
  }
}

/// Warns when a `Stack` with a positioned child omits `clipBehavior`.
///
/// Since: v1.4.2 | Updated: v17.13.0 | Rule version: v5
///
/// `Stack` defaults to `Clip.hardEdge`, so a positioned child that reaches
/// outside the stack is cut off without any code saying so. Stating
/// `clipBehavior` records whether that is intended.
///
/// Not reported, because the default has no visible effect or is the point of
/// the widget:
/// - `Stack` with no positioned child. `RenderStack` tests only positioned
///   children for overflow, so nothing else can cause a clip.
/// - Positioned children whose insets on all four sides are non-negative
///   constants (including `Positioned.fill`). Accepted miss: a `left`/`top`
///   inset larger than the stack itself still places the child outside
///   (`RenderStack` clamps its size to zero but keeps that offset), and the
///   stack's size is not known statically.
/// - Children that cannot be identified from the source: custom widgets, list
///   variables, and generated children (`map(...).toList()`, `List.generate`).
/// - `Container`, whose default is already `Clip.none`.
/// - `ClipRect` / `ClipRRect` / `ClipOval`, which exist to clip.
///
/// **BAD:**
/// ```dart
/// Stack(
///   children: [Positioned(top: -4, right: -4, child: badge)],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Stack(
///   clipBehavior: Clip.none, // The badge is meant to hang over the edge
///   children: [Positioned(top: -4, right: -4, child: badge)],
/// )
/// ```
class PreferClipBehaviorRule extends SaropaLintRule {
  PreferClipBehaviorRule() : super(code: _code);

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
    'prefer_clip_behavior',
    '[prefer_clip_behavior] Stack has a positioned child but does not specify clipBehavior. The default, Clip.hardEdge, silently cuts off any part of that child that falls outside the Stack, and the code does not show whether that is intended. {v5}',
    correctionMessage:
        'Add clipBehavior: Clip.none to let the child paint outside the Stack, or clipBehavior: Clip.hardEdge to state that it is meant to be cut off.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Only positioned children can record visual overflow.
  static const Set<String> _positionedTypes = _stackPositionedTypes;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      // Only Stack: Container already defaults to Clip.none, and the Clip*
      // widgets are written precisely in order to clip.
      if (node.constructorName.type.name.lexeme != 'Stack') return;

      Expression? children;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;
        // An explicit value already states the intent.
        if (arg.name.lexeme == 'clipBehavior') return;
        if (arg.name.lexeme == 'children') children = arg.argumentExpression;
      }

      // Report only on positive evidence that something could be clipped.
      if (children != null && _mayOverflow(children)) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  /// Whether [element] (the `children` list or one entry of it) can place a
  /// positioned child outside the stack.
  ///
  /// Walks only the syntax that contributes entries to this list, so a
  /// `Positioned` belonging to a nested `Stack` is not counted against the
  /// outer one. Anything unrecognized counts as safe, to avoid false positives.
  static bool _mayOverflow(CollectionElement element) {
    // `if` is handled first because its `else` branch is optional.
    if (element is IfElement) {
      final CollectionElement? otherwise = element.elseElement;
      return _mayOverflow(element.thenElement) ||
          (otherwise != null && _mayOverflow(otherwise));
    }
    return switch (element) {
      ListLiteral() => element.elements.any(_mayOverflow),
      SpreadElement() => _mayOverflow(element.expression),
      ForElement() => _mayOverflow(element.body),
      NullAwareElement() => _mayOverflow(element.value),
      ParenthesizedExpression() => _mayOverflow(element.expression),
      ConditionalExpression() =>
        _mayOverflow(element.thenExpression) ||
            _mayOverflow(element.elseExpression),
      SwitchExpression() => element.cases.any(
        (SwitchExpressionCase c) => _mayOverflow(c.expression),
      ),
      // `a ?? b` can put either operand in the list.
      BinaryExpression()
          when element.operator.type == TokenType.QUESTION_QUESTION =>
        _mayOverflow(element.leftOperand) || _mayOverflow(element.rightOperand),
      InstanceCreationExpression() => _isUnpinnedPositioned(element),
      _ => false,
    };
  }

  /// Whether [node] is a positioned widget that is not held inside the stack.
  ///
  /// Non-negative insets on both horizontal and both vertical sides size the
  /// child to fit within the stack, so the default clip does not engage (short
  /// of an inset larger than the stack, an accepted miss). Any missing,
  /// negative, or non-constant inset leaves overflow possible.
  static bool _isUnpinnedPositioned(InstanceCreationExpression node) {
    final String typeName = node.constructorName.type.name.lexeme;
    if (!_positionedTypes.contains(typeName)) return false;

    final Map<String, Expression> args = <String, Expression>{
      for (final Argument arg in node.argumentList.arguments)
        if (arg is NamedArgument) arg.name.lexeme: arg.argumentExpression,
    };
    // `Positioned.fill` defaults every omitted inset to zero.
    final bool isFill = node.constructorName.name?.name == 'fill';

    bool isInside(String side) {
      final Expression? value = args[side];
      if (value == null) return isFill;
      return _isNonNegativeConstant(value);
    }

    // Physical (left/right) or logical (start/end) sides, depending on which
    // widget or constructor was used.
    final bool horizontal =
        (isInside('left') && isInside('right')) ||
        (isInside('start') && isInside('end'));
    return !(horizontal && isInside('top') && isInside('bottom'));
  }

  /// Whether [expression] is a compile-time number that is zero or more.
  ///
  /// Evaluates the constant rather than matching literal syntax, so a named
  /// spacing constant counts the same as the number it stands for. A value that
  /// is only known at run time returns false, because its sign is unknown.
  static bool _isNonNegativeConstant(Expression expression) {
    // Parentheses do not change the value, so look through them first.
    final DartObject? constant = expression.unParenthesized
        .computeConstantValue()
        ?.value;
    // Each accessor returns null for the other numeric type.
    final num? number = constant?.toDoubleValue() ?? constant?.toIntValue();
    return number != null && number >= 0;
  }
}

/// Warns when scrollable lists should have a ScrollController.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v3
///
/// ScrollController is needed for infinite scroll and scroll position tracking.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) => ListTile(),
///   itemCount: items.length,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   controller: _scrollController,
///   itemBuilder: (context, index) => ListTile(),
///   itemCount: items.length,
/// )
/// ```
class PreferPositionedDirectionalRule extends SaropaLintRule {
  PreferPositionedDirectionalRule() : super(code: _code);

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
    'prefer_positioned_directional',
    '[prefer_positioned_directional] Use PositionedDirectional for RTL support. PositionedDirectional respects text direction for RTL languages. Positioned is used instead of PositionedDirectional. {v3}',
    correctionMessage:
        'Replace Positioned with PositionedDirectional. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Matches `.dx` / `.dy` member access, the marker of Offset-derived
  /// absolute canvas coordinates (not direction-relative layout).
  static final RegExp _absoluteGeometry = RegExp(r'\.d[xy]\b');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Positioned') return;

      // Check if using left/right (not top/bottom only)
      bool usesLeftRight = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'left' || argName == 'right') {
            // FP fix: offsets derived from Offset geometry (`.dx` / `.dy`)
            // are absolute canvas coordinates in one fixed left-origin
            // space (e.g. graph nodes aligned with a CustomPainter's
            // edges). PositionedDirectional would mirror only the nodes in
            // RTL and detach them from the painted lines, so skip them.
            if (_absoluteGeometry.hasMatch(arg.argumentExpression.toSource())) {
              continue;
            }
            usesLeftRight = true;
            break;
          }
        }
      }

      if (usesLeftRight) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when shrinkWrap: true is used on scrollable widgets.
///
/// Since: v1.4.3 | Updated: v4.13.0 | Rule version: v6
///
/// shrinkWrap: true causes O(n) layout cost and defeats lazy loading.
/// However, shrinkWrap is sometimes required (e.g. ListView inside a Column)
/// and is safe when paired with NeverScrollableScrollPhysics and a small
/// bounded itemCount. This is a stylistic preference for Slivers over
/// shrinkWrap — see `avoid_shrinkwrap_in_scrollview` for the context-aware
/// rule that targets the genuinely dangerous nested-scrollable case.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   shrinkWrap: true,
///   itemBuilder: (context, index) => ListTile(title: Text('$index')),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// CustomScrollView(
///   slivers: [
///     SliverList(
///       delegate: SliverChildBuilderDelegate(
///         (context, index) => ListTile(title: Text('$index')),
///       ),
///     ),
///   ],
/// )
/// ```
class AvoidDeepWidgetNestingRule extends SaropaLintRule {
  AvoidDeepWidgetNestingRule() : super(code: _code);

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
    'avoid_deep_widget_nesting',
    '[avoid_deep_widget_nesting] Widget tree exceeds 15 levels of nesting. Deeply nested widget trees are hard to read, maintain, and debug. They often indicate a need to extract widgets into separate components. {v5}',
    correctionMessage:
        'Extract nested widgets into separate methods or widget classes. Test on multiple screen sizes to verify the layout adapts correctly. '
        'for better readability and maintainability.',
    severity: DiagnosticSeverity.INFO,
  );

  static const int _maxDepth = 15;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Only check build methods
      if (node.name.lexeme != 'build') return;

      // Visit the body to find deep nesting (uses existing _WidgetDepthVisitor)
      final _WidgetDepthVisitor visitor = _WidgetDepthVisitor(
        _maxDepth,
        reporter,
        code,
      );
      node.body.accept(visitor);
    });
  }
}

/// Warns when Scaffold body content may overlap device notches or system UI.
///
/// Since: v1.4.3 | Updated: v4.13.0 | Rule version: v4
///
/// Modern phones have notches, rounded corners, and system UI overlays.
/// Content should be wrapped in SafeArea to avoid being obscured.
///
/// **BAD:**
/// ```dart
/// Scaffold(
///   body: Column(
///     children: [
///       Text('Title'), // May be hidden under notch!
///     ],
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Scaffold(
///   body: SafeArea(
///     child: Column(
///       children: [
///         Text('Title'),
///       ],
///     ),
///   ),
/// )
/// ```
///
/// **Also OK (AppBar handles top safe area):**
/// ```dart
/// Scaffold(
///   appBar: AppBar(title: Text('Title')),
///   body: Content(),
/// )
/// ```
///
/// **Also OK (intentionally extends behind system UI):**
/// ```dart
/// Scaffold(
///   extendBody: true, // Intentional: content extends behind nav bar
///   extendBodyBehindAppBar: true, // Intentional: content behind app bar
///   body: FullScreenImage(),
/// )
/// ```
class PreferSafeAreaAwareRule extends SaropaLintRule {
  PreferSafeAreaAwareRule() : super(code: _code);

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
    'prefer_safe_area_aware',
    '[prefer_safe_area_aware] Content may overlap device notch or system UI. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v4}',
    correctionMessage:
        'Wrap body content in SafeArea, or use AppBar which handles it '
        'automatically. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Scaffold') return;

      // Check for properties that affect safe area handling
      bool hasAppBar = false;
      bool hasExtendBody = false;
      bool hasExtendBehindAppBar = false;
      Expression? bodyExpr;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'appBar') {
            hasAppBar = true;
          }
          if (name == 'body') {
            bodyExpr = arg.argumentExpression;
          }
          // extendBody/extendBodyBehindAppBar mean developer intentionally
          // wants content to extend behind system UI (e.g., fullscreen images)
          if (name == 'extendBody') {
            final String value = arg.argumentExpression.toSource();
            if (value == 'true') hasExtendBody = true;
          }
          if (name == 'extendBodyBehindAppBar') {
            final String value = arg.argumentExpression.toSource();
            if (value == 'true') hasExtendBehindAppBar = true;
          }
        }
      }

      // If has AppBar, it handles the top safe area
      if (hasAppBar) return;

      // If intentionally extending behind system UI, skip
      if (hasExtendBody || hasExtendBehindAppBar) return;

      // If no body, nothing to check
      if (bodyExpr == null) return;

      // Check if body is SafeArea or its child is SafeArea
      if (bodyExpr is InstanceCreationExpression) {
        final String bodyType = bodyExpr.constructorName.type.name.lexeme;

        // Direct SafeArea wrapper is OK
        if (bodyType == 'SafeArea') return;

        // Check common wrapper patterns that handle their own layout
        if (bodyType == 'Builder' ||
            bodyType == 'LayoutBuilder' ||
            bodyType == 'MediaQuery' ||
            bodyType == 'CustomScrollView' ||
            bodyType == 'NestedScrollView') {
          // These often handle safe area internally or via slivers
          return;
        }
      }

      reporter.atNode(node.constructorName, code);
    });
  }
}

/// Warns when SizedBox or Container uses fixed pixel dimensions.
///
/// Since: v1.6.0 | Updated: v4.13.0 | Rule version: v4
///
/// Fixed pixel dimensions break on different screen sizes. Use responsive
/// sizing with Flexible, Expanded, FractionallySizedBox, or constraints.
///
/// **BAD:**
/// ```dart
/// SizedBox(width: 300, height: 400);
/// Container(width: 500, height: 600);
/// ```
///
/// **GOOD:**
/// ```dart
/// FractionallySizedBox(widthFactor: 0.8, child: content);
/// LayoutBuilder(
///   builder: (context, constraints) => SizedBox(
///     width: constraints.maxWidth * 0.5,
///   ),
/// );
/// Expanded(child: content);
/// ```
class AvoidFixedDimensionsRule extends SaropaLintRule {
  AvoidFixedDimensionsRule() : super(code: _code);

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
    'avoid_fixed_dimensions',
    '[avoid_fixed_dimensions] Fixed pixel dimensions may not work on all screen sizes. Fixed pixel dimensions break on different screen sizes. Use responsive sizing with Flexible, Expanded, FractionallySizedBox, or constraints. {v4}',
    correctionMessage:
        'Use responsive sizing (Flexible, Expanded, FractionallySizedBox, or LayoutBuilder).',
    severity: DiagnosticSeverity.INFO,
  );

  /// Threshold above which fixed dimensions are considered problematic.
  /// Small fixed sizes (icons, spacing) are usually intentional.
  static const double _threshold = 200.0;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? typeName = node.constructorName.type.element?.name;
      if (typeName != 'SizedBox' && typeName != 'Container') return;

      double? width;
      double? height;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          final Expression value = arg.argumentExpression;

          if (name == 'width' && value is IntegerLiteral) {
            width = value.value?.toDouble();
          } else if (name == 'width' && value is DoubleLiteral) {
            width = value.value;
          } else if (name == 'height' && value is IntegerLiteral) {
            height = value.value?.toDouble();
          } else if (name == 'height' && value is DoubleLiteral) {
            height = value.value;
          }
        }
      }

      // Only flag if dimensions exceed threshold
      final bool widthTooLarge = width != null && width > _threshold;
      final bool heightTooLarge = height != null && height > _threshold;

      if (widthTooLarge || heightTooLarge) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when hardcoded Color values are used instead of theme colors.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v3
///
/// Hardcoded colors break theming (light/dark mode) and make style changes
/// difficult. Use colorScheme colors from the theme.
///
/// **BAD:**
/// ```dart
/// Container(
///   color: Color(0xFF2196F3), // Hardcoded color
/// )
/// Icon(Icons.home, color: Colors.blue) // Material color constant
/// ```
///
/// **GOOD:**
/// ```dart
/// Container(
///   color: Theme.of(context).colorScheme.primary,
/// )
/// Icon(Icons.home, color: Theme.of(context).colorScheme.onSurface)
/// ```
class AvoidAbsorbPointerMisuseRule extends SaropaLintRule {
  AvoidAbsorbPointerMisuseRule() : super(code: _code);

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
    'avoid_absorb_pointer_misuse',
    '[avoid_absorb_pointer_misuse] AbsorbPointer blocks ALL touch events. Prefer IgnorePointer instead. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v3}',
    correctionMessage:
        'IgnorePointer lets events pass through; AbsorbPointer stops them completely. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'AbsorbPointer') return;

      reporter.atNode(node.constructorName, code);
    });
  }
}

/// Warns when Theme.of(context).brightness is used instead of colorScheme.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v2
///
/// Checking brightness manually to pick colors is error-prone and ignores
/// the theme system. Use colorScheme which already provides appropriate
/// colors for the current theme.
///
/// **BAD:**
/// ```dart
/// final isDark = Theme.of(context).brightness == Brightness.dark;
/// final textColor = isDark ? Colors.white : Colors.black;
/// ```
///
/// **GOOD:**
/// ```dart
/// final textColor = Theme.of(context).colorScheme.onSurface;
/// // Or for background:
/// final bgColor = Theme.of(context).colorScheme.surface;
/// ```
class RequireOverflowBoxRationaleRule extends SaropaLintRule {
  RequireOverflowBoxRationaleRule() : super(code: _code);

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
    'require_overflow_box_rationale',
    '[require_overflow_box_rationale] OverflowBox used without comment explaining why overflow is needed. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v2}',
    correctionMessage:
        'Add a comment above OverflowBox explaining the intentional overflow. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName != 'OverflowBox' && typeName != 'SizedOverflowBox') {
        return;
      }

      // Check if there's a comment in the preceding lines
      final Token? precedingToken = node.beginToken.previous;
      if (precedingToken != null) {
        // Check for comments attached to the token
        Token? commentToken = precedingToken;
        while (commentToken != null) {
          if (commentToken.precedingComments != null) {
            // Has a comment, so this is acceptable
            return;
          }
          // Check a few tokens back for comments
          if (commentToken.offset < node.offset - 200) break;
          commentToken = commentToken.previous;
        }
      }

      // Also check if the node itself has preceding comments
      if (node.beginToken.precedingComments != null) {
        return;
      }

      reporter.atNode(node.constructorName, code);
    });
  }
}

/// Warns when Image widgets don't have sizing constraints.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v2
///
/// Images without sizing constraints cause layout shifts when they load.
/// Always constrain images with explicit dimensions, AspectRatio, or
/// a parent Expanded/Flexible/SizedBox.
///
/// **BAD:**
/// ```dart
/// Image.network('https://example.com/image.jpg')
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.network(
///   'https://example.com/image.jpg',
///   width: 200,
///   height: 150,
/// )
/// // Or:
/// SizedBox(
///   width: 200,
///   height: 150,
///   child: Image.network('https://example.com/image.jpg'),
/// )
/// ```
class AvoidUnconstrainedImagesRule extends SaropaLintRule {
  AvoidUnconstrainedImagesRule() : super(code: _code);

  /// Layout shifts affect user experience and CLS scores.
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
    'avoid_unconstrained_images',
    '[avoid_unconstrained_images] Image without sizing constraints causes layout shifts on load. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v2}',
    correctionMessage:
        'Add width/height, wrap in SizedBox, or use AspectRatio parent. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _imageTypes = <String>{'Image'};

  static const Set<String> _imageFactories = <String>{
    'network',
    'asset',
    'file',
    'memory',
  };

  static const Set<String> _constrainingParents = <String>{
    'SizedBox',
    'Container',
    'AspectRatio',
    'FractionallySizedBox',
    'ConstrainedBox',
    'LimitedBox',
    'FittedBox',
    'Expanded',
    'Flexible',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (!_imageTypes.contains(typeName)) return;

      // Check for factory constructors like Image.network
      final String? constructorName = node.constructorName.name?.name;
      if (constructorName != null &&
          !_imageFactories.contains(constructorName)) {
        return;
      }

      // Check if width and height are specified
      bool hasWidth = false;
      bool hasHeight = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'width') hasWidth = true;
          if (name == 'height') hasHeight = true;
        }
      }

      // If both dimensions specified, it's constrained
      if (hasWidth && hasHeight) return;

      // Check if parent is a constraining widget
      if (_hasConstrainingParent(node)) return;

      reporter.atNode(node.constructorName, code);
    });

    // Also check Image.network(), Image.asset() etc via method invocation
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'Image') return;

      final String methodName = node.methodName.name;
      if (!_imageFactories.contains(methodName)) return;

      // Check for width/height arguments
      bool hasWidth = false;
      bool hasHeight = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'width') hasWidth = true;
          if (name == 'height') hasHeight = true;
        }
      }

      if (hasWidth && hasHeight) return;

      // Check for constraining parent
      if (_hasConstrainingParent(node)) return;

      reporter.atNode(node);
    });
  }

  bool _hasConstrainingParent(AstNode node) {
    AstNode? current = node.parent;
    int depth = 0;

    while (current != null && depth < 5) {
      if (current is InstanceCreationExpression) {
        final String parentType = current.constructorName.type.name.lexeme;
        if (_constrainingParents.contains(parentType)) {
          return true;
        }
      }
      if (current is NamedArgument) {
        // Check if this is inside a 'child' argument of a constraining widget
        final String paramName = current.name.lexeme;
        if (paramName == 'child') {
          final AstNode? grandParent = current.parent?.parent;
          if (grandParent is InstanceCreationExpression) {
            final String gpType = grandParent.constructorName.type.name.lexeme;
            if (_constrainingParents.contains(gpType)) {
              return true;
            }
          }
        }
      }
      current = current.parent;
      depth++;
    }
    return false;
  }
}

/// Warns when `SizedBox(width: X, height: X)` with identical dimensions is used.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Use `SizedBox.square(dimension: X)` for clearer intent when width and height
/// are the same value.
///
/// **BAD:**
/// ```dart
/// SizedBox(width: 50, height: 50)
/// SizedBox(width: size, height: size)
/// ```
///
/// **GOOD:**
/// ```dart
/// SizedBox.square(dimension: 50)
/// SizedBox.square(dimension: size)
/// ```
///
/// **Quick fix available:** Replaces with `SizedBox.square(dimension: X)`.
class PreferSizedBoxSquareRule extends SaropaLintRule {
  PreferSizedBoxSquareRule() : super(code: _code);

  /// Style preference. Large counts acceptable.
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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferSizedBoxSquareFix(context: context),
  ];

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  @override
  String get exampleBad => 'SizedBox(width: 50, height: 50)';

  @override
  String get exampleGood => 'SizedBox.square(dimension: 50)';

  static const LintCode _code = LintCode(
    'prefer_sized_box_square',
    '[prefer_sized_box_square] Using SizedBox(width: x, height: x) instead of SizedBox.square(dimension: x) is a stylistic choice — same widget at runtime, no performance benefit. Enable via the stylistic tier. {v3}',
    correctionMessage:
        'Replace with SizedBox.square(dimension: X) for clearer intent. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      // Only check SizedBox constructors (not SizedBox.square, etc.)
      final ConstructorName constructorName = node.constructorName;
      final String typeName = constructorName.type.name.lexeme;
      if (typeName != 'SizedBox') return;

      // Skip named constructors like SizedBox.square, SizedBox.shrink
      if (constructorName.name != null) return;

      String? widthSource;
      String? heightSource;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'width') {
            widthSource = arg.argumentExpression.toSource();
          } else if (name == 'height') {
            heightSource = arg.argumentExpression.toSource();
          }
        }
      }

      // Must have both width and height
      if (widthSource == null || heightSource == null) return;

      // Check if they are identical
      if (widthSource == heightSource) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when `Align(alignment: Alignment.center, ...)` is used.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Use `Center` widget for clearer intent when centering content.
/// `Center` is semantically clearer and slightly more efficient.
///
/// **BAD:**
/// ```dart
/// Align(
///   alignment: Alignment.center,
///   child: Text('Hello'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Center(
///   child: Text('Hello'),
/// )
/// ```
///
/// **Quick fix available:** Replaces with `Center(child: ...)`.
class PreferCenterOverAlignRule extends SaropaLintRule {
  PreferCenterOverAlignRule() : super(code: _code);

  /// Style preference. Large counts acceptable.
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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferCenterOverAlignFix(context: context),
  ];

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  @override
  String get exampleBad =>
      'Align(\n'
      '  alignment: Alignment.center,\n'
      '  child: Text("Hello"),\n'
      ')';

  @override
  String get exampleGood => 'Center(child: Text("Hello"))';

  static const LintCode _code = LintCode(
    'prefer_center_over_align',
    '[prefer_center_over_align] Center is identical to Align(alignment: Alignment.center) at runtime — same class, same behavior. Purely stylistic preference with no performance benefit. Enable via the stylistic tier. {v3}',
    correctionMessage:
        'Replace with Center(child: ..) for clearer intent. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Align') return;

      // Check if alignment is Alignment.center
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'alignment') {
            final String alignmentSource = arg.argumentExpression.toSource();
            if (alignmentSource == 'Alignment.center') {
              reporter.atNode(node);
              return;
            }
          }
        }
      }
    });
  }
}

/// Warns when `Container` is used only for alignment.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// **Performance benefit:** Container with only alignment creates unnecessary intermediate widgets. Align is a single-purpose widget with fewer allocations.
///
/// Use `Align` widget when Container is only used for the alignment property.
/// This makes the intent clearer and is more efficient.
///
/// **BAD:**
/// ```dart
/// Container(
///   alignment: Alignment.topLeft,
///   child: Text('Hello'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Align(
///   alignment: Alignment.topLeft,
///   child: Text('Hello'),
/// )
/// ```
///
/// **Quick fix available:** Replaces with `Align(alignment: ..., child: ...)`.
class PreferAlignOverContainerRule extends SaropaLintRule {
  PreferAlignOverContainerRule() : super(code: _code);

  /// Style preference. Large counts acceptable.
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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferAlignOverContainerFix(context: context),
  ];

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_align_over_container',
    '[prefer_align_over_container] Container with only alignment creates unnecessary intermediate widgets. Align is a single-purpose widget with fewer allocations and faster layout computation. {v4}',
    correctionMessage:
        'Replace with Align(alignment: .., child: ..) for clearer intent. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Container') return;

      bool hasAlignment = false;
      bool hasOtherArgs = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          switch (name) {
            case 'alignment':
              hasAlignment = true;
            case 'child':
            case 'key':
              // These are allowed
              break;
            default:
              hasOtherArgs = true;
          }
        } else {
          hasOtherArgs = true;
        }
      }

      // Report if Container only has alignment (+ optional key and child)
      if (hasAlignment && !hasOtherArgs) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when `Container` is used only for padding.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// **Performance benefit:** Container with only padding creates unnecessary intermediate widgets. Padding is a single-purpose widget with fewer allocations.
///
/// Use `Padding` widget when Container is only used for the padding property.
/// This makes the intent clearer and is more efficient.
///
/// **BAD:**
/// ```dart
/// Container(
///   padding: EdgeInsets.all(16),
///   child: Text('Hello'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Padding(
///   padding: EdgeInsets.all(16),
///   child: Text('Hello'),
/// )
/// ```
///
/// **Quick fix available:** Replaces with `Padding(padding: ..., child: ...)`.
class PreferPaddingOverContainerRule extends SaropaLintRule {
  PreferPaddingOverContainerRule() : super(code: _code);

  /// Style preference. Large counts acceptable.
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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferPaddingOverContainerFix(context: context),
  ];

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_padding_over_container',
    '[prefer_padding_over_container] Container with only padding creates unnecessary intermediate widgets (DecoratedBox, ConstrainedBox). Padding is a single-purpose widget with fewer allocations and faster layout. {v4}',
    correctionMessage:
        'Replace with Padding(padding: .., child: ..) for clearer intent. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Container') return;

      bool hasPadding = false;
      bool hasOtherArgs = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          switch (name) {
            case 'padding':
              hasPadding = true;
            case 'child':
            case 'key':
              // These are allowed
              break;
            default:
              hasOtherArgs = true;
          }
        } else {
          hasOtherArgs = true;
        }
      }

      // Report if Container only has padding (+ optional key and child)
      if (hasPadding && !hasOtherArgs) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when `Container` is used only for constraints.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Use `ConstrainedBox` widget when Container is only used for constraints.
/// This makes the intent clearer and is more efficient.
///
/// **BAD:**
/// ```dart
/// Container(
///   constraints: BoxConstraints(maxWidth: 200),
///   child: Text('Hello'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ConstrainedBox(
///   constraints: BoxConstraints(maxWidth: 200),
///   child: Text('Hello'),
/// )
/// ```
///
/// **Quick fix available:** Replaces with `ConstrainedBox(constraints: ..., child: ...)`.
class PreferConstrainedBoxOverContainerRule extends SaropaLintRule {
  PreferConstrainedBoxOverContainerRule() : super(code: _code);

  /// Style preference. Large counts acceptable.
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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferConstrainedBoxOverContainerFix(context: context),
  ];

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_constrained_box_over_container',
    '[prefer_constrained_box_over_container] Container with only constraints should use ConstrainedBox instead. Use ConstrainedBox widget when Container is only used for constraints. This makes the intent clearer and is more efficient. {v3}',
    correctionMessage:
        'Replace with ConstrainedBox(constraints: ..) for clearer intent. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Container') return;

      bool hasConstraints = false;
      bool hasOtherArgs = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          switch (name) {
            case 'constraints':
              hasConstraints = true;
            case 'child':
            case 'key':
              // These are allowed
              break;
            default:
              hasOtherArgs = true;
          }
        } else {
          hasOtherArgs = true;
        }
      }

      // Report if Container only has constraints (+ optional key and child)
      if (hasConstraints && !hasOtherArgs) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Container is used only for a transform.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// When Container only has a transform property, use Transform widget
/// instead for better semantics and performance.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// Container(
///   transform: Matrix4.rotationZ(0.5),
///   child: Text('Rotated'),
/// )
/// ```
///
/// #### GOOD:
/// ```dart
/// Transform(
///   transform: Matrix4.rotationZ(0.5),
///   child: Text('Rotated'),
/// )
/// ```
class PreferTransformOverContainerRule extends SaropaLintRule {
  PreferTransformOverContainerRule() : super(code: _code);

  /// Code quality improvement.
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

  static const LintCode _code = LintCode(
    'prefer_transform_over_container',
    '[prefer_transform_over_container] Container with only transform must be a Transform. When Container only has a transform property, use Transform widget instead to improve semantics and performance. {v2}',
    correctionMessage:
        'Use Transform widget for transform-only containers. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Container') return;

      final ArgumentList args = node.argumentList;

      bool hasTransform = false;
      bool hasOtherProperties = false;

      for (final Argument arg in args.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'transform') {
            hasTransform = true;
          } else if (name != 'child' && name != 'key') {
            // Has other visual properties
            hasOtherProperties = true;
          }
        }
      }

      if (hasTransform && !hasOtherProperties) {
        reporter.atNode(node);
      }
    });
  }

  // Offers the quick fix; the producer itself declines unsafe shapes.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceContainerWithTransformFix(context: context),
  ];
}

/// Framework widgets that give a `Stack` child positioned parent data. Such a
/// child takes no part in sizing the `Stack`. `Align` and `Center` are
/// deliberately absent: to `RenderStack` they are non-positioned children.
const Set<String> _stackPositionedTypes = <String>{
  'Positioned',
  'PositionedDirectional',
  'AnimatedPositioned',
  'AnimatedPositionedDirectional',
  'PositionedTransition',
  'RelativePositionedTransition',
};

/// Warns when a non-first `Stack` child has no explicit positioning.
///
/// Since: v2.3.3 | Updated: v17.14.0 | Rule version: v3
///
/// Silent when the `Stack` sets `alignment` or `fit`, and when at most one
/// child can be non-positioned: that child is what sizes the `Stack`, wherever
/// it sits in the list (a `Positioned.fill` background must be painted first).
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// Stack(children: [Text('base'), Text('overlay')])
/// ```
///
/// #### GOOD:
/// ```dart
/// Stack(children: [Text('base'), Positioned(top: 0, child: Text('overlay'))])
/// Stack(children: [Positioned.fill(child: background), Text('sizes it')])
/// ```
class AvoidStackWithoutPositionedRule extends SaropaLintRule {
  AvoidStackWithoutPositionedRule() : super(code: _code);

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
    'avoid_stack_without_positioned',
    '[avoid_stack_without_positioned] Stack child without Positioned. Layout may be unexpected. Non-first Stack children without explicit positioning use the Stack\'s default alignment, which may produce unexpected overlap. The first child is skipped because it typically defines the Stack\'s base size, and a Stack whose other children are all positioned is not reported. {v3}',
    correctionMessage:
        'Wrap child in Positioned to explicitly control its position. Test on multiple screen sizes to verify the layout adapts correctly.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Children that already state where they go, so they are never reported.
  /// `Align`/`Center` are exempt here (explicit placement) although they are
  /// not positioned children for sizing purposes.
  static const Set<String> _positionedTypes = <String>{
    ..._stackPositionedTypes,
    'Align',
    'Center',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Stack') return;

      // A Stack that declares its own `alignment` (or `fit`) positions its
      // unwrapped children intentionally — the canonical badge-over-avatar
      // pattern (`Stack(alignment: Alignment.bottomRight, children: [avatar,
      // badge])`) relies on the Stack's alignment rather than per-child
      // Positioned wrappers. Flagging those children was a false positive: the
      // positioning IS explicit, just at the Stack level. Only Stacks with no
      // alignment/fit fall back to the default top-left stacking this rule
      // warns about, so gate on their absence.
      if (_hasAlignmentOrFit(node)) return;

      // Find children parameter
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'children') {
          final Expression childrenExpr = arg.argumentExpression;
          if (childrenExpr is ListLiteral) {
            // Skip if first child is a background (common pattern)
            final elements = childrenExpr.elements;
            if (elements.length < 2) return;

            // A Stack takes its size from its non-positioned children. When
            // only one entry can be such a child, it is the sizing child and
            // wrapping it in Positioned would change the layout. It is often
            // not first, because a `Positioned.fill` background has to precede
            // it in paint order.
            final int unpositioned = elements
                .where((CollectionElement e) => !_isAlwaysPositioned(e))
                .length;
            if (unpositioned < 2) return;

            // Check non-first children (first is usually background)
            for (int i = 1; i < elements.length; i++) {
              final element = elements[i];
              if (element is Expression) {
                _checkStackChild(element, reporter);
              }
            }
          }
        }
      }
    });
  }

  /// True when the Stack declares an explicit `alignment` or `fit` argument,
  /// signaling that its children are positioned at the Stack level rather than
  /// via per-child Positioned wrappers.
  static bool _hasAlignmentOrFit(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument) {
        final String argName = arg.name.lexeme;
        if (argName == 'alignment' || argName == 'fit') return true;
      }
    }
    return false;
  }

  /// True only when every widget [element] can add to the list is visibly a
  /// positioned construction. Variables, helper calls and spreads are unknown
  /// and count as non-positioned, so they never hide a report.
  static bool _isAlwaysPositioned(CollectionElement element) {
    // An `if` without `else` adds either the then-branch or nothing.
    if (element is IfElement) {
      final CollectionElement? otherwise = element.elseElement;
      return _isAlwaysPositioned(element.thenElement) &&
          (otherwise == null || _isAlwaysPositioned(otherwise));
    }
    return switch (element) {
      // A `for` repeats its body, so the body decides.
      ForElement() => _isAlwaysPositioned(element.body),
      ParenthesizedExpression() => _isAlwaysPositioned(element.expression),
      // Either arm of a ternary can end up in the list.
      ConditionalExpression() =>
        _isAlwaysPositioned(element.thenExpression) &&
            _isAlwaysPositioned(element.elseExpression),
      // Covers named constructors too (`Positioned.fill`).
      InstanceCreationExpression() => _stackPositionedTypes.contains(
        element.constructorName.type.name.lexeme,
      ),
      _ => false,
    };
  }

  void _checkStackChild(Expression child, SaropaDiagnosticReporter reporter) {
    String? childType;

    if (child is InstanceCreationExpression) {
      childType = child.constructorName.type.name.lexeme;
    } else {
      return; // Skip complex expressions
    }

    // Skip if it's a positioning widget
    if (_positionedTypes.contains(childType)) return;

    // Skip common fill widgets
    if (childType == 'Expanded' ||
        childType == 'Container' ||
        childType == 'SizedBox' ||
        childType == 'DecoratedBox') {
      return;
    }

    reporter.atNode(child);
  }
}

/// Warns when `itemBuilder` indexes a list without a visible bounds signal.
///
/// Since: v2.3.11 | Updated: v12.4.5 | Rule version: v7
///
/// **Trusted patterns (no report):** `itemCount: thatList.length` for the
/// same list that is subscripted; `if (index >= thatList.length) return …` or
/// similar comparisons using that list's `.length`; `thatList.isEmpty` /
/// `isNotEmpty` checks. Index parameters detected include `index`, `i`, `idx`,
/// `realIndex`, and `itemIndex` (common builder callback names).
///
/// **Limitation:** Each list accessed with the builder index needs its own
/// guard or matching `itemCount`. A check on `listA.length` does not cover
/// `listB[index]` even when lengths are kept in sync elsewhere.
class AvoidBuilderIndexOutOfBoundsRule extends SaropaLintRule {
  AvoidBuilderIndexOutOfBoundsRule() : super(code: _code);

  /// Index out of bounds crashes the app.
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
    'avoid_builder_index_out_of_bounds',
    '[avoid_builder_index_out_of_bounds] itemBuilder accesses list without bounds check. If the index is out of bounds due to list changes, this will cause runtime exceptions, app crashes, and unpredictable UI behavior. This is a common source of production bugs in dynamic lists and can lead to negative user reviews. {v7}',
    correctionMessage:
        'Add bounds check: if (index >= items.length) return a fallback widget or null. Always validate index (or idx/realIndex when that is the subscript) before accessing list elements in itemBuilder. Add tests for edge cases and dynamic list updates.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Builder-callback parameter names that conventionally hold the item index.
  static const Set<String> _indexParamNames = <String>{
    'index',
    'i',
    'idx',
    'realIndex',
    'itemIndex',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedArgument((NamedArgument node) {
      if (node.name.lexeme != 'itemBuilder') return;

      final Expression builderExpr = node.argumentExpression;
      if (builderExpr is! FunctionExpression) return;

      // AST traversal replaces the previous regex-over-toSource() approach.
      // The old code (a) matched `[index]` inside strings/comments because it
      // scanned rendered source, and (b) compared only the BASE list name
      // (stripping the receiver chain via `_extractListName`), so a guard on a
      // DIFFERENT object's same-named member — `other.items.length` — was
      // wrongly accepted as covering `widget.items[index]`. Walking the AST and
      // comparing FULL receiver chains (`other.items` vs `items`) fixes both:
      // subscripts in string/comment text are never AST IndexExpressions, and a
      // guard only counts when its receiver chain matches the subscript's.
      final _BuilderBoundsCollector collector = _BuilderBoundsCollector(
        _indexParamNames,
      );
      builderExpr.body.accept(collector);

      final Set<String> accessedReceivers = collector.indexedReceivers;
      if (accessedReceivers.isEmpty) return;

      // `itemCount: list.length` on the same widget makes Flutter guarantee
      // `0 <= index < list.length`, so that exact receiver chain is bounded.
      final Set<String> itemCountBound = _getItemCountBoundReceivers(node);

      for (final String receiver in accessedReceivers) {
        if (itemCountBound.contains(receiver)) continue;
        final bool hasLength = collector.lengthGuardedReceivers.contains(
          receiver,
        );
        final bool hasEmpty = collector.emptyCheckedReceivers.contains(
          receiver,
        );
        if (!hasLength && !hasEmpty) {
          reporter.atNode(node);
          return; // Report once per itemBuilder
        }
      }
    });
  }

  /// Receiver chains bound via `itemCount: <receiver>.length` on the sibling
  /// arguments. The receiver chain is compared in full (e.g. `widget.items`),
  /// so a count on one object's member never covers a subscript on another's.
  Set<String> _getItemCountBoundReceivers(NamedArgument itemBuilderNode) {
    final AstNode? argumentList = itemBuilderNode.parent;
    if (argumentList is! ArgumentList) return const <String>{};

    for (final Argument arg in argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'itemCount') {
        final String? receiver = _lengthReceiverChain(arg.argumentExpression);
        if (receiver != null) return <String>{receiver};
        break;
      }
    }
    return const <String>{};
  }

  /// If [expr] is a `<receiver>.length` read, returns the canonical source of
  /// `<receiver>` (the receiver chain); otherwise null.
  static String? _lengthReceiverChain(Expression expr) {
    if (expr is PrefixedIdentifier && expr.identifier.name == 'length') {
      return expr.prefix.toSource();
    }
    if (expr is PropertyAccess && expr.propertyName.name == 'length') {
      return expr.target?.toSource();
    }
    return null;
  }

  // No quick fix - bounds checking requires knowing variable names and fallback widgets
}

/// Collects, from an `itemBuilder` body, the receiver chains that are
/// subscripted with the builder index, plus the receiver chains that carry a
/// `.length` comparison guard or an `.isEmpty`/`.isNotEmpty` check.
///
/// All keys are FULL receiver-chain source text (`items`, `widget.items`,
/// `other.items`), so guards and subscripts only match when their receivers are
/// the same expression — not merely the same trailing member name.
class _BuilderBoundsCollector extends RecursiveAstVisitor<void> {
  _BuilderBoundsCollector(this._indexParamNames);

  final Set<String> _indexParamNames;

  /// Receiver chains subscripted with the builder index: `items[index]`.
  final Set<String> indexedReceivers = <String>{};

  /// Receiver chains whose `.length` participates in a comparison
  /// (`index >= items.length`).
  final Set<String> lengthGuardedReceivers = <String>{};

  /// Receiver chains checked via `.isEmpty` / `.isNotEmpty`.
  final Set<String> emptyCheckedReceivers = <String>{};

  @override
  void visitIndexExpression(IndexExpression node) {
    final Expression index = node.index;
    if (index is SimpleIdentifier && _indexParamNames.contains(index.name)) {
      final Expression target = node.realTarget;
      indexedReceivers.add(target.toSource());
    }
    super.visitIndexExpression(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    // A `.length` read on either operand of a comparison marks that receiver as
    // length-guarded. Restricting to comparison operators avoids treating an
    // incidental `items.length` (e.g. an assignment) as a bounds guard.
    if (_isComparison(node.operator.type)) {
      _recordLengthReceiver(node.leftOperand);
      _recordLengthReceiver(node.rightOperand);
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    // `items.isEmpty` / `items.isNotEmpty` where `items` is a simple receiver.
    final String name = node.identifier.name;
    if (name == 'isEmpty' || name == 'isNotEmpty') {
      emptyCheckedReceivers.add(node.prefix.toSource());
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    // `widget.items.isEmpty` / `a.b.isNotEmpty` where the receiver is a chain.
    final String name = node.propertyName.name;
    if (name == 'isEmpty' || name == 'isNotEmpty') {
      final Expression? target = node.target;
      if (target != null) emptyCheckedReceivers.add(target.toSource());
    }
    super.visitPropertyAccess(node);
  }

  void _recordLengthReceiver(Expression operand) {
    final String? receiver =
        AvoidBuilderIndexOutOfBoundsRule._lengthReceiverChain(operand);
    if (receiver != null) lengthGuardedReceivers.add(receiver);
  }

  static bool _isComparison(TokenType type) {
    return type == TokenType.GT ||
        type == TokenType.LT ||
        type == TokenType.GT_EQ ||
        type == TokenType.LT_EQ;
  }
}

// =============================================================================
// NEW ROADMAP STAR RULES - Widget Lifecycle Rules
// =============================================================================

/// Warns when WidgetsBinding.instance.addPostFrameCallback is not used properly.
///
/// Since: v4.1.8 | Updated: v4.13.0 | Rule version: v2
///
/// Use addPostFrameCallback for operations that need to run after the frame
/// is rendered, like showing dialogs or measuring widgets.
///
/// **BAD:**
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   showDialog(context: context, ...); // Context not ready!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   WidgetsBinding.instance.addPostFrameCallback((_) {
///     showDialog(context: context, ...);
///   });
/// }
/// ```
class PreferCustomSingleChildLayoutRule extends SaropaLintRule {
  PreferCustomSingleChildLayoutRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'prefer_custom_single_child_layout',
    '[prefer_custom_single_child_layout] Deeply nested positioning widgets. Prefer CustomSingleChildLayout. This layout configuration can trigger RenderFlex overflow errors or unexpected visual behavior at runtime. {v2}',
    correctionMessage:
        'Use CustomSingleChildLayout with a delegate for complex single-child positioning.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _positioningWidgets = {
    'Positioned',
    'Align',
    'Transform',
    'FractionalTranslation',
    'Padding',
  };

  static const int _nestingThreshold = 3;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String widgetName = node.constructorName.type.name.lexeme;

      if (!_positioningWidgets.contains(widgetName)) return;

      // Count nesting depth of positioning widgets
      int depth = 1;
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String parentName = current.constructorName.type.name.lexeme;
          if (_positioningWidgets.contains(parentName)) {
            depth++;
          }
        }
        current = current.parent;
      }

      if (depth >= _nestingThreshold) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when text operations are done without explicit Locale.
///
/// Some text operations (date formatting, number formatting, sorting)
/// produce incorrect results without explicit Locale.
///
/// **BAD:**
/// ```dart
/// final formatted = NumberFormat.currency().format(amount); // Uses device locale!
/// final date = DateFormat.yMd().format(now); // May vary by device!
/// names.sort(); // String sorting depends on locale!
/// ```
///
/// **GOOD:**
/// ```dart
/// final formatted = NumberFormat.currency(locale: 'en_US').format(amount);
/// final date = DateFormat.yMd('en_US').format(now);
/// names.sort((a, b) => a.compareTo(b)); // Or use explicit collation
/// ```

// =========================================================================
// Shared helper: Widget ancestor walking
// =========================================================================

/// Result of searching for a widget ancestor in the AST.
enum _AncestorResult {
  /// Found the expected parent widget.
  found,

  /// Found a widget that breaks the expected relationship.
  wrongParent,

  /// Hit a boundary (method, variable, callback) -- cannot determine.
  indeterminate,

  /// Reached max depth or top of tree without finding anything.
  notFound,
}

/// Walks up the AST from [startNode] looking for a parent widget whose
/// constructor name is in [targetParents].
///
/// When [checkSuperTypes] is `true`, also matches parent widgets whose type
/// hierarchy includes any of [targetParents] (e.g. a custom widget that
/// extends `Stack` will match `{'Stack'}`).
///
/// When [treatCustomWidgetParentAsIndeterminate] is `true`, the first widget
/// constructor encountered on the way up is checked against the Flutter
/// framework allowlist. If it is a user-defined (custom) widget — which can
/// internally spread `child` / `children` into a `Stack`, `IndexedStack`,
/// `Wrap`, etc. — we cannot statically determine the runtime parent and
/// return [_AncestorResult.indeterminate] instead of continuing past it.
/// Flutter framework widgets (Column, Row, Container, ...) have predictable
/// child placement, so we keep walking past them.
///
/// Returns [_AncestorResult.found] if a target parent is found.
/// Returns [_AncestorResult.wrongParent] if a widget in [stopAt] is found
/// before any target parent.
/// Returns [_AncestorResult.indeterminate] at method/function/variable
/// boundaries where the widget may be used correctly at the call site.
_AncestorResult _findWidgetAncestor(
  AstNode startNode, {
  required Set<String> targetParents,
  Set<String> stopAt = const <String>{},
  bool checkSuperTypes = false,
  bool treatCustomWidgetParentAsIndeterminate = false,
  int maxDepth = 20,
}) {
  AstNode? current = startNode.parent;
  int depth = 0;
  bool passedThroughWidget = false;

  while (current != null && depth < maxDepth) {
    // Stop at variable declarations -- can't track where value is used.
    if (current is VariableDeclaration) return _AncestorResult.indeterminate;

    // Stop at assignments -- can't track where the variable ends up.
    if (current is AssignmentExpression) return _AncestorResult.indeterminate;

    // Trust return statements in helper methods (not build).
    if (current is ReturnStatement) {
      final method = current.thisOrAncestorOfType<MethodDeclaration>();
      if (method != null && method.name.lexeme != 'build') {
        return _AncestorResult.indeterminate;
      }
    }

    // Trust collection-building patterns (.generate, .map).
    if (current is MethodInvocation) {
      final name = current.methodName.name;
      if (name == 'generate' || name == 'map') {
        return _AncestorResult.indeterminate;
      }
    }

    // Trust callbacks in collection builders and named-parameter callbacks.
    if (current is FunctionExpression) {
      final feParent = current.parent;

      // Named-parameter callbacks (e.g. builder: (ctx) => Positioned(...)).
      // The callback output's placement depends on the call site, not this
      // widget, so we cannot determine the ancestor statically.
      if (feParent is NamedArgument) {
        return _AncestorResult.indeterminate;
      }

      // Positional args in .generate() / .map().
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

    // Check widget constructors.
    if (current is InstanceCreationExpression) {
      final String parentType = current.constructorName.type.name.lexeme;
      if (targetParents.contains(parentType)) return _AncestorResult.found;
      if (stopAt.contains(parentType)) return _AncestorResult.wrongParent;

      // Check if the parent widget is a subclass of any target. Must run
      // before the custom-widget check below, otherwise a custom subclass
      // of `Stack` (e.g. `Indexer` from `package:indexed`) would be
      // misclassified as a user widget and lose its `found` match.
      if (checkSuperTypes) {
        if (_isSubtypeOfAny(current.staticType, targetParents)) {
          return _AncestorResult.found;
        }
      }

      // FP guard: a user-defined widget can spread its `child` / `children`
      // parameter into a `Stack` (or any other layout) internally. The AST
      // walk has no visibility into the consumer's `build()` method, so we
      // cannot prove the runtime parent is or isn't `Stack`. Treat as
      // indeterminate when this is the FIRST widget ancestor (i.e. the
      // direct widget consumer of [startNode]). Subsequent ICs higher up
      // are grandparents and do not change the direct child-relationship,
      // so the check is gated on `!passedThroughWidget`.
      //
      // Failure mode this prevents: `FocusCard(backgroundLayers: [Positioned(...)])`
      // where `FocusCard` internally spreads `backgroundLayers` into a
      // `Stack`. The runtime parent IS `Stack`, but the ancestor walk
      // only sees `FocusCard` and used to return `notFound` -> false lint.
      if (treatCustomWidgetParentAsIndeterminate &&
          !passedThroughWidget &&
          _isCustomFlutterWidget(current)) {
        return _AncestorResult.indeterminate;
      }

      passedThroughWidget = true;
    }

    // Stop at method/function boundaries.
    if (current is MethodDeclaration) {
      if (current.name.lexeme != 'build') {
        return _AncestorResult.indeterminate;
      }
      // In build(): if no intermediate widget constructor was found, the
      // node is the root widget returned from this build method. Its
      // eventual parent depends on how the caller places this widget, so
      // we cannot determine correctness here.
      if (!passedThroughWidget) {
        return _AncestorResult.indeterminate;
      }
      break;
    }
    if (current is FunctionDeclaration) return _AncestorResult.indeterminate;

    current = current.parent;
    depth++;
  }

  return _AncestorResult.notFound;
}

/// Returns `true` when [type] is an [InterfaceType] whose supertype chain
/// contains a type whose name is in [targetNames].
bool _isSubtypeOfAny(DartType? type, Set<String> targetNames) {
  if (type is! InterfaceType) return false;
  for (final InterfaceType supertype in type.allSupertypes) {
    if (targetNames.contains(supertype.element.name)) return true;
  }

  return false;
}

/// Returns `true` if [node] constructs a `Widget` whose declaring library is
/// not part of the Flutter framework.
///
/// Used by [_findWidgetAncestor] to decide whether walking past a widget IC
/// is safe for child-relationship lints. Flutter framework widgets render
/// their `child` / `children` predictably (Column places children in a
/// row, Container wraps a single child, Padding insets one child, ...) so
/// the ancestor walk can confidently keep going. A user-defined widget,
/// by contrast, can wrap its parameter in arbitrary layouts inside its
/// own `build()` — including a hidden `Stack`, `IndexedStack`, or `Wrap`
/// that the static walk cannot see. Treating that boundary as indeterminate
/// is what lets `FocusCard(backgroundLayers: [Positioned(...)])` not lint
/// when `FocusCard` is the kind of card widget that internally spreads
/// `backgroundLayers` into a `Stack`.
///
/// The library URI check catches real Flutter code (`package:flutter/...`).
/// The `/flutter_mocks.dart` suffix covers this repo's example fixture
/// package — its mock widgets stand in for the real Flutter SDK and
/// should be classified the same way.
bool _isCustomFlutterWidget(InstanceCreationExpression node) {
  final DartType? type = node.staticType;
  if (type is! InterfaceType) return false;

  bool extendsWidget = type.element.name == 'Widget';
  if (!extendsWidget) {
    for (final InterfaceType supertype in type.allSupertypes) {
      if (supertype.element.name == 'Widget') {
        extendsWidget = true;
        break;
      }
    }
  }
  if (!extendsWidget) return false;

  final String libraryUri = type.element.library.identifier;

  // Flutter framework and dart: SDK libraries — predictable layout.
  if (libraryUri.startsWith('package:flutter/')) return false;
  if (libraryUri.startsWith('dart:')) return false;

  // Local mock package used by saropa_lints fixtures stands in for the
  // real Flutter SDK; treat as framework so test fixtures behave like
  // production Flutter code.
  if (libraryUri.endsWith('/flutter_mocks.dart')) return false;

  return true;
}

// =========================================================================
// Rule: avoid_table_cell_outside_table
// =========================================================================

/// Warns when `TableCell` is used outside of a `Table` widget.
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v4
///
/// `TableCell` is a `ParentDataWidget` that requires a `Table` parent
/// to provide the correct `TableCellParentData`. Using it elsewhere
/// causes a ParentData crash at runtime.
///
/// **BAD:**
/// ```dart
/// Column(children: [TableCell(child: Text('x'))]) // Crash!
/// ```
///
/// **GOOD:**
/// ```dart
/// Table(children: [TableRow(children: [TableCell(child: Text('x'))])])
/// ```
class AvoidTableCellOutsideTableRule extends SaropaLintRule {
  AvoidTableCellOutsideTableRule() : super(code: _code);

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
    'avoid_table_cell_outside_table',
    '[avoid_table_cell_outside_table] TableCell used outside of a '
        'Table widget. This causes a ParentData crash at runtime. {v4}',
    correctionMessage:
        'Place TableCell inside a TableRow within a Table widget.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'TableCell') return;

      final result = _findWidgetAncestor(
        node,
        targetParents: const <String>{'Table'},
      );

      if (result == _AncestorResult.found) return;
      if (result == _AncestorResult.indeterminate) return;
      reporter.atNode(node.constructorName, code);
    });
  }
}

// =========================================================================
// Rule: avoid_positioned_outside_stack
// =========================================================================

/// Warns when `Positioned` is used outside of a `Stack` widget.
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v5
///
/// `Positioned` is a `ParentDataWidget` that communicates position
/// coordinates to a `Stack` parent. Using it outside a `Stack` (or a
/// subclass of `Stack`) causes a ParentData crash at runtime.
///
/// Recognizes `Stack`, `IndexedStack`, and any custom widget that
/// extends `Stack` (e.g. `Indexer` from `package:indexed`).
///
/// **BAD:**
/// ```dart
/// Column(children: [Positioned(top: 10, child: Text('x'))]) // Crash!
/// ```
///
/// **GOOD:**
/// ```dart
/// Stack(children: [Positioned(top: 10, child: Text('x'))])
/// ```
class AvoidPositionedOutsideStackRule extends SaropaLintRule {
  AvoidPositionedOutsideStackRule() : super(code: _code);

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
    'avoid_positioned_outside_stack',
    '[avoid_positioned_outside_stack] Positioned widget used outside '
        'of a Stack. This causes a ParentData crash at runtime. {v5}',
    correctionMessage:
        'Place Positioned widgets only inside a Stack or Stack subclass.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _positionedTypes = <String>{
    'Positioned',
    'AnimatedPositioned',
    'PositionedDirectional',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_positionedTypes.contains(typeName)) return;

      final result = _findWidgetAncestor(
        node,
        targetParents: const <String>{'Stack', 'IndexedStack'},
        checkSuperTypes: true,
        // Custom widgets often spread `child` / `children` into an internal
        // `Stack` (e.g. card widgets with a `backgroundLayers` parameter).
        // The walk cannot see inside such widgets, so be conservative.
        treatCustomWidgetParentAsIndeterminate: true,
      );

      if (result == _AncestorResult.found) return;
      if (result == _AncestorResult.indeterminate) return;
      reporter.atNode(node.constructorName, code);
    });
  }
}

// =========================================================================
// Rule: require_baseline_text_baseline
// =========================================================================

/// Warns when `Row`, `Column`, or `Flex` uses `CrossAxisAlignment.baseline`
/// without a `textBaseline` argument.
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v2
///
/// **BAD:**
/// ```dart
/// Row(
///   crossAxisAlignment: CrossAxisAlignment.baseline,
///   children: [Text('a'), Text('b')],
/// )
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
///
/// **Quick fix available:** Inserts `textBaseline: TextBaseline.alphabetic`.
class RequireBaselineTextBaselineRule extends SaropaLintRule {
  RequireBaselineTextBaselineRule() : super(code: _code);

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
    'require_baseline_text_baseline',
    '[require_baseline_text_baseline] CrossAxisAlignment.baseline '
        'requires a textBaseline property. Omitting it causes an '
        'assertion failure at runtime. {v2}',
    correctionMessage:
        'Add textBaseline: TextBaseline.alphabetic (or .ideographic).',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _targetWidgets = <String>{'Row', 'Column', 'Flex'};

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddColumnTextBaselineFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_targetWidgets.contains(typeName)) return;

      bool hasBaseline = false;
      bool hasTextBaseline = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'crossAxisAlignment') {
            final String value = arg.argumentExpression.toSource();
            if (value.contains('baseline')) hasBaseline = true;
          }
          if (name == 'textBaseline') hasTextBaseline = true;
        }
      }

      if (hasBaseline && !hasTextBaseline) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

// =========================================================================
// Rule: avoid_unconstrained_dialog_column
// =========================================================================

/// Warns when a `Column` inside an `AlertDialog` or `SimpleDialog` is
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v2
///
/// missing `mainAxisSize: MainAxisSize.min`.
///
/// `Column` defaults to `MainAxisSize.max`, which tries to fill all
/// available vertical space. Inside a dialog, this pushes buttons
/// off-screen and causes overflow.
///
/// **BAD:**
/// ```dart
/// AlertDialog(
///   content: Column(children: [...]), // Overflows!
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// AlertDialog(
///   content: Column(
///     mainAxisSize: MainAxisSize.min,
///     children: [...],
///   ),
/// )
/// ```
///
/// **Quick fix available:** Inserts `mainAxisSize: MainAxisSize.min`.
class AvoidUnconstrainedDialogColumnRule extends SaropaLintRule {
  AvoidUnconstrainedDialogColumnRule() : super(code: _code);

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
    'avoid_unconstrained_dialog_column',
    '[avoid_unconstrained_dialog_column] Column inside a dialog '
        'without mainAxisSize: MainAxisSize.min can overflow and push '
        'buttons off-screen. {v2}',
    correctionMessage: 'Add mainAxisSize: MainAxisSize.min to the Column.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _dialogTypes = <String>{
    'AlertDialog',
    'SimpleDialog',
  };

  static final RegExp _minPattern = RegExp(r'\bmin\b');

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddMainAxisSizeMinFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Column') return;

      // Check if mainAxisSize: MainAxisSize.min is already set.
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'mainAxisSize') {
          if (_minPattern.hasMatch(arg.argumentExpression.toSource())) return;
        }
      }

      // Walk up to find dialog parent.
      final result = _findWidgetAncestor(node, targetParents: _dialogTypes);

      if (result == _AncestorResult.found) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

// =========================================================================
// Shared constant: widgets that provide bounded constraints to children
// =========================================================================

/// Widgets that constrain their child's size, preventing unbounded layout.
/// Shared by [AvoidUnboundedListviewInColumnRule] and
/// [AvoidTextfieldInRowRule].
const Set<String> _constraintWrappers = <String>{
  'Expanded',
  'Flexible',
  'SizedBox',
  'ConstrainedBox',
  'LimitedBox',
};

// =========================================================================
// Rule: avoid_unbounded_listview_in_column
// =========================================================================

/// Warns when `ListView`, `GridView`, or `CustomScrollView` is placed
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v3
///
/// inside a `Column` without being wrapped in `Expanded` or `Flexible`.
///
/// `Column` provides unbounded height to its children. Scrollable widgets
/// try to fill infinite height, causing an unbounded constraints crash.
///
/// **BAD:**
/// ```dart
/// Column(children: [Text('header'), ListView(...)]) // Crash!
/// ```
///
/// **GOOD:**
/// ```dart
/// Column(children: [Text('header'), Expanded(child: ListView(...))])
/// ```
class AvoidTextfieldInRowRule extends SaropaLintRule {
  AvoidTextfieldInRowRule() : super(code: _code);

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
    'avoid_textfield_in_row',
    '[avoid_textfield_in_row] TextField/TextFormField inside a Row '
        'without width constraints causes an unbounded width crash. {v3}',
    correctionMessage:
        'Wrap the TextField in Expanded, Flexible, or a fixed-width '
        'SizedBox.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _textFieldTypes = <String>{
    'TextField',
    'TextFormField',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_textFieldTypes.contains(typeName)) return;

      // Walk up checking for Row, skipping constraint wrappers.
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
          if (parentType == 'Row') {
            if (!wrappedInConstraint) {
              reporter.atNode(node.constructorName, code);
            }
            return;
          }
          // Stop at Column/Flex -- different axis, not our concern.
          if (parentType == 'Column' || parentType == 'Flex') return;
        }

        current = current.parent;
        depth++;
      }
    });
  }
}

// =========================================================================
// Rule: avoid_fixed_size_in_scaffold_body
// =========================================================================

/// Warns when a `Scaffold` body contains a `Column` with `TextField`
///
/// Since: v4.9.14 | Updated: v4.13.0 | Rule version: v2
///
/// descendants but no `SingleChildScrollView` wrapper.
///
/// When the keyboard appears, the `Scaffold` viewport shrinks. If the
/// body is a `Column` with text input fields and no scroll capability,
/// the content overflows (yellow/black stripe error).
///
/// **BAD:**
/// ```dart
/// Scaffold(body: Column(children: [TextField(), TextField()]))
/// ```
///
/// **GOOD:**
/// ```dart
/// Scaffold(body: SingleChildScrollView(child: Column(children: [...])))
/// ```
class AvoidFixedSizeInScaffoldBodyRule extends SaropaLintRule {
  AvoidFixedSizeInScaffoldBodyRule() : super(code: _code);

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
    'avoid_fixed_size_in_scaffold_body',
    '[avoid_fixed_size_in_scaffold_body] Scaffold body has a Column '
        'with text input fields but no ScrollView. The keyboard will '
        'cause overflow. {v2}',
    correctionMessage:
        'Wrap the Column in SingleChildScrollView to handle keyboard '
        'resize.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _textInputTypes = <String>{
    'TextField',
    'TextFormField',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Scaffold') return;

      // Find the 'body' argument.
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;
        if (arg.name.lexeme != 'body') continue;

        final Expression bodyExpr = arg.argumentExpression;
        if (bodyExpr is! InstanceCreationExpression) return;

        final String bodyType = bodyExpr.constructorName.type.name.lexeme;

        // If body is already wrapped in a scroll view, it's fine.
        if (bodyType == 'SingleChildScrollView') return;
        if (bodyType == 'CustomScrollView') return;
        if (bodyType == 'ListView') return;

        // Check if body is a Column containing text input fields.
        if (bodyType == 'Column' && _containsTextInput(bodyExpr)) {
          reporter.atNode(bodyExpr.constructorName, code);
        }
      }
    });
  }

  bool _containsTextInput(InstanceCreationExpression node) {
    final visitor = _TextInputFinder();
    node.visitChildren(visitor);
    return visitor.hasFound;
  }
}

class _TextInputFinder extends RecursiveAstVisitor<void> {
  bool hasFound = false;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (hasFound) return;
    final String typeName = node.constructorName.type.name.lexeme;
    if (AvoidFixedSizeInScaffoldBodyRule._textInputTypes.contains(typeName)) {
      hasFound = true;
      return;
    }
    super.visitInstanceCreationExpression(node);
  }
}
