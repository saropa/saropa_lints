// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Internationalization lint rules for Flutter/Dart applications.
///
/// These rules help ensure apps are properly internationalized and
/// ready for localization into multiple languages.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart' show DartType;

import '../../saropa_lint_rule.dart';
import '../../fixes/internationalization/require_directional_widgets_fix.dart';
import '../../fixes/internationalization/require_rtl_layout_support_fix.dart';

/// Warns when hardcoded user-facing strings are detected.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// User-facing strings should use localization (l10n) instead of
/// hardcoded text for proper internationalization.
///
/// **BAD:**
/// ```dart
/// Text('Welcome to the app')
/// ElevatedButton(child: Text('Submit'))
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(AppLocalizations.of(context).welcome)
/// ElevatedButton(child: Text(l10n.submit))
/// ```
class AvoidHardcodedStringsInUiRule extends SaropaLintRule {
  AvoidHardcodedStringsInUiRule() : super(code: _code);

  /// Style/consistency. Large counts acceptable in legacy code.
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
    'avoid_hardcoded_strings_in_ui',
    '[avoid_hardcoded_strings_in_ui] Hardcoded user-facing string. Cannot be translated to other languages. User-facing strings should use localization (l10n) instead of hardcoded text for proper internationalization. {v4}',
    correctionMessage:
        'Replace with l10n.yourKey or AppLocalizations.of(context).yourKey. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _textWidgets = <String>{
    'Text',
    'RichText',
    'SelectableText',
    'DefaultTextStyle',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Skip test files and generated files
    final String path = context.filePath;
    if (path.contains('_test.dart') ||
        path.contains('.g.dart') ||
        path.contains('.freezed.dart')) {
      return;
    }

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName == null) return;

      // Check Text widgets
      if (_textWidgets.contains(constructorName)) {
        final NodeList<Argument> args = node.argumentList.arguments;
        if (args.isNotEmpty) {
          final Expression firstArg = args.first.argumentExpression;
          if (firstArg is SimpleStringLiteral) {
            // Skip empty strings and single characters
            if (firstArg.value.length > 1) {
              reporter.atNode(firstArg);
            }
          }
        }
        return;
      }

      // Check button labels
      if (constructorName.contains('Button')) {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'child') {
            _checkForHardcodedText(arg.argumentExpression, reporter);
          }
        }
        return;
      }

      // Check InputDecoration string parameters
      if (constructorName == 'InputDecoration') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument &&
              _inputDecorationStringParams.contains(arg.name.lexeme)) {
            _checkForHardcodedString(arg.argumentExpression, reporter);
          }
        }
        return;
      }

      // Check AlertDialog title/content, SimpleDialog title only
      if (constructorName == 'AlertDialog') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument) {
            final String paramName = arg.name.lexeme;
            if (paramName == 'title' || paramName == 'content') {
              _checkForHardcodedText(arg.argumentExpression, reporter);
            }
          }
        }
        return;
      }
      if (constructorName == 'SimpleDialog') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'title') {
            _checkForHardcodedText(arg.argumentExpression, reporter);
          }
        }
        return;
      }

      // Check Tooltip message
      if (constructorName == 'Tooltip') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'message') {
            _checkForHardcodedString(arg.argumentExpression, reporter);
          }
        }
        return;
      }

      // Check SnackBar content
      if (constructorName == 'SnackBar') {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument && arg.name.lexeme == 'content') {
            _checkForHardcodedText(arg.argumentExpression, reporter);
          }
        }
      }
    });
  }

  static const Set<String> _inputDecorationStringParams = <String>{
    'labelText',
    'hintText',
    'errorText',
    'helperText',
    'counterText',
    'prefixText',
    'suffixText',
  };

  void _checkForHardcodedString(
    Expression expr,
    SaropaDiagnosticReporter reporter,
  ) {
    if (expr is SimpleStringLiteral && expr.value.length > 1) {
      reporter.atNode(expr);
    } else if (expr is AdjacentStrings) {
      reporter.atNode(expr);
    }
  }

  void _checkForHardcodedText(
    Expression expr,
    SaropaDiagnosticReporter reporter,
  ) {
    if (expr is InstanceCreationExpression) {
      final String? name = expr.constructorName.type.element?.name;
      if (name == 'Text') {
        final NodeList<Argument> args = expr.argumentList.arguments;
        if (args.isNotEmpty) {
          final Expression firstArg = args.first.argumentExpression;
          if (firstArg is SimpleStringLiteral && firstArg.value.length > 1) {
            reporter.atNode(firstArg);
          }
        }
      }
    }
  }
}

/// Warns when locale-dependent formatting is not used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Dates, numbers, and currencies should use locale-aware formatting.
///
/// **BAD:**
/// ```dart
/// Text('\$${price.toStringAsFixed(2)}')
/// Text('${date.day}/${date.month}/${date.year}')
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(NumberFormat.currency(locale: locale).format(price))
/// Text(DateFormat.yMd(locale).format(date))
/// ```
class RequireLocaleAwareFormattingRule extends SaropaLintRule {
  RequireLocaleAwareFormattingRule() : super(code: _code);

