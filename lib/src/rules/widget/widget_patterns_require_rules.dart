// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Module overview (comment coverage pass).
/// comment-coverage: module overview (batch).
///
/// Saropa lint rule implementations grouped under `widget/`.
///
/// Saropa custom lints: rules register in `lib/src/rules/all_rules.dart`
/// and tiers in `lib/src/tiers.dart` where applicable; see `plans/PLAN_comment_coverage.md`.
library;

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
// InterfaceType: widget-type checks in require_long_press_callback.
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../android_manifest_utils.dart';
import '../../fixes/widget/wrap_text_in_expanded_fix.dart';
import '../../future_source_utils.dart';
import '../../info_plist_utils.dart';
import '../../saropa_lint_rule.dart';
import '../../widget_ancestor_utils.dart';

class RequireTextOverflowHandlingRule extends SaropaLintRule {
  RequireTextOverflowHandlingRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  /// Two context-aware fixes: "Wrap in Expanded" inside Row/Column/Flex,
  /// "Add maxLines" everywhere else. Only one activates per location (#320).
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        WrapTextInExpandedFix(context: context),
    ({required CorrectionProducerContext context}) =>
        AddMaxLinesToTextFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'require_text_overflow_handling',
    '[require_text_overflow_handling] Text displaying dynamic content (user input, API data, translations) without overflow handling can break layouts when the text is longer than expected. Unbounded text pushes sibling widgets off-screen, triggers RenderFlex overflow errors in Row/Column contexts, and creates inconsistent UI across locales with varying text lengths. {v3}',
    // Wrapping guidance first — ellipsis is a last resort, not the default fix.
    // AI agents were blindly adding ellipsis, hiding text users need to read.
    correctionMessage:
        'Wrap in Expanded or Flexible to constrain width and let text wrap naturally. '
        'Only use overflow: TextOverflow.ellipsis when truncation is intentional '
        '(e.g. list tiles, chip labels). For multi-line content, set maxLines '
        'to a value > 1 to keep text readable.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorName = node.constructorName.type.name.lexeme;
      if (constructorName != 'Text') return;

      // Check for overflow handling
      bool hasOverflow = false;
      bool hasMaxLines = false;
      bool hasSoftWrap = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'overflow') hasOverflow = true;
          if (argName == 'maxLines') hasMaxLines = true;
          if (argName == 'softWrap') hasSoftWrap = true;
        }
      }

      // Already has overflow handling
      if (hasOverflow || hasMaxLines || hasSoftWrap) return;

      // Check if text content is dynamic (not a simple string literal)
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      // FP fix: slots that already bound width and wrap by default cannot
      // overflow horizontally; truncating there would hide copy users must
      // read. Skip ListTile-family title/subtitle and direct children of
      // Expanded/Flexible.
      if (_isInWrappingSlot(node)) return;

      final Expression firstArg = args.first.argumentExpression;

      // Skip if it's a short static string (likely a label/button text)
      if (firstArg is SimpleStringLiteral) {
        final String value = firstArg.value;
        // Skip short strings (e.g., buttons, labels) - unlikely to overflow
        if (value.length <= 30 && !value.contains('\n')) return;
      }

      // Skip simple string literals without interpolation
      if (firstArg is SimpleStringLiteral) return;

      // Flag dynamic content: variables, interpolations, method calls
      if (firstArg is StringInterpolation ||
          firstArg is SimpleIdentifier ||
          firstArg is PrefixedIdentifier ||
          firstArg is MethodInvocation ||
          firstArg is PropertyAccess ||
          firstArg is IndexExpression ||
          firstArg is ConditionalExpression ||
          firstArg is BinaryExpression) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  /// ListTile-family widgets whose `title`/`subtitle` slots bound width and wrap.
  static const Set<String> _tileWidgets = {
    'ListTile',
    'SwitchListTile',
    'CheckboxListTile',
    'RadioListTile',
    'ExpansionTile',
  };

  /// Wrappers that give their child a bounded width (the rule's own
  /// correction message recommends them).
  static const Set<String> _boundingWrappers = {'Expanded', 'Flexible'};

  /// True when [text] is the `title`/`subtitle` of a ListTile-family widget,
  /// or the `child` of Expanded/Flexible. Syntactic check on the parent
  /// argument so it also works on unresolved ASTs (scan CLI).
  static bool _isInWrappingSlot(InstanceCreationExpression text) {
    final AstNode? slot = text.parent;
    if (slot is! NamedArgument) return false;
    final AstNode? list = slot.parent;
    if (list is! ArgumentList) return false;

    // Owner may be a constructor call or an unresolved bare call.
    final AstNode? owner = list.parent;
    final String? ownerName = owner is InstanceCreationExpression
        ? owner.constructorName.type.name.lexeme
        : owner is MethodInvocation
        ? owner.methodName.name
        : null;
    if (ownerName == null) return false;

    final String slotName = slot.name.lexeme;
    if (_tileWidgets.contains(ownerName)) {
      return slotName == 'title' || slotName == 'subtitle';
    }
    return _boundingWrappers.contains(ownerName) && slotName == 'child';
  }
}

/// Requires Image.network to have an errorBuilder for handling load failures.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: require_image_error_fallback
///
/// Network images can fail to load due to connectivity issues, invalid URLs, or server errors. Without an errorBuilder, users see broken image icons, blank spaces, or cryptic UI. This leads to poor user experience, missed content, and increased support burden. It can also mask backend or CDN issues during development and testing.
///
/// **BAD:**
/// ```dart
/// Image.network('https://example.com/image.png')
/// // No errorBuilder provided - user sees broken image icon or blank space
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.network(
///   'https://example.com/image.png',
///   errorBuilder: (context, error, stackTrace) => Icon(Icons.broken_image),
/// )
/// // User sees a fallback icon or message when image fails to load
/// ```
/// ```dart
/// Image.network(
///   'https://example.com/image.png',
///   errorBuilder: (context, error, stackTrace) => Icon(Icons.error),
/// )
/// ```
class RequireImageErrorBuilderRule extends SaropaLintRule {
  RequireImageErrorBuilderRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_image_error_builder',
    '[require_image_error_builder] Network image without errorBuilder shows a broken image icon or blank space when the URL is invalid, the server is down, or the network is unavailable. This creates a poor user experience with no indication of what went wrong and no way to retry loading the image. {v3}',
    correctionMessage:
        'Add errorBuilder: (context, error, stackTrace) => FallbackWidget() to display a placeholder icon, error message, or retry button when image loading fails.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      final String? constructorName = node.constructorName.name?.name;

      // Check for Image.network
      if (typeName != 'Image') return;
      if (constructorName != 'network') return;

      bool hasErrorBuilder = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'errorBuilder') {
          hasErrorBuilder = true;
          break;
        }
      }

      if (!hasErrorBuilder) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _RequireImageErrorBuilderFix(context: context),
  ];
}

/// Requires network images to specify width and height for layout stability.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v2
///
/// Network images without dimensions cause layout shifts (CLS) when they load,
/// leading to poor user experience. Specifying dimensions reserves space
/// before the image loads.
///
/// Only applies to:
/// - `Image.network()`
/// - `CachedNetworkImage()`
///
/// Does NOT flag:
/// - `Image.asset()` - dimensions are typically known at build time
/// - Images with `fit` parameter - usually sized by parent container
/// - Images inside `SizedBox`, `Container` with dimensions
///
/// **BAD:**
/// ```dart
/// Image.network('https://example.com/image.png')
/// CachedNetworkImage(imageUrl: url)
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.network(
///   'https://example.com/image.png',
///   width: 200,
///   height: 150,
/// )
/// SizedBox(
///   width: 200,
///   height: 150,
///   child: Image.network(url, fit: BoxFit.cover),
/// )
/// ```
class RequireImageDimensionsRule extends SaropaLintRule {
  RequireImageDimensionsRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'require_image_dimensions',
    '[require_image_dimensions] Network image without explicit dimensions causes layout shifts (CLS) when the image loads, as the widget expands from zero to the image size. This pushes surrounding content around, creates a jarring user experience, and negatively impacts web Core Web Vitals scores. {v2}',
    correctionMessage:
        'Set width and height on the Image widget matching the expected aspect ratio, or wrap it in a SizedBox/AspectRatio with fixed dimensions to reserve space before the image loads.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Same predicate as the rule (used by the quick fix).
  static bool isMissingExplicitDimensions(InstanceCreationExpression node) {
    final String typeName = node.constructorName.type.name.lexeme;
    final String? constructorName = node.constructorName.name?.name;

    bool isNetworkImage = false;
    if (typeName == 'Image' && constructorName == 'network') {
      isNetworkImage = true;
    }
    if (typeName == 'CachedNetworkImage') {
      isNetworkImage = true;
    }

    if (!isNetworkImage) return false;

    bool hasWidth = false;
    bool hasHeight = false;
    bool hasFit = false;

    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument) {
        final String argName = arg.name.lexeme;
        if (argName == 'width') hasWidth = true;
        if (argName == 'height') hasHeight = true;
        if (argName == 'fit') hasFit = true;
      }
    }

    if (hasFit) return false;
    if (hasWidth || hasHeight) return false;
    if (_networkImageParentProvidesDimensions(node)) return false;

    return true;
  }

  /// Checks if an ancestor provides dimensions (SizedBox, Container, etc.)
  static bool _networkImageParentProvidesDimensions(AstNode node) {
    AstNode? current = node.parent;
    int depth = 0;
    const int maxDepth = 5;

    while (current != null && depth < maxDepth) {
      if (current is InstanceCreationExpression) {
        final String parentType = current.constructorName.type.name.lexeme;

        if (parentType == 'SizedBox' ||
            parentType == 'Container' ||
            parentType == 'ConstrainedBox' ||
            parentType == 'AspectRatio') {
          for (final Argument arg in current.argumentList.arguments) {
            if (arg is NamedArgument) {
              final String argName = arg.name.lexeme;
              if (argName == 'width' ||
                  argName == 'height' ||
                  argName == 'constraints' ||
                  argName == 'aspectRatio') {
                return true;
              }
            }
          }
        }

        if (parentType == 'Expanded' || parentType == 'Flexible') {
          return true;
        }
      }
      current = current.parent;
      depth++;
    }
    return false;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (!isMissingExplicitDimensions(node)) return;
      reporter.atNode(node.constructorName, code);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _RequireImageDimensionsFix(context: context),
  ];
}

