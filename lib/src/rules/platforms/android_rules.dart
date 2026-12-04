// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Android platform lint rules for Flutter applications.
///
/// These rules help ensure proper Android-specific configurations including
/// runtime permissions, splash screens, PendingIntent flags, and more.
library;

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';

import '../../android_manifest_utils.dart';
import '../../saropa_lint_rule.dart';

// =============================================================================
// require_android_manifest_entries
// =============================================================================

/// Requires AndroidManifest.xml permission entries for known Android APIs.
///
/// Since: v5.2.0 | Rule version: v1
///
/// This rule cross-checks Dart API usage against manifest permissions. It is
/// intentionally conservative: it only flags APIs with a clear 1:1 permission
/// requirement and reports when the manifest is present but missing entries.
class RequireAndroidManifestEntriesRule extends SaropaLintRule {
  RequireAndroidManifestEntriesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'flutter', 'platform', 'android'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'require_android_manifest_entries',
    '[require_android_manifest_entries] Android permission-gated API is used but AndroidManifest.xml is missing the required <uses-permission> entry. This causes runtime denials on device. {v1}',
    correctionMessage:
        'Add the required android.permission.* entry to AndroidManifest.xml.',
    // SEV-01 (downgraded from ERROR): config-detection heuristic; missing permission denies, not crashes.
    severity: DiagnosticSeverity.WARNING,
  );

  static const Map<String, String> _apiToPermission = <String, String>{
    'getCurrentPosition': 'ACCESS_FINE_LOCATION',
    'getPositionStream': 'ACCESS_FINE_LOCATION',
    'determinePosition': 'ACCESS_FINE_LOCATION',
    'pickImage': 'READ_MEDIA_IMAGES',
    'pickVideo': 'READ_MEDIA_VIDEO',
    'takePicture': 'CAMERA',
    'availableCameras': 'CAMERA',
    'record': 'RECORD_AUDIO',
    'startRecording': 'RECORD_AUDIO',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final projectInfo = ProjectContext.getProjectInfo(context.filePath);
    if (projectInfo == null || !projectInfo.isFlutterProject) return;

    final checker = AndroidManifestChecker.forFile(context.filePath);
    if (checker == null || !checker.hasManifest) return;

    context.addMethodInvocation((MethodInvocation node) {
      final methodName = node.methodName.name;
      final requiredPermission = _apiToPermission[methodName];
      if (requiredPermission == null) return;

      if (!checker.hasPermission(requiredPermission)) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// require_android_permission_request
// =============================================================================

/// Warns when Android permissions are declared but runtime request is missing.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: android_runtime_permission, request_permission
///
/// Android 6.0+ (API 23) requires runtime permission requests for dangerous
/// permissions. Declaring in manifest isn't enough; you must call
/// requestPermission() at runtime.
///
/// **BAD:**
/// ```dart
/// // Just using permission without requesting
/// final position = await Geolocator.getCurrentPosition();
/// final contacts = await ContactsService.getContacts();
/// ```
///
/// **GOOD:**
/// ```dart
/// // Request permission before using
/// final status = await Permission.location.request();
/// if (status.isGranted) {
///   final position = await Geolocator.getCurrentPosition();
/// }
/// ```
class RequireAndroidPermissionRequestRule extends SaropaLintRule {
  RequireAndroidPermissionRequestRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'require_android_permission_request',
    '[require_android_permission_request] Permission-gated API called without '
        'runtime permission request. Android 6+ will deny access or crash. {v2}',
    correctionMessage:
        'Call Permission.X.request() before using permission-gated APIs.',
    severity: DiagnosticSeverity.ERROR,
  );

  /// APIs that require runtime permissions
  static const Map<String, String> _permissionGatedApis = <String, String>{
    'getCurrentPosition': 'location',
    'getPositionStream': 'location',
    'getCurrentLocation': 'location',
    'getContacts': 'contacts',
    'pickImage': 'photos',
    'pickVideo': 'photos',
    'takePicture': 'camera',
    'availableCameras': 'camera',
    'CameraController': 'camera',
    'record': 'microphone',
    'startRecording': 'microphone',
    'getExternalStorageDirectory': 'storage',
    'scanForDevices': 'bluetooth',
    'startScan': 'bluetooth',
  };

  static final RegExp _requestParenRegex = RegExp(r'\.request\s*\(\s*\)');
  static final RegExp _requestPermissionRegex = RegExp(
    r'\brequestPermission\b',
  );
  static final RegExp _permissionDotRegex = RegExp(r'\bPermission\.');
  static final RegExp _permissionHandlerRegex = RegExp(
    r'\bpermission_handler\b',
  );
  static final RegExp _isGrantedRegex = RegExp(r'\.isGranted\b');
  static final RegExp _checkPermissionRegex = RegExp(r'\bcheckPermission\b');

  /// Suffixes that mark a class as telemetry/logging/metrics infrastructure
  /// rather than an audio recorder. Matched only for ambiguous method names
  /// (currently `record`, `startRecording`) — the rest of the gated map
  /// (e.g. `getCurrentPosition`, `pickImage`) is unambiguous.
  ///
  /// Why suffix-match and not exact-match: avoids enumerating every
  /// telemetry class downstream consumers may invent (`RuleTimingTracker`,
  /// `MetricsTracker`, `BuildLogger`, `EventTracer`, …) while still
  /// flagging real audio receivers like `Record` / `AudioRecorder` /
  /// `FlutterSoundRecorder` (whose names end in `Record` / `Recorder`,
  /// not `Tracker` / `Logger` / `Tracer`).
  static const Set<String> _nonAudioReceiverSuffixes = <String>{
    'Tracker',
    'Logger',
    'Tracer',
    'Reporter',
    'Metrics',
    'Telemetry',
    'Stats',
  };

  /// Method names that collide with non-audio APIs and must be skipped when
  /// the receiver looks like telemetry. Other entries in [_permissionGatedApis]
  /// (e.g. `getCurrentPosition`) are unique enough to flag unconditionally.
  static const Set<String> _ambiguousAudioMethods = <String>{
    'record',
    'startRecording',
  };

  static bool _isNonAudioReceiverName(String receiverName, String methodName) {
    if (!_ambiguousAudioMethods.contains(methodName)) return false;
    for (final suffix in _nonAudioReceiverSuffixes) {
      if (receiverName.endsWith(suffix)) return true;
    }
    return false;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Android permissions only apply to Flutter apps, not CLI/server code
    final projectInfo = ProjectContext.getProjectInfo(context.filePath);
    if (projectInfo == null || !projectInfo.isFlutterProject) return;

    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check if this is a permission-gated API
      if (!_permissionGatedApis.containsKey(methodName)) return;

      // Receiver-aware skip: bare method-name matches like `record` collide
      // with non-audio APIs (telemetry/logging trackers, transcript record
      // models, immutable Record types). Skip when the static receiver
      // class name clearly isn't an audio recorder. Examples we silence:
      //   `RuleTimingTracker.record(...)` — telemetry, no microphone use.
      //   `MetricsLogger.record(...)`     — logging, no microphone use.
      // Real audio recorders (`Record`, `AudioRecorder`, `FlutterSound...`)
      // still flag because their class names don't end in these tokens.
      final Expression? target = node.realTarget;
      if (target is Identifier) {
        final String receiverName = target.name;
        if (_isNonAudioReceiverName(receiverName, methodName)) return;
      }

      // Check if there's a permission request in the same function
      AstNode? functionBody;
      AstNode? current = node.parent;

      while (current != null) {
        if (current is FunctionBody) {
          functionBody = current;
          break;
        }
        current = current.parent;
      }

      if (functionBody == null) return;

      final String bodySource = functionBody.toSource();

      // Check for permission request patterns
      if (_requestParenRegex.hasMatch(bodySource) ||
          _requestPermissionRegex.hasMatch(bodySource) ||
          _permissionDotRegex.hasMatch(bodySource) ||
          _permissionHandlerRegex.hasMatch(bodySource) ||
          _isGrantedRegex.hasMatch(bodySource) ||
          _checkPermissionRegex.hasMatch(bodySource)) {
        return; // Has permission handling
      }

      reporter.atNode(node);
    });

    // Also check for CameraController instantiation
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'CameraController') return;

      // Check for permission request in surrounding context
      AstNode? functionBody;
      AstNode? current = node.parent;

      while (current != null) {
        if (current is FunctionBody) {
          functionBody = current;
          break;
        }
        current = current.parent;
      }

      if (functionBody == null) return;

      final String bodySource = functionBody.toSource();

      if (!_requestParenRegex.hasMatch(bodySource) &&
          !_permissionDotRegex.hasMatch(bodySource) &&
          !_isGrantedRegex.hasMatch(bodySource)) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// avoid_android_task_affinity_default
// =============================================================================

/// Warns when multiple activities use default taskAffinity.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: task_affinity, android_back_stack
///
/// Multiple activities with default taskAffinity can cause confusing back stack
/// behavior. Set explicit affinity for each activity in AndroidManifest.xml.
///
/// This rule detects code patterns that suggest multiple activities or deep
/// linking without proper configuration.
///
/// **BAD:**
/// ```dart
/// // Launching activity without considering back stack
/// await platform.invokeMethod('startActivity', {'class': 'SecondActivity'});
/// ```
///
/// **GOOD:**
/// ```dart
/// // Document that activities have explicit taskAffinity in manifest
/// // Or use Flutter's navigation which manages the stack properly
/// Navigator.push(context, MaterialPageRoute(...));
/// ```
class AvoidAndroidTaskAffinityDefaultRule extends SaropaLintRule {
  AvoidAndroidTaskAffinityDefaultRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_android_task_affinity_default',
    '[avoid_android_task_affinity_default] Starting Android activity via '
        'platform channel. Verify taskAffinity is set in AndroidManifest.xml. {v2}',
    correctionMessage:
        'Set android:taskAffinity on activities or use Flutter navigation.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for platform channel activity launching
      if (methodName != 'invokeMethod') return;

      // Check arguments for activity-related calls
      for (final Argument arg in node.argumentList.arguments) {
        final String argSource = arg.toSource().toLowerCase();
        if (argSource.contains('activity') ||
            argSource.contains('startactivity') ||
            argSource.contains('intent')) {
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

// =============================================================================
// require_android_12_splash
// =============================================================================

/// Warns when Flutter app may show double splash on Android 12+.
///
/// Since: v4.2.0 | Updated: v17.16.0 | Rule version: v3
///
/// Alias: android_splash, splash_screen_api_31
///
/// Android 12+ enforces a system splash screen. Without customization via
/// themes, the app may show both system splash and Flutter splash, causing
/// a jarring double-splash experience.
///
/// Nothing is reported when the project already configures the system splash:
/// a day `values-v31` (or later) resource folder under
/// `android/app/src/main/res` whose `styles.xml` or `themes.xml` sets
/// `android:windowSplashScreenBackground` or
/// `android:windowSplashScreenAnimatedIcon`.
///
/// **BAD:**
/// ```dart
/// // Custom splash screen without Android 12 configuration
/// class SplashScreen extends StatelessWidget {
///   Widget build(context) => Container(color: Colors.blue, child: Logo());
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// // Configure in styles.xml for Android 12+:
/// // <item name="android:windowSplashScreenBackground">@color/splash</item>
/// // <item name="android:windowSplashScreenAnimatedIcon">@drawable/splash</item>
/// // Then optionally show a minimal Flutter splash for initialization
/// ```
class RequireAndroid12SplashRule extends SaropaLintRule {
  RequireAndroid12SplashRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_android_12_splash',
    '[require_android_12_splash] Flutter splash screen widget detected. '
        'Android 12+ shows system splash first, causing potential double-splash. {v3}',
    correctionMessage:
        'Configure Android 12 splash in styles.xml or use flutter_native_splash.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final String className = node.nameToken.lexeme.toLowerCase();

      // Check for splash screen class names
      if (!className.contains('splash')) return;

      // Check if it's a widget
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause == null) return;

      final String superclass = extendsClause.superclass.name.lexeme;
      if (superclass.contains('Widget') ||
          superclass.contains('State') ||
          superclass == 'StatelessWidget' ||
          superclass == 'StatefulWidget') {
        // Read project resources only after the cheap name checks pass: a
        // configured system splash makes the Flutter splash intentional.
        if (_hasAndroid12SplashStyles(context.filePath)) return;
        reporter.atNode(node);
      }
    });
  }

  /// Day-theme resource folder for API 31+, e.g. `values-v31`, `values-v35`.
  static final RegExp _valuesApiFolder = RegExp(r'[\\/]values-v(\d+)$');

  /// A splash style item inside a theme.
  static final RegExp _splashItem = RegExp(
    r'name\s*=\s*"android:windowSplashScreen(Background|AnimatedIcon)"',
  );

  /// True when the project owning [filePath] styles the Android 12 splash.
  /// Not cached: it runs only for splash-named widgets, and a cache would keep
  /// reporting after the user adds the styles.
  static bool _hasAndroid12SplashStyles(String filePath) {
    final String? root = AndroidManifestChecker.projectRootFor(filePath);
    if (root == null) return false;
    try {
      final Directory res = Directory('$root/android/app/src/main/res');
      if (!res.existsSync()) return false;
      for (final FileSystemEntity folder in res.listSync()) {
        final RegExpMatch? match = _valuesApiFolder.firstMatch(folder.path);
        if (match == null || int.parse(match.group(1)!) < 31) continue;
        for (final String name in const <String>['styles.xml', 'themes.xml']) {
          final File file = File('${folder.path}/$name');
          if (!file.existsSync()) continue;
          // A commented-out item configures nothing.
          final String xml = AndroidManifestChecker.stripXmlComments(
            file.readAsStringSync(),
          );
          if (_splashItem.hasMatch(xml)) return true;
        }
      }
    } on FileSystemException {
      // Unreadable resources cannot prove configuration: keep reporting.
      return false;
    }
    return false;
  }
}

