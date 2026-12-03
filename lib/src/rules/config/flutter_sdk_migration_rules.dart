// ignore_for_file: always_specify_types, depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/source/source_range.dart';

import '../../fixes/config/flutter_sdk_interop_migration_fixes.dart';
import '../../saropa_lint_rule.dart';
import 'migration_rule_source_utils.dart' as migration_src;

// =============================================================================
// Flutter SDK migration rules (various versions)
// =============================================================================
//
// ## Purpose
//
// Rules that detect deprecated, removed, or suboptimal API patterns from
// specific Flutter/Dart SDK versions and guide migration to the recommended
// replacement.

// ─────────────────────────────────────────────────────────────────────────────
// Helper: check if a type comes from dart:convert
// ─────────────────────────────────────────────────────────────────────────────

bool _isDartConvertLibrary(LibraryElement? lib) {
  if (lib == null) return false;
  return lib.uri.toString() == 'dart:convert';
}

bool _isFlutterPackageLibrary(LibraryElement? lib) {
  if (lib == null) {
    return true; // unresolved during migration; allow lexical path
  }
  final uri = lib.uri;
  return uri.isScheme('package') &&
      uri.pathSegments.isNotEmpty &&
      uri.pathSegments.first == 'flutter';
}

// ─────────────────────────────────────────────────────────────────────────────
// prefer_iterable_cast (#024)
// ─────────────────────────────────────────────────────────────────────────────

/// Flags `Iterable.castFrom(x)` and suggests `x.cast<T>()` instead.
///
/// Since: Unreleased | Rule version: v1
///
/// The `Iterable.castFrom` static method is less readable and less consistent
/// with other Iterable usages than the `cast<T>()` instance method. Flutter
/// 3.24.0 switched to the instance method throughout its codebase
/// (PR #150185). The instance method is more concise and reads left-to-right.
///
/// Also detects `List.castFrom`, `Set.castFrom`, and `Map.castFrom` static
/// methods which have the same `cast()` instance method replacements.
///
/// **BAD:**
/// ```dart
/// final result = Iterable.castFrom<Object, String>(items);
/// final list = List.castFrom<Object, String>(items);
/// ```
///
/// **GOOD:**
/// ```dart
/// final result = items.cast<String>();
/// final list = items.cast<String>();
/// ```
///
/// See: https://github.com/flutter/flutter/pull/150185
class PreferIterableCastRule extends SaropaLintRule {
  PreferIterableCastRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core', 'config', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'castFrom'};

  static const LintCode _code = LintCode(
    'prefer_iterable_cast',
    '[prefer_iterable_cast] Iterable.castFrom (and List.castFrom, Set.castFrom, '
        'Map.castFrom) is a static method that is less readable and less '
        'consistent with other Iterable operations than the .cast<T>() instance '
        'method. Flutter 3.24 (PR #150185) migrated to .cast<T>() throughout '
        'its codebase. The instance method reads left-to-right and is more '
        'concise: items.cast<String>() instead of '
        'Iterable.castFrom<Object, String>(items). {v1}',
    correctionMessage:
        "Replace 'Iterable.castFrom(x)' with 'x.cast<T>()'. "
        'The same applies to List.castFrom, Set.castFrom, and Map.castFrom.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Types whose static `castFrom` should be replaced with `.cast()`.
  static const _castFromTargets = {'Iterable', 'List', 'Set', 'Map'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'castFrom') return;

      // Must be a static call: Iterable.castFrom(...)
      final target = node.target;
      if (target is! SimpleIdentifier) return;
      if (!_castFromTargets.contains(target.name)) return;

      // Verify it resolves to a dart:core static method
      final element = node.methodName.element;
      if (element is! MethodElement || !element.isStatic) return;
      if (element.library.uri.toString() != 'dart:core') return;

      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _PreferIterableCastFix(context: context),
  ];
}

/// Quick fix: replace `Iterable.castFrom<S, T>(x)` with `x.cast<T>()`.
class _PreferIterableCastFix extends SaropaFixProducer {
  _PreferIterableCastFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.preferIterableCast',
    80,
    "Replace with '.cast<T>()'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node == null) return;

    final invocation = node is MethodInvocation
        ? node
        : node.thisOrAncestorOfType<MethodInvocation>();
    if (invocation == null) return;
    if (invocation.methodName.name != 'castFrom') return;