/// Requires network images to have a placeholder or loadingBuilder.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v4
///
/// Without a placeholder, users see nothing while images load,
/// leading to poor perceived performance.
///
/// **BAD:**
/// ```dart
/// Image.network('https://example.com/image.png')
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.network(
///   'https://example.com/image.png',
///   loadingBuilder: (context, child, progress) =>
///       progress == null ? child : CircularProgressIndicator(),
/// )
/// // Or with CachedNetworkImage:
/// CachedNetworkImage(
///   imageUrl: url,
///   placeholder: (context, url) => CircularProgressIndicator(),
/// )
/// ```
class RequirePlaceholderForNetworkRule extends SaropaLintRule {
  RequirePlaceholderForNetworkRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_placeholder_for_network',
    '[require_placeholder_for_network] Network image without a placeholder or loadingBuilder shows blank space while the image downloads, giving users no indication that content is loading. On slow connections this blank period can last several seconds, making the UI appear broken or unresponsive. {v4}',
    correctionMessage:
        'Add loadingBuilder to show a progress indicator during download, or use a placeholder image (e.g. a low-res thumbnail or shimmer effect) to indicate loading state.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      final String? constructorName = node.constructorName.name?.name;

      // Check for Image.network
      bool isNetworkImage = false;
      if (typeName == 'Image' && constructorName == 'network') {
        isNetworkImage = true;
      }
      if (typeName == 'CachedNetworkImage') {
        isNetworkImage = true;
      }

      if (!isNetworkImage) return;

      bool hasPlaceholder = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'loadingBuilder' ||
              argName == 'placeholder' ||
              argName == 'progressIndicatorBuilder') {
            hasPlaceholder = true;
            break;
          }
        }
      }

      if (!hasPlaceholder) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _RequirePlaceholderForNetworkFix(context: context),
  ];
}

/// Requires ScrollController fields to be disposed in State classes.
///
/// Since: v1.3.0 | Updated: v17.15.1 | Rule version: v7
///
/// ScrollController allocates native resources and listeners that must be
/// released by calling dispose(). Failing to do so causes memory leaks.
///
/// **BAD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   final _scrollController = ScrollController();
///   // Missing dispose - MEMORY LEAK!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   final _scrollController = ScrollController();
///
///   @override
///   void dispose() {
///     _scrollController.dispose();
///     super.dispose();
///   }
/// }
/// ```
class RequireHoverStatesRule extends SaropaLintRule {
  RequireHoverStatesRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_hover_states',
    '[require_hover_states] Interactive widget on web/desktop without hover feedback feels unresponsive to mouse users. Hover states are a fundamental interaction pattern on these platforms, signaling clickability and providing visual confirmation that the cursor is over the target. Missing hover states make the app feel like a mobile port rather than a native desktop experience. {v7}',
    correctionMessage:
        'Add onHover callback to change visual state (e.g. elevation, background color, or border) when the mouse enters the widget. Material widgets like ElevatedButton handle this automatically.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      // Only GestureDetector: it has no built-in hover handling. InkWell and
      // InkResponse paint hover highlights from the theme (hoverColor /
      // overlayColor) by default, so reporting them was a false positive.
      if (typeName != 'GestureDetector') return;

      bool hasOnTap = false;
      bool hasHoverHandling = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'onTap' || argName == 'onPressed') {
            hasOnTap = true;
          }
          if (argName == 'onHover' ||
              argName == 'hoverColor' ||
              argName == 'highlightColor') {
            hasHoverHandling = true;
          }
        }
      }

      // FP fix: marker tap targets on a touch map (and widgets under a
      // Semantics(button: true) wrapper) have no hover chrome by design.
      if (isMarkerOrSemanticButtonTapTarget(node)) return;

      // FP fix: an empty `onTap` only absorbs taps; hover feedback would
      // advertise a click that does nothing.
      if (isTapAbsorberOnly(node.argumentList)) return;

      if (hasOnTap && !hasHoverHandling) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when buttons don't have a loading state for async operations.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// Users should see visual feedback when an async operation is in progress.
///
/// **BAD:**
/// ```dart
/// ElevatedButton(
///   onPressed: () async {
///     await api.submit(data);
///   },
///   child: Text('Submit'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ElevatedButton(
///   onPressed: isLoading ? null : () async {
///     setState(() => isLoading = true);
///     await api.submit(data);
///     setState(() => isLoading = false);
///   },
///   child: isLoading ? CircularProgressIndicator() : Text('Submit'),
/// )
/// ```
class RequireButtonLoadingStateRule extends SaropaLintRule {
  RequireButtonLoadingStateRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_button_loading_state',
    '[require_button_loading_state] Button triggering an async operation without a loading state indicator leaves users unsure whether their tap was registered. They may tap again (causing duplicate requests), navigate away (abandoning the operation), or assume the app is frozen. A loading state provides essential feedback for async interactions. {v5}',
    correctionMessage:
        'Show a CircularProgressIndicator and set onPressed to null while the async operation runs. Restore the button when the operation completes or fails.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _buttonWidgets = <String>{
    'ElevatedButton',
    'TextButton',
    'OutlinedButton',
    'FilledButton',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_buttonWidgets.contains(typeName)) return;

      Expression? onPressedExpr;
      Expression? childExpr;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'onPressed') {
            onPressedExpr = arg.argumentExpression;
          }
          if (argName == 'child') {
            childExpr = arg.argumentExpression;
          }
        }
      }

      if (onPressedExpr == null) return;
      final String onPressedSource = onPressedExpr.toSource();

      // Check if the callback is async
      bool isAsync =
          onPressedSource.contains('async') ||
          onPressedSource.contains('await');

      if (!isAsync) return;

      // Check if there's loading state handling
      bool hasLoadingState =
          onPressedSource.contains('isLoading') ||
          onPressedSource.contains('_loading') ||
          onPressedSource.contains('loading') ||
          onPressedSource.contains('isSubmitting') ||
          onPressedSource.contains('_submitting');

      // Check if child shows loading indicator
      String childSource = childExpr?.toSource() ?? '';
      bool hasLoadingIndicator =
          childSource.contains('CircularProgressIndicator') ||
          childSource.contains('Loading') ||
          childSource.contains('isLoading') ||
          childSource.contains('?');

      if (!hasLoadingState && !hasLoadingIndicator) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when hardcoded TextStyle values are used instead of theme.
///
/// Since: v1.4.2 | Updated: v17.15.1 | Rule version: v6
///
/// Hardcoded text styles make it difficult to maintain consistent
/// typography across the app.
///
/// **BAD:**
/// ```dart
/// Text(
///   'Hello',
///   style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(
///   'Hello',
///   style: Theme.of(context).textTheme.bodyLarge,
/// )
/// ```
class RequireRefreshIndicatorRule extends SaropaLintRule {
  RequireRefreshIndicatorRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_refresh_indicator',
    '[require_refresh_indicator] List displaying remote data without pull-to-refresh forces users to navigate away and back to see updated content. This common UX pattern is expected on both platforms, and its absence makes the app feel unresponsive when data becomes stale. Users have no self-service way to recover from a failed initial load. {v6}',
    correctionMessage:
        'Wrap the scrollable list with RefreshIndicator(onRefresh: () async => fetchData(), child: listView) to enable pull-to-refresh for data refresh.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Words suggesting remote/fetchable data
  static const Set<String> _remoteDataIndicators = <String>{
    'posts',
    'items',
    'messages',
    'notifications',
    'feeds',
    'articles',
    'users',
    'comments',
    'data',
    'results',
    'list',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      final String? constructorName = node.constructorName.name?.name;

      // Only check ListView.builder which typically shows dynamic content
      if (typeName != 'ListView' || constructorName != 'builder') return;

      // FP fix: non-scrolling lists (NeverScrollableScrollPhysics) cannot be
      // pulled and the parent owns refresh; dialog/popup lists hold local
      // toggles rather than remote data.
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
          final String parentType = current.constructorName.type.name.lexeme;
          if (parentType == 'RefreshIndicator') {
            return; // Already has RefreshIndicator
          }
        }
        current = current.parent;
      }

      // Only warn if the source suggests remote data
      final String nodeSource = node.toSource().toLowerCase();
      final bool suggestsRemoteData = _remoteDataIndicators.any(
        (indicator) => nodeSource.contains(indicator),
      );

      if (suggestsRemoteData) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when scrollable widgets don't specify scroll physics.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v5
///
/// Explicit scroll physics ensures consistent behavior across platforms.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) => ListTile(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   physics: const BouncingScrollPhysics(),
///   itemBuilder: (context, index) => ListTile(),
/// )
/// ```
class RequireDefaultTextStyleRule extends SaropaLintRule {
  RequireDefaultTextStyleRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_default_text_style',
    '[require_default_text_style] Multiple sibling Text widgets repeat the same TextStyle, creating redundant style objects and making future style changes error-prone since each instance must be updated independently. DefaultTextStyle applies a shared style to all descendant Text widgets automatically, keeping the code DRY and consistent. {v5}',
    correctionMessage:
        'Wrap the parent widget with DefaultTextStyle(style: sharedStyle, child: ...) and remove individual style parameters from child Text widgets that use the common style.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addListLiteral((ListLiteral node) {
      // Count Text widgets with explicit styles in this list
      int textWithStyleCount = 0;
      String? firstStyleSource;

      for (final CollectionElement element in node.elements) {
        if (element is InstanceCreationExpression) {
          final String typeName = element.constructorName.type.name.lexeme;
          if (typeName == 'Text') {
            for (final Argument arg in element.argumentList.arguments) {
              if (arg is NamedArgument && arg.name.lexeme == 'style') {
                final String styleSource = arg.argumentExpression.toSource();
                if (firstStyleSource == null) {
                  firstStyleSource = styleSource;
                  textWithStyleCount++;
                } else if (styleSource == firstStyleSource) {
                  textWithStyleCount++;
                }
              }
            }
          }
        }
      }

      // If 3+ Text widgets have the same style, suggest DefaultTextStyle
      if (textWithStyleCount >= 3) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Row/Column with overflow could use Wrap instead.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v3
///
/// Wrap automatically moves overflowing children to the next line.
///
/// **BAD:**
/// ```dart
/// Row(
///   children: [Chip(...), Chip(...), Chip(...), Chip(...)], // May overflow
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Wrap(
///   spacing: 8,
///   children: [Chip(...), Chip(...), Chip(...), Chip(...)],
/// )
/// ```
class RequireDisabledStateRule extends SaropaLintRule {
  RequireDisabledStateRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_disabled_state',
    '[require_disabled_state] Button without custom disabled styling uses the framework default gray appearance, which may not match your app design system or provide sufficient contrast. Customizing the disabled state ensures visual consistency, communicates the disabled status clearly, and maintains your brand identity across all button states. {v5}',
    correctionMessage:
        'Add a ButtonStyle with disabledBackgroundColor and disabledForegroundColor via styleFrom or the theme, ensuring disabled buttons match your design system.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _buttonWidgets = <String>{
    'ElevatedButton',
    'TextButton',
    'OutlinedButton',
    'FilledButton',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_buttonWidgets.contains(typeName)) return;

      bool hasConditionalOnPressed = false;
      bool hasStyleHandling = false;
      final questionMarkPattern = RegExp(r'\?');
      final nullWordPattern = RegExp(r'\bnull\b');

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;

          if (argName == 'onPressed') {
            final String exprSource = arg.argumentExpression.toSource();
            if (questionMarkPattern.hasMatch(exprSource) &&
                nullWordPattern.hasMatch(exprSource)) {
              hasConditionalOnPressed = true;
            }
          }

          if (argName == 'style') {
            hasStyleHandling = true;
          }
        }
      }

      if (hasConditionalOnPressed && !hasStyleHandling) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when Draggable doesn't have feedback widget.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v4
