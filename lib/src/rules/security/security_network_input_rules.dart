// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Security lint rules (split file).
library;

// cspell:ignore pincode plaintext sessionid expir isbefore accountnumber cardnumber
// cspell:ignore sharedpreferences returnurl launchurl creds phonenumber socialsecurity
// cspell:ignore deleteaccount taxid idtoken localauthentication faceid routingnumber
// cspell:ignore encryptedbox changepassword getexternalstoragedirectory

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../catch_body_logging_utils.dart';
// Unresolved-scan fallback for recognizing dart:developer's log().
import '../../developer_log_binding_utils.dart';
import '../../parameter_reference_utils.dart';
import '../../platform_path_utils.dart';
import '../../saropa_lint_rule.dart';

import '../../fixes/crypto/use_secure_random_fix.dart';
import '../../fixes/security/replace_with_https_fix.dart';

class AvoidLoggingSensitiveDataRule extends SaropaLintRule {
  AvoidLoggingSensitiveDataRule() : super(code: _code);

  /// Logging PII exposes sensitive data in crash reports and logs.
  /// Each occurrence is a potential data breach.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  List<int> get cweIds => const <int>[532];

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m6},
    web: <OwaspWeb>{OwaspWeb.a09},
  );

  static const LintCode _code = LintCode(
    'avoid_logging_sensitive_data',
    '[avoid_logging_sensitive_data] Logging sensitive data such as passwords, tokens, or personally identifiable information (PII) exposes users to privacy risks and can result in data leaks if logs are accessed by unauthorized parties. Sensitive information in logs may appear in crash reports, debug output, or be inadvertently shared with third parties, leading to compliance violations and loss of user trust. Always sanitize logs to prevent exposure of confidential data. {v6}',
    correctionMessage:
        'Remove all sensitive data (passwords, tokens, PII) from logs. Instead, log only non-sensitive metadata or a generic success/failure message. Use dedicated logging utilities to redact or filter sensitive fields before outputting logs.',
    severity: DiagnosticSeverity.ERROR,
  );

  /// Sensitive patterns that indicate PII or credentials.
  /// These should be specific enough to avoid false positives.
  /// For example, 'pin' is avoided since it matches "spinning", "pinned".
  static const Set<String> _sensitivePatterns = <String>{
    'password',
    'passwd',
    'secret',
    'token',
    'apikey',
    'api_key',
    'apiKey',
    'credential',
    'creditcard',
    'credit_card',
    'creditCard',
    'ssn',
    'social_security',
    'socialSecurity',
    'pincode', // More specific than 'pin'
    'pin_code',
    'cvv',
    'privatekey',
    'private_key',
    'privateKey',
  };

  /// Lowercased identifier words that embed a sensitive substring but are
  /// themselves non-sensitive protocol/flow names. The carve-out exists for
  /// the OAuth family: `oauthToken` contains the sensitive substring `token`
  /// yet names an OAuth flow identifier, not a raw secret value. Each entry is
  /// matched at the position the sensitive substring was found (see
  /// [_isSafeMatch]); a bare `source.contains(safeWord)` is wrong because the
  /// safe word can appear elsewhere in the same log string.
  ///
  /// Note: the OLD implementation tested `safeWord.contains(sensitivePattern)`
  /// against words like `authenticated`/`authorization`. No safe word contains
  /// any sensitive pattern (the `auth` stem is not in [_sensitivePatterns],
  /// which deliberately starts at `apikey`/`token`/...), so that machinery was
  /// dead and the OAuth carve-out never fired — `oauthToken` over-reported.
  static const List<String> _safeIdentifierWords = <String>[
    'oauthtoken', // OAuth flow identifier, not a raw secret token value
  ];

  static const Set<String> _loggingFunctions = <String>{
    'print',
    'debugPrint',
    'log',
    'logger',
    'Logger',
  };

  /// Returns true when EVERY occurrence of [sensitivePattern] in [source] sits
  /// inside a known safe identifier word (e.g. `token` inside `oauthtoken`).
  ///
  /// Operates at the match site rather than scanning the whole argument: it
  /// walks each occurrence of the sensitive substring and checks whether that
  /// span is covered by a safe word anchored at the same place. If any
  /// occurrence is NOT covered, the match is treated as a real exposure and the
  /// method returns false so the caller still reports. [source] is already
  /// lowercased by the caller; [_safeIdentifierWords] are lowercased too.
  static bool _isSafeMatch(String source, String sensitivePattern) {
    int from = 0;
    while (true) {
      final int hit = source.indexOf(sensitivePattern, from);
      if (hit < 0) {
        // No more occurrences: every one seen so far was inside a safe word.
        return true;
      }
      if (!_occurrenceInsideSafeWord(source, hit, sensitivePattern.length)) {
        return false;
      }
      from = hit + sensitivePattern.length;
    }
  }

  /// Whether the [length]-char span starting at [hit] in [source] is contained
  /// within an occurrence of one of [_safeIdentifierWords].
  static bool _occurrenceInsideSafeWord(String source, int hit, int length) {
    final int hitEnd = hit + length;
    for (final String safeWord in _safeIdentifierWords) {
      // The safe word must start at or before the sensitive match and fully
      // cover it; scan each candidate start position of the safe word.
      int wordStart = source.indexOf(safeWord);
      while (wordStart >= 0) {
        final int wordEnd = wordStart + safeWord.length;
        if (wordStart <= hit && hitEnd <= wordEnd) {
          return true;
        }
        wordStart = source.indexOf(safeWord, wordStart + 1);
      }
    }
    return false;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check direct logging calls
      if (!_loggingFunctions.contains(methodName)) {
        // Check for logger method calls like logger.info(), log.debug()
        final Expression? target = node.target;
        if (target is SimpleIdentifier) {
          final String targetName = target.name.toLowerCase();
          if (!targetName.contains('log')) return;
        } else {
          return;
        }
      }

      // Check arguments for sensitive data
      for (final Argument arg in node.argumentList.arguments) {
        final String argSource = arg.toSource().toLowerCase();
        for (final String pattern in _sensitivePatterns) {
          if (argSource.contains(pattern) &&
              !_isSafeMatch(argSource, pattern)) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });

    // Also check function expression invocations like print(...)
    context.addFunctionExpressionInvocation((
      FunctionExpressionInvocation node,
    ) {
      final Expression function = node.function;
      if (function is! SimpleIdentifier) return;

      if (!_loggingFunctions.contains(function.name)) return;

      for (final Argument arg in node.argumentList.arguments) {
        final String argSource = arg.toSource().toLowerCase();
        for (final String pattern in _sensitivePatterns) {
          if (argSource.contains(pattern) &&
              !_isSafeMatch(argSource, pattern)) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });
  }
}

/// Warns when SharedPreferences is used for sensitive data.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v7
///
/// Alias: use_secure_storage, no_plaintext_storage, encrypted_storage
///
/// SharedPreferences stores data in plain text and is not suitable
/// for sensitive information like tokens, passwords, or PII.
///
/// **BAD:**
/// ```dart
/// prefs.setString('auth_token', token);
/// prefs.setString('password', password);
/// ```
///
/// **GOOD:**
/// ```dart
/// // Use flutter_secure_storage instead
/// secureStorage.write(key: 'auth_token', value: token);
/// ```
class RequireInputSanitizationRule extends SaropaLintRule {
  RequireInputSanitizationRule() : super(code: _code);

  /// Unsanitized input enables injection attacks.
  /// Each occurrence is a potential security exploit.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[20];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4},
    web: <OwaspWeb>{OwaspWeb.a03},
  );

  static const LintCode _code = LintCode(
    'require_input_sanitization',
    '[require_input_sanitization] Unsanitized user input in SQL or commands '
        'enables injection attacks, allowing data theft or system compromise. {v6}',
    correctionMessage:
        'Validate and sanitize user input to prevent injection attacks.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Matches variable names that signal attacker-controlled URL input.
  ///
  /// Uses a leading boundary (start-of-string or a non-letter) so that
  /// `userInput`/`user_url` match but unrelated identifiers that merely
  /// embed the letters (`composerInput` for a rich-text body, `inputtedAt`)
  /// do not. The pattern is still a name heuristic and cannot certify that
  /// the value is untrusted — it only reduces the obvious false positives.
  static final RegExp _userInputNamePattern = RegExp(r'(^|[^a-z])(user|input)');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for SQL-like operations. `execute` is excluded here because
      // it is a generic method name (animation controllers, command objects,
      // process runners all expose `execute`); flagging any `.execute('$x')`
      // would fire on non-SQL code. The dedicated avoid_dynamic_sql rule
      // (already ERROR) covers `execute` with proper PRAGMA exemptions, so
      // there is no detection gap from dropping it here.
      if (methodName == 'rawQuery' ||
          methodName == 'rawInsert' ||
          methodName == 'rawUpdate' ||
          methodName == 'rawDelete') {
        // Check if first argument is string interpolation
        if (node.argumentList.arguments.isEmpty) return;

        final Argument firstArg = node.argumentList.arguments.first;
        if (firstArg is StringInterpolation) {
          reporter.atNode(node);
        }
      }

      // Check for URL loading.
      if (methodName == 'loadUrl' ||
          methodName == 'loadRequest' ||
          methodName == 'launchUrl') {
        if (node.argumentList.arguments.isEmpty) return;

        final Argument firstArg = node.argumentList.arguments.first;
        // If it's a direct variable without validation, flag it. The name
        // heuristic is the only signal available (the rule cannot prove the
        // variable is attacker-controlled), so this branch can never be
        // build-breaking ERROR-safe. `param` was dropped: webview_flutter's
        // real API is `loadRequest(LoadRequestParams(...))` and `params` /
        // `paramount` / `parameterized` variables are common and unrelated
        // to user input, so `name.contains('param')` was a pure false
        // positive generator. Require a word-boundary `user`/`input` match
        // rather than a bare substring so `userName`-style display fields and
        // `inputDecoration` do not trip the rule.
        if (firstArg is SimpleIdentifier) {
          final String name = firstArg.name.toLowerCase();
          if (_userInputNamePattern.hasMatch(name)) {
            reporter.atNode(node);
          }
        }
      }
    });
  }
}

/// Warns when WebView has JavaScript enabled without consideration.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Enabling JavaScript in WebView can expose the app to XSS attacks
/// if loading untrusted content.
///
/// **BAD:**
/// ```dart
/// WebView(
///   initialUrl: url,
///   javascriptMode: JavascriptMode.unrestricted,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// WebView(
///   initialUrl: trustedUrl,
///   javascriptMode: JavascriptMode.disabled, // or carefully controlled
///   navigationDelegate: (request) {
///     // Validate navigation
///   },
/// )
/// ```
class AvoidWebViewJavaScriptEnabledRule extends SaropaLintRule {
  AvoidWebViewJavaScriptEnabledRule() : super(code: _code);

  /// JavaScript in WebView can enable XSS attacks with untrusted content.
  /// Review each occurrence for security implications.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  List<int> get cweIds => const <int>[79];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m8},
    web: <OwaspWeb>{OwaspWeb.a05, OwaspWeb.a06},
  );

  static const LintCode _code = LintCode(
    'avoid_webview_javascript_enabled',
    '[avoid_webview_javascript_enabled] WebView with JavaScript enabled expands the attack surface to cross-site scripting (XSS) vulnerabilities. Malicious scripts injected through untrusted content can steal session tokens, access device APIs, redirect users to phishing pages, and exfiltrate sensitive data without the user\'s knowledge. {v5}',
    correctionMessage:
        'Disable JavaScript with javaScriptEnabled: false unless required, and ensure only trusted HTTPS content is loaded when JavaScript must remain enabled.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'WebView' &&
          constructorName != 'WebViewWidget' &&
          constructorName != 'InAppWebView') {
        return;
      }

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;
        final String name = arg.name.lexeme;

        // `javascriptMode: JavascriptMode.unrestricted` enables scripting.
        // Read the enum value's trailing identifier and compare it exactly
        // rather than scanning the arg source. `.toSource().contains(...)` is
        // this package's #1 false-positive source (and is blocked by the
        // anti-pattern integrity test), and a substring scan would also match
        // an unrelated identifier that merely embeds "unrestricted".
        if (name == 'javascriptMode') {
          final Expression value = arg.argumentExpression;
          String? valueName;
          if (value is PrefixedIdentifier) {
            valueName = value.identifier.name;
          } else if (value is PropertyAccess) {
            valueName = value.propertyName.name;
          } else if (value is SimpleIdentifier) {
            valueName = value.name;
          }
          if (valueName == 'unrestricted') {
            reporter.atNode(arg);
            return;
          }
          continue;
        }

        // Direct boolean toggle: read the literal VALUE, not a substring scan.
        // A scan of the arg source would also match a `true` that belongs to an
        // unrelated key when the value is itself an expression.
        if (name == 'javaScriptEnabled') {
          if (_isTrueLiteral(arg.argumentExpression)) {
            reporter.atNode(arg);
            return;
          }
          continue;
        }

        // `initialSettings: InAppWebViewSettings(javaScriptEnabled: true, ...)`
        // nests the toggle. Read the nested `javaScriptEnabled` arg's boolean
        // value specifically, so a `true` on a sibling key (e.g.
        // `isInspectable: true`) does not falsely trigger.
        if (name == 'initialSettings') {
          if (_settingsEnableJavaScript(arg.argumentExpression)) {
            reporter.atNode(arg);
            return;
          }
        }
      }
    });
  }

  /// Whether [expression] is the boolean literal `true`.
  static bool _isTrueLiteral(Expression expression) =>
      expression is BooleanLiteral && expression.value;

  /// Whether a WebView settings object passed to `initialSettings` sets
  /// `javaScriptEnabled: true`. Reads only that named argument's boolean value
  /// from the settings constructor; other `true` flags on the object are
  /// ignored. Returns false for non-constructor expressions (e.g. a variable
  /// reference) because the value cannot be statically determined here.
  static bool _settingsEnableJavaScript(Expression expression) {
    if (expression is! InstanceCreationExpression) return false;
    for (final Argument arg in expression.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'javaScriptEnabled') {
        return _isTrueLiteral(arg.argumentExpression);
      }
    }
    return false;
  }
}

/// Warns when biometric authentication lacks a fallback mechanism.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Not all devices support biometrics, and users should have an
/// alternative authentication method.
///
/// **BAD:**
/// ```dart
/// final authenticated = await localAuth.authenticate(
///   localizedReason: 'Authenticate',
///   biometricOnly: true,
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// final authenticated = await localAuth.authenticate(
///   localizedReason: 'Authenticate',
///   biometricOnly: false, // Allow PIN/password fallback
/// );
/// // Or provide manual fallback
/// if (!canUseBiometrics) {
///   showPinDialog();
/// }
/// ```
class AvoidEvalLikePatternsRule extends SaropaLintRule {
  AvoidEvalLikePatternsRule() : super(code: _code);

  /// Dynamic code execution enables code injection attacks.
  /// Each occurrence is a serious security vulnerability.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[94];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4, OwaspMobile.m7},
    web: <OwaspWeb>{OwaspWeb.a03},
  );

  static const LintCode _code = LintCode(
    'avoid_eval_like_patterns',
    '[avoid_eval_like_patterns] Dynamic code execution allows arbitrary '
        'code injection, enabling attackers to execute malicious code. {v7}',
    correctionMessage:
        'Use static dispatch or explicit mappings instead of dynamic invocation.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check for Function.apply - dynamic function invocation
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      if (methodName == 'apply') {
        final Expression? target = node.target;
        if (target is SimpleIdentifier && target.name == 'Function') {
          reporter.atNode(node);
        }
      }

      // Note: noSuchMethod invocations are NOT flagged because they're
      // commonly used for mocking/proxying and are not security risks
      // when the target is controlled by the application.
    });

    // Check for dart:mirrors import - reflection is a security risk
    context.addImportDirective((ImportDirective node) {
      final String? uri = node.uri.stringValue;
      if (uri != null && uri.contains('dart:mirrors')) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when code is loaded dynamically at runtime, bypassing compile-time
///
/// Since: v4.8.3 | Updated: v4.13.0 | Rule version: v3
///
/// dependency verification.
///
/// Dynamic code loading via `Isolate.spawnUri()` or runtime package management
/// commands allows execution of unverified code, creating supply chain attack
/// vectors. Attackers can inject malicious code through compromised URIs or
/// package sources.
///
/// **BAD:**
/// ```dart
/// // Loading code from a dynamic URI
/// await Isolate.spawnUri(Uri.parse(userUrl), [], null);
///
/// // Running package management at runtime
/// await Process.run('pub', ['get']);
/// await Process.run('flutter', ['pub', 'add', 'malicious_pkg']);
/// ```
///
/// **GOOD:**
/// ```dart
/// // Use static imports for all code dependencies
/// import 'package:myapp/worker.dart';
///
/// // Use Isolate.run for compute-heavy tasks
/// final result = await Isolate.run(() => heavyComputation());
///
/// // Use Isolate.spawn with static entry points
/// await Isolate.spawn(staticEntryPoint, message);
/// ```
///
/// **OWASP:** `M2:Inadequate-Supply-Chain-Security`
class AvoidDynamicCodeLoadingRule extends SaropaLintRule {
  AvoidDynamicCodeLoadingRule() : super(code: _code);

  /// Runtime code loading enables supply chain attacks.
  /// Each occurrence is a security vulnerability.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[94];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp =>
      const OwaspMapping(mobile: <OwaspMobile>{OwaspMobile.m2});

  @override
  Set<String>? get requiredPatterns => const <String>{'Isolate', 'Process'};

  static const LintCode _code = LintCode(
    'avoid_dynamic_code_loading',
    '[avoid_dynamic_code_loading] Dynamic code loading at runtime '
        'bypasses compile-time dependency verification, allowing execution '
        'of unverified code and creating supply chain attack vectors. {v3}',
    correctionMessage:
        'Use static imports for all code dependencies. For background '
        'computation, use Isolate.run() or Isolate.spawn() with static '
        'entry points instead of Isolate.spawnUri().',
    severity: DiagnosticSeverity.ERROR,
  );

  /// Package manager executables to detect.
  static const Set<String> _packageManagers = <String>{
    'pub',
    'dart',
    'flutter',
    'npm',
    'npx',
    'yarn',
    'pnpm',
    'pip',
    'gem',
    'bundle',
    'cargo',
  };

  /// Package management subcommands that modify dependencies.
  static const Set<String> _installCommands = <String>{
    'get',
    'add',
    'install',
    'update',
    'upgrade',
    'pub',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource();

      // Detect Isolate.spawnUri() - all calls are flagged
      if (methodName == 'spawnUri' && targetSource == 'Isolate') {
        reporter.atNode(node);
        return;
      }

      // Detect Process.run() / Process.start() with package management
      if ((methodName == 'run' || methodName == 'start') &&
          targetSource == 'Process') {
        _checkForPackageManagement(node, reporter);
      }
    });
  }

  void _checkForPackageManagement(
    MethodInvocation node,
    SaropaDiagnosticReporter reporter,
  ) {
    final NodeList<Argument> args = node.argumentList.arguments;
    if (args.isEmpty) return;

    final Argument firstArg = args.first;
    if (firstArg is! StringLiteral) return;

    final String? executable = firstArg.stringValue;
    if (executable == null) return;

    if (!_packageManagers.contains(executable)) return;

    // Check if second argument contains install-like commands
    if (args.length < 2) return;
    final Argument secondArg = args[1];
    if (secondArg is! ListLiteral) return;

    for (final CollectionElement element in secondArg.elements) {
      if (element is! Expression) continue;
      if (element is StringLiteral) {
        final String? value = element.stringValue;
        if (value != null && _installCommands.contains(value)) {
          reporter.atNode(node);
          return;
        }
      }
    }
  }
}

/// Warns when native libraries are loaded from dynamic or absolute paths.
///
/// Since: v4.8.3 | Updated: v4.13.0 | Rule version: v3
///
/// Loading native libraries via `DynamicLibrary.open()` with non-constant or
/// path-containing arguments bypasses Dart's package management, allowing
/// attackers to substitute malicious native libraries.
///
/// **BAD:**
/// ```dart
/// // Dynamic path - attacker can control library location
/// DynamicLibrary.open(userProvidedPath);
///
/// // Absolute path - can be replaced on compromised device
/// DynamicLibrary.open('/usr/lib/libcrypto.so');
///
/// // Relative path with directory traversal
/// DynamicLibrary.open('../libs/libfoo.dylib');
/// ```
///
/// **GOOD:**
/// ```dart
/// // Bundled library name - loaded from app package
/// DynamicLibrary.open('libfoo.dylib');
///
/// // Process library (current process)
/// DynamicLibrary.process();
///
/// // Executable library
/// DynamicLibrary.executable();
/// ```
///
/// **OWASP:** `M2:Inadequate-Supply-Chain-Security`
class AvoidUnverifiedNativeLibraryRule extends SaropaLintRule {
  AvoidUnverifiedNativeLibraryRule() : super(code: _code);