    final args = invocation.argumentList.arguments;
    // castFrom takes 1 positional argument (the source iterable)
    if (args.isEmpty) return;
    final sourceArg = args.first;

    // Extract the target type argument (the second type argument, T in castFrom<S, T>)
    final typeArgs = invocation.typeArguments?.arguments;
    final targetType = (typeArgs != null && typeArgs.length >= 2)
        ? typeArgs[1].toSource()
        : null;

    final castSuffix = targetType != null ? '.cast<$targetType>()' : '.cast()';
    final sourceText = sourceArg.toSource();

    // Wrap in parentheses if the source is a complex expression
    // (e.g. a conditional, cascade, etc.) to preserve semantics
    final needsParens =
        sourceArg is ConditionalExpression ||
        sourceArg is BinaryExpression ||
        sourceArg is CascadeExpression ||
        sourceArg is AsExpression ||
        sourceArg is IsExpression;
    final replacement = needsParens
        ? '($sourceText)$castSuffix'
        : '$sourceText$castSuffix';

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(invocation.offset, invocation.length),
        replacement,
      );
    });
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// avoid_deprecated_use_inherited_media_query (#043)
// ─────────────────────────────────────────────────────────────────────────────

/// Flags usage of the deprecated `useInheritedMediaQuery` parameter.
///
/// Since: Unreleased | Rule version: v1
///
/// The `useInheritedMediaQuery` parameter on `WidgetsApp`, `MaterialApp`,
/// and `CupertinoApp` was deprecated after Flutter 3.7 (v3.7.0-29.0.pre).
/// The setting is now ignored — the widget never introduces its own
/// `MediaQuery`; the `View` widget takes care of that. Passing this argument
/// is dead code and may confuse readers into thinking it does something.
///
/// **BAD:**
/// ```dart
/// MaterialApp(
///   useInheritedMediaQuery: true,
///   home: MyHome(),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// MaterialApp(
///   home: MyHome(),
/// )
/// ```
///
/// See: https://github.com/flutter/flutter/pull/139940
class AvoidDeprecatedUseInheritedMediaQueryRule extends SaropaLintRule {
  AvoidDeprecatedUseInheritedMediaQueryRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'config', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  bool get requiresFlutterImport => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'useInheritedMediaQuery'};

  static const LintCode _code = LintCode(
    'avoid_deprecated_use_inherited_media_query',
    '[avoid_deprecated_use_inherited_media_query] The useInheritedMediaQuery '
        'parameter on MaterialApp, CupertinoApp, and WidgetsApp was deprecated '
        'after Flutter 3.7 (v3.7.0-29.0.pre). The setting is now ignored — '
        'WidgetsApp never introduces its own MediaQuery; the View widget takes '
        'care of that. Passing this argument is dead code and may confuse '
        'readers into thinking the parameter still controls behavior. Remove '
        'the argument entirely. {v1}',
    correctionMessage:
        "Remove the 'useInheritedMediaQuery' named argument. "
        'It is ignored since Flutter 3.7.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Widget classes that accepted the deprecated parameter.
  static const _targetWidgets = {'MaterialApp', 'CupertinoApp', 'WidgetsApp'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final typeName = node.constructorName.type.name.lexeme;
      if (!_targetWidgets.contains(typeName)) return;

      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument &&
            arg.name.lexeme == 'useInheritedMediaQuery') {
          reporter.atNode(arg);
          return;
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _RemoveUseInheritedMediaQueryFix(context: context),
  ];
}

/// Quick fix: remove the `useInheritedMediaQuery:` named argument.
class _RemoveUseInheritedMediaQueryFix extends SaropaFixProducer {
  _RemoveUseInheritedMediaQueryFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.removeUseInheritedMediaQuery',
    80,
    "Remove 'useInheritedMediaQuery' argument",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node == null) return;

    // Walk up to the NamedArgument
    final named = node is NamedArgument
        ? node
        : node.thisOrAncestorOfType<NamedArgument>();
    if (named == null) return;
    if (named.name.lexeme != 'useInheritedMediaQuery') return;

    // Reuse shared utility for robust comma/whitespace deletion
    final range = migration_src.sourceRangeForDeletingNamedArgument(
      unitResult.content,
      named,
    );
    if (range == null) return;

    await builder.addDartFileEdit(file, (b) {
      b.addDeletion(range);
    });
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// prefer_utf8_encode (#050)
// ─────────────────────────────────────────────────────────────────────────────