///
/// Feedback provides visual indication during drag operations.
///
/// **BAD:**
/// ```dart
/// Draggable(
///   data: item,
///   child: ItemWidget(item),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Draggable(
///   data: item,
///   feedback: Material(child: ItemWidget(item)),
///   child: ItemWidget(item),
/// )
/// ```
class RequireDragFeedbackRule extends SaropaLintRule {
  RequireDragFeedbackRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_drag_feedback',
    '[require_drag_feedback] Draggable without a feedback widget shows no visual representation of the dragged item under the user finger/cursor. The original child disappears (replaced by childWhenDragging or nothing) while the drag area appears empty, making it impossible for the user to see what they are dragging or where to drop it. {v4}',
    correctionMessage:
        'Add a feedback parameter with a widget representing the dragged item (e.g. a semi-transparent copy of the child or a Material-elevated card).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Draggable' && typeName != 'LongPressDraggable') return;

      bool hasFeedback = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'feedback') {
          hasFeedback = true;
          break;
        }
      }

      if (!hasFeedback) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when a tappable list item has `onTap` but no `onLongPress`.
///
/// Since: v1.4.2 | Updated: v17.15.1 | Rule version: v4
///
/// A list item is recognized by the camelCase words of the widgets built in
/// `child:` (`ListTile`, `Card`, `Item`). Toast and snackbar widgets, and
/// everything inside them, are transient messages rather than list items.
///
/// **BAD:**
/// ```dart
/// GestureDetector(
///   onTap: openItem,
///   child: ListTile(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// GestureDetector(
///   onTap: dismiss,
///   child: const ToastCard(),
/// )
/// ```
class RequireLongPressCallbackRule extends SaropaLintRule {
  RequireLongPressCallbackRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'require_long_press_callback',
    '[require_long_press_callback] Interactive list item without onLongPress misses a standard mobile interaction pattern for secondary actions. Users expect long-press to reveal context menus, selection mode, or additional options. Omitting this leaves no discoverable path to bulk actions like delete, share, or move. {v4}',
    correctionMessage:
        'Add onLongPress callback to show a context menu (showMenu), enter selection mode, or trigger a bottom sheet with secondary actions for the item.',
    severity: DiagnosticSeverity.INFO,
  );

  // The detection reads static types and elements, which need a resolved unit.
  @override
  bool get usesTypeResolution => true;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'GestureDetector' && typeName != 'InkWell') return;

      bool hasOnTap = false;
      bool hasOnLongPress = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String argName = arg.name.lexeme;
          if (argName == 'onTap') hasOnTap = true;
          if (argName == 'onLongPress') hasOnLongPress = true;
        }
      }

      // Only suggest if has onTap but no onLongPress, and is on a list item
      if (hasOnTap && !hasOnLongPress) {
        // Check if child is a list-like item
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'child') {
            if (_ListItemChildFinder.matches(arg.argumentExpression)) {
              reporter.atNode(node.constructorName, code);
            }
          }
        }
      }
    });
  }
}

/// Looks for a list-item widget among the widgets built by a `child:` value.
///
/// Why an AST walk: matching the source text for "Card" or "Item" reported a
/// tap-to-dismiss `ToastCard`, and also hit unrelated strings and arguments.
class _ListItemChildFinder extends RecursiveAstVisitor<void> {
  bool _found = false;

  /// One camelCase word: an all-caps run, or an optional capital followed by
  /// lowercase letters.
  static final RegExp _camelWord = RegExp(r'[A-Z]+(?![a-z])|[A-Z]?[a-z]+');

  /// Whole words that mark a widget as a list item (`ProductCard`,
  /// `OrderItem`).
  static const Set<String> _itemWords = <String>{
    'card',
    'cards',
    'item',
    'items',
  };

  /// True when [child] is, or builds, a list-item widget.
  static bool matches(Expression child) {
    final _ListItemChildFinder finder = _ListItemChildFinder();
    // A widget held in a variable shows its kind only through its type.
    final DartType? type = child.staticType;
    if (child is Identifier && type is InterfaceType) {
      finder._classify(type.element.name ?? '');
    }
    child.accept(finder);
    return finder._found;
  }

  /// Records a match for [name]; returns false when [name] is a transient
  /// message, whose subtree must not be searched either.
  bool _classify(String name) {
    final List<String> words = <String>[
      for (final Match m in _camelWord.allMatches(name))
        m.group(0)!.toLowerCase(),
    ];
    // `SnackBar` splits in two words, `Snackbar` stays one.
    if (words.any((w) => w == 'toast' || w == 'snackbar' || w == 'snack')) {
      return false;
    }
    final bool isListTile = <int>[
      for (int i = 1; i < words.length; i++)
        if (words[i - 1] == 'list' && words[i] == 'tile') i,
    ].isNotEmpty;
    if (isListTile || words.any(_itemWords.contains)) _found = true;
    return true;
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (_classify(node.constructorName.type.name.lexeme)) {
      super.visitInstanceCreationExpression(node);
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = widgetCallName(node) ?? node.methodName.name;
    // Only calls that build something: an unresolved constructor (capitalized)
    // or a helper returning a widget. `selectItem()` builds no list item.
    final bool builds =
        name.startsWith(RegExp('_*[A-Z]')) || _isWidgetType(node.staticType);
    if (!builds || _classify(name)) super.visitMethodInvocation(node);
  }

  /// True when [type] is `Widget` or extends it: a helper returning one
  /// builds a widget that may be the list item.
  static bool _isWidgetType(DartType? type) {
    for (
      InterfaceType? t = type is InterfaceType ? type : null;
      t != null;
      t = t.superclass
    ) {
      if (t.element.name == 'Widget') return true;
    }
    return false;
  }
}

/// Warns when a FutureBuilder or StreamBuilder never handles the error state.
///
/// Since: v1.4.2 | Updated: v17.10.1 | Rule version: v6
///
/// A builder that only reads `snapshot.data` shows a blank or misleading UI
/// when the source fails. A `FutureBuilder` is exempt when its `future:` is
/// traced to a same-file `async` method whose whole body is a `try` with a
/// catch-all that lets nothing escape, because `hasError` is then unreachable.
/// The method must not be overridable (private, or on a type other libraries
/// cannot extend, with no same-file override), and its handler may only log
/// and return plain values.
///
/// **BAD:**
/// ```dart
/// FutureBuilder<String>(
///   future: fetchName(),
///   builder: (context, snapshot) => Text(snapshot.data ?? 'none'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// FutureBuilder<String>(
///   future: fetchName(),
///   builder: (context, snapshot) {
///     if (snapshot.hasError) return const Text('Could not load');
///     return Text(snapshot.data ?? 'none');
///   },
/// )
/// ```
class RequireErrorWidgetRule extends SaropaLintRule {
  RequireErrorWidgetRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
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
    'require_error_widget',
    '[require_error_widget] FutureBuilder/StreamBuilder must handle error state to prevent silent failures, blank screens, or cryptic UI. Without error handling, users may see no feedback when data fails to load, leading to confusion, poor UX, and support burden. This can also mask backend or network issues during development. {v6}',
    correctionMessage:
        'Add error handling: if (snapshot.hasError) show a user-friendly error message or fallback UI. Log errors for diagnostics and provide actionable feedback to users. Audit all async builders for error handling coverage.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'FutureBuilder' && typeName != 'StreamBuilder') return;

      // A future that catches every failure itself can never set `hasError`,
      // so demanding an error branch would only add unreachable code.
      // Streams are not traced: `stream:` can emit errors in other ways.
      if (typeName == 'FutureBuilder' && _hasUnfailingFuture(node)) return;