  /// Loading unverified native code enables supply chain attacks.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[829];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp =>
      const OwaspMapping(mobile: <OwaspMobile>{OwaspMobile.m2});

  @override
  Set<String>? get requiredPatterns => const <String>{'DynamicLibrary'};

  static const LintCode _code = LintCode(
    'avoid_unverified_native_library',
    '[avoid_unverified_native_library] Loading native libraries from '
        'dynamic or absolute paths bypasses package verification, allowing '
        'attackers to substitute malicious native code. {v3}',
    correctionMessage:
        'Use library names without paths (e.g., \'libfoo.so\') to load '
        'from verified app bundle resources. Avoid loading from dynamic '
        'paths or user-provided locations.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'open') return;

      final Expression? target = node.target;
      if (target == null) return;
      if (target.toSource() != 'DynamicLibrary') return;

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Argument firstArg = args.first;

      // Non-constant argument (variable, interpolation, etc.)
      if (firstArg is! SimpleStringLiteral) {
        reporter.atNode(node);
        return;
      }

      // String literal with path separators or traversal
      final String value = firstArg.value;
      if (value.contains('/') || value.contains(r'\') || value.contains('..')) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when signing configuration (keystore paths, passwords, aliases)
///
/// Since: v4.8.3 | Updated: v4.13.0 | Rule version: v3
///
/// is hardcoded in source code.
///
/// Hardcoded signing configuration is extractable from compiled binaries
/// via reverse engineering, enabling attackers to sign malicious builds
/// or access signing infrastructure.
///
/// **BAD:**
/// ```dart
/// const keystorePath = '/path/to/release.keystore';
/// const storePassword = 'mySecretPassword';
/// const keyAlias = 'upload';
/// final config = 'key.properties';
/// ```
///
/// **GOOD:**
/// ```dart
/// final keystorePath = Platform.environment['KEYSTORE_PATH'];
/// final storePassword = Platform.environment['STORE_PASSWORD'];
/// final keyAlias = Platform.environment['KEY_ALIAS'];
/// ```
///
/// **OWASP:** `M7:Insufficient-Binary-Protections`
class AvoidHardcodedSigningConfigRule extends SaropaLintRule {
  AvoidHardcodedSigningConfigRule() : super(code: _code);

  /// Signing config in source code aids reverse engineering.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[798];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp =>
      const OwaspMapping(mobile: <OwaspMobile>{OwaspMobile.m7});

  @override
  Set<String>? get requiredPatterns => const <String>{
    'keystore',
    'jks',
    'signing',
    'storePassword',
    'keyPassword',
    'keyAlias',
    'key.properties',
  };

  static const LintCode _code = LintCode(
    'avoid_hardcoded_signing_config',
    '[avoid_hardcoded_signing_config] Hardcoding keystore paths, '
        'passwords, or signing configuration in source code exposes them '
        'to reverse engineering. These values are extractable from compiled '
        'binaries and enable attackers to sign malicious builds. {v3}',
    correctionMessage:
        'Store signing configuration in environment variables or secure '
        'CI/CD secrets. Use Platform.environment or load from external '
        'configuration files excluded from version control.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Patterns in string literals that indicate signing configuration.
  static const Set<String> _signingStringPatterns = <String>{
    '.keystore',
    '.jks',
    'key.properties',
    'signingconfig',
    'storepassword',
    'keypassword',
    'keyalias',
  };

  /// Variable name patterns that indicate signing configuration.
  ///
  /// Note: `storepassword` and `keypassword` are intentionally excluded
  /// because [AvoidHardcodedCredentialsRule] already detects any variable
  /// containing `password` at ERROR severity.
  static const Set<String> _signingVarPatterns = <String>{
    'keystore',
    'keystorepath',
    'keyalias',
    'signingconfig',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check string literals for signing-related content
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      // Skip import URIs
      if (node.parent is ImportDirective || node.parent is ExportDirective) {
        return;
      }

      final String lower = node.value.toLowerCase();
      for (final String pattern in _signingStringPatterns) {
        if (lower.contains(pattern)) {
          reporter.atNode(node);
          return;
        }
      }
    });

    // Check variable names with signing-related names assigned strings
    context.addVariableDeclaration((VariableDeclaration node) {
      final String varName = node.name.lexeme.toLowerCase();

      final bool isSigningVar = _signingVarPatterns.any(varName.contains);
      if (!isSigningVar) return;

      final Expression? initializer = node.initializer;
      if (initializer is StringLiteral) {
        final String? value = initializer.stringValue;
        if (value != null && value.isNotEmpty) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when certificate pinning is not implemented for HTTPS.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Without certificate pinning, the app is vulnerable to
/// man-in-the-middle attacks with forged certificates.
///
/// **BAD:**
/// ```dart
/// final client = HttpClient();
/// // No certificate validation
/// ```
///
/// **GOOD:**
/// ```dart
/// final client = HttpClient()
///   ..badCertificateCallback = (cert, host, port) {
///     // Validate against pinned certificate
///     return cert.sha256 == expectedSha256;
///   };
/// ```
class RequireCertificatePinningRule extends SaropaLintRule {
  RequireCertificatePinningRule() : super(code: _code);

  /// Missing certificate pinning enables man-in-the-middle attacks.
  /// Important for apps handling sensitive data.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[295];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m5},
    web: <OwaspWeb>{OwaspWeb.a02, OwaspWeb.a05},
  );

  static const LintCode _code = LintCode(
    'require_certificate_pinning',
    '[require_certificate_pinning] HttpClient without certificate pinning accepts any valid certificate, making it vulnerable to man-in-the-middle attacks. Attackers on the same network can intercept, read, and modify all HTTPS traffic including authentication tokens, personal data, and financial information without detection. {v6}',
    correctionMessage:
        'Set badCertificateCallback to validate the server certificate fingerprint against a known pin, rejecting connections that do not match your expected certificate.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'HttpClient') return;

      // Check if part of a cascade expression that configures certificate callback
      AstNode? current = node.parent;
      while (current != null) {
        if (current is CascadeExpression) {
          // Check if any cascade section sets badCertificateCallback
          final String cascadeSource = current.toSource();
          if (cascadeSource.contains('badCertificateCallback')) {
            return; // Properly configured
          }
        }
        current = current.parent;
      }

      // Not configured with certificate pinning
      reporter.atNode(node.constructorName, code);
    });
  }
}

/// Warns when tokens or API keys appear in URLs.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v5
///
/// Tokens in URLs are logged, cached, and visible in browser history.
/// Use headers or request body instead.
///
/// Example of **bad** code:
/// ```dart
/// final url = 'https://api.example.com?token=$apiToken';
/// final url = 'https://api.example.com?api_key=abc123';
/// ```
///
/// Example of **good** code:
/// ```dart
/// final response = await http.get(
///   Uri.parse('https://api.example.com'),
///   headers: {'Authorization': 'Bearer $apiToken'},
/// );
/// ```
class AvoidTokenInUrlRule extends SaropaLintRule {
  AvoidTokenInUrlRule() : super(code: _code);

  /// Tokens in URLs are logged and visible in browser history.
  /// Each occurrence exposes credentials.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  List<int> get cweIds => const <int>[598];

  @override
  Set<String> get tags => const {'security'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m1},
    web: <OwaspWeb>{OwaspWeb.a07},
  );

  static const LintCode _code = LintCode(
    'avoid_token_in_url',
    '[avoid_token_in_url] Tokens in URLs are logged in browser history, '
        'server logs, and referrer headers, exposing credentials. {v5}',
    correctionMessage:
        'Use Authorization header or request body for sensitive data.',
    severity: DiagnosticSeverity.ERROR,
  );

  /// Pattern to detect sensitive tokens in URLs.
  ///
  /// Matches specific token parameter names that are clearly sensitive.
  /// Generic patterns like 'key' and 'auth' are in [AvoidGenericKeyInUrlRule].
  static final RegExp _tokenPattern = RegExp(
    r'[?&](token|api_key|apikey|api-key|access_token|secret|password|bearer)=',
    caseSensitive: false,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;
      if (_tokenPattern.hasMatch(value)) {
        reporter.atNode(node);
      }
    });

    context.addStringInterpolation((StringInterpolation node) {
      final String source = node.toSource().toLowerCase();
      if (_tokenPattern.hasMatch(source)) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when sensitive data is copied to clipboard.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v4
///
/// Clipboard contents can be accessed by other apps and may persist
/// across app sessions. Never copy passwords or tokens to clipboard.
///
/// Example of **bad** code:
/// ```dart
/// Clipboard.setData(ClipboardData(text: password));
/// Clipboard.setData(ClipboardData(text: user.secretToken));
/// ```
///
/// Example of **good** code:
/// ```dart
/// // Don't copy sensitive data to clipboard
/// // Use secure input fields with obscureText instead
/// ```
class AvoidClipboardSensitiveRule extends SaropaLintRule {
  AvoidClipboardSensitiveRule() : super(code: _code);

  /// Clipboard data is accessible by other apps and persists.
  /// Each occurrence risks credential exposure.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  List<int> get cweIds => const <int>[200];

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m6},
    web: <OwaspWeb>{OwaspWeb.a04},
  );

  static const LintCode _code = LintCode(
    'avoid_clipboard_sensitive',
    '[avoid_clipboard_sensitive] Clipboard contents persist and are '
        'readable by other apps, exposing passwords and tokens. {v4}',
    correctionMessage:
        'Clipboard can be read by other apps. Never copy passwords or tokens.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _sensitivePatterns = <String>{
    'password',
    'passwd',
    'secret',
    'token',
    'apikey',
    'api_key',
    'credential',
    'private',
    'auth',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (methodName != 'setData') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Clipboard') return;

      // Check arguments for sensitive variable names
      for (final Argument arg in node.argumentList.arguments) {
        final String argSource = arg.toSource().toLowerCase();
        for (final String pattern in _sensitivePatterns) {
          if (argSource.contains(pattern)) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });
  }
}

/// Warns when passwords are stored in SharedPreferences.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v4
///
/// SharedPreferences is plain text storage. Use flutter_secure_storage
/// or other encrypted storage for passwords.
///
/// Example of **bad** code:
/// ```dart
/// prefs.setString('password', userPassword);
/// prefs.setString('user_password', value);
/// ```
///
/// Example of **good** code:
/// ```dart
/// // Use flutter_secure_storage
/// await secureStorage.write(key: 'password', value: userPassword);
/// ```
///
/// **Exempt:** PRAGMA statements (e.g. `PRAGMA key`, `PRAGMA rekey`) do not
/// support parameter binding in SQLite; interpolation in them is not flagged.
class AvoidDynamicSqlRule extends SaropaLintRule {
  AvoidDynamicSqlRule() : super(code: _code);

  /// String interpolation in SQL enables SQL injection attacks.
  /// Each occurrence is a security vulnerability.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[89];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4},
    web: <OwaspWeb>{OwaspWeb.a03},
  );

  static const LintCode _code = LintCode(
    'avoid_dynamic_sql',
    '[avoid_dynamic_sql] Constructing SQL queries by concatenating or interpolating user input directly into the query string exposes your application to SQL injection attacks. Attackers can craft input that alters the structure of your query, allowing them to read, modify, or delete arbitrary data, escalate privileges, or compromise the entire database. SQL injection is one of the most critical and well-documented security vulnerabilities in software development, and has led to major data breaches across industries. {v4}',
    correctionMessage:
        'Always use parameterized queries, prepared statements, or trusted query builders to safely insert user input into SQL queries. Never concatenate or interpolate user data directly into SQL strings. Audit your codebase for dynamic SQL construction and refactor to use safe patterns. Test your application for SQL injection vulnerabilities using automated tools or manual review. Document secure query practices in your team guidelines.',
    severity: DiagnosticSeverity.ERROR,
  );

  /// SQL method names that take a raw query string.
  static const Set<String> _sqlMethods = <String>{
    'rawQuery',
    'rawInsert',
    'rawUpdate',
    'rawDelete',
    'execute',
    'executeSql',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      if (!_sqlMethods.contains(methodName)) return;

      if (node.argumentList.arguments.isEmpty) return;

      final Argument firstArg = node.argumentList.arguments.first;

      // PRAGMA statements do not support parameter binding — SQLite
      // rejects placeholders in PRAGMA syntax, so interpolation is
      // the only option and flagging it is always a false positive.
      if (_isPragmaStatement(firstArg.argumentExpression)) return;

      // Check for string interpolation
      if (firstArg is StringInterpolation) {
        reporter.atNode(firstArg);
        return;
      }

      // Check for string concatenation (binary + with strings)
      if (firstArg is BinaryExpression && firstArg.operator.lexeme == '+') {
        if (_leftOperandContainsSqlKeyword(firstArg.leftOperand)) {
          reporter.atNode(firstArg);
          return;
        }
      }

      // Check for adjacent strings with interpolation
      if (firstArg is AdjacentStrings) {
        for (final StringLiteral string in firstArg.strings) {
          if (string is StringInterpolation) {
            reporter.atNode(firstArg);
            return;
          }
        }
      }
    });
  }

  /// Returns true if [expr] is a SQL string starting with PRAGMA.
  ///
  /// PRAGMA statements are SQLite meta-commands that never support
  /// parameter binding (placeholders like `?`). String interpolation
  /// is the only way to pass values to PRAGMA commands such as
  /// `PRAGMA key`, `PRAGMA rekey`, or `PRAGMA journal_mode`.
  static bool _isPragmaStatement(Expression expr) {
    if (expr is StringInterpolation) {
      final first = expr.elements.firstOrNull;
      if (first is InterpolationString) {
        return first.value.trimLeft().toUpperCase().startsWith('PRAGMA');
      }
    }
    if (expr is AdjacentStrings) {
      final first = expr.strings.firstOrNull;
      if (first is SimpleStringLiteral) {
        return first.value.trimLeft().toUpperCase().startsWith('PRAGMA');
      }
      if (first is StringInterpolation) {
        return _isPragmaStatement(first);
      }
    }
    return false;
  }

  /// Word-boundary regex for SQL keywords in string concatenation.
  ///
  /// Uses `\b` boundaries to avoid false positives from identifiers like
  /// `selection`, `updateTime`, `whereToGo`, or `deleting`.
  static final RegExp _sqlKeywordPattern = RegExp(
    r'\b(?:select|insert|update|delete|from|where)\b',
    caseSensitive: false,
  );

  /// Checks whether the left operand of a `+` expression contains a
  /// SQL keyword, indicating string concatenation into a SQL query.
  ///
  /// Extracts the string value directly from [SimpleStringLiteral] nodes
  /// to avoid the overhead of [Expression.toSource] when possible.
  static bool _leftOperandContainsSqlKeyword(Expression left) {
    if (left is SimpleStringLiteral) {
      return _sqlKeywordPattern.hasMatch(left.value);
    }
    // Fall back to source text for complex expressions (e.g. adjacent
    // strings or nested concatenation).
    return _sqlKeywordPattern.hasMatch(left.toSource());
  }
}

/// Warns when generic key/auth parameters appear in URLs (pedantic tier).
///
/// Since: v1.4.0 | Updated: v4.13.0 | Rule version: v4
///
/// This is a stricter variant of [AvoidTokenInUrlRule] that catches
/// generic parameter names that might contain sensitive data. More prone
/// to false positives in test code.
///
/// Example of flagged code:
/// ```dart
/// final url = 'https://api.example.com?key=$apiKey';
/// final url = 'https://api.example.com?auth=$authValue';
/// final url = 'https://api.example.com?authtoken=$token';
/// ```
class AvoidGenericKeyInUrlRule extends SaropaLintRule {
  AvoidGenericKeyInUrlRule() : super(code: _code);

  /// Generic key parameters in URLs may contain sensitive data.
  /// Review for potential credential exposure.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[598];
  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m1},
    web: <OwaspWeb>{OwaspWeb.a07},
  );

  static const LintCode _code = LintCode(
    'avoid_generic_key_in_url',
    '[avoid_generic_key_in_url] Sensitive data embedded in URL query parameters is logged by web servers, proxy caches, browser history, and analytics tools. This exposes API keys, tokens, and credentials in access logs and referrer headers, where they persist indefinitely and can be harvested by attackers with log access. {v4}',
    correctionMessage:
        'Move sensitive parameters to the Authorization header or request body where they are not logged by intermediate network infrastructure.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Generic patterns that might indicate sensitive data but have higher
  /// false positive rates than the specific patterns in [AvoidTokenInUrlRule].
  static final RegExp _genericKeyPattern = RegExp(
    r'[?&](key|auth|authtoken|auth_token|auth-token)=',
    caseSensitive: false,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;
      if (_genericKeyPattern.hasMatch(value)) {
        reporter.atNode(node);
      }
    });

    context.addStringInterpolation((StringInterpolation node) {
      final String source = node.toSource().toLowerCase();
      if (_genericKeyPattern.hasMatch(source)) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Random() is used instead of Random.secure().
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v3
///
/// Random() uses a predictable pseudo-random number generator that is
/// not suitable for security-sensitive operations like generating tokens,
/// passwords, or cryptographic keys.
///
/// **BAD:**
/// ```dart
/// final random = Random();
/// final token = List.generate(32, (_) => random.nextInt(256));
/// ```
///
/// **GOOD:**
/// ```dart
/// final random = Random.secure();
/// final token = List.generate(32, (_) => random.nextInt(256));
/// ```
class PreferSecureRandomRule extends SaropaLintRule {
  PreferSecureRandomRule() : super(code: _code);

  /// Random() is predictable and unsuitable for security.
  /// Use Random.secure() for tokens and crypto operations.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[330];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseSecureRandomFix(context: context),
  ];

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m10},
    web: <OwaspWeb>{OwaspWeb.a02},
  );

  static const LintCode _code = LintCode(
    'prefer_secure_random',
    '[prefer_secure_random] Random() uses a predictable pseudo-random number generator that produces reproducible sequences from a known seed. Tokens, passwords, encryption keys, or nonces generated with Random() can be predicted by attackers, enabling session hijacking, credential guessing, and cryptographic attacks. {v3}',
    correctionMessage:
        'Replace Random() with Random.secure() for security-sensitive operations such as token generation, password creation, nonce generation, and cryptographic key derivation.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _securityIndicators = <String>{
    'token',
    'password',
    'secret',
    'key',
    'nonce',
    'salt',
    'hash',
    'otp',
    'auth',
    'session',
    'credential',
    'cipher',
    'encrypt',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'Random') return;

      // Skip Random.secure()
      final String? namedConstructor = node.constructorName.name?.name;
      if (namedConstructor == 'secure') return;

      // Skip literal-seeded constructors — intentionally predictable
      // (e.g. test fixtures). Dynamic seeds like DateTime.now() still
      // fall through to the security context check.
      if (node.argumentList.arguments.isNotEmpty &&
          node.argumentList.arguments.first is IntegerLiteral) {
        return;
      }

      // Skip when passed as argument to .shuffle()
      final AstNode? parent = node.parent;
      if (parent is ArgumentList) {
        final AstNode? grandparent = parent.parent;
        if (grandparent is MethodInvocation &&
            grandparent.methodName.name == 'shuffle') {
          return;
        }
      }

      // Only flag in security-related contexts
      AstNode? current = node.parent;
      while (current != null) {
        if (current is VariableDeclaration) {
          final String name = current.name.lexeme.toLowerCase();
          if (_securityIndicators.any((String s) => name.contains(s))) {
            reporter.atNode(node);
            return;
          }
        }
        if (current is MethodDeclaration) {
          final String name = current.name.lexeme.toLowerCase();
          if (_securityIndicators.any((String s) => name.contains(s))) {
            reporter.atNode(node);
            return;
          }
        }
        if (current is FunctionDeclaration) {
          final String name = current.name.lexeme.toLowerCase();
          if (_securityIndicators.any((String s) => name.contains(s))) {
            reporter.atNode(node);
            return;
          }
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when `List<int>` is used for binary data instead of Uint8List.
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v3
///
/// Uint8List is more memory-efficient for binary data and provides better
/// interoperability with native code and I/O operations. `List<int>` uses
/// 8 bytes per element vs 1 byte for Uint8List.
///
/// **BAD:**
/// ```dart
/// final List<int> bytes = utf8.encode(text);
/// final List<int> fileContents = await file.readAsBytes();
/// ```
///
/// **GOOD:**
/// ```dart
/// final Uint8List bytes = Uint8List.fromList(utf8.encode(text));
/// final Uint8List fileContents = await file.readAsBytes();
/// ```
class PreferTypedDataRule extends SaropaLintRule {
  PreferTypedDataRule() : super(code: _code);

  /// `List<int>` for binary data is inefficient but functional.
  /// Optimization suggestion, not a bug.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[400];

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_typed_data',
    '[prefer_typed_data] List<int> for binary data wastes memory. Use Uint8List instead. Uint8List is more memory-efficient for binary data and provides better interoperability with native code and I/O operations. List<int> uses 8 bytes per element vs 1 byte for Uint8List. {v3}',
    correctionMessage:
        'Use Uint8List for binary data - 8x more memory efficient. Audit similar patterns across the codebase to ensure consistent security practices.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclaration((VariableDeclaration node) {
      // Get the type from the parent VariableDeclarationList
      final AstNode? parent = node.parent;
      if (parent is! VariableDeclarationList) return;

      final TypeAnnotation? typeAnnotation = parent.type;
      if (typeAnnotation == null) return;

      final String typeSource = typeAnnotation.toSource();

      // Check for List<int> pattern
      if (typeSource == 'List<int>' || typeSource == 'List<int>?') {
        // Check if this looks like binary data based on variable name
        final String varName = node.name.lexeme.toLowerCase();
        if (varName.contains('byte') ||
            varName.contains('data') ||
            varName.contains('buffer') ||
            varName.contains('content') ||
            varName.contains('binary')) {
          reporter.atNode(typeAnnotation);
        }
      }
    });
  }
}

