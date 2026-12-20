// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Accessibility lint rules for Flutter applications.
///
/// These rules help ensure your app is usable by people with disabilities,
/// including those using screen readers, switch controls, or other
/// assistive technologies.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../early_exit_guard_utils.dart';
import '../../element_identifier_utils.dart';
import '../../flutter_widget_utils.dart';
import '../../same_unit_declaration_utils.dart';
import '../../saropa_lint_rule.dart';
import '../../widget_ancestor_utils.dart';
import '../../fixes/accessibility/increase_animation_duration_fix.dart';
import '../../fixes/accessibility/unwrap_redundant_semantics_fix.dart';

/// Warns when IconButton is used without a tooltip for accessibility.
///
/// Since: v4.10.0 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: prefer_action_button_tooltip
///
/// IconButtons without tooltips are not accessible to screen readers.
/// The tooltip provides the accessible label that screen readers announce.
///
/// **BAD:**
/// ```dart
/// IconButton(
///   icon: Icon(Icons.add),
///   onPressed: () {},
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// IconButton(
///   icon: Icon(Icons.add),
///   onPressed: () {},
///   tooltip: 'Add item',
/// )
/// ```
class AvoidIconButtonsWithoutTooltipRule extends SaropaLintRule {
  AvoidIconButtonsWithoutTooltipRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_icon_buttons_without_tooltip',
    '[avoid_icon_buttons_without_tooltip] This IconButton does not provide a tooltip, making it inaccessible to screen readers and users with visual impairments. Without a tooltip, users cannot understand the button’s purpose, which reduces usability and fails accessibility standards. Tooltips are essential for describing the action of icon-only buttons. {v5}',
    correctionMessage:
        "Always provide a tooltip for every IconButton, describing its action clearly (e.g., tooltip: 'Open settings'). Audit your codebase for IconButton usage and add tooltips where missing. Refer to Flutter accessibility documentation for best practices on labeling interactive elements.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'IconButton') return;

      final bool hasTooltip = node.argumentList.arguments.any((Argument arg) {
        if (arg is NamedArgument) {
          return arg.name.lexeme == 'tooltip';
        }
        return false;
      });

      if (!hasTooltip) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when touch targets are potentially too small for accessibility.
///
/// Since: v0.1.4 | Updated: v13.11.3 | Rule version: v6
///
/// WCAG 2.1 recommends touch targets be at least 44x44 CSS pixels.
/// Material Design recommends 48x48 dp minimum.
///
/// This rule checks for explicit small sizes on interactive widgets.
/// The check distinguishes icon-sized targets (IconButton, Checkbox,
/// Radio, Switch, TextButton, ElevatedButton, OutlinedButton) from
/// region recognizers (GestureDetector, InkWell, InkResponse): icon-
/// sized targets flag on EITHER axis being small, but region recognizers
/// require BOTH axes small so wide-band pills (full-width x 38 px) wrapping
/// a dismiss-on-tap GestureDetector via Positioned.fill do not false-fire.
///
/// **BAD:**
/// ```dart
/// SizedBox(
///   width: 24,
///   height: 24,
///   child: IconButton(...),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// SizedBox(
///   width: 48,
///   height: 48,
///   child: IconButton(...),
/// )
/// ```
class AvoidSmallTouchTargetsRule extends SaropaLintRule {
  AvoidSmallTouchTargetsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_small_touch_targets',
    '[avoid_small_touch_targets] Touch target under 44px violates WCAG 2.5.5 (Target Size). Users with motor impairments, tremors, or limited dexterity will struggle to tap accurately, causing frustration and excluding them from core functionality. The minimum recommended touch target size is 48x48 logical pixels to ensure reliable interaction across all ability levels. {v6}',
    correctionMessage:
        'Wrap the interactive element in a SizedBox(width: 48, height: 48) or set MaterialTapTargetSize.padded to ensure the touch area meets the 48px minimum.',
    severity: DiagnosticSeverity.INFO,
  );

  static const double _minTouchTarget = 44.0;

  // Icon-sized targets: the visual size IS the hit area, so squeezing
  // EITHER axis below 44 px makes the tap unreliable. Example:
  // SizedBox(height: 32, child: IconButton(...)) — width may be wide
  // via parent layout, but the icon's hit patch is icon-sized and
  // gets clipped vertically.
  static const Set<String> _iconSizedTargets = <String>{
    'IconButton',
    'TextButton',
    'ElevatedButton',
    'OutlinedButton',
    'Checkbox',
    'Radio',
    'Switch',
  };

  // Region recognizers: cover whatever their child / Positioned.fill
  // lays out to. A wide-band pill (full-width x 38 px) wrapped around
  // a GestureDetector for dismiss-on-tap is hit-reliable, so only flag
  // when BOTH axes are explicitly small. See
  // bugs/avoid_small_touch_targets_false_positive_wide_axis_pill_overlay.md.
  static const Set<String> _regionRecognizers = <String>{
    'GestureDetector',
    'InkWell',
    'InkResponse',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'SizedBox' && constructorName != 'Container') {
        return;
      }

      final _InteractiveDescendants descendants = _classifyDescendants(node);
      if (!descendants.hasAny) return;

      double? width;
      double? height;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'width' || name == 'height') {
            final double? value = _extractNumericValue(arg.argumentExpression);
            if (name == 'width') {
              width = value;
            } else {
              height = value;
            }
          }
        }
      }

      final bool widthSmall = width != null && width < _minTouchTarget;
      final bool heightSmall = height != null && height < _minTouchTarget;

      // Icon-sized: ANY explicit small axis is a real tap concern.
      // Region recognizer: require BOTH axes small — a one-axis-small,
      // other-axis-wide-or-unspecified shape is the wide pill / list-row
      // tap pattern and is hit-reliable.
      final bool shouldReport =
          (descendants.hasIconSized && (widthSmall || heightSmall)) ||
          (descendants.hasRegionRecognizer && widthSmall && heightSmall);

      if (shouldReport) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  _InteractiveDescendants _classifyDescendants(
    InstanceCreationExpression node,
  ) {
    final _InteractiveDescendants result = _InteractiveDescendants();
    node.visitChildren(
      _InteractiveWidgetVisitor((String name) {
        if (_iconSizedTargets.contains(name)) {
          result.hasIconSized = true;
        } else if (_regionRecognizers.contains(name)) {
          result.hasRegionRecognizer = true;
        }
      }),
    );
    return result;
  }

  double? _extractNumericValue(Expression expr) {
    if (expr is IntegerLiteral) {
      return expr.value?.toDouble();
    } else if (expr is DoubleLiteral) {
      return expr.value;
    }
    return null;
  }
}

class _InteractiveDescendants {
  bool hasIconSized = false;
  bool hasRegionRecognizer = false;
  bool get hasAny => hasIconSized || hasRegionRecognizer;
}

class _InteractiveWidgetVisitor extends RecursiveAstVisitor<void> {
  _InteractiveWidgetVisitor(this.onFound);

  final void Function(String) onFound;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String? name = node.constructorName.type.element?.name;
    if (name != null) {
      onFound(name);
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when ExcludeSemantics is used without a comment explaining why.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// ExcludeSemantics removes content from the accessibility tree.
/// This should be intentional and documented.
///
/// **BAD:**
/// ```dart
/// ExcludeSemantics(
///   child: DecorativeImage(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// // Decorative image, no semantic meaning
/// ExcludeSemantics(
///   child: DecorativeImage(),
/// )
/// ```
class RequireExcludeSemanticsJustificationRule extends SaropaLintRule {
  RequireExcludeSemanticsJustificationRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_exclude_semantics_justification',
    '[require_exclude_semantics_justification] ExcludeSemantics without '
        'justification makes accessibility audits harder to pass. {v5}',
    correctionMessage:
        'Add a comment above ExcludeSemantics explaining the rationale.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'ExcludeSemantics') return;

      // Check for preceding comment
      final AstNode? parent = node.parent;
      if (parent == null) {
        reporter.atNode(node.constructorName, code);
        return;
      }

      // Look for comments in the compilation unit
      final CompilationUnit? unit = node
          .thisOrAncestorOfType<CompilationUnit>();
      if (unit == null) {
        reporter.atNode(node.constructorName, code);
        return;
      }

      final int nodeOffset = node.offset;
      bool hasComment = false;

      // Check if there's a comment within 200 characters before this node
      for (final Token? token in _getPrecedingTokens(node)) {
        if (token == null) break;
        if (nodeOffset - token.offset > 200) break;

        Token? comment = token.precedingComments;
        while (comment != null) {
          if (nodeOffset - comment.offset < 200) {
            hasComment = true;
            break;
          }
          comment = comment.next;
        }
        if (hasComment) break;
      }

      if (!hasComment) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  Iterable<Token?> _getPrecedingTokens(AstNode node) sync* {
    Token? token = node.beginToken.previous;
    for (int i = 0; i < 5 && token != null; i++) {
      yield token;
      token = token.previous;
    }
  }
}

/// Warns when using color alone to convey information.
///
/// Since: v0.1.4 | Updated: v14.0.8 | Rule version: v7
///
/// Suppresses two correct patterns the v6 detector mis-flagged: a sibling
/// Text/Icon that reacts to the same state (non-color cue present), and a color
/// that toggles to `Colors.transparent` (a show/hide presence cue, not a hue).
///
/// Users with color blindness may not be able to distinguish colors.
/// Always provide an additional indicator (icon, text, pattern).
///
/// This rule checks for color-only status indicators.
///
/// **BAD:**
/// ```dart
/// Container(
///   color: isError ? Colors.red : Colors.green,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Row(
///   children: [
///     Icon(isError ? Icons.error : Icons.check),
///     Container(color: isError ? Colors.red : Colors.green),
///   ],
/// )
/// ```
class AvoidColorOnlyIndicatorsRule extends SaropaLintRule {
  AvoidColorOnlyIndicatorsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_color_only_indicators',
    '[avoid_color_only_indicators] Color-only status indicator fails for approximately 8% of men and 0.5% of women who have color vision deficiency and cannot distinguish red from green, making the UI completely inaccessible to colorblind users. Relying solely on color to convey meaning violates WCAG 1.4.1 (Use of Color), which requires a secondary visual cue such as an icon, text label, or pattern to communicate status information. {v7}',
    correctionMessage:
        'Add a secondary visual cue alongside the color, such as Icon(isError ? Icons.error : Icons.check), a text label, or a distinct shape to convey status.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'Container') return;

      // Only a Container whose color is chosen by a conditional is a candidate
      // status indicator; a constant color carries no state to mis-convey.
      final NamedArgument? colorArg = _conditionalColorArg(node);
      if (colorArg == null) return;

      // Treat as a status indicator only when the Container carries nothing but
      // color/size/child/key. A richer Container is decoration handled elsewhere.
      if (!_hasOnlyColorAndChild(node)) return;

      final ConditionalExpression condition =
          colorArg.argumentExpression as ConditionalExpression;

      // A bar whose color toggles to Colors.transparent in one branch is a
      // show/hide presence cue (active-tab underline, selection underbar), not a
      // red-vs-green status hue. WCAG 1.4.1 is about telling two VISIBLE states
      // apart by color; a transparent branch hides the element entirely, so a
      // colorblind user has nothing to disambiguate.
      if (_togglesTransparency(condition)) return;

      // A status indicator is "color-only" relative to the whole control, not to
      // one Container. When a sibling Text/Icon reacts to the SAME state (bold
      // weight, distinct glyph), the active state already has a non-color cue and
      // WCAG 1.4.1 is satisfied — this is the rule's own documented GOOD example
      // (Row with a conditional Icon next to the colored Container).
      if (_hasSiblingNonColorCue(node, condition.condition)) return;

      reporter.atNode(colorArg);
    });
  }

  /// Returns the `color:` argument when it is set by a [ConditionalExpression],
  /// or null when there is no such argument.
  NamedArgument? _conditionalColorArg(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument &&
          arg.name.lexeme == 'color' &&
          arg.argumentExpression is ConditionalExpression) {
        return arg;
      }
    }
    return null;
  }

  /// True when every named argument is one of color/child/key/width/height —
  /// the shape of a bare status swatch rather than a decorated Container.
  bool _hasOnlyColorAndChild(InstanceCreationExpression node) {
    return node.argumentList.arguments.whereType<NamedArgument>().every((
      NamedArgument na,
    ) {
      final String name = na.name.lexeme;
      return name == 'color' ||
          name == 'child' ||
          name == 'key' ||
          name == 'width' ||
          name == 'height';
    });
  }

  /// True when either branch resolves to `Colors.transparent` (a presence
  /// toggle), including opacity-adjusted chains like
  /// `Colors.transparent.withOpacity(0.3)`.
  bool _togglesTransparency(ConditionalExpression condition) {
    return _isTransparentColor(condition.thenExpression) ||
        _isTransparentColor(condition.elseExpression);
  }

  bool _isTransparentColor(Expression expression) {
    // Unwrap method chains (withOpacity/withValues/withAlpha) to the base color.
    Expression base = expression;
    while (base is MethodInvocation && base.target != null) {
      base = base.target!;
    }
    if (base is PrefixedIdentifier) {
      return base.prefix.name == 'Colors' &&
          base.identifier.name == 'transparent';
    }
    if (base is PropertyAccess) {
      final Expression? target = base.target;
      return base.propertyName.name == 'transparent' &&
          target is SimpleIdentifier &&
          target.name == 'Colors';
    }
    return false;
  }

  /// True when a sibling widget in the same `children` list conveys the same
  /// state by a non-color means. Matches a Text/Icon-family widget that
  /// references one of the identifiers used in the Container's color condition,
  /// so an unrelated conditional elsewhere does not mask a genuine issue.
  bool _hasSiblingNonColorCue(
    InstanceCreationExpression container,
    Expression conditionExpression,
  ) {
    final ListLiteral? siblings = _enclosingChildrenList(container);
    if (siblings == null) return false;

    final _IdentifierCollector conditionIds = _IdentifierCollector();
    conditionExpression.accept(conditionIds);
    if (conditionIds.names.isEmpty) return false;

    for (final CollectionElement element in siblings.elements) {
      if (identical(element, container)) continue;
      final _SiblingCueVisitor visitor = _SiblingCueVisitor(conditionIds.names);
      element.accept(visitor);
      if (visitor.hasCue) return true;
    }
    return false;
  }

  /// Walks up to the `children` list literal that directly holds [container].
  /// Stops at the first enclosing widget so we never cross into a different
  /// widget's argument list.
  ListLiteral? _enclosingChildrenList(InstanceCreationExpression container) {
    AstNode? current = container.parent;
    while (current != null) {
      if (current is ListLiteral) return current;
      if (current is InstanceCreationExpression) return null;
      current = current.parent;
    }
    return null;
  }
}

/// Collects the names of every [SimpleIdentifier] in a subtree, used to compare
/// the state driving a color condition against the state a sibling cue reacts to.
class _IdentifierCollector extends RecursiveAstVisitor<void> {
  final Set<String> names = <String>{};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    names.add(node.name);
    super.visitSimpleIdentifier(node);
  }
}

/// Searches a sibling subtree for a Text/Icon-family widget that reacts to the
/// same state as the colored Container — a non-color cue (bold weight, distinct
/// glyph) that satisfies WCAG 1.4.1 for the control as a whole.
class _SiblingCueVisitor extends RecursiveAstVisitor<void> {
  _SiblingCueVisitor(this._conditionNames);

  final Set<String> _conditionNames;
  bool hasCue = false;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (hasCue) return;

    final String? name = node.constructorName.type.element?.name;
    // Text/Icon families (Flutter's Text/RichText/Icon/ImageIcon and project
    // Common* wrappers) carry weight/shape state distinct from color.
    if (name != null && (name.contains('Text') || name.contains('Icon'))) {
      final _IdentifierCollector cueIds = _IdentifierCollector();
      node.argumentList.accept(cueIds);
      if (cueIds.names.intersection(_conditionNames).isNotEmpty) {
        hasCue = true;
        return;
      }
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when fixed-height Container or SizedBox contains Text, risking overflow at large text scale.
///
/// WCAG 2.1 (Resize Text) and store guidelines expect text to scale. A literal
/// `height` on `Container` or `SizedBox` that wraps [Text] can clip or overflow
/// when the user increases system font scale. This rule flags such constructors
/// so teams can switch to `BoxConstraints.minHeight`, padding, or flexible layout.
///
/// **Limitation:** Only inspects the direct `child` chain for [Text]; `Column`
/// with `children` containing [Text] is not recursed (reduces false positives).
///
/// Since: ROADMAP §5.43 Accessibility Advanced | Rule version: v1
class RequireTextScaleFactorAwarenessRule extends SaropaLintRule {
  RequireTextScaleFactorAwarenessRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_text_scale_factor_awareness',
    '[require_text_scale_factor_awareness] Fixed-height container with Text child may clip or overflow when users increase text scale. Use flexible layout or minHeight instead. {v1}',
    correctionMessage:
        'Use constraints: BoxConstraints(minHeight: n), padding, or remove fixed height so text can scale.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? name = node.constructorName.type.element?.name;
      if (name != 'Container' && name != 'SizedBox') return;

      double? height;
      Expression? childArg;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          if (arg.name.lexeme == 'height') {
            final Expression expr = arg.argumentExpression;
            if (expr is IntegerLiteral) {
              height = expr.value?.toDouble();
            } else if (expr is DoubleLiteral) {
              height = expr.value;
            }
          } else if (arg.name.lexeme == 'child') {
            childArg = arg.argumentExpression;
          }
        }
      }
      if (height == null || childArg == null) return;
      if (!_hasTextDescendant(childArg)) return;
      reporter.atNode(node.constructorName, _code);
    });
  }

  bool _hasTextDescendant(Expression node) {
    if (node is InstanceCreationExpression) {
      final String? name = node.constructorName.type.element?.name;
      if (name == 'Text') return true;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'child') {
          if (_hasTextDescendant(arg.argumentExpression)) return true;
        }
      }
    }
    return false;
  }
}

/// Warns when GestureDetector is used without keyboard accessibility.
///
/// Since: v0.1.4 | Updated: v17.15.1 | Rule version: v7
///
/// Touch gestures like tap, long press, etc. need keyboard equivalents
/// for users who cannot use touch input.
///
/// **BAD:**
/// ```dart
/// GestureDetector(
///   onTap: () => doSomething(),
///   child: MyWidget(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Focus(
///   onKeyEvent: (node, event) {
///     if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.enter) {
///       doSomething();
///       return KeyEventResult.handled;
///     }
///     return KeyEventResult.ignored;
///   },
///   child: GestureDetector(
///     onTap: () => doSomething(),
///     child: MyWidget(),
///   ),
/// )
/// ```
class AvoidGestureOnlyInteractionsRule extends SaropaLintRule {
  AvoidGestureOnlyInteractionsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_gesture_only_interactions',
    '[avoid_gesture_only_interactions] GestureDetector is used without providing keyboard or accessibility support, making the interaction inaccessible to users with motor disabilities or those relying on switch control. This excludes users who cannot use touch input and fails to meet accessibility standards for interactive elements. {v7}',
    correctionMessage:
        'Wrap GestureDetector with Focus and provide onKeyEvent handlers, or use InkWell, ElevatedButton, or other accessible widgets that support keyboard and assistive technologies. Audit your codebase for GestureDetector usage and refactor to ensure all interactions are accessible. See Flutter accessibility documentation for guidance.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'GestureDetector') return;

