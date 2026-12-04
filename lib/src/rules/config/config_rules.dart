// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'dart:io' show File;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../../conditional_import_utils.dart';
import '../../mode_constants_utils.dart';
import '../../saropa_lint_rule.dart';

// =============================================================================
// Configuration & Environment Rules (v4.1.6)
// =============================================================================

/// Warns when hardcoded configuration values are detected.
///
/// Since: v4.1.6 | Updated: v4.14.0 | Rule version: v5
///
/// Hardcoded URLs, API keys, and configuration values make code
/// difficult to maintain and deploy to different environments.
///
/// `[HEURISTIC]` - Uses pattern matching to detect configuration values.
///
/// **BAD:**
/// ```dart
/// final apiUrl = 'https://api.example.com/v1';
/// final apiKey = 'sk_live_abc123';
/// final baseUrl = 'http://localhost:3000';
/// ```
///
/// **GOOD:**
/// ```dart
/// final apiUrl = const String.fromEnvironment('API_URL');
/// final apiKey = dotenv.env['API_KEY'];
/// final baseUrl = AppConfig.instance.baseUrl;
/// // Centralized named constants (top-level const or static const fields)
/// const String kApiUrl = 'https://api.example.com/v1';
/// class ServerConstants {
///   static const String cdnBase = 'https://cdn.example.com/pkg';
/// }
/// ```
class AvoidHardcodedConfigRule extends SaropaLintRule {
  AvoidHardcodedConfigRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_hardcoded_config',
    '[avoid_hardcoded_config] Hardcoded configuration value detected. Embedding URLs, ports, API keys, or feature flags directly in source code makes the app inflexible across environments (dev, staging, production) and forces a rebuild for every configuration change, increasing deployment risk. {v5}',
    correctionMessage:
        'Use String.fromEnvironment, dotenv, or a config service for environment-specific values.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Patterns that suggest hardcoded config
  static final RegExp _urlPattern = RegExp(
    r'^https?://[a-z0-9]',
    caseSensitive: false,
  );

  static final RegExp _keyPattern = RegExp(
    r'^(sk_|pk_|api_|key_|secret_|token_)[a-zA-Z0-9]+$',
    caseSensitive: false,
  );

  // Variable name patterns that suggest config
  static final RegExp _configNamePattern = RegExp(
    r'(api|base|host|server|endpoint|url|key|secret|token|password|credential)',
    caseSensitive: false,
  );

  /// Well-known stable domains that are not environment-dependent config.
  static const List<String> _safeUrlDomains = <String>[
    'pub.dev',
    'github.com',
    'dart.dev',
    'flutter.dev',
    'googleapis.com/auth',
  ];

  static bool _isSafeUrl(String value) {
    for (final String domain in _safeUrlDomains) {
      if (value.contains(domain)) return true;
    }
    return false;
  }

  /// Top-level `const` and class `static const` fields are the intended
  /// single place for fixed URLs/keys; skip those initializers.
  static bool _isNamedCompileTimeConstant(VariableDeclaration node) {
    final AstNode? list = node.parent;
    if (list is! VariableDeclarationList || !list.isConst) return false;
    final AstNode? container = list.parent;
    if (container is TopLevelVariableDeclaration) return true;
    if (container is FieldDeclaration) {
      return container.isStatic;
    }
    return false;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclaration((VariableDeclaration node) {
      final Expression? initializer = node.initializer;
      if (initializer is! StringLiteral) return;

      final String? value = initializer.stringValue;
      if (value == null || value.isEmpty) return;

      final String varName = node.name.lexeme;

      // Check if variable name suggests config
      if (!_configNamePattern.hasMatch(varName)) return;

      // Check if value looks like a hardcoded config
      if (_urlPattern.hasMatch(value) || _keyPattern.hasMatch(value)) {
        if (!_isSafeUrl(value) && !_isNamedCompileTimeConstant(node)) {
          reporter.atNode(node);
        }
      }
    });

    // Also check top-level constants
    context.addTopLevelVariableDeclaration((TopLevelVariableDeclaration node) {
      for (final VariableDeclaration variable in node.variables.variables) {
        final Expression? initializer = variable.initializer;
        if (initializer is! StringLiteral) continue;

        final String? value = initializer.stringValue;
        if (value == null || value.isEmpty) continue;

        final String varName = variable.name.lexeme;

        // Check for URL or key patterns in config-named variables
        if (_configNamePattern.hasMatch(varName)) {
          if (_urlPattern.hasMatch(value) || _keyPattern.hasMatch(value)) {
            if (!_isSafeUrl(value) && !_isNamedCompileTimeConstant(variable)) {
              reporter.atNode(variable);
            }
          }
        }
      }
    });
  }
}

/// Detects hardcoded configuration values in test files at reduced severity.
///
/// Since: v4.8.2 | Updated: v4.13.0 | Rule version: v2
///
/// Test files routinely contain hardcoded URLs, ports, and paths as test
/// fixture data. This variant of [AvoidHardcodedConfigRule] surfaces these
/// at INFO level for awareness without blocking, since the advice to
/// externalize configuration does not apply to test inputs.
///
/// `[HEURISTIC]` - Uses pattern matching to detect configuration values.
///
/// **BAD:**
/// ```dart
/// // test/utils_test.dart
/// final url = 'https://api.example.com/v1/users'; // INFO
/// ```
///
/// **GOOD:**
/// ```dart
/// // test/utils_test.dart
/// const testUrl = 'https://api.example.com/v1/users'; // const preferred
/// ```
class AvoidHardcodedConfigTestRule extends SaropaLintRule {
  AvoidHardcodedConfigTestRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  @override
  Set<FileType>? get applicableFileTypes => const <FileType>{FileType.test};