/// Warns when .toList() is called unnecessarily on iterable operations.
///
/// Since: v1.5.0 | Updated: v4.13.0 | Rule version: v3
///
/// Calling .toList() after .map(), .where(), .take(), etc. creates an
/// intermediate list that may not be needed. Dart's lazy iterables are
/// more memory efficient.
///
/// **BAD:**
/// ```dart
/// final names = users.map((u) => u.name).toList();
/// for (final name in names) { ... }
///
/// final adults = users.where((u) => u.age >= 18).toList();
/// return adults.length;
/// ```
///
/// **GOOD:**
/// ```dart
/// final names = users.map((u) => u.name);
/// for (final name in names) { ... }
///
/// final adults = users.where((u) => u.age >= 18);
/// return adults.length;
/// ```
class AvoidUnnecessaryToListRule extends SaropaLintRule {
  AvoidUnnecessaryToListRule() : super(code: _code);

  /// Unnecessary toList() is inefficient but functional.
  /// Performance optimization, not a bug.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[400];

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_to_list',
    '[avoid_unnecessary_to_list] .toList() may be unnecessary here. Lazy iterables are more efficient. Calling .toList() after .map(), .where(), .take(), etc. creates an intermediate list that may not be needed. Dart\'s lazy iterables are more memory efficient. {v3}',
    correctionMessage:
        'Remove .toList() unless you need to modify the list or access by index. Audit similar patterns across the codebase to ensure consistent security practices.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'toList') return;

      // Check if this is chained after an iterable method
      final Expression? target = node.target;
      if (target is! MethodInvocation) return;

      final String previousMethod = target.methodName.name;
      const Set<String> iterableMethods = <String>{
        'map',
        'where',
        'take',
        'skip',
        'takeWhile',
        'skipWhile',
        'expand',
        'cast',
        'whereType',
      };

      if (!iterableMethods.contains(previousMethod)) return;

      // Check how the result is used
      final AstNode? parent = node.parent;

      // If it's assigned to a variable, check if the variable type requires List
      if (parent is VariableDeclaration) {
        final AstNode? declParent = parent.parent;
        if (declParent is VariableDeclarationList) {
          final TypeAnnotation? type = declParent.type;
          if (type != null && type.toSource().startsWith('List')) {
            return; // List type is explicitly required
          }
        }
      }

      // If it's returned directly, we can't easily check the return type
      if (parent is ReturnStatement) return;

      // If it's the body of an expression function (=>), List may be required
      if (parent is ExpressionFunctionBody) return;

      // If passed as argument, we can't easily check parameter type
      if (parent is ArgumentList) return;

      // If the result is used in a method chain (.toList().someMethod()),
      // the downstream method may require List, not Iterable
      if (parent is MethodInvocation && parent.target == node) return;

      // If assigned via =
      if (parent is AssignmentExpression) return;

      // Otherwise, suggest removing toList
      reporter.atNode(node.methodName, code);
    });
  }
}

/// Warns when API endpoints don't verify authentication.
///
/// Since: v1.7.0 | Updated: v4.13.0 | Rule version: v5
///
/// Detects server-side request handler functions with protected-sounding
/// names that lack authentication checks. Uses parameter and return type
/// analysis to distinguish API endpoints from Flutter UI code.
///
/// **BAD:**
/// ```dart
/// Future<Response> getUserProfile(Request request) async {
///   final userId = request.params['id'];
///   return Response.ok(await db.getUser(userId)); // No auth check!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<Response> getUserProfile(Request request) async {
///   final token = request.headers['Authorization'];
///   if (!await authService.verifyToken(token)) {
///     return Response.unauthorized();
///   }
///   final userId = request.params['id'];
///   return Response.ok(await db.getUser(userId));
/// }
/// ```
class RequireDeepLinkValidationRule extends SaropaLintRule {
  RequireDeepLinkValidationRule() : super(code: _code);

  /// Deep links without validation enable injection attacks.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  List<int> get cweIds => const <int>[601];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4, OwaspMobile.m8},
    web: <OwaspWeb>{OwaspWeb.a01, OwaspWeb.a03},
  );

  static const LintCode _code = LintCode(
    'require_deep_link_validation',
    '[require_deep_link_validation] Deep link parameter used without validation allows attackers to craft malicious URLs that inject arbitrary data into your app. Unvalidated deep link parameters can cause crashes from unexpected types, unauthorized access to restricted screens, or execution of unintended actions on behalf of the user. {v3}',
    correctionMessage:
        'Add null checks, type validation, and format verification for all deep link parameters before using them for navigation or data operations.',
    severity: DiagnosticSeverity.WARNING,
  );

  static final List<RegExp> _queryParamTargetPatterns = [
    RegExp(r'\bqueryParameters\b'),
    RegExp(r'\bpathSegments\b'),
    RegExp(r'\barguments\b'),
  ];
  static final List<RegExp> _routeSettingsTargetPatterns = [
    RegExp(r'\bsettings\b'),
    RegExp(r'\broute\b'),
    RegExp(r'\bRouteSettings\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != '[]') return;

      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource();
      if (!_queryParamTargetPatterns.any((p) => p.hasMatch(targetSource))) {
        return;
      }

      // Check if the result is validated before use
      // Look for nearby null checks or validation
      AstNode? current = node.parent;

      // If it's inside an if condition or null check, it's likely validated
      while (current != null) {
        if (current is IfStatement) {
          final String condition = current.expression.toSource();
          if (condition.contains('==') ||
              condition.contains('!=') ||
              condition.contains('null') ||
              condition.contains('isValid') ||
              condition.contains('hasMatch')) {
            return; // Has validation
          }
        }
        if (current is ConditionalExpression ||
            current is AssertStatement ||
            current is ThrowExpression) {
          return; // Has some form of validation
        }
        if (current is MethodDeclaration || current is FunctionDeclaration) {
          break;
        }
        current = current.parent;
      }

      // Check if immediately null-asserted without check (dangerous)
      final AstNode? parent = node.parent;
      if (parent is PostfixExpression && parent.operator.lexeme == '!') {
        reporter.atNode(node);
        return;
      }

      // Check if used directly in a dangerous context
      if (parent is MethodInvocation) {
        final String methodName = parent.methodName.name;
        if (methodName == 'parse' ||
            methodName == 'int' ||
            methodName == 'double' ||
            methodName == 'Uri') {
          reporter.atNode(node);
        }
      }
    });

    // Also check for RouteSettings.arguments usage
    context.addPropertyAccess((PropertyAccess node) {
      if (node.propertyName.name != 'arguments') return;

      final String targetSource = node.target?.toSource() ?? '';
      if (!_routeSettingsTargetPatterns.any((p) => p.hasMatch(targetSource))) {
        return;
      }

      // Check if cast without validation
      final AstNode? parent = node.parent;
      if (parent is AsExpression) {
        // Check if there's validation nearby
        AstNode? current = parent.parent;
        while (current != null) {
          if (current is IfStatement || current is AssertStatement) {
            return; // Has some validation
          }
          if (current is MethodDeclaration || current is FunctionDeclaration) {
            break;
          }
          current = current.parent;
        }
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when sensitive data is stored without encryption.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v5
///
/// Sensitive data (PII, financial, health) must be encrypted at rest.
/// Use AES-256 or platform encryption APIs, not custom schemes.
///
/// **BAD:**
/// ```dart
/// await prefs.setString('credit_card', cardNumber);
/// await file.writeAsString(jsonEncode(userProfile));
/// box.put('ssn', socialSecurityNumber);
/// ```
///
/// **GOOD:**
/// ```dart
/// await secureStorage.write(key: 'credit_card', value: cardNumber);
/// await encryptedBox.put('ssn', socialSecurityNumber);
/// final encrypted = await encrypter.encrypt(data);
/// await file.writeAsBytes(encrypted);
/// ```
class PreferDataMaskingRule extends SaropaLintRule {
  PreferDataMaskingRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  List<int> get cweIds => const <int>[359];

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m6},
    web: <OwaspWeb>{OwaspWeb.a04},
  );

  static const LintCode _code = LintCode(
    'prefer_data_masking',
    '[prefer_data_masking] Unmasked sensitive data visible in UI and screenshots. Sensitive data (SSN, credit cards, passwords) must be partially masked when displayed to prevent shoulder surfing. {v4}',
    correctionMessage:
        'Mask sensitive data: "****-****-****-1234" instead of full number. Audit similar patterns across the codebase to ensure consistent security practices.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _sensitivePatterns = {
    'creditcard',
    'credit_card',
    'cardnumber',
    'card_number',
    'ssn',
    'socialsecurity',
    'social_security',
    'accountnumber',
    'account_number',
    'routingnumber',
    'routing_number',
    'phonenumber',
    'phone_number',
    'taxid',
    'tax_id',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      // Check for Text widgets
      if (typeName != 'Text' && typeName != 'SelectableText') return;

      final String nodeSource = node.toSource().toLowerCase();

      // Check if displaying sensitive data
      for (final String pattern in _sensitivePatterns) {
        if (nodeSource.contains(pattern)) {
          // Check if already masked
          if (nodeSource.contains('mask') ||
              nodeSource.contains('****') ||
              nodeSource.contains('•••') ||
              nodeSource.contains('substring')) {
            return; // Already masked
          }

          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

/// Warns when sensitive screens don't disable screenshots.
///
/// **Scope (developers):** This rule uses name-based heuristics to infer
/// "sensitive" screens: class names containing both a sensitive keyword
/// (payment, login, auth, settings, account, profile, etc.) and a screen
/// suffix (screen, page, view, widget). Screens that use FLAG_SECURE
/// (or similar) in source are excluded. To reduce false positives,
/// class names containing debug/tooling markers (debug, viewer, devtool,
/// tooling) are never reported; and when the only match is "settings",
/// names containing "fromsettings" (e.g. WebViewScreenFromSettings) are
/// excluded as navigation context, not settings UI.
///
/// Since: v1.7.8 | Updated: v17.16.0 | Rule version: v7
///
/// A class name matching only `settings`, `account` or `profile` is reported
/// only when the class (or its paired State) also references sensitive content
/// such as an obscured field, password, token or card number.
///
/// Class names are matched on whole camelCase words (not substrings), so
/// "MappingPage" no longer matches `pin`.
///
/// Financial and authentication screens should disable screenshots using
/// platform APIs to prevent sensitive data exposure. Debug and tooling
/// screens (e.g. debug-only viewers, dev WebViews) are out of scope.
///
/// **BAD:**
/// ```dart
/// class PaymentScreen extends StatelessWidget {
///   @override
///   Widget build(BuildContext context) {
///     return Scaffold(...); // No screenshot protection
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class PaymentScreen extends StatefulWidget {
///   @override
///   void initState() {
///     super.initState();
///     FlutterWindowManager.addFlags(FlutterWindowManager.FLAG_SECURE);
///   }
///
///   @override
///   void dispose() {
///     FlutterWindowManager.clearFlags(FlutterWindowManager.FLAG_SECURE);
///     super.dispose();
///   }
/// }
/// ```
class AvoidScreenshotSensitiveRule extends SaropaLintRule {
  AvoidScreenshotSensitiveRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  List<int> get cweIds => const <int>[200];

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m6},
    web: <OwaspWeb>{OwaspWeb.a04},
  );

  static const LintCode _code = LintCode(
    'avoid_screenshot_sensitive',
    '[avoid_screenshot_sensitive] Sensitive screen allows screenshots and screen recording. Financial and authentication screens should disable screenshots using platform APIs to prevent sensitive data exposure. {v7}',
    correctionMessage:
        'Use FlutterWindowManager.addFlags(FLAG_SECURE) for sensitive screens. Audit similar patterns across the codebase to ensure consistent security practices.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Sensitive class-name words, matched as EXACT whole words (after
  /// camelCase splitting and optional trailing-"s" stripping), never as
  /// substrings. Exact matching keeps short terms like `pin` from firing on
  /// "mapping"/"shipping"/"pinned"; the cost is that inflections are not
  /// implicit, so add them explicitly (authentication, verification, ...).
  /// Plurals need no entry: candidates also include the s-stripped form.
  static const Set<String> _sensitiveScreenNames = {
    'payment',
    'checkout',
    'login',
    'signin',
    'signup',
    'password',
    'passcode',
    'creditcard',
    'banking',
    'transfer',
    'auth',
    'authenticate',
    'authentication',
    'authenticator',
    'authorization',
    'otp',
    'verify',
    'verification',
    'pin',
    'biometric',
    'settings',
    'account',
    'profile',
  };

  /// Name words that also label ordinary pickers and option screens
  /// ("ConnectedAccountsScreen", "UserProfileCountryWidget"). On their own
  /// they are not evidence: the class must also reference something
  /// sensitive, see [_sensitiveContentWords].
  static const Set<String> _weakScreenNames = {
    'settings',
    'account',
    'profile',
  };

  /// Identifier words showing a screen handles secrets or money. Whole words
  /// (or adjacent pairs) of identifiers, never substrings.
  /// "payment" is left out: it names toggles and menu entries ("PaymentPanel
  /// Enabled") far more often than displayed payment data.
  static const Set<String> _sensitiveContentWords = {
    'obscure',
    'password',
    'passcode',
    'pin',
    'otp',
    'cvv',
    'cvc',
    'iban',
    'ssn',
    'secret',
    'token',
    'credential',
    'balance',
    'banking',
    'apikey',
    'privatekey',
    'creditcard',
    'cardnumber',
    'accountnumber',
    'routingnumber',
  };

  /// Debug/tooling words, also matched as whole words. The old substring
  /// check let "viewer" match inside "ReviewerPaymentScreen", silently
  /// suppressing a true positive. Compound entries (webview, devtool) match
  /// the adjacent-word pairs WebView / DevTool(s).
  static const Set<String> _debugToolingNames = {
    'debug',
    'viewer',
    'webview',
    'devtool',
    'tooling',
  };

  /// Class-name words that mark a class as a UI surface (screen/page/...).
  /// Singular only: a plural ("Pages", "Views") names a collection/model, not
  /// one screen, so it is deliberately not treated as a UI surface.
  static const Set<String> _uiContainerWords = {
    'screen',
    'page',
    'view',
    'widget',
  };

  /// Final words that mark a class as state/logic holder, not a screen:
  /// "_LoginPageState", "PaymentViewModel", "LoginController". Such classes
  /// render nothing themselves; the widget they back is what gets checked.
  static const Set<String> _nonScreenSuffixWords = {
    'state',
    'model',
    'viewmodel',
    'controller',
    'bloc',
    'cubit',
    'notifier',
    'provider',
  };

  /// Splits a class name into lowercase words on camelCase / acronym /
  /// snake_case boundaries ("UserPinPage" -> user, pin, page).
  static final RegExp _nameWordPattern = RegExp(
    r'[A-Z]+(?![a-z])|[A-Z]?[a-z]+|[0-9]+',
  );

  /// Candidate terms: each word, each adjacent pair joined (so compound
  /// entries like "signin"/"webview" match SignIn/WebView without
  /// substrings), and each of those with one trailing "s" stripped (so
  /// Payments/Transfers/Accounts match without listing plurals).
  static Set<String> _buildCandidates(List<String> words) {
    final Set<String> candidates = <String>{...words};
    for (int i = 0; i + 1 < words.length; i++) {
      candidates.add('${words[i]}${words[i + 1]}');
    }
    for (final String c in candidates.toList()) {
      // Never strip "ss" (access, process, class): those are not plurals.
      // The stripped form only ever matters if it is itself in
      // _sensitiveScreenNames, so "status"->"statu" or "news"->"new" can
      // never produce a match.
      if (c.length > 3 && c.endsWith('s') && !c.endsWith('ss')) {
        candidates.add(c.substring(0, c.length - 1));
      }
    }
    return candidates;
  }

  /// Whether [rawClassName] names a possibly sensitive (financial/auth) UI
  /// class that is not debug/tooling. Exposed for unit tests. A name matching
  /// only [_weakScreenNames] additionally needs sensitive content before
  /// [shouldReportClass] reports it.
  static bool isSensitiveClassName(String rawClassName) =>
      _matchedScreenNames(rawClassName).isNotEmpty;

  /// The sensitive name words [rawClassName] matches; empty when it is not a
  /// candidate screen at all.
  static Set<String> _matchedScreenNames(String rawClassName) {
    // Cheap pre-check: a UI-surface word must appear somewhere, so skip the
    // regex split for the vast majority of classes.
    final String lower = rawClassName.toLowerCase();
    if (!(lower.contains('screen') ||
        lower.contains('page') ||
        lower.contains('view') ||
        lower.contains('widget'))) {
      return const <String>{};
    }

    // LIMITATION: word boundaries come from camelCase/snake_case, so an
    // all-lowercase name ("loginpage") is a single word and is not matched.
    // Non-idiomatic Dart naming is accepted as out of scope.
    final List<String> words = _nameWordPattern
        .allMatches(rawClassName)
        .map((Match m) => m.group(0)!.toLowerCase())
        .toList();

    // Must be a UI surface; otherwise models/services named "Payment..." are
    // not screens and cannot be screenshotted.
    if (!words.any(_uiContainerWords.contains)) return const <String>{};

    // State/ViewModel/controller classes contain a UI word ("Page") but are
    // not screens; skip them so the paired State class is not flagged twice.
    if (words.isNotEmpty && _nonScreenSuffixWords.contains(words.last)) {
      return const <String>{};
    }

    final Set<String> candidates = _buildCandidates(words);

    // Debug/tooling screens (debug DB viewer, WebView) are out of scope.
    if (_debugToolingNames.any(candidates.contains)) return const <String>{};

    final Set<String> matched = _sensitiveScreenNames.intersection(candidates);
    // "settings" in "...FromSettings" is navigation context, not settings
    // UI (preserves the earlier regression fix).
    if (candidates.contains('fromsettings')) matched.remove('settings');
    return matched;
  }

  /// Whether [cls] references an identifier, type or argument name that
  /// indicates secrets or money. Comments and string literals do not count.
  /// KNOWN LIMITATION: content built by child widgets in other files is unseen.
  static bool _hasSensitiveContent(ClassDeclaration cls) {
    final _SensitiveWordFinder finder = _SensitiveWordFinder(
      (String name) => _buildCandidates(
        _nameWordPattern
            .allMatches(name)
            .map((Match m) => m.group(0)!.toLowerCase())
            .toList(),
      ).any(_sensitiveContentWords.contains),
    );
    // Members only: the class's own name and `extends` clause are not content.
    for (final ClassMember member in cls.bodyMembers) {
      member.accept(finder);
    }
    return finder.found;
  }

  /// Identifier names (exact match) that indicate screenshot protection.
  /// Matched against AST identifiers only, never source text, so comments,
  /// string literals and unrelated names such as `takeScreenshot()` or
  /// `screenshotController` cannot silence the rule. `addFlags` alone is not
  /// listed: it is only protection together with the FLAG_SECURE identifier.
  static const Set<String> _protectionIdentifiers = {
    'FLAG_SECURE',
    'FlutterWindowManager',
    'secureFlag',
    'setSecureFlag',
    'ScreenProtector',
    'preventScreenshot',
    'preventScreenshotOn',
    'NoScreenshot',
  };

  /// Whether [cls] references any screenshot-protection API identifier.
  static bool _hasProtection(ClassDeclaration cls) {
    final _ProtectionIdentifierFinder finder = _ProtectionIdentifierFinder(
      _protectionIdentifiers,
    );
    cls.accept(finder);
    return finder.found;
  }

  /// Whether [node] is a sensitive screen with no screenshot protection.
  ///
  /// Protection may live in the class itself or, for a StatefulWidget, in its
  /// paired State class (initState/dispose are there), so the widget must not
  /// be flagged when the State carries the FLAG_SECURE call. Exposed for tests.
  static bool shouldReportClass(ClassDeclaration node) {
    final Set<String> matched = _matchedScreenNames(node.nameToken.lexeme);
    if (matched.isEmpty) return false;
    if (_hasProtection(node)) return false;
    final ClassDeclaration? state = _pairedStateClass(node);
    if (state != null && _hasProtection(state)) return false;
    // A strong word (payment, login, ...) is enough by itself.
    if (!matched.every(_weakScreenNames.contains)) return true;
    return _hasSensitiveContent(node) ||
        (state != null && _hasSensitiveContent(state));
  }

  /// Finds the State class paired with [widget] in the same file, or null.
  /// Needed because a StatefulWidget never holds lifecycle code itself.
  ///
  /// Primary: any class whose superclass name ends in `State` (State,
  /// ConsumerState, HookConsumerState, a `_BaseState`) and whose first type
  /// argument names the widget. Fallback: the class instantiated by the
  /// widget's `createState()`, for State classes with unconventional bases.
  /// KNOWN LIMITATION: a State class in a different file (part file or
  /// separate library) is not found, so such widgets are still reported.
  static ClassDeclaration? _pairedStateClass(ClassDeclaration widget) {
    final AstNode? unit = widget.parent;
    if (unit is! CompilationUnit) return null;
    final String widgetName = widget.nameToken.lexeme;
    final String? createdName = _createStateTargetName(widget);
    for (final CompilationUnitMember member in unit.declarations) {
      if (member is! ClassDeclaration) continue;
      if (member.nameToken.lexeme == createdName) return member;
      final NamedType? superType = member.extendsClause?.superclass;
      if (superType == null || !superType.name.lexeme.endsWith('State')) {
        continue;
      }
      final NodeList<TypeAnnotation>? args = superType.typeArguments?.arguments;
      final TypeAnnotation? first = (args == null || args.isEmpty)
          ? null
          : args.first;
      if (first is NamedType && first.name.lexeme == widgetName) return member;
    }
    return null;
  }

  /// Class name instantiated by `createState() => _XState();` (expression or
  /// single-return block body), or null when it cannot be determined.
  static String? _createStateTargetName(ClassDeclaration widget) {
    for (final ClassMember m in widget.bodyMembers) {
      if (m is! MethodDeclaration || m.name.lexeme != 'createState') continue;
      final FunctionBody body = m.body;
      Expression? expr;
      if (body is ExpressionFunctionBody) {
        expr = body.expression;
      } else if (body is BlockFunctionBody) {
        for (final Statement st in body.block.statements) {
          if (st is ReturnStatement) expr = st.expression;
        }
      }
      // Unresolved parse yields MethodInvocation for `_X()`; resolved AST
      // yields InstanceCreationExpression. Accept both.
      if (expr is MethodInvocation && expr.target == null) {
        return expr.methodName.name;
      }
      if (expr is InstanceCreationExpression) {
        return expr.constructorName.type.name.lexeme;
      }
    }
    return null;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Debug/tooling exclusion now lives inside isSensitiveClassName and is
      // whole-word based ("ReviewerPaymentScreen" is no longer skipped).
      // Check if this looks like a sensitive screen (financial/auth).
      // BUGFIX: the old check used substring matching on the lowercased
      // class name, so "pin" matched inside "mapping"/"shipping" and "auth"
      // inside "author"-style names, flagging list pickers and similar
      // non-sensitive UI. Matching is now done on whole camelCase words.
      if (!shouldReportClass(node)) return;

      reporter.atNode(node);
    });
  }
}

/// Walks a class and records whether any identifier is one of [names].
///
/// Identifier-only matching (not source text) excludes comments and string
/// literals by construction.
class _ProtectionIdentifierFinder extends RecursiveAstVisitor<void> {
  _ProtectionIdentifierFinder(this._names);

  /// Exact identifier names that count as screenshot protection.
  final Set<String> _names;

  /// True once any matching identifier has been seen.
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_names.contains(node.name)) found = true;
    super.visitSimpleIdentifier(node);
  }
}

/// Records whether any identifier, type name or named-argument label in a
/// subtree satisfies [_isSensitive].
class _SensitiveWordFinder extends RecursiveAstVisitor<void> {
  _SensitiveWordFinder(this._isSensitive);

  final bool Function(String name) _isSensitive;

  /// True once any sensitive name has been seen.
  bool found = false;

  /// Folds one name into [found].
  void _check(String name) {
    if (!found && _isSensitive(name)) found = true;
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) => _check(node.name);

  // A declared but not yet referenced field (`String? apiToken;`) is a token,
  // not an identifier node.
  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    _check(node.name.lexeme);
    super.visitVariableDeclaration(node);
  }

  // `const PasswordField()` names the type in a NamedType, not an identifier.
  @override
  void visitNamedType(NamedType node) {
    _check(node.name.lexeme);
    super.visitNamedType(node);
  }

  // `obscureText: true` carries the signal in the argument label.
  @override
  void visitNamedArgument(NamedArgument node) {
    _check(node.name.lexeme);
    super.visitNamedArgument(node);
  }
}