/// Flags `Utf8Encoder().convert(x)` and `const Utf8Encoder().convert(x)` and
/// suggests `utf8.encode(x)` instead.
///
/// Since: Unreleased | Rule version: v1
///
/// `utf8.encode()` from `dart:convert` is shorter and more idiomatic than
/// constructing a `Utf8Encoder` and calling `.convert()`. Since Dart SDK
/// 2.18 / Flutter 3.16 (PR #130567), `utf8.encode()` returns `Uint8List`
/// directly, making the longer form unnecessary.
///
/// **BAD:**
/// ```dart
/// import 'dart:convert';
/// final bytes = const Utf8Encoder().convert('hello');
/// final bytes2 = Utf8Encoder().convert('hello');
/// ```
///
/// **GOOD:**
/// ```dart
/// import 'dart:convert';
/// final bytes = utf8.encode('hello');
/// ```
///
/// See: https://github.com/flutter/flutter/pull/130567
class PreferUtf8EncodeRule extends SaropaLintRule {
  PreferUtf8EncodeRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-convert', 'config', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'Utf8Encoder'};

  static const LintCode _code = LintCode(
    'prefer_utf8_encode',
    '[prefer_utf8_encode] Utf8Encoder().convert(x) is verbose and '
        'unnecessary. Since Dart 2.18 / Flutter 3.16 (PR #130567), '
        'utf8.encode(x) returns Uint8List directly and is the idiomatic '
        'replacement. The Utf8Encoder constructor form adds a needless '
        'intermediate object. Prefer the shorter utf8.encode(x) call from '
        'dart:convert for clarity and consistency with Dart SDK conventions. {v1}',
    correctionMessage:
        "Replace 'Utf8Encoder().convert(x)' with 'utf8.encode(x)' "
        'from dart:convert.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Detect: Utf8Encoder().convert(x) or const Utf8Encoder().convert(x)
    // The AST shape is a MethodInvocation where:
    //   - methodName = 'convert'
    //   - target = InstanceCreationExpression for Utf8Encoder
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'convert') return;

      final target = node.target;
      if (target is! InstanceCreationExpression) return;

      final typeName = target.constructorName.type.name.lexeme;
      if (typeName != 'Utf8Encoder') return;

      // Verify it resolves to dart:convert's Utf8Encoder
      final typeElement = target.constructorName.type.element;
      if (typeElement != null && !_isDartConvertLibrary(typeElement.library)) {
        return;
      }

      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _PreferUtf8EncodeFix(context: context),
  ];
}

/// Quick fix: replace `Utf8Encoder().convert(x)` with `utf8.encode(x)`.
class _PreferUtf8EncodeFix extends SaropaFixProducer {
  _PreferUtf8EncodeFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.preferUtf8Encode',
    80,
    "Replace with 'utf8.encode(x)'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node == null) return;

    final invocation = node is MethodInvocation
        ? node
        : node.thisOrAncestorOfType<MethodInvocation>();
    if (invocation == null) return;
    if (invocation.methodName.name != 'convert') return;

    // Grab the arguments passed to .convert(...)
    final args = invocation.argumentList.arguments;
    if (args.isEmpty) return;
    final argText = args.map((a) => a.toSource()).join(', ');

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(invocation.offset, invocation.length),
        'utf8.encode($argText)',
      );
    });
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// avoid_removed_appbar_backwards_compatibility (#055)
// ─────────────────────────────────────────────────────────────────────────────