      // Find the builder argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'builder') {
          final Expression expr = arg.argumentExpression;
          if (expr is FunctionExpression) {
            // AST-based check. Avoids the previous source-substring trap
            // where (a) a builder that delegates error handling to an
            // extension method (e.g. `snapshot.snapLoadingProgress()` or
            // `snapshot.reportErrorIfAny()`) was a false positive because
            // the literal `hasError`/`.error` never appeared at the call
            // site, and (b) a local variable named e.g. `hasErrorState`
            // silently suppressed the lint via raw substring match.
            // See: bugs/require_error_widget_false_positive_extension_method_error_handling.md
            if (!_builderHandlesError(expr)) {
              reporter.atNode(node.constructorName, code);
            }
          } else {
            // Method tear-off / identifier reference (`builder: _buildContent`).
            // The old code fell back to `expr.toSource().contains('hasError')`,
            // which is just the identifier name — so it ALWAYS fired, even when
            // the referenced method fully handles `snapshot.hasError`. Resolve
            // the referenced declaration by name within the compilation unit and
            // inspect its body with the same analysis used for inline builders.
            // If it cannot be located (cross-library tear-off), suppress rather
            // than emit a guaranteed false positive on correct code.
            // See: bugs/require_error_widget_false_positive_builder_method_reference.md
            final String? name = _tearOffName(expr);
            final ({FormalParameterList? params, FunctionBody body})? resolved =
                name == null ? null : _findNamedExecutableBody(node, name);
            if (resolved == null) return;
            if (!_bodyHandlesError(resolved.params, resolved.body)) {
              reporter.atNode(node.constructorName, code);
            }
          }
          return;
        }
      }
    });
  }

  /// Whether [node] has a `future:` argument that is traceably unable to
  /// complete with an error. No argument at all keeps the normal check.
  static bool _hasUnfailingFuture(InstanceCreationExpression node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'future') {
        return futureCannotError(arg.argumentExpression);
      }
    }
    return false;
  }

  /// Whether [builder] (the `(ctx, snapshot) { ... }` argument) demonstrates
  /// error handling in its body.
  ///
  /// Treats the builder as handling errors when ANY of these AST patterns
  /// appear in its body:
  /// 1. access to `.hasError`, `.error`, or `.stackTrace` on any target
  ///    (canonical inline pattern: `if (snapshot.hasError) ...`)
  /// 2. a method invocation whose target identifier matches the snapshot
  ///    parameter name (delegated handler pattern: `snapshot.foo()`).
  ///    AsyncSnapshot has no built-in instance methods that aren't tied to
  ///    state inspection, so calling anything on the snapshot reliably
  ///    indicates user-supplied handling
  /// 3. a method invocation whose name itself contains `error`
  ///    (e.g. `handleError(...)`, `reportErrorIfAny()` called without a
  ///    target prefix)
  static bool _builderHandlesError(FunctionExpression builder) {
    return _bodyHandlesError(builder.parameters, builder.body);
  }

  /// Runs the error-handling analysis over an arbitrary builder body — used for
  /// both inline closures and resolved method tear-offs.
  static bool _bodyHandlesError(
    FormalParameterList? params,
    FunctionBody body,
  ) {
    final String? snapshotName = _snapshotParamName(params);
    final _ErrorHandlingVisitor visitor = _ErrorHandlingVisitor(snapshotName);
    body.visitChildren(visitor);
    return visitor.handlesError;
  }

  /// The trailing identifier of a `builder:` tear-off (`_buildContent`,
  /// `this._build`, `SomeClass.build`), or null for shapes we cannot name.
  static String? _tearOffName(Expression expr) {
    if (expr is SimpleIdentifier) return expr.name;
    if (expr is PrefixedIdentifier) return expr.identifier.name;
    if (expr is PropertyAccess) return expr.propertyName.name;
    return null;
  }

  /// Finds a method/function named [name] within the enclosing compilation unit
  /// and returns its parameter list and body. Name-based so it works without
  /// element resolution; returns null when no local declaration matches (e.g. a
  /// cross-library tear-off), in which case the caller suppresses rather than
  /// false-positives.
  static ({FormalParameterList? params, FunctionBody body})?
  _findNamedExecutableBody(AstNode anyNode, String name) {
    final CompilationUnit? unit = anyNode
        .thisOrAncestorOfType<CompilationUnit>();
    if (unit == null) return null;
    final _NamedExecutableFinder finder = _NamedExecutableFinder(name);
    unit.visitChildren(finder);
    return finder.result;
  }

  /// Returns the name of the snapshot parameter — the second positional
  /// parameter of the builder by Flutter convention,
  /// `(BuildContext context, AsyncSnapshot<T> snapshot) => ...`.
  /// Returns null when the shape doesn't match (still safe — the visitor
  /// then only matches patterns 1 and 3 above).
  static String? _snapshotParamName(FormalParameterList? params) {
    if (params == null) return null;
    final NodeList<FormalParameter> list = params.parameters;
    if (list.length < 2) return null;
    final FormalParameter second = list[1];
    // Optional/named-defaulted parameters are wrapped; unwrap before
    // inspecting the underlying name token.
    final FormalParameter inner = second;
    if (inner is RegularFormalParameter) {
      return inner.name?.lexeme;
    }
    return null;
  }
}

/// Finds the first method/function declaration named [targetName] in a subtree
/// and captures its parameter list and body, so a `builder:` method tear-off
/// can be analyzed for error handling the same way an inline closure is.
class _NamedExecutableFinder extends RecursiveAstVisitor<void> {
  _NamedExecutableFinder(this.targetName);

  final String targetName;
  ({FormalParameterList? params, FunctionBody body})? result;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (result == null && node.name.lexeme == targetName) {
      result = (params: node.parameters, body: node.body);
    }
    super.visitMethodDeclaration(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (result == null && node.name.lexeme == targetName) {
      result = (
        params: node.functionExpression.parameters,
        body: node.functionExpression.body,
      );
    }
    super.visitFunctionDeclaration(node);
  }
}

/// Visitor used by [RequireErrorWidgetRule] to detect error-handling
/// patterns inside a builder body. See [RequireErrorWidgetRule._builderHandlesError]
/// for the matched patterns. Short-circuits via the [handlesError] flag —
/// any positive match is enough.
class _ErrorHandlingVisitor extends RecursiveAstVisitor<void> {
  _ErrorHandlingVisitor(this.snapshotParamName);

  /// Identifier name of the builder's snapshot parameter. May be null when
  /// the builder doesn't follow the (context, snapshot) shape — in that
  /// case the snapshot-target check below simply never fires.
  final String? snapshotParamName;

  /// Set to true once any error-handling pattern is observed.
  bool handlesError = false;

  static const Set<String> _errorPropertyNames = <String>{
    'hasError',
    'error',
    'stackTrace',
  };

  bool _isSnapshotTarget(Expression? target) {
    if (snapshotParamName == null || target == null) return false;
    return target is SimpleIdentifier && target.name == snapshotParamName;
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (_errorPropertyNames.contains(node.identifier.name)) {
      handlesError = true;
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (_errorPropertyNames.contains(node.propertyName.name)) {
      handlesError = true;
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Pattern 2: any method invocation whose receiver is the snapshot
    // identifier (e.g. snapshot.snapLoadingProgress()).
    if (_isSnapshotTarget(node.target)) {
      handlesError = true;
    }
    // Pattern 3: method name itself contains "error" (case-insensitive).
    // Catches helpers called without a target prefix from inside the
    // builder's enclosing scope (mixin/extension that's already in scope,
    // or top-level helpers).
    final String methodName = node.methodName.name;
    if (methodName.toLowerCase().contains('error')) {
      handlesError = true;
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when AppBar is used inside CustomScrollView instead of SliverAppBar.
///
/// Since: v1.4.2 | Updated: v4.13.0 | Rule version: v3
///
/// SliverAppBar enables collapsing/expanding behavior in scroll views.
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
class RequireFormValidationRule extends SaropaLintRule {
  RequireFormValidationRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'require_form_validation',
    '[require_form_validation] TextFormField inside a Form without a validator function bypasses the form validation pipeline entirely. Calling formKey.currentState.validate() will always return true for this field, allowing invalid or empty input to reach the backend, causing data integrity issues and poor user feedback. {v3}',
    correctionMessage:
        'Add a validator parameter (e.g. validator: (value) => value?.isEmpty ?? true ? "Required field" : null) to participate in Form.validate() calls.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'TextFormField') return;

      // Check if inside a Form
      bool insideForm = false;
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String parentType = current.constructorName.type.name.lexeme;
          if (parentType == 'Form') {
            insideForm = true;
            break;
          }
        }
        current = current.parent;
      }

      if (!insideForm) return;

      // Check if has validator
      bool hasValidator = false;
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'validator') {
          hasValidator = true;
          break;
        }
      }

      if (!hasValidator) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when ListView/GridView uses `shrinkWrap: true` inside a scrollable.
///
/// Since: v1.6.0 | Updated: v4.13.0 | Rule version: v4
///
/// Using `shrinkWrap: true` forces the list to calculate the size of all
/// children at once, which defeats lazy loading and causes O(n) layout cost.
/// This is particularly problematic for large lists.
///
/// **BAD:**
/// ```dart
/// ListView(
///   shrinkWrap: true,
///   children: items.map((item) => ListTile(title: Text(item))).toList(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: items.length,
///   itemBuilder: (context, index) => ListTile(title: Text(items[index])),
/// )
/// ```
///
/// **Also OK (for small fixed lists):**
/// ```dart
/// ListView(
///   children: [
///     ListTile(title: Text('Item 1')),
///     ListTile(title: Text('Item 2')),
///   ],
/// )
/// ```
class RequireThemeColorFromSchemeRule extends SaropaLintRule {
  RequireThemeColorFromSchemeRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_theme_color_from_scheme',
    '[require_theme_color_from_scheme] Hardcoded Color value (e.g. Colors.blue, Color(0xFF...)) does not adapt to light/dark theme, high-contrast mode, or dynamic color (Material You). This breaks theming consistency and accessibility, as the color may become unreadable against the themed background in alternate modes. {v4}',
    correctionMessage:
        'Replace with Theme.of(context).colorScheme.primary, .secondary, .surface, .onSurface, etc. to use theme-aware colors that adapt to light/dark mode automatically.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check for Color(0x...) hardcoded colors
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Color') return;

      // Skip if in theme definition file
      final String filePath = context.filePath.toLowerCase();
      if (filePath.contains('theme') || filePath.contains('color')) return;

      // Check for hex literal
      if (node.argumentList.arguments.isNotEmpty) {
        final Expression firstArg =
            node.argumentList.arguments.first.argumentExpression;
        if (firstArg is IntegerLiteral) {
          reporter.atNode(node);
        }
      }
    });

    // Check for Colors.* constants
    context.addPrefixedIdentifier((PrefixedIdentifier node) {
      if (node.prefix.name != 'Colors') return;

      // Skip Colors.transparent - commonly used and valid
      if (node.identifier.name == 'transparent') return;

      // Skip if in theme definition
      final String filePath = context.filePath.toLowerCase();
      if (filePath.contains('theme') || filePath.contains('color')) return;

      // Common colors that should come from theme
      final Set<String> semanticColors = <String>{
        'blue',
        'red',
        'green',
        'orange',
        'purple',
        'grey',
        'black',
        'white',
      };

      final String colorName = node.identifier.name.toLowerCase();
      if (semanticColors.any((String c) => colorName.startsWith(c))) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when ColorScheme is created manually instead of using fromSeed.
///
/// Since: v1.6.0 | Updated: v4.13.0 | Rule version: v4
///
/// ColorScheme.fromSeed generates a harmonious, accessible color palette
/// from a single seed color. Manual ColorScheme is error-prone and often
/// has accessibility issues.
///
/// **BAD:**
/// ```dart
/// ColorScheme(
///   primary: Color(0xFF6750A4),
///   onPrimary: Colors.white,
///   secondary: Color(0xFF625B71),
///   // 15+ more colors to define manually...
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ColorScheme.fromSeed(
///   seedColor: Color(0xFF6750A4),
///   brightness: Brightness.light,
/// )
/// ```
class RequireSafeAreaHandlingRule extends SaropaLintRule {
  RequireSafeAreaHandlingRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'require_safe_area_handling',
    '[require_safe_area_handling] Scaffold body without safe area handling allows content to render behind device notches, camera cutouts, rounded corners, and home indicators. On modern devices with non-rectangular displays, this causes text and interactive elements to be obscured or unreachable. {v2}',
    correctionMessage:
        'Wrap the Scaffold body with SafeArea, or use MediaQuery.paddingOf(context) to manually inset content away from system UI intrusions.',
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

      // Check Scaffold arguments
      bool hasAppBar = false;
      bool hasBottomNav = false;
      NamedArgument? bodyArg;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'appBar') hasAppBar = true;
          if (name == 'bottomNavigationBar') hasBottomNav = true;
          if (name == 'body') bodyArg = arg;
        }
      }

      // Skip if no body or if Scaffold has appBar+bottomNav (handles safe areas)
      if (bodyArg == null) return;
      if (hasAppBar && hasBottomNav) return;

      // Skip if body is a simple variable reference
      if (bodyArg.argumentExpression is SimpleIdentifier) return;

      // Check if body widget handles safe areas
      final Expression bodyExpr = bodyArg.argumentExpression;
      if (bodyExpr is InstanceCreationExpression) {
        final String bodyType = bodyExpr.constructorName.type.name.lexeme;

        // These widgets handle safe areas internally or via slivers
        const Set<String> safeWidgets = <String>{
          'SafeArea',
          'SliverSafeArea',
          'CustomScrollView',
          'NestedScrollView',
        };
        if (safeWidgets.contains(bodyType)) return;

        // Check if body wraps with SafeArea
        for (final Argument bodyChildArg in bodyExpr.argumentList.arguments) {
          if (bodyChildArg is NamedArgument &&
              bodyChildArg.name.lexeme == 'child') {
            final Expression childExpr = bodyChildArg.argumentExpression;
            if (childExpr is InstanceCreationExpression) {
              final String childType =
                  childExpr.constructorName.type.name.lexeme;
              if (safeWidgets.contains(childType)) return;
            }
          }
        }
      }

      reporter.atToken(bodyArg.name, code);
    });
  }
}