  /// Style/consistency. Large counts acceptable in legacy code.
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
    'require_locale_aware_formatting',
    '[require_locale_aware_formatting] Manual date/number formatting ignores locale. Will display wrong format for users. Dates, numbers, and currencies should use locale-aware formatting. {v4}',
    correctionMessage:
        'Use NumberFormat.currency(locale: locale).format(n) or DateFormat.yMd(locale).format(d).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for manual number formatting
      if (methodName == 'toStringAsFixed' ||
          methodName == 'toStringAsPrecision') {
        // Check if inside a Text widget or string interpolation
        AstNode? current = node.parent;
        while (current != null) {
          if (current is InterpolationExpression ||
              current is StringInterpolation) {
            reporter.atNode(node);
            return;
          }
          current = current.parent;
        }
      }
    });

    // Check for manual date formatting in interpolations
    context.addStringInterpolation((StringInterpolation node) {
      final String source = node.toSource().toLowerCase();
      if (RegExp(r'\.day\b').hasMatch(source) ||
          RegExp(r'\.month\b').hasMatch(source) ||
          RegExp(r'\.year\b').hasMatch(source) ||
          RegExp(r'\.hour\b').hasMatch(source) ||
          RegExp(r'\.minute\b').hasMatch(source)) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when text direction is not considered.
///
/// Since: v4.8.8 | Updated: v4.13.0 | Rule version: v5
///
/// Apps should support RTL (right-to-left) languages properly.
///
/// **BAD:**
/// ```dart
/// Padding(padding: EdgeInsets.only(left: 16))
/// Row(children: [icon, Text(label)]) // Icon always on left
/// ```
///
/// **GOOD:**
/// ```dart
/// Padding(padding: EdgeInsetsDirectional.only(start: 16))
/// Row(children: [icon, Text(label)], textDirection: TextDirection.ltr)
/// ```
class RequireDirectionalWidgetsRule extends SaropaLintRule {
  RequireDirectionalWidgetsRule() : super(code: _code);

  /// Style/consistency. Large counts acceptable in legacy code.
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
        RequireDirectionalWidgetsFix(context: context),
  ];

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_directional_widgets',
    '[require_directional_widgets] Non-directional widget. Layout will be wrong for RTL languages (Arabic, Hebrew). This prevents proper localization, causing text to display incorrectly for users in non-English locales. {v5}',
    correctionMessage:
        'Replace left/right with start/end: EdgeInsetsDirectional.only(start: 16). Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorSource = node.constructorName.toSource();

      // Check for non-directional EdgeInsets.only with left/right
      if (constructorSource.contains('EdgeInsets.only')) {
        for (final Argument arg in node.argumentList.arguments) {
          if (arg is NamedArgument) {
            final String name = arg.name.lexeme;
            if (name == 'left' || name == 'right') {
              reporter.atNode(node);
              return;
            }
          }
        }
      }

      // Check for Alignment with left/right
      if (constructorSource == 'Alignment') {
        final String source = node.toSource().toLowerCase();
        if (RegExp(r'\bleft\b').hasMatch(source) ||
            RegExp(r'\bright\b').hasMatch(source)) {
          reporter.atNode(node);
        }
      }
    });

    // Check for Positioned.left/right
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is Identifier && target.name == 'Positioned') {
        final String methodName = node.methodName.name;
        if (methodName == 'left' || methodName == 'right') {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Quick fix for [RequireDirectionalWidgetsRule].
///
/// Converts `EdgeInsets.only(left: x, right: y)` to
/// `EdgeInsetsDirectional.only(start: x, end: y)` for RTL language support.

/// Warns when plural forms are not handled correctly.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Different languages have different plural rules (e.g., Russian has
/// singular, few, many; Arabic has six forms).
///
/// **BAD:**
/// ```dart
/// Text('$count items')
/// Text(count == 1 ? '1 item' : '$count items')
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(Intl.plural(count,
///   zero: 'No items',
///   one: '1 item',
///   other: '$count items',
/// ))
/// ```
class RequirePluralHandlingRule extends SaropaLintRule {
  RequirePluralHandlingRule() : super(code: _code);

  /// Style/consistency. Large counts acceptable in legacy code.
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

  static const LintCode _code = LintCode(
    'require_plural_handling',
    '[require_plural_handling] Simple plural logic fails for many languages (Russian, Arabic have complex plural rules). Different languages have different plural rules (e.g., Russian has singular, few, many; Arabic has six forms). {v4}',
    correctionMessage:
        "Use Intl.plural(count, zero: '..', one: '..', other: '..'). Verify the change works correctly with existing tests and add coverage for the new behavior.",
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _pluralIndicators = <String>{
    'items',
    'files',
    'messages',
    'users',
    'comments',
    'results',
    'days',
    'hours',
    'minutes',
    'seconds',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addStringInterpolation((StringInterpolation node) {
      final String source = node.toSource().toLowerCase();

      // Check if interpolation contains count-like variable and plural word
      bool hasCountVariable = false;
      for (final InterpolationElement element in node.elements) {
        if (element is InterpolationExpression) {
          final String exprSource = element.expression.toSource().toLowerCase();
          if (exprSource.contains('count') ||
              exprSource.contains('length') ||
              exprSource.contains('size') ||
              exprSource.contains('total')) {
            hasCountVariable = true;
            break;
          }
        }
      }

      if (hasCountVariable) {
        for (final String plural in _pluralIndicators) {
          if (RegExp(r'\b' + RegExp.escape(plural) + r'\b').hasMatch(source)) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });

    // Check for simple ternary plural handling
    context.addConditionalExpression((ConditionalExpression node) {
      final String condSource = node.condition.toSource().toLowerCase();
      if (condSource.contains('== 1') || condSource.contains('!= 1')) {
        final String thenSource = node.thenExpression.toSource().toLowerCase();
        final String elseSource = node.elseExpression.toSource().toLowerCase();

        for (final String plural in _pluralIndicators) {
          final String singular = plural.substring(0, plural.length - 1);
          if ((thenSource.contains(singular) && elseSource.contains(plural)) ||
              (elseSource.contains(singular) && thenSource.contains(plural))) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });
  }
}

/// Warns when locale is hardcoded instead of using device locale.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Apps should respect the user's device locale settings.
///
/// **BAD:**
/// ```dart
/// DateFormat('yyyy-MM-dd', 'en_US').format(date)
/// NumberFormat.currency(locale: 'en_US').format(price)
/// ```
///
/// **GOOD:**
/// ```dart
/// DateFormat('yyyy-MM-dd', Localizations.localeOf(context).toString())
/// NumberFormat.currency(locale: locale).format(price)
/// ```
///
/// **Exempt:** Locale-pattern strings inside collection literals (e.g. lookup
/// sets or lists) are treated as data, not formatting arguments.
class AvoidHardcodedLocaleRule extends SaropaLintRule {
  AvoidHardcodedLocaleRule() : super(code: _code);

  /// Style/consistency. Large counts acceptable in legacy code.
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

  static const LintCode _code = LintCode(
    'avoid_hardcoded_locale',
    "[avoid_hardcoded_locale] Hardcoded locale ignores user's device settings. Apps should respect the user's device locale settings. {v6}",
    correctionMessage:
        'Use Localizations.localeOf(context).toString() to get device locale. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  static final RegExp _localePattern = RegExp(r"'[a-z]{2}_[A-Z]{2}'");

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;

      // Check for locale patterns like 'en_US', 'de_DE', etc.
      if (!_localePattern.hasMatch("'$value'")) return;

      // Skip locale strings used as data elements in collection literals
      // (e.g., lookup tables, supported-locale lists, locale-to-name maps)
      if (_isInsideCollectionLiteral(node)) return;

      reporter.atNode(node);
    });
  }

  /// Returns true when [node] sits inside a [SetOrMapLiteral] or
  /// [ListLiteral], indicating it is lookup data rather than a formatting
  /// argument.  Stops walking at method/constructor invocations so that
  /// `DateFormat('en_US')` is still flagged.
  static bool _isInsideCollectionLiteral(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is SetOrMapLiteral || current is ListLiteral) return true;
      // Stop at call boundaries — the string is an argument, not data
      if (current is MethodInvocation ||
          current is InstanceCreationExpression) {
        return false;
      }
      current = current.parent;
    }
    return false;
  }

  // Note: No quick fix provided - the correct replacement depends on context
  // (BuildContext availability, variable naming preferences, etc.)
}

/// Warns when string concatenation is used for sentences.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Word order varies by language, so concatenation breaks i18n.
///
/// **BAD:**
/// ```dart
/// Text('Hello ' + userName + '!')
/// Text('You have $count new ' + (count == 1 ? 'message' : 'messages'))
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(l10n.greeting(userName))
/// Text(l10n.newMessages(count))
/// ```
class AvoidStringConcatenationInUiRule extends SaropaLintRule {
  AvoidStringConcatenationInUiRule() : super(code: _code);

  /// Style/consistency. Large counts acceptable in legacy code.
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
    'avoid_string_concatenation_in_ui',
    '[avoid_string_concatenation_in_ui] String concatenation breaks internationalization. Word order varies by language, so concatenation breaks i18n. {v4}',
    correctionMessage:
        'Use localized strings with placeholders. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'Text') return;

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Expression firstArg = args.first.argumentExpression;

      // Check for string concatenation with +
      if (firstArg is BinaryExpression && firstArg.operator.lexeme == '+') {
        _checkBinaryForStringConcat(firstArg, reporter);
      }
    });
  }

  void _checkBinaryForStringConcat(
    BinaryExpression expr,
    SaropaDiagnosticReporter reporter,
  ) {
    // Check if either operand is a string literal
    if (expr.leftOperand is SimpleStringLiteral ||
        expr.rightOperand is SimpleStringLiteral) {
      reporter.atNode(expr);
    }
  }
}

/// Warns when images contain text that should be localized.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Text in images cannot be translated.
///
/// **BAD:**
/// ```dart
/// Image.asset('assets/welcome_banner_en.png')
/// ```
///
/// **GOOD:**
/// ```dart
/// Image.asset('assets/welcome_banner_${locale.languageCode}.png')
/// // Or use separate text overlay
/// Stack(children: [
///   Image.asset('assets/welcome_banner.png'),
///   Text(l10n.welcomeMessage),
/// ])
/// ```
class AvoidTextInImagesRule extends SaropaLintRule {
  AvoidTextInImagesRule() : super(code: _code);

  /// Style/consistency. Large counts acceptable in legacy code.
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
    'avoid_text_in_images',
    '[avoid_text_in_images] Image path suggests embedded text that cannot be localized. Text in images cannot be translated. This prevents proper localization, causing text to display incorrectly for users in non-English locales. {v5}',
    correctionMessage:
        'Use locale-specific images or text overlays. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _textIndicators = <String>{
    '_en',
    '_english',
    '_text',
    '_label',
    '_title',
    '_button',
    '_banner',
    '_header',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! Identifier) return;

      if (target.name != 'Image') return;

      final String methodName = node.methodName.name;
      if (methodName != 'asset' && methodName != 'network') return;

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Expression firstArg = args.first.argumentExpression;
      if (firstArg is SimpleStringLiteral) {
        final String path = firstArg.value.toLowerCase();
        for (final String indicator in _textIndicators) {
          if (path.contains(indicator)) {
            reporter.atNode(firstArg);
            return;
          }
        }
      }
    });
  }
}

/// Warns when app name or branding is hardcoded.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// App names may need to vary by market or locale.
///
/// **BAD:**
/// ```dart
/// AppBar(title: Text('MyApp'))
/// Text('Welcome to MyApp!')
/// ```
///
/// **GOOD:**
/// ```dart
/// AppBar(title: Text(AppConfig.appName))
/// Text(l10n.welcomeToApp(AppConfig.appName))
/// ```
class AvoidHardcodedAppNameRule extends SaropaLintRule {
  AvoidHardcodedAppNameRule() : super(code: _code);

  /// Style/consistency. Large counts acceptable in legacy code.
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
    'avoid_hardcoded_app_name',
    '[avoid_hardcoded_app_name] App name must not be hardcoded in UI. App names may need to vary by market or locale. App name or branding is hardcoded. {v4}',
    correctionMessage:
        'Use a configuration constant or localized string. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'AppBar') return;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'title') {
          final titleExpr = arg.argumentExpression;
          if (titleExpr is InstanceCreationExpression) {
            final String? textName =
                titleExpr.constructorName.type.element?.name;

            if (textName == 'Text') {
              final NodeList<Argument> textArgs =
                  titleExpr.argumentList.arguments;
              if (textArgs.isNotEmpty &&
                  textArgs.first is SimpleStringLiteral) {
                // AppBar title with hardcoded string
                reporter.atNode(textArgs.first, code);
              }
            }
          }
        }
      }
    });
  }
}