/// Flags usage of the removed `AppBar.backwardsCompatibility` parameter.
///
/// Since: Unreleased | Rule version: v1
///
/// `AppBar.backwardsCompatibility` was deprecated in Flutter 2.4 (PR #86198)
/// and removed in Flutter 3.10 (PR #120618). Code using this parameter will
/// fail to compile on Flutter 3.10+. The parameter controlled whether AppBar
/// used the legacy Material 1 styling; since Material 3 is now the default,
/// the parameter is no longer applicable.
///
/// Note: `AppBar.color` was also removed in the same PR, but `color` is too
/// generic a parameter name to lint for without false positives on unrelated
/// widgets. This rule focuses on `backwardsCompatibility` which is unique to
/// AppBar.
///
/// **BAD:**
/// ```dart
/// AppBar(
///   backwardsCompatibility: false,
///   title: Text('My App'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// AppBar(
///   title: Text('My App'),
/// )
/// ```
///
/// See: https://github.com/flutter/flutter/pull/120618
class AvoidRemovedAppbarBackwardsCompatibilityRule extends SaropaLintRule {
  AvoidRemovedAppbarBackwardsCompatibilityRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'material', 'config', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  bool get requiresFlutterImport => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'backwardsCompatibility'};

  static const LintCode _code = LintCode(
    'avoid_removed_appbar_backwards_compatibility',
    '[avoid_removed_appbar_backwards_compatibility] '
        'AppBar.backwardsCompatibility was deprecated in Flutter 2.4 '
        '(PR #86198) and removed in Flutter 3.10 (PR #120618). Code using '
        'this parameter will fail to compile on Flutter 3.10 and later. The '
        'parameter controlled whether AppBar used legacy Material 1 styling, '
        'which is no longer supported since Material 3 became the default. '
        'Remove the backwardsCompatibility argument entirely. {v1}',
    correctionMessage:
        "Remove the 'backwardsCompatibility' named argument from AppBar. "
        'It was removed in Flutter 3.10.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final typeName = node.constructorName.type.name.lexeme;
      // AppBar and SliverAppBar both accepted this parameter
      if (typeName != 'AppBar' && typeName != 'SliverAppBar') return;

      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument &&
            arg.name.lexeme == 'backwardsCompatibility') {
          reporter.atNode(arg);
          return;
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _RemoveAppbarBackwardsCompatibilityFix(context: context),
  ];
}

/// Quick fix: remove the `backwardsCompatibility:` named argument.
class _RemoveAppbarBackwardsCompatibilityFix extends SaropaFixProducer {
  _RemoveAppbarBackwardsCompatibilityFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.removeAppbarBackwardsCompatibility',
    80,
    "Remove 'backwardsCompatibility' argument",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node == null) return;

    final named = node is NamedArgument
        ? node
        : node.thisOrAncestorOfType<NamedArgument>();
    if (named == null) return;
    if (named.name.lexeme != 'backwardsCompatibility') return;

    // Reuse shared utility for robust comma/whitespace deletion
    final range = migration_src.sourceRangeForDeletingNamedArgument(
      unitResult.content,
      named,
    );
    if (range == null) return;

    await builder.addDartFileEdit(file, (b) {
      b.addDeletion(range);
    });
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// prefer_type_sync_over_is_link_sync (#079)
// ─────────────────────────────────────────────────────────────────────────────

// `FileSystemEntity.isLinkSync` on Windows unconditionally returns `false`
// (documented SDK behavior: https://api.dart.dev/dart-io/FileSystemEntity/isLinkSync.html),
// which silently breaks cross-platform checks for symbolic links / junctions.
// The portable replacement is `FileSystemEntity.typeSync(path, followLinks: false)`
// compared against `FileSystemEntityType.link`. We do NOT auto-fix because the
// rewrite changes a simple `bool` expression into a type comparison and may
// need extra parentheses in complex contexts; we leave the mechanical change
// to the developer to preserve surrounding semantics.

/// Flags static `FileSystemEntity.isLinkSync(path)` calls and suggests
/// `FileSystemEntity.typeSync(path, followLinks: false) == FileSystemEntityType.link`
/// for portable cross-platform behavior.
///
/// Since: Unreleased | Rule version: v1
///
/// `FileSystemEntity.isLinkSync` returns `false` unconditionally on Windows
/// per its documented behavior, which produces silently-wrong results when
/// your code runs on Windows. `FileSystemEntity.typeSync(path, followLinks: false)`
/// reports `FileSystemEntityType.link` correctly across platforms.
///
/// **BAD:**
/// ```dart
/// if (FileSystemEntity.isLinkSync(path)) {
///   // On Windows this branch never runs.
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// if (FileSystemEntity.typeSync(path, followLinks: false) ==
///     FileSystemEntityType.link) {
///   // Correct on Windows, macOS, and Linux.
/// }
/// ```
///
/// See: https://api.dart.dev/dart-io/FileSystemEntity/isLinkSync.html
class PreferTypeSyncOverIsLinkSyncRule extends SaropaLintRule {
  PreferTypeSyncOverIsLinkSyncRule() : super(code: _code);