      // FP fix: a detector whose callbacks are all empty only swallows
      // pointer events; there is no action for a keyboard user to reach.
      if (isTapAbsorberOnly(node.argumentList)) return;

      // Check if inside a Focus, FocusableActionDetector, or Shortcuts widget
      AstNode? current = node.parent;
      bool hasKeyboardSupport = false;

      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String? parentName = current.constructorName.type.element?.name;
          if (parentName == 'Focus' ||
              parentName == 'FocusableActionDetector' ||
              parentName == 'Shortcuts' ||
              parentName == 'Actions') {
            hasKeyboardSupport = true;
            break;
          }
        }
        current = current.parent;
      }

      // FP fix: an ancestor Semantics that supplies onTap/onLongPress already
      // exposes the action to assistive tech (the GestureDetector is then only
      // a pointer hit-box, often wrapped in ExcludeSemantics), and an opaque
      // SizedBox/ColoredBox hit region has no visible child to focus.
      // The Semantics may also wrap a local that holds the detector, which a
      // parent-chain walk alone cannot see.
      if (!hasKeyboardSupport &&
          (_hasSemanticsActionAncestor(node) ||
              // The walk resumes at each read of the local with the layers
              // already crossed inside its initializer.
              _isWrappedThroughLocals(
                node,
                (AstNode read, int layers) =>
                    _hasSemanticsActionAncestor(read, initialLayers: layers),
              ) ||
              _isInvisibleHitRegion(node))) {
        return;
      }

      if (!hasKeyboardSupport) {
        // Check if GestureDetector has interactive callbacks
        final bool hasInteractiveCallback = node.argumentList.arguments.any((
          Argument arg,
        ) {
          if (arg is NamedArgument) {
            final String name = arg.name.lexeme;
            return name == 'onTap' ||
                name == 'onDoubleTap' ||
                name == 'onLongPress';
          }
          return false;
        });

        if (hasInteractiveCallback) {
          reporter.atNode(node.constructorName, code);
        }
      }
    });
  }

  /// Widgets that start a new page/route/overlay. A `Semantics` above one of
  /// these describes the whole screen, never the detector underneath, so the
  /// ancestor walk must stop here.
  static const Set<String> _pageBoundaryWidgets = <String>{
    'Scaffold',
    'CupertinoPageScaffold',
    'MaterialApp',
    'CupertinoApp',
    'WidgetsApp',
    'Navigator',
    'Dialog',
    'AlertDialog',
    'SimpleDialog',
    'BottomSheet',
    'Overlay',
  };

  /// Max widget layers allowed between the detector and an accepted
  /// `Semantics` (e.g. Semantics > ExcludeSemantics > Padding > Detector;
  /// a non-matching Semantics in between counts as a layer too).
  /// Beyond that the Semantics is describing a larger region, not this hit
  /// target, so it must not silence the rule.
  static const int _maxSemanticsAncestorLayers = 3;

  /// True when a NEAR ancestor `Semantics` declares a real `onTap` or
  /// `onLongPress`.
  /// WHY: that Semantics node is the accessible action; the detector below it
  /// only handles pointer input, so flagging it is a false positive.
  /// Bounded walk: stops at a page boundary ([_pageBoundaryWidgets]), at a
  /// builder closure (a `FunctionExpression`: the Semantics above a list does
  /// not describe each generated row), and after
  /// [_maxSemanticsAncestorLayers] intervening widgets, so a Semantics that
  /// wraps a whole page cannot excuse every detector inside it.
  static bool _hasSemanticsActionAncestor(
    AstNode start, {
    // Which `Semantics` actions count; narrowed by callers that must match a
    // specific gesture.
    Set<String> actions = const <String>{'onTap', 'onLongPress'},
    // Layers already crossed below [start], when the walk resumes at a read
    // of a local that holds the widget.
    int initialLayers = 0,
  }) {
    AstNode? current = start.parent;
    int layers = initialLayers;
    while (current != null) {
      if (current is FunctionExpression) return false;
      if (current is InstanceCreationExpression) {
        // Too many widget layers already crossed: any Semantics further up
        // describes a larger region than this hit target.
        if (layers > _maxSemanticsAncestorLayers) return false;
        final String? name = current.constructorName.type.element?.name;
        if (name == 'Semantics') {
          if (_declaresRealAction(current, actions)) return true;
        } else if (name != null && _pageBoundaryWidgets.contains(name)) {
          return false;
        }
        layers++;
      }
      current = current.parent;
    }
    return false;
  }

  /// True when [semantics] passes a non-null callback named in [actions].
  /// WHY: `onTap: null` is the explicit "no action" spelling (often behind a
  /// disabled-state ternary's literal branch) and exposes nothing to
  /// assistive tech, so it must not count as the accessible action.
  static bool _declaresRealAction(
    InstanceCreationExpression semantics,
    Set<String> actions,
  ) {
    for (final Argument arg in semantics.argumentList.arguments) {
      if (arg is! NamedArgument) continue;
      final String name = arg.name.lexeme;
      if (actions.contains(name) && arg.argumentExpression is! NullLiteral) {
        return true;
      }
    }
    return false;
  }

  /// True when the detector is `behavior: HitTestBehavior.opaque` over a
  /// `SizedBox`/`ColoredBox` child: an invisible hit area with nothing to
  /// focus, ripple or hover, so keyboard support cannot be attached to it.
  static bool _isInvisibleHitRegion(InstanceCreationExpression node) {
    bool opaque = false;
    bool boxChild = false;
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is! NamedArgument) continue;
      final String name = arg.name.lexeme;
      final Expression value = arg.argumentExpression;
      if (name == 'behavior') {
        opaque = value.toSource().endsWith('HitTestBehavior.opaque');
      } else if (name == 'child' && value is InstanceCreationExpression) {
        final String? childName = value.constructorName.type.element?.name;
        boxChild = childName == 'SizedBox' || childName == 'ColoredBox';
      }
    }
    return opaque && boxChild;
  }
}

/// True when the widget built by [value] is stored in a local variable and
/// every read of that local is accepted by [wraps], either directly or after
/// flowing on into further locals.
///
/// Why: widget code often builds a detector into `final detector = ...` and
/// returns `Semantics(child: detector)`. The wrapper is then not a syntactic
/// ancestor of the detector, so both semantics rules reported it. Requiring
/// EVERY read to be wrapped keeps the report when any path shows the bare
/// widget.
///
/// [wraps] receives each read plus the widget layers already crossed between
/// the original widget and that read, so a bounded ancestor walk can continue
/// counting from where the initializer left off.
///
/// Bug fix: the layers inside the initializer (and any page boundary there)
/// used to be forgotten at the local, so
/// `final page = Scaffold(body: Column(children: [detector]));
/// return Semantics(onTap: a, child: page);` was treated as if the Semantics
/// wrapped the detector directly.
bool _isWrappedThroughLocals(
  AstNode value,
  bool Function(AstNode read, int layers) wraps, [
  // Locals on the current path; stops `a = wrap(b); b = wrap(a)` recursion.
  Set<Element>? path,
  // Widget layers crossed before [value] (from earlier locals on the path).
  int layersBefore = 0,
]) {
  final VariableDeclaration? local = _localHolding(value);
  final Element? element = local?.declaredFragment?.element;
  // No element (unresolved run) or not stored in a local: nothing to follow.
  if (local == null || element == null) return false;
  final int? inside = _layersInsideInitializer(value);
  // A page boundary inside the initializer: no Semantics above the local
  // describes this widget.
  if (inside == null) return false;
  final int layers = layersBefore + inside;
  final Set<Element> seen = path ?? <Element>{};
  if (!seen.add(element)) return false;
  final _LocalReadCollector collector = _LocalReadCollector(element);
  local.thisOrAncestorOfType<FunctionBody>()?.accept(collector);
  final bool wrapped =
      collector.reads.isNotEmpty &&
      collector.reads.every(
        (SimpleIdentifier read) =>
            wraps(read, layers) ||
            _isWrappedThroughLocals(read, wraps, seen, layers),
      );
  // Backtrack: two reads may legitimately flow into the same later local.
  seen.remove(element);
  return wrapped;
}

/// Widget layers between [value] and the root of the local initializer that
/// holds it, or null when one of them is a page boundary
/// ([AvoidGestureOnlyInteractionsRule._pageBoundaryWidgets]).
///
/// Why: these layers sit between the widget and any Semantics that wraps the
/// local, exactly as they would if the initializer were written inline.
int? _layersInsideInitializer(AstNode value) {
  int layers = 0;
  for (
    AstNode? current = value.parent;
    current != null && current is! VariableDeclaration;
    current = current.parent
  ) {
    if (current is! InstanceCreationExpression) continue;
    final String? name = current.constructorName.type.element?.name;
    if (name != null &&
        AvoidGestureOnlyInteractionsRule._pageBoundaryWidgets.contains(name)) {
      return null;
    }
    layers++;
  }
  return layers;
}

/// The local variable whose initializer contains [value], or null. The climb
/// stays inside expressions: a closure or any other statement means the value
/// is not simply being stored.
VariableDeclaration? _localHolding(AstNode value) {
  AstNode? current = value.parent;
  while (current != null) {
    if (current is VariableDeclaration) {
      // Fields and top-level variables can be read from anywhere.
      return current.parent?.parent is VariableDeclarationStatement
          ? current
          : null;
    }
    if (current is FunctionExpression || current is Statement) return null;
    current = current.parent;
  }
  return null;
}

/// Collects the identifiers that refer to one local variable.
class _LocalReadCollector extends RecursiveAstVisitor<void> {
  _LocalReadCollector(this.element);

  final Element element;
  final List<SimpleIdentifier> reads = <SimpleIdentifier>[];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element == element) reads.add(node);
  }
}

/// Warns when Semantics widget is missing the label property.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Interactive elements need semantic labels for screen readers.
///
/// **BAD:**
/// ```dart
/// Semantics(
///   button: true,
///   child: MyCustomButton(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Semantics(
///   button: true,
///   label: 'Submit form',
///   child: MyCustomButton(),
/// )
/// ```
class RequireSemanticsLabelRule extends SaropaLintRule {
  RequireSemanticsLabelRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_semantics_label',
    '[require_semantics_label] This Semantics child element with a button, link, or other interactive role is missing a label, making it inaccessible to screen readers. Without a label, users cannot understand the purpose of the interactive element, which reduces usability and fails accessibility standards. Labels are essential for describing the action or purpose of interactive elements in the widget tree. {v5}',
    correctionMessage:
        "Always provide a descriptive label for Semantics child elements with interactive roles (e.g., label: 'Submit form'). Audit your build methods for Semantics usage and add labels where missing. Refer to Flutter accessibility documentation for labeling interactive elements.",
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _interactiveProperties = <String>{
    'button',
    'link',
    'slider',
    'textField',
    'toggled',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'Semantics') return;

      bool hasLabel = false;
      bool isInteractive = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'label') {
            hasLabel = true;
          }
          if (_interactiveProperties.contains(name)) {
            // Check if the value is true
            final expr = arg.argumentExpression;
            if (expr is BooleanLiteral && expr.value) {
              isInteractive = true;
            }
          }
        }
      }

      if (isInteractive && !hasLabel) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when MergeSemantics might hide important information.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// MergeSemantics combines all descendant semantics into one node.
/// This can hide important information from screen reader users.
///
/// **BAD:**
/// ```dart
/// MergeSemantics(
///   child: Column(
///     children: [
///       Text('Price:'),
///       Text('\$99.99'),
///       ElevatedButton(onPressed: () {}, child: Text('Buy')),
///     ],
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Column(
///   children: [
///     MergeSemantics(
///       child: Row(children: [Text('Price:'), Text('\$99.99')]),
///     ),
///     ElevatedButton(onPressed: () {}, child: Text('Buy')),
///   ],
/// )
/// ```
class AvoidMergedSemanticsHidingInfoRule extends SaropaLintRule {
  AvoidMergedSemanticsHidingInfoRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_merged_semantics_hiding_info',
    '[avoid_merged_semantics_hiding_info] MergeSemantics hides interactive '
        'elements from screen readers, making buttons/inputs unusable. {v5}',
    correctionMessage:
        'Move interactive widgets outside MergeSemantics, or wrap only related text content.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _interactiveWidgets = <String>{
    'ElevatedButton',
    'TextButton',
    'OutlinedButton',
    'IconButton',
    'FloatingActionButton',
    'TextField',
    'TextFormField',
    'Checkbox',
    'Radio',
    'Switch',
    'Slider',
    'DropdownButton',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'MergeSemantics') return;

      // Check if it contains interactive widgets
      int interactiveCount = 0;
      node.visitChildren(
        _InteractiveCountVisitor((String name) {
          if (_interactiveWidgets.contains(name)) {
            interactiveCount++;
          }
        }),
      );

      // If MergeSemantics contains interactive widgets, warn
      if (interactiveCount > 0) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

class _InteractiveCountVisitor extends RecursiveAstVisitor<void> {
  _InteractiveCountVisitor(this.onFound);

  final void Function(String) onFound;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String? name = node.constructorName.type.element?.name;
    if (name != null) {
      onFound(name);
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when dynamic content doesn't use live region semantics.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Screen readers need to be notified when content changes dynamically.
/// Use Semantics with liveRegion: true for important updates.
///
/// **BAD:**
/// ```dart
/// Text(errorMessage) // Error message that changes dynamically
/// ```
///
/// **GOOD:**
/// ```dart
/// Semantics(
///   liveRegion: true,
///   child: Text(errorMessage),
/// )
/// ```
class RequireLiveRegionRule extends SaropaLintRule {
  RequireLiveRegionRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_live_region',
    '[require_live_region] Dynamic content that changes (such as error messages, notifications, or status updates) should use Semantics with liveRegion enabled. Without liveRegion, screen readers will not announce updates, leaving users unaware of important changes. This is critical for accessibility in apps with real-time or changing content. {v5}',
    correctionMessage:
        'Wrap dynamic content with Semantics(liveRegion: true) to ensure screen readers announce changes. Audit your codebase for dynamic UI updates and add liveRegion where appropriate. Refer to Flutter accessibility documentation for best practices on live regions and dynamic content.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _dynamicIndicators = <String>{
    'error',
    'warning',
    'alert',
    'notification',
    'message',
    'status',
    'loading',
    'progress',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'Text') return;

      // Check if the text content suggests dynamic content
      final Expression? textArg =
          node.argumentList.arguments.firstOrNull?.argumentExpression;
      if (textArg == null) return;

      String? variableName;
      if (textArg is SimpleIdentifier) {
        variableName = textArg.name.toLowerCase();
      } else if (textArg is PrefixedIdentifier) {
        variableName = textArg.identifier.name.toLowerCase();
      }

      if (variableName == null) return;
      final String name = variableName;

      final bool suggestsDynamic = _dynamicIndicators.any(
        (String indicator) => name.contains(indicator),
      );

      if (!suggestsDynamic) return;

      // Check if already wrapped in Semantics with liveRegion
      AstNode? current = node.parent;
      bool hasLiveRegion = false;

      while (current != null && !hasLiveRegion) {
        if (current is InstanceCreationExpression) {
          final String? parentName = current.constructorName.type.element?.name;
          if (parentName == 'Semantics') {
            hasLiveRegion = current.argumentList.arguments.any((Argument arg) {
              if (arg is NamedArgument && arg.name.lexeme == 'liveRegion') {
                final expr = arg.argumentExpression;
                if (expr is BooleanLiteral) return expr.value;
              }
              return false;
            });
            break;
          }
        }
        current = current.parent;
      }

      if (!hasLiveRegion) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when section headers don't have heading semantics.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Screen reader users rely on heading semantics to navigate content.
/// Use Semantics with header: true for section titles.
///
/// **BAD:**
/// ```dart
/// Text(
///   'Settings',
///   style: Theme.of(context).textTheme.headlineMedium,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Semantics(
///   header: true,
///   child: Text(
///     'Settings',
///     style: Theme.of(context).textTheme.headlineMedium,
///   ),
/// )
/// ```
class RequireHeadingSemanticsRule extends SaropaLintRule {
  RequireHeadingSemanticsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_heading_semantics',
    '[require_heading_semantics] Missing header semantics prevents screen '
        'reader users from navigating by headings. {v5}',
    correctionMessage:
        'Wrap with Semantics(header: true) for screen reader navigation.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _headingStyles = <String>{
    'displayLarge',
    'displayMedium',
    'displaySmall',
    'headlineLarge',
    'headlineMedium',
    'headlineSmall',
    'titleLarge',
    'titleMedium',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'Text') return;

      // Check if using a heading text style
      bool usesHeadingStyle = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'style') {
          final String styleSource = arg.argumentExpression.toSource();
          usesHeadingStyle = _headingStyles.any(
            (String style) => styleSource.contains(style),
          );
          break;
        }
      }

      if (!usesHeadingStyle) return;

      // Check if wrapped in Semantics with header: true
      AstNode? current = node.parent;
      bool hasHeaderSemantics = false;

      while (current != null && !hasHeaderSemantics) {
        if (current is InstanceCreationExpression) {
          final String? parentName = current.constructorName.type.element?.name;
          if (parentName == 'Semantics') {
            hasHeaderSemantics = current.argumentList.arguments.any((
              Argument arg,
            ) {
              if (arg is NamedArgument && arg.name.lexeme == 'header') {
                final expr = arg.argumentExpression;
                if (expr is BooleanLiteral) return expr.value;
              }
              return false;
            });
            break;
          }
        }
        current = current.parent;
      }

      if (!hasHeaderSemantics) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when image-based buttons lack tooltips.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Buttons that only show an image or icon need text descriptions
/// for screen reader users.
///
/// **BAD:**
/// ```dart
/// InkWell(
///   onTap: () {},
///   child: Image.asset('assets/logo.png'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Tooltip(
///   message: 'Go to home',
///   child: InkWell(
///     onTap: () {},
///     child: Image.asset('assets/logo.png'),
///   ),
/// )
/// ```
class AvoidImageButtonsWithoutTooltipRule extends SaropaLintRule {
  AvoidImageButtonsWithoutTooltipRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_image_buttons_without_tooltip',
    '[avoid_image_buttons_without_tooltip] This image-only button does not provide an accessible label, making it invisible to screen readers and users with visual impairments. Without a tooltip or semantic label, users cannot understand or interact with the button, which fails accessibility standards and excludes blind users from key actions. {v5}',
    correctionMessage:
        'Always wrap image-only buttons with Tooltip or add a Semantics widget with a descriptive label to ensure accessibility. Audit your codebase for image buttons and add labels where missing. Refer to Flutter accessibility documentation for best practices on labeling interactive elements.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _tapWidgets = <String>{
    'InkWell',
    'InkResponse',
    'GestureDetector',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (!_tapWidgets.contains(constructorName)) return;

      // Check if has onTap
      final bool hasOnTap = node.argumentList.arguments.any((Argument arg) {
        if (arg is NamedArgument) {
          return arg.name.lexeme == 'onTap';
        }
        return false;
      });

      if (!hasOnTap) return;

      // Check if child is an image
      bool hasImageChild = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'child') {
          final childExpr = arg.argumentExpression;
          if (childExpr is InstanceCreationExpression) {
            final String? childName =
                childExpr.constructorName.type.element?.name;
            if (childName == 'Image' ||
                childName == 'Icon' ||
                childName == 'SvgPicture') {
              hasImageChild = true;
            }
          }
        }
      }

      if (!hasImageChild) return;

      // Check if wrapped in Tooltip or Semantics
      AstNode? current = node.parent;
      bool hasAccessibility = false;

      while (current != null && !hasAccessibility) {
        if (current is InstanceCreationExpression) {
          final String? parentName = current.constructorName.type.element?.name;
          if (parentName == 'Tooltip' || parentName == 'Semantics') {
            hasAccessibility = true;
            break;
          }
        }
        current = current.parent;
      }

      if (!hasAccessibility) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when textScaleFactor is set to 1.0, ignoring user accessibility settings.
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v3
///
/// Users with visual impairments rely on system text scaling to make text
/// readable. Hardcoding textScaleFactor: 1.0 overrides their preferences.
///
/// **BAD:**
/// ```dart
/// Text(
///   'Hello',
///   textScaleFactor: 1.0, // Ignores accessibility settings!
/// )
/// MediaQuery(
///   data: MediaQuery.of(context).copyWith(textScaleFactor: 1.0),
///   child: child,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Text('Hello') // Respects system text scale
/// // Or if you need to limit scaling:
/// Text(
///   'Hello',
///   textScaleFactor: MediaQuery.of(context).textScaleFactor.clamp(1.0, 1.5),
/// )
/// ```
class AvoidTextScaleFactorIgnoreRule extends SaropaLintRule {
  AvoidTextScaleFactorIgnoreRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_text_scale_factor_ignore',
    '[avoid_text_scale_factor_ignore] Setting textScaleFactor to 1.0 on a text child element overrides user accessibility settings, preventing users from increasing text size for readability. This excludes users with low vision and fails accessibility standards. Respecting user-configured text scaling in the widget tree is essential for inclusive design. {v3}',
    correctionMessage:
        'Remove hardcoded textScaleFactor values or use clamp() to limit scaling range while still allowing user adjustments. Audit your build methods for textScaleFactor usage and refactor to respect accessibility settings. See Flutter documentation on text scaling and accessibility.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'textScaleFactor') {
            // Check if value is 1.0
            final Expression value = arg.argumentExpression;
            if (value is DoubleLiteral && value.value == 1.0) {
              reporter.atNode(arg);
            } else if (value is IntegerLiteral && value.value == 1) {
              reporter.atNode(arg);
            }
          }
        }
      }
    });

    // Also check for copyWith(textScaleFactor: 1.0)
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'copyWith') return;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'textScaleFactor') {
            final Expression value = arg.argumentExpression;
            if (value is DoubleLiteral && value.value == 1.0) {
              reporter.atNode(arg);
            } else if (value is IntegerLiteral && value.value == 1) {
              reporter.atNode(arg);
            }
          }
        }
      }
    });
  }
}