// =============================================================================
// prefer_pending_intent_flags
// =============================================================================

/// Warns when PendingIntent is created without FLAG_IMMUTABLE or FLAG_MUTABLE.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: pending_intent_flag, android_12_pending_intent
///
/// Android 12+ (API 31) requires PendingIntent to specify either
/// FLAG_IMMUTABLE or FLAG_MUTABLE. Without this flag, the app crashes.
///
/// **BAD:**
/// ```dart
/// // Platform channel creating PendingIntent without flag
/// await platform.invokeMethod('createPendingIntent', {
///   'requestCode': 0,
///   'intent': intentData,
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// await platform.invokeMethod('createPendingIntent', {
///   'requestCode': 0,
///   'intent': intentData,
///   'flags': 'FLAG_IMMUTABLE', // or FLAG_MUTABLE if needed
/// });
/// ```
class PreferPendingIntentFlagsRule extends SaropaLintRule {
  PreferPendingIntentFlagsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_pending_intent_flags',
    '[prefer_pending_intent_flags] PendingIntent without FLAG_IMMUTABLE or '
        'FLAG_MUTABLE crashes on Android 12+. {v2}',
    correctionMessage:
        'Specify FLAG_IMMUTABLE (preferred) or FLAG_MUTABLE in PendingIntent flags.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for platform channel calls that might create PendingIntent
      if (methodName != 'invokeMethod') return;