  // The producer declines any shape it cannot rewrite safely.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseTypeSyncForLinkCheckFix(context: context),
  ];

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {
    'dart-io',
    'portability',
    'config',
    'migration',
  };

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'isLinkSync'};

  static const LintCode _code = LintCode(
    'prefer_type_sync_over_is_link_sync',
    '[prefer_type_sync_over_is_link_sync] FileSystemEntity.isLinkSync '
        'unconditionally returns false on Windows (documented dart:io '
        'behavior), which silently breaks cross-platform symbolic-link '
        'checks. Use FileSystemEntity.typeSync(path, followLinks: false) == '
        'FileSystemEntityType.link instead — it reports links correctly on '
        'Windows, macOS, and Linux. This bug is easy to miss because it only '
        'manifests when the code actually runs on Windows. {v1}',
    correctionMessage:
        "Replace 'FileSystemEntity.isLinkSync(path)' with "
        "'FileSystemEntity.typeSync(path, followLinks: false) == "
        "FileSystemEntityType.link' for portable behavior.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'isLinkSync') return;

      // Only flag the static call on the FileSystemEntity class.
      final target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'FileSystemEntity') return;

      // Confirm the static method resolves to dart:io when possible; if
      // resolution fails (unresolved during migration), still report on the
      // exact lexeme match to catch migration-in-progress codebases.
      final element = node.methodName.element;
      if (element is MethodElement) {
        if (!element.isStatic) return;
        if (element.library.uri.toString() != 'dart:io') return;
      }

      reporter.atNode(node);
    });
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// avoid_removed_js_number_to_dart (#090)
// ─────────────────────────────────────────────────────────────────────────────

// Dart SDK 3.2 removed the single `JSNumber.toDart` getter in favor of the
// type-explicit `JSNumber.toDartDouble` and `JSNumber.toDartInt` getters so
// that the numeric conversion no longer silently widens/narrows. We detect
// `.toDart` accesses whose receiver resolves to `JSNumber` from
// `dart:js_interop` (falling back to the lexical name when resolution fails,
// which is typical after the SDK drops the declaration). We do NOT auto-fix
// because the choice between `.toDartDouble` and `.toDartInt` is semantic —
// the developer must pick the representation they actually need.

bool _isJsInteropLibrary(LibraryElement? lib) {
  if (lib == null) return true; // unresolved — treat as potential JSNumber
  return lib.uri.toString() == 'dart:js_interop';
}

/// True only for the real `dart:js_interop` SDK library.
///
/// Rules #091–#093 use this (not [_isJsInteropLibrary]) so same-named user
/// types, extensions, and unresolved elements do not produce false positives.
bool _isResolvedDartJsInteropLibrary(LibraryElement? lib) =>
    lib != null && lib.uri.toString() == 'dart:js_interop';

/// Peels `(...)` / `as` wrappers so rules see the underlying expression, e.g.
/// `(any.typeofEquals('x') as dynamic).toDart` after Dart 3.2 returns `bool`.
Expression? _unwrapCastAndParentheses(Expression? expr) {
  var e = expr;
  while (e != null) {
    if (e is ParenthesizedExpression) {
      e = e.expression;
      continue;
    }
    if (e is AsExpression) {
      e = e.expression;
      continue;
    }
    break;
  }
  return e;
}

/// True when [target]'s static type is `JSNumber` from `dart:js_interop`, or
/// its type is unresolved (common during migration after the SDK removed the
/// getter).
bool _receiverIsJsNumber(Expression? target) {
  if (target == null) return false;
  final type = target.staticType;
  if (type == null) return true; // unresolved — allow lexical match path
  final element = type.element;
  if (element == null) return true;
  if (element.name != 'JSNumber') return false;
  return _isJsInteropLibrary(element.library);
}

/// Flags the removed `JSNumber.toDart` getter from `dart:js_interop`.
///
/// Since: Unreleased | Rule version: v1
///
/// Dart SDK 3.2 removed `JSNumber.toDart` in favor of `toDartDouble` and
/// `toDartInt` so the target numeric type is explicit at the call site.
/// Code still using `.toDart` on a `JSNumber` fails to compile on Dart
/// 3.2+; this rule surfaces the migration with a more actionable message
/// than the analyzer's default `deprecated_member_use` diagnostic.
///
/// **BAD:**
/// ```dart
/// import 'dart:js_interop';
///
/// num fromJs(JSNumber n) => n.toDart; // removed in Dart 3.2
/// ```
///
/// **GOOD:**
/// ```dart
/// import 'dart:js_interop';
///
/// double asDouble(JSNumber n) => n.toDartDouble;
/// int asInt(JSNumber n) => n.toDartInt;
/// ```
class AvoidRemovedJsNumberToDartRule extends SaropaLintRule {
  AvoidRemovedJsNumberToDartRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-js-interop', 'config', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'toDart'};