/// Warns when Image widget lacks a semanticLabel for screen readers.
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v6
///
/// Alias: require_image_description
///
/// Images without semanticLabel are invisible to screen readers, making
/// content inaccessible to users with visual impairments. Use
/// excludeFromSemantics: true only for purely decorative images.
///
/// **BAD:**
/// ```dart
/// Image.network('https://example.com/photo.jpg')
/// Image.asset('assets/icon.png')
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.network(
///   'https://example.com/photo.jpg',
///   semanticLabel: 'Profile photo of user',
/// )
/// // For decorative images:
/// Image.asset(
///   'assets/decoration.png',
///   excludeFromSemantics: true,
/// )
/// ```
class RequireImageSemanticsRule extends SaropaLintRule {
  RequireImageSemanticsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_image_semantics',
    '[require_image_semantics] Image constructor lacks a semanticLabel parameter. Screen readers cannot describe this image to users with visual impairments, making the content inaccessible. This violates WCAG 1.1.1 (Non-text Content) and may exclude your app from accessibility-mandated markets. {v6}',
    correctionMessage:
        "Add semanticLabel: 'description' or excludeFromSemantics: true for decorative images.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (!isFlutterWidgetNamed(node.constructorName.type.element, 'Image')) {
        return;
      }

      bool hasSemanticLabel = false;
      bool isExcludedFromSemantics = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'semanticLabel') {
            hasSemanticLabel = true;
          }
          if (name == 'excludeFromSemantics') {
            final expr = arg.argumentExpression;
            if (expr is BooleanLiteral) {
              isExcludedFromSemantics = expr.value;
            }
          }
        }
      }

      if (!hasSemanticLabel && !isExcludedFromSemantics) {
        reporter.atNode(node.constructorName, code);
      }
    });

    // Also check Image.network, Image.asset, Image.file, Image.memory
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      final Expression? target = node.target;

      if (target is! SimpleIdentifier || target.name != 'Image') return;

      if (!isFlutterWidgetNamed(elementFromAstIdentifier(target), 'Image')) {
        return;
      }

      if (!<String>{
        'network',
        'asset',
        'file',
        'memory',
      }.contains(methodName)) {
        return;
      }

      bool hasSemanticLabel = false;
      bool isExcludedFromSemantics = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'semanticLabel') {
            hasSemanticLabel = true;
          }
          if (name == 'excludeFromSemantics') {
            final expr = arg.argumentExpression;
            if (expr is BooleanLiteral) {
              isExcludedFromSemantics = expr.value;
            }
          }
        }
      }

      if (!hasSemanticLabel && !isExcludedFromSemantics) {
        reporter.atNode(node.methodName, code);
      }
    });
  }
}

/// Warns when interactive elements have excludeFromSemantics but also have tap handlers.
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v3
///
/// Elements with tap handlers that are excluded from semantics are completely
/// inaccessible to screen reader users. This is a critical accessibility bug.
///
/// **BAD:**
/// ```dart
/// Semantics(
///   excludeFromSemantics: true,
///   child: GestureDetector(
///     onTap: () => doSomething(),
///     child: Icon(Icons.add),
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Semantics(
///   button: true,
///   label: 'Add item',
///   child: GestureDetector(
///     onTap: () => doSomething(),
///     child: Icon(Icons.add),
///   ),
/// )
/// ```
class AvoidHiddenInteractiveRule extends SaropaLintRule {
  AvoidHiddenInteractiveRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_hidden_interactive',
    '[avoid_hidden_interactive] This interactive element uses excludeFromSemantics, making it completely inaccessible to screen readers and users with assistive technologies. Excluding interactive child elements from the semantics tree prevents users with disabilities from discovering or activating key actions, which fails accessibility standards and can break critical workflows. {v3}',
    correctionMessage:
        'Remove excludeFromSemantics from interactive elements, or wrap them in a Semantics parent with a descriptive label to ensure accessibility. Audit your build methods for excludeFromSemantics usage and refactor to provide proper semantic information. Refer to Flutter accessibility documentation for guidance.',
    // SEV-01 (downgraded from ERROR): accessibility (should-fix), not a crash.
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _interactiveWidgets = <String>{
    'GestureDetector',
    'InkWell',
    'InkResponse',
    'IconButton',
    'TextButton',
    'ElevatedButton',
    'OutlinedButton',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;

      // Check for ExcludeSemantics wrapping interactive widgets
      if (constructorName == 'ExcludeSemantics') {
        // Check if child contains interactive widget
        bool hasInteractiveChild = false;
        node.visitChildren(
          _InteractiveChildVisitor((String name) {
            if (_interactiveWidgets.contains(name)) {
              hasInteractiveChild = true;
            }
          }),
        );

        if (hasInteractiveChild) {
          reporter.atNode(node.constructorName, code);
        }
      }

      // Check for Semantics(excludeSemantics: true) with interactive child
      if (constructorName == 'Semantics') {
        bool hasExcludeSemantics = false;

        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'excludeSemantics') {
            final expr = arg.argumentExpression;
            if (expr is BooleanLiteral) hasExcludeSemantics = expr.value;
          }
        }

        if (hasExcludeSemantics) {
          bool hasInteractiveChild = false;
          node.visitChildren(
            _InteractiveChildVisitor((String name) {
              if (_interactiveWidgets.contains(name)) {
                hasInteractiveChild = true;
              }
            }),
          );

          if (hasInteractiveChild) {
            reporter.atNode(node.constructorName, code);
          }
        }
      }
    });
  }
}

class _InteractiveChildVisitor extends RecursiveAstVisitor<void> {
  _InteractiveChildVisitor(this.onFound);

  final void Function(String) onFound;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String? name = node.constructorName.type.element?.name;
    if (name != null) {
      onFound(name);
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when text uses fixed pixel sizes that don't scale with system settings.
///
/// Since: v1.7.2 | Updated: v17.15.1 | Rule version: v3
///
/// Text should scale with system font size settings for users with visual
/// impairments. Avoid fixed pixel sizes and let text scale naturally.
///
/// **BAD:**
/// ```dart
/// Text(
///   'Hello',
///   textScaleFactor: 1.0, // Forces no scaling!
/// )
/// Text('Hello', textScaler: TextScaler.noScaling)
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(
///   'Hello',
///   style: Theme.of(context).textTheme.bodyMedium, // Scales with system
/// )
/// // A literal fontSize is fine: Text scales it by default.
/// Text('Hello', style: TextStyle(fontSize: 14))
/// ```
class PreferScalableTextRule extends SaropaLintRule {
  PreferScalableTextRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_scalable_text',
    '[prefer_scalable_text] Text uses a fixed font size and does not respect user accessibility settings. This prevents users who rely on larger text for readability from accessing your content. All text should scale with the system text scale factor for accessibility compliance. {v3}',
    correctionMessage:
        'Use Theme.of(context).textTheme for text styles, or apply MediaQuery.textScaleFactorOf(context) to scale text. Avoid hardcoded font sizes. Ensure your text widgets respond to user accessibility settings.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      // FP fix: a literal TextStyle(fontSize: 24) is NOT a scaling problem.
      // Flutter's Text/RichText multiply fontSize by the ambient
      // MediaQuery.textScaler unless the widget opts out. The rule therefore
      // flags only the opt-out, not literal font sizes.
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Text' && typeName != 'RichText') return;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;
        final String paramName = arg.name.lexeme;
        if (paramName != 'textScaler' && paramName != 'textScaleFactor') {
          continue;
        }
        if (_disablesScaling(arg.argumentExpression.toSource())) {
          // FP fix: when the font size was already run through
          // `TextScaler.scale`, pinning the scaler stops the user setting
          // being applied twice; scaling is respected, not disabled.
          if (_hasPreScaledFontSize(node)) return;
          reporter.atNode(arg);
          return;
        }
      }
    });
  }

  /// Matches values that pin the text scale to 1 (scaling disabled):
  /// `TextScaler.noScaling`, `TextScaler.linear(1[.0])`, or a bare `1`/`1.0`
  /// (legacy `textScaleFactor`). Any other value (a variable, a clamp, a
  /// factor != 1) still scales or is undeterminable, so it is not reported.
  static final RegExp _noScalingPattern = RegExp(
    r'^(?:TextScaler\.noScaling|TextScaler\.linear\(\s*1(?:\.0*)?\s*\)|1(?:\.0*)?)$',
  );

  static bool _disablesScaling(String valueSource) =>
      _noScalingPattern.hasMatch(valueSource.trim());

  /// True when [text]'s `style:` sets a `fontSize` (via `TextStyle(...)` or
  /// `copyWith(...)`) that derives from a `TextScaler.scale` call.
  static bool _hasPreScaledFontSize(InstanceCreationExpression text) {
    for (final Argument arg in text.argumentList.arguments) {
      if (arg is! NamedArgument || arg.name.lexeme != 'style') continue;
      final Expression style = arg.argumentExpression;
      final ArgumentList? args = widgetArguments(style);
      if (args == null) return false;
      return args.arguments.any(
        (Argument a) =>
            a is NamedArgument &&
            a.name.lexeme == 'fontSize' &&
            _derivesFromTextScaler(a.argumentExpression, 0),
      );
    }
    return false;
  }

  /// Follows [value] back through arithmetic, branches, numeric methods and
  /// `final` locals to a `TextScaler.scale` call. [depth] bounds the walk.
  /// Fields are not traced. Parameters are traced only for private members
  /// whose every same-file call site passes a scaled value.
  static bool _derivesFromTextScaler(Expression value, int depth) {
    if (depth > 8) return false;
    bool from(Expression e) => _derivesFromTextScaler(e, depth + 1);
    if (value is ParenthesizedExpression) return from(value.expression);
    if (value is BinaryExpression) {
      // Dividing BY a scaled size cancels the user scale, so only the
      // dividend of `/` carries it through.
      if (value.operator.type == TokenType.SLASH) {
        return from(value.leftOperand);
      }
      return from(value.leftOperand) || from(value.rightOperand);
    }
    if (value is ConditionalExpression) {
      // Both branches must be scaled, else one path ignores the setting.
      return from(value.thenExpression) && from(value.elseExpression);
    }
    if (value is MethodInvocation) {
      final Expression? target = value.realTarget;
      if (target == null) return false;
      if (value.methodName.name == 'scale' &&
          target.staticType?.element?.name == 'TextScaler') {
        return true;
      }
      // `scaled.clamp(10, 30)`, `scaled.roundToDouble()`.
      return from(target);
    }
    if (value is SimpleIdentifier) {
      final Expression? initializer = _finalLocalInitializer(value);
      if (initializer != null) return from(initializer);
      // FP fix: a size scaled by the caller and passed in as a parameter of a
      // private function is traced to every call site in the same file.
      return _parameterAlwaysScaled(value, depth);
    }
    return false;
  }

  /// True when [read] names a parameter of a PRIVATE method or function and
  /// every call site in the same compilation unit passes a value that derives
  /// from `TextScaler.scale`. Public members can have callers in other
  /// libraries that cannot be seen, so they keep reporting. A private member
  /// that is torn off (referenced other than as a call) or never called is
  /// also not provable, so it keeps reporting too.
  static bool _parameterAlwaysScaled(SimpleIdentifier read, int depth) {
    final Element? element = read.element;
    if (element is! FormalParameterElement) return false;
    // Find the member that declares the parameter.
    AstNode? owner = read.parent;
    while (owner != null &&
        owner is! MethodDeclaration &&
        owner is! FunctionDeclaration) {
      owner = owner.parent;
    }
    final String? name;
    final FormalParameterList? params;
    if (owner is MethodDeclaration) {
      name = owner.name.lexeme;
      params = owner.parameters;
    } else if (owner is FunctionDeclaration) {
      name = owner.name.lexeme;
      params = owner.functionExpression.parameters;
    } else {
      return false;
    }
    if (params == null || !name.startsWith('_')) return false;

    // Locate the parameter by name to learn its named/positional slot.
    int positionalIndex = 0;
    bool found = false;
    for (final FormalParameter p in params.parameters) {
      if (p.name?.lexeme == element.name) {
        found = true;
        break;
      }
      if (!p.isNamed) positionalIndex++;
    }
    if (!found) return false;
    final String? paramName = element.name;
    final bool isNamed = element.isNamed;

    // `owner` is nullable (the parent walk above can run off the tree) and
    // analyzer 14.x rejects `.root` on `AstNode?`. The `params == null` check
    // above only proves a member was found indirectly, so guard explicitly:
    // with no owning member the call sites cannot be searched, so the
    // parameter is not provably scaled.
    if (owner == null) return false;
    final AstNode unit = owner.root;
    final _CallSiteCollector collector = _CallSiteCollector(name);
    unit.accept(collector);
    // Tear-offs and never-called members cannot be proven scaled.
    if (collector.escapes || collector.calls.isEmpty) return false;

    for (final ArgumentList args in collector.calls) {
      Expression? passed;
      int index = 0;
      for (final Argument a in args.arguments) {
        if (a is NamedArgument) {
          if (isNamed && a.name.lexeme == paramName) {
            passed = a.argumentExpression;
          }
        } else if (!isNamed && index++ == positionalIndex) {
          passed = a.argumentExpression;
        }
      }
      // A missing argument means a default value, which is not scaled.
      if (passed == null || !_derivesFromTextScaler(passed, depth + 1)) {
        return false;
      }
    }
    return true;
  }

  /// The initializer of the `final`/`const` local that [read] refers to, or
  /// null. Mutable locals are skipped: they may be reassigned unscaled.
  static Expression? _finalLocalInitializer(SimpleIdentifier read) {
    final Element? element = read.element;
    if (element == null) return null;
    final FunctionBody? body = read.thisOrAncestorOfType<FunctionBody>();
    final _FinalLocalFinder finder = _FinalLocalFinder(element);
    body?.accept(finder);
    return finder.initializer;
  }
}

/// Collects the argument lists of every call to a function named [name] and
/// notes whether the name is referenced any other way (a tear-off).
class _CallSiteCollector extends RecursiveAstVisitor<void> {
  _CallSiteCollector(this.name);

  final String name;
  final List<ArgumentList> calls = <ArgumentList>[];
  bool escapes = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == name) calls.add(node.argumentList);
    // Visit the target and arguments but not the method name itself, which
    // would otherwise count as a non-call reference.
    node.target?.accept(this);
    node.argumentList.accept(this);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    // Reached only for references outside a MethodInvocation name slot; the
    // declaration's own name token is not a SimpleIdentifier node.
    if (node.name == name) escapes = true;
  }
}

/// Finds the initializer of one `final`/`const` variable declaration.
class _FinalLocalFinder extends RecursiveAstVisitor<void> {
  _FinalLocalFinder(this.element);

  final Element element;
  Expression? initializer;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.declaredFragment?.element == element &&
        (node.isFinal || node.isConst)) {
      initializer = node.initializer;
    }
    super.visitVariableDeclaration(node);
  }
}