      // Check first argument for PendingIntent-related method names
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final String firstArg = args.first.toSource().toLowerCase();
      if (!firstArg.contains('pendingintent') &&
          !firstArg.contains('pending_intent') &&
          !firstArg.contains('notification') &&
          !firstArg.contains('alarm') &&
          !firstArg.contains('broadcast')) {
        return;
      }

      // Check if flags are specified
      final String fullSource = node.toSource().toLowerCase();
      if (fullSource.contains('flag_immutable') ||
          fullSource.contains('flag_mutable') ||
          fullSource.contains('immutable') ||
          fullSource.contains('mutable')) {
        return; // Flags are specified
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// avoid_android_cleartext_traffic
// =============================================================================

/// Warns when HTTP (non-HTTPS) URLs are used without platform check.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: cleartext_traffic, android_network_security
///
/// Android 9+ (API 28) blocks cleartext (HTTP) traffic by default. Enable
/// cleartextTrafficPermitted only for specific debug domains, never production.
///
/// **BAD:**
/// ```dart
/// // HTTP URL without platform consideration
/// final response = await http.get(Uri.parse('http://api.example.com/data'));
/// ```
///
/// **GOOD:**
/// ```dart
/// // Use HTTPS
/// final response = await http.get(Uri.parse('https://api.example.com/data'));
///
/// // Or configure network_security_config.xml for specific debug domains
/// ```
class AvoidAndroidCleartextTrafficRule extends SaropaLintRule {
  AvoidAndroidCleartextTrafficRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_android_cleartext_traffic',
    '[avoid_android_cleartext_traffic] HTTP URL detected. Android 9+ blocks '
        'cleartext traffic by default. This request will fail silently. {v2}',
    correctionMessage:
        'Use HTTPS or configure network_security_config.xml for debug builds.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for Uri.parse with http://
      if (node.methodName.name == 'parse') {
        final Expression? target = node.target;
        if (target is SimpleIdentifier && target.name == 'Uri') {
          final NodeList<Argument> args = node.argumentList.arguments;
          if (args.isNotEmpty) {
            final String urlArg = args.first.toSource();
            // Check for http:// but not https://
            if (urlArg.contains("'http://") ||
                urlArg.contains('"http://') ||
                (urlArg.contains('http://') && !urlArg.contains('https://'))) {
              // Allow localhost for development
              if (!urlArg.contains('localhost') &&
                  !urlArg.contains('127.0.0.1') &&
                  !urlArg.contains('10.0.2.2')) {
                reporter.atNode(node);
              }
            }
          }
        }
      }

      // Check for http.get/post with http:// URLs
      final String methodName = node.methodName.name;
      if (methodName == 'get' ||
          methodName == 'post' ||
          methodName == 'put' ||
          methodName == 'delete') {
        final NodeList<Argument> args = node.argumentList.arguments;
        if (args.isNotEmpty) {
          final String firstArg = args.first.toSource();
          if (firstArg.contains("'http://") || firstArg.contains('"http://')) {
            if (!firstArg.contains('localhost') &&
                !firstArg.contains('127.0.0.1') &&
                !firstArg.contains('10.0.2.2')) {
              reporter.atNode(node);
            }
          }
        }
      }
    });
  }
}