/// Finds any method, function-expression or constructor call in a subtree.
///
/// Used by `require_catch_logging` to prove a narrow catch body calls
/// nothing before its control-flow exit.
class _CallFinder extends RecursiveAstVisitor<void> {
  /// True once any call has been seen.
  bool found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    found = true;
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    found = true;
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    found = true;
  }
}

/// Warns when password fields don't use secure keyboard settings.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v5
///
/// Password fields should use secure text entry to disable keyboard
/// autocomplete, suggestions, and clipboard history.
///
/// **BAD:**
/// ```dart
/// TextField(
///   controller: passwordController,
///   obscureText: true,
///   // Missing security settings
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// TextField(
///   controller: passwordController,
///   obscureText: true,
///   enableSuggestions: false,
///   autocorrect: false,
///   keyboardType: TextInputType.visiblePassword,
/// )
/// ```
class AvoidPathTraversalRule extends SaropaLintRule {
  AvoidPathTraversalRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[22];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4},
    web: <OwaspWeb>{OwaspWeb.a01, OwaspWeb.a03},
  );

  static const LintCode _code = LintCode(
    'avoid_path_traversal',
    '[avoid_path_traversal] File paths constructed from user input may allow path traversal attacks (e.g., "../"), enabling access to sensitive files outside the intended directory. Validate and canonicalize paths before file access, and reject any input containing parent-directory segments. {v9}',
    correctionMessage:
        'Sanitize and validate file paths to prevent traversal (e.g., remove "../", use path package), and restrict access to allowed directories only.',
    // SEV-01 (upgraded to ERROR): structural — a function parameter proven to
    // reach a File/Directory path (AST reference); residuals suppress.
    severity: DiagnosticSeverity.ERROR,
  );

  static final List<RegExp> _pathTraversalThrowPatterns = [RegExp(r'\.\.')];
  static final List<RegExp> _pathValidationPatterns = [
    RegExp(r'\bbasename\b'),
    RegExp(r'\bresolveSymbolicLinks\b'),
    RegExp(r'\bstartsWith\b'),
    RegExp(r'\bsanitize\b'),
    RegExp(r'\bvalidate\b'),
    RegExp(r'\bisWithin\b'),
    RegExp(r'\bnormalize\b'),
  ];
  static final RegExp _pathThrowWord = RegExp(r'\bthrow\b');
  static final RegExp _pathReturnWord = RegExp(r'\breturn\b');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      if (typeName != 'File' && typeName != 'Directory') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;

      final Argument firstArg = args.arguments.first;
      final String argSource = firstArg.toSource();

      // Check if path uses string interpolation or concatenation
      if (!argSource.contains(r'$') && !argSource.contains('+')) return;

      // Get function parameters - only flag if user input (parameters) is used
      final FormalParameterList? params = _getFunctionParameters(node);
      if (params == null) return;

      // The path expression must actually reference a parameter. Matching the
      // name in the source text (even on word boundaries) reported
      // `appDir.path` for an unused parameter named `path`.
      final List<String> usedParams = <String>[
        for (final FormalParameter param in params.parameters)
          if (expressionReferencesParameter(firstArg, param))
            param.name?.lexeme ?? '',
      ];

      // No parameter used in path - safe (e.g., system APIs, constants)
      if (usedParams.isEmpty) return;

      // Check if the function body (or a caller of this private method)
      // calls a trusted platform path API.
      if (isFromPlatformPathApi(node)) return;

      // Private helper whose tainted parameters are only fed compile-time
      // string literals at every call site: no attacker-controlled input can
      // reach the `File(...)` path. EVERY referenced parameter must qualify;
      // testing only the first let `_open('data', userInput)` go unreported.
      // See
      // bugs/avoid_path_traversal_false_positive_internal_resolver_parameter.md.
      if (usedParams.every(
        (String name) => isParamPassedOnlyLiteralsAtCallSites(node, name),
      )) {
        return;
      }

      // Parameter is used - check for validation
      if (_hasPathValidation(node)) return;

      reporter.atNode(node);
    });
  }

  /// Gets the parameters of the enclosing function or method.
  FormalParameterList? _getFunctionParameters(AstNode node) {
    final FunctionDeclaration? funcDecl = node
        .thisOrAncestorOfType<FunctionDeclaration>();
    if (funcDecl != null) {
      return funcDecl.functionExpression.parameters;
    }

    final MethodDeclaration? methodDecl = node
        .thisOrAncestorOfType<MethodDeclaration>();
    if (methodDecl != null) {
      return methodDecl.parameters;
    }

    return null;
  }

  /// Checks if there's path validation in the enclosing scope.
  bool _hasPathValidation(AstNode node) {
    AstNode? current = node.parent;

    while (current != null) {
      final String source = current.toSource();

      if (_pathTraversalThrowPatterns.any((p) => p.hasMatch(source)) &&
          (_pathThrowWord.hasMatch(source) ||
              _pathReturnWord.hasMatch(source))) {
        return true;
      }
      if (_pathValidationPatterns.any((p) => p.hasMatch(source))) {
        return true;
      }

      if (current is MethodDeclaration || current is FunctionDeclaration) {
        break;
      }
      current = current.parent;
    }

    return false;
  }
}

/// Warns when user content is displayed in WebViews without HTML escaping.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v4
///
/// User content displayed in WebViews must be HTML-escaped to prevent XSS
/// attacks. Use html.escape() or sanitization libraries.
///
/// **BAD:**
/// ```dart
/// WebView(
///   initialUrl: 'data:text/html,<html><body>$userComment</body></html>',
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// import 'dart:convert' show htmlEscape;
///
/// WebView(
///   initialUrl: 'data:text/html,<html><body>${htmlEscape.convert(userComment)}</body></html>',
/// )
///
/// // Or use a sanitization library
/// final sanitized = sanitizeHtml(userComment);
/// ```
class PreferHtmlEscapeRule extends SaropaLintRule {
  PreferHtmlEscapeRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[79];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4},
    web: <OwaspWeb>{OwaspWeb.a03},
  );

  static const LintCode _code = LintCode(
    'prefer_html_escape',
    '[prefer_html_escape] Displaying user-generated content in a WebView without proper HTML escaping exposes your app to cross-site scripting (XSS) attacks. Malicious input can execute scripts, steal user data, or compromise device security. Always sanitize and escape user content before rendering it in a web context. {v4}',
    correctionMessage:
        'Escape all user content using htmlEscape.convert() or a trusted sanitization library before displaying it in a WebView or similar widget. This prevents XSS and protects users from malicious input.',
    // SEV-01 (kept WARNING): now scoped to a real WebView sink, but escape
    // detection is a substring check — a variable named `escapeKey` falsely
    // suppresses and a custom escaper is missed — not ERROR-safe.
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      // Check for WebView widgets
      if (typeName != 'WebView' &&
          typeName != 'WebViewWidget' &&
          typeName != 'InAppWebView') {
        return;
      }

      // Locate the argument carrying inline HTML (a `data:text/html` URL or
      // an HTML-loading parameter). Only that argument is the XSS sink, so
      // the interpolation / escaping tests below run against it alone rather
      // than the whole constructor. Scanning the whole `toSource()` for `$`
      // mis-fires when an unrelated named argument (a callback, a controller)
      // contains interpolation while the HTML body is a constant literal.
      Expression? htmlArg;
      for (final Argument arg in node.argumentList.arguments) {
        final Expression value = arg.argumentExpression;
        final String argSource = value.toSource();
        if (argSource.contains('data:text/html') ||
            argSource.contains('loadHtml') ||
            argSource.contains('loadData')) {
          htmlArg = value.argumentExpression;
          break;
        }
      }

      if (htmlArg == null) return;

      final String htmlSource = htmlArg.toSource();

      // Check if content has interpolation (user content)
      if (htmlSource.contains(r'$')) {
        // Check for escaping/sanitization
        if (htmlSource.contains('htmlEscape') ||
            htmlSource.contains('sanitize') ||
            htmlSource.contains('escape') ||
            htmlSource.contains('HtmlUnescape')) {
          return; // Has escaping
        }

        reporter.atNode(node);
      }
    });

    // Also check for direct loadHtml calls. `loadData` is intentionally
    // excluded: it is a generic method name used by charting, data-table,
    // and pagination libraries (`chart.loadData('$series')`), so flagging
    // any `loadData('$x')` produced false positives on non-WebView code.
    // `loadHtml` / `loadHtmlString` are WebView-specific enough to keep, and
    // the interpolated HTML argument is the genuine XSS sink.
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      if (methodName != 'loadHtml' && methodName != 'loadHtmlString') {
        return;
      }

      // Inspect only the HTML argument for interpolation, not the whole
      // invocation. A non-content named argument (e.g. a `baseUrl:` built
      // from a variable) otherwise satisfies the `$` test even when the HTML
      // body is a constant literal, producing a false positive.
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;
      final Argument htmlArg = args.first;
      final String htmlSource = htmlArg.toSource();

      // Check for interpolation without escaping
      if (htmlSource.contains(r'$') &&
          !htmlSource.contains('htmlEscape') &&
          !htmlSource.contains('sanitize') &&
          !htmlSource.contains('escape')) {
        reporter.atNode(node);
      }
    });
  }
}

// NOTE: avoid_sensitive_data_in_logs was removed in v4.2.3 - duplicate of
// avoid_sensitive_in_logs in debug_rules.dart. The debug_rules version uses
// proper AST analysis instead of regex matching for more accurate detection.

// =============================================================================
// Part 5 Rules: Package-Specific Security Rules
// =============================================================================

/// Warns when authentication tokens are stored in SharedPreferences instead
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v4
///
/// of flutter_secure_storage.
///
/// This rule complements `avoid_shared_prefs_sensitive_data` by specifically
/// checking for auth token patterns in the VALUE being stored, not just the key.
/// This catches cases where the key is generic but the value is clearly auth data.
///
/// **BAD:**
/// ```dart
/// prefs.setString('data', jwtToken);  // Value contains auth token
/// prefs.setString('user', bearerToken);
/// ```
///
/// **GOOD:**
/// ```dart
/// await FlutterSecureStorage().write(key: 'auth', value: jwtToken);
/// ```
class RequireUrlValidationRule extends SaropaLintRule {
  RequireUrlValidationRule() : super(code: _code);

  /// Security vulnerability - unvalidated URLs can be exploited.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[20];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4},
    web: <OwaspWeb>{OwaspWeb.a03, OwaspWeb.a10},
  );

  static const LintCode _code = LintCode(
    'require_url_validation',
    '[require_url_validation] Uri.parse on user input without scheme validation enables SSRF attacks. Attackers can make your app connect to internal servers, databases, or use malicious protocols to exfiltrate data. {v5}',
    correctionMessage:
        'Validate url.scheme is https or http before making requests, and reject file://, data://, and other dangerous schemes that could access local resources.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((node) {
      // Check for Uri.parse
      final target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Uri') {
        return;
      }

      if (node.methodName.name != 'parse') {
        return;
      }

      // Check if argument is a variable (not a literal)
      final args = node.argumentList.arguments;
      if (args.isEmpty) {
        return;
      }

      final urlArg = args.first;

      // Skip string literals - they're static URLs
      if (urlArg is StringLiteral) {
        return;
      }

      // Find enclosing method/function
      AstNode? current = node.parent;
      Block? enclosingBlock;

      while (current != null) {
        if (current is Block) {
          enclosingBlock = current;
          break;
        }
        current = current.parent;
      }

      if (enclosingBlock == null) {
        return;
      }

      // Check if there's a scheme validation in the same block. Matches
      // both `.scheme` property reads (`uri.scheme != 'file'`) and
      // `.isScheme(` calls (`uri.isScheme('file')`) — both are
      // equally valid scheme guards, just different Uri APIs. 'file' is
      // included alongside https/http because rejecting (or requiring)
      // the file:// scheme is itself a scheme-validation decision — the
      // whole point of this rule is confirming the scheme was checked,
      // not that it was checked against http specifically.
      final blockSource = enclosingBlock.toSource();
      if ((blockSource.contains('.scheme') ||
              blockSource.contains('.isScheme(')) &&
          (blockSource.contains('https') ||
              blockSource.contains('http') ||
              blockSource.contains('file'))) {
        return;
      }

      // startsWith('file://') or startsWith('http') before parsing is
      // a scheme guard — the string is pre-validated before parsing.
      final String argSource = urlArg.toSource();
      if (blockSource.contains('$argSource.startsWith(') &&
          (blockSource.contains('file://') || blockSource.contains('http'))) {
        return;
      }

      // CLI tools and analyzer plugins parse internal paths, not
      // attacker-controlled URLs — SSRF does not apply.
      if (ProjectContext.isCliOrToolPackage(context.filePath)) return;

      reporter.atNode(node);
    });
  }
}

/// Warns when redirect URL is taken from parameter without domain validation.
///
/// Since: v2.3.5 | Updated: v4.13.0 | Rule version: v5
///
/// Open redirects can be used for phishing attacks. Always validate
/// redirect URLs against an allowlist of trusted domains.
///
/// **Developer note:** The rule skips reporting when the enclosing block source
/// (lowercased) contains validation hints: `.host`, `.authority`, `allowlist`,
/// `whitelist`, `trusted`, or the heuristic substrings `allowed` and `validated`
/// (e.g. `_allowedExportDestinations`, `validatedDestination`). These are
/// block-source heuristics to reduce false positives where the value is
/// allowlist-validated metadata rather than a redirect URL. See CONTRIBUTING.md
/// § Avoiding False Positives.
///
/// **BAD:**
/// ```dart
/// void handleRedirect(String redirectUrl) {
///   Navigator.of(context).pushNamed(redirectUrl);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void handleRedirect(String redirectUrl) {
///   final uri = Uri.parse(redirectUrl);
///   if (!trustedDomains.contains(uri.host)) {
///     throw SecurityException('Untrusted redirect domain');
///   }
///   Navigator.of(context).pushNamed(redirectUrl);
/// }
/// ```
class AvoidRedirectInjectionRule extends SaropaLintRule {
  AvoidRedirectInjectionRule() : super(code: _code);