  static const LintCode _code = LintCode(
    'avoid_removed_js_number_to_dart',
    '[avoid_removed_js_number_to_dart] JSNumber.toDart was removed in Dart '
        '3.2 (dart:js_interop) in favor of the type-explicit toDartDouble '
        'and toDartInt getters. The old getter hid whether the value was '
        'converted to an int or a double; the replacements make the target '
        'numeric type explicit at the call site. Pick toDartDouble when the '
        'JavaScript value is fractional or unknown, and toDartInt when it '
        'is guaranteed to be a whole number. {v1}',
    correctionMessage:
        "Replace '.toDart' with '.toDartDouble' (for floating-point) or "
        "'.toDartInt' (for integers) depending on the target Dart type.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Handle `(expr).toDart` and other PropertyAccess shapes.
    context.addPropertyAccess((PropertyAccess node) {
      if (node.propertyName.name != 'toDart') return;
      if (!_receiverIsJsNumber(node.realTarget)) return;
      reporter.atNode(node.propertyName);
    });

    // Handle `identifier.toDart` (parsed as PrefixedIdentifier, not
    // PropertyAccess) where `identifier` is a JSNumber-typed variable.
    context.addPrefixedIdentifier((PrefixedIdentifier node) {
      if (node.identifier.name != 'toDart') return;
      if (!_receiverIsJsNumber(node.prefix)) return;
      reporter.atNode(node.identifier);
    });
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// prefer_scrollbar_theme_of (#067)
// ─────────────────────────────────────────────────────────────────────────────

/// Flags `Theme.of(context).scrollbarTheme` and suggests
/// `ScrollbarTheme.of(context)` instead.
///
/// Since: Unreleased | Rule version: v1
///
/// Flutter 3.7 migrated Scrollbar internals to use `ScrollbarTheme.of(context)`
/// so inherited `ScrollbarTheme` widgets in the tree are respected.
/// `Theme.of(context).scrollbarTheme` can miss local `ScrollbarTheme`
/// overrides. `ScrollbarTheme.of(context)` still falls back to `Theme` when no
/// local scrollbar theme exists, so it is the more correct API in all cases.
///
/// **BAD:**
/// ```dart
/// final scrollbarTheme = Theme.of(context).scrollbarTheme;
/// ```
///
/// **GOOD:**
/// ```dart
/// final scrollbarTheme = ScrollbarTheme.of(context);
/// ```
///
/// See: https://github.com/flutter/flutter/pull/113237
class PreferScrollbarThemeOfRule extends SaropaLintRule {
  PreferScrollbarThemeOfRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'flutter', 'material', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  bool get requiresFlutterImport => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'scrollbarTheme'};

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        _PreferScrollbarThemeOfFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'prefer_scrollbar_theme_of',
    '[prefer_scrollbar_theme_of] Using Theme.of(context).scrollbarTheme can '
        'bypass a local ScrollbarTheme inherited higher in the tree. Flutter '
        'migrated to ScrollbarTheme.of(context) (PR #113237) so Scrollbar '
        'styling always resolves through the dedicated inherited theme first, '
        'with Theme fallback when absent. Prefer ScrollbarTheme.of(context) '
        'for correct theme resolution. {v1}',
    correctionMessage:
        "Replace 'Theme.of(context).scrollbarTheme' with "
        "'ScrollbarTheme.of(context)'.",
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPropertyAccess((PropertyAccess node) {
      if (node.propertyName.name != 'scrollbarTheme') return;

      final target = node.realTarget;
      if (target is! MethodInvocation) return;
      if (target.methodName.name != 'of') return;

      final themeTarget = target.target;
      if (themeTarget is! SimpleIdentifier || themeTarget.name != 'Theme') {
        return;
      }

      final methodElement = target.methodName.element;
      if (methodElement is MethodElement &&
          !_isFlutterPackageLibrary(methodElement.library)) {
        return;
      }

      reporter.atNode(node);
    });
  }
}