/// Warns when custom tap targets lack Semantics with button: true.
///
/// Since: v1.7.2 | Updated: v17.15.1 | Rule version: v3
///
/// GestureDetector and InkWell on non-button widgets are invisible to
/// screen readers unless wrapped with Semantics indicating they're buttons.
///
/// **BAD:**
/// ```dart
/// GestureDetector(
///   onTap: () => doSomething(),
///   child: Container(
///     child: Icon(Icons.add),
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Semantics(
///   button: true,
///   label: 'Add item',
///   child: GestureDetector(
///     onTap: () => doSomething(),
///     child: Container(
///       child: Icon(Icons.add),
///     ),
///   ),
/// )
/// // Or use IconButton which has built-in semantics:
/// IconButton(
///   onPressed: () => doSomething(),
///   icon: Icon(Icons.add),
///   tooltip: 'Add item',
/// )
/// ```
class RequireButtonSemanticsRule extends SaropaLintRule {
  RequireButtonSemanticsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_button_semantics',
    '[require_button_semantics] Custom interactive elements (e.g., GestureDetector, InkWell) are missing Semantics with button: true. Without proper semantics, assistive technologies cannot identify these child elements as buttons, making them inaccessible to screen reader users who rely on the widget tree for navigation. {v3}',
    correctionMessage:
        'Wrap custom tap targets in a Semantics parent (button: true, label: "...") or use built-in child elements like IconButton, TextButton, or ElevatedButton that provide correct accessibility roles and labels.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'GestureDetector' && typeName != 'InkWell') return;

      // Check if has onTap
      bool hasOnTap = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'onTap' || name == 'onPressed' || name == 'onLongPress') {
            hasOnTap = true;
            break;
          }
        }
      }

      if (!hasOnTap) return;

      // FP fix: an empty `onTap` only absorbs taps, so announcing it as a
      // button would promise screen reader users an action that is not there.
      if (isTapAbsorberOnly(node.argumentList)) return;

      // Check if wrapped in Semantics, directly or through a local variable.
      // The local path is bounded (layers, page boundaries) because a
      // Semantics around a local page is not a label for each detector in it.
      if (_hasButtonSemanticsAncestor(node) ||
          _isWrappedThroughLocals(node, _hasNearButtonSemantics)) {
        return;
      }

      // FP fix: a long-press-only detector that removes itself from the
      // semantics tree, under a Semantics that supplies the long press, is a
      // pointer hit-box. It is not a button, so `button:` is not required.
      if (_isExcludedLongPressHitBox(node)) return;

      reporter.atNode(node.constructorName, code);
    });
  }

  /// True when an ancestor of [start], up to the enclosing member, is a
  /// `Semantics` that states the `button` property.
  static bool _hasButtonSemanticsAncestor(AstNode start) {
    AstNode? current = start.parent;
    while (current != null) {
      if (current is InstanceCreationExpression &&
          current.constructorName.type.name.lexeme == 'Semantics') {
        for (final Argument arg in current.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'button') return true;
        }
      }
      // Stop at method boundaries: ancestors beyond are unrelated code.
      if (current is MethodDeclaration || current is FunctionDeclaration) {
        break;
      }
      current = current.parent;
    }
    return false;
  }

  /// True when a `Semantics` stating `button` sits above the local read
  /// [start] within the same layer budget and page boundaries as
  /// [AvoidGestureOnlyInteractionsRule._hasSemanticsActionAncestor],
  /// continuing from the [layers] already crossed inside the initializer.
  ///
  /// Bug fix: the through-local path reused the unbounded walk, so a
  /// `Semantics(button: true)` around a local holding a whole page silenced
  /// every detector on that page.
  static bool _hasNearButtonSemantics(AstNode start, int layers) {
    int crossed = layers;
    for (
      AstNode? current = start.parent;
      current != null &&
          current is! MethodDeclaration &&
          current is! FunctionDeclaration;
      current = current.parent
    ) {
      // A builder closure: the Semantics above it does not wrap each child.
      if (current is FunctionExpression) return false;
      if (current is! InstanceCreationExpression) continue;
      if (crossed >
          AvoidGestureOnlyInteractionsRule._maxSemanticsAncestorLayers) {
        return false;
      }
      final String? name = current.constructorName.type.element?.name;
      if (name == 'Semantics' &&
          current.argumentList.arguments.any(
            (Argument a) => a is NamedArgument && a.name.lexeme == 'button',
          )) {
        return true;
      }
      if (name != null &&
          AvoidGestureOnlyInteractionsRule._pageBoundaryWidgets.contains(
            name,
          )) {
        return false;
      }
      crossed++;
    }
    return false;
  }

  /// True for `excludeFromSemantics: true` with `onLongPress` and no tap
  /// handler, where an outer `Semantics(onLongPress:)` re-exposes the action.
  /// All three are required: without the wrapper the exclusion hides the
  /// action from assistive tech, which is worse than a missing role.
  static bool _isExcludedLongPressHitBox(InstanceCreationExpression node) {
    bool excluded = false;
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is! NamedArgument) continue;
      final String name = arg.name.lexeme;
      // A tap handler makes this a button whatever else it declares.
      if (name == 'onTap' || name == 'onPressed') return false;
      if (name == 'excludeFromSemantics') {
        final Expression value = arg.argumentExpression;
        excluded = value is BooleanLiteral && value.value;
      }
    }
    if (!excluded) return false;
    // Bounded like the gesture rule's walk; [layers] carries what the local's
    // initializer already crossed.
    bool exposesLongPress(AstNode start, [int layers = 0]) =>
        AvoidGestureOnlyInteractionsRule._hasSemanticsActionAncestor(
          start,
          actions: const <String>{'onLongPress'},
          initialLayers: layers,
        );
    return exposesLongPress(node) ||
        _isWrappedThroughLocals(node, exposesLongPress);
  }
}

/// Warns when custom widgets lack explicit Semantics wrapper.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Custom widgets that display meaningful content need Semantics to be
/// accessible. Screen readers can't understand custom-painted or composed
/// widgets without explicit semantic information.
///
/// **BAD:**
/// ```dart
/// class StarRating extends StatelessWidget {
///   Widget build(context) {
///     return Row(
///       children: List.generate(5, (i) => Icon(
///         i < rating ? Icons.star : Icons.star_border,
///       )),
///     ); // Screen reader sees nothing useful
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class StarRating extends StatelessWidget {
///   Widget build(context) {
///     return Semantics(
///       label: '$rating out of 5 stars',
///       child: Row(
///         children: List.generate(5, (i) => Icon(
///           i < rating ? Icons.star : Icons.star_border,
///         )),
///       ),
///     );
///   }
/// }
/// ```
class PreferExplicitSemanticsRule extends SaropaLintRule {
  PreferExplicitSemanticsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_explicit_semantics',
    '[prefer_explicit_semantics] Custom build methods lack explicit Semantics, making their child elements invisible or meaningless to screen readers and assistive technologies. All non-trivial elements in the widget tree must provide a semantic label or description for accessibility. {v2}',
    correctionMessage:
        'Add a Semantics parent with a descriptive label to your custom build output, or ensure that all important child content is accessible via semantics. Example: Semantics(label: "Rating: 4 out of 5 stars").',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Check if extends StatelessWidget or StatefulWidget
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause == null) return;

      final String? superName = extendsClause.superclass.element?.name;
      if (superName != 'StatelessWidget' && superName != 'StatefulWidget') {
        return;
      }

      // Check if widget name suggests visual/custom content
      final String className = node.nameToken.lexeme;
      const List<String> visualPatterns = <String>[
        'Rating',
        'Chart',
        'Graph',
        'Progress',
        'Avatar',
        'Badge',
        'Indicator',
        'Status',
        'Custom',
        'Canvas',
        'Painter',
      ];

      // Match visual-content patterns on PascalCase word boundaries, not as
      // bare substrings: `contains('Custom')` wrongly flagged `Customer` /
      // `CustomerList`, and `Status` flagged unrelated names embedding it.
      bool needsSemantics = false;
      for (final String pattern in visualPatterns) {
        if (_classNameHasPascalWord(className, pattern)) {
          needsSemantics = true;
          break;
        }
      }

      if (!needsSemantics) return;

      // Detect a real semantics-providing widget via the AST, not a substring
      // of `toSource()`: `contains('Semantics')` also matched the letters in a
      // comment/variable. `ExcludeSemantics` is deliberately NOT counted — it
      // hides a subtree from the a11y tree rather than providing a label, so a
      // visual widget that only excludes still warrants an explicit label.
      final _SemanticsWidgetDetector detector = _SemanticsWidgetDetector();
      node.visitChildren(detector);
      if (!detector.hasSemanticsWidget) {
        reporter.atToken(node.nameToken, code);
      }
    });
  }
}

/// Whether [className] contains [word] as a PascalCase word — at the start, or
/// followed by the end or an uppercase letter. Prevents `Custom` matching
/// `Customer` while still matching `CustomChart`.
bool _classNameHasPascalWord(String className, String word) {
  int from = 0;
  while (true) {
    final int i = className.indexOf(word, from);
    if (i < 0) return false;
    final int after = i + word.length;
    final bool boundaryAfter =
        after >= className.length || _isUpperCaseLetter(className[after]);
    if (boundaryAfter) return true;
    from = i + 1;
  }
}

bool _isUpperCaseLetter(String ch) =>
    ch.toUpperCase() == ch && ch.toLowerCase() != ch;

/// Detects a semantics-PROVIDING widget (Semantics, MergeSemantics) in a
/// subtree by constructor type name (exact). ExcludeSemantics is intentionally
/// excluded — it removes semantics rather than providing a label.
class _SemanticsWidgetDetector extends RecursiveAstVisitor<void> {
  bool hasSemanticsWidget = false;

  static const Set<String> _semanticsWidgets = <String>{
    'Semantics',
    'MergeSemantics',
  };

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (_semanticsWidgets.contains(node.constructorName.type.name.lexeme)) {
      hasSemanticsWidget = true;
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when MouseRegion or Listener is used without tap alternative.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v3
///
/// Hover-only interactions are inaccessible on touch devices and for
/// screen reader users. Always provide tap or button alternatives.
///
/// **BAD:**
/// ```dart
/// MouseRegion(
///   onEnter: (_) => showTooltip(),
///   onExit: (_) => hideTooltip(),
///   child: Icon(Icons.info),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// GestureDetector(
///   onTap: () => showTooltip(), // Touch alternative
///   child: MouseRegion(
///     onEnter: (_) => showTooltip(),
///     onExit: (_) => hideTooltip(),
///     child: Icon(Icons.info),
///   ),
/// )
/// // Or use Tooltip which handles both:
/// Tooltip(
///   message: 'Information',
///   child: Icon(Icons.info),
/// )
/// ```
class AvoidHoverOnlyRule extends SaropaLintRule {
  AvoidHoverOnlyRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_hover_only',
    '[avoid_hover_only] Interactive elements respond only to hover events, excluding mobile and touch users as well as people with motor disabilities. All actionable child elements in the widget tree must support both pointer and touch interactions for universal accessibility. {v3}',
    correctionMessage:
        'Add onTap or onPressed handlers using GestureDetector, InkWell, or use built-in components like Tooltip that support both mouse and touch input. Never rely solely on hover for interactivity.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'MouseRegion' && typeName != 'Listener') return;

      // Check if has hover callbacks
      bool hasHover = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'onEnter' || name == 'onExit' || name == 'onHover') {
            hasHover = true;
            break;
          }
        }
      }

      if (!hasHover) return;

      // Check if wrapped in GestureDetector or similar
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String parentType = current.constructorName.type.name.lexeme;
          if (parentType == 'GestureDetector' ||
              parentType == 'InkWell' ||
              parentType == 'Tooltip' ||
              parentType == 'IconButton' ||
              parentType == 'TextButton') {
            return; // Has tap alternative
          }
        }
        if (current is MethodDeclaration || current is FunctionDeclaration) {
          break;
        }
        current = current.parent;
      }

      // Also check if child contains tap widgets
      final String nodeSource = node.toSource();
      if (nodeSource.contains('GestureDetector') ||
          nodeSource.contains('InkWell') ||
          nodeSource.contains('onTap') ||
          nodeSource.contains('onPressed')) {
        return;
      }

      reporter.atNode(node.constructorName, code);
    });
  }
}

/// Warns when error states don't have non-color indicators.
///
/// Since: v2.3.0 | Updated: v4.13.0 | Rule version: v2
///
/// Errors must be identifiable without color. Users with color blindness
/// cannot distinguish red from other colors. Add icons, text labels,
/// and positional cues alongside color changes.
///
/// **BAD:**
/// ```dart
/// Container(
///   color: hasError ? Colors.red : Colors.grey,
///   child: Text('Email'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Row(
///   children: [
///     if (hasError) Icon(Icons.error, color: Colors.red),
///     Text(
///       'Email',
///       style: TextStyle(color: hasError ? Colors.red : null),
///     ),
///     if (hasError) Text(' - Required field'),
///   ],
/// )
/// ```
class RequireErrorIdentificationRule extends SaropaLintRule {
  RequireErrorIdentificationRule() : super(code: _code);

  /// Accessibility issue affecting colorblind users.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_error_identification',
    '[require_error_identification] Error or alert states are indicated only by color, which is not accessible to users with color vision deficiencies. All error indicators must include a non-color cue such as an icon, text label, or pattern for full accessibility. {v2}',
    correctionMessage:
        'Add a visible error icon (e.g., Icons.error), descriptive text, or another non-color indicator in addition to color changes. Never rely on color alone to convey critical information.',
    severity: DiagnosticSeverity.WARNING,
  );

  static final RegExp _errorColorPattern = RegExp(
    r'colors\.red|\.red\b|\.error\b|errorcolor|redaccent',
    caseSensitive: false,
  );
  static final List<RegExp> _nonColorIndicatorPatterns = <RegExp>[
    RegExp(r'\bIcon\s*\('),
    RegExp(r'\bIcons\.error\b'),
    RegExp(r'\bIcons\.warning\b'),
    RegExp(r'\berrorText\b'),
    RegExp(r'\bhelperText\b'),
    RegExp(r'decoration\s*:'),
    RegExp(r'\berror\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addConditionalExpression((ConditionalExpression node) {
      // Check for pattern: condition ? Colors.red/error : something
      final String conditionSource = node.condition.toSource().toLowerCase();
      final String thenSource = node.thenExpression.toSource().toLowerCase();
      final String elseSource = node.elseExpression.toSource().toLowerCase();

      // cspell:ignore haserror iserror isvalid
      // Check if this is an error-related condition
      if (!conditionSource.contains('error') &&
          !conditionSource.contains('invalid') &&
          !conditionSource.contains('haserror') &&
          !conditionSource.contains('iserror') &&
          !conditionSource.contains('isvalid')) {
        return;
      }

      // Check if using error colors - use patterns to avoid false positives
      // like 'thread', 'spread', 'shredded' matching 'red'
      if (!_errorColorPattern.hasMatch(thenSource) &&
          !_errorColorPattern.hasMatch(elseSource)) {
        return;
      }

      // Require at least one branch to be Color-typed. The `\.error\b` alternative
      // in the regex matches ANY dotted identifier ending in error/Error —
      // including a log-severity enum value like `DebugLevels.Error` or a String
      // label — none of which is a UI color. A staticType==Color gate drops those
      // non-color ternaries (the accessibility concern only applies when the
      // distinction is actually carried by color).
      if (!_isColorTyped(node.thenExpression.staticType) &&
          !_isColorTyped(node.elseExpression.staticType)) {
        return;
      }

      // Check if this is in a color-only context (no icon nearby)
      // Look for Icon, errorText, or helperText in surrounding context
      AstNode? current = node.parent;
      int depth = 0;
      bool hasNonColorIndicator = false;

      while (current != null && depth < 10) {
        final String nodeSource = current.toSource();
        final bool hasIconOrText = _nonColorIndicatorPatterns
            .sublist(0, 5)
            .any((re) => re.hasMatch(nodeSource));
        final bool hasDecorationAndError =
            _nonColorIndicatorPatterns[5].hasMatch(nodeSource) &&
            _nonColorIndicatorPatterns[6].hasMatch(nodeSource);
        if (hasIconOrText || hasDecorationAndError) {
          hasNonColorIndicator = true;
          break;
        }
        current = current.parent;
        depth++;
      }

      if (!hasNonColorIndicator) {
        reporter.atNode(node);
      }
    });
  }

  // A branch carries an "error by color alone" cue only when it is actually a
  // Color. Matches Color / MaterialColor / MaterialAccentColor (and nullable
  // forms); a name ending in `Color` covers project Color subtypes. Enum values
  // (`DebugLevels`), String labels, and bool flags fall through to false.
  static bool _isColorTyped(DartType? type) {
    if (type == null) return false;
    final String name = type.getDisplayString();
    final String bare = name.endsWith('?')
        ? name.substring(0, name.length - 1)
        : name;
    return bare == 'Color' || bare.endsWith('Color');
  }
}

/// Warns when text may have insufficient contrast ratio.
///
/// Since: v4.13.0 | Rule version: v1
///
/// Text must have 4.5:1 contrast ratio against background (3:1 for large text).
/// This rule flags potential issues when light colors are used on light
/// backgrounds or dark colors on dark backgrounds.
///
/// **BAD:**
/// ```dart
/// Text(
///   'Hello',
///   style: TextStyle(color: Colors.grey[300]), // Light gray on white
/// )
/// Container(
///   color: Colors.black,
///   child: Text('Hello', style: TextStyle(color: Colors.grey[700])),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(
///   'Hello',
///   style: TextStyle(color: Colors.grey[700]), // Darker gray on white
/// )
/// Container(
///   color: Colors.black,
///   child: Text('Hello', style: TextStyle(color: Colors.white)),
/// )
/// ```
class RequireMinimumContrastRule extends SaropaLintRule {
  RequireMinimumContrastRule() : super(code: _code);

  /// Accessibility issue affecting users with low vision.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_minimum_contrast',
    '[require_minimum_contrast] Low contrast text excludes users with low vision, cataracts, or age-related sight loss who cannot distinguish foreground from background. WCAG 2.1 Success Criterion 1.4.3 requires a minimum contrast ratio of 4.5:1 for normal text and 3:1 for large text. Failing to meet this threshold makes content unreadable for millions of users worldwide. {v2}',
    correctionMessage:
        'Increase the contrast ratio by using darker text on light backgrounds or lighter text on dark backgrounds, aiming for at least 4.5:1 for normal text.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Light colors that may have contrast issues on white/light backgrounds
  static const Set<String> _lightColors = <String>{
    'grey[100]',
    'grey[200]',
    'grey[300]',
    'grey[400]',
    'grey.shade100',
    'grey.shade200',
    'grey.shade300',
    'grey.shade400',
    'white',
    'white10',
    'white12',
    'white24',
    'white30',
    'white38',
    'white54',
    'yellow[100]',
    'yellow[200]',
    'yellow.shade100',
    'yellow.shade200',
    'amber[100]',
    'amber[200]',
    'lime[100]',
    'lime[200]',
    'cyan[100]',
    'cyan[200]',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName != 'TextStyle') return;

      // Check for color argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'color') {
          final String colorSource = arg.argumentExpression.toSource();

          // Check if it's a light color
          for (final String lightColor in _lightColors) {
            if (colorSource.contains(lightColor)) {
              // Check if there's an explicit dark background nearby
              if (!_hasDarkBackgroundContext(node)) {
                // Ignore checks are handled centrally by SaropaDiagnosticReporter.
                reporter.atNode(arg);
              }
              return;
            }
          }
        }
      }
    });
  }

  /// Light color keywords (lowercased) — if the background contains one
  /// of these, the contrast problem persists and we should still fire.
  static const Set<String> _lightBackgroundKeywords = <String>{
    'white',
    'grey[100]',
    'grey[200]',
    'grey.shade100',
    'grey.shade200',
    'yellow[100]',
    'amber[100]',
    'lime[100]',
    'cyan[100]',
  };

  bool _hasDarkBackgroundContext(AstNode node) {
    AstNode? current = node.parent;
    int depth = 0;

    while (current != null && depth < 8) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (typeName == 'Container' ||
            typeName == 'DecoratedBox' ||
            typeName == 'ColoredBox') {
          final _BgColorResult bg = _getBackgroundColor(current);
          if (bg == _BgColorResult.dark) return true;
          // Background set but unresolvable (variable/expression) —
          // assume developer chose an appropriate color.
          if (bg == _BgColorResult.unresolvable) return true;
          // If light or absent, keep walking up
        }
      }
      current = current.parent;
      depth++;
    }
    return false;
  }

  /// Classifies the background color of a container widget.
  _BgColorResult _getBackgroundColor(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is! NamedArgument) continue;
      final String name = arg.name.lexeme;
      if (name != 'color' && name != 'decoration') continue;

      final String colorSrc = arg.argumentExpression.toSource();

      // Known dark backgrounds
      if (colorSrc.contains('black') ||
          colorSrc.contains('grey[800]') ||
          colorSrc.contains('grey[900]') ||
          colorSrc.contains('grey.shade800') ||
          colorSrc.contains('grey.shade900')) {
        return _BgColorResult.dark;
      }

      // Known light backgrounds — not helpful for contrast
      if (_lightBackgroundKeywords.any(colorSrc.contains)) {
        return _BgColorResult.light;
      }

      // Has a color but can't determine if dark or light (variable, etc.)
      return _BgColorResult.unresolvable;
    }
    return _BgColorResult.absent;
  }
}