/// Warns when Material widgets are used that have Cupertino equivalents.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v2
///
/// Material widgets look foreign on iOS. Use Cupertino equivalents or
/// adaptive widgets for native iOS feel.
///
/// **BAD:**
/// ```dart
/// // Using Material AlertDialog on iOS
/// showDialog(
///   context: context,
///   builder: (context) => AlertDialog(
///     title: Text('Confirm'),
///     actions: [...],
///   ),
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// // Platform-adaptive approach
/// showDialog(
///   context: context,
///   builder: (context) => Platform.isIOS
///     ? CupertinoAlertDialog(title: Text('Confirm'), actions: [...])
///     : AlertDialog(title: Text('Confirm'), actions: [...]),
/// );
/// // Or use adaptive widgets
/// showAdaptiveDialog(...);
/// ```
class RequireWindowSizeConstraintsRule extends SaropaLintRule {
  RequireWindowSizeConstraintsRule() : super(code: _code);

  /// Window can resize to unusable dimensions without constraints.
  /// Users may accidentally make window too small to use.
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
    'require_window_size_constraints',
    '[require_window_size_constraints] Desktop app without minimum window size allows users to resize the window below the minimum layout dimensions, causing text overflow, clipped buttons, and broken layouts. Setting a minimum size prevents the window from reaching dimensions where the UI cannot function properly. {v2}',
    correctionMessage:
        'Use the window_manager package to call setMinimumSize(Size(minWidth, minHeight)) during app initialization, based on your minimum supported layout dimensions.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String path = context.filePath;

    // Only check main.dart in desktop contexts
    if (!path.endsWith('main.dart')) return;

    context.addFunctionDeclaration((FunctionDeclaration node) {
      if (node.name.lexeme != 'main') return;

      final String mainSource = node.toSource();

      // Check if has runApp but no window size setup
      if (mainSource.contains('runApp')) {
        final bool hasWindowSetup =
            mainSource.contains('setMinimumSize') ||
            mainSource.contains('setWindowMinSize') ||
            mainSource.contains('windowManager') ||
            mainSource.contains('window_size') ||
            mainSource.contains('bitsdojo');

        // Only warn if file mentions desktop platforms
        if (!hasWindowSetup &&
            (mainSource.contains('windows') ||
                mainSource.contains('macos') ||
                mainSource.contains('linux') ||
                mainSource.contains('Platform.isWindows') ||
                mainSource.contains('Platform.isMacOS') ||
                mainSource.contains('Platform.isLinux'))) {
          reporter.atToken(node.name, code);
        }
      }
    });
  }
}

/// Warns when desktop apps lack keyboard shortcuts.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v2
///
/// Desktop users expect Ctrl+S, Ctrl+Z, etc. Implement Shortcuts and
/// Actions for standard keyboard interactions.
///
/// **BAD:**
/// ```dart
/// class MyDesktopApp extends StatelessWidget {
///   Widget build(context) {
///     return MaterialApp(
///       home: MyHomePage(), // No keyboard shortcuts
///     );
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class MyDesktopApp extends StatelessWidget {
///   Widget build(context) {
///     return Shortcuts(
///       shortcuts: {
///         LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyS):
///           SaveIntent(),
///       },
///       child: Actions(
///         actions: {SaveIntent: SaveAction()},
///         child: MaterialApp(home: MyHomePage()),
///       ),
///     );
///   }
/// }
/// ```
class RequireOrientationHandlingRule extends SaropaLintRule {
  RequireOrientationHandlingRule() : super(code: _code);

  /// UX issue - broken layouts in certain orientations.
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

  static const LintCode _code = LintCode(
    'require_orientation_handling',
    '[require_orientation_handling] MaterialApp without orientation handling. May break in landscape. This widget pattern increases complexity and makes the widget tree harder to maintain and debug. {v3}',
    correctionMessage:
        'Call SystemChrome.setPreferredOrientations in main() to lock orientation, or use OrientationBuilder/LayoutBuilder to provide responsive layouts for both portrait and landscape.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((node) {
      final typeName = node.constructorName.type.name.lexeme;

      if (typeName != 'MaterialApp' && typeName != 'CupertinoApp') {
        return;
      }

      // Check the file for orientation handling
      final unit = node.thisOrAncestorOfType<CompilationUnit>();
      if (unit == null) {
        return;
      }

      final fileSource = unit.toSource();

      // Check for orientation handling patterns
      if (fileSource.contains('setPreferredOrientations') ||
          fileSource.contains('OrientationBuilder') ||
          fileSource.contains('MediaQuery') &&
              fileSource.contains('orientation')) {
        return;
      }

      reporter.atNode(node.constructorName, code);
    });
  }
}

// =============================================================================
// Part 3: Widget Lifecycle Rules
// =============================================================================

/// Warns when dispose() method doesn't call super.dispose().
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: missing_super_dispose, super_dispose_required
///
/// In `State<T>` subclasses, dispose() must call super.dispose() to ensure
/// proper cleanup of framework resources.
///
/// **BAD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void dispose() {
///     // Missing super.dispose()!
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void dispose() {
///     // Clean up resources
///     super.dispose();
///   }
/// }
/// ```
class RequireTextFormFieldInFormRule extends SaropaLintRule {
  RequireTextFormFieldInFormRule() : super(code: _code);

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
    'require_text_form_field_in_form',
    '[require_text_form_field_in_form] TextFormField outside a Form ancestor cannot participate in form-level validation. Calling formKey.currentState.validate() will not reach this field, and its validator callback will never execute. The field behaves identically to a plain TextField but misleads readers into thinking validation is wired up. {v2}',
    correctionMessage:
        'Wrap the TextFormField and its siblings in a Form widget with a GlobalKey<FormState>, or replace it with TextField if form-level validation is not needed.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'TextFormField') return;

      // Check if the TextFormField has a validator parameter (indicates form usage)
      bool hasValidator = false;
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'validator') {
          hasValidator = true;
          break;
        }
      }

      if (!hasValidator) return; // No validator = probably OK to not have Form

      // Walk up looking for Form constructor
      AstNode? current = node.parent;
      bool foundForm = false;
      int depth = 0;
      const maxDepth = 50; // Reasonable widget tree depth

      while (current != null && depth < maxDepth) {
        if (current is InstanceCreationExpression) {
          final parentType = current.constructorName.type.name.lexeme;
          if (parentType == 'Form') {
            foundForm = true;
            break;
          }
        }
        current = current.parent;
        depth++;
      }

      if (!foundForm) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when WebView is used without navigationDelegate.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: webview_missing_navigation_delegate, insecure_webview
///
/// WebView without navigationDelegate can navigate to any URL, which is
/// a security risk. Always validate navigation requests.
///
/// **BAD:**
/// ```dart
/// WebView(
///   initialUrl: 'https://example.com',
///   // No navigation control - can go anywhere!
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// WebView(
///   initialUrl: 'https://example.com',
///   navigationDelegate: (request) {
///     if (request.url.startsWith('https://trusted.com')) {
///       return NavigationDecision.navigate;
///     }
///     return NavigationDecision.prevent;
///   },
/// )
/// ```
class RequireWebViewNavigationDelegateRule extends SaropaLintRule {
  RequireWebViewNavigationDelegateRule() : super(code: _code);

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
    'require_webview_navigation_delegate',
    '[require_webview_navigation_delegate] Without navigation delegate, '
        'WebView can navigate to malicious or phishing sites. {v3}',
    correctionMessage:
        'Add navigationDelegate to validate URLs before navigation.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _webViewTypes = <String>{
    'WebView',
    'WebViewWidget',
    'InAppWebView',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final typeName = node.constructorName.type.name.lexeme;
      if (!_webViewTypes.contains(typeName)) return;

      // Check for navigationDelegate or onNavigationRequest parameter
      bool hasNavigationControl = false;
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final paramName = arg.name.lexeme;
          if (paramName == 'navigationDelegate' ||
              paramName == 'onNavigationRequest' ||
              paramName == 'shouldOverrideUrlLoading') {
            hasNavigationControl = true;
            break;
          }
        }
      }

      if (!hasNavigationControl) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

// =============================================================================
// Part 5: Additional API Pattern Rules
// =============================================================================

/// Warns when nested scrollables don't have NeverScrollableScrollPhysics.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: nested_scroll_physics, scroll_conflict
///
/// When one scrollable is inside another, the inner one should usually
/// have NeverScrollableScrollPhysics to prevent gesture conflicts.
///
/// **BAD:**
/// ```dart
/// ListView(
///   children: [
///     ListView(  // Gesture conflict!
///       shrinkWrap: true,
///       children: [...],
///     ),
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView(
///   children: [
///     ListView(
///       shrinkWrap: true,
///       physics: NeverScrollableScrollPhysics(),
///       children: [...],
///     ),
///   ],
/// )
/// ```
class RequireAnimatedBuilderChildRule extends SaropaLintRule {
  RequireAnimatedBuilderChildRule() : super(code: _code);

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
    'require_animated_builder_child',
    '[require_animated_builder_child] AnimatedBuilder without a child parameter rebuilds the entire subtree on every animation frame. Static widgets that do not depend on the animation value are needlessly reconstructed 60 times per second, wasting CPU cycles and causing jank in complex widget trees. {v2}',
    correctionMessage:
        'Move static widgets to the child parameter of AnimatedBuilder. The child is built once and passed to the builder callback, avoiding reconstruction on each frame.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'AnimatedBuilder') return;

      // Check if child parameter is present
      bool hasChild = false;
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'child') {
          hasChild = true;
          break;
        }
      }

      if (!hasChild) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when `throw e` is used instead of `rethrow`.