/// Warns when raw DateTime formatting is used instead of DateFormat.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// DateTime.toString() and manual formatting produce inconsistent results
/// across locales. Use DateFormat from intl package for proper i18n.
///
/// **BAD:**
/// ```dart
/// Text(dateTime.toString())
/// Text('${date.year}-${date.month}-${date.day}')
/// Text(date.toIso8601String()) // In UI
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(DateFormat.yMd(locale).format(dateTime))
/// Text(DateFormat('yyyy-MM-dd').format(date))
/// ```
class PreferDateFormatRule extends SaropaLintRule {
  PreferDateFormatRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'prefer_date_format',
    '[prefer_date_format] Raw DateTime formatting ignores user locale. DateTime.toString() and manual formatting produce inconsistent results across locales. Use DateFormat from intl package for proper i18n. {v2}',
    correctionMessage:
        'Use DateFormat from intl package for locale-aware formatting. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for DateTime.toString() in UI context
      if (methodName == 'toString' || methodName == 'toIso8601String') {
        final Expression? target = node.realTarget;
        if (target != null) {
          final String? targetType = target.staticType?.toString();
          if (targetType == 'DateTime' || targetType == 'DateTime?') {
            // Check if inside string interpolation or Text widget
            if (_isInUiContext(node)) {
              reporter.atNode(node);
            }
          }
        }
      }
    });
  }

  bool _isInUiContext(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InterpolationExpression ||
          current is StringInterpolation) {
        return true;
      }
      if (current is InstanceCreationExpression) {
        final String? name = current.constructorName.type.element?.name;
        if (name == 'Text' || name == 'RichText') {
          return true;
        }
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when Intl.message lacks the name parameter.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// The name parameter is required for message extraction tools and
/// enables proper identification of messages across the codebase.
///
/// **BAD:**
/// ```dart
/// Intl.message('Welcome back')
/// ```
///
/// **GOOD:**
/// ```dart
/// Intl.message('Welcome back', name: 'welcomeBack')
/// ```
class PreferIntlNameRule extends SaropaLintRule {
  PreferIntlNameRule() : super(code: _code);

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
    'prefer_intl_name',
    '[prefer_intl_name] Intl.message without name parameter. Message extraction tools require the name parameter to identify and track translatable strings across the codebase. {v4}',
    correctionMessage:
        'Add name parameter for message extraction tools. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (!_isIntlMessage(node)) return;

      if (!_hasNamedParameter(node, 'name')) {
        reporter.atNode(node);
      }
    });
  }

  bool _isIntlMessage(MethodInvocation node) {
    final String methodName = node.methodName.name;
    if (methodName != 'message') return false;

    final Expression? target = node.target;
    if (target is SimpleIdentifier && target.name == 'Intl') {
      return true;
    }
    return false;
  }

  bool _hasNamedParameter(MethodInvocation node, String paramName) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == paramName) {
        return true;
      }
    }
    return false;
  }
}

/// Quick fix for [PreferIntlNameRule].
///
/// Adds `name: 'messageName'` parameter to `Intl.message()` calls.
/// The user should customize the name to match the message purpose.

/// Warns when Intl.message lacks a description parameter.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Descriptions help translators understand context and produce
/// accurate translations.
///
/// **BAD:**
/// ```dart
/// Intl.message('Save', name: 'save')
/// ```
///
/// **GOOD:**
/// ```dart
/// Intl.message(
///   'Save',
///   'save',
///   desc: 'Button label to save current document',
/// )
/// ```
class PreferProvidingIntlDescriptionRule extends SaropaLintRule {
  PreferProvidingIntlDescriptionRule() : super(code: _code);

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
    'prefer_providing_intl_description',
    '[prefer_providing_intl_description] Intl.message without description. Descriptions help translators understand context and produce accurate translations. {v3}',
    correctionMessage:
        'Add desc parameter to help translators understand context. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (!_isIntlMessage(node)) return;

      if (!_hasNamedParameter(node, 'desc')) {
        reporter.atNode(node);
      }
    });
  }

  bool _isIntlMessage(MethodInvocation node) {
    final String methodName = node.methodName.name;
    if (methodName != 'message') return false;

    final Expression? target = node.target;
    if (target is SimpleIdentifier && target.name == 'Intl') {
      return true;
    }
    return false;
  }

  bool _hasNamedParameter(MethodInvocation node, String paramName) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == paramName) {
        return true;
      }
    }
    return false;
  }
}

/// Quick fix for [PreferProvidingIntlDescriptionRule].
///
/// Adds `desc: 'TODO: Add description for translators'` parameter to
/// `Intl.message()` calls. The TODO reminds developers to provide context.

/// Warns when Intl.message with placeholders lacks examples.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Examples help translators see how placeholders are used and
/// produce grammatically correct translations.
///
/// **BAD:**
/// ```dart
/// Intl.message(
///   'Hello $name',
///   'avoid_generic_greeting_text',
///   args: [name],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Intl.message(
///   'Hello $name',
///   'avoid_generic_greeting_text',
///   args: [name],
///   examples: const {'name': 'John'},
/// )
/// ```
class PreferProvidingIntlExamplesRule extends SaropaLintRule {
  PreferProvidingIntlExamplesRule() : super(code: _code);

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
    'prefer_providing_intl_examples',
    '[prefer_providing_intl_examples] Intl.message with args but no examples. Examples help translators see how placeholders are used and produce grammatically correct translations. {v3}',
    correctionMessage:
        'Add examples parameter to help translators. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (!_isIntlMessage(node)) return;

      // Only check if args parameter is present
      if (!_hasNamedParameter(node, 'args')) return;

      if (!_hasNamedParameter(node, 'examples')) {
        reporter.atNode(node);
      }
    });
  }

  bool _isIntlMessage(MethodInvocation node) {
    final String methodName = node.methodName.name;
    if (methodName != 'message') return false;

    final Expression? target = node.target;
    if (target is SimpleIdentifier && target.name == 'Intl') {
      return true;
    }
    return false;
  }

  bool _hasNamedParameter(MethodInvocation node, String paramName) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == paramName) {
        return true;
      }
    }
    return false;
  }
}

/// Quick fix for [PreferProvidingIntlExamplesRule].
///
/// Adds `examples: const {}` parameter to `Intl.message()` calls.
/// The user should populate the map with placeholder examples.

/// Warns when intl package is used without initializing Intl.defaultLocale.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v4
///
/// The intl package requires Intl.defaultLocale to be set for proper locale
/// handling. Without initialization, date/number formatting and pluralization
/// may use unexpected system defaults, causing inconsistent behavior across
/// platforms and devices.
///
/// **BAD:**
/// ```dart
/// // Using intl without initialization
/// void main() {
///   runApp(MyApp());
/// }
///
/// // Later in the code
/// final formatted = DateFormat.yMd().format(date); // Uses unpredictable default
/// final message = Intl.message('Hello'); // Locale unknown
/// ```
///
/// **GOOD:**
/// ```dart
/// import 'package:intl/intl.dart';
/// import 'package:intl/date_symbol_data_local.dart';
///
/// void main() async {
///   Intl.defaultLocale = 'en_US';
///   await initializeDateFormatting('en_US');
///   runApp(MyApp());
/// }
///
/// // Or with locale from device
/// void main() async {
///   final deviceLocale = Platform.localeName;
///   Intl.defaultLocale = deviceLocale;
///   await initializeDateFormatting(deviceLocale);
///   runApp(MyApp());
/// }
/// ```
class RequireIntlLocaleInitializationRule extends SaropaLintRule {
  RequireIntlLocaleInitializationRule() : super(code: _code);

  /// Medium impact - affects formatting but not crashes.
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

  static const LintCode _code = LintCode(
    'require_intl_locale_initialization',
    '[require_intl_locale_initialization] Intl package used without Intl.defaultLocale initialization. The intl package requires Intl.defaultLocale to be set for proper locale handling. Without initialization, date/number formatting and pluralization may use unexpected system defaults, causing inconsistent behavior across platforms and devices. {v4}',
    correctionMessage:
        'Initialize Intl.defaultLocale in main() before using DateFormat, NumberFormat, or Intl.message.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Intl APIs that require locale initialization.
  static const Set<String> _intlTypes = <String>{
    'DateFormat',
    'NumberFormat',
    'Intl',
  };

  /// Methods on Intl that require locale.
  static const Set<String> _intlMethods = <String>{
    'message',
    'plural',
    'select',
    'gender',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Locale init (Intl.defaultLocale = ... / initializeDateFormatting) may
    // appear after the intl usage it justifies, so the "used without init"
    // verdict needs the whole file. The v4 addPostRunCallback that deferred it
    // is a no-op on the native engine — and the old code also registered
    // addMethodInvocation twice, so the native engine's single method-invocation
    // slot silently dropped the first handler. Both are fixed by scanning the
    // unit once with a single visitor and reporting at its end.
    context.addCompilationUnit((CompilationUnit unit) {
      final _IntlUsageVisitor visitor = _IntlUsageVisitor(
        _intlTypes,
        _intlMethods,
      );
      unit.accept(visitor);

      if (!visitor.hasLocaleInit && visitor.intlUsages.isNotEmpty) {
        // Report only the first usage to avoid noise.
        reporter.atNode(visitor.intlUsages.first, code);
      }
    });
  }
}

/// Collects intl usages and whether locale initialization is present anywhere
/// in the unit.
class _IntlUsageVisitor extends RecursiveAstVisitor<void> {
  _IntlUsageVisitor(this._intlTypes, this._intlMethods);