  /// Security vulnerability - open redirects enable phishing.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  List<int> get cweIds => const <int>[601];
  @override
  RuleCost get cost => RuleCost.high;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4},
    web: <OwaspWeb>{OwaspWeb.a01},
  );

  static const LintCode _code = LintCode(
    'avoid_redirect_injection',
    '[avoid_redirect_injection] Redirect URL read from a parameter or user input without domain validation creates an open redirect vulnerability. Attackers craft URLs pointing to your app that redirect victims to phishing sites, credential harvesters, or malware downloads while appearing to originate from your trusted domain. {v5}',
    correctionMessage:
        'Validate the redirect URL host against an allowlist of trusted domains before performing the redirect, and reject URLs with unexpected schemes or external hosts.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const _redirectTerms = [
    'redirect',
    'returnurl',
    'return_url',
    'next',
    'callback',
    'goto',
    'target',
    'destination',
  ];

  /// Navigation method names (word-boundary to avoid substring false positives).
  static final List<RegExp> _navMethodPatterns = [
    RegExp(r'\bpush\b'),
    RegExp(r'\bnavigate\b'),
    RegExp(r'\bgo\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((node) {
      final methodName = node.methodName.name.toLowerCase();

      // Check for navigation methods
      if (!_navMethodPatterns.any((p) => p.hasMatch(methodName)) &&
          methodName != 'launch' &&
          methodName != 'launchurl') {
        return;
      }

      // Check arguments for redirect-related variable names
      for (final arg in node.argumentList.arguments) {
        // Get the actual expression (unwrap NamedArgument if needed)
        final Expression actualArg = arg.argumentExpression;

        // Skip property access on typed objects (e.g., item.destination)
        // Even though item.destination has type String, the source is a typed
        // object property which is less likely to be user-controlled injection
        if (actualArg is PropertyAccess || actualArg is PrefixedIdentifier) {
          continue;
        }

        // Only flag String or Uri types - not object types like AppGridMenuItem
        final argType = actualArg.argumentExpression.staticType;

        // If type is resolved, check if it's a URL-like type
        if (argType != null) {
          final typeName = argType.getDisplayString();

          // Skip custom object types (start with uppercase, not String/Uri/dynamic)
          final isCustomType =
              typeName.isNotEmpty &&
              typeName[0].toUpperCase() == typeName[0] &&
              !typeName.startsWith('String') &&
              !typeName.startsWith('Uri') &&
              typeName != 'dynamic' &&
              typeName != 'Object' &&
              typeName != 'Object?';

          if (isCustomType) {
            continue;
          }

          // Also skip obvious non-URL primitive types
          final isUrlType =
              typeName == 'String' ||
              typeName == 'String?' ||
              typeName == 'Uri' ||
              typeName == 'Uri?' ||
              typeName == 'dynamic';

          if (!isUrlType) {
            continue;
          }
        }
        // If type is null (unresolved) and not property access, continue checking
        // The property access case is already handled above

        final argSource = arg.toSource().toLowerCase();

        // Check if argument name suggests redirect
        final isRedirectRelated = _redirectTerms.any(
          (term) => argSource.contains(term),
        );

        if (!isRedirectRelated) {
          continue;
        }

        // Skip if there's validation nearby (domain allowlist or heuristic hints)
        AstNode? current = node.parent;
        Block? enclosingBlock;

        while (current != null) {
          if (current is Block) {
            enclosingBlock = current;
            break;
          }
          current = current.parent;
        }

        if (enclosingBlock != null) {
          final blockSource = enclosingBlock.toSource().toLowerCase();
          if (blockSource.contains('.host') ||
              blockSource.contains('.authority') ||
              blockSource.contains('allowlist') ||
              blockSource.contains('whitelist') ||
              blockSource.contains('trusted') ||
              blockSource.contains('allowed') ||
              blockSource.contains('validated')) {
            continue;
          }
        }

        reporter.atNode(arg);
      }
    });
  }
}

/// Warns when sensitive data is written to external storage.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v4
///
/// External storage is accessible by other apps and users. Sensitive
/// data should be stored in app-private directories or encrypted.
///
/// **BAD:**
/// ```dart
/// final dir = await getExternalStorageDirectory();
/// File('${dir.path}/user_credentials.json').writeAsString(creds);
/// ```
///
/// **GOOD:**
/// ```dart
/// final dir = await getApplicationDocumentsDirectory();
/// File('${dir.path}/user_credentials.json').writeAsString(creds);
/// ```
///
/// **ALSO GOOD (if external needed):**
/// ```dart
/// final dir = await getExternalStorageDirectory();
/// final encrypted = await encrypt(creds);
/// File('${dir.path}/data.enc').writeAsString(encrypted);
/// ```
class AvoidExternalStorageSensitiveRule extends SaropaLintRule {
  AvoidExternalStorageSensitiveRule() : super(code: _code);

  /// Security vulnerability - sensitive data exposed.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[200];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m9},
    web: <OwaspWeb>{OwaspWeb.a01},
  );

  static const LintCode _code = LintCode(
    'avoid_external_storage_sensitive',
    '[avoid_external_storage_sensitive] External storage is world-readable '
        'on Android, exposing credentials to any installed app. {v4}',
    correctionMessage:
        'Use getApplicationDocumentsDirectory() or encrypt data first.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const _sensitiveTerms = [
    'credential',
    'password',
    'token',
    'secret',
    'private',
    'auth',
    'session',
    'api_key',
    'apikey',
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((node) {
      final methodName = node.methodName.name;

      // Check for file write methods
      if (methodName != 'writeAsString' &&
          methodName != 'writeAsBytes' &&
          methodName != 'writeAsStringSync' &&
          methodName != 'writeAsBytesSync') {
        return;
      }

      // Find enclosing method
      AstNode? current = node.parent;
      MethodDeclaration? enclosingMethod;

      while (current != null) {
        if (current is MethodDeclaration) {
          enclosingMethod = current;
          break;
        }
        current = current.parent;
      }

      if (enclosingMethod == null) {
        return;
      }

      final methodSource = enclosingMethod.toSource().toLowerCase();

      // Check if using external storage
      if (!methodSource.contains('getexternalstoragedirectory') &&
          !methodSource.contains('external')) {
        return;
      }

      // Check if writing sensitive data
      final writeDataSource = node.argumentList.arguments.isNotEmpty
          ? node.argumentList.arguments.first.toSource().toLowerCase()
          : '';

      final isSensitive = _sensitiveTerms.any(
        (term) => writeDataSource.contains(term),
      );

      // Also check the file path
      final filePathSource = node.target?.toSource().toLowerCase() ?? '';
      final pathSensitive = _sensitiveTerms.any(
        (term) => filePathSource.contains(term),
      );

      if (isSensitive || pathSensitive) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when payment or sensitive operations lack biometric authentication.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v3
///
/// Critical operations like payments should require additional authentication
/// to prevent unauthorized access even if the device is unlocked.
///
/// **BAD:**
/// ```dart
/// void processPayment(PaymentDetails details) async {
///   await paymentApi.charge(details);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void processPayment(PaymentDetails details) async {
///   final authenticated = await LocalAuthentication().authenticate(
///     localizedReason: 'Confirm payment',
///   );
///   if (!authenticated) return;
///   await paymentApi.charge(details);
/// }
/// ```
class PreferWebViewJavaScriptDisabledRule extends SaropaLintRule {
  PreferWebViewJavaScriptDisabledRule() : super(code: _code);

  /// JavaScript in WebView increases XSS attack surface.
  /// Review each occurrence for security implications.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  List<int> get cweIds => const <int>[79];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m8},
    web: <OwaspWeb>{OwaspWeb.a05, OwaspWeb.a06},
  );

  static const LintCode _code = LintCode(
    'prefer_webview_javascript_disabled',
    '[prefer_webview_javascript_disabled] WebView with JavaScript enabled expands the attack surface for cross-site scripting and remote code execution. Malicious scripts can steal authentication tokens, access device APIs through JavaScript bridges, read local storage, and exfiltrate user data to attacker-controlled servers without detection. {v4}',
    correctionMessage:
        'Set javaScriptEnabled: false or javascriptMode: JavascriptMode.disabled unless JavaScript is required, and restrict content to trusted HTTPS sources only.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _webViewTypes = <String>{
    'WebView',
    'WebViewWidget',
    'InAppWebView',
    'WebViewX',
    'FlutterWebView',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_webViewTypes.contains(typeName)) return;

      // Check for JavaScript-related parameters
      bool hasJavaScriptSetting = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String paramName = arg.name.lexeme.toLowerCase();
          // cspell:ignore javascriptmode javascriptenabled initialsettings
          if (paramName == 'javascriptmode' ||
              paramName == 'javascriptenabled' ||
              paramName == 'javaScriptEnabled'.toLowerCase()) {
            hasJavaScriptSetting = true;
            break;
          }
          // Check for settings objects that might contain JS settings
          if (paramName == 'initialsettings' ||
              paramName == 'settings' ||
              paramName == 'options') {
            final String argSource = arg.argumentExpression
                .toSource()
                .toLowerCase();
            if (argSource.contains('javascript')) {
              hasJavaScriptSetting = true;
              break;
            }
          }
        }
      }

      if (!hasJavaScriptSetting) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when WebView allows loading mixed (HTTP) content on HTTPS pages.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v3
///
/// Loading insecure HTTP content in a secure HTTPS context bypasses
/// encryption and enables man-in-the-middle attacks.
///
/// **BAD:**
/// ```dart
/// InAppWebView(
///   initialSettings: InAppWebViewSettings(
///     mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
///   ),
/// )
///
/// AndroidWebViewController()
///   ..setJavaScriptMode(JavaScriptMode.unrestricted)
///   ..loadRequest(Uri.parse(url))
///   ..enableDebugging(true)
///   ..setMediaPlaybackRequiresUserGesture(true)
///   ..setBackgroundColor(Colors.white);
/// // Missing: setMixedContentMode
/// ```
///
/// **GOOD:**
/// ```dart
/// InAppWebView(
///   initialSettings: InAppWebViewSettings(
///     mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
///   ),
/// )
/// ```
class AvoidWebViewInsecureContentRule extends SaropaLintRule {
  AvoidWebViewInsecureContentRule() : super(code: _code);

  /// Mixed content bypasses HTTPS encryption.
  /// Critical security vulnerability.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  List<int> get cweIds => const <int>[319];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m8},
    web: <OwaspWeb>{OwaspWeb.a05},
  );

  static const LintCode _code = LintCode(
    'avoid_webview_insecure_content',
    '[avoid_webview_insecure_content] Allowing mixed (HTTP and HTTPS) content in a WebView exposes users to man-in-the-middle attacks, data interception, and content tampering. Insecure content can compromise the confidentiality and integrity of user data. Always restrict WebView to load only secure (HTTPS) content. {v3}',
    correctionMessage:
        'Set mixedContentMode to MIXED_CONTENT_NEVER_ALLOW (or equivalent) to block insecure HTTP content in WebView. This ensures all loaded resources are secure and protects users from network-based attacks.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      // Check for InAppWebViewSettings or similar
      if (typeName != 'InAppWebViewSettings' &&
          typeName != 'AndroidInAppWebViewOptions' &&
          typeName != 'WebSettings') {
        return;
      }

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String paramName = arg.name.lexeme.toLowerCase();
          // cspell:disable
          if (paramName == 'mixedcontentmode') {
            final String value = arg.argumentExpression
                .toSource()
                .toLowerCase();
            if (value.contains('always_allow') ||
                value.contains('alwaysallow') ||
                value.contains('compatibility_mode') ||
                value.contains('compatibilitymode')) {
              reporter.atNode(arg);
              return;
            }
          }
          // cspell:enable
        }
      }
    });

    // Also check for method invocations
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name.toLowerCase();

      // cspell:ignore setmixedcontentmode allowmixedcontent
      if (methodName == 'setmixedcontentmode' ||
          methodName == 'allowmixedcontent') {
        for (final Argument arg in node.argumentList.arguments) {
          final String argSource = arg.toSource().toLowerCase();
          if (argSource.contains('always') ||
              argSource.contains('compatibility')) {
            reporter.atNode(node);
            return;
          }
        }
      }
    });
  }
}

/// Warns when WebView lacks error handling for resource loading failures.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v3
///
/// WebViews can fail to load resources due to network issues, invalid URLs,
/// SSL errors, or blocked content. Without error handling, users see blank
/// pages or confusing behavior.
///
/// **BAD:**
/// ```dart
/// WebView(
///   initialUrl: 'https://example.com',
/// ) // No error handling!
///
/// InAppWebView(
///   initialUrlRequest: URLRequest(url: Uri.parse(url)),
/// ) // No onLoadError or onReceivedError
/// ```
///
/// **GOOD:**
/// ```dart
/// WebView(
///   initialUrl: 'https://example.com',
///   onWebResourceError: (error) {
///     showErrorDialog(error.description);
///   },
/// )
///
/// InAppWebView(
///   initialUrlRequest: URLRequest(url: Uri.parse(url)),
///   onLoadError: (controller, url, code, message) {
///     showErrorPage(message);
///   },
///   onReceivedError: (controller, request, error) {
///     handleError(error);
///   },
/// )
/// ```
class RequireWebViewErrorHandlingRule extends SaropaLintRule {
  RequireWebViewErrorHandlingRule() : super(code: _code);

  /// Missing error handling creates poor UX on network failures.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  List<int> get cweIds => const <int>[703];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m8},
    web: <OwaspWeb>{OwaspWeb.a05},
  );

  static const LintCode _code = LintCode(
    'require_webview_error_handling',
    '[require_webview_error_handling] WebView without an error handler displays a blank white page when network requests fail, SSL errors occur, or resources cannot be loaded. Users see no feedback about what went wrong and have no way to retry, creating a confusing and broken experience that appears as an app crash. {v3}',
    correctionMessage:
        'Add an onWebResourceError or onLoadError callback that displays a user-friendly error message with a retry option when WebView content fails to load.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _webViewTypes = <String>{
    'WebView',
    'WebViewWidget',
    'InAppWebView',
    'WebViewX',
  };

  // cspell:disable
  static const Set<String> _errorHandlerParams = <String>{
    'onwebresourceerror',
    'onloaderror',
    'onreceivederror',
    'onreceivedservertrust',
    'onerror',
    'onhttperror',
    'onreceivedservererror',
    'onreceivedsslerror',
    'errorbuilder',
    'onpageerror',
  };
  // cspell:enable

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_webViewTypes.contains(typeName)) return;

      // Check for error handling callbacks
      bool hasErrorHandler = false;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String paramName = arg.name.lexeme.toLowerCase();
          if (_errorHandlerParams.contains(paramName)) {
            hasErrorHandler = true;
            break;
          }
        }
      }

      if (!hasErrorHandler) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

// =============================================================================
// NEW RULES v2.3.11
// =============================================================================

/// Warns when API keys appear to be hardcoded in source code.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: hardcoded_api_key, api_key_in_source, secret_in_code
///
/// HEURISTIC: Detects string patterns that look like API keys.
/// May have false positives for non-sensitive keys.
///
/// **BAD:**
/// ```dart
/// const apiKey = 'sk_live_abc123xyz789';
/// final headers = {'X-API-Key': 'AIzaSyAbc123...'};
/// ```
///
/// **GOOD:**
/// ```dart
/// final apiKey = dotenv.get('API_KEY');
/// final headers = {'X-API-Key': Config.apiKey};
/// ```
class AvoidApiKeyInCodeRule extends SaropaLintRule {
  AvoidApiKeyInCodeRule() : super(code: _code);

  /// Hardcoded API keys can be extracted from builds.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  RuleStatus get ruleStatus => RuleStatus.beta;

  @override
  List<int> get cweIds => const <int>[798];

  @override
  Set<String> get tags => const {'security'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m1},
    web: <OwaspWeb>{OwaspWeb.a07},
  );

  static const LintCode _code = LintCode(
    'avoid_api_key_in_code',
    '[avoid_api_key_in_code] Hardcoded keys are extractable from app '
        'binaries, enabling unauthorized API access and billing abuse. {v3}',
    correctionMessage:
        'Use environment variables, secure storage, or build config to inject keys.',
    severity: DiagnosticSeverity.ERROR,
  );

  // cspell:disable
  /// Patterns that indicate API key prefixes.
  static const List<String> _apiKeyPrefixes = <String>[
    'sk_live_',
    'sk_test_',
    'pk_live_',
    'pk_test_',
    'AIzaSy',
    'AKIA',
    'ghp_',
    'gho_',
    'glpat-',
    'xoxb-',
    'xoxp-',
    'sk-',
    'rk_live_',
    'rk_test_',
  ];
  // cspell:enable

  /// Variable name patterns that suggest API keys.
  static const Set<String> _apiKeyNamePatterns = <String>{
    'apikey',
    'api_key',
    'apiKey',
    'secretkey',
    'secret_key',
    'secretKey',
    'accesskey',
    'access_key',
    'accessKey',
    'privatekey',
    'private_key',
    'privateKey',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclaration((VariableDeclaration node) {
      final String varName = node.name.lexeme.toLowerCase();

      // Check if variable name suggests an API key
      final bool nameMatchesApiKey = _apiKeyNamePatterns.any(
        (pattern) => varName.contains(pattern),
      );

      if (!nameMatchesApiKey) return;

      // Check if value is a hardcoded string
      final Expression? initializer = node.initializer;
      if (initializer == null) return;

      if (initializer is SimpleStringLiteral) {
        final String value = initializer.value;
        // Check length to avoid false positives on short placeholder strings
        if (value.length >= 16) {
          reporter.atNode(node);
        }
      }
    });

    // Also check string literals with API key patterns
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;

      // Skip regex patterns — they contain key prefixes as detection patterns,
      // not actual keys. Check for regex metacharacters.
      if (value.contains('[') ||
          value.contains('{') ||
          value.contains('+') ||
          value.contains('*') ||
          value.contains('?') ||
          value.contains('\\')) {
        return;
      }

      // Skip strings inside RegExp() constructors
      final AstNode? grandParent = node.parent?.parent;
      if (grandParent is InstanceCreationExpression) {
        final String typeName = grandParent.constructorName.type.name.lexeme;
        if (typeName == 'RegExp') return;
      }

      for (final String prefix in _apiKeyPrefixes) {
        if (value.startsWith(prefix) && value.length > prefix.length + 10) {
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

/// Warns when sensitive data is stored in unencrypted storage.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: encrypt_sensitive_storage, secure_storage_required
///
/// Hive and SharedPreferences store data in plain files. Use encrypted
/// storage for tokens, passwords, and personal data.
///
/// **BAD:**
/// ```dart
/// await prefs.setString('auth_token', token);
/// await box.put('password', password);
/// ```
///
/// **GOOD:**
/// ```dart
/// await secureStorage.write(key: 'auth_token', value: token);
/// await encryptedBox.put('password', password);
/// ```
class AvoidIgnoringSslErrorsRule extends SaropaLintRule {
  AvoidIgnoringSslErrorsRule() : super(code: _code);

  /// Ignoring SSL errors enables man-in-the-middle attacks.
  /// Critical security vulnerability.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  List<int> get cweIds => const <int>[295];

  @override
  Set<String> get tags => const {'security'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m5},
    web: <OwaspWeb>{OwaspWeb.a05},
  );

  static const LintCode _code = LintCode(
    'avoid_ignoring_ssl_errors',
    '[avoid_ignoring_ssl_errors] Bypassing or ignoring SSL/TLS certificate errors disables the core security guarantees of HTTPS, allowing man-in-the-middle attackers to intercept, modify, or steal all data sent over the network. This exposes user credentials, tokens, and sensitive personal data to silent compromise, and is a leading cause of real-world security breaches. SSL validation must never be disabled in production code. {v3}',
    correctionMessage:
        'Always validate SSL/TLS certificates in your network stack. Never return true unconditionally or bypass certificate checks, even for testing. Use certificate pinning or trusted certificate authorities for additional security. Audit your codebase for insecure SSL handling and refactor to enforce strict validation. Document secure network practices for your team.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check for badCertificateCallback assignments
    context.addAssignmentExpression((AssignmentExpression node) {
      final Expression leftSide = node.leftHandSide;
      if (leftSide is! PropertyAccess) return;

      final String propertyName = leftSide.propertyName.name;
      if (propertyName != 'badCertificateCallback') return;

      // Check if the right side unconditionally returns true
      final Expression rightSide = node.rightHandSide;
      if (_returnsUnconditionalTrue(rightSide)) {
        reporter.atNode(node);
      }
    });

    // Check for cascade assignments
    context.addCascadeExpression((CascadeExpression node) {
      for (final Expression section in node.cascadeSections) {
        if (section is! AssignmentExpression) continue;

        final Expression leftSide = section.leftHandSide;
        if (leftSide is! PropertyAccess) continue;

        final String propertyName = leftSide.propertyName.name;
        if (propertyName != 'badCertificateCallback') continue;

        final Expression rightSide = section.rightHandSide;
        if (_returnsUnconditionalTrue(rightSide)) {
          reporter.atNode(section);
        }
      }
    });

    // Check for named parameter in constructor calls (e.g., dio)
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;

        // cspell:disable
        final String paramName = arg.name.lexeme.toLowerCase();
        if (paramName != 'onbadcertificate' &&
            paramName != 'badcertificatecallback' &&
            paramName != 'validatecertificate') {
          continue;
        }
        // cspell:enable

        if (_returnsUnconditionalTrue(arg.argumentExpression)) {
          reporter.atNode(arg);
        }
      }
    });
  }

  /// Checks if an expression unconditionally returns true.
  bool _returnsUnconditionalTrue(Expression expr) {
    // Check for: (_, __, ___) => true or (a, b, c) => true
    if (expr is FunctionExpression) {
      final FunctionBody body = expr.body;
      if (body is ExpressionFunctionBody) {
        final Expression bodyExpr = body.expression;
        if (bodyExpr is BooleanLiteral && bodyExpr.value == true) {
          return true;
        }
      }
      // Check block body with just 'return true;'
      if (body is BlockFunctionBody) {
        final NodeList<Statement> statements = body.block.statements;
        final firstStatement = statements.firstOrNull;
        if (statements.length == 1 && firstStatement is ReturnStatement) {
          final Expression? returnExpr = firstStatement.expression;
          if (returnExpr is BooleanLiteral && returnExpr.value == true) {
            return true;
          }
        }
      }
    }
    // Check for: true (as a direct boolean)
    if (expr is BooleanLiteral && expr.value == true) {
      return true;
    }
    return false;
  }
}