///
/// Since: v2.4.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: use_rethrow
///
/// `throw e` loses the original stack trace. Use `rethrow` to preserve it.
///
/// **BAD:**
/// ```dart
/// try {
///   await api.call();
/// } catch (e) {
///   log(e);
///   throw e;  // Loses stack trace!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// try {
///   await api.call();
/// } catch (e) {
///   log(e);
///   rethrow;  // Preserves stack trace
/// }
/// ```
class RequireRethrowPreserveStackRule extends SaropaLintRule {
  RequireRethrowPreserveStackRule() : super(code: _code);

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
    'require_rethrow_preserve_stack',
    '[require_rethrow_preserve_stack] Using "throw e" in a catch block creates a new stack trace starting from the throw site, discarding the original stack trace that shows where the error actually occurred. This makes debugging significantly harder because the error origin is lost. The rethrow keyword preserves the original stack trace. {v2}',
    correctionMessage:
        'Replace "throw e" with "rethrow" to preserve the original stack trace. If you need to wrap the error, throw a new exception with the original as the cause.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addThrowExpression((ThrowExpression node) {
      final thrown = node.expression;
      if (thrown is! SimpleIdentifier) return;

      // Check if we're in a catch clause
      AstNode? current = node.parent;
      CatchClause? catchClause;

      while (current != null) {
        if (current is CatchClause) {
          catchClause = current;
          break;
        }
        current = current.parent;
      }

      if (catchClause == null) return;

      // Check if throwing the caught exception
      final exceptionParam = catchClause.exceptionParameter?.name.lexeme;
      if (exceptionParam == null) return;

      if (thrown.name == exceptionParam) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when http:// URLs are used in network calls.
///
/// Since: v4.13.0 | Rule version: v1
///
/// Alias: insecure_http, require_https
///
/// HTTP is insecure. Always use HTTPS for network requests.
///
/// **BAD:**
/// ```dart
/// final response = await http.get(Uri.parse('http://api.example.com/data'));
/// ```
///
/// **GOOD:**
/// ```dart
/// final response = await http.get(Uri.parse('https://api.example.com/data'));
/// ```
class RequireHttpsOverHttpRule extends SaropaLintRule {
  RequireHttpsOverHttpRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_https_over_http',
    '[require_https_over_http] HTTP transmits data in plain text. '
        'Attackers can intercept credentials, tokens, and user data. {v1}',
    correctionMessage: 'Replace http:// with https://.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final value = node.value;
      if (value.startsWith('http://') &&
          !value.startsWith('http://localhost') &&
          !value.startsWith('http://127.0.0.1') &&
          !value.startsWith('http://10.') &&
          !value.startsWith('http://192.168.')) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _RequireHttpsOverHttpFix(context: context),
  ];
}

/// Warns when ws:// URLs are used for WebSocket connections.
///
/// Since: v4.13.0 | Rule version: v1
///
/// Alias: insecure_websocket, require_wss
///
/// ws:// is insecure. Always use wss:// for WebSocket connections.
///
/// **BAD:**
/// ```dart
/// final channel = WebSocketChannel.connect(Uri.parse('ws://api.example.com'));
/// ```
///
/// **GOOD:**
/// ```dart
/// final channel = WebSocketChannel.connect(Uri.parse('wss://api.example.com'));
/// ```
class RequireWssOverWsRule extends SaropaLintRule {
  RequireWssOverWsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_wss_over_ws',
    '[require_wss_over_ws] ws:// transmits data unencrypted. Attackers '
        'can intercept, read, and modify WebSocket messages in transit. {v1}',
    correctionMessage: 'Replace ws:// with wss://.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final value = node.value;
      if (value.startsWith('ws://') &&
          !value.startsWith('ws://localhost') &&
          !value.startsWith('ws://127.0.0.1') &&
          !value.startsWith('ws://10.') &&
          !value.startsWith('ws://192.168.')) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _RequireWssOverWsFix(context: context),
  ];
}

/// Reminder to add camera permission for image_picker on iOS.
///
/// Since: v2.3.3 | Updated: v4.14.0 | Rule version: v6
///
/// Alias: ios_camera_permission
///
/// Camera access via image_picker requires NSCameraUsageDescription in
/// Info.plist. Only fires when `ImageSource.camera` is actually used in
/// `pickImage()` or `pickVideo()` calls **and** the project’s
/// `ios/Runner/Info.plist` is readable and lacks that key (same plist gate
/// as `InfoPlistChecker` / `require_ios_permission_description`). When no
/// plist can be resolved, the rule does not report. Gallery-only usage does
/// not require a camera permission and is not flagged.
///
/// **BAD:**
/// ```dart
/// // Missing NSCameraUsageDescription in Info.plist
/// final photo = await picker.pickImage(source: ImageSource.camera);
/// ```
///
/// **GOOD:**
/// ```dart
/// // Info.plist has NSCameraUsageDescription
/// final photo = await picker.pickImage(source: ImageSource.camera);
///
/// // Gallery-only — no camera permission needed
/// final photo = await picker.pickImage(source: ImageSource.gallery);
/// ```
class RequireImagePickerPermissionIosRule extends SaropaLintRule {
  RequireImagePickerPermissionIosRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_image_picker_permission_ios',
    '[require_image_picker_permission_ios] Using ImageSource.camera requires '
        'NSCameraUsageDescription in Info.plist — missing it causes a crash '
        'or App Store rejection. Gallery-only usage does not need this. {v6}',
    correctionMessage:
        'Add NSCameraUsageDescription to Info.plist for camera access.',
    // SEV-01 (kept WARNING): reads the real Info.plist and ImageSource.camera is
    // a strong signal, but the receiver is not verified to be ImagePicker, so an
    // unrelated pickImage(source:) could mis-fire — needs a receiver-type guard.
    severity: DiagnosticSeverity.WARNING,
  );

  /// Methods that accept an ImageSource parameter and can use the camera.
  static const _cameraCapableMethods = {'pickImage', 'pickVideo'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only nag when we can see a real Info.plist that omits the camera key.
    // Matches require_ios_permission_description semantics (InfoPlistChecker).
    final plistChecker = InfoPlistChecker.forFile(context.filePath);
    final missingCamera =
        plistChecker?.getMissingKeys(['NSCameraUsageDescription']) ?? [];

    // Fixed: previously fired on any image_picker import, causing false
    // positives for gallery-only usage. Now only fires when
    // ImageSource.camera is actually passed to pickImage/pickVideo.
    context.addMethodInvocation((MethodInvocation node) {
      if (!_cameraCapableMethods.contains(node.methodName.name)) return;
      if (missingCamera.isEmpty) return;

      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'source') {
          if (arg.argumentExpression.toSource() == 'ImageSource.camera') {
            reporter.atNode(node);
          }
        }
      }
    });
  }
}

/// Reminder to add camera permission for image_picker on Android.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: android_camera_permission, image_picker_manifest
///
/// Camera access via image_picker requires `CAMERA` in AndroidManifest.xml.
/// Only fires when `ImageSource.camera` is passed to `pickImage()` or
/// `pickVideo()` **and** the project’s manifest is readable and omits
/// `android.permission.CAMERA` (same manifest gate as
/// [AndroidManifestChecker]). When no manifest can be resolved, the rule does
/// not report. Gallery-only usage does not require camera permission and is
/// not flagged.
///
/// **Required in android/app/src/main/AndroidManifest.xml:**
/// ```xml
/// <uses-permission android:name="android.permission.CAMERA"/>
/// ```
class RequireImagePickerPermissionAndroidRule extends SaropaLintRule {
  RequireImagePickerPermissionAndroidRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_image_picker_permission_android',
    '[require_image_picker_permission_android] Missing CAMERA permission '
        'causes SecurityException crash when user tries to take a photo. {v4}',
    correctionMessage:
        'Add <uses-permission android:name="android.permission.CAMERA"/> to manifest.',
    // SEV-01 (kept WARNING): reads the real AndroidManifest and gates on missing
    // CAMERA, but does not verify the receiver is ImagePicker — needs a
    // receiver-type guard before ERROR.
    severity: DiagnosticSeverity.WARNING,
  );

  /// Methods that accept an [ImageSource] and can use the camera.
  static const _cameraCapableMethods = {'pickImage', 'pickVideo'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Mirror the iOS sibling: only emit when the manifest is missing CAMERA.
    final manifest = AndroidManifestChecker.forFile(context.filePath);
    if (manifest == null || !manifest.hasManifest) return;
    if (manifest.hasPermission('CAMERA')) return;

    context.addMethodInvocation((MethodInvocation node) {
      if (!_cameraCapableMethods.contains(node.methodName.name)) return;

      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'source') {
          if (arg.argumentExpression.toSource() == 'ImageSource.camera') {
            reporter.atNode(node);
          }
        }
      }
    });
  }
}

/// Reminder to add manifest entry for runtime permissions.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: android_manifest_permission, permission_handler_manifest
///
/// Runtime permissions require manifest declaration on Android.
///
/// **Example for AndroidManifest.xml:**
/// ```xml
/// <uses-permission android:name="android.permission.CAMERA"/>
/// <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
/// ```
class RequirePermissionManifestAndroidRule extends SaropaLintRule {
  RequirePermissionManifestAndroidRule() : super(code: _code);