  final Set<String> _intlTypes;
  final Set<String> _intlMethods;
  bool hasLocaleInit = false;
  final List<AstNode> intlUsages = <AstNode>[];

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final String leftSource = node.leftHandSide.toSource();
    if (leftSource == 'Intl.defaultLocale' ||
        leftSource.endsWith('.defaultLocale')) {
      hasLocaleInit = true;
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String methodName = node.methodName.name;
    final Expression? target = node.target;

    if (methodName == 'initializeDateFormatting') {
      hasLocaleInit = true;
    } else if (target is SimpleIdentifier &&
        target.name == 'Intl' &&
        _intlMethods.contains(methodName)) {
      // Intl.message / plural / select / gender.
      intlUsages.add(node);
    } else if (target is SimpleIdentifier &&
        (target.name == 'DateFormat' || target.name == 'NumberFormat')) {
      // DateFormat.yMd() / NumberFormat.currency() factory constructors.
      intlUsages.add(node);
    }

    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (_intlTypes.contains(node.constructorName.type.name.lexeme)) {
      intlUsages.add(node);
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when DateFormat is used without explicit locale parameter.
///
/// Since: v2.3.9 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: dateformat_locale, date_format_locale_required
///
/// DateFormat without locale uses the system default, which varies across
/// devices and can produce unexpected results for users.
///
/// **BAD:**
/// ```dart
/// DateFormat('yyyy-MM-dd').format(date)
/// DateFormat.yMd().format(date)
/// ```
///
/// **GOOD:**
/// ```dart
/// DateFormat('yyyy-MM-dd', 'en_US').format(date)
/// DateFormat.yMd(locale).format(date)
/// ```
class RequireIntlDateFormatLocaleRule extends SaropaLintRule {
  RequireIntlDateFormatLocaleRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'require_intl_date_format_locale',
    '[require_intl_date_format_locale] DateFormat created without an explicit locale parameter. The format output varies unpredictably across devices and platforms because each uses a different system default locale. Users in different regions see dates in unexpected formats (e.g., MM/DD/YYYY vs DD/MM/YYYY), leading to confusion about whether 01/02 means January 2nd or February 1st. {v2}',
    correctionMessage:
        'Always provide a locale to DateFormat (e.g., DateFormat.yMd(locale)) to ensure dates are formatted consistently for all users.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Both forms parse as InstanceCreationExpression:
    //   - unnamed:  DateFormat('pattern', locale)  -> constructorName.name == null
    //   - named:    DateFormat.yMd(locale)         -> constructorName.name == 'yMd'
    // The named factory constructors take the locale as their FIRST positional
    // argument, so requiring args.length >= 2 (correct only for the unnamed
    // pattern+locale form) falsely flagged every DateFormat.yMd(locale) call as
    // missing a locale. Branch on the named-constructor segment instead.
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'DateFormat') return;

      final args = node.argumentList.arguments;
      final SimpleIdentifier? namedConstructor = node.constructorName.name;

      if (namedConstructor == null) {
        // Unnamed constructor: DateFormat(pattern, locale).
        // Pattern is arg 1, locale is arg 2 — fewer than two args means the
        // locale is missing.
        if (args.length < 2) {
          reporter.atNode(node);
        }
        return;
      }

      // Named factory constructor: DateFormat.yMd(locale). The locale is the
      // only relevant positional argument, so the call is missing a locale
      // only when it has no arguments at all.
      if (_factoryConstructors.contains(namedConstructor.name) &&
          args.isEmpty) {
        reporter.atNode(node);
      }
    });

    // The parser only rewrites `DateFormat.yMd(...)` into an
    // InstanceCreationExpression once the `intl` constructor resolves. When
    // resolution is unavailable (e.g. a partially-analyzed file), the same
    // source parses as a MethodInvocation with `DateFormat` as the target, so
    // this handler covers the unresolved path. It mirrors the named-constructor
    // logic above: a known factory with no arguments is missing its locale.
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'DateFormat') return;

      if (_factoryConstructors.contains(node.methodName.name) &&
          node.argumentList.arguments.isEmpty) {
        reporter.atNode(node);
      }
    });
  }

  // cspell:ignore MMMMEEE
  // Common DateFormat named factory constructors that accept an optional
  // locale as their first positional argument.
  static const Set<String> _factoryConstructors = <String>{
    'yMd',
    'yMMMd',
    'yMMMMd',
    'yMMMM',
    'yMMM',
    'yM',
    'y',
    'Hm',
    'Hms',
    'jm',
    'jms',
    'E',
    'EEEE',
    'MMMd',
    'MMMMd',
    'Md',
    'MEd',
    'MMMEd',
    'MMMMEEEEd',
  };
}

/// Warns when NumberFormat is used without explicit locale parameter.
///
/// Since: v2.3.9 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: numberformat_locale, number_format_locale_required
///
/// NumberFormat without locale uses system defaults which vary by device.
/// Decimal separators and grouping differ by locale (1,234.56 vs 1.234,56).
///
/// **BAD:**
/// ```dart
/// NumberFormat('#,###').format(number)
/// NumberFormat.compact().format(number)
/// NumberFormat.decimalPattern().format(number)
/// ```
///
/// **GOOD:**
/// ```dart
/// NumberFormat('#,###', 'en_US').format(number)
/// NumberFormat.compact(locale: locale).format(number)
/// NumberFormat.decimalPattern(locale).format(number)
/// ```
class RequireNumberFormatLocaleRule extends SaropaLintRule {
  RequireNumberFormatLocaleRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'require_number_format_locale',
    '[require_number_format_locale] NumberFormat without explicit locale. 1,234.56 vs 1.234,56 varies by device. Consequence: Numbers may be formatted incorrectly for users in different locales, leading to misinterpretation. {v3}',
    correctionMessage:
        'Pass a locale to NumberFormat (e.g., NumberFormat.decimalPattern(locale)). Use Intl.defaultLocale if device locale is intentional.',
    severity: DiagnosticSeverity.WARNING,
  );
  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check NumberFormat constructor
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'NumberFormat') return;

      // NumberFormat constructor takes pattern as first arg, locale as second
      final args = node.argumentList.arguments;
      if (args.length < 2) {
        reporter.atNode(node);
      }
    });

    // Check NumberFormat factory constructors
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'NumberFormat') return;

      // Factory constructors that need locale
      const Set<String> factoryMethods = <String>{
        'compact',
        'compactLong',
        'compactSimpleCurrency',
        'compactCurrency',
        'currency',
        'decimalPattern',
        'decimalPercentPattern',
        'percentPattern',
        'scientificPattern',
        'simpleCurrency',
      };

      final String methodName = node.methodName.name;
      if (!factoryMethods.contains(methodName)) return;

      // Check if locale is provided (as first positional or named 'locale')
      bool hasLocale = false;
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'locale') {
          hasLocale = true;
          break;
        }
        // First positional argument for methods that take locale positionally
        if (arg is! NamedArgument && node.argumentList.arguments.first == arg) {
          // Some methods like decimalPattern take locale as first positional
          if (methodName == 'decimalPattern' ||
              methodName == 'percentPattern' ||
              methodName == 'scientificPattern') {
            hasLocale = true;
            break;
          }
        }
      }

      if (!hasLocale) {
        reporter.atNode(node);
      }
    });
  }
}

/// Quick fix for [RequireNumberFormatLocaleRule].
///
/// Inserts `Intl.defaultLocale` as the locale argument so the developer
/// explicitly acknowledges that device-locale formatting is intended.

/// Warns when dates are formatted manually instead of using DateFormat.
///
/// Since: v2.3.9 | Updated: v17.15.1 | Rule version: v4
///
/// Alias: no_manual_date_format, use_dateformat
///
/// Manual date formatting produces inconsistent results across locales
/// and is error-prone. Use DateFormat from intl package instead.
///
/// **BAD:**
/// ```dart
/// '${date.day}/${date.month}/${date.year}'
/// '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day}'
/// date.toIso8601String().substring(0, 10)
/// ```
///
/// **GOOD:**
/// ```dart
/// DateFormat.yMd(locale).format(date)
/// DateFormat('yyyy-MM-dd', locale).format(date)
/// ```
///
/// **Exempt:** Map keys, cache keys, and internal identifiers (e.g. names
/// containing `key`, `cache`, `tag`, `hash`, `bucket`, `identifier`) are
/// not flagged, for interpolations and ISO-8601 slices alike; only
/// user-facing date formatting is in scope.
class AvoidManualDateFormattingRule extends SaropaLintRule {
  AvoidManualDateFormattingRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'avoid_manual_date_formatting',
    '[avoid_manual_date_formatting] Manual date formatting is error-prone, ignores locale, and can produce incorrect or confusing output for international users. This can break compliance, cause user confusion, and lead to support issues in global apps. {v4}',
    correctionMessage:
        'Use DateFormat from intl: DateFormat.yMd(locale).format(date). Audit all date formatting for locale coverage and add tests for internationalization. Document formatting logic for maintainability.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// DateTime properties that indicate manual formatting.
  static const Set<String> _dateProperties = <String>{
    'day',
    'month',
    'year',
    'hour',
    'minute',
    'second',
    'weekday',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addStringInterpolation((StringInterpolation node) {
      final int datePropertyCount = _countDateTimeProperties(node);

      if (datePropertyCount >= 2 && !_isNonDisplayContext(node)) {
        reporter.atNode(node);
      }
    });

    // Check for toIso8601String with substring (common manual pattern)
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'substring') return;