/// Result of checking a container widget's background color.
enum _BgColorResult { dark, light, unresolvable, absent }

/// Warns when CircleAvatar lacks a semanticLabel for accessibility.
///
/// Since: v1.8.2 | Updated: v4.13.0 | Rule version: v2
///
/// Screen readers need a description to announce what the avatar represents.
/// Without semanticLabel, the avatar is invisible to blind users.
///
/// **BAD:**
/// ```dart
/// CircleAvatar(
///   backgroundImage: NetworkImage(user.photoUrl),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// CircleAvatar(
///   backgroundImage: NetworkImage(user.photoUrl),
///   semanticLabel: 'Profile photo of ${user.name}',
/// )
/// ```
class RequireAvatarAltTextRule extends SaropaLintRule {
  RequireAvatarAltTextRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_avatar_alt_text',
    '[require_avatar_alt_text] Avatar or profile image is missing a semanticLabel or alt text. Screen readers cannot describe the image, making it inaccessible to users who rely on assistive technology. All meaningful images must have a descriptive label. {v2}',
    correctionMessage:
        'Add a semanticLabel property to CircleAvatar or provide alt text describing the avatar (e.g., "Profile photo of John Doe") so screen readers can announce its purpose.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'CircleAvatar') return;

      // Check for semanticLabel argument
      bool hasSemanticLabel = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'semanticLabel') {
          hasSemanticLabel = true;
          break;
        }
      }

      if (!hasSemanticLabel) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Badge widget lacks accessibility semantics.
///
/// Since: v1.8.2 | Updated: v4.13.0 | Rule version: v4
///
/// Badges convey important information (like notification counts) that
/// screen reader users need to hear. Without proper semantics, this
/// information is hidden from blind users.
///
/// **BAD:**
/// ```dart
/// Badge(
///   label: Text('5'),
///   child: Icon(Icons.mail),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Semantics(
///   label: '5 unread messages',
///   child: Badge(
///     label: Text('5'),
///     child: Icon(Icons.mail),
///   ),
/// )
/// ```
class RequireBadgeSemanticsRule extends SaropaLintRule {
  RequireBadgeSemanticsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_badge_semantics',
    '[require_badge_semantics] Badge or status indicator is missing accessibility semantics. Without a semantic label, screen readers cannot announce the badge count or its meaning to users with visual impairments, hiding important notification or status information from a significant portion of your users. {v4}',
    correctionMessage:
        'Wrap the Badge widget in a Semantics widget with a descriptive label (e.g., "3 unread messages") so assistive technologies can announce its content and purpose.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Badge') return;

      // Check if wrapped in Semantics widget
      if (!_hasSemanticAncestor(node)) {
        reporter.atNode(node);
      }
    });
  }

  bool _hasSemanticAncestor(AstNode node) {
    AstNode? current = node.parent;
    int depth = 0;

    while (current != null && depth < 5) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (typeName == 'Semantics') {
          return true;
        }
      }
      current = current.parent;
      depth++;
    }
    return false;
  }
}

/// Warns when Badge displays count greater than 99 without truncation.
///
/// Since: v1.8.2 | Updated: v4.13.0 | Rule version: v2
///
/// Large numbers in badges are hard to read and look unprofessional.
/// The convention is to show "99+" for counts above 99.
///
/// **BAD:**
/// ```dart
/// Badge(
///   label: Text('150'),
///   child: Icon(Icons.mail),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Badge(
///   label: Text(count > 99 ? '99+' : '$count'),
///   child: Icon(Icons.mail),
/// )
/// ```
class RequireBadgeCountLimitRule extends SaropaLintRule {
  RequireBadgeCountLimitRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_badge_count_limit',
    '[require_badge_count_limit] Badge count exceeds 99. Use "99+" pattern for large numbers. Large numbers in badges are hard to read and look unprofessional. The convention is to show "99+" for counts above 99. {v2}',
    correctionMessage:
        'Replace with: Text(count > 99 ? "99+" : "\$count"). Test with VoiceOver (iOS) and TalkBack (Android) to verify the change improves accessibility.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Badge') return;

      // Check label argument for literal number > 99
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'label') {
          final Expression labelExpr = arg.argumentExpression;

          // Check if it's a Text widget with a literal number
          if (labelExpr is InstanceCreationExpression) {
            final String labelTypeName =
                labelExpr.constructorName.type.name.lexeme;
            if (labelTypeName == 'Text' &&
                labelExpr.argumentList.arguments.isNotEmpty) {
              final Expression textArg =
                  labelExpr.argumentList.arguments.first.argumentExpression;
              if (textArg is SimpleStringLiteral) {
                final int? number = int.tryParse(textArg.value);
                if (number != null && number > 99) {
                  reporter.atNode(arg);
                }
              }
            }
          }
        }
      }
    });
  }
}

/// Warns when Image widget lacks semanticLabel or excludeFromSemantics.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Images need descriptions for screen reader users. Either provide a
/// semanticLabel describing the image or explicitly exclude decorative
/// images from semantics.
///
/// **BAD:**
/// ```dart
/// Image.network('https://example.com/photo.jpg')
/// Image.asset('assets/logo.png')
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.network(
///   'https://example.com/photo.jpg',
///   semanticLabel: 'Product photo showing blue widget',
/// )
/// // Or for decorative images:
/// Image.asset(
///   'assets/decoration.png',
///   excludeFromSemantics: true,
/// )
/// ```
class RequireImageDescriptionRule extends SaropaLintRule {
  RequireImageDescriptionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_image_description',
    '[require_image_description] Image without semanticLabel is announced '
        'as "image" by screen readers, providing no useful information. {v2}',
    correctionMessage:
        'Add semanticLabel for content images or excludeFromSemantics: true '
        'for decorative images.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (!isFlutterWidgetNamed(node.constructorName.type.element, 'Image')) {
        return;
      }

      bool hasSemanticLabel = false;
      bool hasExclude = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'semanticLabel') hasSemanticLabel = true;
          if (name == 'excludeFromSemantics') hasExclude = true;
        }
      }

      if (!hasSemanticLabel && !hasExclude) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when excludeFromSemantics is used without a comment explaining why.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Excluding content from semantics should be a conscious decision.
/// Add a comment explaining why the content is decorative.
///
/// **BAD:**
/// ```dart
/// Image.asset(
///   'assets/icon.png',
///   excludeFromSemantics: true,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// // Decorative background pattern, no informational content
/// Image.asset(
///   'assets/pattern.png',
///   excludeFromSemantics: true,
/// )
/// ```
class AvoidSemanticsExclusionRule extends SaropaLintRule {
  AvoidSemanticsExclusionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_semantics_exclusion',
    '[avoid_semantics_exclusion] excludeFromSemantics: true detected without accompanying documentation. Screen reader users will encounter hidden content without understanding why it was excluded, making it difficult to debug accessibility issues or verify the exclusion was intentional. {v3}',
    correctionMessage:
        'Add a comment above this widget explaining why it is decorative or redundant content that screen readers should skip. Include the semantic information provided by surrounding context.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedArgument((NamedArgument node) {
      if (node.name.lexeme != 'excludeFromSemantics') return;

      // Check if value is true
      final Expression value = node.argumentExpression;
      if (value is! BooleanLiteral || !value.value) return;

      // Check for preceding comment
      final bool hasComment = node.beginToken.precedingComments != null;

      // Check parent for comment
      AstNode? parent = node.parent;
      while (parent != null && parent is! Statement) {
        if (parent.beginToken.precedingComments != null) {
          return; // Has comment
        }
        parent = parent.parent;
      }

      if (!hasComment) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Icon and Text are adjacent without MergeSemantics.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Icon + Text combinations should be wrapped in MergeSemantics so
/// screen readers announce them as a single unit.
///
/// **BAD:**
/// ```dart
/// Row(children: [
///   Icon(Icons.star),
///   Text('Favorite'),
/// ])
/// ```
///
/// **GOOD:**
/// ```dart
/// MergeSemantics(
///   child: Row(children: [
///     Icon(Icons.star),
///     Text('Favorite'),
///   ]),
/// )
/// ```
class PreferMergeSemanticsRule extends SaropaLintRule {
  PreferMergeSemanticsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_merge_semantics',
    '[prefer_merge_semantics] Row or Column containing Icon and Text detected without MergeSemantics wrapper. Screen readers will announce each element separately instead of as a single cohesive label, forcing users to piece together fragmented information. {v3}',
    correctionMessage:
        'Wrap the Row or Column with MergeSemantics to combine the icon and text into a single unified announcement for screen readers, improving comprehension and navigation efficiency.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Row' && typeName != 'Column') return;

      // Check children for Icon + Text combination
      bool hasIcon = false;
      bool hasText = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'children') {
          final Expression children = arg.argumentExpression;
          if (children is ListLiteral) {
            for (final CollectionElement element in children.elements) {
              if (element is InstanceCreationExpression) {
                final String childType =
                    element.constructorName.type.name.lexeme;
                if (childType == 'Icon') hasIcon = true;
                if (childType == 'Text') hasText = true;
              }
            }
          }
        }
      }

      if (!hasIcon || !hasText) return;

      // Check if already wrapped in MergeSemantics
      if (_hasMergeSemanticsAncestor(node)) return;

      reporter.atNode(node.constructorName, code);
    });
  }

  bool _hasMergeSemanticsAncestor(AstNode node) {
    AstNode? current = node.parent;
    int depth = 0;

    while (current != null && depth < 5) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (typeName == 'MergeSemantics') {
          return true;
        }
      }
      current = current.parent;
      depth++;
    }
    return false;
  }
}

/// Warns when interactive widget lacks visible focus styling.
///
/// Since: v2.0.0 | Updated: v17.15.1 | Rule version: v5
///
/// Keyboard users need visible focus indicators to know which element
/// is currently focused. Use Focus widget with visual feedback.
///
/// **BAD:**
/// ```dart
/// GestureDetector(
///   onTap: _handleTap,
///   child: Container(...),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Focus(
///   child: Builder(builder: (context) {
///     final hasFocus = Focus.of(context).hasFocus;
///     return GestureDetector(
///       onTap: _handleTap,
///       child: Container(
///         decoration: BoxDecoration(
///           border: hasFocus ? Border.all(color: Colors.blue, width: 2) : null,
///         ),
///         ...
///       ),
///     );
///   }),
/// )
/// ```
class RequireFocusIndicatorRule extends SaropaLintRule {
  RequireFocusIndicatorRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_focus_indicator',
    '[require_focus_indicator] GestureDetector or InkWell lacks visible focus indicator. Keyboard and assistive technology users cannot determine which element currently has focus, preventing effective navigation and interaction with your application. {v5}',
    correctionMessage:
        'Wrap the interactive widget in a Focus widget with a FocusNode, then show visual feedback (border, background color, or outline) when hasFocus is true to indicate keyboard focus state.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      // InkWell/InkResponse are focusable by default and paint a focus
      // highlight (focusColor / theme overlay), so only GestureDetector,
      // which has neither, needs an explicit Focus indicator.
      if (typeName != 'GestureDetector') return;

      // Check if has tap handler
      bool hasTapHandler = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'onTap' || name == 'onPressed') {
            hasTapHandler = true;
            break;
          }
        }
      }

      if (!hasTapHandler) return;

      // FP fix: an empty `onTap` only absorbs taps; focusing it does nothing.
      if (isTapAbsorberOnly(node.argumentList)) return;

      // Check if wrapped in Focus widget
      if (_hasFocusAncestor(node)) return;

      // FP fix: a tap target inside a map Marker, or under a
      // Semantics(button: true) wrapper, has no keyboard focus chrome by
      // design (touch map) and the parent already exposes the button role.
      if (isMarkerOrSemanticButtonTapTarget(node)) return;

      reporter.atNode(node.constructorName, code);
    });
  }

  bool _hasFocusAncestor(AstNode node) {
    AstNode? current = node.parent;
    int depth = 0;

    while (current != null && depth < 5) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (typeName == 'Focus' || typeName == 'FocusableActionDetector') {
          return true;
        }
      }
      current = current.parent;
      depth++;
    }
    return false;
  }
}

/// Warns when repeating animation may flash more than 3 times per second.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// Rapidly flashing content can trigger seizures in photosensitive users.
/// WCAG 2.3.1 requires no more than 3 flashes per second. A "flash" requires
/// alternating between states, so only repeating animations can cause flashing.
/// Single-direction animations (forward, reverse, animateTo) are not flagged.
///
/// **BAD:**
/// ```dart
/// AnimationController(
///   duration: Duration(milliseconds: 100), // 10 flashes/second!
/// )..repeat(reverse: true);
/// ```
///
/// **GOOD:**
/// ```dart
/// // Slow repeat is safe
/// AnimationController(
///   duration: Duration(milliseconds: 500), // 2 flashes/second
/// )..repeat(reverse: true);
///
/// // Single-direction animations don't flash
/// AnimationController(
///   duration: Duration(milliseconds: 100),
/// )..forward(); // OK - runs once, no flashing
/// ```
///
/// **Quick fix available:** Increases duration to 333ms (minimum safe threshold).
class AvoidFlashingContentRule extends SaropaLintRule {
  AvoidFlashingContentRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        IncreaseAnimationDurationFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_flashing_content',
    '[avoid_flashing_content] Flashing >3Hz can trigger seizures in users '
        'with photosensitive epilepsy. WCAG 2.3.1 compliance required. {v4}',
    correctionMessage:
        'Increase duration to at least 333ms to stay under 3 flashes/second.',
    // SEV-01 (upgraded to ERROR): requires a literal repeat(reverse: true) with
    // a literal sub-333ms Duration on a resolved AnimationController — real flash.
    severity: DiagnosticSeverity.ERROR,
  );
  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'AnimationController') return;

      // Only flag if animation repeats (actual flashing requires alternation)
      if (!_hasRepeatCascade(node)) return;

      // Check duration argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'duration') {
          final int? millis = _extractMilliseconds(arg.argumentExpression);
          if (millis != null && millis > 0 && millis < 333) {
            reporter.atNode(arg);
          }
        }
      }
    });
  }

  /// Check for cascade like `AnimationController(...)..repeat(reverse: true)`.
  ///
  /// WCAG flashing is repeated luminance REVERSAL: the screen must alternate
  /// between two states multiple times per second. Only `repeat(reverse: true)`
  /// produces that alternation (0->1->0->1...). A bare `repeat()` (no reverse)
  /// is a sawtooth — it ramps 0->1 then jump-cuts back to 0 and ramps again,
  /// which drives continuous-forward motion (a spinner, marquee, or progress
  /// sweep), not an alternating flash. Flagging bare `repeat()` at ERROR would
  /// break the build for every fast continuous-rotation loader, so require an
  /// explicit `reverse: true` argument before treating the loop as flashing.
  bool _hasRepeatCascade(InstanceCreationExpression node) {
    final AstNode? parent = node.parent;
    if (parent is! CascadeExpression) return false;
    if (parent.target != node) return false;

    for (final Expression section in parent.cascadeSections) {
      if (section is MethodInvocation &&
          section.methodName.name == 'repeat' &&
          _repeatReversesDirection(section)) {
        return true;
      }
    }
    return false;
  }

  /// True only when `repeat` is called with `reverse: true` literally.
  ///
  /// A non-literal reverse value (a variable, a const reference, a ternary)
  /// is unknowable statically; treating those as flashing would let an ERROR
  /// false-fire on `repeat(reverse: someRuntimeFlag)`, so they are not flagged.
  bool _repeatReversesDirection(MethodInvocation repeatCall) {
    for (final Argument arg in repeatCall.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'reverse') {
        final Expression value = arg.argumentExpression;
        return value is BooleanLiteral && value.value;
      }
    }
    return false;
  }

  /// Extract milliseconds from a Duration constructor expression.
  int? _extractMilliseconds(Expression duration) {
    if (duration is! InstanceCreationExpression) return null;

    final String durationTypeName = duration.constructorName.type.name.lexeme;
    if (durationTypeName != 'Duration') return null;

    for (final Argument durationArg in duration.argumentList.arguments) {
      if (durationArg is NamedArgument &&
          durationArg.name.lexeme == 'milliseconds') {
        final Expression millisExpr = durationArg.argumentExpression;
        if (millisExpr is IntegerLiteral) {
          return millisExpr.value;
        }
      }
    }
    return null;
  }
}

/// Quick fix to increase animation duration to 333ms (WCAG 2.3.1 compliant).

/// Warns when touch targets have insufficient spacing.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Touch targets that are too close together make it difficult for
/// users with motor impairments to tap the correct target.
/// Recommended minimum spacing is 8dp.
///
/// **BAD:**
/// ```dart
/// Row(children: [
///   IconButton(onPressed: _action1, icon: Icon(Icons.add)),
///   IconButton(onPressed: _action2, icon: Icon(Icons.remove)),
/// ])
/// ```
///
/// **GOOD:**
/// ```dart
/// Row(children: [
///   IconButton(onPressed: _action1, icon: Icon(Icons.add)),
///   SizedBox(width: 8),
///   IconButton(onPressed: _action2, icon: Icon(Icons.remove)),
/// ])
/// ```
class PreferAdequateSpacingRule extends SaropaLintRule {
  PreferAdequateSpacingRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_adequate_spacing',
    '[prefer_adequate_spacing] Adjacent interactive buttons detected without spacing. Users may accidentally tap the wrong button, especially those with motor impairments or using touch interfaces where precision is limited. {v2}',
    correctionMessage:
        'Add SizedBox(width: 8) or SizedBox(height: 8) between adjacent touch targets to provide adequate spacing and reduce accidental taps. Consider 16px spacing for better accessibility compliance.',
    severity: DiagnosticSeverity.INFO,
  );

  // Interactive widgets that are touch targets
  static const Set<String> _touchTargets = <String>{
    'IconButton',
    'TextButton',
    'ElevatedButton',
    'OutlinedButton',
    'FloatingActionButton',
    'GestureDetector',
    'InkWell',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addListLiteral((ListLiteral node) {
      // Check if this is likely a children list
      final AstNode? parent = node.parent;
      if (parent is! NamedArgument) return;
      if (parent.name.lexeme != 'children') return;

      // Check for adjacent touch targets
      bool lastWasTouchTarget = false;

      for (final CollectionElement element in node.elements) {
        if (element is InstanceCreationExpression) {
          final String typeName = element.constructorName.type.name.lexeme;
          final bool isTouchTarget = _touchTargets.contains(typeName);

          if (lastWasTouchTarget && isTouchTarget) {
            reporter.atNode(element);
          }

          lastWasTouchTarget = isTouchTarget;

          // SizedBox resets the pattern
          if (typeName == 'SizedBox' || typeName == 'Padding') {
            lastWasTouchTarget = false;
          }
        }
      }
    });
  }
}