/// Quick fix: replace `Theme.of(context).scrollbarTheme` with
/// `ScrollbarTheme.of(context)`.
class _PreferScrollbarThemeOfFix extends SaropaFixProducer {
  _PreferScrollbarThemeOfFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.preferScrollbarThemeOf',
    80,
    "Replace with 'ScrollbarTheme.of(context)'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node == null) return;

    final property = node is PropertyAccess
        ? node
        : node.thisOrAncestorOfType<PropertyAccess>();
    if (property == null || property.propertyName.name != 'scrollbarTheme') {
      return;
    }

    final target = property.realTarget;
    if (target is! MethodInvocation || target.methodName.name != 'of') return;

    final themeTarget = target.target;
    if (themeTarget is! SimpleIdentifier || themeTarget.name != 'Theme') {
      return;
    }

    final args = target.argumentList.arguments;
    if (args.length != 1) return;
    final contextArg = args.first.toSource();
    final replacement = 'ScrollbarTheme.of($contextArg)';

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(property.offset, property.length),
        replacement,
      );
    });
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// avoid_legacy_jsboolean_return_assumptions (#091)
// ─────────────────────────────────────────────────────────────────────────────

/// Flags legacy JSBoolean-style handling of `typeofEquals` / `instanceof`
/// return values in `dart:js_interop`.
///
/// Since: Unreleased | Rule version: v1
///
/// Dart 3.2 changed `typeofEquals` and `instanceof` to return Dart `bool`
/// instead of `JSBoolean`. Code that still treats these results as JSBoolean
/// (for example by chaining `.toDart`) reflects a pre-3.2 assumption and
/// should be migrated to plain bool flow.
///
/// **BAD:**
/// ```dart
/// final ok = any.typeofEquals('object').toDart;
/// final isInstance = obj.instanceof(ctor).toDart;
/// ```
///
/// **GOOD:**
/// ```dart
/// final ok = any.typeofEquals('object');
/// final isInstance = obj.instanceof(ctor);
/// ```
class AvoidLegacyJsBooleanReturnAssumptionsRule extends SaropaLintRule {
  AvoidLegacyJsBooleanReturnAssumptionsRule() : super(code: _code);