      final target = node.target;
      // FP fix: the key/bucket exemption applied only to interpolations, so
      // a machine day bucket sliced from ISO-8601 was reported as display
      // copy. Both detection shapes now share it.
      if (target is MethodInvocation &&
          target.methodName.name == 'toIso8601String' &&
          !_isNonDisplayContext(node)) {
        reporter.atNode(node);
      }
    });
  }

  /// Counts interpolation expressions that access DateTime properties.
  static int _countDateTimeProperties(StringInterpolation node) {
    int count = 0;

    for (final element in node.elements) {
      if (element is InterpolationExpression) {
        final expr = element.expression;
        String? propertyName;
        String? targetTypeName;

        if (expr is PropertyAccess) {
          propertyName = expr.propertyName.name;
          targetTypeName = expr.target?.staticType?.getDisplayString();
        } else if (expr is PrefixedIdentifier) {
          propertyName = expr.identifier.name;
          targetTypeName = expr.prefix.staticType?.getDisplayString();
        }

        if (propertyName != null &&
            _dateProperties.contains(propertyName) &&
            _isDateTimeName(targetTypeName)) {
          count++;
        }
      }
    }

    return count;
  }

  /// Internal-identifier name tokens. A variable or enclosing function whose
  /// name has one of these as a whole camelCase word builds a
  /// key/cache/hash/id — locale formatting does not apply, so a date-like
  /// interpolation there is not display copy.
  static const Set<String> _internalKeyTokens = <String>{
    'key',
    'cache',
    'tag',
    'hash',
    'bucket',
    'identifier',
    'id',
  };

  /// Returns true only if [typeName] is a concrete DateTime.
  ///
  /// An unknown type (null) is treated as NON-DateTime. The rule's correction
  /// tells the user to add locale formatting — wrong advice for the many
  /// project-specific date-like types (`HebrewDate`, `DateTimeNullable`, custom
  /// calendar structs) whose `.month`/`.day` getters share names with
  /// [_dateProperties]. Preferring a missed DateTime (when type info is
  /// unavailable) over a flood of false positives on custom types is the
  /// correct trade-off for a WARNING-level i18n rule.
  static bool _isDateTimeName(String? typeName) {
    if (typeName == null) return false;
    return typeName == 'DateTime' || typeName == 'DateTime?';
  }

  /// Returns true if the string is used in a non-display context such as
  /// a map key, cache key, or internal identifier.
  static bool _isNonDisplayContext(Expression node) {
    final parent = node.parent;

    // Used as a map subscript: map['${d.year}-${d.month}']
    if (parent is IndexExpression && parent.index == node) return true;

    // Passed as argument to map lookup/mutation methods
    if (parent is ArgumentList) {
      final grandparent = parent.parent;
      if (grandparent is MethodInvocation) {
        const Set<String> mapMethods = <String>{
          'putIfAbsent',
          'containsKey',
          'containsValue',
          'remove',
        };
        if (mapMethods.contains(grandparent.methodName.name)) return true;
      }
    }

    // Internal-key context that is not the direct initializer of a key-named
    // local: the interpolation may be returned from a key-builder function,
    // assigned to a key-named field, or nested inside one. Walk the ancestor
    // chain up to the enclosing named function and exempt when a key-named
    // VariableDeclaration or a key-named enclosing function/method is found.
    // Without this, `return '$label|${d.month}|${d.day}'` inside
    // `buildEventDedupKey` / `cacheKey(...)` is treated as display copy.
    AstNode? ancestor = node.parent;
    while (ancestor != null) {
      if (ancestor is VariableDeclaration &&
          _nameHasKeyToken(ancestor.name.lexeme)) {
        return true;
      }
      // The enclosing named function is the boundary: check its name, then
      // stop — a key token on some outer method does not make this
      // interpolation a key.
      if (ancestor is FunctionDeclaration) {
        return _nameHasKeyToken(ancestor.name.lexeme);
      }
      if (ancestor is MethodDeclaration) {
        return _nameHasKeyToken(ancestor.name.lexeme);
      }
      // A closure (FunctionExpression not owned by a FunctionDeclaration) is
      // also a boundary — do not climb out of it into an unrelated outer scope.
      if (ancestor is FunctionExpression &&
          ancestor.parent is! FunctionDeclaration) {
        break;
      }
      ancestor = ancestor.parent;
    }

    return false;
  }

  /// camelCase / snake_case words: an all-caps run (`ID` in `userID`), or an
  /// optional capital followed by lowercase letters and digits.
  ///
  /// Bug fix: the all-caps alternative could not keep a plural `s`, so
  /// `userIDs` split into `user`, `I`, `Ds` and lost its key token. The run
  /// may now end in one lowercase `s` when no further lowercase follows
  /// (`IDs` -> `ids`, which the plural check reduces to `id`).
  static final RegExp _nameWord = RegExp(r'[A-Z]+s?(?![a-z])|[A-Z]?[a-z0-9]+');

  /// True when one of [name]'s camelCase or snake_case WORDS is an
  /// internal-key token, or its plural (`dayKeys`, `userIds`).
  ///
  /// Bug fix: a substring test matched `id` inside `buildSidebar`,
  /// `providerLabel` and `validUntilText` (and `tag` inside `stage`), so
  /// display builders were exempted. Whole words keep `cacheKey`,
  /// `day_bucket` and `userId` exempt without those collisions.
  static bool _nameHasKeyToken(String name) {
    for (final Match match in _nameWord.allMatches(name)) {
      final String word = match.group(0)!.toLowerCase();
      if (_internalKeyTokens.contains(word)) return true;
      // Plural form: strip one trailing `s` and test again.
      if (word.endsWith('s') &&
          _internalKeyTokens.contains(word.substring(0, word.length - 1))) {
        return true;
      }
    }
    return false;
  }
}

/// Warns when currency/money values are formatted manually.
///
/// Since: v2.3.9 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: use_currency_format, no_manual_currency
///
/// Currency formatting requires proper symbol placement, decimal handling,
/// and grouping which varies by locale. Use NumberFormat.currency instead.
///
/// **BAD:**
/// ```dart
/// '\$${price.toStringAsFixed(2)}'
/// '${price} USD'
/// 'USD ' + price.toString()
/// '\$' + amount.toStringAsFixed(2)
/// ```
///
/// **GOOD:**
/// ```dart
/// NumberFormat.currency(locale: locale, symbol: '\$').format(price)
/// NumberFormat.simpleCurrency(locale: locale).format(price)
/// ```
class RequireIntlCurrencyFormatRule extends SaropaLintRule {
  RequireIntlCurrencyFormatRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'require_intl_currency_format',
    '[require_intl_currency_format] Currency value formatted manually using string interpolation with currency symbols. Symbol placement (prefix vs suffix), decimal separator (period vs comma), and digit grouping vary by locale. Manual formatting produces incorrect output for international users, causing financial confusion and misread amounts that undermine trust. {v3}',
    correctionMessage:
        'Use NumberFormat.currency(locale: locale, symbol: s) to format currency values, ensuring correct symbols and decimal placement for every locale.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Currency symbols that indicate manual currency formatting.
  static const Set<String> _currencySymbols = <String>{
    r'$',
    '€',
    '£',
    '¥',
    '₹',
    '₽',
    '₩',
    'USD',
    'EUR',
    'GBP',
    'JPY',
    'INR',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addStringInterpolation((StringInterpolation node) {
      // Check only literal string segments for currency symbols.
      // Using node.toSource() would match '$' from Dart interpolation
      // syntax, causing false positives on every interpolated string.
      bool hasCurrencySymbol = false;
      for (final element in node.elements) {
        if (element is InterpolationString) {
          final literal = element.value;
          for (final symbol in _currencySymbols) {
            if (literal.contains(symbol)) {
              hasCurrencySymbol = true;
              break;
            }
          }
          if (hasCurrencySymbol) break;
        }
      }

      if (!hasCurrencySymbol) return;

      // Check if contains number interpolation (likely price)
      for (final element in node.elements) {
        if (element is InterpolationExpression) {
          final expr = element.expression;
          // Check for toStringAsFixed which is common for prices
          if (expr is MethodInvocation &&
              expr.methodName.name == 'toStringAsFixed') {
            reporter.atNode(node);
            return;
          }
          // Check for simple variable that might be a price
          if (expr is SimpleIdentifier) {
            final name = expr.name.toLowerCase();
            if (name.contains('price') ||
                name.contains('amount') ||
                name.contains('cost') ||
                name.contains('total') ||
                name.contains('money')) {
              reporter.atNode(node);
              return;
            }
          }
        }
      }
    });

    // Check for string concatenation with currency symbols
    context.addBinaryExpression((BinaryExpression node) {
      if (node.operator.lexeme != '+') return;

      final left = node.leftOperand;
      final right = node.rightOperand;

      // Check if either side is a currency symbol string
      bool hasCurrencyString = false;
      if (left is SimpleStringLiteral) {
        for (final symbol in _currencySymbols) {
          if (left.value.contains(symbol)) {
            hasCurrencyString = true;
            break;
          }
        }
      }
      if (right is SimpleStringLiteral) {
        for (final symbol in _currencySymbols) {
          if (right.value.contains(symbol)) {
            hasCurrencyString = true;
            break;
          }
        }
      }

      if (hasCurrencyString) {
        reporter.atNode(node);
      }
    });
  }
}