/// Warns when animation plays without respecting user's reduce motion preference.
///
/// Since: v2.0.0 | Updated: v17.15.3 | Rule version: v7
///
/// Users with vestibular disorders may have enabled "Reduce Motion" in their
/// accessibility settings. Respect this preference for non-essential animations.
///
/// **BAD:**
/// ```dart
/// AnimatedContainer(
///   duration: Duration(milliseconds: 500),
///   ...
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// AnimatedContainer(
///   duration: MediaQuery.of(context).disableAnimations
///       ? Duration.zero
///       : Duration(milliseconds: 500),
///   ...
/// )
/// ```
class AvoidMotionWithoutReduceRule extends SaropaLintRule {
  AvoidMotionWithoutReduceRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_motion_without_reduce',
    '[avoid_motion_without_reduce] Animation should respect disableAnimations preference. Users with vestibular disorders may have enabled "Reduce Motion" in their accessibility settings. Respect this preference for non-essential animations. {v7}',
    correctionMessage:
        'Check MediaQuery.disableAnimations and reduce/skip animation if true. Test with VoiceOver (iOS) and TalkBack (Android) to verify the change improves accessibility.',
    severity: DiagnosticSeverity.INFO,
  );

  // Animated widgets that should respect reduce motion
  static const Set<String> _animatedWidgets = <String>{
    'AnimatedContainer',
    'AnimatedOpacity',
    'AnimatedPositioned',
    'AnimatedSize',
    'AnimatedCrossFade',
    'AnimatedSwitcher',
    'SlideTransition',
    'FadeTransition',
    'ScaleTransition',
    'RotationTransition',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_animatedWidgets.contains(typeName)) return;

      // Check if duration references a reduce-motion preference. FP fix: the
      // old literal `contains` checks missed project helpers such as
      // `MotionPreferenceUtils.isMotionReduced(context)`, so correctly gated
      // durations were reported. Use the shared name pattern (also covers
      // `isMotionReduced`, `reducedMotion`, `reduceMotion`) instead.
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'duration') {
          // FP fix: `final d = off ? Duration.zero : ...; duration: d` was
          // reported because only the identifier `d` was examined. The checks
          // below also run on the local's initializer, through any chain of
          // aliases (`final b = a; duration: b`).
          final List<Expression> chain = _fixedLocalChain(
            arg.argumentExpression,
          );
          final Expression value = chain.last;
          // A ternary with a zero branch is judged by which branch is zero.
          // This runs before the name checks, which accept any mention of the
          // preference and so passed `reduceMotion ? long : Duration.zero`.
          final bool? isGated = _zeroTernaryVerdict(value);
          if (isGated == true) return;
          // Not a zero ternary: fall back to the name of the value. Every name
          // along the chain counts: a local called `reducedMotionFade` is
          // accepted when used directly, so aliasing it must not change that.
          if (isGated == null &&
              chain.any(
                (Expression step) =>
                    reducedMotionPreferencePattern.hasMatch(step.toSource()),
              )) {
            return; // Good - respects preference
          }
          // An explicit zero duration is already "no motion"; nothing to gate.
          // Checked on the AST so `const Duration.zero` / parenthesized forms
          // are tolerated, not just the exact source text `Duration.zero`.
          if (_isDurationZero(value)) return;
        }
      }

      // FP fix: a transition driven by a constant animation
      // (`AlwaysStoppedAnimation`, `kAlwaysCompleteAnimation`,
      // `kAlwaysDismissedAnimation`) paints a fixed frame; nothing moves, so
      // there is no motion for Reduce Motion to cut.
      if (typeName.endsWith('Transition') && _hasConstantAnimation(node)) {
        return;
      }

      // FP fix: `if (reduceMotion) return child;` before the widget (or the
      // same with `duration == Duration.zero`) means the animation is never
      // built when motion is off, though its own arguments say nothing.
      if (_followsNoMotionExit(node)) return;

      // Transition widgets are driven by a controller; if the enclosing
      // declaration reads the reduced-motion preference or settles the
      // controller through a helper, the motion is already handled.
      // FP fix: only ClassDeclaration was searched, so a gated transition in an
      // extension, mixin, enum, extension type or top-level function was
      // always reported. The enclosing top-level member covers all of them and
      // still excludes guards in sibling declarations.
      if (typeName.endsWith('Transition')) {
        final AstNode? declaration = node.thisOrAncestorMatching(
          (AstNode ancestor) => ancestor.parent is CompilationUnit,
        );
        if (declaration != null) {
          final _ReducedMotionIdentifierFinder finder =
              _ReducedMotionIdentifierFinder();
          declaration.accept(finder);
          if (finder.found) return;
        }
      }

      reporter.atNode(node.constructorName, code);
    });
  }

  /// Named arguments that carry the driving animation of a `*Transition`.
  static const Set<String> _drivingArguments = <String>{
    'opacity',
    'position',
    'scale',
    'turns',
    'sizeFactor',
  };

  /// Identifiers of Flutter's constant animations.
  static const Set<String> _constantAnimationNames = <String>{
    'kAlwaysCompleteAnimation',
    'kAlwaysDismissedAnimation',
  };

  /// True when the transition's driving argument is a constant animation that
  /// can never move: `AlwaysStoppedAnimation(...)` (with or without `const`)
  /// or `kAlwaysCompleteAnimation` / `kAlwaysDismissedAnimation`.
  static bool _hasConstantAnimation(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is! NamedArgument ||
          !_drivingArguments.contains(arg.name.lexeme)) {
        continue;
      }
      // Follow `final still = AlwaysStoppedAnimation(x);` to the constant.
      final Expression value = _fixedLocalChain(
        arg.argumentExpression,
      ).last.unParenthesized;
      // A constructed animation is constant only for this one class.
      if (value is InstanceCreationExpression) {
        return value.constructorName.type.name.lexeme ==
            'AlwaysStoppedAnimation';
      }
      final String? name = switch (value) {
        SimpleIdentifier() => value.name,
        PrefixedIdentifier() => value.identifier.name,
        _ => null,
      };
      return name != null && _constantAnimationNames.contains(name);
    }
    return false;
  }

  /// [expression] followed by each initializer reached through `final` or
  /// `const` locals, so the last entry is the value to judge.
  ///
  /// The visited set stops a self-referencing chain (`final a = b; final b =
  /// a;` does not compile, but is still analyzed while being typed).
  static List<Expression> _fixedLocalChain(Expression expression) {
    final List<Expression> chain = <Expression>[expression];
    final Set<Element> visited = <Element>{};
    Expression? next = _fixedLocalValue(expression, visited);
    while (next != null) {
      chain.add(next);
      next = _fixedLocalValue(next, visited);
    }
    return chain;
  }

  /// The initializer of the `final` or `const` local that [expression] names,
  /// or null when it names anything else or a local already in [visited].
  ///
  /// Reassignable locals are excluded because a later assignment can replace
  /// the gated value. Fields and top-level variables are out of scope.
  static Expression? _fixedLocalValue(
    Expression expression,
    Set<Element> visited,
  ) {
    final Expression read = expression.unParenthesized;
    if (read is! SimpleIdentifier) return null;
    final Element? element = read.element;
    if (element is! LocalVariableElement) return null;
    if (!element.isFinal && !element.isConst) return null;
    // `add` returns false on a repeat, which is the cycle.
    if (!visited.add(element)) return null;
    // Null for a `late final` assigned later, so it stays reported.
    return sameUnitVariable(read, element)?.initializer;
  }

  /// Whether the zero branch of a ternary [duration] is the one taken when
  /// motion is reduced. Null when [duration] is not a ternary with a zero
  /// branch, so the caller's other checks apply.
  static bool? _zeroTernaryVerdict(Expression duration) {
    final Expression value = duration.unParenthesized;
    if (value is! ConditionalExpression) return null;
    // A branch may name the zero through a `const none = Duration.zero`.
    final bool zeroThen = _isDurationZero(
      _fixedLocalChain(value.thenExpression).last,
    );
    final bool zeroElse = _isDurationZero(
      _fixedLocalChain(value.elseExpression).last,
    );
    if (!zeroThen && !zeroElse) return null;
    // Zero on both sides never animates, whatever the condition says.
    if (zeroThen && zeroElse) return true;
    final bool? whenReduced = _ReducedMotionPolarity().of(value.condition);
    // Unknown condition: nothing proves the zero branch is the reduced one.
    return whenReduced != null && whenReduced == zeroThen;
  }

  /// True when an earlier `if` in an enclosing block returns (or throws)
  /// whenever motion is off, so [node] only runs when motion is allowed.
  static bool _followsNoMotionExit(InstanceCreationExpression node) {
    Expression? duration;
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'duration') {
        duration = arg.argumentExpression;
      }
    }
    return hasDominatingEarlyExitGuard(
      node,
      predicate: (Expression condition) =>
          _isNoMotionCondition(condition, duration),
      // The branch must END by leaving; a conditional `return` buried inside
      // it would let execution fall through to the animation.
      exitTest: endsWithEarlyExit,
    );
  }

  /// True when [condition] being false guarantees motion is wanted: a
  /// positive reduce-motion test, or `d == Duration.zero` for the same `d`
  /// the widget animates with.
  ///
  /// Polarity matters: after `if (!reduceMotion) return x;` the remaining
  /// code runs only when motion is reduced, and `reduceMotion && other` can
  /// be false while motion is reduced. Neither is accepted.
  static bool _isNoMotionCondition(Expression condition, Expression? duration) {
    if (condition is ParenthesizedExpression) {
      return _isNoMotionCondition(condition.expression, duration);
    }
    if (condition is BinaryExpression) {
      final TokenType operator = condition.operator.type;
      final Expression left = condition.leftOperand;
      final Expression right = condition.rightOperand;
      if (operator == TokenType.BAR_BAR) {
        return _isNoMotionCondition(left, duration) ||
            _isNoMotionCondition(right, duration);
      }
      // `maybeOf(context)?.disableAnimations ?? false`.
      if (operator == TokenType.QUESTION_QUESTION) {
        return _isNoMotionCondition(left, duration);
      }
      if (operator == TokenType.EQ_EQ && duration != null) {
        return (_isDurationZero(right) && _isSameValue(left, duration)) ||
            (_isDurationZero(left) && _isSameValue(right, duration));
      }
      return false;
    }
    // FP fix: a bool flag named just `reduce` (`if (reduce) return child;`)
    // was not credited, because the shared pattern needs `Motion` in the
    // name. Accepted only here, in the early-exit condition, and only as a
    // bool variable or property read: `list.reduce(...)` is the Iterable
    // method, and adding `reduce` to the shared pattern would make every
    // declaration that calls `Iterable.reduce` look motion-aware.
    if (_isBareReduceFlag(condition)) return true;
    // Only a name that reads as the preference itself.
    final String? name = switch (condition) {
      SimpleIdentifier() => condition.name,
      PrefixedIdentifier() => condition.identifier.name,
      PropertyAccess() => condition.propertyName.name,
      MethodInvocation() => condition.methodName.name,
      _ => null,
    };
    return name != null && reducedMotionPreferencePattern.hasMatch(name);
  }

  /// True for a `bool` read named exactly `reduce`: a variable/parameter, or
  /// a property such as `widget.reduce`. Method calls are excluded (the
  /// `Iterable.reduce` method), and the static type must be `bool` so an
  /// unrelated field that happens to be named `reduce` does not qualify.
  static bool _isBareReduceFlag(Expression condition) {
    final String? name = switch (condition) {
      SimpleIdentifier() => condition.name,
      PrefixedIdentifier() => condition.identifier.name,
      PropertyAccess() => condition.propertyName.name,
      _ => null,
    };
    if (name != 'reduce') return false;
    return condition.staticType?.isDartCoreBool ?? false;
  }

  /// True when both expressions read the same variable or property
  /// (`duration`, `widget.duration`). Calls and constructions are excluded:
  /// two evaluations of them need not agree.
  static bool _isSameValue(Expression a, Expression b) {
    final bool isRead =
        a is SimpleIdentifier || a is PrefixedIdentifier || a is PropertyAccess;
    return isRead && a.toSource() == b.toSource();
  }

  /// True for `Duration.zero` in any spelling: bare, parenthesized, or with a
  /// `const` keyword (parsed as a named constructor call).
  static bool _isDurationZero(Expression expr) {
    Expression current = expr;
    while (current is ParenthesizedExpression) {
      current = current.expression;
    }
    if (current is PrefixedIdentifier) {
      return current.prefix.name == 'Duration' &&
          current.identifier.name == 'zero';
    }
    if (current is PropertyAccess) {
      final Expression? target = current.target;
      return target is SimpleIdentifier &&
          target.name == 'Duration' &&
          current.propertyName.name == 'zero';
    }
    if (current is InstanceCreationExpression) {
      return current.constructorName.type.name.lexeme == 'Duration' &&
          current.constructorName.name?.name == 'zero';
    }
    return false;
  }
}

/// Works out what a condition evaluates to while reduced motion is on: `true`,
/// `false`, or null when that cannot be told from the code.
///
/// Use one instance per condition: it remembers the variables already
/// followed so that self-referencing definitions terminate.
class _ReducedMotionPolarity {
  /// Variables and getters already followed.
  final Set<String> _followed = <String>{};

  /// The value of [condition] under reduced motion.
  bool? of(Expression condition) {
    final Expression read = condition.unParenthesized;
    if (read is PrefixExpression) {
      // `!x` flips; no other prefix operator yields a usable bool.
      return read.operator.type == TokenType.BANG
          ? _negate(of(read.operand))
          : null;
    }
    // `flag!` has the value of `flag`.
    if (read is PostfixExpression) return of(read.operand);
    if (read is BinaryExpression) return _ofBinary(read);
    return _ofRead(read);
  }

  /// Combines the two sides of [node] according to its operator.
  bool? _ofBinary(BinaryExpression node) {
    final TokenType operator = node.operator.type;
    final Expression right = node.rightOperand.unParenthesized;
    final bool? left = of(node.leftOperand);
    // `maybeOf(context)?.disableAnimations ?? false`.
    if (operator == TokenType.QUESTION_QUESTION) return left;
    // `flag == false` and `flag != true` are negations.
    if (operator == TokenType.EQ_EQ || operator == TokenType.BANG_EQ) {
      if (right is! BooleanLiteral) return null;
      final bool same = right.value == (operator == TokenType.EQ_EQ);
      return same ? left : _negate(left);
    }
    // One true side settles `||`; one false side settles `&&`. Otherwise both
    // sides must agree, so `reduced && other` stays unknown.
    if (operator != TokenType.BAR_BAR &&
        operator != TokenType.AMPERSAND_AMPERSAND) {
      return null;
    }
    final bool settles = operator == TokenType.BAR_BAR;
    final bool? other = of(right);
    if (left == settles || other == settles) return settles;
    return left == !settles && other == !settles ? !settles : null;
  }

  /// A variable, property or call: true when its name is the preference,
  /// otherwise whatever its definition says.
  bool? _ofRead(Expression read) {
    final String? name = switch (read) {
      SimpleIdentifier() => read.name,
      PrefixedIdentifier() => read.identifier.name,
      PropertyAccess() => read.propertyName.name,
      MethodInvocation() => read.methodName.name,
      _ => null,
    };
    if (name == null) return null;
    if (reducedMotionPreferencePattern.hasMatch(name)) return true;
    // `ref.watch(reducedMotionProvider)`: the argument names the preference.
    if (read is MethodInvocation) {
      // Only an unqualified call can be a helper declared alongside.
      return _ofArguments(read) ??
          (read.target == null ? _ofDefinition(read, name) : null);
    }
    // A bool named just `reduce` is the flag, as in the early-exit check.
    if (name == 'reduce' && (read.staticType?.isDartCoreBool ?? false)) {
      return true;
    }
    // `reducedMotion.value` on a notifier reads the notifier's preference.
    if (name == 'value' && read is PrefixedIdentifier) return of(read.prefix);
    return _ofDefinition(read, name);
  }

  /// The first argument of [call] with a known value, if any.
  bool? _ofArguments(MethodInvocation call) {
    for (final Argument argument in call.argumentList.arguments) {
      final bool? result = of(argument.argumentExpression);
      if (result != null) return result;
    }
    return null;
  }

  /// Follows [name] to what defines it inside the enclosing top-level
  /// declaration: a local or field initializer, an assignment, or the return
  /// value of a getter or method.
  bool? _ofDefinition(Expression read, String name) {
    // A repeat means the definitions refer to each other.
    if (!_followed.add(name)) return null;
    final AstNode? declaration = read.thisOrAncestorMatching(
      (AstNode ancestor) => ancestor.parent is CompilationUnit,
    );
    if (declaration == null) return null;
    final _DefinitionCollector collector = _DefinitionCollector(name);
    declaration.accept(collector);
    // Definitions that say nothing (`bool off = false;`) are ignored, but two
    // that contradict each other leave the value unknown.
    final Set<bool> known = collector.values.map(of).nonNulls.toSet();
    return known.length == 1 ? known.single : null;
  }

  /// Logical not, keeping unknown as unknown.
  static bool? _negate(bool? value) => value == null ? null : !value;
}

/// Gathers every expression that gives [name] its value.
class _DefinitionCollector extends RecursiveAstVisitor<void> {
  _DefinitionCollector(this.name);

  /// The variable or getter being looked up.
  final String name;

  /// Initializers, assigned values and returned values found for [name].
  final List<Expression> values = <Expression>[];

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final Expression? initializer = node.initializer;
    // Declarations without an initializer are covered by their assignments.
    if (node.name.lexeme == name && initializer != null) {
      values.add(initializer);
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression target = node.leftHandSide;
    final String? assigned = switch (target) {
      SimpleIdentifier() => target.name,
      PropertyAccess() => target.propertyName.name,
      _ => null,
    };
    // Compound assignments (`||=`, `??=`) do not give the whole value.
    if (assigned == name && node.operator.type == TokenType.EQ) {
      values.add(node.rightHandSide);
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    final FunctionBody body = node.body;
    // A setter returns nothing; other members count when their name matches.
    if (!node.isSetter && node.name.lexeme == name) {
      // Only `=> x` and `{ return x; }`: longer bodies have no single value.
      final Expression? returned = switch (body) {
        ExpressionFunctionBody() => body.expression,
        BlockFunctionBody(block: Block(statements: [ReturnStatement r])) =>
          r.expression,
        _ => null,
      };
      if (returned != null) values.add(returned);
    }
    super.visitMethodDeclaration(node);
  }
}

/// Single source of truth for reduce-motion names, shared by the rule's
/// duration check and the declaration-wide identifier finder. Includes
/// `motionReduced` so project helpers named `isMotionReduced` are recognized
/// (previously a false positive). Public so unit tests can exercise it.
final RegExp reducedMotionPreferencePattern = RegExp(
  // Identifier-boundary anchored: a name must start the identifier (or a
  // camelCase hump) and not continue into lowercase letters, so
  // `unreducedMotionDuration` (starts mid-word, lowercase `r`) no longer
  // matches while `isMotionReduced` / `shouldReduceMotion` still do.
  // Alternative A: first letter at an identifier start (any case).
  // Alternative B: capitalized hump preceded by a lowercase letter or digit.
  r'(?:(?<![A-Za-z0-9])(?:[dD]isableAnimations|[aA]ccessibleNavigation|'
  r'[rR]educed?Motion|[mM]otionReduced)'
  r'|(?<=[a-z0-9])(?:DisableAnimations|AccessibleNavigation|'
  r'ReducedMotion|ReduceMotion|MotionReduced))(?![a-z])',
);

/// Finds an identifier (never a comment or string) naming the reduced-motion
/// preference or a `settle` helper (`toastPlayOrSettle`, not `settlement`).
class _ReducedMotionIdentifierFinder extends RecursiveAstVisitor<void> {
  // `settle` as a whole camelCase/snake word: not `settlement`.
  static final RegExp _settle = RegExp(
    r'(?<![a-zA-Z])settle(?![a-z])|Settle(?![a-z])',
  );

  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (reducedMotionPreferencePattern.hasMatch(node.name) ||
        _settle.hasMatch(node.name)) {
      found = true;
    }
  }
}