/// Warns when HTTP (non-HTTPS) URLs are hardcoded in source code.
///
/// Since: v4.8.2 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: no_http_urls, https_only, insecure_url
///
/// HTTP traffic is unencrypted and vulnerable to interception.
/// Always use HTTPS for network communication.
///
/// **BAD:**
/// ```dart
/// const apiUrl = 'http://api.example.com/v1';
/// final response = await http.get(Uri.parse('http://example.com/data'));
/// ```
///
/// **GOOD:**
/// ```dart
/// const apiUrl = 'https://api.example.com/v1';
/// final response = await http.get(Uri.parse('https://example.com/data'));
///
/// // Safe replacement patterns are allowed:
/// final secureUrl = url.replaceFirst('http://', 'https://');
/// ```
class RequireHttpsOnlyRule extends SaropaLintRule {
  RequireHttpsOnlyRule() : super(code: _code);

  /// HTTP traffic is unencrypted and can be intercepted.
  /// Critical for any network communication.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  List<int> get cweIds => const <int>[319];

  @override
  Set<String> get tags => const {'security'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceWithHttpsFix(context: context),
  ];

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m5},
    web: <OwaspWeb>{OwaspWeb.a05},
  );

  static const LintCode _code = LintCode(
    'require_https_only',
    '[require_https_only] HTTP URL detected in network request. Unencrypted HTTP traffic is vulnerable to interception, modification, and eavesdropping by any attacker on the network path. Sensitive data including credentials, personal information, and session tokens transmitted over HTTP can be silently captured in plaintext. {v4}',
    correctionMessage:
        'Replace http:// with https:// to encrypt all network traffic and prevent man-in-the-middle attacks, data interception, and content tampering.',
    severity: DiagnosticSeverity.ERROR,
  );

  /// Localhost patterns that are safe to use HTTP.
  static const List<String> _allowedHttpPatterns = <String>[
    'http://localhost',
    'http://127.0.0.1',
    'http://10.0.2.2', // Android emulator localhost
    'http://0.0.0.0',
    'http://[::1]', // IPv6 localhost
  ];

  /// Checks if this 'http://' string is part of a safe replacement pattern
  /// like `url.replaceFirst('http://', 'https://')`.
  static bool _isSafeReplacementPattern(SimpleStringLiteral node) {
    final AstNode? parent = node.parent;
    if (parent is! ArgumentList) return false;

    final AstNode? grandparent = parent.parent;
    if (grandparent is! MethodInvocation) return false;

    final String methodName = grandparent.methodName.name;
    if (!const <String>{
      'replaceFirst',
      'replaceAll',
      'replace',
    }.contains(methodName)) {
      return false;
    }

    // Check if first arg is 'http://' and second is 'https://'
    final NodeList<Argument> args = parent.arguments;
    if (args.length < 2) return false;

    final Argument first = args[0];
    final Argument second = args[1];
    if (first is! SimpleStringLiteral || second is! SimpleStringLiteral) {
      return false;
    }

    return first.value == 'http://' && second.value == 'https://';
  }

  /// Returns true when the literal is being used as a search/comparison
  /// pattern rather than as a URL being requested.
  ///
  /// Two shapes are recognized:
  ///
  /// 1. **String-inspection method needles** — first argument to
  ///    `startsWith`, `endsWith`, `contains`, `indexOf`, `lastIndexOf`,
  ///    or `split`. e.g. `url.startsWith('http://')`.
  /// 2. **Equality comparisons** — `==` / `!=` against a string variable.
  ///    e.g. `prefix == 'http://'`.
  ///
  /// Why: in both shapes the literal is being **searched for** or
  /// **compared against**, not requested over the network. Flagging these
  /// forced rule authors and security-detection code (including this very
  /// file's `_isSafeReplacementPattern` body — `first.value == 'http://'`
  /// — and `value.startsWith('http://')` callers in
  /// `lib/src/rules/platforms/ios_ui_security_rules.dart`) to either reach
  /// for `// ignore:` (banned in this repo) or to refactor pattern strings
  /// into constants. Neither addresses the actual MITM risk this rule
  /// targets.
  ///
  /// Scope is intentionally narrow. URL construction (`Uri.parse('http://…')`,
  /// hardcoded HTTP endpoints, arguments to `http.get` / `dio.get`) still
  /// fires because those literals are neither method needles nor `==`
  /// operands.
  static bool _isStringInspectionPattern(SimpleStringLiteral node) {
    final AstNode? parent = node.parent;

    // Shape 1: needle argument to an inspection method.
    if (parent is ArgumentList) {
      final AstNode? grandparent = parent.parent;
      if (grandparent is! MethodInvocation) return false;

      const Set<String> inspectionMethods = <String>{
        'startsWith',
        'endsWith',
        'contains',
        'indexOf',
        'lastIndexOf',
        'split',
      };
      if (!inspectionMethods.contains(grandparent.methodName.name)) {
        return false;
      }

      // The literal must be the first (pattern/needle) argument. Guards
      // against shapes like `text.contains(other, http_literal)` where the
      // literal is not the search pattern.
      final NodeList<Argument> args = parent.arguments;
      return args.isNotEmpty && identical(args.first, node);
    }

    // Shape 2: operand of an equality / inequality comparison. Compare on
    // operator lexeme to avoid pulling in `package:_fe_analyzer_shared` for
    // a TokenType import — only two operators qualify and both are stable
    // single-token punctuation.
    if (parent is BinaryExpression) {
      final String op = parent.operator.lexeme;
      return op == '==' || op == '!=';
    }

    return false;
  }

  /// Returns true when the literal is a prose mention of the `http://`
  /// scheme rather than a URL being requested.
  ///
  /// A real URL goes straight from scheme to host (`http://host[/path]`).
  /// Two shapes are NOT URLs:
  ///
  /// 1. **Bare scheme** — the string is exactly `'http://'`. Common in
  ///    generated localization files and constants used to label the
  ///    scheme, not to request anything.
  /// 2. **Whitespace after the scheme** — `'http:// or https:// only'`,
  ///    `'http:// 또는 https://'`. URLs never contain whitespace between
  ///    `http://` and the host, so this is descriptive text. Common in
  ///    user-facing i18n error messages that name supported schemes
  ///    (e.g. Flutter `app_localizations_*.dart` outputs).
  ///
  /// Why a content check (not a filename check): generated-locale files
  /// are one source of this FP class, but hand-written copy ("Use http://
  /// or https://") and error builders trigger the same pattern. The
  /// whitespace signal catches all of them without depending on filename
  /// conventions and without masking a real hardcoded `http://host`.
  static bool _isHttpSchemeMention(String value) {
    // Bare scheme — a request always has a host after.
    if (value == 'http://') return true;

    // Char immediately after `http://` (index 7) is whitespace.
    if (value.length <= 7) return false;
    final int code = value.codeUnitAt(7);
    // Space, tab, LF, CR. Real URL hosts cannot start with whitespace.
    return code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    checkHttpUrls(context, (AstNode node) => reporter.atNode(node));
  }

  /// Shared detection logic for HTTP URL checking.
  ///
  /// Used by both [RequireHttpsOnlyRule] and [RequireHttpsOnlyTestRule]
  /// to avoid duplicating the detection logic across production and test
  /// rule variants.
  static void checkHttpUrls(
    SaropaContext context,
    void Function(AstNode node) onViolation,
  ) {
    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;

      // Check if it's an HTTP URL
      if (!value.startsWith('http://')) return;

      // Allow localhost for development
      for (final String pattern in _allowedHttpPatterns) {
        if (value.startsWith(pattern)) return;
      }

      // Allow safe http→https replacement patterns
      if (_isSafeReplacementPattern(node)) return;

      // Allow string-inspection patterns (startsWith/contains/etc): the
      // literal is a needle being searched for, not a URL being requested.
      if (_isStringInspectionPattern(node)) return;

      // Allow prose mentions of the http scheme (i18n error messages,
      // bare-scheme constants). A real URL has no whitespace between
      // scheme and host.
      if (_isHttpSchemeMention(value)) return;

      onViolation(node);
    });

    // Also check string interpolations that might construct HTTP URLs
    context.addStringInterpolation((StringInterpolation node) {
      // Get the first element to check for http:// prefix
      final List<InterpolationElement> elements = node.elements;
      final InterpolationElement? first = elements.firstOrNull;
      if (first == null || first is! InterpolationString) return;

      final String value = first.value;
      if (!value.startsWith('http://')) return;

      // Allow localhost
      for (final String pattern in _allowedHttpPatterns) {
        if (value.startsWith(pattern)) return;
      }

      // Allow prose mentions of the http scheme (e.g. `'http:// ${name}'`).
      if (_isHttpSchemeMention(value)) return;

      onViolation(node);
    });
  }
}

/// Detects HTTP URLs in test files at reduced severity.
///
/// Since: v4.8.2 | Updated: v4.13.0 | Rule version: v3
///
/// This is the test-file companion to [RequireHttpsOnlyRule]. The production
/// rule skips test files entirely; this rule covers them at INFO severity
/// so teams can independently disable it without losing production protection.
///
/// **Bad:**
/// ```dart
/// test('parses URL', () {
///   final url = 'http://example.com/path'; // INFO
/// });
/// ```
///
/// **Good:**
/// ```dart
/// test('parses URL', () {
///   final url = 'https://example.com/path';
/// });
/// ```
class RequireHttpsOnlyTestRule extends SaropaLintRule {
  RequireHttpsOnlyTestRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[319];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => const <FileType>{FileType.test};

  static const LintCode _code = LintCode(
    'require_https_only_test',
    '[require_https_only_test] HTTP URL detected in test file. '
        'Consider using HTTPS even in test data. {v3}',
    correctionMessage:
        'Replace http:// with https:// or disable this rule for test files.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _testInfrastructureMethods = <String>{
    'test',
    'testWidgets',
    'expect',
    'group',
    'setUp',
    'setUpAll',
    'tearDown',
    'tearDownAll',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    RequireHttpsOnlyRule.checkHttpUrls(context, (AstNode node) {
      // Skip HTTP URLs inside test infrastructure calls — these are
      // test fixture data, not production URLs. URL utility tests
      // must exercise both HTTP and HTTPS to verify correct behavior.
      if (_isInsideTestCall(node)) return;
      reporter.atNode(node);
    });
  }

  static bool _isInsideTestCall(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodInvocation) {
        final String name = current.methodName.name;
        if (_testInfrastructureMethods.contains(name)) return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when JSON is decoded from untrusted sources without type validation.
///
/// Since: v4.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: unsafe_json_decode, json_injection, untrusted_deserialization
///
/// Deserializing JSON from network responses without type checking can lead
/// to unexpected behavior or security vulnerabilities if the data structure
/// differs from expectations.
///
/// **BAD:**
/// ```dart
/// final data = jsonDecode(response.body);
/// final name = data['name'];  // No type checking!
///
/// // Or with dynamic usage:
/// final Map<String, dynamic> json = jsonDecode(input);
/// executeCommand(json['command']);  // Untrusted command!
/// ```
///
/// **GOOD:**
/// ```dart
/// final Map<String, dynamic> data = jsonDecode(response.body);
/// if (data case {'name': String name, 'age': int age}) {
///   // Type-safe usage
/// }
///
/// // Or with a model class:
/// final user = User.fromJson(jsonDecode(response.body));
/// ```
class AvoidUnsafeDeserializationRule extends SaropaLintRule {
  AvoidUnsafeDeserializationRule() : super(code: _code);

  /// Untrusted deserialization can lead to data integrity issues.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[502];
  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4},
    web: <OwaspWeb>{OwaspWeb.a08},
  );

  static const LintCode _code = LintCode(
    'avoid_unsafe_deserialization',
    '[avoid_unsafe_deserialization] Unvalidated JSON from untrusted sources can crash the app, inject malicious data, or corrupt application state. Attackers can exploit this vulnerability to trigger unexpected behavior, bypass security checks, or cause data loss by crafting malicious payloads. {v4}',
    correctionMessage:
        'Validate JSON structure with pattern matching or deserialize into typed model classes.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _dangerousMethods = <String>{
    'jsondecode',
    'json.decode',
  };

  static const Set<String> _dangerousOperations = <String>{
    'execute',
    'eval',
    'run',
    'command',
    'shell',
    'process',
    'spawn',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name.toLowerCase();

      // cspell:ignore jsondecode
      // Check for jsonDecode
      if (methodName != 'jsondecode' && methodName != 'decode') return;

      // If it's decode, check if target is json
      if (methodName == 'decode') {
        final Expression? target = node.target;
        if (target == null) return;
        final String targetName = target.toSource().toLowerCase();
        if (targetName != 'json') return;
      }

      // Check if the result is used in a dangerous way
      // Look at the parent to see how the result is used
      AstNode? current = node.parent;
      Block? enclosingBlock;

      while (current != null) {
        if (current is Block) {
          enclosingBlock = current;
          break;
        }
        current = current.parent;
      }

      if (enclosingBlock == null) return;

      // Check if there's type validation in the block
      final String blockSource = enclosingBlock.toSource().toLowerCase();

      // cspell:disable
      // Check for pattern matching or type checking
      final bool hasTypeCheck =
          blockSource.contains('case {') ||
          blockSource.contains('is map') ||
          blockSource.contains('is list') ||
          blockSource.contains('.fromjson') ||
          blockSource.contains('.frommap') ||
          blockSource.contains('jsonserializable') ||
          blockSource.contains('freezed');
      // cspell:enable

      if (hasTypeCheck) return;

      // Check for dangerous operations on the decoded data
      final bool hasDangerousOperation = _dangerousOperations.any(
        (op) => blockSource.contains(op),
      );

      // Only flag if there's a dangerous operation without type checking
      if (hasDangerousOperation) {
        reporter.atNode(node);
      }
    });

    // Check for function expression invocations like jsonDecode(...)
    context.addFunctionExpressionInvocation((
      FunctionExpressionInvocation node,
    ) {
      final String funcName = node.function.toSource().toLowerCase();

      if (!_dangerousMethods.any((m) => funcName.contains(m))) return;

      // Find enclosing block
      AstNode? current = node.parent;
      Block? enclosingBlock;

      while (current != null) {
        if (current is Block) {
          enclosingBlock = current;
          break;
        }
        current = current.parent;
      }

      if (enclosingBlock == null) return;

      final String blockSource = enclosingBlock.toSource().toLowerCase();

      // cspell:ignore fromjson frommap
      // Check for type validation
      final bool hasTypeCheck =
          blockSource.contains('case {') ||
          blockSource.contains('is map') ||
          blockSource.contains('is list') ||
          blockSource.contains('.fromjson') ||
          blockSource.contains('.frommap');

      if (hasTypeCheck) return;

      // Check for dangerous operations
      final bool hasDangerousOperation = _dangerousOperations.any(
        (op) => blockSource.contains(op),
      );

      if (hasDangerousOperation) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when user-controlled input is used directly in HTTP requests.
///
/// Since: v4.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: ssrf_prevention, user_url_validation, untrusted_url
///
/// Using user input directly in HTTP client methods enables Server-Side
/// Request Forgery (SSRF) attacks where attackers can probe internal
/// networks or access restricted resources.
///
/// **BAD:**
/// ```dart
/// final url = textController.text;
/// final response = await http.get(Uri.parse(url));
///
/// // Or with user input from text field:
/// void fetchData(String userUrl) async {
///   final data = await dio.get(userUrl);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// final userInput = textController.text;
/// final uri = Uri.parse(userInput);
///
/// // Validate scheme and host
/// if (uri.scheme != 'https' || !allowedHosts.contains(uri.host)) {
///   throw SecurityException('Invalid URL');
/// }
/// final response = await http.get(uri);
///
/// // Or use an allowlist:
/// if (!trustedDomains.any((d) => userUrl.contains(d))) {
///   throw SecurityException('Untrusted domain');
/// }
/// ```
class AvoidUserControlledUrlsRule extends SaropaLintRule {
  AvoidUserControlledUrlsRule() : super(code: _code);

  /// SSRF can expose internal services and data.
  /// Critical vulnerability in server-facing applications.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  List<int> get cweIds => const <int>[601];
  @override
  RuleCost get cost => RuleCost.high;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m4},
    web: <OwaspWeb>{OwaspWeb.a10},
  );

  static const LintCode _code = LintCode(
    'avoid_user_controlled_urls',
    '[avoid_user_controlled_urls] Allowing user-controlled URLs to be loaded without validation exposes your app to security vulnerabilities such as phishing, open redirects, and malicious content injection. This can compromise user data and app integrity. Always validate and sanitize URLs before loading or displaying them. See https://owasp.org/www-community/attacks/Unvalidated_Redirects_and_Forwards_Cheat_Sheet and https://pub.dev/packages/webview_flutter#security-considerations. {v3}',
    correctionMessage:
        'Implement strict validation and sanitization of all user-provided URLs to prevent security breaches and protect users from malicious content. See https://owasp.org/www-community/attacks/Unvalidated_Redirects_and_Forwards_Cheat_Sheet and https://pub.dev/packages/webview_flutter#security-considerations.',
    severity: DiagnosticSeverity.WARNING,
  );

  // cspell:disable
  /// Patterns indicating user input sources.
  static const Set<String> _userInputPatterns = <String>{
    'textcontroller',
    'controller.text',
    'textfield',
    'userinput',
    'user_input',
    'forminput',
    'form_input',
    'inputtext',
    'input_text',
    'urlfield',
    'url_field',
    'urlcontroller',
    'url_controller',
  };
  // cspell:enable

  /// HTTP methods that make requests.
  static const Set<String> _httpMethods = <String>{
    'get',
    'post',
    'put',
    'delete',
    'patch',
    'head',
    'request',
    'fetch',
    'send',
    'download',
    'upload',
  };

  static final List<RegExp> _httpClientTargetPatterns = [
    RegExp(r'\bhttp\b'),
    RegExp(r'\bdio\b'),
    RegExp(r'\bclient\b'),
    RegExp(r'\bapi\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name.toLowerCase();

      // Check if this is an HTTP method
      if (!_httpMethods.contains(methodName)) return;

      // Check if target looks like an HTTP client
      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource().toLowerCase();
      final bool isHttpClient = _httpClientTargetPatterns.any(
        (p) => p.hasMatch(targetSource),
      );

      if (!isHttpClient) return;

      // Check arguments for user-controlled input
      for (final Argument arg in node.argumentList.arguments) {
        final String argSource = arg.toSource().toLowerCase();

        // Check for user input patterns
        final bool isUserControlled = _userInputPatterns.any(
          (p) => argSource.contains(p),
        );

        if (!isUserControlled) continue;

        // Check if there's validation in the enclosing block
        AstNode? current = node.parent;
        Block? enclosingBlock;

        while (current != null) {
          if (current is Block) {
            enclosingBlock = current;
            break;
          }
          current = current.parent;
        }

        if (enclosingBlock != null) {
          final String blockSource = enclosingBlock.toSource().toLowerCase();

          // cspell:ignore allowedhost trusteddom
          // Check for URL validation patterns. `validate`/`sanitize`/`allow`
          // are added so a named validation helper invoked in the same block
          // (`final safe = validateUrl(controller.text);`) counts as
          // validation. Without it, any code that factors validation into a
          // helper rather than inlining a `.scheme`/`.host` check is a false
          // positive. This only widens the exemption (suppresses reports), so
          // it cannot introduce new false positives.
          final bool hasValidation =
              blockSource.contains('.scheme') ||
              blockSource.contains('.host') ||
              blockSource.contains('allowlist') ||
              blockSource.contains('whitelist') ||
              blockSource.contains('allowedhost') ||
              blockSource.contains('allowed_host') ||
              blockSource.contains('trusteddom') ||
              blockSource.contains('trusted_dom') ||
              blockSource.contains('validate') ||
              blockSource.contains('sanitize') ||
              blockSource.contains('allow');

          if (hasValidation) continue;
        }

        reporter.atNode(arg);
      }
    });

    // Check for Uri.parse with user input passed to HTTP methods
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Uri') return;

      // Check if any argument contains user input patterns
      for (final Argument arg in node.argumentList.arguments) {
        final String argSource = arg.toSource().toLowerCase();

        final bool isUserControlled = _userInputPatterns.any(
          (p) => argSource.contains(p),
        );

        if (!isUserControlled) continue;

        // Find where this Uri is used
        AstNode? current = node.parent;
        while (current != null) {
          if (current is MethodInvocation) {
            final String methodName = current.methodName.name.toLowerCase();
            if (_httpMethods.contains(methodName)) {
              // Check for validation in enclosing block
              AstNode? blockSearch = current.parent;
              Block? enclosingBlock;

              while (blockSearch != null) {
                if (blockSearch is Block) {
                  enclosingBlock = blockSearch;
                  break;
                }
                blockSearch = blockSearch.parent;
              }

              if (enclosingBlock != null) {
                final String blockSource = enclosingBlock
                    .toSource()
                    .toLowerCase();
                // Mirror the helper-aware validation check used in the HTTP
                // method branch above: a named validation helper in the same
                // block counts, so factored-out validation is not a false
                // positive. Widening the exemption only suppresses reports.
                final bool hasValidation =
                    blockSource.contains('.scheme') ||
                    blockSource.contains('.host') ||
                    blockSource.contains('allowlist') ||
                    blockSource.contains('whitelist') ||
                    blockSource.contains('validate') ||
                    blockSource.contains('sanitize') ||
                    blockSource.contains('allow');

                if (!hasValidation) {
                  reporter.atNode(arg);
                }
              }
              break;
            }
          }
          current = current.parent;
        }
      }
    });
  }
}