  static const LintCode _code = LintCode(
    'avoid_hardcoded_config_test',
    '[avoid_hardcoded_config_test] Hardcoded configuration detected in test file. '
        'Consider using a const or shared test helper. {v2}',
    correctionMessage:
        'Extract to a const or shared test fixture if reused across tests.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclaration((VariableDeclaration node) {
      if (_isHardcodedConfig(node)) {
        reporter.atNode(node);
      }
    });

    context.addTopLevelVariableDeclaration((TopLevelVariableDeclaration node) {
      for (final VariableDeclaration variable in node.variables.variables) {
        if (_isHardcodedConfig(variable)) {
          reporter.atNode(variable);
        }
      }
    });
  }

  static bool _isHardcodedConfig(VariableDeclaration node) {
    if (AvoidHardcodedConfigRule._isNamedCompileTimeConstant(node)) {
      return false;
    }
    final Expression? initializer = node.initializer;
    if (initializer is! StringLiteral) return false;

    final String? value = initializer.stringValue;
    if (value == null || value.isEmpty) return false;

    final String varName = node.name.lexeme;
    if (!AvoidHardcodedConfigRule._configNamePattern.hasMatch(varName)) {
      return false;
    }

    return AvoidHardcodedConfigRule._urlPattern.hasMatch(value) ||
        AvoidHardcodedConfigRule._keyPattern.hasMatch(value);
  }
}

/// Warns when production and development config are mixed in the same class.
///
/// Since: v4.1.6 | Updated: v4.13.0 | Rule version: v4
///
/// `[HEURISTIC]` - Uses pattern matching to detect prod/dev indicators.
///
/// Mixing production URLs/keys with development settings causes
/// accidental production data corruption or security leaks. This rule
/// detects classes with both production indicators (prod, production,
/// live, release) and development indicators (dev, debug, staging, test,
/// local) in field names or values.
///
/// Fields using Flutter's mode constants (`kReleaseMode`, `kDebugMode`,
/// `kProfileMode`) are considered "properly conditional" and excluded
/// from detection, since they intentionally handle both environments.
///
/// **BAD:**
/// ```dart
/// class Config {
///   static const apiUrl = 'https://api.prod.example.com'; // Production!
///   static const debug = true; // But debug mode!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class Config {
///   static const apiUrl = kReleaseMode
///       ? 'https://api.prod.example.com'
///       : 'https://api.dev.example.com';
///   static const debug = !kReleaseMode;
/// }
/// ```
///
/// **GOOD:** (enum with mode-conditional assignment)
/// ```dart
/// enum AppMode { release, profile, debug }
///
/// class AppModeSettings {
///   // Uses kDebugMode - properly conditional, not flagged
///   static const AppMode mode = kDebugMode
///       ? AppMode.debug
///       : (kProfileMode ? AppMode.profile : AppMode.release);
/// }
/// ```
class AvoidMixedEnvironmentsRule extends SaropaLintRule {
  AvoidMixedEnvironmentsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  // Performance: Only run on files with class declarations
  @override
  bool get requiresClassDeclaration => true;

  static const LintCode _code = LintCode(
    'avoid_mixed_environments',
    '[avoid_mixed_environments] Mixing production and development configuration in your codebase creates serious security vulnerabilities. Debug APIs may expose sensitive data, development endpoints can corrupt production databases, and credentials may leak to unauthorized users. This can result in data breaches, compliance violations, and loss of user trust. Environment-specific configuration must be strictly separated and managed. {v4}',
    correctionMessage:
        'Use conditional configuration based on kReleaseMode, environment variables, or build flavors to separate production and development settings. Audit your codebase for hardcoded endpoints, credentials, or debug flags and refactor to ensure strict separation. Document environment management practices for your team and enforce them in code reviews.',
    severity: DiagnosticSeverity.ERROR,
  );

  // Environment keywords are matched as WHOLE WORDS, never as substrings.
  // A plain `contains`/unanchored-regex match flags `release_notes` (release),
  // `latest` (test), `developer` (dev), `delivery` (live), `locale` (local) —
  // all extremely common English fragments — producing false "mixed
  // environment" reports on classes that have nothing to do with env
  // separation. A `\b`/`[A-Za-z]`-lookaround regex also fails: `\b` treats `_`
  // as a word char (so `release_notes` still matches), and `[A-Za-z]`
  // lookarounds miss camelCase humps (so `apiUrlProd`/`debugFlag` stop
  // matching). The robust signal is tokenizing the identifier into words —
  // splitting on non-letters AND camelCase humps — and testing exact equality.
  static const Set<String> _prodTokens = <String>{
    'prod',
    'production',
    'live',
    'release',
  };

  static const Set<String> _devTokens = <String>{
    'dev',
    'development',
    'debug',
    'staging',
    'test',
    'local',
    'localhost',
  };

  // lower/digit→Upper boundary so camelCase splits into separate words.
  static final RegExp _camelBoundary = RegExp(r'([a-z0-9])([A-Z])');

  // Run of non-letters (underscores, digits, slashes, dots, quotes, …).
  static final RegExp _nonLetterRun = RegExp(r'[^a-z]+');

  // Splits an identifier or source fragment into lowercase word tokens so
  // environment keywords only match whole words: `apiUrlProd` → [api, url,
  // prod], `release_notes` → [release, notes], `latest` → [latest].
  static List<String> _wordTokens(String input) {
    final String withBreaks = input.replaceAllMapped(
      _camelBoundary,
      (Match m) => '${m[1]} ${m[2]}',
    );
    return withBreaks
        .toLowerCase()
        .split(_nonLetterRun)
        .where((String token) => token.isNotEmpty)
        .toList();
  }

  static bool _containsAny(String input, Set<String> keywords) =>
      _wordTokens(input).any(keywords.contains);

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final String className = node.nameToken.lexeme.toLowerCase();

      // Only check config-related classes
      if (!className.contains('config') &&
          !className.contains('environment') &&
          !className.contains('settings')) {
        return;
      }