final RegExp _intlPluralManualWordPattern = RegExp(
  r'\b(items?|files?|messages?|users?|days?|hours?|minutes?|'
  r'seconds?|photos?|videos?|comments?|posts?|results?|records?|'
  r'entries?|elements?|objects?|things?)\b',
  caseSensitive: false,
);

class _PluralWordLiteralScanner extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    if (!found && _intlPluralManualWordPattern.hasMatch(node.value)) {
      found = true;
      return;
    }
    super.visitSimpleStringLiteral(node);
  }

  @override
  void visitStringInterpolation(StringInterpolation node) {
    if (!found) {
      for (final InterpolationElement element in node.elements) {
        if (element is InterpolationString &&
            _intlPluralManualWordPattern.hasMatch(element.value)) {
          found = true;
          return;
        }
      }
    }
    if (!found) {
      super.visitStringInterpolation(node);
    }
  }
}

/// Warns when manual count-based string selection is used instead of Intl.plural.
///
/// Since: v2.3.10 | Updated: v4.14.0 | Rule version: v2
///
/// Alias: use_intl_plural, manual_plural
///
/// Different languages have different plural rules. Using Intl.plural ensures
/// correct pluralization across all supported languages.
///
/// **BAD:**
/// ```dart
/// String getMessage(int count) {
///   if (count == 0) return 'No items';
///   if (count == 1) return '1 item';
///   return '$count items';
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// String getMessage(int count) {
///   return Intl.plural(
///     count,
///     zero: 'No items',
///     one: 'One item',
///     other: '$count items',
///   );
/// }
/// ```
///
/// Plural-looking words are detected only inside string or interpolation literal
/// fragments, not by scanning raw method text (so code like `(hour == 12)`
/// cannot be mistaken for the word "hour" inside a string).
///
/// Count-to-one checks require the integer literal **1** (not a leading digit of
/// `12`, `100`, etc.), so 12-hour clocks and similar label mappers are not
/// treated as manual plural branches solely from `== 12` / `== 100`.
class RequireIntlPluralRulesRule extends SaropaLintRule {
  RequireIntlPluralRulesRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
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

  static const LintCode _code = LintCode(
    'require_intl_plural_rules',
    '[require_intl_plural_rules] Manual pluralization logic using if/else or ternary expressions on count values. Languages such as Russian, Arabic, and Polish have complex plural categories (zero, one, two, few, many, other) that simple singular/plural branching cannot handle. This produces grammatically incorrect text for international users and breaks translation workflows. {v2}',
    correctionMessage:
        'Replace manual plural logic with Intl.plural() to handle pluralization correctly in every supported language.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Cached regex for counting `return '...'` / `return "..."` sites only.
  static final RegExp _returnStringPattern = RegExp(r'''return\s*['"]''');

  /// Same literal-only plural scan as production; used by unit tests.
  static bool stringLiteralsSuggestManualPlural(FunctionBody body) {
    final _PluralWordLiteralScanner scanner = _PluralWordLiteralScanner();
    body.accept(scanner);
    return scanner.found;
  }

  /// Matches `param == 1` / `param != 1` / `1 == param` using the literal
  /// integer **1**, not a `1` inside `12`, `100`, `1024`, etc.
  static RegExp countComparisonPatternFor(String countParamName) {
    final String escaped = RegExp.escape(countParamName);
    return RegExp(
      '$escaped\\s*[=!]=\\s*1(?![0-9])|'
      '(?<![0-9])1\\s*[=!]=\\s*$escaped',
    );
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Method must return String
      final TypeAnnotation? returnType = node.returnType;
      if (returnType == null) return;
      if (returnType.toSource() != 'String') return;

      // Method must have an int parameter (the count)
      final FormalParameterList? paramList = node.parameters;
      if (paramList == null) return;

      String? countParamName;
      for (final FormalParameter param in paramList.parameters) {
        String? typeName;
        String? paramName;

        if (param is RegularFormalParameter &&
            param.functionTypedSuffix == null) {
          typeName = param.type?.toSource();
          paramName = param.name?.lexeme;
        }

        if (typeName == 'int' && paramName != null) {
          countParamName = paramName;
          break;
        }
      }

      if (countParamName == null) return;

      final FunctionBody body = node.body;
      final String bodySource = body.toSource();

      // Already using Intl.plural - good!
      if (RegExp(r'\bIntl\.plural\b').hasMatch(bodySource)) return;

      // Check that the int parameter is compared to 1 (typical pluralization)
      // Only == 1 or != 1 patterns indicate pluralization logic.
      // Comparisons like <= 0 or > 2 are validation checks, not pluralization.
      // Bound the literal `1` so `hour == 12` / `build == 100` do not match.
      if (!countComparisonPatternFor(countParamName).hasMatch(bodySource)) {
        return;
      }

      // Must have multiple return statements with strings (different plurals)
      final int returnCount = _returnStringPattern
          .allMatches(bodySource)
          .length;

      // Need at least 2 different string returns (singular/plural)
      if (returnCount < 2) return;

      // Plural indicators must appear inside real string / interpolation
      // fragments (regex on full bodySource can span from closing ' to the
      // next quote and treat `(hour == …)` as containing `\bhour\b`).
      if (stringLiteralsSuggestManualPlural(body)) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// NEW RULES v2.3.11
// =============================================================================

/// Warns when Intl.message args don't match placeholders in the message.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: intl_args_placeholders, intl_message_args
///
/// Intl.message placeholders must have matching args. Mismatched args cause
/// runtime errors or missing translations.
///
/// **BAD:**
/// ```dart
/// Intl.message(
///   'Hello $name, you have $count items',
///   args: [name], // Missing count!
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// Intl.message(
///   'Hello $name, you have $count items',
///   args: [name, count],
/// );
/// ```
class RequireIntlArgsMatchRule extends SaropaLintRule {
  RequireIntlArgsMatchRule() : super(code: _code);

  /// Mismatched args cause runtime errors in translations.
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

  static const LintCode _code = LintCode(
    'require_intl_args_match',
    '[require_intl_args_match] The placeholders in your Intl.message string do not match the arguments provided in the args list. Missing, extra, or mismatched arguments cause runtime errors, broken translations, and can result in untranslated or incorrect messages in production. This is a common source of i18n bugs and can break localization workflows. {v3}',
    correctionMessage:
        'Update your Intl.message so every placeholder in the string has a matching argument in the args list, and vice versa. Example: args: [name, count] for "Hello {name}, you have {count} messages". Audit your codebase for mismatches and add tests to catch i18n errors before release.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (methodName != 'message') return;

      // Check if it's Intl.message
      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Intl') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;

      // Get the message string
      final Expression messageArg = args.arguments.first.argumentExpression;
      String? messageText;

      if (messageArg is SimpleStringLiteral) {
        messageText = messageArg.value;
      } else if (messageArg is StringInterpolation) {
        // For interpolated strings, get the full source
        messageText = messageArg.toSource();
      }

      if (messageText == null) return;

      // Count placeholders in message ($ followed by word characters)
      final RegExp placeholderPattern = RegExp(r'\$(\w+)');
      final Iterable<RegExpMatch> placeholders = placeholderPattern.allMatches(
        messageText,
      );
      final int placeholderCount = placeholders.length;

      if (placeholderCount == 0) return;

      // Find args parameter
      int argsCount = 0;
      for (final Argument arg in args.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'args') {
          final Expression argsValue = arg.argumentExpression;
          if (argsValue is ListLiteral) {
            argsCount = argsValue.elements.length;
          }
          break;
        }
      }

      // Warn if counts don't match
      if (argsCount != placeholderCount) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when string concatenation is used for localized text.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: no_concat_l10n, string_plus_l10n, l10n_concatenation
///
/// HEURISTIC: String concatenation breaks word order in RTL languages
/// and languages with different grammatical structures.
///
/// **BAD:**
/// ```dart
/// Text('Hello, ' + userName + '!'); // Word order varies by language
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(l10n.greeting(userName)); // Translation handles word order
/// ```
class AvoidStringConcatenationForL10nRule extends SaropaLintRule {
  AvoidStringConcatenationForL10nRule() : super(code: _code);

  /// Concatenation breaks translations in RTL and complex languages.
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

  static const LintCode _code = LintCode(
    'avoid_string_concatenation_for_l10n',
    '[avoid_string_concatenation_for_l10n] String concatenation may break word order in other languages. HEURISTIC: String concatenation breaks word order in RTL languages and languages with different grammatical structures. {v2}',
    correctionMessage:
        'Use parameterized translations: l10n.greeting(name) instead of concatenation. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      // Check for string + variable pattern
      if (node.operator.lexeme != '+') return;

      // Check if either side is a string literal
      final bool hasStringLiteral =
          node.leftOperand is SimpleStringLiteral ||
          node.rightOperand is SimpleStringLiteral;

      if (!hasStringLiteral) return;

      // Check if inside a Text widget or similar UI context
      AstNode? current = node.parent;
      while (current != null) {
        if (current is InstanceCreationExpression) {
          final String typeName = current.constructorName.type.name.lexeme;
          if (typeName == 'Text' ||
              typeName == 'RichText' ||
              typeName == 'SelectableText') {
            reporter.atNode(node);
            return;
          }
        }
        current = current.parent;
      }
    });
  }
}

// =============================================================================
// NEW ROADMAP STAR RULES - Internationalization Rules
// =============================================================================

/// Warns when numbers are displayed without proper formatting.
///
/// Since: v4.1.4 | Updated: v4.13.0 | Rule version: v2
///
/// Use NumberFormat for locale-aware number display. Raw numbers
/// don't respect locale-specific decimal separators and grouping.
///
/// **BAD:**
/// ```dart
/// Text('${price.toStringAsFixed(2)}'); // 1234.56 in all locales
/// Text('$count items'); // No thousand separators
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(NumberFormat.currency(locale: locale).format(price)); // $1,234.56
/// Text(NumberFormat.decimalPattern(locale).format(count)); // 1,234
/// ```
class PreferNumberFormatRule extends SaropaLintRule {
  PreferNumberFormatRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'prefer_number_format',
    '[prefer_number_format] Number displayed without locale formatting. '
        'Different locales use different decimal/grouping separators. {v2}',
    correctionMessage:
        'Use NumberFormat.decimalPattern(locale).format(number) for i18n.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for toStringAsFixed, toString on numbers in UI context
      final String methodName = node.methodName.name;
      if (methodName != 'toStringAsFixed' && methodName != 'toString') return;

      // Check if target is a numeric type
      final targetType = node.target?.staticType;
      if (targetType == null) return;

      final typeName = targetType.getDisplayString();
      if (typeName != 'double' && typeName != 'int' && typeName != 'num') {
        return;
      }

      // Check if inside a Text widget
      if (_isInsideTextWidget(node)) {
        reporter.atNode(node);
      }
    });