/// Warns when catch blocks silently swallow exceptions without logging.
///
/// Since: v4.0.0 | Updated: v17.14.0 | Rule version: v3
///
/// Alias: silent_catch, empty_catch_logging, exception_swallowing
///
/// Catch blocks that neither log the exception nor rethrow it hide errors
/// and make debugging impossible. Security-relevant exceptions may go
/// unnoticed, violating OWASP logging requirements.
///
/// A catch on a NARROW type (`FormatException`, `TimeoutException`,
/// `StateError`, ...) that answers with `return`/`continue`/`break` and calls
/// nothing else is exempt: naming one specific failure is the
/// acknowledgement. Broad types (`Object`, `dynamic`, `Error`, `Exception`
/// and the IO/network families `IOException`, `SocketException`,
/// `HandshakeException`, `HttpException`, `TlsException`, `OSError`,
/// `FileSystemException`, ...) are still reported, as are narrow catches
/// whose body calls an unrelated method alongside the control flow.
///
/// **BAD:**
/// ```dart
/// try {
///   await authenticate(user);
/// } catch (e) {
///   // Silent catch - security failure goes unlogged
/// }
///
/// try {
///   await processPayment();
/// } catch (e) {
///   showError('Payment failed');  // No logging!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// try {
///   await authenticate(user);
/// } catch (e, stackTrace) {
///   logger.error('Authentication failed', error: e, stackTrace: stackTrace);
///   rethrow;
/// }
///
/// try {
///   await processPayment();
/// } catch (e, stackTrace) {
///   log.severe('Payment processing failed: $e');
///   analytics.trackError(e, stackTrace);
///   showError('Payment failed');
/// }
/// ```
class RequireCatchLoggingRule extends SaropaLintRule {
  RequireCatchLoggingRule() : super(code: _code);

  /// Silent exception swallowing hides security-relevant errors.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  List<int> get cweIds => const <int>[703];

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m8},
    web: <OwaspWeb>{OwaspWeb.a09},
  );

  static const LintCode _code = LintCode(
    'require_catch_logging',
    '[require_catch_logging] Catch block swallows the exception without logging or rethrowing. Security-relevant errors such as authentication failures, permission violations, and data corruption go completely undetected. This prevents incident response, makes debugging production issues impossible, and hides potential attack activity. {v3}',
    correctionMessage:
        'Log the exception with a structured logger (e.g., logger.error(message, error, stackTrace)) or rethrow to ensure errors are visible for debugging and monitoring.',
    severity: DiagnosticSeverity.WARNING,
  );

  // cspell:disable
  /// Patterns that indicate logging is present.
  static const Set<String> _loggingPatterns = <String>{
    'log',
    'logger',
    'print',
    'debugprint',
    'developer.log',
    'console',
    'error',
    'warning',
    'severe',
    'info',
    'debug',
    'trace',
    'analytics',
    'crashlytics',
    'sentry',
    'bugsnag',
    'firebase',
    'recordError',
    'record_error',
    'reporterror',
    'report_error',
    'stderr',
  };
  // cspell:enable

  static final List<RegExp> _loggingBodyPatterns = [
    for (final s in _loggingPatterns) RegExp(RegExp.escape(s)),
  ];

  /// Patterns that indicate the exception is being handled (rethrow/throw).
  static final List<RegExp> _rethrowBodyPatterns = [
    RegExp(r'\brethrow\b'),
    RegExp(r'\bthrow\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCatchClause((CatchClause node) {
      final Block body = node.body;

      // Empty catch blocks are always bad — nothing handles the error.
      if (body.statements.isEmpty) {
        reporter.atNode(node);
        return;
      }

      // A typed catch whose sibling catch in the same try logs (or
      // rethrows) is control flow for an expected case; the sibling
      // already reports every unexpected error.
      if (node.exceptionType != null && _siblingCatchLogs(node)) return;

      final String bodySource = body.toSource().toLowerCase();

      // Check for logging via known method/receiver names.
      final bool hasLogging = _loggingBodyPatterns.any(
        (p) => p.hasMatch(bodySource),
      );

      if (hasLogging) return;

      // Check for rethrow/throw — the exception is being propagated.
      final bool hasRethrow = _rethrowBodyPatterns.any(
        (p) => p.hasMatch(bodySource),
      );

      if (hasRethrow) return;

      // A lone `return Foo(...)` maps the failure to a typed result (e.g.
      // `return const DecryptResult(DecryptStatus.authFailed)`). The caller
      // receives the failure as data, so nothing is swallowed. Literals
      // (`null`, `false`, `[]`) are not constructor calls and stay flagged.
      if (body.statements.length == 1) {
        final Statement only = body.statements.first;
        if (only is ReturnStatement &&
            only.expression is InstanceCreationExpression) {
          return;
        }
      }

      // A NARROW typed catch (`on FormatException { return s; }`) that
      // answers with control flow is an expected-failure fallback: naming a
      // specific type is itself the acknowledgement, so it does not need an
      // exception variable. Without this, the C1 usage check below flagged
      // every parameterless typed fallback (the `tryParse`-style idiom).
      // Broad types (`Object`, `dynamic`, `Error`) and untyped catches are
      // excluded so `on Object { return null; }` and `catch (e) { return
      // null; }` still report.
      // The body must also be free of side-effect calls: `on X { audit.skip();
      // return null; }` is a swallow dressed up with a call that is not a
      // logger, so only assignments/counters may accompany the control flow.
      if (_isNarrowTypedCatch(node) &&
          catchHandlesViaControlFlow(body) &&
          _hasNoSideEffectCalls(body)) {
        return;
      }

      // Check if the exception variable is actually used in the body.
      // This MUST come BEFORE the control-flow check (C1 fix): a catch
      // like `catch (e) { return null; }` where `e` is never referenced
      // is silently discarding the exception — the exact pattern this
      // rule exists to catch. The return/continue/break exemption only
      // applies when the exception IS used (e.g. passed to a handler,
      // logged to a custom sink, or inspected for type).
      final CatchClauseParameter? exceptionParam = node.exceptionParameter;
      final bool exceptionUsed = _isExceptionUsedMeaningfully(
        body,
        bodySource,
        exceptionParam,
      );

      // Control-flow handling (return/continue/break) is only a valid
      // exemption when the exception variable is actually referenced —
      // otherwise the exception is silently dropped even though the code
      // path changes. (C1 fix: moved after exception-usage check.)
      if (exceptionUsed && catchHandlesViaControlFlow(body)) {
        return;
      }

      // Exception passed to a non-trivial function call counts as handled
      // (custom logger, error sink, etc.) — skip reporting.
      if (exceptionUsed) return;

      reporter.atNode(node);
    });
  }

  /// Catch types too broad to count as an acknowledgement of one expected
  /// failure. `Exception` and the network/IO families (login, HTTP, socket,
  /// TLS, file system) cover many unrelated failures, several of them
  /// security-relevant (certificate rejection, connection reset by an
  /// attacker), so a silent fallback on them is a swallow, not control flow.
  static const Set<String> _broadCatchTypeNames = <String>{
    'Object',
    'dynamic',
    'Error',
    'Exception',
    'IOException',
    'SocketException',
    'HandshakeException',
    'HttpException',
    'TlsException',
    'CertificateException',
    'OSError',
    'FileSystemException',
    'WebSocketException',
    'ProcessException',
  };

  /// True when no statement in [body] other than a top-level
  /// `return`/`continue`/`break` contains a call anywhere in its subtree.
  ///
  /// Keeps the narrow-type exemption from being dodged by padding the body
  /// with an unrelated call that merely lacks a log-like name. The check is
  /// deep on purpose: `final x = audit();`, `if (c) { audit(); }` and
  /// `s = audit();` all call something even though none is a top-level
  /// expression statement. Plain assignments of non-call values and
  /// increments contain no call and stay allowed. The expression of a
  /// top-level control-flow statement is not inspected, so
  /// `return int.tryParse(s) ?? 0;` remains exempt.
  bool _hasNoSideEffectCalls(Block body) {
    final _CallFinder finder = _CallFinder();
    for (final Statement stmt in body.statements) {
      // The returned value is the fallback answer, not a side effect.
      if (stmt is ReturnStatement ||
          stmt is ContinueStatement ||
          stmt is BreakStatement) {
        continue;
      }
      stmt.accept(finder);
      if (finder.found) return false;
    }
    return true;
  }

  /// True when [node] has an `on <Type>` clause naming a type narrower than
  /// the catch-all and broad network/IO types in [_broadCatchTypeNames].
  ///
  /// Checks the resolved type when available and falls back to the written
  /// name, because the syntactic scan pass has no type information (and an
  /// alias such as `typedef Any = Object` only resolves with types).
  bool _isNarrowTypedCatch(CatchClause node) {
    final TypeAnnotation? typeNode = node.exceptionType;
    if (typeNode == null) return false;

    final DartType? type = typeNode.type;
    if (type != null) {
      if (type is DynamicType || type.isDartCoreObject) return false;
      // Only the SDK types in [_broadCatchTypeNames] are treated as broad.
      // A user-defined type that happens to be named `Error` or `Exception`
      // is declared outside the SDK, so it stays narrow. Subclasses such as
      // `NoSuchMethodError` have a different name and also stay narrow.
      if (type is InterfaceType &&
          _broadCatchTypeNames.contains(type.element.name) &&
          (type.element.library.isInSdk)) {
        return false;
      }
      return true;
    }

    if (typeNode is NamedType) {
      return !_broadCatchTypeNames.contains(typeNode.name.lexeme);
    }
    return true;
  }

  /// True when another catch clause of the same `try` logs or rethrows.
  bool _siblingCatchLogs(CatchClause node) {
    final AstNode? parent = node.parent;
    if (parent is! TryStatement) return false;
    for (final CatchClause other in parent.catchClauses) {
      if (identical(other, node)) continue;
      final String src = other.body.toSource().toLowerCase();
      if (_loggingBodyPatterns.any((p) => p.hasMatch(src)) ||
          _rethrowBodyPatterns.any((p) => p.hasMatch(src))) {
        return true;
      }
    }
    return false;
  }

  /// Returns true when the exception variable is referenced in a meaningful
  /// way — passed to a function, used in a method chain beyond `.toString()`
  /// or `.message`, etc. Returns false for unnamed exceptions, wildcard
  /// `_` names, and bodies that only do basic property access on the
  /// exception without forwarding it.
  bool _isExceptionUsedMeaningfully(
    Block body,
    String bodySource,
    CatchClauseParameter? exceptionParam,
  ) {
    if (exceptionParam == null) return false;

    final String exceptionName = exceptionParam.name.lexeme;

    // Wildcard `_` / `__` is Dart's deliberate discard marker — cannot
    // be referenced, so never counts as "used".
    if (RegExp(r'^_+$').hasMatch(exceptionName)) return false;

    // Check whether the exception name appears in the body source at all.
    final String exLower = exceptionName.toLowerCase();
    if (!RegExp(RegExp.escape(exLower)).hasMatch(bodySource)) return false;

    // Exception IS referenced — but only count it as meaningful if it's
    // more than just assignment or basic property access (.toString(),
    // .message). Passing to a function = custom logging = handled.
    return !_isOnlyAssignmentOrPropertyAccess(body, exceptionName);
  }

  /// Checks if the exception is only used in assignments or property access
  /// (which doesn't count as proper error handling).
  bool _isOnlyAssignmentOrPropertyAccess(Block body, String exceptionName) {
    final String source = body.toSource();

    // Common patterns that are NOT proper handling:
    // - e.toString()
    // - e.message
    // - final msg = e.toString();

    // If there's a method call that's not just toString/message, consider it handled
    final RegExp methodCallPattern = RegExp(
      r'\b' + RegExp.escape(exceptionName) + r'\.\w+\(',
      caseSensitive: false,
    );

    if (methodCallPattern.hasMatch(source)) {
      // Check if it's just toString or message
      final String lowerSource = source.toLowerCase();
      final bool isOnlyBasicMethods =
          lowerSource.contains('$exceptionName.tostring()'.toLowerCase()) ||
          lowerSource.contains('$exceptionName.message'.toLowerCase());

      if (!isOnlyBasicMethods) {
        return false; // Passed to a method, consider it handled
      }
    }

    // Check if exception is passed as argument to a function
    final RegExp funcArgPattern = RegExp(
      r'\w+\([^)]*\b' + RegExp.escape(exceptionName) + r'\b',
      caseSensitive: false,
    );

    if (funcArgPattern.hasMatch(source)) {
      return false; // Passed to a function, consider it handled
    }

    return true;
  }
}

// =============================================================================
// avoid_stack_trace_in_production
// =============================================================================

/// Stack traces must not reach user-visible output.
///
/// Rule version: v2
///
/// `dart:developer`'s `log()` is exempt. With type resolution the exemption
/// follows the called element; without it (the default scan) it follows the
/// file's imports and declarations.
///
/// **BAD:**
/// ```dart
/// print(stackTrace);
/// ```
///
/// **GOOD:**
/// ```dart
/// import 'dart:developer' as developer;
///
/// developer.log('Failed', error: e, stackTrace: stackTrace);
/// ```
class AvoidStackTraceInProductionRule extends SaropaLintRule {
  AvoidStackTraceInProductionRule() : super(code: _code);

  /// Stack trace leaks expose internal architecture to attackers.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  List<int> get cweIds => const <int>[209];

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_stack_trace_in_production',
    '[avoid_stack_trace_in_production] Stack trace exposed to user-visible '
        'output. Stack traces contain internal class names, file paths, '
        'package versions, and line numbers that leak implementation details '
        'to users and potential attackers. This violates OWASP M10 '
        '(Extraneous Functionality) and aids in crafting targeted exploits '
        'against your application architecture. {v2}',
    correctionMessage:
        'Send stack traces to a crash reporter (Crashlytics, Sentry) '
        'instead of displaying them. Guard debug output with kDebugMode.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  OwaspMapping get owasp =>
      const OwaspMapping(mobile: <OwaspMobile>{OwaspMobile.m10});

  static const Set<String> _outputMethods = <String>{
    'print',
    'debugPrint',
    'log',
  };