  // INFO, not error: unlike the sibling camera-permission rule above (which
  // uses AndroidManifestChecker to actually read AndroidManifest.xml), this
  // rule only sees the Dart AST and has no way to open the manifest file
  // during analysis. It cannot confirm the permission is truly missing, so
  // reporting at error/warning severity was a guaranteed false positive on
  // every permission_handler import whose manifest entry already existed
  // (plans/history/2026.09/2026.09.05/require_permission_manifest_android_false_positive_declared_permission.md).
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_permission_manifest_android',
    '[require_permission_manifest_android] Verify that the required Android '
        'permission is declared in AndroidManifest.xml. {v3}',
    correctionMessage:
        'Confirm <uses-permission android:name="android.permission.XXX"/> exists in manifest.',
    // INFO: this rule cannot read the manifest, so it can only remind the
    // developer to check it -- it must never assert the entry is missing.
    severity: DiagnosticSeverity.INFO,
  );

  /// Per-project-root verdict cache: root -> (manifest stat signature, remind).
  /// Why: the verdict only changes when a manifest changes, so the directory
  /// scan and file reads run once per project instead of once per Dart file.
  /// The signature (paths + mtime + size) invalidates it on manifest edits in
  /// a long-lived analysis server.
  static final Map<String, ({String signature, bool remind})> _verdictCache =
      <String, ({String signature, bool remind})>{};

  /// Clears the verdict cache (for tests).
  static void clearCache() => _verdictCache.clear();

  /// Whether the reminder is warranted for the project containing [filePath].
  ///
  /// True only when at least one AndroidManifest.xml exists but NONE of them
  /// declares a `<uses-permission>` outside an XML comment. Besides the main
  /// manifest this also reads the debug/profile (and any other source-set)
  /// manifests under `android/app/src/*/AndroidManifest.xml`: a permission
  /// declared only there is still a handled manifest. An import alone does not
  /// say which permission is needed, so any real declaration means the
  /// developer has handled the manifest; no manifest at all (package,
  /// non-Android project) means nothing to confirm, mirroring the iOS sibling.
  static bool shouldRemind(String filePath) {
    final String? root = AndroidManifestChecker.projectRootFor(filePath);
    if (root == null) return false;

    // Collect every candidate manifest path + stat signature (cheap stats).
    final List<String> paths = <String>[];
    final StringBuffer signature = StringBuffer();
    void addCandidate(File file) {
      try {
        if (!file.existsSync()) return;
        final FileStat st = file.statSync();
        paths.add(file.path);
        signature.write(
          '${file.path}|${st.modified.microsecondsSinceEpoch}'
          '|${st.size};',
        );
      } on FileSystemException {
        // Unreadable candidate: skip; it cannot prove a declaration.
      }
    }

    addCandidate(File('$root/android/AndroidManifest.xml'));
    final Directory srcDir = Directory('$root/android/app/src');
    try {
      if (srcDir.existsSync()) {
        for (final FileSystemEntity entry in srcDir.listSync()) {
          if (entry is Directory) {
            addCandidate(File('${entry.path}/AndroidManifest.xml'));
          }
        }
      }
    } on FileSystemException {
      // Directory vanished mid-scan: treat as whatever was collected.
    }
    if (paths.isEmpty) {
      _verdictCache.remove(root);
      return false;
    }

    final String sig = signature.toString();
    final cached = _verdictCache[root];
    if (cached != null && cached.signature == sig) return cached.remind;

    bool declaresPermission = false;
    for (final String path in paths) {
      try {
        // Comments stripped so a commented-out template entry does not count.
        final String xml = AndroidManifestChecker.stripXmlComments(
          File(path).readAsStringSync(),
        );
        if (xml.contains('<uses-permission')) {
          declaresPermission = true;
          break;
        }
      } on FileSystemException {
        // Unreadable manifest: cannot prove a declaration; keep scanning.
      }
    }
    final bool remind = !declaresPermission;
    _verdictCache[root] = (signature: sig, remind: remind);
    return remind;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // FP fix: the rule used to report every permission_handler import without
    // ever opening the manifest. The manifest lookup now runs lazily, only
    // when a permission_handler import is actually seen (most files have none,
    // so they pay no filesystem cost), and its verdict is cached per project.
    bool reported = false;

    context.addImportDirective((ImportDirective node) {
      if (reported) return;

      final uri = node.uri.stringValue ?? '';
      if (!uri.startsWith('package:permission_handler')) return;

      // Stay silent when the manifest is absent or already declares
      // permissions; mark handled so the lookup is not repeated per import.
      reported = true;
      if (!shouldRemind(context.filePath)) return;
      reporter.atNode(node);
    });
  }
}

/// Requires Info.plist usage descriptions for `permission_handler` requests.
///
/// Since: v2.3.3 | Updated: v16.4.0 | Rule version: v5
///
/// Alias: ios_plist_permission, permission_handler_plist
///
/// iOS crashes (or App Store review rejects the build) when a protected
/// resource is requested without its usage-description key.
///
/// The rule reads the project's `ios/Runner/Info.plist` and reports a
/// `Permission.<x>.request()` only when a key that permission needs is
/// actually missing. It stays silent when:
/// - the key is already declared;
/// - the permission needs no key on iOS, such as `Permission.notification`
///   (iOS shows the notification dialog without one), `criticalAlerts`, or
///   Android-only permissions like `sms` and `systemAlertWindow`;
/// - there is no `ios/Runner/Info.plist` to check (not an iOS app, or a
///   package), because the rule cannot confirm anything is missing.
///
/// See [IosPermissionHandlerMapping] for the permission-to-key table.
///
/// **BAD** (Info.plist has no `NSCameraUsageDescription`):
/// ```dart
/// await Permission.camera.request();
/// ```
///
/// **GOOD:**
/// ```xml
/// <key>NSCameraUsageDescription</key>
/// <string>Camera access for photo capture</string>
/// ```
class RequirePermissionPlistIosRule extends SaropaLintRule {
  RequirePermissionPlistIosRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_permission_plist_ios',
    '[require_permission_plist_ios] iOS requires usage descriptions in '
        'Info.plist. App crashes or gets rejected from App Store without them. {v5}',
    correctionMessage:
        'Add the usage-description key this permission needs (for example '
        'NSCameraUsageDescription for Permission.camera) to '
        'ios/Runner/Info.plist.',
    severity: DiagnosticSeverity.WARNING,
  );

  static final RegExp _permissionPattern = RegExp(r'\bPermission\.(\w+)');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Without a real Info.plist the rule cannot know whether a key is
    // missing; asserting it anyway was a guaranteed false positive on every
    // project that had already declared its keys.
    final checker = InfoPlistChecker.forFile(context.filePath);
    if (checker == null || !checker.hasInfoPlist) return;

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'request') return;

      final target = node.target;
      if (target == null) return;

      final names = _permissionPattern
          .allMatches(target.toSource())
          .map((m) => m.group(1)!);
      if (IosPermissionHandlerMapping.missingKeys(
        names,
        checker.hasKey,
      ).isEmpty) {
        return;
      }
      reporter.atNode(node);
    });
  }
}

/// Reminder to add queries element for url_launcher on Android 11+.
///
/// Since: v2.3.3 | Updated: v16.0.1 | Rule version: v4
///
/// Alias: android_queries_element, url_launcher_manifest
///
/// Android 11+ requires queries element in manifest for URL handling.
///
/// **Required in android/app/src/main/AndroidManifest.xml:**
/// ```xml
/// <queries>
///   <intent>
///     <action android:name="android.intent.action.VIEW"/>
///     <data android:scheme="https"/>
///   </intent>
/// </queries>
/// ```
///
/// NOTE: this rule fires on every `url_launcher` import regardless of
/// whether the manifest already declares the required `<queries>` block,
/// because it operates purely on the Dart AST and cannot parse
/// AndroidManifest.xml. Severity is INFO (advisory) rather than
/// WARNING/error for exactly that reason -- see
/// plans/history/2026.09/2026.09.05/require_url_launcher_queries_android_false_positive_queries_declared.md.
class RequireUrlLauncherQueriesAndroidRule extends SaropaLintRule {
  RequireUrlLauncherQueriesAndroidRule() : super(code: _code);

  // INFO, not error/warning: the rule cannot read AndroidManifest.xml, so
  // it cannot verify its own premise (that <queries> is missing). Reporting
  // at a higher severity produced a guaranteed false positive on every
  // project that had already declared the block correctly. INFO keeps this
  // as a one-time "go check the manifest" nudge instead of an assertion.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_url_launcher_queries_android',
    '[require_url_launcher_queries_android] Verify that <queries> intent '
        'filters are declared in AndroidManifest.xml for url_launcher on '
        'Android 11+ -- canLaunchUrl silently returns false without them, '
        'even for installed apps. This rule cannot parse the manifest, so '
        'it cannot confirm whether the block is already present; treat '
        'this as a reminder to check by hand, not a confirmed defect. {v4}',
    correctionMessage:
        'Confirm a <queries> element with the relevant intent filters '
        'exists in AndroidManifest.xml; add it if missing.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    bool reported = false;

    context.addImportDirective((ImportDirective node) {
      if (reported) return;

      final uri = node.uri.stringValue ?? '';
      if (uri.contains('url_launcher')) {
        reporter.atNode(node);
        reported = true;
      }
    });
  }
}

/// Reminder to add LSApplicationQueriesSchemes for iOS url_launcher.
///
/// Since: v2.3.3 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: ios_url_schemes, url_launcher_plist
///
/// iOS requires declared URL schemes in Info.plist for canLaunchUrl.
///
/// **Required in ios/Runner/Info.plist:**
/// ```xml
/// <key>LSApplicationQueriesSchemes</key>
/// <array>
///   <string>https</string>
///   <string>tel</string>
///   <string>mailto</string>
/// </array>
/// ```
class RequireUrlLauncherSchemesIosRule extends SaropaLintRule {
  RequireUrlLauncherSchemesIosRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_url_launcher_schemes_ios',
    '[require_url_launcher_schemes_ios] Without LSApplicationQueriesSchemes, '
        'canLaunchUrl returns false on iOS even for available URL schemes. {v3}',
    correctionMessage:
        'Add URL schemes to LSApplicationQueriesSchemes array in Info.plist.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'canLaunchUrl' &&
          node.methodName.name != 'canLaunch') {
        return;
      }

      reporter.atNode(node);
    });
  }
}

/// Warns when Stack children are not Positioned widgets.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: stack_positioned, positioned_in_stack
///
/// Stack children without Positioned are placed at the top-left by default.
/// For overlay layouts, use Positioned to control child placement.
///
/// **BAD:**
/// ```dart
/// Stack(
///   children: [
///     Container(color: Colors.blue),
///     Text('Overlay'), // Not positioned!
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Stack(
///   children: [
///     Container(color: Colors.blue),
///     Positioned(
///       top: 10,
///       right: 10,
///       child: Text('Overlay'),
///     ),
///   ],
/// )
/// ```
class RequireLocaleForTextRule extends SaropaLintRule {
  RequireLocaleForTextRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_locale_for_text',
    '[require_locale_for_text] Text formatting methods (toUpperCase, toLowerCase, number formatting) without an explicit locale use the device default, producing different results across regions. For example, Turkish locale uppercases "i" to "I" (with a dot), breaking string comparisons and identifiers unexpectedly. {v2}',
    correctionMessage:
        'Pass an explicit locale parameter to text formatting calls, or use toUpperCase() only on ASCII-known strings. Use intl package for locale-aware number and date formatting.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorName = node.constructorName.type.name.lexeme;

      // Check for NumberFormat, DateFormat
      if (constructorName != 'NumberFormat' &&
          constructorName != 'DateFormat') {
        return;
      }

      // Check if locale is provided
      final String argsSource = node.argumentList.toSource();
      if (!argsSource.contains('locale:') &&
          !argsSource.contains("'en") &&
          !argsSource.contains('"en')) {
        reporter.atNode(node);
      }
    });

    // Also check for static constructors like DateFormat.yMd()
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;

      if (target.name != 'NumberFormat' && target.name != 'DateFormat') return;

      // Check if locale is provided in the arguments
      final String argsSource = node.argumentList.toSource();
      if (argsSource == '()' || // No arguments
          (!argsSource.contains('locale:') &&
              !argsSource.contains("'en") &&
              !argsSource.contains('"en'))) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when destructive dialogs can be dismissed by tapping barrier.