      bool hasProdIndicator = false;
      bool hasDevIndicator = false;
      ClassMember? firstProdMember;

      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration) {
          for (final VariableDeclaration variable in member.fields.variables) {
            final Expression? init = variable.initializer;
            if (init == null) continue;

            final String source = init.toSource();
            final String varName = variable.name.lexeme;

            // Skip fields that use Flutter's mode constants - these are
            // properly conditional and should not trigger mixed environment
            // warnings even if they contain both prod and dev enum values
            // (e.g., `kDebugMode ? AppModeEnum.debug : AppModeEnum.release`)
            final bool isProperlyConditional = usesFlutterModeConstants(source);

            // Check for production indicators (skip if properly conditional)
            if (!isProperlyConditional &&
                (_containsAny(source, _prodTokens) ||
                    _containsAny(varName, _prodTokens))) {
              if (!hasProdIndicator) {
                hasProdIndicator = true;
                firstProdMember = member;
              }
            }

            // Check for development indicators (skip if properly conditional)
            if (!isProperlyConditional &&
                (_containsAny(source, _devTokens) ||
                    _containsAny(varName, _devTokens))) {
              hasDevIndicator = true;
            }
          }
        }
      }

      // If both prod and dev indicators found, report
      if (hasProdIndicator && hasDevIndicator && firstProdMember != null) {
        reporter.atNode(firstProdMember);
      }
    });
  }
}

/// Warns when feature flags are accessed with raw string literal keys.
///
/// Since: v4.14.0 | Rule version: v1
///
/// GitHub: https://github.com/saropa/saropa_lints/issues/21
///
/// `[HEURISTIC]` - Uses a two-tier matching approach:
/// 1. Flag-specific methods always trigger with string literal args.
/// 2. Generic accessors only trigger on flag-related targets.
///
/// **BAD:**
/// ```dart
/// final enabled = featureFlags.isEnabled('new_checkout_flow');
/// ```
///
/// **GOOD:**
/// ```dart
/// final enabled = featureFlags.isEnabled(FeatureFlag.newCheckoutFlow);
/// ```
class RequireFeatureFlagTypeSafetyRule extends SaropaLintRule {
  RequireFeatureFlagTypeSafetyRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'require_feature_flag_type_safety',
    '[require_feature_flag_type_safety] Feature flag accessed with a '
        'raw string literal key. String-based lookups are error-prone: '
        'typos compile successfully but fail silently at runtime, renames '
        'require a fragile codebase-wide search-and-replace, and there '
        'is no compile-time guarantee the flag name exists. {v1}',
    correctionMessage:
        'Define flag keys as typed constants (enum values or static '
        'const fields) and reference those instead of string literals.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Unambiguous flag methods - still require a flag-like receiver to
  /// avoid false positives on generic `isEnabled('push')` calls.
  static const Set<String> _flagSpecificMethods = <String>{
    'isFeatureEnabled',
    'getFeatureFlag',
    'getFlag',
    'checkFlag',
    'evaluateFlag',
  };

  /// Ambiguous methods that could appear on many classes - require both
  /// a flag-like receiver AND a string literal argument.
  static const Set<String> _genericAccessors = <String>{
    'isEnabled',
    'getBool',
    'getString',
    'getInt',
    'getDouble',
    'getValue',
  };

  /// Receiver patterns that indicate a feature flag context.
  static final RegExp _flagTargetPattern = RegExp(
    r'(featureFlag|featureToggle|featureSwitch|abTest|experiment|remoteConfig|FirebaseRemoteConfig|launchDarkly|featureClient|flagsmith|unleash|configCat)',
    caseSensitive: false,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      if (_flagSpecificMethods.contains(methodName)) {
        if (!_hasStringLiteralFirstArg(node)) return;
        // Unambiguous names like getFeatureFlag always trigger
        reporter.atNode(node.methodName, code);
        return;
      }

      if (_genericAccessors.contains(methodName)) {
        // Ambiguous names require a flag-related receiver
        final Expression? target = node.target;
        if (target == null) return;
        if (!_flagTargetPattern.hasMatch(target.toSource())) return;
        if (!_hasStringLiteralFirstArg(node)) return;
        reporter.atNode(node.methodName, code);
      }
    });
  }

  static bool _hasStringLiteralFirstArg(MethodInvocation node) {
    if (node.argumentList.arguments.isEmpty) return false;
    return node.argumentList.arguments.first is StringLiteral;
  }
}

// =============================================================================
// avoid_string_env_parsing
// =============================================================================

/// Warns when `fromEnvironment()` is called without a `defaultValue`.
///
/// Since: v5.1.0 | Rule version: v1
///
/// Alias: env_no_default, missing_env_default
///
/// `String.fromEnvironment`, `int.fromEnvironment`, and
/// `bool.fromEnvironment` silently return the type default (empty string,
/// 0, or false) when the variable is not set via `--dart-define`. Without
/// an explicit `defaultValue`, missing configuration is invisible at
/// runtime, causing hard-to-debug failures across build environments.
///
/// **BAD:**
/// ```dart
/// const apiUrl = String.fromEnvironment('API_URL');
/// const maxRetries = int.fromEnvironment('MAX_RETRIES');
/// const enableLogs = bool.fromEnvironment('ENABLE_LOGS');
/// ```
///
/// **GOOD:**
/// ```dart
/// const apiUrl = String.fromEnvironment(
///   'API_URL',
///   defaultValue: 'https://api.example.com',
/// );
/// const maxRetries = int.fromEnvironment(
///   'MAX_RETRIES',
///   defaultValue: 3,
/// );
/// const enableLogs = bool.fromEnvironment(
///   'ENABLE_LOGS',
///   defaultValue: false,
/// );
/// ```
class AvoidStringEnvParsingRule extends SaropaLintRule {
  AvoidStringEnvParsingRule() : super(code: _code);