  // The producer declines any shape it cannot rewrite safely.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveLegacyJsBooleanToDartFix(context: context),
  ];

  static const Set<String> _targetMembers = {'typeofEquals', 'instanceof'};

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-js-interop', 'config', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{
    'typeofEquals',
    'instanceof',
    'toDart',
  };

  static const LintCode _code = LintCode(
    'avoid_legacy_jsboolean_return_assumptions',
    '[avoid_legacy_jsboolean_return_assumptions] In Dart 3.2, '
        'dart:js_interop `typeofEquals` and `instanceof` return Dart bool '
        'instead of JSBoolean. Chaining JSBoolean-era conversions (such as '
        '`.toDart`) on these results reflects legacy assumptions and should be '
        'removed. Use the returned bool directly in expressions and conditions. '
        '{v1}',
    correctionMessage:
        "Remove JSBoolean-era conversion and use the bool returned by "
        "'typeofEquals' / 'instanceof' directly.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPropertyAccess((PropertyAccess node) {
      if (node.propertyName.name != 'toDart') return;
      final target = _unwrapCastAndParentheses(node.realTarget);
      if (!_isTargetInteropBooleanMethodCall(target)) return;
      reporter.atNode(node.propertyName);
    });

    context.addPrefixedIdentifier((PrefixedIdentifier node) {
      if (node.identifier.name != 'toDart') return;
      if (!_isTargetInteropBooleanMethodCall(
        _unwrapCastAndParentheses(node.prefix),
      )) {
        return;
      }
      reporter.atNode(node.identifier);
    });
  }

  bool _isTargetInteropBooleanMethodCall(Expression? expr) {
    if (expr is! MethodInvocation) return false;
    if (!_targetMembers.contains(expr.methodName.name)) return false;
    final methodEl = expr.methodName.element;
    return methodEl is MethodElement &&
        _isResolvedDartJsInteropLibrary(methodEl.library);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// prefer_string_for_typeof_equals (#092)
// ─────────────────────────────────────────────────────────────────────────────

/// Flags `typeofEquals` calls that still pass `JSString`-typed arguments.
///
/// Since: Unreleased | Rule version: v1
///
/// Dart 3.2 changed `typeofEquals` to take Dart `String` instead of
/// `JSString`. Call sites should pass plain Dart strings.
class PreferStringForTypeofEqualsRule extends SaropaLintRule {
  PreferStringForTypeofEqualsRule() : super(code: _code);

  // The producer declines any shape it cannot rewrite safely.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapToJsStringArgumentFix(context: context),
  ];

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-js-interop', 'config', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'typeofEquals'};

  static const LintCode _code = LintCode(
    'prefer_string_for_typeof_equals',
    '[prefer_string_for_typeof_equals] In Dart 3.2, dart:js_interop '
        '`typeofEquals` now takes String instead of JSString. Passing '
        'JSString-shaped arguments reflects the pre-3.2 API and should be '
        'migrated to plain Dart strings. {v1}',
    correctionMessage:
        "Pass a Dart String to 'typeofEquals' (for example 'object') "
        'instead of JSString.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'typeofEquals') return;
      final methodEl = node.methodName.element;
      if (methodEl is! MethodElement) return;
      if (!_isResolvedDartJsInteropLibrary(methodEl.library)) return;

      final args = node.argumentList.arguments;
      if (args.isEmpty) return;
      final arg = args.first;
      if (!_isJsStringLikeExpression(arg.argumentExpression)) return;

      reporter.atNode(arg);
    });
  }

  bool _isJsStringLikeExpression(Expression arg) {
    final staticType = arg.staticType;
    final element = staticType?.element;
    if (element != null && element.name == 'JSString') {
      return _isResolvedDartJsInteropLibrary(element.library);
    }

    if (arg is SimpleIdentifier) {
      final el = arg.element;
      if (el is LocalVariableElement) {
        final t = el.type.element;
        if (t != null && t.name == 'JSString') {
          return _isResolvedDartJsInteropLibrary(t.library);
        }
      }
    }
    return false;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// prefer_int_for_jsarray_with_length (#093)
// ─────────────────────────────────────────────────────────────────────────────

/// Flags `JSArray.withLength(...)` calls that still pass `JSNumber`-typed
/// lengths.
///
/// Since: Unreleased | Rule version: v1
///
/// Dart 3.2 changed `JSArray.withLength` to take Dart `int` instead of
/// `JSNumber`. Length values should now be plain Dart integers.
class PreferIntForJsarrayWithLengthRule extends SaropaLintRule {
  PreferIntForJsarrayWithLengthRule() : super(code: _code);

  // The producer declines any shape it cannot rewrite safely.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapToJsIntArgumentFix(context: context),
  ];

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-js-interop', 'config', 'migration'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'withLength'};

  static const LintCode _code = LintCode(
    'prefer_int_for_jsarray_with_length',
    '[prefer_int_for_jsarray_with_length] In Dart 3.2, '
        'dart:js_interop `JSArray.withLength` takes int instead of JSNumber. '
        'Passing JSNumber-shaped length values reflects the pre-3.2 API and '
        'should be migrated to plain Dart int lengths. {v1}',
    correctionMessage:
        "Pass a Dart int length to 'JSArray.withLength' instead of JSNumber.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final typeName = node.constructorName.type.name.lexeme;
      final named = node.constructorName.name?.name;
      if (typeName != 'JSArray' || named != 'withLength') return;

      final typeEl = node.constructorName.type.element;
      if (!_isResolvedDartJsInteropLibrary(typeEl?.library)) return;

      final args = node.argumentList.arguments;
      if (args.isEmpty) return;
      final lenArg = args.first;
      if (!_isJsNumberLikeExpression(lenArg.argumentExpression)) return;

      reporter.atNode(lenArg);
    });
  }

  bool _isJsNumberLikeExpression(Expression arg) {
    final staticType = arg.staticType;
    final element = staticType?.element;
    if (element != null && element.name == 'JSNumber') {
      return _isResolvedDartJsInteropLibrary(element.library);
    }

    if (arg is SimpleIdentifier) {
      final el = arg.element;
      if (el is LocalVariableElement) {
        final t = el.type.element;
        if (t != null && t.name == 'JSNumber') {
          return _isResolvedDartJsInteropLibrary(t.library);
        }
      }
    }
    return false;
  }
}