///
/// Since: v4.1.8 | Updated: v4.13.0 | Rule version: v2
///
/// `[HEURISTIC]` - Detects showDialog without explicit barrierDismissible for destructive actions.
///
/// Destructive confirmations shouldn't dismiss on barrier tap.
/// Users might accidentally dismiss important dialogs.
///
/// **BAD:**
/// ```dart
/// showDialog(
///   context: context,
///   builder: (context) => AlertDialog(
///     title: Text('Delete account?'),
///     content: Text('This cannot be undone.'),
///     actions: [
///       TextButton(onPressed: deleteAccount, child: Text('Delete')),
///     ],
///   ),
/// ); // barrierDismissible defaults to true!
/// ```
///
/// **GOOD:**
/// ```dart
/// showDialog(
///   context: context,
///   barrierDismissible: false, // Explicit for destructive action
///   builder: (context) => AlertDialog(
///     title: Text('Delete account?'),
///     // ...
///   ),
/// );
/// ```
class RequireDialogBarrierConsiderationRule extends SaropaLintRule {
  RequireDialogBarrierConsiderationRule() : super(code: _code);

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
    'require_dialog_barrier_consideration',
    '[require_dialog_barrier_consideration] Destructive confirmation dialog (delete, remove, logout) defaults to barrierDismissible: true, allowing users to accidentally dismiss the dialog by tapping outside. This can silently skip the confirmation step, or worse, leave the user unsure whether the action was confirmed or canceled. {v2}',
    correctionMessage:
        'Set barrierDismissible: false on destructive confirmation dialogs so users must explicitly tap a button to confirm or cancel the action.',
    severity: DiagnosticSeverity.INFO,
  );

  static final RegExp _destructivePattern = RegExp(
    r'\b(delete|remove|destroy|cancel|discard|erase|clear|reset|logout|signout|unsubscribe)\b',
    caseSensitive: false,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'showDialog') return;

      final String argsSource = node.argumentList.toSource();

      // Check if barrierDismissible is set
      if (argsSource.contains('barrierDismissible')) return;

      // Check if dialog content contains destructive keywords
      if (_destructivePattern.hasMatch(argsSource)) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// prefer_overlay_portal_layout_builder
// =============================================================================

/// Suggests OverlayPortal.overlayChildLayoutBuilder for unconstrained overlays.
///
/// Flutter 3.38+ OverlayPortal.overlayChildLayoutBuilder helps with overlay layout.
///
/// **Bad:** Overlay.insert without layout builder for overlay children.
///
/// **Good:** Use OverlayPortal.overlayChildLayoutBuilder when building overlay content.
class PreferOverlayPortalLayoutBuilderRule extends SaropaLintRule {
  PreferOverlayPortalLayoutBuilderRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'ui'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_overlay_portal_layout_builder',
    '[prefer_overlay_portal_layout_builder] Consider OverlayPortal.overlayChildLayoutBuilder '
        'for unconstrained overlay layout (Flutter 3.38+).',
    correctionMessage:
        'Use OverlayPortal.overlayChildLayoutBuilder for overlay child layout.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'insert') return;
      final Expression? target = node.realTarget;
      if (target == null) return;
      final String src = target.toSource();
      if (RegExp(r'Overlay\.of\b').hasMatch(src) || src.startsWith('Overlay')) {
        reporter.atNode(node);
      }
    });
  }
}

/// Comma / spacing before inserting a named argument before `)`.
String _commaBeforeNewNamedArg(
  String unitContent,
  InstanceCreationExpression creation,
) {
  final args = creation.argumentList.arguments;
  final insertAt = creation.argumentList.rightParenthesis.offset;
  final gapTrim = unitContent.substring(args.last.end, insertAt).trim();
  if (gapTrim.isEmpty) return ', ';
  if (gapTrim == ',') return ' ';
  return ', ';
}

/// Whether [value] should be upgraded from `http://` to `https://` (same as rule).
bool _literalNeedsHttpsUpgrade(String value) {
  return value.startsWith('http://') &&
      !value.startsWith('http://localhost') &&
      !value.startsWith('http://127.0.0.1') &&
      !value.startsWith('http://10.') &&
      !value.startsWith('http://192.168.');
}

/// Whether [value] should be upgraded from `ws://` to `wss://` (same as rule).
bool _literalNeedsWssUpgrade(String value) {
  return value.startsWith('ws://') &&
      !value.startsWith('ws://localhost') &&
      !value.startsWith('ws://127.0.0.1') &&
      !value.startsWith('ws://10.') &&
      !value.startsWith('ws://192.168.');
}

/// Inserts a minimal [errorBuilder] on [Image.network] (SizedBox fallback).
class _RequireImageErrorBuilderFix extends SaropaFixProducer {
  _RequireImageErrorBuilderFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.requireImageErrorBuilder',
    80,
    "Add 'errorBuilder' with SizedBox fallback",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    final creation = node is InstanceCreationExpression
        ? node
        : node?.thisOrAncestorOfType<InstanceCreationExpression>();
    if (creation == null) return;
    if (creation.constructorName.type.name.lexeme != 'Image') return;
    if (creation.constructorName.name?.name != 'network') return;

    for (final arg in creation.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'errorBuilder') {
        return;
      }
    }

    final args = creation.argumentList.arguments;
    if (args.isEmpty) return;

    final insertAt = creation.argumentList.rightParenthesis.offset;
    const fallback =
        'errorBuilder: (context, error, stackTrace) => const SizedBox()';
    final insertion =
        '${_commaBeforeNewNamedArg(unitResult.content, creation)}$fallback';

    await builder.addDartFileEdit(file, (b) {
      b.addInsertion(insertAt, (eb) {
        eb.write(insertion);
      });
    });
  }
}

/// Inserts [loadingBuilder] or [placeholder] for network images missing one.
class _RequirePlaceholderForNetworkFix extends SaropaFixProducer {
  _RequirePlaceholderForNetworkFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.requirePlaceholderForNetwork',
    80,
    "Add loading or placeholder callback",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    final creation = node is InstanceCreationExpression
        ? node
        : node?.thisOrAncestorOfType<InstanceCreationExpression>();
    if (creation == null) return;

    final String typeName = creation.constructorName.type.name.lexeme;
    final String? constructorName = creation.constructorName.name?.name;

    final bool isImageNetwork =
        typeName == 'Image' && constructorName == 'network';
    final bool isCached = typeName == 'CachedNetworkImage';
    if (!isImageNetwork && !isCached) return;

    for (final arg in creation.argumentList.arguments) {
      if (arg is NamedArgument) {
        final n = arg.name.lexeme;
        if (n == 'loadingBuilder' ||
            n == 'placeholder' ||
            n == 'progressIndicatorBuilder') {
          return;
        }
      }
    }

    final args = creation.argumentList.arguments;
    if (args.isEmpty) return;

    final insertAt = creation.argumentList.rightParenthesis.offset;
    final named = isCached
        ? 'placeholder: (context, url) => const CircularProgressIndicator()'
        : 'loadingBuilder: (context, child, loadingProgress) => '
              'loadingProgress == null ? child : const CircularProgressIndicator()';
    final insertion =
        '${_commaBeforeNewNamedArg(unitResult.content, creation)}$named';

    await builder.addDartFileEdit(file, (b) {
      b.addInsertion(insertAt, (eb) {
        eb.write(insertion);
      });
    });
  }
}

/// Inserts placeholder [width] and [height] (tune in code) for network images.
class _RequireImageDimensionsFix extends SaropaFixProducer {
  _RequireImageDimensionsFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.requireImageDimensions',
    80,
    "Add width: 200, height: 200 (adjust as needed)",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final n = coveringNode;
    if (n == null) return;
    final creation = n is InstanceCreationExpression
        ? n
        : n.thisOrAncestorOfType<InstanceCreationExpression>();
    if (creation == null) return;
    if (!RequireImageDimensionsRule.isMissingExplicitDimensions(creation)) {
      return;
    }

    final args = creation.argumentList.arguments;
    if (args.isEmpty) return;

    final insertAt = creation.argumentList.rightParenthesis.offset;
    const dims = 'width: 200, height: 200';
    final insertion =
        '${_commaBeforeNewNamedArg(unitResult.content, creation)}$dims';

    await builder.addDartFileEdit(file, (b) {
      b.addInsertion(insertAt, (eb) {
        eb.write(insertion);
      });
    });
  }
}

/// Replaces the `http://` prefix inside a string literal with `https://`.
class _RequireHttpsOverHttpFix extends SaropaFixProducer {
  _RequireHttpsOverHttpFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.requireHttpsOverHttp',
    80,
    "Replace 'http://' with 'https://'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node is! SimpleStringLiteral) return;
    if (!_literalNeedsHttpsUpgrade(node.value)) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.contentsOffset, 'http://'.length),
        'https://',
      );
    });
  }
}

/// Replaces the `ws://` prefix inside a string literal with `wss://`.
class _RequireWssOverWsFix extends SaropaFixProducer {
  _RequireWssOverWsFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.requireWssOverWs',
    80,
    "Replace 'ws://' with 'wss://'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node is! SimpleStringLiteral) return;
    if (!_literalNeedsWssUpgrade(node.value)) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.contentsOffset, 'ws://'.length),
        'wss://',
      );
    });
  }
}

/// Warns when folder structure doesn't follow feature-based organization.
///
/// Since: v4.1.8 | Updated: v4.13.0 | Rule version: v3
///
/// `[HEURISTIC]` - Checks file path patterns.
///
/// Group files by feature (/auth, /profile) instead of type (/bloc, /ui)
/// for better scalability.
///
/// **BAD:**
/// ```
/// lib/
///   bloc/
///     user_bloc.dart
///     order_bloc.dart
///   ui/
///     user_screen.dart
///     order_screen.dart
///   models/
///     user.dart
///     order.dart
/// ```
///
/// **GOOD:**
/// ```
/// lib/
///   features/
///     user/
///       user_bloc.dart
///       user_screen.dart
///       user_model.dart
///     order/
///       order_bloc.dart
///       order_screen.dart
///       order_model.dart
/// ```