    // Also check for string interpolation of numbers
    context.addInterpolationExpression((InterpolationExpression node) {
      final Expression expr = node.expression;
      final exprType = expr.staticType;
      if (exprType == null) return;

      final typeName = exprType.getDisplayString();
      if (typeName == 'double' || typeName == 'int' || typeName == 'num') {
        // FP fix: DateTime components (day, hour, minute, ...) are bounded
        // below 1000, so no grouping/decimal separator can ever apply.
        if (_isDateTimeComponent(expr)) return;
        if (_isInsideTextWidget(node)) {
          reporter.atNode(node);
        }
      }
    });
  }

  /// Getters on `DateTime` whose values are structurally bounded (<= 999),
  /// so locale grouping/decimal formatting is irrelevant. `year` is excluded
  /// on purpose: it is 4 digits and some locales do group those.
  static const Set<String> _boundedDateTimeGetters = <String>{
    'day',
    'hour',
    'minute',
    'second',
    'millisecond',
    'microsecond',
    'month',
    'weekday',
  };

  /// True when [expr] is `<DateTime>.day` etc. (PrefixedIdentifier or
  /// PropertyAccess). Checks the receiver's static type so an unrelated
  /// class with a `day` getter is still reported.
  bool _isDateTimeComponent(Expression expr) {
    final String name;
    final DartType? targetType;
    if (expr is PrefixedIdentifier) {
      name = expr.identifier.name;
      targetType = expr.prefix.staticType;
    } else if (expr is PropertyAccess) {
      name = expr.propertyName.name;
      targetType = expr.realTarget.staticType;
    } else {
      return false;
    }
    if (!_boundedDateTimeGetters.contains(name)) return false;
    // getDisplayString on a nullable type yields 'DateTime?'; accept both.
    final String? display = targetType?.getDisplayString();
    return display == 'DateTime' || display == 'DateTime?';
  }

  bool _isInsideTextWidget(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is InstanceCreationExpression) {
        final String typeName = current.constructorName.type.name.lexeme;
        if (typeName == 'Text' ||
            typeName == 'RichText' ||
            typeName == 'SelectableText') {
          return true;
        }
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when Intl.message arguments don't match placeholders.
///
/// Since: v4.1.4 | Updated: v4.13.0 | Rule version: v2
///
/// Intl.message placeholders like {name} must have matching args.
/// Mismatched arguments cause runtime errors.
///
/// **BAD:**
/// ```dart
/// Intl.message(
///   'Hello {name}, you have {count} messages',
///   args: [name], // Missing 'count' argument!
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Intl.message(
///   'Hello {name}, you have {count} messages',
///   args: [name, count],
/// )
/// ```
class ProvideCorrectIntlArgsRule extends SaropaLintRule {
  ProvideCorrectIntlArgsRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'provide_correct_intl_args',
    '[provide_correct_intl_args] Intl.message args count does not match '
        'placeholders. This will cause runtime errors. {v2}',
    correctionMessage:
        'Ensure args list matches all {placeholder} names in the message.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for Intl.message or Intl.plural
      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Intl') return;

      final String methodName = node.methodName.name;
      if (methodName != 'message' && methodName != 'plural') return;

      // Get the message string
      final args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final firstArg = args.first;
      String? messageText;
      if (firstArg is SimpleStringLiteral) {
        messageText = firstArg.value;
      } else if (firstArg is AdjacentStrings) {
        messageText = firstArg.strings
            .whereType<SimpleStringLiteral>()
            .map((s) => s.value)
            .join();
      }

      if (messageText == null) return;

      // Count placeholders in message
      final placeholderPattern = RegExp(r'\{(\w+)\}');
      final placeholders = placeholderPattern
          .allMatches(messageText)
          .map((m) => m.group(1))
          .whereType<String>()
          .toSet();

      // Find args parameter
      for (final arg in args) {
        if (arg is NamedArgument && arg.name.lexeme == 'args') {
          final argsExpr = arg.argumentExpression;
          if (argsExpr is ListLiteral) {
            final argsCount = argsExpr.elements.length;
            if (argsCount != placeholders.length) {
              reporter.atNode(arg);
            }
          }
          break;
        }
      }
    });
  }
}

// =============================================================================
// avoid_string_concatenation_l10n
// =============================================================================

/// String concatenation breaks word order in translations.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Different languages have different word orders. Concatenating strings
/// makes proper translation impossible.
///
/// **BAD:**
/// ```dart
/// Text('Hello ' + userName + '!');  // Word order is fixed
/// Text('$greeting $name');  // Same problem with interpolation
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(AppLocalizations.of(context).greeting(name));  // Proper l10n
/// Text(Intl.message('Hello {name}!', args: [name]));
/// ```
class AvoidStringConcatenationL10nRule extends SaropaLintRule {
  AvoidStringConcatenationL10nRule() : super(code: _code);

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
    'avoid_string_concatenation_l10n',
    '[avoid_string_concatenation_l10n] String concatenation in UI breaks '
        'word order for translations. {v2}',
    correctionMessage:
        'Use Intl.message with placeholders or a localization solution that '
        'supports proper word order.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Matches any ASCII letter — used to detect translatable word content.
  static final RegExp _letterRegex = RegExp('[a-zA-Z]');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Text') return;

      final args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final firstArg = args.first;

      // Check for binary expression (string concatenation)
      if (firstArg is BinaryExpression) {
        if (firstArg.operator.lexeme == '+') {
          reporter.atNode(firstArg);
        }
      }

      // Check for string interpolation with variables
      if (firstArg is StringInterpolation) {
        int interpolationCount = 0;
        bool hasWordContent = false;

        for (final InterpolationElement element in firstArg.elements) {
          if (element is InterpolationExpression) {
            interpolationCount++;
          } else if (element is InterpolationString) {
            // Check if literal text contains letters (translatable words).
            // Pure separators like ' / ', ' x ', ' : ' are not translatable.
            if (_letterRegex.hasMatch(element.value)) {
              hasWordContent = true;
            }
          }
        }
        // Only flag strings that have multiple interpolations AND
        // natural language text that would need translation.
        if (interpolationCount >= 2 && hasWordContent) {
          reporter.atNode(firstArg);
        }
      }
    });
  }
}

// =============================================================================
// prefer_intl_message_description
// =============================================================================

/// Intl.message should include description for translators.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Translators need context to translate correctly. The desc parameter
/// explains when and how the string is used.
///
/// **BAD:**
/// ```dart
/// Intl.message('Submit');  // No context for translator
/// ```
///
/// **GOOD:**
/// ```dart
/// Intl.message(
///   'Submit',
///   desc: 'Button text to submit the registration form',
/// );
/// ```
class PreferIntlMessageDescriptionRule extends SaropaLintRule {
  PreferIntlMessageDescriptionRule() : super(code: _code);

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
    'prefer_intl_message_description',
    '[prefer_intl_message_description] Intl.message missing description (desc). Translators lack context, leading to poor or incorrect translations. {v2}',
    correctionMessage:
        'Add a desc parameter to Intl.message explaining when and where this text is shown. Example: desc: "Shown on login screen after failed attempt."',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for Intl.message
      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Intl') return;