  static final List<RegExp> _stackTraceArgPatterns = [
    RegExp(r'\bstacktrace\b'),
    RegExp(r'\bstack_trace\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // CLI tools and analyzer plugins are developer diagnostics — stack
    // traces in their output are expected, not a security leak.
    if (ProjectContext.isCliOrToolPackage(context.filePath)) return;

    // A mixed package (e.g. a Flutter app that also ships `bin/` or
    // `tool/` scripts) isn't itself a CLI package, but files under
    // those directories still run on the VM only, never in front of an
    // end user — so the leak this rule guards against can't happen there.
    if (context.isCliBinScript || context.isCliToolScript) return;

    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_outputMethods.contains(methodName)) return;

      // dart:developer's log() is a structured-diagnostics API meant to
      // carry arbitrary data (including stack traces) to IDE/DevTools
      // consoles — it never renders to end-user-visible UI, so it isn't
      // the "user-visible output" leak this rule targets. A same-named
      // local `log()` (e.g. a custom logger) still falls through and is
      // checked normally.
      if (methodName == 'log' && _isDartDeveloperLog(node)) return;

      // Check if any argument references a stack trace
      if (!_hasStackTraceArg(node.argumentList)) return;

      // Suppress if inside kDebugMode guard
      if (_isInsideDebugGuard(node)) return;

      reporter.atNode(node);
    });

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? typeName = node.constructorName.type.element?.name;
      if (typeName != 'Text' &&
          typeName != 'SelectableText' &&
          typeName != 'RichText') {
        return;
      }

      // Check if first argument references a stack trace
      if (!_hasStackTraceArg(node.argumentList)) return;

      // Suppress if inside kDebugMode guard
      if (_isInsideDebugGuard(node)) return;

      reporter.atNode(node);
    });
  }

  /// Whether [node], a call named `log`, targets `dart:developer`.
  ///
  /// A resolved element is authoritative. Unresolved passes have none, which
  /// previously dropped the exemption and reported every `stackTrace:`
  /// argument, so the binding is then read from the file's syntax instead.
  bool _isDartDeveloperLog(MethodInvocation node) {
    final Element? element = node.methodName.element;
    if (element == null) return isSyntacticDartDeveloperLog(node);
    return element.library?.uri.toString() == 'dart:developer';
  }

  bool _hasStackTraceArg(ArgumentList argList) {
    for (final Argument arg in argList.arguments) {
      // Prefer type-based detection when type info is available
      final String typeName =
          arg.argumentExpression.staticType?.element?.name ?? '';
      if (typeName == 'StackTrace') return true;

      // Fall back to source-text heuristic for interpolations and .toString()
      final String argSource = arg.toSource().toLowerCase();
      if (_stackTraceArgPatterns.any((p) => p.hasMatch(argSource))) {
        return true;
      }
    }
    return false;
  }

  bool _isInsideDebugGuard(AstNode targetNode) {
    AstNode? current = targetNode.parent;
    while (current != null) {
      if (current is IfStatement) {
        if (_guaranteesDebug(current.expression, depth: 0)) {
          // Only suppress if node is in the then-branch, not the else-branch
          if (_isDescendantOf(targetNode, current.thenStatement)) {
            return true;
          }
        }
      }
      if (current is FunctionBody) break;
      current = current.parent;
    }
    return false;
  }

  /// Maximum indirection hops (a local variable to its initializer, or a
  /// zero-arg local function/method call to its body) the guard detector
  /// follows before giving up. Keeps the check cheap and bounds recursion
  /// on self-referential or mutually-recursive helpers. Unwrapping `!`,
  /// `&&`/`||`, and parentheses does NOT spend depth — only substituting
  /// an identifier/call for what it resolves to does.
  static const int _maxGuardIndirectionDepth = 3;

  /// True when [condition] being TRUE proves the code is running in a
  /// debug/non-production context — i.e. it is a sound guard for the
  /// `then` branch of the `if` that holds it.
  ///
  /// `&&` and `||` are NOT interchangeable here: one guaranteed operand of
  /// an `&&` guards the whole condition, but `if (verbose || isDebug())`
  /// still runs the branch outside debug whenever `verbose` is true, so
  /// EVERY operand of an `||` must guarantee it. `!X` guarantees debug
  /// exactly when being in PRODUCTION would force `X` true — see
  /// [_impliedByProduction], this predicate's dual. Only `!`, `&&`, `||`,
  /// and parentheses are recursed into; any other shape (`==`, `is`, a
  /// ternary) is not modeled and is conservatively NOT treated as a
  /// guard, so the rule stays reported rather than risk silencing a real
  /// leak. Indirection through a local `bool` variable or a zero-arg
  /// local function/method call is followed (same predicate applied to
  /// whatever it resolves to) up to [_maxGuardIndirectionDepth] hops.
  bool _guaranteesDebug(Expression condition, {required int depth}) {
    if (condition is ParenthesizedExpression) {
      return _guaranteesDebug(condition.expression, depth: depth);
    }
    if (condition is PrefixExpression && condition.operator.lexeme == '!') {
      return _impliedByProduction(condition.operand, depth: depth);
    }
    if (condition is BinaryExpression) {
      final String operator = condition.operator.lexeme;
      if (operator == '&&') {
        return _guaranteesDebug(condition.leftOperand, depth: depth) ||
            _guaranteesDebug(condition.rightOperand, depth: depth);
      }
      if (operator == '||') {
        return _guaranteesDebug(condition.leftOperand, depth: depth) &&
            _guaranteesDebug(condition.rightOperand, depth: depth);
      }
      // `<flag> == true` / `<flag> != false` behave like `<flag>`;
      // `<flag> == false` / `<flag> != true` behave like `!<flag>`. Any
      // other `==`/`!=`/other binary operator is not modeled.
      final (Expression atom, bool positive)? comparison = _flagComparison(
        condition,
      );
      if (comparison == null) return false;
      return comparison.$2
          ? _guaranteesDebug(comparison.$1, depth: depth)
          : _impliedByProduction(comparison.$1, depth: depth);
    }

    if (_isDebugAtom(condition)) return true;
    if (depth >= _maxGuardIndirectionDepth) return false;
    final Expression? resolved = _resolveIndirection(condition);
    return resolved != null && _guaranteesDebug(resolved, depth: depth + 1);
  }

  /// True when being in PRODUCTION forces [expression] to be TRUE — the
  /// dual of [_guaranteesDebug]. The two recurse into each other through
  /// `!`, and `&&`/`||` swap roles between them, which is what makes the
  /// `||` and negation cases in [_guaranteesDebug] sound.
  bool _impliedByProduction(Expression expression, {required int depth}) {
    if (expression is ParenthesizedExpression) {
      return _impliedByProduction(expression.expression, depth: depth);
    }
    if (expression is PrefixExpression && expression.operator.lexeme == '!') {
      return _guaranteesDebug(expression.operand, depth: depth);
    }
    if (expression is BinaryExpression) {
      final String operator = expression.operator.lexeme;
      if (operator == '&&') {
        return _impliedByProduction(expression.leftOperand, depth: depth) &&
            _impliedByProduction(expression.rightOperand, depth: depth);
      }
      if (operator == '||') {
        return _impliedByProduction(expression.leftOperand, depth: depth) ||
            _impliedByProduction(expression.rightOperand, depth: depth);
      }
      final (Expression atom, bool positive)? comparison = _flagComparison(
        expression,
      );
      if (comparison == null) return false;
      return comparison.$2
          ? _impliedByProduction(comparison.$1, depth: depth)
          : _guaranteesDebug(comparison.$1, depth: depth);
    }

    if (_isProductionAtom(expression)) return true;
    if (depth >= _maxGuardIndirectionDepth) return false;
    final Expression? resolved = _resolveIndirection(expression);
    return resolved != null && _impliedByProduction(resolved, depth: depth + 1);
  }

  /// For `<flag> == true`, `<flag> == false`, `<flag> != true`, or
  /// `<flag> != false` (the boolean literal on either side), returns the
  /// non-literal operand plus whether the whole comparison is equivalent
  /// to that operand UN-negated (`true`) or negated (`false`) — e.g.
  /// `kReleaseMode == false` returns `(kReleaseMode, false)`, the same
  /// shape `!kReleaseMode` would produce. Returns null for anything else
  /// (neither operand a bool literal, or both are).
  (Expression, bool)? _flagComparison(BinaryExpression expr) {
    final String operator = expr.operator.lexeme;
    if (operator != '==' && operator != '!=') return null;
    bool? asBoolLiteral(Expression e) => e is BooleanLiteral ? e.value : null;
    final bool? leftValue = asBoolLiteral(expr.leftOperand);
    final bool? rightValue = asBoolLiteral(expr.rightOperand);
    final Expression atom;
    final bool literalValue;
    if (leftValue != null && rightValue == null) {
      atom = expr.rightOperand;
      literalValue = leftValue;
    } else if (rightValue != null && leftValue == null) {
      atom = expr.leftOperand;
      literalValue = rightValue;
    } else {
      return null; // neither operand, or both operands, are bool literals.
    }
    final bool positive = (operator == '==') == literalValue;
    return (atom, positive);
  }

  /// True when TRUE-valued [atom] is, on its own (never as part of a
  /// larger compound expression — callers only reach here after `!`,
  /// `&&`, `||`, `==`/`!=` with a bool literal, and parentheses have
  /// already been unwrapped), a reference to `kDebugMode` or
  /// `kProfileMode` — never a substring match against unrelated text.
  bool _isDebugAtom(Expression atom) {
    return _isBuildModeConstant(atom, 'kDebugMode') ||
        _isBuildModeConstant(atom, 'kProfileMode');
  }

  /// True when TRUE-valued [atom] is, on its own, a reference to
  /// `kReleaseMode`, or exactly `bool.fromEnvironment('dart.vm.product')`
  /// (the Dart-VM-native equivalent, used unnegated, for non-Flutter
  /// `dart:` packages that can't depend on
  /// `package:flutter/foundation.dart`) — a recognized "we are in
  /// production" signal.
  bool _isProductionAtom(Expression atom) {
    return _isBuildModeConstant(atom, 'kReleaseMode') ||
        _isDartVmProductCheck(atom);
  }

  /// True when [atom] is exactly a bare `SimpleIdentifier` or
  /// namespace-qualified `PrefixedIdentifier` (`foundation.kDebugMode`)
  /// named [name].
  ///
  /// When it resolves to a real Flutter symbol, it must be declared under
  /// `foundation` — either the `package:flutter/foundation.dart` barrel
  /// itself, or `package:flutter/src/foundation/...`, which is where
  /// `kDebugMode`/`kProfileMode`/`kReleaseMode` are actually DECLARED
  /// (`constants.dart`). `element.library.uri` reports the DECLARING
  /// library, not the importing/re-exporting one — checking only
  /// `foundation.dart` rejected every real `import
  /// 'package:flutter/foundation.dart'; if (kDebugMode) ...`, the
  /// canonical guard in every Flutter app, since `kDebugMode`'s element
  /// always resolves to `src/foundation/constants.dart`, never to the
  /// `foundation.dart` barrel that merely re-exports it.
  ///
  /// When it resolves to something else entirely (not a `package:flutter`
  /// symbol at all), only a top-level `const` is accepted — not a mutable
  /// field of the same name (e.g. `static bool kDebugMode = ...;`), which
  /// isn't a build-mode guard no matter what it's called. This also
  /// covers this package's own non-Flutter example fixtures and
  /// resolved-rule-harness tests, which mock these constants locally as
  /// top-level `const`s (since that package can't depend on Flutter).
  ///
  /// When it doesn't resolve at all, the name alone is enough — the same
  /// conservative-but-usable stance the rest of this detector already
  /// takes for unresolved types.
  bool _isBuildModeConstant(Expression atom, String name) {
    final SimpleIdentifier? identifier = switch (atom) {
      SimpleIdentifier() => atom,
      PrefixedIdentifier() => atom.identifier,
      _ => null,
    };
    if (identifier == null || identifier.name != name) return false;
    final Element? element = identifier.element;
    if (element == null) return true;

    final String? libraryUri = element.library?.uri.toString();
    if (libraryUri != null && libraryUri.startsWith('package:flutter/')) {
      return libraryUri == 'package:flutter/foundation.dart' ||
          libraryUri.startsWith('package:flutter/src/foundation/');
    }

    // Unwraps a synthetic variable-induced accessor to the real
    // top-level variable it stands for — same pattern used elsewhere in
    // this package (see mutable_tearoff_rules.dart's _isMutableReceiver)
    // — so `isConst` reflects the actual declaration.
    PropertyInducingElement? variable;
    if (element is TopLevelVariableElement) {
      variable = element;
    } else if (element is PropertyAccessorElement && element.isOriginVariable) {
      variable = element.variable;
    }
    return variable != null && variable.isConst;
  }

  /// True when [atom] is exactly `bool.fromEnvironment('dart.vm.product')`.
  /// `bool.fromEnvironment` is a `const factory` constructor of SDK
  /// `bool` (not a static method), so the analyzer parses a call to it as
  /// an [InstanceCreationExpression] — `bool` the named type,
  /// `fromEnvironment` the named constructor — not a `MethodInvocation`.
  /// Matches when the sole positional argument is the string literal
  /// `'dart.vm.product'`, optionally followed by the SDK constructor's
  /// own `defaultValue:` named argument. Anything else — a different
  /// environment key, a non-literal key, extra positional arguments — is
  /// NOT matched: unlike the old substring check, this requires the exact
  /// call shape, so wrapping it in an unrelated call (`hide(kDebugMode)`)
  /// or checking a different key no longer slips through.
  bool _isDartVmProductCheck(Expression atom) {
    if (atom is! InstanceCreationExpression) return false;
    final ConstructorName ctor = atom.constructorName;
    if (ctor.type.name.lexeme != 'bool') return false;
    if (ctor.name?.name != 'fromEnvironment') return false;
    final List<Argument> args = atom.argumentList.arguments;
    if (args.isEmpty) return false;
    final Argument first = args.first;
    if (first is! SimpleStringLiteral || first.value != 'dart.vm.product') {
      return false;
    }
    for (int i = 1; i < args.length; i++) {
      final Argument extra = args[i];
      if (extra is! NamedArgument || extra.name.lexeme != 'defaultValue') {
        return false;
      }
    }
    return true;
  }

  /// Resolves an identifier or zero-arg local call to the single
  /// expression it stands for — a local `bool` variable's initializer, or
  /// a zero-arg local function/method's body expression — so the SAME
  /// predicate ([_guaranteesDebug] or [_impliedByProduction]) can be
  /// re-applied to it. Returns null for anything it can't resolve.
  Expression? _resolveIndirection(Expression expression) {
    if (expression is SimpleIdentifier) {
      return _resolveIdentifierToInitializer(expression);
    }
    if (expression is MethodInvocation && expression.target == null) {
      return _resolveCallToBodyExpression(expression);
    }
    return null;
  }

  /// Resolves [id] to the initializer of its variable declaration, if
  /// it's a `final`/`const` local declared in an enclosing block — see
  /// [_findLocalDeclaration].
  Expression? _resolveIdentifierToInitializer(SimpleIdentifier id) {
    final Element? element = id.element;
    if (element == null) return null;
    return _findLocalDeclaration(id, element)?.initializer;
  }

  /// Finds the local `VariableDeclaration` for [element] — searching
  /// statements in the block enclosing [context] and, failing that, each
  /// enclosing block in turn — but ONLY a `final`/`const` declaration.
  /// A plain `var`/typed mutable local is never traced through, even when
  /// no reassignment is textually visible between the declaration and the
  /// use: a reassignment can be reached through a loop body that runs
  /// before the use on a later iteration (`var t = ...; for (...) { if
  /// (t) print(s); t = x; }`), a callback, or any other control-flow
  /// shape a purely offset-window text scan can't see. Trusting a mutable
  /// local's initializer risks exactly the stale-value false negative
  /// this rule exists to prevent — a real production leak going
  /// unreported — so it's simplest and soundest to never trust one,
  /// mirroring `AvoidCaseSensitivePathComparisonRule._findLocalDeclaration`
  /// (windows_rules.dart), which takes the same final/const-only stance.
  VariableDeclaration? _findLocalDeclaration(AstNode context, Element element) {
    Block? block = context.thisOrAncestorOfType<Block>();
    int hops = 0;
    while (block != null && hops < 50) {
      for (final Statement statement in block.statements) {
        if (statement is! VariableDeclarationStatement) continue;
        if (!statement.variables.isFinal && !statement.variables.isConst) {
          continue;
        }
        for (final VariableDeclaration variable
            in statement.variables.variables) {
          final Element? declared = variable.declaredFragment?.element;
          if (declared == null || declared != element) continue;
          return variable;
        }
      }
      block = block.parent?.thisOrAncestorOfType<Block>();
      hops++;
    }
    return null;
  }

  /// Resolves a zero-argument local function/method call to the single
  /// expression its body evaluates, covering both `bool f() => expr;` and
  /// `bool f() { return expr; }` shapes. Returns null for anything more
  /// complex (multi-statement bodies, calls that take arguments) rather
  /// than guess.
  Expression? _resolveCallToBodyExpression(MethodInvocation call) {
    if (call.argumentList.arguments.isNotEmpty) return null;
    final Element? element = call.methodName.element;
    if (element == null) return null;
    final CompilationUnit? unit = call.thisOrAncestorOfType<CompilationUnit>();
    if (unit == null) return null;
    final _DebugGuardFunctionBodyFinder finder = _DebugGuardFunctionBodyFinder(
      element,
    );
    unit.accept(finder);
    return finder.bodyExpression;
  }

  bool _isDescendantOf(AstNode node, AstNode ancestor) {
    AstNode? current = node.parent;
    while (current != null) {
      if (identical(current, ancestor)) return true;
      current = current.parent;
    }
    return false;
  }
}

/// Finds the [FunctionDeclaration]/[MethodDeclaration] whose declared
/// element matches `_target` and extracts the single expression its body
/// evaluates, so [AvoidStackTraceInProductionRule] can inspect a
/// zero-arg debug-guard helper's actual condition. Stops descending as
/// soon as it finds the target — no other rule in this package uses
/// exceptions for control flow, so this mirrors that convention with a
/// plain `_found` flag checked at the top of every overridden visit
/// method instead.
class _DebugGuardFunctionBodyFinder extends RecursiveAstVisitor<void> {
  _DebugGuardFunctionBodyFinder(this._target);

  final Element _target;
  Expression? bodyExpression;
  bool _found = false;

  @override
  void visitCompilationUnit(CompilationUnit node) {
    for (final CompilationUnitMember declaration in node.declarations) {
      if (_found) return;
      declaration.accept(this);
    }
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    if (_found) return;
    for (final ClassMember member in node.body.members) {
      if (_found) return;
      member.accept(this);
    }
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (_found) return;
    if (node.declaredFragment?.element == _target) {
      bodyExpression = _extractExpression(node.functionExpression.body);
      _found = true;
      return;
    }
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (_found) return;
    if (node.declaredFragment?.element == _target) {
      bodyExpression = _extractExpression(node.body);
      _found = true;
      return;
    }
    super.visitMethodDeclaration(node);
  }

  static Expression? _extractExpression(FunctionBody body) {
    if (body is ExpressionFunctionBody) return body.expression;
    if (body is BlockFunctionBody) {
      final List<Statement> statements = body.block.statements;
      if (statements.length == 1 && statements.first is ReturnStatement) {
        return (statements.first as ReturnStatement).expression;
      }
    }
    return null;
  }
}

/// Warns when WebView CORS bypass settings are enabled.
///
/// Since: v5.1.0 | Updated: v5.1.0 | Rule version: v1
///
/// `allowUniversalAccessFromFileURLs` and `allowFileAccessFromFileURLs`
/// disable the same-origin policy for `file://` URIs, allowing any local
/// HTML page to read data from any origin. This is a major security hole
/// on Android WebView.
///
/// **BAD:**
/// ```dart
/// InAppWebViewSettings(
///   allowUniversalAccessFromFileURLs: true,
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// InAppWebViewSettings(
///   allowUniversalAccessFromFileURLs: false,
/// )
/// // Or: omit the setting entirely (default is false)
/// ```
///
/// **OWASP:** `M8:Code-Tampering` `A05:Security-Misconfiguration`
class AvoidWebViewCorsIssuesRule extends SaropaLintRule {
  AvoidWebViewCorsIssuesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.securityHotspot;

  @override
  Set<String> get tags => const {'security', 'review-required'};

  @override
  List<int> get cweIds => const <int>[346];
  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: <OwaspMobile>{OwaspMobile.m8},
    web: <OwaspWeb>{OwaspWeb.a05},
  );

  static const LintCode _code = LintCode(
    'avoid_webview_cors_issues',
    '[avoid_webview_cors_issues] Enabling allowUniversalAccessFromFileURLs or allowFileAccessFromFileURLs disables the same-origin policy for file:// URIs in Android WebView. Any local HTML page can then read data from any origin, enabling cross-site data theft and content injection attacks. Leave these settings at their secure defaults (false). {v1}',
    correctionMessage:
        'Remove the setting or set it to false. If you need local HTML to access APIs, serve content via a local HTTP server or use loadHtmlString with inline resources instead.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Settings that bypass CORS security.
  static const Set<String> _dangerousSettings = <String>{
    'allowUniversalAccessFromFileURLs',
    'allowFileAccessFromFileURLs',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check named arguments in constructor calls (e.g., InAppWebViewSettings)
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument &&
            _dangerousSettings.contains(arg.name.lexeme)) {
          final String value = arg.argumentExpression.toSource();
          if (value == 'true') {
            reporter.atNode(arg);
          }
        }
      }
    });

    // Check method invocations (e.g., controller.setAllowUniversalAccess...)
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      // cspell:ignore setallowuniversalaccessfromfileurls setallowfileaccessfromfileurls
      final String lower = methodName.toLowerCase();
      if (lower != 'setallowuniversalaccessfromfileurls' &&
          lower != 'setallowfileaccessfromfileurls') {
        return;
      }

      for (final Argument arg in node.argumentList.arguments) {
        if (arg.toSource() == 'true') {
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

// =============================================================================
// require_input_validation
// =============================================================================

/// Warns when raw controller text is sent in API calls without validation.
///
/// **OWASP:** M1, M8. Validate user input before sending to APIs or databases.
///
/// **BAD:**
/// ```dart
/// await http.post(Uri.parse('/users'), body: {'name': _nameController.text});
/// ```
///
/// **GOOD:**
/// ```dart
/// final name = _nameController.text.trim();
/// if (name.isEmpty) return;
/// await http.post(Uri.parse('/users'), body: {'name': name});
/// ```
class RequireInputValidationRule extends SaropaLintRule {
  RequireInputValidationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.vulnerability;

  @override
  Set<String> get tags => const {'security'};

  @override
  List<int> get cweIds => const <int>[20];
  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{
    '.text',
    '.post(',
    '.put(',
    '.patch(',
  };

  @override
  OwaspMapping? get owasp =>
      const OwaspMapping(mobile: <OwaspMobile>{OwaspMobile.m1, OwaspMobile.m4});

  static const LintCode _code = LintCode(
    'require_input_validation',
    '[require_input_validation] Raw controller text used in network call without validation. Validate (trim, isEmpty, length, format) before sending.',
    correctionMessage:
        'Validate user input (e.g. trim(), isEmpty check, length, validator) before sending to API.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _networkMethods = <String>{'post', 'put', 'patch'};

  static final List<RegExp> _networkTargetPatterns = [
    RegExp(r'\bhttp\b'),
    RegExp(r'\bdio\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (!_networkMethods.contains(node.methodName.name)) return;
      final Expression? target = node.target;
      if (target == null) return;
      final String targetSource = target.toSource().toLowerCase();
      if (!_networkTargetPatterns.any((p) => p.hasMatch(targetSource))) {
        return;
      }

      for (final arg in node.argumentList.arguments) {
        final String argSource = arg.toSource();
        if (!argSource.contains('.text')) continue;
        if (argSource.contains('.trim()') || argSource.contains('.trim(')) {
          continue;
        }
        if (argSource.contains('validate') || argSource.contains('isEmpty')) {
          continue;
        }
        reporter.atNode(arg);
        return;
      }
    });
  }
}