  /// Missing defaults cause subtle production bugs.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_string_env_parsing',
    '[avoid_string_env_parsing] fromEnvironment() called without a '
        'defaultValue parameter. Environment variables set via --dart-define '
        'silently return the type default (empty string, 0, or false) when '
        'not provided. This makes missing configuration invisible at runtime '
        'and causes hard-to-debug failures across build environments. {v1}',
    correctionMessage:
        'Add a defaultValue parameter to provide a safe fallback '
        'when the variable is not defined.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _envTypes = <String>{'String', 'int', 'bool'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'fromEnvironment') return;

      // Check if target is String, int, or bool
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (!_envTypes.contains(target.name)) return;

      // Check for defaultValue named argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'defaultValue') {
          return;
        }
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// avoid_platform_specific_imports
// =============================================================================

/// Warns when `dart:io` is imported in code that should be platform-agnostic.
///
/// Since: v5.1.0 | Rule version: v1
///
/// Alias: no_dart_io, platform_agnostic_imports
///
/// `dart:io` is unavailable on web. Importing it in shared code causes
/// compile failures when targeting web. Use conditional imports or
/// `package:universal_io` for cross-platform code.
///
/// Suppressed for CLI tools and analyzer plugins (pubspec `executables:`,
/// or a `custom_lint_builder`/`analyzer_plugin` dependency — see
/// [ProjectContext.isCliOrToolPackage]), and for individual files under a
/// `bin/`/`tool/` directory (see [ProjectContext.isInShortLivedToolDirectory]):
/// both run on the VM only and never target web, so `dart:io` is a
/// legitimate, required dependency rather than a portability risk.
/// See bugs/avoid_platform_specific_imports_false_positive_analyzer_plugin.md.
///
/// Also suppressed for files reachable only through the `dart.library.io`
/// branch of a conditional import/export, including the whole transitive
/// subtree that branch imports (see [isInNativeOnlyImportClosure]).
///
/// **BAD:**
/// ```dart
/// import 'dart:io';
///
/// Future<String> readFile(String path) async {
///   return File(path).readAsStringSync();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// import 'package:universal_io/io.dart';
///
/// // Or use conditional imports:
/// import 'stub_io.dart'
///     if (dart.library.io) 'dart:io';
/// ```
class AvoidPlatformSpecificImportsRule extends SaropaLintRule {
  AvoidPlatformSpecificImportsRule() : super(code: _code);