/// Warns when Icon widget is used without a semanticLabel for accessibility.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v2
///
/// Icons without semanticLabel are invisible to screen readers. Provide a
/// semanticLabel to describe the icon's meaning or purpose.
///
/// **BAD:**
/// ```dart
/// Icon(Icons.add)
/// Icon(Icons.home)
/// ```
///
/// **GOOD:**
/// ```dart
/// Icon(Icons.add, semanticLabel: 'Add item')
/// Icon(Icons.home, semanticLabel: 'Home')
/// // Or for decorative icons that should be ignored:
/// Semantics(
///   excludeSemantics: true,
///   child: Icon(Icons.star),
/// )
/// ```
class RequireSemanticLabelIconsRule extends SaropaLintRule {
  RequireSemanticLabelIconsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_semantic_label_icons',
    '[require_semantic_label_icons] Icon child element is missing a semanticLabel, making it invisible or meaningless to screen readers and assistive technologies. All icons that convey information or actions in the widget tree must have a descriptive semanticLabel for accessibility compliance. {v2}',
    correctionMessage:
        "Add a semanticLabel property to your Icon child element describing its meaning or purpose (e.g., semanticLabel: 'Add item'). This ensures screen readers can announce the icon to users with visual impairments.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'Icon') return;

      bool hasSemanticLabel = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'semanticLabel') {
            hasSemanticLabel = true;
            break;
          }
        }
      }

      if (!hasSemanticLabel) {
        // Check if wrapped in ExcludeSemantics or Semantics with excludeSemantics: true
        // Also skip decorative icons whose owning widget already carries a
        // text label (FP: a semanticLabel would make screen readers announce
        // the name twice, e.g. "Focus, Focus").
        if (!_hasSemanticExclusion(node) &&
            !isDecorativeBesideTextLabel(node)) {
          reporter.atNode(node.constructorName, code);
        }
      }
    });
  }

  /// Argument names through which an icon is slotted into a labeled widget.
  static const Set<String> _iconSlotNames = <String>{
    'icon',
    'prefixIcon',
    'suffixIcon',
    'leading',
  };

  /// Sibling argument names that supply the visible text label.
  static const Set<String> _labelSlotNames = <String>{
    'label',
    'labelText',
    'title',
    'child',
  };

  /// True when [iconNode] is passed via an icon slot (`icon:`, `prefixIcon:`,
  /// `suffixIcon:`, `leading:`) of a widget/decoration that also has a
  /// sibling text label (`label:`/`title:`/`child:` holding a `Text`, or
  /// `labelText:`). Such an icon is decorative: the label already names it,
  /// so requiring semanticLabel would cause a duplicate announcement.
  ///
  /// Purely syntactic (names only, no element lookup) so it behaves the same
  /// in resolved analyzer runs and unresolved `scan` runs, and so it can be
  /// unit-tested with `parseString`.
  static bool isDecorativeBesideTextLabel(AstNode iconNode) {
    // The icon must be the direct value of a named argument in an icon slot.
    final AstNode? slot = iconNode.parent;
    if (slot is! NamedArgument || !_iconSlotNames.contains(slot.name.lexeme)) {
      return false;
    }

    // Owner may be a constructor call (resolved) or a method-style call such
    // as `FilledButton.icon(...)` before resolution rewrites it.
    final AstNode? list = slot.parent;
    if (list is! ArgumentList) return false;

    for (final Argument sibling in list.arguments) {
      if (sibling is! NamedArgument || identical(sibling, slot)) continue;
      final String name = sibling.name.lexeme;
      if (!_labelSlotNames.contains(name)) continue;
      final Expression value = sibling.argumentExpression;
      // labelText is a plain String: any non-null value names the field.
      if (name == 'labelText' && value is! NullLiteral) return true;
      if (_isTextWidget(value)) return true;
    }
    return false;
  }

  /// True for `Text(...)` / `Text.rich(...)` in either AST shape (the parser
  /// yields a MethodInvocation until resolution creates an instance creation).
  static bool _isTextWidget(Expression expr) {
    if (expr is InstanceCreationExpression) {
      return expr.constructorName.type.name.lexeme == 'Text';
    }
    if (expr is MethodInvocation) {
      final Expression? target = expr.target;
      if (target == null) return expr.methodName.name == 'Text';
      return target is SimpleIdentifier && target.name == 'Text';
    }
    return false;
  }

  bool _hasSemanticExclusion(AstNode node) {
    AstNode? current = node.parent;
    int depth = 0;

    while (current != null && depth < 5) {
      if (current is InstanceCreationExpression) {
        final String? typeName = current.constructorName.type.element?.name;

        // Check for ExcludeSemantics widget
        if (typeName == 'ExcludeSemantics') {
          return true;
        }

        // Check for Semantics with excludeSemantics: true
        if (typeName == 'Semantics') {
          for (final Argument arg in current.argumentList.arguments) {
            if (arg is NamedArgument && arg.name.lexeme == 'excludeSemantics') {
              final expr = arg.argumentExpression;
              if (expr is BooleanLiteral && expr.value) return true;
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

/// Warns when Image widget lacks semanticLabel or excludeFromSemantics.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v2
///
/// Images need descriptions for screen reader users. Either provide a
/// semanticLabel describing the image content, or explicitly mark decorative
/// images with excludeFromSemantics: true.
///
/// **BAD:**
/// ```dart
/// Image.network('https://example.com/photo.jpg')
/// Image.asset('assets/logo.png')
/// Image(image: AssetImage('assets/icon.png'))
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.network(
///   'https://example.com/photo.jpg',
///   semanticLabel: 'Profile photo of user',
/// )
/// // For decorative images:
/// Image.asset(
///   'assets/decoration.png',
///   excludeFromSemantics: true,
/// )
/// ```
class RequireAccessibleImagesRule extends SaropaLintRule {
  RequireAccessibleImagesRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_accessible_images',
    '[require_accessible_images] Image element lacks accessibility handling, making it invisible to screen readers and users with visual impairments. Without a semanticLabel describing the image content, assistive technologies skip over it entirely, leaving users unable to understand the visual context. This violates WCAG 1.1.1 (Non-text Content), which requires all meaningful images to have a text alternative. {v2}',
    correctionMessage:
        "Add semanticLabel: 'description' or excludeFromSemantics: true for decorative images.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check Image constructor calls
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (!isFlutterWidgetNamed(node.constructorName.type.element, 'Image')) {
        return;
      }

      if (!_hasAccessibilityHandling(node.argumentList.arguments)) {
        reporter.atNode(node.constructorName, code);
      }
    });

    // Check Image.network, Image.asset, Image.file, Image.memory factory methods
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      final Expression? target = node.target;

      if (target is! SimpleIdentifier || target.name != 'Image') return;
      if (!isFlutterWidgetNamed(elementFromAstIdentifier(target), 'Image')) {
        return;
      }

      if (!<String>{
        'network',
        'asset',
        'file',
        'memory',
      }.contains(methodName)) {
        return;
      }

      if (!_hasAccessibilityHandling(node.argumentList.arguments)) {
        reporter.atNode(node.methodName, code);
      }
    });
  }

  bool _hasAccessibilityHandling(NodeList<Argument> arguments) {
    bool hasSemanticLabel = false;
    bool hasExcludeFromSemantics = false;

    for (final Argument arg in arguments) {
      if (arg is NamedArgument) {
        final String name = arg.name.lexeme;
        if (name == 'semanticLabel') {
          hasSemanticLabel = true;
        }
        if (name == 'excludeFromSemantics') {
          final expr = arg.argumentExpression;
          if (expr is BooleanLiteral) {
            hasExcludeFromSemantics = expr.value;
          }
        }
      }
    }

    return hasSemanticLabel || hasExcludeFromSemantics;
  }
}

/// Warns when video or audio widgets have autoPlay: true enabled.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v2
///
/// Auto-playing media can be disorienting and problematic for users with
/// vestibular disorders, cognitive disabilities, or those using screen readers.
/// Users should have control over when media plays.
///
/// **BAD:**
/// ```dart
/// VideoPlayer(
///   autoPlay: true,
///   ...
/// )
/// AudioPlayer(
///   autoPlay: true,
///   ...
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// VideoPlayer(
///   autoPlay: false,
///   ...
/// )
/// // Or without autoPlay (defaults to false in most players)
/// VideoPlayer(...)
/// ```
class AvoidAutoPlayMediaRule extends SaropaLintRule {
  AvoidAutoPlayMediaRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_auto_play_media',
    '[avoid_auto_play_media] Media that auto-plays on page load can be disorienting, distracting, or even harmful for users with disabilities, especially those with cognitive or sensory sensitivities. Auto-play also reduces user control and can violate accessibility guidelines. {v2}',
    correctionMessage:
        'Set autoPlay: false for all video and audio widgets. Allow users to start media playback manually, and provide clear controls for play, pause, and stop. Audit your codebase for autoPlay usage and document this requirement in your team’s accessibility checklist.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Common video/audio player widget names
  static const Set<String> _mediaWidgets = <String>{
    'VideoPlayer',
    'VideoPlayerController',
    'AudioPlayer',
    'AudioPlayerController',
    'Chewie',
    'ChewieController',
    'BetterPlayer',
    'BetterPlayerController',
    'FlickVideoPlayer',
    'FlickManager',
    'VlcPlayer',
    'VlcPlayerController',
    'PodVideoPlayer',
    'PodPlayerController',
    'JustAudioPlayer',
    'AssetsAudioPlayer',
  };

  // Common parameter names for autoplay functionality
  static const Set<String> _autoPlayParams = <String>{
    'autoPlay',
    'autoplay',
    'autoStart',
    'autostart',
    'playOnInit',
    'playAutomatically',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      final String typeName = node.constructorName.type.name.lexeme;

      // Check if this is a media-related widget (by type name or constructor name)
      final bool isMediaWidget =
          _mediaWidgets.contains(constructorName) ||
          _mediaWidgets.contains(typeName) ||
          typeName.toLowerCase().contains('video') ||
          typeName.toLowerCase().contains('audio') ||
          typeName.toLowerCase().contains('player');

      if (!isMediaWidget) return;

      // Check for autoPlay parameter set to true
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String paramName = arg.name.lexeme;
          if (_autoPlayParams.contains(paramName)) {
            // Check if value is true
            final Expression value = arg.argumentExpression;
            if (value is BooleanLiteral && value.value) {
              reporter.atNode(arg);
            }
          }
        }
      }
    });

    // Also check method invocations for controller configurations
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check common configuration methods
      if (methodName == 'initialize' ||
          methodName == 'init' ||
          methodName == 'configure' ||
          methodName == 'setConfig') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument) {
            final String paramName = arg.name.lexeme;
            if (_autoPlayParams.contains(paramName)) {
              final Expression value = arg.argumentExpression;
              if (value is BooleanLiteral && value.value) {
                reporter.atNode(arg);
              }
            }
          }
        }
      }
    });
  }
}

// =============================================================================
// prefer_large_touch_targets
// =============================================================================

/// Touch targets should be at least 48x48 logical pixels for accessibility.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Small touch targets are difficult for users with motor impairments
/// or when using the app in challenging conditions.
///
/// **BAD:**
/// ```dart
/// GestureDetector(
///   child: Container(
///     width: 24,  // Too small!
///     height: 24,
///     child: Icon(Icons.close),
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// GestureDetector(
///   child: Container(
///     width: 48,  // Minimum accessible size
///     height: 48,
///     child: Icon(Icons.close),
///   ),
/// )
/// ```
class PreferLargeTouchTargetsRule extends SaropaLintRule {
  PreferLargeTouchTargetsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_large_touch_targets',
    '[prefer_large_touch_targets] Touch target is smaller than 48px. '
        'This makes it difficult for users with motor impairments. {v2}',
    correctionMessage:
        'Increase the touch target size to at least 48x48 '
        'logical pixels, or wrap in a larger touchable area.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Minimum recommended touch target size in logical pixels.
  static const double _minTouchSize = 48.0;

  /// Interactive widgets that need adequate touch targets.
  static const Set<String> _interactiveWidgets = <String>{
    'GestureDetector',
    'InkWell',
    'InkResponse',
    'IconButton',
    'TextButton',
    'ElevatedButton',
    'OutlinedButton',
    'FloatingActionButton',
    'Checkbox',
    'Radio',
    'Switch',
    'Slider',
    'Chip',
    'ActionChip',
    'FilterChip',
    'ChoiceChip',
    'InputChip',
    'PopupMenuButton',
    'DropdownButton',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_interactiveWidgets.contains(typeName)) return;

      // Check for explicit small size constraints
      double? width;
      double? height;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;

        final String paramName = arg.name.lexeme;
        final Expression value = arg.argumentExpression;

        if (paramName == 'width' && value is DoubleLiteral) {
          width = value.value;
        } else if (paramName == 'height' && value is DoubleLiteral) {
          height = value.value;
        } else if (paramName == 'width' && value is IntegerLiteral) {
          width = value.value?.toDouble();
        } else if (paramName == 'height' && value is IntegerLiteral) {
          height = value.value?.toDouble();
        } else if (paramName == 'iconSize' && value is DoubleLiteral) {
          // IconButton uses iconSize
          if (value.value < _minTouchSize) {
            reporter.atNode(arg);
          }
        } else if (paramName == 'iconSize' && value is IntegerLiteral) {
          if ((value.value ?? 0) < _minTouchSize) {
            reporter.atNode(arg);
          }
        } else if (paramName == 'constraints') {
          // Check BoxConstraints
          _checkBoxConstraints(arg.argumentExpression, reporter);
        }
      }

      // Report if explicit dimensions are too small
      if (width != null && width < _minTouchSize) {
        reporter.atNode(node);
      } else if (height != null && height < _minTouchSize) {
        reporter.atNode(node);
      }
    });
  }

  void _checkBoxConstraints(
    Expression expr,
    SaropaDiagnosticReporter reporter,
  ) {
    if (expr is! InstanceCreationExpression) return;

    final String typeName = expr.constructorName.type.name.lexeme;
    if (typeName != 'BoxConstraints') return;

    for (final Argument arg in expr.argumentList.arguments) {
      if (arg is! NamedArgument) continue;

      final String paramName = arg.name.lexeme;
      final Expression value = arg.argumentExpression;

      double? size;
      if (value is DoubleLiteral) {
        size = value.value;
      } else if (value is IntegerLiteral) {
        size = value.value?.toDouble();
      }

      if (size != null && size < _minTouchSize) {
        if (paramName == 'maxWidth' ||
            paramName == 'maxHeight' ||
            paramName == 'minWidth' ||
            paramName == 'minHeight') {
          reporter.atNode(arg);
        }
      }
    }
  }
}

// =============================================================================
// avoid_time_limits
// =============================================================================

/// Warns when timed interactions disadvantage users who need more time.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Auto-logout, disappearing toasts, and timed actions can be problematic
/// for users with cognitive or motor disabilities who need more time.
///
/// **BAD:**
/// ```dart
/// Timer(Duration(seconds: 3), () {
///   Navigator.of(context).pop(); // Auto-dismiss after 3 seconds
/// });
///
/// ScaffoldMessenger.of(context).showSnackBar(
///   SnackBar(
///     content: Text('Action completed'),
///     duration: Duration(seconds: 2), // Too short!
///   ),
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// // Allow user to dismiss manually, or use longer duration
/// ScaffoldMessenger.of(context).showSnackBar(
///   SnackBar(
///     content: Text('Action completed'),
///     duration: Duration(seconds: 10),
///     action: SnackBarAction(label: 'Dismiss', onPressed: () {}),
///   ),
/// );
/// ```
class AvoidTimeLimitsRule extends SaropaLintRule {
  AvoidTimeLimitsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_time_limits',
    '[avoid_time_limits] Short duration may disadvantage users who need '
        'more time. Consider longer durations or manual dismissal. {v2}',
    correctionMessage:
        'Use duration >= 10 seconds or provide manual dismiss option.',
    severity: DiagnosticSeverity.INFO,
  );

  // Minimum duration in seconds for accessibility
  static const int _minDurationSeconds = 5;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorName = node.constructorName.type.name.lexeme;
      if (constructorName != 'SnackBar' && constructorName != 'Toast') return;

      // Check for duration parameter
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'duration') {
          final durationValue = _extractDurationSeconds(arg.argumentExpression);
          if (durationValue != null && durationValue < _minDurationSeconds) {
            reporter.atNode(arg);
          }
        }
      }
    });

    // Also check Timer with auto-dismiss patterns
    context.addMethodInvocation((MethodInvocation node) {
      final target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Timer') return;

      // Check for short timers that might auto-dismiss
      if (node.argumentList.arguments.isNotEmpty) {
        final firstArg = node.argumentList.arguments.first;
        final durationValue = _extractDurationSeconds(
          firstArg.argumentExpression,
        );
        if (durationValue != null && durationValue < _minDurationSeconds) {
          // Check if callback contains navigation or dismiss
          if (node.argumentList.arguments.length >= 2) {
            final callback = node.argumentList.arguments[1];
            final callbackSource = callback.toSource();
            if (callbackSource.contains('pop') ||
                callbackSource.contains('dismiss') ||
                callbackSource.contains('hide') ||
                callbackSource.contains('close')) {
              reporter.atNode(node);
            }
          }
        }
      }
    });
  }

  int? _extractDurationSeconds(Expression expr) {
    if (expr is! InstanceCreationExpression) return null;

    final typeName = expr.constructorName.type.name.lexeme;
    if (typeName != 'Duration') return null;

    final constructorNameNode = expr.constructorName.name;
    if (constructorNameNode != null) {
      // Named constructor like Duration.seconds(5)
      for (final arg in expr.argumentList.arguments) {
        if (arg is IntegerLiteral) {
          if (constructorNameNode.name == 'seconds') {
            return arg.value;
          } else if (constructorNameNode.name == 'milliseconds') {
            return (arg.value ?? 0) ~/ 1000;
          }
        }
      }
    } else {
      // Positional constructor Duration(seconds: 5)
      for (final arg in expr.argumentList.arguments) {
        if (arg is NamedArgument) {
          final name = arg.name.lexeme;
          final value = arg.argumentExpression;
          if (value is IntegerLiteral) {
            if (name == 'seconds') {
              return value.value;
            } else if (name == 'milliseconds') {
              return (value.value ?? 0) ~/ 1000;
            }
          }
        }
      }
    }
    return null;
  }
}