// =============================================================================
// require_android_backup_rules
// =============================================================================

/// Warns when sensitive data storage is used without backup exclusion.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: android_backup, backup_rules
///
/// Android auto-backup includes SharedPreferences by default. Define
/// backup_rules.xml to control what's backed up. Sensitive data in
/// shared_prefs backs up by default, potentially exposing it in backups.
///
/// **BAD:**
/// ```dart
/// // Storing sensitive data that will be backed up
/// prefs.setString('auth_token', token);
/// prefs.setString('session_id', sessionId);
/// ```
///
/// **GOOD:**
/// ```dart
/// // Use flutter_secure_storage (excluded from backup on Android)
/// secureStorage.write(key: 'auth_token', value: token);
///
/// // Or configure backup_rules.xml to exclude sensitive data
/// ```
class RequireAndroidBackupRulesRule extends SaropaLintRule {
  RequireAndroidBackupRulesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_android_backup_rules',
    '[require_android_backup_rules] Sensitive data in SharedPreferences '
        'may be included in Android auto-backup. {v3}',
    correctionMessage:
        'Use flutter_secure_storage or configure backup_rules.xml to exclude sensitive data.',
    severity: DiagnosticSeverity.INFO,
  );

  // Cached regex patterns for performance
  static final RegExp _camelCaseBoundary = RegExp(r'([a-z])([A-Z])');
  static final RegExp _wordSplitPattern = RegExp(r'[_\s]+');
  static final RegExp _prefWordRegex = RegExp(r'\bpref\b');
  static final RegExp _sharedWordRegex = RegExp(r'\bshared\b');

  /// Sensitive key patterns that should use secure storage.
  /// Uses word-boundary matching to avoid false positives like
  /// "authentication_method" matching "auth".
  static const Set<String> _sensitiveKeyPatterns = <String>{
    'token',
    'auth_token',
    'access_token',
    'refresh_token',
    'session_id',
    'session_token',
    'password',
    'secret',
    'credential',
    'api_key',
    'apikey',
    'private_key',
    'auth_key',
  };

  /// Helper to split camelCase/snake_case into words for matching.
  static List<String> _splitIntoWords(String input) {
    // Split on underscores and camelCase boundaries
    return input
        .replaceAllMapped(
          _camelCaseBoundary,
          (Match m) => '${m.group(1)}_${m.group(2)}',
        )
        .toLowerCase()
        .split(_wordSplitPattern)
        .where((String s) => s.isNotEmpty)
        .toList();
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for SharedPreferences setString with sensitive keys
      if (!methodName.startsWith('set')) return;

      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource().toLowerCase();
      if (!_prefWordRegex.hasMatch(targetSource) &&
          !_sharedWordRegex.hasMatch(targetSource)) {
        return;
      }

      // Check if storing sensitive data
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final String keyArg = args.first.toSource().toLowerCase();

      // Check for exact sensitive patterns (avoiding substring false positives)
      for (final String pattern in _sensitiveKeyPatterns) {
        // Check if the key argument contains the exact pattern
        if (keyArg.contains("'$pattern'") ||
            keyArg.contains('"$pattern"') ||
            keyArg.endsWith("$pattern'") ||
            keyArg.endsWith('$pattern"')) {
          reporter.atNode(node);
          return;
        }
      }

      // Also check using word splitting for camelCase/snake_case keys
      final List<String> keyWords = _splitIntoWords(keyArg);
      for (final String pattern in _sensitiveKeyPatterns) {
        final List<String> patternWords = _splitIntoWords(pattern);
        // Check if all pattern words appear in the key words
        if (patternWords.every((String word) => keyWords.contains(word))) {
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

// =============================================================================
// prefer_foreground_service_android
// =============================================================================

/// Warns when long-running background work lacks a foreground service.
///
/// Since: v4.15.0 | Rule version: v1
///
/// Android aggressively kills background services and tasks. Starting with
/// Android 8 (Oreo), background execution limits mean that Timer.periodic,
/// Isolate.spawn, or scheduled work running outside a foreground service
/// will be killed within minutes. Use a foreground service with a
/// notification for any ongoing work (music playback, GPS tracking,
/// file upload).
///
/// **BAD:**
/// ```dart
/// Timer.periodic(Duration(seconds: 30), (_) {
///   uploadData();
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// // Use flutter_foreground_task or android_alarm_manager
/// FlutterForegroundTask.startService(
///   notificationTitle: 'Uploading',
///   callback: uploadCallback,
/// );
/// ```
class PreferForegroundServiceAndroidRule extends SaropaLintRule {
  PreferForegroundServiceAndroidRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_foreground_service_android',
    '[prefer_foreground_service_android] Long-running periodic timer '
        'without foreground service. Android 8+ aggressively kills background '
        'tasks — Timer.periodic and Isolate.spawn are terminated within '
        'minutes when the app is backgrounded. Use a foreground service with '
        'notification (flutter_foreground_task, android_alarm_manager) for '
        'reliable ongoing work like uploads, GPS tracking, or audio. {v1}',
    correctionMessage:
        'Use FlutterForegroundTask.startService() or WorkManager for '
        'reliable background execution on Android.',
    severity: DiagnosticSeverity.INFO,
  );

  static final RegExp _foregroundTaskRegex = RegExp(r'\bForegroundTask\b');
  static final RegExp _foregroundServiceRegex = RegExp(
    r'\bforegroundService\b',
  );
  static final RegExp _foregroundServiceCapRegex = RegExp(
    r'\bForegroundService\b',
  );
  static final RegExp _workManagerRegex = RegExp(r'\bWorkManager\b');
  static final RegExp _startForegroundRegex = RegExp(r'\bstartForeground\b');
  static final RegExp _alarmManagerRegex = RegExp(r'\bAlarmManager\b');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Detect Timer.periodic calls
      if (methodName != 'periodic') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Timer') return;

      // Check if there's a foreground service setup in the enclosing body
      AstNode? current = node.parent;
      while (current != null) {
        if (current is FunctionBody) {
          final String bodySource = current.toSource();
          if (_foregroundTaskRegex.hasMatch(bodySource) ||
              _foregroundServiceRegex.hasMatch(bodySource) ||
              _foregroundServiceCapRegex.hasMatch(bodySource) ||
              _workManagerRegex.hasMatch(bodySource) ||
              _startForegroundRegex.hasMatch(bodySource) ||
              _alarmManagerRegex.hasMatch(bodySource)) {
            return; // Has foreground service, OK
          }
          break;
        }
        current = current.parent;
      }

      // Check enclosing class for foreground service patterns
      current = node.parent;
      while (current != null) {
        if (current is ClassDeclaration) {
          final String classSource = current.toSource();
          if (classSource.contains('ForegroundTask') ||
              classSource.contains('ForegroundService') ||
              classSource.contains('WorkManager')) {
            return; // Class uses foreground service, OK
          }
          break;
        }
        current = current.parent;
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// require_notification_icon_kept
// =============================================================================

/// Requires ProGuard keep rules for notification icons when messaging packages are used.
///
/// Since: v12.5.0 | Rule version: v1
///
/// R8 can strip small-notification drawables unless `-keep` rules retain them.
/// This rule checks `android/app/proguard-rules.pro` (or `android/proguard-rules.pro`)
/// for a drawable-related keep when `firebase_messaging` or
/// `flutter_local_notifications` is imported.
class RequireNotificationIconKeptRule extends SaropaLintRule {
  RequireNotificationIconKeptRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {
    'flutter',
    'platform',
    'android',
    'notifications',
  };

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_notification_icon_kept',
    '[require_notification_icon_kept] Notification SDK import detected but ProGuard rules do not appear to keep notification drawable resources. Stripped icons break status-bar notifications after shrinking. {v1}',
    correctionMessage:
        'Add -keep rules for notification drawables (or resource keeps) in android/app/proguard-rules.pro.',
    // SEV-01 (downgraded from ERROR): build-config (ProGuard) issue, not a crash.
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _notificationImports = <String>{
    'package:firebase_messaging/firebase_messaging.dart',
    'package:flutter_local_notifications/flutter_local_notifications.dart',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final projectInfo = ProjectContext.getProjectInfo(context.filePath);
    if (projectInfo == null || !projectInfo.isFlutterProject) return;

    final root = ProjectContext.findProjectRoot(context.filePath);
    if (root == null || !Directory('$root/android').existsSync()) return;

    context.addImportDirective((ImportDirective node) {
      final uri = node.uri.stringValue;
      if (!_notificationImports.contains(uri)) return;
      if (_proguardKeepsNotificationDrawables(root)) return;
      reporter.atNode(node);
    });
  }

  static bool _proguardKeepsNotificationDrawables(String projectRoot) {
    const candidates = <String>[
      'android/app/proguard-rules.pro',
      'android/proguard-rules.pro',
    ];
    for (final relative in candidates) {
      final file = File('$projectRoot/$relative');
      if (!file.existsSync()) continue;
      final text = file.readAsStringSync().toLowerCase();
      if (!text.contains('-keep')) continue;
      if (text.contains('drawable') ||
          text.contains('mipmap') ||
          text.contains('ic_') ||
          text.contains('notification')) {
        return true;
      }
    }
    return false;
  }
}

// =============================================================================
// require_backup_exclusion
// =============================================================================

/// Suggests excluding sensitive data from Android backup.
class RequireBackupExclusionRule extends SaropaLintRule {
  RequireBackupExclusionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_backup_exclusion',
    '[require_backup_exclusion] Sensitive data may be included in Android backup. Consider android:allowBackup or fullBackupContent.',
    correctionMessage:
        'Exclude sensitive files from backup in AndroidManifest.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// require_android_exact_alarm_permission
// =============================================================================

/// Requires SCHEDULE_EXACT_ALARM / USE_EXACT_ALARM when scheduling exact alarms.
///
/// Since: v14.1.0 | Rule version: v1
///
/// Android 14 (API 34) denies `SCHEDULE_EXACT_ALARM` by default. An app that
/// schedules an exact alarm — `flutter_local_notifications.zonedSchedule(...)`
/// with `androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle` (or
/// `.exact` / `.alarmClock`), or `AndroidAlarmManager.oneShotAt(..., exact:
/// true)` — must declare `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM` in the
/// manifest, or the alarm is silently downgraded to inexact (fires late or not
/// at all) on Android 14+. Inexact schedule modes are deliberately not flagged.
///
/// The exact-vs-inexact distinction matters: `AndroidScheduleMode.inexact*`
/// needs no permission and is unaffected, so the rule keys on the exact-mode
/// argument value, not merely on the scheduling call.
class RequireAndroidExactAlarmPermissionRule extends SaropaLintRule {
  RequireAndroidExactAlarmPermissionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'flutter', 'platform', 'android'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_android_exact_alarm_permission',
    '[require_android_exact_alarm_permission] An exact alarm is scheduled but '
        'AndroidManifest.xml declares neither SCHEDULE_EXACT_ALARM nor '
        'USE_EXACT_ALARM. Android 14+ (API 34) denies the exact-alarm capability '
        'by default, so the alarm is silently downgraded to inexact and fires '
        'late or not at all — a timing failure with no error on screen and none '
        'in the logs. {v1}',
    correctionMessage:
        'Declare <uses-permission '
        'android:name="android.permission.USE_EXACT_ALARM"/> (calendar/alarm '
        'apps) or SCHEDULE_EXACT_ALARM (request at runtime) in '
        'AndroidManifest.xml, or switch to an inexact schedule mode.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Matches the exact-alarm schedule modes only. `inexact` / `inexactAllowWhileIdle`
  // are excluded because the regex anchors on the literal `.` before the mode,
  // and `AndroidScheduleMode.inexact...` has `i`, not `e`, after that dot.
  static final RegExp _exactScheduleMode = RegExp(
    r'AndroidScheduleMode\.(exactAllowWhileIdle|exact|alarmClock)\b',
  );

  /// `android_alarm_manager_plus` entry points that register an alarm; the
  /// `exact:` named argument decides whether it needs the permission.
  static const Set<String> _alarmManagerMethods = <String>{
    'oneShotAt',
    'oneShot',
    'periodic',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final projectInfo = ProjectContext.getProjectInfo(context.filePath);
    if (projectInfo == null || !projectInfo.isFlutterProject) return;

    final checker = AndroidManifestChecker.forFile(context.filePath);
    if (checker == null || !checker.hasManifest) return;
    // Either permission satisfies the Android 14 gate; USE_EXACT_ALARM is for
    // alarm-clock/calendar apps (auto-granted), SCHEDULE_EXACT_ALARM is the
    // user-revocable form.
    if (checker.hasPermission('SCHEDULE_EXACT_ALARM') ||
        checker.hasPermission('USE_EXACT_ALARM')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      final String method = node.methodName.name;

      if (method == 'zonedSchedule') {
        if (_argsRequestExactSchedule(node)) reporter.atNode(node);
        return;
      }

      // AndroidAlarmManager.oneShotAt(..., exact: true) and friends.
      if (_alarmManagerMethods.contains(method)) {
        final Expression? target = node.realTarget;
        if (target is Identifier &&
            target.name == 'AndroidAlarmManager' &&
            _hasExactTrueArg(node)) {
          reporter.atNode(node);
        }
      }
    });
  }

  static bool _argsRequestExactSchedule(MethodInvocation node) {
    for (final arg in node.argumentList.arguments) {
      if (arg is NamedArgument &&
          arg.name.lexeme == 'androidScheduleMode' &&
          _exactScheduleMode.hasMatch(arg.argumentExpression.toSource())) {
        return true;
      }
    }
    return false;
  }

  static bool _hasExactTrueArg(MethodInvocation node) {
    for (final arg in node.argumentList.arguments) {
      if (arg is NamedArgument &&
          arg.name.lexeme == 'exact' &&
          arg.argumentExpression.toSource() == 'true') {
        return true;
      }
    }
    return false;
  }
}

// =============================================================================
// require_android_partial_media_permission
// =============================================================================

/// Suggests READ_MEDIA_VISUAL_USER_SELECTED when broad media permissions are
/// declared.
///
/// Since: v14.1.0 | Rule version: v1
///
/// Android 14 (API 34) added "Select photos" — partial access to the photo
/// library via `READ_MEDIA_VISUAL_USER_SELECTED`. An app that imports a gallery
/// plugin (`image_picker`, `photo_manager`) AND declares the broad legacy
/// permissions (`READ_MEDIA_IMAGES` / `READ_MEDIA_VIDEO`) but omits
/// `READ_MEDIA_VISUAL_USER_SELECTED` runs in a compatibility mode that hides the
/// partial-access option, so users on Android 14+ cannot grant access to only
/// some photos.
///
/// Deliberately gated on the broad permissions already being present: an
/// `image_picker`-only app that relies on the system Photo Picker needs no
/// media permission at all, so flagging it would be noise. The rule fires only
/// once the developer has opted into the broad-access path.
class RequireAndroidPartialMediaPermissionRule extends SaropaLintRule {
  RequireAndroidPartialMediaPermissionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'platform', 'android'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_android_partial_media_permission',
    '[require_android_partial_media_permission] This app declares broad media '
        'permissions (READ_MEDIA_IMAGES / READ_MEDIA_VIDEO) and uses a gallery '
        'plugin, but AndroidManifest.xml omits READ_MEDIA_VISUAL_USER_SELECTED. '
        'On Android 14+ (API 34) that omission hides the "Select photos" partial '
        'access option, forcing users to grant all-or-nothing access to their '
        'entire library. {v1}',
    correctionMessage:
        'Add <uses-permission '
        'android:name="android.permission.READ_MEDIA_VISUAL_USER_SELECTED"/> to '
        'AndroidManifest.xml to support partial photo/video access on Android '
        '14+.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final projectInfo = ProjectContext.getProjectInfo(context.filePath);
    if (projectInfo == null || !projectInfo.isFlutterProject) return;

    final checker = AndroidManifestChecker.forFile(context.filePath);
    if (checker == null || !checker.hasManifest) return;
    // Only relevant once the app opted into broad media access; otherwise the
    // system Photo Picker handles partial access and no permission is needed.
    final bool declaresBroadMedia =
        checker.hasPermission('READ_MEDIA_IMAGES') ||
        checker.hasPermission('READ_MEDIA_VIDEO');
    if (!declaresBroadMedia) return;
    if (checker.hasPermission('READ_MEDIA_VISUAL_USER_SELECTED')) return;

    context.addImportDirective((ImportDirective node) {
      final String? uri = node.uri.stringValue;
      if (uri == null) return;
      if (uri.startsWith('package:image_picker/') ||
          uri.startsWith('package:photo_manager/')) {
        reporter.atNode(node);
      }
    });
  }
}