  /// Platform incompatibilities block entire build targets.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'avoid_platform_specific_imports',
    '[avoid_platform_specific_imports] dart:io import detected in shared '
        'code. dart:io is unavailable on web and will cause compile failures '
        'when targeting browser platforms. Shared library code and packages '
        'that support multiple platforms should use conditional imports or '
        'package:universal_io to remain platform-agnostic. {v1}',
    correctionMessage:
        'Use conditional imports or package:universal_io instead of dart:io.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Path segments that indicate platform-specific directories.
  /// Slash-wrapped entries match directory names; slash-prefixed suffix
  /// entries match file/directory name endings (e.g. `widget_android/`).
  static const Set<String> _platformDirs = <String>{
    '/native/',
    '/platform/',
    '/android/',
    '/ios/',
    '/macos/',
    '/windows/',
    '/linux/',
    '/_android/',
    '/_ios/',
    '/_macos/',
    '/_windows/',
    '/_linux/',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Web-support and path skips must run inside callbacks: at
    // [registerNodeProcessors] time [SaropaContext.filePath] is often empty
    // (`currentUnit` not set yet), so a top-level `hasWebSupport` check would
    // always see "unknown → true" and never suppress mobile-only projects.
    // See plans/history/2026.04/2026.04.26/avoid_platform_specific_imports_false_positive_mobile_only_no_web_dir.md.
    context.addImportDirective((ImportDirective node) {
      // PERF: the literal URI check is the cheapest and most selective gate —
      // almost no import is `dart:io` — so it runs first. The web-support and
      // path gates below then execute only a handful of times per project
      // instead of once per import directive (5.6k on the baseline scan).
      final String? uri = node.uri.stringValue;
      if (uri != 'dart:io') return;

      // Conditional imports are the correct pattern — don't flag them
      if (node.configurations.isNotEmpty) return;

      // The rule's entire justification is "dart:io breaks web builds". In
      // a mobile-only Flutter project (no `web/` directory) that failure
      // mode is structurally impossible, so every diagnostic we'd raise is
      // noise. Bug: bugs/avoid_platform_specific_imports_false_positive_non_web_project.md.
      if (!ProjectContext.hasWebSupport(context.filePath)) return;

      // CLI tools and analyzer plugins run on the VM — dart:io is a
      // legitimate, required dependency. The "shared code" heuristic
      // is wrong for these package types. Two independent signals: a
      // whole-package one (pubspec `executables:` or a
      // custom_lint_builder/analyzer_plugin dependency) and a per-file one
      // (the file itself lives under `bin/`/`tool/`) — a build script can
      // sit in `tool/` inside an otherwise browser-facing app package that
      // carries none of the whole-package signals.
      // Bug: bugs/avoid_platform_specific_imports_false_positive_analyzer_plugin.md.
      if (ProjectContext.isCliOrToolPackage(context.filePath) ||
          ProjectContext.isInShortLivedToolDirectory(context.filePath)) {
        return;
      }

      final String path = context.filePath.replaceAll('\\', '/');
      for (final String dir in _platformDirs) {
        if (path.contains(dir)) return;
      }

      // A file reachable only through the `if (dart.library.io)` branch of a
      // conditional import/export (the io target itself, or any file only that
      // target imports) is never compiled for web, so dart:io cannot break a
      // web build there. Web-reachable files (importable from the stub path or
      // unconditionally) are NOT in this closure and are still reported.
      // Bug: bugs/avoid_platform_specific_imports_false_positive_io_only_subtree_of_conditional_export.md.
      if (isInNativeOnlyImportClosure(context.filePath)) return;

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// prefer_semver_version
// =============================================================================

/// Warns when pubspec.yaml version does not follow semantic versioning.
///
/// Version must be major.minor.patch (e.g. 1.0.0, 2.3.1+4, 1.0.0-beta.1).
///
/// **BAD:** `version: 1.0` or `version: 1` or `version: v1.0.0`
///
/// **GOOD:** `version: 1.0.0` or `version: 2.3.1+4`
class PreferSemverVersionRule extends SaropaLintRule {
  PreferSemverVersionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_semver_version',
    '[prefer_semver_version] pubspec.yaml version should follow semantic versioning (major.minor.patch).',
    correctionMessage: 'Use format 1.0.0 or 1.0.0+build (e.g. 2.3.1+4).',
    severity: DiagnosticSeverity.WARNING,
  );

  static final RegExp _semverPattern = RegExp(
    r'^\d+\.\d+\.\d+(\+\d+)?(-[\w.]+)?$',
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final root = ProjectContext.findProjectRoot(context.filePath);
    if (root == null) return;
    final pubspec = File('$root/pubspec.yaml');
    if (!pubspec.existsSync()) return;

    final content = pubspec.readAsStringSync();
    final versionRegex = RegExp(
      '^version:\\s*["\']?([^"\'\\s#]+)',
      multiLine: true,
    );
    final versionMatch = versionRegex.firstMatch(content);
    if (versionMatch == null) return;

    final group1 = versionMatch.group(1);
    if (group1 == null) return;
    final version = group1.trim().toLowerCase();
    final normalized = version.startsWith('v') ? version.substring(1) : version;
    if (version != 'null' && _semverPattern.hasMatch(normalized)) return;

    final path = context.filePath.replaceAll('\\', '/');
    if (!path.contains('/lib/')) return;
    context.addCompilationUnit((CompilationUnit unit) {
      final token = unit.beginToken;
      if (token.isEof) return;
      reporter.atOffset(offset: token.offset, length: token.length);
    });
  }
}

// =============================================================================
// prefer_compile_time_config
// =============================================================================

/// Prefer compile-time configuration (e.g. --dart-define) over runtime-only config.
class PreferCompileTimeConfigRule extends SaropaLintRule {
  PreferCompileTimeConfigRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_compile_time_config',
    '[prefer_compile_time_config] Prefer compile-time configuration '
        '(String.fromEnvironment, --dart-define) for environment-specific '
        'values so they can be tree-shaken and validated at build time.',
    correctionMessage:
        'Use String.fromEnvironment or --dart-define for config where possible.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// prefer_flavor_configuration
// =============================================================================

/// Prefer flavor-based configuration for multi-environment apps.
class PreferFlavorConfigurationRule extends SaropaLintRule {
  PreferFlavorConfigurationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'prefer_flavor_configuration',
    '[prefer_flavor_configuration] Prefer flavor-based configuration '
        '(dev/staging/prod) for environment-specific builds.',
    correctionMessage:
        'Use flavors or build flavors to switch config per build.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// require_config_validation
// =============================================================================

/// Warns when a `--dart-define` value with no `defaultValue` is never checked.
///
/// Rule version: v2
///
/// `String.fromEnvironment` and `int.fromEnvironment` silently yield `''` or
/// `0` when the variable is not defined. Without a `defaultValue`, the code
/// must check for that case, or a forgotten `--dart-define` ships unnoticed.
///
/// A variable counts as checked when the same file tests it (`isEmpty`,
/// `isNotEmpty`, `length`, a comparison, `contains`/`startsWith`, a `switch`),
/// asserts on it, passes it to a `validate*`/`require*`/`check*`/`verify*`/
/// `ensure*`/`assert*` function, or calls `bool.hasEnvironment` for the same
/// name. `bool.fromEnvironment` is not reported: `false` when undefined is the
/// normal opt-in flag idiom.
///
/// **BAD:**
/// ```dart
/// const apiUrl = String.fromEnvironment('API_URL');
/// final client = Client(apiUrl);
/// ```
///
/// **GOOD:**
/// ```dart
/// const apiUrl = String.fromEnvironment('API_URL');
/// void checkConfig() {
///   if (apiUrl.isEmpty) throw StateError('API_URL is not defined');
/// }
/// ```
class RequireConfigValidationRule extends SaropaLintRule {
  RequireConfigValidationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  /// Only files that read a compile-time variable can violate this rule.
  @override
  Set<String>? get requiredPatterns => const <String>{'fromEnvironment'};

  static const LintCode _code = LintCode(
    'require_config_validation',
    '[require_config_validation] fromEnvironment() value has no defaultValue '
        'and is never checked in this file. A missing --dart-define silently '
        'produces an empty string or 0, so the build ships misconfigured and '
        'fails later at runtime. {v2}',
    correctionMessage:
        'Check the value (isEmpty, a comparison, assert, or '
        'bool.hasEnvironment) or add a defaultValue.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Whole-unit pass: the check may appear before or after the declaration.
    context.addCompilationUnit((CompilationUnit unit) {
      final _ConfigUsageVisitor usage = _ConfigUsageVisitor();
      unit.accept(usage);
      // `hasEnvironment(someVariable)` could cover any name, so stay silent.
      if (usage.hasDynamicEnvironmentCheck) return;
      for (final _EnvironmentRead read in usage.reads) {
        if (usage.checkedNames.contains(read.variable)) continue;
        if (usage.checkedKeys.contains(read.key)) continue;
        reporter.atNode(read.node);
      }
    });
  }
}

/// A variable initialized straight from an undefaulted `fromEnvironment` call.
class _EnvironmentRead {
  const _EnvironmentRead(this.variable, this.key, this.node);

  /// Declared variable name.
  final String variable;

  /// Environment variable name; null when it is not a string literal.
  final String? key;

  /// The `fromEnvironment` call, where the diagnostic is reported.
  final Expression node;
}

/// Collects undefaulted environment reads and every name the file validates.
/// Matching is by name and syntactic, so it works on unresolved ASTs and errs
/// toward silence when two declarations share a name.
class _ConfigUsageVisitor extends RecursiveAstVisitor<void> {
  final List<_EnvironmentRead> reads = <_EnvironmentRead>[];
  final Set<String> checkedNames = <String>{};
  final Set<String?> checkedKeys = <String?>{};

  /// Set when `hasEnvironment` is called with a non-literal name.
  bool hasDynamicEnvironmentCheck = false;

  /// Only these types have an "undefined" value worth validating.
  static const Set<String> _validatedTypes = <String>{'String', 'int'};

  /// Members whose access on a value is itself a check of that value.
  static const Set<String> _checkingMembers = <String>{
    'isEmpty',
    'isNotEmpty',
    'length',
    'isNegative',
  };

  /// Methods called on a value that test its content or range.
  static const Set<String> _checkingMethods = <String>{
    'contains',
    'startsWith',
    'endsWith',
    'compareTo',
    'clamp',
  };

  static const Set<String> _comparisons = <String>{
    '==',
    '!=',
    '<',
    '<=',
    '>',
    '>=',
  };

  /// Function-name prefixes that announce validation of their arguments.
  static final RegExp _validatorName = RegExp(
    r'^_?(validate|require|check|verify|ensure|assert)',
  );

  /// The trailing name of `x`, `A.x`, `a.b.x`, or `x.trim()`; null otherwise.
  static String? _nameOf(Expression? expr) {
    if (expr is SimpleIdentifier) return expr.name;
    if (expr is PrefixedIdentifier) return expr.identifier.name;
    if (expr is PropertyAccess) return expr.propertyName.name;
    if (expr is ParenthesizedExpression) return _nameOf(expr.expression);
    if (expr is MethodInvocation) return _nameOf(expr.realTarget);
    return null;
  }

  void _markChecked(Expression? expr) {
    final String? name = _nameOf(expr);
    if (name != null) checkedNames.add(name);
  }

  /// Marks every identifier inside [node] as checked (assert conditions).
  void _markAllIn(AstNode node) {
    final _IdentifierNameCollector collector = _IdentifierNameCollector();
    node.accept(collector);
    checkedNames.addAll(collector.names);
  }

  /// Records [value] when it is `String`/`int.fromEnvironment` with no
  /// `defaultValue`. Handles both parse shapes: a `const` call parses as an
  /// instance creation whose type is `String.fromEnvironment` when unresolved.
  void _recordRead(String variable, Expression value) {
    String? type;
    ArgumentList? arguments;
    if (value is MethodInvocation &&
        value.methodName.name == 'fromEnvironment') {
      final Expression? target = value.target;
      if (target is SimpleIdentifier) type = target.name;
      arguments = value.argumentList;
    } else if (value is InstanceCreationExpression) {
      final NamedType named = value.constructorName.type;
      if (value.constructorName.name?.name == 'fromEnvironment') {
        type = named.name.lexeme;
      } else if (named.name.lexeme == 'fromEnvironment') {
        type = named.importPrefix?.name.lexeme;
      }
      arguments = value.argumentList;
    }
    if (arguments == null || !_validatedTypes.contains(type)) return;

    String? key;
    for (final Argument arg in arguments.arguments) {
      if (arg is NamedArgument) {
        // A default makes the undefined case explicit; nothing to validate.
        if (arg.name.lexeme == 'defaultValue') return;
      } else {
        final Expression positional = arg.argumentExpression;
        if (positional is StringLiteral) key = positional.stringValue;
      }
    }
    reads.add(_EnvironmentRead(variable, key, value));
  }

  /// Records `bool.hasEnvironment(name)` in either parse shape.
  void _recordPresenceCheck(ArgumentList arguments) {
    final Argument? first = arguments.arguments.firstOrNull;
    final Expression? name = first?.argumentExpression;
    if (name is StringLiteral && name.stringValue != null) {
      checkedKeys.add(name.stringValue);
    } else {
      hasDynamicEnvironmentCheck = true;
    }
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final Expression? value = node.initializer;
    if (value != null) _recordRead(node.name.lexeme, value);
    super.visitVariableDeclaration(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (_checkingMembers.contains(node.identifier.name)) {
      _markChecked(node.prefix);
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (_checkingMembers.contains(node.propertyName.name)) {
      _markChecked(node.realTarget);
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String method = node.methodName.name;
    if (method == 'hasEnvironment') {
      _recordPresenceCheck(node.argumentList);
    } else if (_checkingMethods.contains(method)) {
      // Covers both `url.startsWith('https')` and `allowed.contains(url)`.
      _markChecked(node.realTarget);
      for (final Argument arg in node.argumentList.arguments) {
        _markChecked(arg.argumentExpression);
      }
    } else if (_validatorName.hasMatch(method)) {
      for (final Argument arg in node.argumentList.arguments) {
        _markChecked(arg.argumentExpression);
      }
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final ConstructorName ctor = node.constructorName;
    if (ctor.name?.name == 'hasEnvironment' ||
        ctor.type.name.lexeme == 'hasEnvironment') {
      _recordPresenceCheck(node.argumentList);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    if (_comparisons.contains(node.operator.lexeme)) {
      _markChecked(node.leftOperand);
      _markChecked(node.rightOperand);
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitAssertStatement(AssertStatement node) {
    _markAllIn(node.condition);
    super.visitAssertStatement(node);
  }

  @override
  void visitAssertInitializer(AssertInitializer node) {
    _markAllIn(node.condition);
    super.visitAssertInitializer(node);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    _markChecked(node.expression);
    super.visitSwitchStatement(node);
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    _markChecked(node.expression);
    super.visitSwitchExpression(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    // `if (url case '')` matches the value against a pattern.
    if (node.caseClause != null) _markChecked(node.expression);
    super.visitIfStatement(node);
  }
}

/// Gathers the name of every identifier beneath a node.
class _IdentifierNameCollector extends RecursiveAstVisitor<void> {
  final Set<String> names = <String>{};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    names.add(node.name);
    super.visitSimpleIdentifier(node);
  }
}

// =============================================================================
// pubspec_package_name_convention
// =============================================================================

/// Warns when the pubspec package name does not follow conventions.
///
/// Since: v9.10.0 | Rule version: v1
///
/// Dart package names should be `lowercase_with_underscores` per pub.dev
/// convention. Names with uppercase letters, hyphens, or other characters
/// cause publishing issues and violate ecosystem norms.
///
/// **BAD:** `name: MyPackage` or `name: my-package`
///
/// **GOOD:** `name: my_package`
class PackageNamesRule extends SaropaLintRule {
  PackageNamesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config', 'pubspec'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'pubspec_package_name_convention',
    '[pubspec_package_name_convention] Package name in pubspec.yaml does not follow the lowercase_with_underscores convention. Non-conforming names cause issues with pub.dev publishing, make imports harder to read, and violate the Dart ecosystem naming standard that all published packages follow. {v1}',
    correctionMessage:
        'Rename the package to use only lowercase letters, digits, and underscores (e.g. my_package).',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Valid Dart package name: lowercase letters, digits, underscores.
  /// Must start with a lowercase letter.
  static final RegExp _validPackageName = RegExp(r'^[a-z][a-z0-9_]*$');

  /// Broader regex that captures ANY non-empty name value from pubspec,
  /// including non-conforming names like "MyPackage" or "my-package".
  /// ProjectContext.getPackageName() only captures conforming names, so
  /// we must parse the raw value ourselves to detect violations.
  static final RegExp _rawNameField = RegExp(
    r'^name:\s+(\S+)',
    multiLine: true,
  );

  /// Track which project roots have already been reported, so we report
  /// at most once per project (not once per file in lib/).
  static final Set<String> _reportedRoots = {};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final root = ProjectContext.findProjectRoot(context.filePath);
    if (root == null) return;

    // Deduplicate: only report once per project root
    if (_reportedRoots.contains(root)) return;

    // Read raw package name from pubspec — must use broad regex because
    // ProjectContext.getPackageName() only captures already-conforming names.
    final pubspec = File('$root/pubspec.yaml');
    if (!pubspec.existsSync()) return;
    final content = pubspec.readAsStringSync();
    final nameMatch = _rawNameField.firstMatch(content);
    var packageName = nameMatch?.group(1) ?? '';
    if (packageName.isEmpty) return;

    // Strip surrounding quotes (YAML allows `name: "My-Package"` or
    // `name: 'My-Package'`) to avoid false positives from the quote chars.
    if ((packageName.startsWith('"') && packageName.endsWith('"')) ||
        (packageName.startsWith("'") && packageName.endsWith("'"))) {
      packageName = packageName.substring(1, packageName.length - 1);
    }

    // Valid name — no issue
    if (_validPackageName.hasMatch(packageName)) return;

    // Mark as reported so other files in this project don't re-trigger
    _reportedRoots.add(root);

    context.addCompilationUnit((CompilationUnit unit) {
      final token = unit.beginToken;
      if (token.isEof) return;
      reporter.atOffset(offset: token.offset, length: token.length);
    });
  }
}

// =============================================================================
// sort_pub_dependencies_extended
// =============================================================================

/// Warns when pubspec dependencies are not sorted alphabetically.
///
/// Since: v9.10.0 | Rule version: v1
///
/// Keeping dependencies sorted in pubspec.yaml makes them easier to
/// scan, reduces merge conflicts, and matches the `dart pub add` behavior.
///
/// **BAD:**
/// ```yaml
/// dependencies:
///   http: ^1.0.0
///   args: ^2.0.0
/// ```
///
/// **GOOD:**
/// ```yaml
/// dependencies:
///   args: ^2.0.0
///   http: ^1.0.0
/// ```
class SortPubDependenciesRule extends SaropaLintRule {
  SortPubDependenciesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'config', 'pubspec'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'sort_pub_dependencies_extended',
    '[sort_pub_dependencies_extended] Dependencies in pubspec.yaml are not sorted alphabetically. Unsorted dependency lists are harder to scan visually, increase the chance of merge conflicts when multiple developers add packages, and deviate from the alphabetical order that `dart pub add` uses by default. {v1}',
    correctionMessage:
        'Sort dependencies alphabetically within each section (dependencies, dev_dependencies).',
    severity: DiagnosticSeverity.INFO,
  );

  /// Matches a YAML section header for dependency sections.
  /// Includes dependency_overrides — those should also be sorted.
  static final RegExp _sectionHeader = RegExp(
    r'^(dependencies|dev_dependencies|dependency_overrides):',
    multiLine: true,
  );

  /// Matches an indented dependency entry (2-space indent, name followed by :).
  /// Known limitation: relies on standard 2-space YAML indentation. Nested
  /// sub-keys (git:, hosted:, path:) use 4+ spaces and won't match. Unusual
  /// inline map structures at the 2-space level could produce false positives,
  /// but this is rare in practice since pubspec dependencies use flat key: value.
  static final RegExp _depEntry = RegExp(r'^  (\w[\w-]*):');

  /// Track which project roots have already been reported, so we report
  /// at most once per project (not once per file in lib/).
  static final Set<String> _reportedRoots = {};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final root = ProjectContext.findProjectRoot(context.filePath);
    if (root == null) return;

    // Deduplicate: only report once per project root
    if (_reportedRoots.contains(root)) return;

    final pubspec = File('$root/pubspec.yaml');
    if (!pubspec.existsSync()) return;

    final content = pubspec.readAsStringSync();
    if (!_hasSortingIssue(content)) return;

    // Mark as reported so other files in this project don't re-trigger
    _reportedRoots.add(root);

    context.addCompilationUnit((CompilationUnit unit) {
      final token = unit.beginToken;
      if (token.isEof) return;
      reporter.atOffset(offset: token.offset, length: token.length);
    });
  }

  /// Checks if any dependency section has unsorted entries.
  bool _hasSortingIssue(String content) {
    final lines = content.split('\n');
    bool inDepSection = false;
    final List<String> currentDeps = [];

    for (final line in lines) {
      // Check for section headers
      if (_sectionHeader.hasMatch(line)) {
        // Check previous section before starting new one
        if (_isUnsorted(currentDeps)) return true;
        currentDeps.clear();
        inDepSection = true;
        continue;
      }

      // Non-indented line ends the current section
      if (inDepSection && line.isNotEmpty && !line.startsWith(' ')) {
        if (_isUnsorted(currentDeps)) return true;
        currentDeps.clear();
        inDepSection = false;
        continue;
      }

      if (inDepSection) {
        final match = _depEntry.firstMatch(line);
        if (match != null) {
          currentDeps.add(match.group(1)!);
        }
      }
    }

    // Check the last section
    return _isUnsorted(currentDeps);
  }

  bool _isUnsorted(List<String> deps) {
    if (deps.length < 2) return false;
    for (int i = 1; i < deps.length; i++) {
      if (deps[i].compareTo(deps[i - 1]) < 0) return true;
    }
    return false;
  }
}

// =============================================================================
// secure_pubspec_urls_strict
// =============================================================================

/// Warns when pubspec.yaml contains insecure HTTP URLs.
///
/// Since: v9.10.0 | Rule version: v1
///
/// Dependency sources in pubspec.yaml should use HTTPS for integrity and
/// security. Plain HTTP URLs are vulnerable to man-in-the-middle attacks
/// that could inject malicious code into dependencies.
///
/// **BAD:**
/// ```yaml
/// dependencies:
///   my_pkg:
///     git:
///       url: http://github.com/org/repo.git
/// ```
///
/// **GOOD:**
/// ```yaml
/// dependencies:
///   my_pkg:
///     git:
///       url: https://github.com/org/repo.git
/// ```
class SecurePubspecUrlsRule extends SaropaLintRule {
  SecurePubspecUrlsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  /// Security-sensitive — insecure dependency URLs enable MITM attacks.
  /// Classified as hotspot: http:// in homepage/description is benign,
  /// but in dependency sources it's a genuine security risk.
  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  List<int> get cweIds => const <int>[494];

  @override
  Set<String> get tags => const {'security', 'config', 'pubspec'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => false;

  static const LintCode _code = LintCode(
    'secure_pubspec_urls_strict',
    '[secure_pubspec_urls_strict] Insecure URL (http:// or git://) found in pubspec.yaml dependency source. Plain HTTP and unencrypted git:// URLs are vulnerable to man-in-the-middle attacks that could inject malicious code into your dependencies. Always use https:// for dependency URLs to ensure integrity and authenticity. {v1}',
    correctionMessage:
        'Replace http:// with https:// in the dependency URL. For git dependencies, use https://github.com/... instead of git://github.com/...',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Matches insecure URLs: http:// or git:// (not https://)
  static final RegExp _insecureUrl = RegExp(
    r'(?:^|\s)(http://|git://)',
    multiLine: true,
  );

  /// Matches YAML comment lines to exclude them.
  static final RegExp _commentLine = RegExp(r'^\s*#');

  /// Section headers for dependency-related YAML blocks.
  static final RegExp _depSectionHeader = RegExp(
    r'^(dependencies|dev_dependencies|dependency_overrides):',
  );

  /// Track which project roots have already been reported, so we report
  /// at most once per project (not once per file in lib/).
  static final Set<String> _reportedRoots = {};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final root = ProjectContext.findProjectRoot(context.filePath);
    if (root == null) return;

    // Deduplicate: only report once per project root
    if (_reportedRoots.contains(root)) return;

    final pubspec = File('$root/pubspec.yaml');
    if (!pubspec.existsSync()) return;

    final content = pubspec.readAsStringSync();

    // Only check inside dependency sections (not homepage, description, etc.)
    // to avoid false positives on non-dependency URLs.
    if (!_hasInsecureDepUrl(content)) return;

    // Mark as reported so other files in this project don't re-trigger
    _reportedRoots.add(root);

    context.addCompilationUnit((CompilationUnit unit) {
      final token = unit.beginToken;
      if (token.isEof) return;
      reporter.atOffset(offset: token.offset, length: token.length);
    });
  }

  /// Checks if any dependency section contains insecure URLs.
  bool _hasInsecureDepUrl(String content) {
    final lines = content.split('\n');
    bool inDepSection = false;
    for (final line in lines) {
      // Track whether we're inside a dependency section
      if (_depSectionHeader.hasMatch(line)) {
        inDepSection = true;
        continue;
      }
      // Non-indented, non-empty line ends the current section
      if (line.isNotEmpty && !line.startsWith(' ') && !line.startsWith('#')) {
        inDepSection = false;
        continue;
      }
      if (!inDepSection) continue;
      if (_commentLine.hasMatch(line)) continue;
      // Strip inline comments before checking for URLs
      final beforeComment = line.contains('#') ? line.split('#').first : line;
      if (_insecureUrl.hasMatch(beforeComment)) return true;
    }
    return false;
  }
}

// =============================================================================
// depend_on_referenced_packages — REMOVED.
// =============================================================================
//
// The Dart SDK already ships `depend_on_referenced_packages` via
// `package:lints/core.yaml` (transitively via `package:flutter_lints`), and
// the SDK implementation is tested against the full ecosystem and knows
// about every pubspec shape that exists. Saropa's parallel implementation
// kept firing on legitimate imports — most recently on the project's own
// `package:<ownPkg>/...` imports in real projects — because the pubspec
// name / dependency parsing was a fragile homegrown regex that produced
// different failures on different pubspec layouts.
//
// Users who want this check still get it from `flutter_lints` / `lints`.
// No replacement class is needed; removing it is the entire fix.
//
// History: this rule shipped in v9.10.0, was renamed to
// `saropa_depend_on_referenced_packages` to stop double-reporting with
// the SDK lint, and is now removed entirely because the underlying
// pubspec parsing was too brittle to maintain in parallel to the SDK.