// =============================================================================
// require_drag_alternatives
// =============================================================================

/// Warns when drag gestures lack button alternatives.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Drag gestures are difficult for users with motor disabilities.
/// Provide button alternatives for drag-to-reorder, swipe-to-delete, etc.
///
/// **BAD:**
/// ```dart
/// ReorderableListView(
///   children: items.map((item) => ListTile(key: Key(item.id))).toList(),
///   onReorder: (oldIndex, newIndex) => reorder(oldIndex, newIndex),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ReorderableListView(
///   children: items.map((item) => ListTile(
///     key: Key(item.id),
///     trailing: ReorderableDragStartListener(
///       index: items.indexOf(item),
///       child: IconButton(
///         icon: Icon(Icons.drag_handle),
///         onPressed: () => showReorderDialog(item),
///       ),
///     ),
///   )).toList(),
///   onReorder: (oldIndex, newIndex) => reorder(oldIndex, newIndex),
/// )
/// ```
class RequireDragAlternativesRule extends SaropaLintRule {
  RequireDragAlternativesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_drag_alternatives',
    '[require_drag_alternatives] `[HEURISTIC]` Drag-based widget without '
        'obvious button alternative. Some users cannot perform drag gestures. {v2}',
    correctionMessage: 'Provide button-based alternatives for drag operations.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;

      // Check for drag-based widgets
      if (constructorName != 'ReorderableListView' &&
          constructorName != 'Dismissible' &&
          constructorName != 'LongPressDraggable' &&
          constructorName != 'Draggable') {
        return;
      }

      // Check if there's an alternative mechanism nearby
      final parentSource = node.parent?.toSource() ?? '';

      // Look for button alternatives in nearby code
      final hasButtonAlternative =
          parentSource.contains('IconButton') ||
          parentSource.contains('ElevatedButton') ||
          parentSource.contains('TextButton') ||
          parentSource.contains('PopupMenuButton') ||
          parentSource.contains('showDialog') ||
          parentSource.contains('showModalBottomSheet');

      if (!hasButtonAlternative) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

// =============================================================================
// prefer_focus_traversal_order
// =============================================================================

/// Warns when complex forms don't specify focus traversal order.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: focus_order, keyboard_navigation
///
/// For keyboard navigation, FocusTraversalOrder should be specified for
/// non-linear layouts. Without it, Tab key navigation may be confusing.
///
/// **BAD:**
/// ```dart
/// Row(
///   children: [
///     TextField(decoration: InputDecoration(labelText: 'City')),
///     TextField(decoration: InputDecoration(labelText: 'State')),
///     TextField(decoration: InputDecoration(labelText: 'ZIP')),
///   ],
/// )
/// // User tabs through in rendering order, which might not match visual order
/// ```
///
/// **GOOD:**
/// ```dart
/// FocusTraversalGroup(
///   policy: OrderedTraversalPolicy(),
///   child: Row(
///     children: [
///       FocusTraversalOrder(
///         order: NumericFocusOrder(1),
///         child: TextField(decoration: InputDecoration(labelText: 'City')),
///       ),
///       FocusTraversalOrder(
///         order: NumericFocusOrder(2),
///         child: TextField(decoration: InputDecoration(labelText: 'State')),
///       ),
///       FocusTraversalOrder(
///         order: NumericFocusOrder(3),
///         child: TextField(decoration: InputDecoration(labelText: 'ZIP')),
///       ),
///     ],
///   ),
/// )
/// ```
class PreferFocusTraversalOrderRule extends SaropaLintRule {
  PreferFocusTraversalOrderRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_focus_traversal_order',
    '[prefer_focus_traversal_order] Form with multiple inputs in Row/Wrap '
        'layout without FocusTraversalOrder. Keyboard navigation may be confusing. {v2}',
    correctionMessage:
        'Wrap in FocusTraversalGroup and use FocusTraversalOrder for each input.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      // Check for Row or Wrap containing multiple focusable widgets
      if (typeName != 'Row' && typeName != 'Wrap') return;

      // Count focusable children by walking the subtree's actual widget
      // constructors. The previous `allMatches` over `toSource()` also counted
      // the type names where they appear in comments and string literals (e.g.
      // a label "Switch to dark mode"), inflating the count and firing falsely.
      final _FocusableWidgetCounter counter = _FocusableWidgetCounter();
      node.visitChildren(counter);

      if (counter.focusableCount >= 3 && !counter.hasTraversalWidget) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Counts focusable input widgets and detects focus-traversal widgets within a
/// subtree by their constructor type names (exact match — never a substring of
/// an unrelated identifier, comment, or string literal).
class _FocusableWidgetCounter extends RecursiveAstVisitor<void> {
  int focusableCount = 0;
  bool hasTraversalWidget = false;

  static const Set<String> _focusable = <String>{
    'TextField',
    'TextFormField',
    'DropdownButton',
    'DropdownButtonFormField',
    'Checkbox',
    'CheckboxListTile',
    'Radio',
    'RadioListTile',
    'Switch',
    'SwitchListTile',
  };
  static const Set<String> _traversal = <String>{
    'FocusTraversalOrder',
    'FocusTraversalGroup',
  };

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String name = node.constructorName.type.name.lexeme;
    if (_focusable.contains(name)) {
      focusableCount++;
    } else if (_traversal.contains(name)) {
      hasTraversalWidget = true;
    }
    super.visitInstanceCreationExpression(node);
  }
}

// =============================================================================
// SEMANTICS CONTAINER RULES
// =============================================================================

/// Warns when Semantics wraps grouped widgets without `container: true`.
///
/// Since: v4.15.0 | Rule version: v1
///
/// Groups of related widgets inside a Semantics wrapper should set
/// `container: true` to indicate they form a single logical unit for
/// assistive technology navigation. Without it, screen readers may
/// announce each child separately rather than as a group.
///
/// **BAD:**
/// ```dart
/// Semantics(
///   label: 'User info',
///   child: Column(
///     children: [Text('Name'), Text('Email')],
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Semantics(
///   label: 'User info',
///   container: true,
///   child: Column(
///     children: [Text('Name'), Text('Email')],
///   ),
/// )
/// ```
class PreferSemanticsContainerRule extends SaropaLintRule {
  PreferSemanticsContainerRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_semantics_container',
    '[prefer_semantics_container] Semantics widget wraps a multi-child layout (Column, Row, Wrap, ListView) without container: true. Screen readers navigate each child individually rather than treating the group as a single logical unit, confusing users who expect related content to be announced together. Set container: true to group related semantic information. {v1}',
    correctionMessage:
        'Add container: true to the Semantics widget to group its children as a single navigable unit for screen readers.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Multi-child layout widgets that benefit from container grouping.
  static const Set<String> _groupWidgets = <String>{
    'Column',
    'Row',
    'Wrap',
    'ListView',
    'GridView',
    'Flex',
    'Stack',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Semantics') return;

      // Check if container: true is already set
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'container') {
          final String value = arg.argumentExpression.toSource();
          if (value == 'true') return; // Already has container: true
        }
      }

      // Check if child is a multi-child layout widget
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'child') {
          final Expression child = arg.argumentExpression;
          if (child is InstanceCreationExpression) {
            final String childType = child.constructorName.type.name.lexeme;
            if (_groupWidgets.contains(childType)) {
              reporter.atNode(node.constructorName, code);
              return;
            }
          }
        }
      }
    });
  }
}

/// Warns when Semantics wraps an Image that already has semanticLabel.
///
/// Since: v4.15.0 | Rule version: v1
///
/// An Image widget with a `semanticLabel` already provides accessible
/// information. Wrapping it in an additional Semantics widget causes
/// screen readers to announce the information twice, confusing users.
///
/// **BAD:**
/// ```dart
/// Semantics(
///   label: 'Company logo',
///   child: Image.asset('logo.png', semanticLabel: 'Company logo'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.asset('logo.png', semanticLabel: 'Company logo')
/// ```
///
/// **Quick fix available:** Removes the redundant outer `Semantics`; keeps the
/// child `Image` and its `semanticLabel`.
class AvoidRedundantSemanticsRule extends SaropaLintRule {
  AvoidRedundantSemanticsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_redundant_semantics',
    '[avoid_redundant_semantics] Semantics widget wraps an Image that already has a semanticLabel. The screen reader announces the image description twice — once from the Semantics label and once from the Image semanticLabel — creating a confusing and repetitive experience for users relying on assistive technology. Remove the outer Semantics wrapper or the Image semanticLabel. {v1}',
    correctionMessage:
        'Remove the outer Semantics wrapper (preferred) or remove the semanticLabel from the Image to avoid duplicate announcements.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Image widget types that support semanticLabel.
  static const Set<String> _imageTypes = <String>{'Image'};

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapRedundantSemanticsFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Semantics') return;

      // Check if Semantics has a label
      bool hasLabel = false;
      Expression? childExpr;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          if (arg.name.lexeme == 'label') hasLabel = true;
          if (arg.name.lexeme == 'child') childExpr = arg.argumentExpression;
        }
      }

      if (!hasLabel || childExpr == null) return;

      // Check if child is an Image with semanticLabel
      if (childExpr is! InstanceCreationExpression) return;
      final String childType = childExpr.constructorName.type.name.lexeme;
      if (!_imageTypes.contains(childType)) return;

      // Check for semanticLabel in the Image
      for (final Argument arg in childExpr.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'semanticLabel') {
          reporter.atNode(node.constructorName, code);
          return;
        }
      }
    });
  }
}

// =============================================================================
// avoid_color_only_meaning
// =============================================================================

/// Warns when color is the sole visual means of conveying meaning.
///
/// Since: v4.16.0 | Rule version: v1
///
/// Alias: color_only_meaning, wcag_1_4_1, colorblind_accessibility
///
/// Approximately 8% of men and 0.5% of women have color vision deficiency.
/// WCAG 1.4.1 (Use of Color) requires that color is never the only visual
/// means of conveying information. Always pair conditional color with a
/// secondary cue such as an icon, text label, or pattern.
///
/// This rule is broader than `avoid_color_only_indicators` (which only
/// checks Container). It checks any widget using conditional color and
/// verifies a companion Icon or Text exists nearby.
///
/// Design-system wrappers whose type name is a known prefix (`Common`,
/// `App`, `Brand`) plus a companion suffix (for example `CommonIcon`,
/// `AppText`) are treated like the underlying companion for this check only.
///
/// **BAD:**
/// ```dart
/// Card(
///   color: isError ? Colors.red : Colors.green,
///   child: SizedBox(width: 24, height: 24),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Card(
///   color: isError ? Colors.red : Colors.green,
///   child: Icon(isError ? Icons.error : Icons.check),
/// )
/// ```
class AvoidColorOnlyMeaningRule extends SaropaLintRule {
  AvoidColorOnlyMeaningRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_color_only_meaning',
    '[avoid_color_only_meaning] Color is used as the sole visual indicator '
        'to convey meaning or state, which is inaccessible to approximately 8% '
        'of men and 0.5% of women with color vision deficiency. WCAG 1.4.1 '
        '(Use of Color) requires that color is never the only visual means of '
        'conveying information, indicating an action, or distinguishing a '
        'visual element. Always pair color with a secondary cue such as an '
        'icon, text label, underline, or pattern. {v1}',
    correctionMessage:
        'Add a non-color visual indicator alongside the conditional color: '
        'an Icon, Text label, border, shape, or pattern that conveys the '
        'same information independently of color.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Container is excluded — already checked by avoid_color_only_indicators.
  static const Set<String> _colorBearingWidgets = <String>{
    'DecoratedBox',
    'ColoredBox',
    'Card',
    'AnimatedContainer',
    'Material',
    'PhysicalModel',
    'Chip',
    'CircleAvatar',
    'Badge',
  };

  static const Set<String> _companionWidgets = <String>{
    // Core visual/text/semantics companions.
    'Icon',
    'Text',
    'RichText',
    'Semantics',
    // Stateful form controls also communicate state without color.
    'Checkbox',
    'Switch',
    'Radio',
    'CheckboxListTile',
    'SwitchListTile',
    'RadioListTile',
  };

  // Common design-system wrapper prefixes used by Flutter projects.
  static const Set<String> _projectWrapperPrefixes = <String>{
    'Common',
    'App',
    'Brand',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_colorBearingWidgets.contains(typeName)) return;

      // Find color or backgroundColor named argument with conditional
      NamedArgument? conditionalColorArg;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;
        final String name = arg.name.lexeme;
        if ((name == 'color' || name == 'backgroundColor') &&
            arg.argumentExpression is ConditionalExpression) {
          // Skip theme / platform / locale / directionality ternaries.
          // Why: WCAG 1.4.1 is about color as an *information channel* the
          // user must decode. An environment-adaptive ternary (dark mode,
          // platformBrightness, Platform.isIOS, TextDirection.rtl) only ever
          // resolves to one branch for a given user session — there is no
          // "color A vs color B" for the user to compare, so color is not
          // conveying meaning. Reporting these produced a flood of false
          // positives that forced `// ignore:` on every theme-adaptive
          // background. See
          // bugs/avoid_color_only_meaning_false_positive_theme_dark_mode_conditional.md
          final ConditionalExpression cond =
              arg.argumentExpression as ConditionalExpression;
          if (_isEnvironmentPredicate(cond.condition)) continue;

          conditionalColorArg = arg;
          break;
        }
      }
      if (conditionalColorArg == null) return;

      // Check if this widget or its parent has a companion Icon/Text
      if (_hasCompanionWidget(node)) return;

      reporter.atNode(conditionalColorArg);
    });
  }

  /// Identifier names that mean "branching on environment, not user state."
  ///
  /// Presence of any of these names anywhere inside the ternary condition
  /// marks it as theme / platform / locale / directionality adaptation.
  /// Conservative by design: favor false negatives (missed state ternary)
  /// over false positives (flagged theme ternary) because the latter forces
  /// `// ignore:` on ordinary theming code.
  static const Set<String> _environmentIdentifiers = <String>{
    // Brightness / dark-mode
    'isDarkMode', 'isLightMode', 'isDark', 'isLight',
    'brightness', 'platformBrightness', 'platformBrightnessOf',
    'Brightness',
    // Platform
    'isIOS', 'isAndroid', 'isMacOS', 'isWindows', 'isLinux', 'isFuchsia',
    'isWeb', 'kIsWeb', 'Platform', 'defaultTargetPlatform', 'TargetPlatform',
    // Directionality / locale
    'TextDirection', 'Directionality', 'Localizations',
    'languageCode', 'countryCode', 'localeOf',
  };

  bool _isEnvironmentPredicate(Expression condition) {
    final _EnvironmentPredicateVisitor visitor = _EnvironmentPredicateVisitor(
      _environmentIdentifiers,
    );
    condition.accept(visitor);
    return visitor.matched;
  }

  /// Walks the child/children of this widget and up to 3 parent levels
  /// looking for an Icon, Text, or Semantics companion widget.
  bool _hasCompanionWidget(InstanceCreationExpression node) {
    // Check own children
    if (_subtreeHasCompanion(node)) return true;

    // Walk up to 3 parent levels checking siblings
    AstNode? current = node;
    for (int i = 0; i < 3; i++) {
      current = current?.parent;
      if (current == null) break;
      if (current is InstanceCreationExpression) {
        if (_subtreeHasCompanion(current, excludeNode: node)) return true;
      }
    }
    return false;
  }

  bool _subtreeHasCompanion(
    InstanceCreationExpression node, {
    AstNode? excludeNode,
  }) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument) {
        final String name = arg.name.lexeme;
        if (name == 'child' || name == 'children') {
          return _expressionHasCompanion(arg.argumentExpression, excludeNode);
        }
      }
    }
    return false;
  }

  bool _expressionHasCompanion(Expression expr, AstNode? excludeNode) {
    if (identical(expr, excludeNode)) return false;
    if (expr is InstanceCreationExpression) {
      final String typeName = expr.constructorName.type.name.lexeme;
      if (_isCompanionType(typeName)) return true;
      // Recurse into child/children
      return _subtreeHasCompanion(expr, excludeNode: excludeNode);
    }
    if (expr is ListLiteral) {
      for (final CollectionElement element in expr.elements) {
        if (element is Expression &&
            _expressionHasCompanion(element, excludeNode)) {
          return true;
        }
      }
    }
    return false;
  }

  bool _isCompanionType(String typeName) {
    if (_companionWidgets.contains(typeName)) return true;

    for (final String prefix in _projectWrapperPrefixes) {
      if (!typeName.startsWith(prefix)) continue;
      final String wrappedType = typeName.substring(prefix.length);
      if (_companionWidgets.contains(wrappedType)) return true;
    }

    return false;
  }
}

/// Walks a ternary condition subtree and reports whether any identifier
/// matches the environment-predicate allowlist (theme / platform / locale).
///
/// Used by `AvoidColorOnlyMeaningRule` to suppress false positives on
/// theme-adaptive conditionals — the user only ever sees one branch, so
/// color is not conveying meaning subject to WCAG 1.4.1.
class _EnvironmentPredicateVisitor extends RecursiveAstVisitor<void> {
  _EnvironmentPredicateVisitor(this._identifiers);

  final Set<String> _identifiers;
  bool matched = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_identifiers.contains(node.name)) matched = true;
    super.visitSimpleIdentifier(node);
  }
}

// =============================================================================
// prefer_semantics_sort
// =============================================================================

/// Suggests sortKey on Semantics for complex layouts so screen reader order is correct.
///
/// Default semantics order may not match visual layout. Use sortKey to control order.
///
/// **Bad:** Semantics in complex layout without sortKey.
///
/// **Good:** Semantics(sortKey: OrdinalSortKey(...)) when order matters.
class PreferSemanticsSortRule extends SaropaLintRule {
  PreferSemanticsSortRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'a11y', 'accessibility', 'flutter'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_semantics_sort',
    '[prefer_semantics_sort] Complex layout may need Semantics sortKey for '
        'correct screen reader navigation order.',
    correctionMessage:
        'Add sortKey (e.g. OrdinalSortKey) to Semantics when order matters.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (node.constructorName.type.name.lexeme != 'Semantics') return;

      bool hasSortKey = false;
      bool explicitChildNodes = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;
        final String name = arg.name.lexeme;
        if (name == 'sortKey') {
          hasSortKey = true;
        } else if (name == 'explicitChildNodes') {
          final Expression value = arg.argumentExpression;
          explicitChildNodes = value is BooleanLiteral && value.value;
        }
      }

      // Only flag when child nodes are exposed individually to the a11y tree
      // (`explicitChildNodes: true`) without a sortKey — the case where
      // traversal order is otherwise undefined and a sortKey genuinely matters.
      // A plain Semantics merges its subtree and needs no sortKey, so flagging
      // every Semantics (the previous behavior) fired on the rule's own GOOD
      // example.
      if (explicitChildNodes && !hasSortKey) {
        reporter.atNode(node);
      }
    });
  }
}