      if (node.methodName.name != 'message') return;

      // Check for desc parameter
      bool hasDesc = false;
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'desc') {
          hasDesc = true;
          break;
        }
      }

      if (!hasDesc) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// avoid_hardcoded_locale_strings
// =============================================================================

/// User-visible strings should use localization.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Hardcoded strings in Text widgets can't be translated.
///
/// **BAD:**
/// ```dart
/// Text('Welcome back!');  // Hardcoded English
/// ```
///
/// **GOOD:**
/// ```dart
/// Text(AppLocalizations.of(context).welcomeBack);
/// ```
class AvoidHardcodedLocaleStringsRule extends SaropaLintRule {
  AvoidHardcodedLocaleStringsRule() : super(code: _code);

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
    'avoid_hardcoded_locale_strings',
    '[avoid_hardcoded_locale_strings] `[HEURISTIC]` Hardcoded string in '
        'Text widget. Use localization for user-visible text. {v2}',
    correctionMessage:
        'Replace with AppLocalizations.of(context).yourString or Intl.message.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Strings that are likely not user-visible or don't need translation
  static const Set<String> _ignoredPatterns = <String>{
    'http',
    'https',
    'mailto:',
    'tel:',
    '.com',
    '.org',
    '.net',
    '@',
    '©',
    '®',
    '™',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Text') return;

      final args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final firstArg = args.first;

      // Check for string literal
      String? stringValue;
      if (firstArg is SimpleStringLiteral) {
        stringValue = firstArg.value;
      } else if (firstArg is AdjacentStrings) {
        stringValue = firstArg.strings
            .whereType<SimpleStringLiteral>()
            .map((s) => s.value)
            .join();
      }

      if (stringValue == null) return;

      // Ignore empty strings and single characters
      if (stringValue.length <= 1) return;

      // Ignore strings that look like URLs, emails, etc.
      for (final pattern in _ignoredPatterns) {
        if (stringValue.toLowerCase().contains(pattern)) return;
      }

      // Ignore strings that are just numbers or punctuation
      if (RegExp(r'^[\d\s\.,!?]+$').hasMatch(stringValue)) return;

      // Ignore strings that look like identifiers
      if (RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(stringValue)) return;

      reporter.atNode(firstArg);
    });
  }
}

// =============================================================================
// require_rtl_layout_support
// =============================================================================

/// Warns when hardcoded left/right directional values are used in layouts.
///
/// Since: v4.16.0 | Rule version: v2
///
/// Alias: rtl_support, directional_layout, rtl_layout_awareness
///
/// **Quick fix available:** rewrites `TextAlign` and `Alignment` values to
/// their start/end forms (not `EdgeInsets.fromLTRB`).
///
/// RTL (right-to-left) languages such as Arabic, Hebrew, Persian, and Urdu
/// affect over 500 million users worldwide. Hardcoded left/right values
/// render incorrectly for RTL languages. Use directional equivalents
/// (start/end) that automatically adapt to the text direction.
///
/// This rule is broader than `require_directional_widgets` (INFO) and
/// additionally detects `TextAlign.left/right`, `EdgeInsets.fromLTRB`,
/// and `Alignment.*Left/*Right` prefixed identifiers.
///
/// **BAD:**
/// ```dart
/// Padding(padding: EdgeInsets.fromLTRB(16, 0, 0, 0))
/// Text('Hello', textAlign: TextAlign.left)
/// Align(alignment: Alignment.centerLeft)
/// ```
///
/// **GOOD:**
/// ```dart
/// Padding(padding: EdgeInsetsDirectional.only(start: 16))
/// Text('Hello', textAlign: TextAlign.start)
/// Align(alignment: AlignmentDirectional.centerStart)
/// ```
class RequireRtlLayoutSupportRule extends SaropaLintRule {
  RequireRtlLayoutSupportRule() : super(code: _code);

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

  // Offers start/end equivalents; the producer declines when the rewrite could
  // not compile (see [RequireRtlLayoutSupportFix]).
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RequireRtlLayoutSupportFix(context: context),
  ];

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_rtl_layout_support',
    '[require_rtl_layout_support] Hardcoded left/right directional value '
        'detected. This layout will render incorrectly for RTL (right-to-left) '
        'languages such as Arabic, Hebrew, Persian, and Urdu, affecting over '
        '500 million users worldwide. Use directional equivalents (start/end) '
        'that automatically adapt to the text direction, ensuring your layout '
        'works correctly in both LTR and RTL contexts. {v2}',
    correctionMessage:
        'Replace left/right with start/end equivalents: '
        'EdgeInsetsDirectional instead of EdgeInsets, '
        'TextAlign.start instead of TextAlign.left, '
        'AlignmentDirectional.centerStart instead of Alignment.centerLeft.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _alignmentLeftRight = <String>{
    'centerLeft',
    'centerRight',
    'topLeft',
    'topRight',
    'bottomLeft',
    'bottomRight',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Detect EdgeInsets.fromLTRB constructor
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorSource = node.constructorName.toSource();
      // FP fix: equal left and right insets mirror onto themselves, so the
      // result is identical under RTL and there is nothing to convert.
      if (constructorSource == 'EdgeInsets.fromLTRB' &&
          !_hasEqualHorizontalInsets(node.argumentList)) {
        reporter.atNode(node.constructorName, code);
      }
    });

    // Detect TextAlign.left/right and Alignment.*Left/*Right
    context.addPrefixedIdentifier((PrefixedIdentifier node) {
      final String prefix = node.prefix.name;
      final String identifier = node.identifier.name;

      // TextAlign.left or TextAlign.right
      if (prefix == 'TextAlign' &&
          (identifier == 'left' || identifier == 'right')) {
        // Skip identity enum-mapper arms — see [_isIdentityEnumMapperArm].
        if (_isIdentityEnumMapperArm(node, identifier)) return;
        reporter.atNode(node);
        return;
      }

      // Alignment.centerLeft, Alignment.topRight, etc.
      if (prefix == 'Alignment' && _alignmentLeftRight.contains(identifier)) {
        // Skip identity enum-mapper arms — see [_isIdentityEnumMapperArm].
        if (_isIdentityEnumMapperArm(node, identifier)) return;
        reporter.atNode(node);
        return;
      }
    });
  }

  /// True when the `fromLTRB` left (1st) and right (3rd) arguments are
  /// provably the same value.
  static bool _hasEqualHorizontalInsets(ArgumentList args) {
    final List<Argument> list = args.arguments.toList();
    // Incomplete call: nothing to prove, so keep the report.
    if (list.length != 4) return false;
    return _isSameInset(list[0].argumentExpression, list[2].argumentExpression);
  }

  /// Numeric literals compare by value (`8` equals `8.0`); variable and
  /// property reads, optionally negated, compare by source. Anything with a
  /// call is rejected because two evaluations need not agree.
  static bool _isSameInset(Expression left, Expression right) {
    if (left is IntegerLiteral || left is DoubleLiteral) {
      final num? value = _literalValue(left);
      return value != null && value == _literalValue(right);
    }
    if (left is PrefixExpression && right is PrefixExpression) {
      return left.operator.lexeme == '-' &&
          right.operator.lexeme == '-' &&
          _isSameInset(left.operand, right.operand);
    }
    final bool isRead =
        left is SimpleIdentifier ||
        left is PrefixedIdentifier ||
        left is PropertyAccess && left.target is! MethodInvocation;
    return isRead && left.toSource() == right.toSource();
  }

  /// Value of a numeric literal, or null for any other expression.
  static num? _literalValue(Expression expr) => switch (expr) {
    IntegerLiteral() => expr.value,
    DoubleLiteral() => expr.value,
    _ => null,
  };

  // Recognize the physical-corner / physical-side enum-mapper pattern, e.g.
  // `AlignmentOption.topLeft => Alignment.topLeft`. When an enum's member name
  // commits the public API to physical-direction semantics, mapping it to
  // `AlignmentDirectional.*Start/*End` (or the directional `TextAlign`) would
  // silently flip the result under RTL — the opposite of the API contract.
  // Reporting on these arms forces every consumer to suppress, and Dart's
  // line-immediate `// ignore:` cannot suppress the four sibling arms with a
  // single directive (see bugs/require_rtl_layout_support_false_positive_*.md).
  //
  // Only skips when the lint target IS the case's expression and the case's
  // constant pattern is a same-named enum constant — leaves any non-identity
  // mapping (e.g. `MyEnum.start => Alignment.topLeft`) reportable.
  static bool _isIdentityEnumMapperArm(
    PrefixedIdentifier node,
    String identifier,
  ) {
    final AstNode? parent = node.parent;
    if (parent is! SwitchExpressionCase) return false;
    // Guard against cases where `node` is nested in a larger expression
    // (e.g. `MyEnum.x => Alignment.topLeft.add(...)`); only the bare-RHS
    // identity mapping carries the API-contract guarantee.
    if (!identical(parent.expression, node)) return false;

    final DartPattern pattern = parent.guardedPattern.pattern;
    if (pattern is! ConstantPattern) return false;

    final Expression patternExpr = pattern.expression;
    if (patternExpr is! PrefixedIdentifier) return false;

    return patternExpr.identifier.name == identifier;
  }
}
