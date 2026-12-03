// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Performance lint rules for Flutter/Dart applications.
///
/// These rules help identify patterns that can cause performance issues
/// such as unnecessary rebuilds, expensive operations in hot paths,
/// and inefficient resource usage.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../fixes/performance/add_static_to_const_field_fix.dart';
import '../../async_context_utils.dart';
import '../../fixes/performance/prefer_const_widgets_fix.dart';
import '../../fixes/performance/replace_sync_file_io_fix.dart';
import '../../import_utils.dart';
import '../../saropa_lint_rule.dart';

/// Warns when AnimatedList or AnimatedGrid items don't have keys.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Without keys, Flutter cannot efficiently track which items have
/// changed, leading to incorrect animations and poor performance.
///
/// **BAD:**
/// ```dart
/// AnimatedList(
///   itemBuilder: (context, index, animation) {
///     return SlideTransition(
///       position: animation,
///       child: ListTile(title: Text(items[index])),
///     );
///   },
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// AnimatedList(
///   itemBuilder: (context, index, animation) {
///     return SlideTransition(
///       key: ValueKey(items[index].id),
///       position: animation,
///       child: ListTile(title: Text(items[index])),
///     );
///   },
/// )
/// ```
class RequireKeysInAnimatedListsRule extends SaropaLintRule {
  RequireKeysInAnimatedListsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_keys_in_animated_lists',
    '[require_keys_in_animated_lists] Without keys, AnimatedList animations '
        'target wrong items after insert/remove operations. {v5}',
    correctionMessage:
        'Add a Key to the returned widget for correct animations.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _animatedListWidgets = <String>{
    'AnimatedList',
    'AnimatedGrid',
    'SliverAnimatedList',
    'SliverAnimatedGrid',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (!_animatedListWidgets.contains(constructorName)) return;

      // Find itemBuilder argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'itemBuilder') {
          final Expression builderExpr = arg.argumentExpression;
          if (builderExpr is FunctionExpression) {
            _checkBuilderForKey(builderExpr.body, reporter);
          }
        }
      }
    });
  }

  void _checkBuilderForKey(
    FunctionBody body,
    SaropaDiagnosticReporter reporter,
  ) {
    // Find the returned widget
    if (body is ExpressionFunctionBody) {
      _checkExpressionForKey(body.expression, reporter, body);
    } else if (body is BlockFunctionBody) {
      body.block.visitChildren(
        _ReturnVisitor((Expression expr) {
          _checkExpressionForKey(expr, reporter, body);
        }),
      );
    }
  }

  void _checkExpressionForKey(
    Expression expr,
    SaropaDiagnosticReporter reporter,
    AstNode reportNode,
  ) {
    if (expr is InstanceCreationExpression) {
      final bool hasKey = expr.argumentList.arguments.any((Argument arg) {
        if (arg is NamedArgument) {
          return arg.name.lexeme == 'key';
        }
        return false;
      });

      if (!hasKey) {
        reporter.atNode(reportNode);
      }
    }
  }
}

class _ReturnVisitor extends RecursiveAstVisitor<void> {
  _ReturnVisitor(this.onReturn);

  final void Function(Expression) onReturn;

  @override
  void visitReturnStatement(ReturnStatement node) {
    final Expression? expr = node.expression;
    if (expr != null) {
      onReturn(expr);
    }
    super.visitReturnStatement(node);
  }
}

/// Warns when expensive operations are performed in build methods.
///
/// Since: v1.7.2 | Updated: v13.11.7 | Rule version: v3
///
/// Operations like JSON parsing, file I/O, or complex calculations
/// should not be done in build() as it's called frequently.
///
/// **v3 — Narrowed to heavy operations only.** Iteration primitives
/// (`sort`, `where`, `map`, `fold`, `reduce`) used to fire here and produced
/// noise on idiomatic Flutter list rendering (`items.map(...).toList()` in
/// `children:`), because the matcher was on the call name rather than the
/// cost. The Flutter cookbook itself demonstrates the same pattern inside
/// `build()`. The size-aware concern they raise is covered by
/// `avoid_excessive_rebuilds_animation` and `prefer_value_listenable_builder`
/// at the rebuild axis; this rule now stays unambiguous and actionable for
/// the genuinely heavy class of operations.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final data = jsonDecode(jsonString);
///   return Text(data['name']);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// late final data = jsonDecode(jsonString); // In initState or outside build
///
/// Widget build(BuildContext context) {
///   return Text(data['name']);
/// }
/// ```
class AvoidExpensiveBuildRule extends SaropaLintRule {
  AvoidExpensiveBuildRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_expensive_build',
    '[avoid_expensive_build] Expensive operations in build() run on every '
        'frame, causing jank and dropped frames during animations. {v4}',
    correctionMessage:
        'Move expensive operations to initState, didChangeDependencies, or cache the result.',
    severity: DiagnosticSeverity.WARNING,
  );

  // v3 (2026-06-01): iteration primitives (`sort`, `where`, `map`, `fold`,
  // `reduce`) removed — they are the idiomatic shape of list-to-widget
  // rendering inside `build()` and produced noise (≥45 hits in a single
  // production project) without measurable perf cost on typical UI list
  // sizes. The genuine "heavy in build()" concern is parsing/I/O/isolate
  // dispatch — keep those.
  static const Set<String> _expensiveOperations = <String>{
    'jsonDecode',
    'jsonEncode',
    'parse',
    'tryParse',
    'readAsString',
    'readAsBytes',
    'readAsLines',
    'readAsBytesSync',
    'readAsStringSync',
    'compute',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      // Check if this is a widget build method
      final ClassDeclaration? classDecl = node
          .thisOrAncestorOfType<ClassDeclaration>();
      if (classDecl == null) return;

      final ExtendsClause? extendsClause = classDecl.extendsClause;
      if (extendsClause == null) return;

      final String superName = extendsClause.superclass.name.lexeme;
      if (!superName.contains('State') && !superName.contains('Widget')) {
        return;
      }

      // Check for expensive operations in the build method
      node.body.visitChildren(
        _ExpensiveOperationVisitor(reporter, code, _expensiveOperations),
      );
    });
  }
}

/// True when [node] invokes a member declared by `dart:core` (`int.parse`,
/// `DateTime.tryParse`, `Uri.parse`, `Object.hash`) or by `package:intl`
/// (`DateFormat.parse`): short scans of one value, not heavy parsing.
///
/// Decided by the declaring library, not the result type: a user-defined
/// `validator.parse(hugeText)` returning `bool` can be arbitrarily expensive.
/// Unresolved calls return false, so they still lint.
bool _isCheapPrimitiveParse(MethodInvocation node) {
  final Uri? uri = node.methodName.element?.library?.uri;
  if (uri == null) return false;
  if (uri.toString() == 'dart:core') return true;
  return uri.scheme == 'package' && uri.pathSegments.first == 'intl';
}

/// True when [node] is in code with no Flutter UI thread to block (server, CLI,
/// pure Dart package), so "move this to an isolate to avoid jank" cannot apply.
///
/// Gated on the PROJECT, not on the file's imports: a Flutter app's repository
/// and service files often import only `dart:io` or `package:http` yet still run
/// on the UI isolate. An explicit Flutter import overrides the pubspec answer.
///
/// An unknown project is not exempt: neither a file with no enclosing project
/// nor one whose pubspec cannot be read.
bool _hasNoUiThread(String filePath, AstNode node) {
  final projectInfo = ProjectContext.getProjectInfo(filePath);
  if (projectInfo == null || projectInfo.isFlutterProject) return false;
  // `isFlutterProject` is also false when the pubspec could not be read, which
  // proves nothing about a UI thread, so it must not silence the rule.
  if (projectInfo.isPubspecUnreadable) return false;
  return !fileImportsPackage(node, const <String>{'package:flutter/'});
}

class _ExpensiveOperationVisitor extends RecursiveAstVisitor<void> {
  _ExpensiveOperationVisitor(this.reporter, this.code, this.expensiveOps);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final Set<String> expensiveOps;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = node.methodName.name;
    if (expensiveOps.contains(name)) {
      // `int.parse`, `double.tryParse`, `DateTime.parse`, `Uri.parse` etc. are
      // cheap and extremely common in build(); user-defined and third-party
      // parsers (other than intl) are the real concern.
      final bool cheapPrimitive =
          (name == 'parse' || name == 'tryParse') &&
          _isCheapPrimitiveParse(node);
      if (!cheapPrimitive) {
        reporter.atNode(node);
      }
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    final Expression function = node.function;
    if (function is SimpleIdentifier && expensiveOps.contains(function.name)) {
      reporter.atNode(node);
    }
    super.visitFunctionExpressionInvocation(node);
  }
}

/// Warns when synchronous file I/O is used instead of async.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Synchronous file operations block the UI thread and cause jank.
///
/// **BAD:**
/// ```dart
/// final content = File('data.txt').readAsStringSync();
/// ```
///
/// **GOOD:**
/// ```dart
/// final content = await File('data.txt').readAsString();
/// ```
class AvoidSynchronousFileIoRule extends SaropaLintRule {
  AvoidSynchronousFileIoRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_synchronous_file_io',
    '[avoid_synchronous_file_io] Synchronous file I/O blocks the main '
        'thread, causing UI freezes and dropped frames during disk access. {v4}',
    correctionMessage: 'Use async file operations to avoid blocking the UI.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _syncMethods = <String>{
    'readAsStringSync',
    'readAsBytesSync',
    'readAsLinesSync',
    'writeAsStringSync',
    'writeAsBytesSync',
    'existsSync',
    'createSync',
    'deleteSync',
    'copySync',
    'renameSync',
    'statSync',
    'listSync',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (_syncMethods.contains(node.methodName.name)) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceSyncFileIoFix(context: context),
  ];
}

/// Warns when compute() should be used for heavy work.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Operations taking more than 16ms block the UI thread.
/// Use compute() or Isolate for heavy processing.
///
/// **BAD:**
/// ```dart
/// final result = heavyCalculation(data); // In main isolate
/// ```
///
/// **GOOD:**
/// ```dart
/// final result = await compute(heavyCalculation, data);
/// ```
class PreferComputeForHeavyWorkRule extends SaropaLintRule {
  PreferComputeForHeavyWorkRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_compute_for_heavy_work',
    '[prefer_compute_for_heavy_work] Heavy computation such as encryption, compression, or parsing runs synchronously on the main UI thread. This blocks the rendering pipeline, freezing animations, dropping frames, and making the app unresponsive to touch input for the duration of the operation. On lower-end devices, this delay is especially pronounced and triggers ANR warnings on Android. {v5}',
    correctionMessage:
        'Move heavy work to a separate isolate using compute() or Isolate.run(). This keeps the UI responsive and prevents dropped frames or slow user interactions, especially on lower-end devices.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _heavyOperations = <String>{
    'encrypt',
    'decrypt',
    'compress',
    'decompress',
    'encode',
    'decode',
    'hash',
    'parseJson',
    'parseXml',
    'processImage',
    'resizeImage',
    'convertImage',
  };

  static final List<RegExp> _heavyMethodNameRegex = _heavyOperations
      .map((p) => RegExp(r'\b' + RegExp.escape(p.toLowerCase()) + r'\b'))
      .toList();

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name.toLowerCase();

      if (!_heavyMethodNameRegex.any((re) => re.hasMatch(methodName))) {
        return;
      }

      // Only flag inside widget lifecycle methods where blocking
      // the UI thread is a real concern. Library utility methods
      // have no UI thread — the consumer controls execution context.
      if (!_isInsideWidgetLifecycle(node)) return;

      // Check if already inside compute or isolate
      AstNode? current = node.parent;
      bool insideIsolate = false;

      while (current != null) {
        if (current is MethodInvocation) {
          final String parentMethod = current.methodName.name;
          if (parentMethod == 'compute' ||
              parentMethod == 'run' ||
              parentMethod == 'spawn') {
            insideIsolate = true;
            break;
          }
        }
        current = current.parent;
      }

      if (!insideIsolate) {
        reporter.atNode(node);
      }
    });
  }

  static const Set<String> _widgetLifecycleMethods = <String>{
    'build',
    'initState',
    'didUpdateWidget',
    'didChangeDependencies',
    'reassemble',
  };

  static bool _isInsideWidgetLifecycle(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodDeclaration) {
        return _widgetLifecycleMethods.contains(current.name.lexeme);
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when objects are created inside hot loops.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Creating objects in frequently-executed loops causes GC pressure.
///
/// **BAD:**
/// ```dart
/// for (final item in items) {
///   final formatter = DateFormat('yyyy-MM-dd');
///   print(formatter.format(item.date));
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// final formatter = DateFormat('yyyy-MM-dd');
/// for (final item in items) {
///   print(formatter.format(item.date));
/// }
/// ```
class AvoidObjectCreationInHotLoopsRule extends SaropaLintRule {
  AvoidObjectCreationInHotLoopsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_object_creation_in_hot_loops',
    '[avoid_object_creation_in_hot_loops] Creating objects inside hot loops triggers frequent garbage collection pauses that freeze the UI thread. Each allocation adds GC pressure proportionally to iteration count, causing visible jank, dropped frames during animations, and degraded scrolling performance on lower-end devices. {v5}',
    correctionMessage:
        'Move object creation outside the loop body and reuse instances across iterations. For collections, preallocate with a known capacity to minimize allocation overhead.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _expensiveTypes = <String>{
    'DateFormat',
    'NumberFormat',
    'RegExp',
    'JsonEncoder',
    'JsonDecoder',
    'Utf8Encoder',
    'Utf8Decoder',
    'HttpClient',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addForStatement((ForStatement node) {
      _checkBodyForCreation(node.body, reporter);
    });

    context.addForElement((ForElement node) {
      // For elements in list comprehensions
      final body = node.body;
      if (body is InstanceCreationExpression) {
        _checkCreation(body, reporter);
      }
    });

    context.addWhileStatement((WhileStatement node) {
      _checkBodyForCreation(node.body, reporter);
    });

    context.addDoStatement((DoStatement node) {
      _checkBodyForCreation(node.body, reporter);
    });
  }

  void _checkBodyForCreation(
    Statement body,
    SaropaDiagnosticReporter reporter,
  ) {
    body.visitChildren(_CreationInLoopVisitor(reporter, code, _expensiveTypes));
  }

  void _checkCreation(
    InstanceCreationExpression creation,
    SaropaDiagnosticReporter reporter,
  ) {
    final String? typeName = creation.constructorName.type.element?.name;
    if (typeName != null && _expensiveTypes.contains(typeName)) {
      reporter.atNode(creation);
    }
  }
}

class _CreationInLoopVisitor extends RecursiveAstVisitor<void> {
  _CreationInLoopVisitor(this.reporter, this.code, this.expensiveTypes);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final Set<String> expensiveTypes;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String? typeName = node.constructorName.type.element?.name;
    if (typeName != null && expensiveTypes.contains(typeName)) {
      reporter.atNode(node);
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when an expensive getter is called multiple times.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Getters that perform computation should be cached.
///
/// **BAD:**
/// ```dart
/// if (widget.expensiveCalculation > 0) {
///   return Text('${widget.expensiveCalculation}');
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// final result = widget.expensiveCalculation;
/// if (result > 0) {
///   return Text('$result');
/// }
/// ```
class PreferCachedGetterRule extends SaropaLintRule {
  PreferCachedGetterRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_cached_getter',
    '[prefer_cached_getter] Repeated getter calls recompute expensive values '
        'each time, wasting CPU cycles when caching would suffice. {v5}',
    correctionMessage:
        'Store the getter result in a local variable if called multiple times.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Extensions and extension types cannot have instance fields —
      // caching is impossible.
      if (node.thisOrAncestorOfType<ExtensionDeclaration>() != null ||
          node.thisOrAncestorOfType<ExtensionTypeDeclaration>() != null) {
        return;
      }

      // Static methods cannot cache to instance fields either.
      if (node.isStatic) return;

      // Analyze the method body for repeated getter calls
      final Map<String, List<AstNode>> getterCalls = <String, List<AstNode>>{};

      node.body.visitChildren(_GetterCallCollector(getterCalls));

      for (final MapEntry<String, List<AstNode>> entry in getterCalls.entries) {
        if (entry.value.length > 1) {
          // Heuristic: skip reporting if getter is an Isar/single-subscription stream
          final String getterSource = entry.key;
          if (_isSingleSubscriptionStream(getterSource)) {
            continue;
          }
          reporter.atNode(entry.value[1], code);
        }
      }
    });
  }

  bool _isSingleSubscriptionStream(String getterSource) {
    // Heuristic: skip if getter name contains 'isar', 'stream', or matches known Isar stream patterns
    final lower = getterSource.toLowerCase();
    if (lower.contains('isar') && lower.contains('stream')) return true;
    // Add more patterns as needed
    return false;
  }
}

class _GetterCallCollector extends RecursiveAstVisitor<void> {
  _GetterCallCollector(this.getterCalls);

  final Map<String, List<AstNode>> getterCalls;

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    // Only an explicitly-declared `get` accessor can be expensive. A plain
    // field read resolves to a SYNTHETIC getter (the implicit accessor the
    // analyzer induces for the field) — that read is a direct memory fetch, so
    // repeating it costs nothing and must NOT be flagged. The new element model
    // distinguishes the two via `isOriginDeclaration` (true for a real `get`)
    // vs `isOriginVariable` (true for a field's implicit getter).
    if (_isDeclaredGetter(node.identifier.element) &&
        !_isKnownCheapGetter(node.identifier.element, node.prefix)) {
      final String key = node.toSource();
      getterCalls.putIfAbsent(key, () => <AstNode>[]).add(node);
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    // Same rationale as visitPrefixedIdentifier: skip field reads (synthetic
    // getters), only track repeated reads of an explicitly-declared getter.
    if (_isDeclaredGetter(node.propertyName.element) &&
        !_isKnownCheapGetter(node.propertyName.element, node.realTarget)) {
      final String key = node.toSource();
      getterCalls.putIfAbsent(key, () => <AstNode>[]).add(node);
    }
    super.visitPropertyAccess(node);
  }

  /// True only when [element] is an explicitly-declared `get` accessor
  /// (`isOriginDeclaration`), not the synthetic getter induced by a field
  /// (`isOriginVariable`). Returns false for unresolved reads — a rule that
  /// cannot prove the access is an expensive getter must stay silent.
  static bool _isDeclaredGetter(Element? element) {
    return element is GetterElement && element.isOriginDeclaration;
  }

  /// `dart:core` collection/string getter names that are O(1) *when read on
  /// a concrete `List`/`String`/`Set`/`Map`*, but are NOT safe to assume
  /// cheap in general: `length`/`isEmpty`/`isNotEmpty`/`first`/`last` are
  /// also declared on `Iterable` (inherited by e.g. a lazy `.where(...)`
  /// result), where they are genuinely O(n) — evaluating the whole lazy
  /// chain each time. So this name check alone is not enough; see
  /// [_isKnownCheapGetter], which additionally requires the *receiver's
  /// static type* to be one of the four concrete SDK types.
  static const Set<String> _knownCheapCollectionGetterNames = <String>{
    'length',
    'isEmpty',
    'isNotEmpty',
    'first',
    'last',
  };

  /// True when [element] is declared in a `dart:` SDK library by a type that
  /// is neither an `Iterable` (or subtype) nor a `Stream`. Those two families
  /// can wrap a lazy pipeline where each getter read re-evaluates it, so they
  /// must not be exempted; every other SDK getter is treated as cheap. The
  /// declaring type is checked (not the receiver) because a lazy `Iterable`
  /// resolves to the same-named getter as a concrete `List`.
  static bool _isCheapSdkGetter(GetterElement element) {
    final Element? enclosing = element.enclosingElement;
    if (enclosing is! InterfaceElement) return false;
    if (enclosing.library.uri.scheme != 'dart') return false;
    // Iterable itself or any subtype (List, Set, ...): defer to the
    // receiver-type allowlist below.
    if (enclosing.thisType.isDartCoreIterable) return false;
    for (final InterfaceType s in enclosing.allSupertypes) {
      if (s.isDartCoreIterable) return false;
    }
    // Stream getters (length/first/last/...) return a new Future that
    // subscribes each time — repeated reads are not a plain recompute.
    // Only the getter DECLARED on Stream is excluded. Do not walk supertypes:
    // `dart:io` `HttpRequest` implements `Stream<Uint8List>`, so a supertype
    // check wrongly excluded `HttpRequest.method` (the original bug). Stream
    // members inherited by a subtype resolve to Stream's own element, so they
    // are still caught here.
    if (enclosing.name == 'Stream') return false;
    return true;
  }

  /// True when [element]/[receiver] together prove the read is a `dart:core`
  /// O(1) accessor that is never worth caching:
  ///
  /// * [_knownCheapCollectionGetterNames] (`length`, `isEmpty`, ...) ONLY when
  ///   [receiver]'s static type is exactly `List`/`String`/`Set`/`Map` —
  ///   checked via the receiver type, not the getter's declaring class,
  ///   because `List`/`Set` inherit several of these from `Iterable` and a
  ///   lazy `Iterable` (e.g. a `.where(...)` result) resolves to the exact
  ///   same declared getter while genuinely being O(n) per read.
  /// * `hashCode` ONLY when it resolves to `Object`'s own declaration (i.e.
  ///   not overridden) — an unoverridden `hashCode` is the cheap identity
  ///   hash; a class that overrides it with an expensive computation
  ///   resolves to that subclass's element instead, so it is unaffected and
  ///   still tracked.
  static bool _isKnownCheapGetter(Element? element, Expression? receiver) {
    if (element is! GetterElement) return false;

    // Bug fix (false positive on `HttpRequest.method`): getters declared in a
    // `dart:` SDK library (HttpRequest.method/uri/headers, Uri.path, ...) are
    // plain accessors over stored state. Flagging repeated reads of them is
    // noise and caching adds nothing. The only SDK getters that are genuinely
    // costly are lazy Iterable/Stream ones (O(n) per read), so those are
    // excluded from this exemption and stay tracked.
    if (_isCheapSdkGetter(element)) return true;

    if (element.name == 'hashCode') {
      final Element? enclosing = element.enclosingElement;
      return enclosing is InterfaceElement &&
          enclosing.thisType.isDartCoreObject;
    }

    if (!_knownCheapCollectionGetterNames.contains(element.name)) {
      return false;
    }
    final DartType? receiverType = receiver?.staticType;
    if (receiverType == null) return false;
    return receiverType.isDartCoreList ||
        receiverType.isDartCoreString ||
        receiverType.isDartCoreSet ||
        receiverType.isDartCoreMap;
  }
}

/// Warns when widget tree depth is excessive.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Very deep widget trees can cause performance issues and
/// are hard to maintain.
///
/// **BAD:**
/// ```dart
/// Container(
///   child: Padding(
///     child: Column(
///       children: [
///         Row(
///           children: [
///             Expanded(
///               child: Container(
///                 child: Text('Too deep!'),
///               ),
///             ),
///           ],
///         ),
///       ],
///     ),
///   ),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// // Extract into separate widgets
/// MyContentWidget()
/// ```
class AvoidExcessiveWidgetDepthRule extends SaropaLintRule {
  AvoidExcessiveWidgetDepthRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_excessive_widget_depth',
    '[avoid_excessive_widget_depth] Deep widget nesting rebuilds entire '
        'subtree on changes, hurting performance and making code hard to maintain. {v2}',
    correctionMessage:
        'Extract nested widgets into separate widget classes for better performance.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const int _maxDepth = 10;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      int maxFound = 0;
      AstNode? deepestNode;

      node.body.visitChildren(
        _DepthVisitor((int depth, AstNode foundNode) {
          if (depth > maxFound) {
            maxFound = depth;
            deepestNode = foundNode;
          }
        }),
      );

      if (maxFound > _maxDepth && deepestNode != null) {
        reporter.atNode(deepestNode!, code);
      }
    });
  }
}

class _DepthVisitor extends RecursiveAstVisitor<void> {
  _DepthVisitor(this.onDepth, [this.currentDepth = 0]);

  final void Function(int, AstNode) onDepth;
  final int currentDepth;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final int newDepth = currentDepth + 1;
    onDepth(newDepth, node);

    // Continue with increased depth for child arguments
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'child') {
        arg.argumentExpression.visitChildren(_DepthVisitor(onDepth, newDepth));
      } else if (arg is NamedArgument && arg.name.lexeme == 'children') {
        arg.argumentExpression.visitChildren(_DepthVisitor(onDepth, newDepth));
      }
    }
  }
}

/// Warns when large lists don't specify itemExtent.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// For lists with many items, specifying itemExtent improves
/// scrolling performance significantly.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: 10000,
///   itemBuilder: (context, index) => ListTile(...),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemCount: 10000,
///   itemExtent: 56.0, // Fixed height
///   itemBuilder: (context, index) => ListTile(...),
/// )
/// ```
class RequireItemExtentForLargeListsRule extends SaropaLintRule {
  RequireItemExtentForLargeListsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_item_extent_for_large_lists',
    '[require_item_extent_for_large_lists] ListView with many items but no itemExtent, itemExtentBuilder, or prototypeItem forces Flutter to lay out every child widget to calculate scroll extent. This causes expensive initial rendering, prevents efficient jump-to-index operations, and degrades scroll bar accuracy, resulting in slow list initialization and janky scrolling. {v6}',
    correctionMessage:
        'Add itemExtent for uniform height, prototypeItem for a representative size, or itemExtentBuilder (Flutter 3.16+) when extents vary by index.',
    severity: DiagnosticSeverity.INFO,
  );

  static const int _largeListThreshold = 100;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'ListView') return;

      // Check if it's a builder constructor
      final String? namedConstructor = node.constructorName.name?.name;
      if (namedConstructor != 'builder' && namedConstructor != 'separated') {
        return;
      }

      bool hasItemExtent = false;
      bool hasPrototypeItem = false;
      int? itemCount;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String name = arg.name.lexeme;
          if (name == 'itemExtent' || name == 'itemExtentBuilder') {
            hasItemExtent = true;
          }
          if (name == 'prototypeItem') {
            hasPrototypeItem = true;
          }
          if (name == 'itemCount') {
            final expr = arg.argumentExpression;
            if (expr is IntegerLiteral) {
              itemCount = expr.value;
            }
          }
        }
      }

      if (!hasItemExtent &&
          !hasPrototypeItem &&
          itemCount != null &&
          itemCount > _largeListThreshold) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }
}

/// Warns when images should be precached for smooth display.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Large images displayed immediately after navigation can cause
/// visible loading delays. Use precacheImage for critical images.
///
/// **BAD:**
/// ```dart
/// // In build method
/// Image.asset('assets/hero_image.png')
/// ```
///
/// **GOOD:**
/// ```dart
/// // In didChangeDependencies
/// precacheImage(AssetImage('assets/hero_image.png'), context);
///
/// // In build
/// Image.asset('assets/hero_image.png')
/// ```
class PreferImagePrecacheRule extends SaropaLintRule {
  PreferImagePrecacheRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_image_precache',
    '[prefer_image_precache] Large images without precaching cause visible '
        'loading delays and layout shifts when they appear on screen. {v5}',
    correctionMessage:
        'Use precacheImage() in didChangeDependencies for smoother UX.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _heroIndicators = <String>{
    'hero',
    'banner',
    'cover',
    'splash',
    'background',
    'header',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? constructorName = node.constructorName.type.element?.name;
      if (constructorName != 'Image') return;

      final String? namedConstructor = node.constructorName.name?.name;
      if (namedConstructor != 'asset' && namedConstructor != 'network') return;

      // Check if in build method
      final MethodDeclaration? method = node
          .thisOrAncestorOfType<MethodDeclaration>();
      if (method == null || method.name.lexeme != 'build') return;

      // Check if image name suggests it's a hero/important image
      if (node.argumentList.arguments.isEmpty) return;

      final Argument firstArg = node.argumentList.arguments.first;
      final String argSource = firstArg.toSource().toLowerCase();

      for (final String indicator in _heroIndicators) {
        if (argSource.contains(indicator)) {
          reporter.atNode(node.constructorName, code);
          return;
        }
      }
    });
  }
}

/// Warns when ScrollController is created in build method.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Controllers created in build will be recreated on every rebuild,
/// losing scroll position and causing memory leaks.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final controller = ScrollController();
///   return ListView(controller: controller);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// late final ScrollController _controller = ScrollController();
///
/// Widget build(BuildContext context) {
///   return ListView(controller: _controller);
/// }
/// ```
class AvoidControllerInBuildRule extends SaropaLintRule {
  AvoidControllerInBuildRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_controller_in_build',
    '[avoid_controller_in_build] Creating controllers (e.g., TextEditingController, AnimationController) inside the build() method causes a new instance to be created on every rebuild. This leads to memory leaks, lost state, and degraded performance, as old controllers are never disposed. {v5}',
    correctionMessage:
        'Always create controllers as class fields in your State class and dispose of them in the dispose() method to prevent leaks and ensure proper resource management.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _controllerTypes = <String>{
    'ScrollController',
    'PageController',
    'TabController',
    'TextEditingController',
    'AnimationController',
    'FocusNode',
    'StreamController',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      node.body.visitChildren(
        _ControllerCreationVisitor(reporter, code, _controllerTypes),
      );
    });
  }
}

class _ControllerCreationVisitor extends RecursiveAstVisitor<void> {
  _ControllerCreationVisitor(this.reporter, this.code, this.controllerTypes);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final Set<String> controllerTypes;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String? typeName = node.constructorName.type.element?.name;
    if (typeName != null && controllerTypes.contains(typeName)) {
      reporter.atNode(node);
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when setState is called during build.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Alias: avoid_set_state_in_build, setstate_in_build, no_setstate_in_build
///
/// Calling setState during build causes infinite rebuild loops.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   if (condition) {
///     setState(() { /* ... */ }); // Causes infinite loop!
///   }
///   return Container();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   if (condition) {
///     WidgetsBinding.instance.addPostFrameCallback((_) {
///       setState(() { /* ... */ });
///     });
///   }
///   return Container();
/// }
/// ```
class AvoidSetStateInBuildRule extends SaropaLintRule {
  AvoidSetStateInBuildRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_setstate_in_build',
    '[avoid_setstate_in_build] Calling setState inside the build() method causes the widget to rebuild recursively, leading to stack overflows, app crashes, and unpredictable UI behavior. This makes your app unstable and difficult to debug. Always trigger state changes outside build(). {v6}',
    correctionMessage:
        'Move setState calls to event handlers or use WidgetsBinding.instance.addPostFrameCallback to schedule state changes after build completes.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      node.body.visitChildren(_SetStateVisitor(reporter, code));
    });
  }
}

class _SetStateVisitor extends RecursiveAstVisitor<void> {
  _SetStateVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  // Closures (FunctionExpression) defer execution to whenever the framework
  // chooses to invoke them — event delivery (`onTap:`, `onPressed:`,
  // `onChanged:`), timers, animation ticks, post-frame callbacks, `Future.then`
  // continuations, etc. They are NOT executed during the current build pass
  // even though their bodies are lexically inside `build()`.
  //
  // Skipping the entire `FunctionExpression` subtree is the conventional
  // pattern for "synchronous-execution" detection rules. It also subsumes
  // every special-case (addPostFrameCallback, then, Future, scheduleMicrotask,
  // GestureDetector callbacks bound via NamedArgument, etc.) that the
  // previous `walk-up` logic tried — and missed — to enumerate. See
  // bugs/avoid_setstate_in_build_false_positive_setstate_inside_event_handler_closure.md.
  @override
  void visitFunctionExpression(FunctionExpression node) {
    return;
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'setState') {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when string concatenation is used inside loops.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v3
///
/// String concatenation with + creates new String objects each iteration.
/// Use StringBuffer for building strings in loops.
///
/// Example of **bad** code:
/// ```dart
/// String result = '';
/// for (final item in items) {
///   result = result + item.name;  // Creates new String each time
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// final buffer = StringBuffer();
/// for (final item in items) {
///   buffer.write(item.name);
/// }
/// final result = buffer.toString();
/// ```
class AvoidStringConcatenationLoopRule extends SaropaLintRule {
  AvoidStringConcatenationLoopRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_string_concatenation_loop',
    '[avoid_string_concatenation_loop] Each += creates new String object, '
        'causing O(n²) memory allocations in loops. {v3}',
    correctionMessage: 'Use StringBuffer for building strings in loops.',
    severity: DiagnosticSeverity.INFO,
  );

  static final List<RegExp> _stringOpSourceRegex = [
    RegExp(r"'"),
    RegExp(r'"'),
    RegExp(r'string', caseSensitive: false),
    RegExp(r'\bname\b'),
    RegExp(r'\btext\b'),
    RegExp(r'\bmessage\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      // Check for string + operator
      if (node.operator.type != TokenType.PLUS) return;

      // Check if we're inside a loop
      if (!_isInsideLoop(node)) return;

      // Only flag a genuine accumulator: `s = s + x` (or `s = x + s`) where the
      // assignment target is one of the `+` operands and is read back each
      // iteration. A per-element transform — `.map((e) => e + suffix)`, a fresh
      // per-iteration local, a `RegExp(r'\s*' + escaped)` argument — produces a
      // NEW string each pass (O(n) total, StringBuffer inapplicable), not the
      // O(n^2) accumulation this rule targets, and has no such accumulator.
      final AstNode? parent = node.parent;
      if (parent is! AssignmentExpression) return;
      if (parent.rightHandSide != node) return;
      if (parent.operator.type != TokenType.EQ) return;
      final String targetSource = parent.leftHandSide.toSource();
      if (targetSource != node.leftOperand.toSource() &&
          targetSource != node.rightOperand.toSource()) {
        return;
      }

      // Check if operands look like strings
      final String source = node.toSource();
      if (_looksLikeStringOperation(source)) {
        reporter.atNode(node);
      }
    });

    context.addAssignmentExpression((AssignmentExpression node) {
      // Check for += operator
      if (node.operator.type != TokenType.PLUS_EQ) return;

      // Check if we're inside a loop
      if (!_isInsideLoop(node)) return;

      // Require the accumulator to ACTUALLY be a String. The previous
      // variable-name heuristic ("result"/"output"/"buffer"/"message") flagged
      // numeric accumulators like `total += count` or `resultMap[k] += n` as
      // O(n^2) string concat — a false positive, since numeric `+=` is O(1) and
      // StringBuffer is inapplicable. Only `String += ...` allocates a new
      // String per iteration, which is the O(n^2) pattern this rule targets.
      //
      // Use `readType` (the type read back from the target before the compound
      // op) rather than `leftHandSide.staticType`: an assignment target is in a
      // WRITE context, so its `staticType` is often null, whereas `readType`
      // carries the resolved String type of the accumulator being read each pass.
      final DartType? targetType = node.readType;
      if (targetType == null || !targetType.isDartCoreString) return;

      // A per-iteration local (declared inside the nearest enclosing loop) is
      // re-created each pass and is not an accumulator.
      if (isDeclaredInsideNearestLoop(node)) return;

      // `s += buffer.toString()` drains a StringBuffer (the recommended fix).
      if (isStringBufferDrain(node)) return;

      reporter.atNode(node);
    });
  }

  bool _isInsideLoop(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ForStatement ||
          current is ForElement ||
          current is WhileStatement ||
          current is DoStatement ||
          current is ForEachParts) {
        return true;
      }
      // Check for .forEach, .map, etc.
      if (current is MethodInvocation) {
        final String name = current.methodName.name;
        if (name == 'forEach' || name == 'map' || name == 'reduce') {
          return true;
        }
      }
      current = current.parent;
    }
    return false;
  }

  bool _looksLikeStringOperation(String source) {
    return _stringOpSourceRegex.any((re) => re.hasMatch(source));
  }
}

/// Warns when scroll listener is added in build method.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Adding listeners in build() causes multiple subscriptions on every rebuild,
/// leading to memory leaks and performance issues.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   scrollController.addListener(() {
///     print('Scrolled!');
///   });
///   return ListView(controller: scrollController);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   scrollController.addListener(_onScroll);
/// }
///
/// void _onScroll() { print('Scrolled!'); }
///
/// Widget build(BuildContext context) {
///   return ListView(controller: scrollController);
/// }
/// ```
class AvoidScrollListenerInBuildRule extends SaropaLintRule {
  AvoidScrollListenerInBuildRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_scroll_listener_in_build',
    '[avoid_scroll_listener_in_build] Scroll listener registered in build() accumulates duplicate subscriptions on every widget rebuild. Each rebuild adds another listener that is never removed, causing memory leaks, duplicate callback executions, and progressively degrading scroll performance as listeners compound over the widget lifecycle. {v2}',
    correctionMessage:
        'Register the scroll listener once in initState() and remove it in dispose() to prevent listener accumulation across widget rebuilds.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      node.body.visitChildren(_AddListenerVisitor(reporter, code));
    });
  }
}

class _AddListenerVisitor extends RecursiveAstVisitor<void> {
  _AddListenerVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String methodName = node.methodName.name;
    if (methodName == 'addListener' || methodName == 'addStatusListener') {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when ValueListenableBuilder could simplify state management.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v4
///
/// For single values that need to trigger rebuilds, ValueListenableBuilder
/// is more efficient than StatefulWidget + setState.
///
/// Skips `Future`/`Stream`-typed state fields: those back
/// FutureBuilder/StreamBuilder and use setState to invalidate-and-re-fetch,
/// which ValueListenableBuilder cannot express.
///
/// **BAD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   int _counter = 0;
///
///   Widget build(BuildContext context) {
///     return Text('$_counter');
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// final _counter = ValueNotifier<int>(0);
///
/// Widget build(BuildContext context) {
///   return ValueListenableBuilder<int>(
///     valueListenable: _counter,
///     builder: (context, value, child) => Text('$value'),
///   );
/// }
/// ```
class PreferValueListenableBuilderRule extends SaropaLintRule {
  PreferValueListenableBuilderRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_value_listenable_builder',
    '[prefer_value_listenable_builder] Simple single-value state managed with setState causes the entire widget subtree to rebuild on every change. ValueListenableBuilder isolates rebuilds to only the affected subtree, significantly reducing unnecessary widget tree comparisons, improving frame rendering performance, and lowering battery consumption. {v4}',
    correctionMessage:
        'Replace setState with a ValueNotifier field and wrap the dependent UI in ValueListenableBuilder to isolate rebuilds to only the affected subtree.',
    severity: DiagnosticSeverity.INFO,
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

      final NamedType superclass = extendsClause.superclass;
      if (superclass.name.lexeme != 'State') return;
      if (superclass.typeArguments == null) return;

      // First pass: collect the names of non-static fields, split by mutability.
      // `finalFieldNames` feeds the in-place-mutation guard below. The
      // non-final names are needed up front because the setState bodies are
      // walked before the fields are counted (declaration order is not
      // guaranteed — methods may precede fields), and the assignment collector
      // must intersect against real field names rather than closure locals.
      final Set<String> finalFieldNames = <String>{};
      final Set<String> nonFinalFieldNames = <String>{};
      bool hasAsyncBuilderField = false;
      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration && !member.isStatic) {
          if (_isAsyncBuilderCacheType(member.fields.type)) {
            hasAsyncBuilderField = true;
          }
          final Set<String> target = member.fields.isFinal
              ? finalFieldNames
              : nonFinalFieldNames;
          for (final VariableDeclaration variable in member.fields.variables) {
            target.add(variable.name.lexeme);
          }
        }
      }

      // Hypothesis B: a State that declares ANY Future/Stream field is a
      // FutureBuilder/StreamBuilder host. Its primary rebuild driver is the
      // async builder, and the lone non-final scalar is almost always a
      // companion (page count, re-fetch key, in-flight lock), never the single
      // synchronous display value the rule targets. Bail, mirroring the
      // mutatesFinalField / hasBareSetState guards below.
      if (hasAsyncBuilderField) return;

      // Hypothesis C: a State that manually wires an external Listenable
      // (`widget.x.addListener(...)`) is driven by that listenable, not the
      // scalar — and it usually listens manually PRECISELY because a
      // ValueListenableBuilder cannot express the diff-suppression it needs
      // (e.g. a per-minute clock that drops 59 of 60 ticks). The suggested
      // refactor would make it strictly worse, so bail.
      final _AddListenerDetector listenerDetector = _AddListenerDetector();
      node.accept(listenerDetector);
      if (listenerDetector.found) return;

      // Second pass: walk every method body to count setState calls, detect
      // in-place mutation of a `final` collection, and collect the names of
      // non-final fields *reassigned* inside a setState callback.
      int setStateCallCount = 0;
      bool mutatesFinalField = false;
      bool hasBareSetState = false;
      bool hasAsyncSetState = false;
      final Set<String> fieldsAssignedInSetState = <String>{};

      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration) {
          final int setStateBefore = setStateCallCount;
          member.body.visitChildren(
            _SetStateCounterVisitor(
              () => setStateCallCount++,
              finalFieldNames,
              () => mutatesFinalField = true,
              nonFinalFieldNames,
              fieldsAssignedInSetState,
              () => hasBareSetState = true,
            ),
          );
          // Hypothesis A: a setState inside an `async` method body assigns an
          // ASYNC-LOADED value (e.g. `setState(() => _dbCount = await ...)` in
          // an async initState helper). A ValueNotifier cannot remove the async
          // load, so the suggested refactor does not apply.
          if (member.body.isAsynchronous &&
              setStateCallCount > setStateBefore) {
            hasAsyncSetState = true;
          }
        }
      }

      // A `final` collection mutated in place and republished via setState is a
      // second, independent state. ValueListenableBuilder<T> exposes exactly
      // one value, so the suggested single-notifier refactor would silently
      // drop the mutated-collection state. Bail out. See bugs/
      // prefer_value_listenable_builder_false_positive_inplace_mutation_
      // final_collection.md.
      if (mutatesFinalField) return;

      // A `setState` whose callback assigns no non-final field is a bare
      // rebuild signal: it republishes state that lives elsewhere — a `final`
      // TextEditingController / ScrollController / Listenable read in build(),
      // or a parent value — rather than the one non-final display field the
      // heuristic counts. That hidden state is a second, independent rebuild
      // trigger a single ValueListenableBuilder<T> cannot model, so the
      // suggested refactor would silently drop it (and an always-present
      // builder slot can inject a spurious gap in a `spacing:`-ed Column).
      // Bail out, mirroring the in-place-mutated `final` collection guard
      // above. The common safe-setState wrapper (`setState(() => cb?.call())`)
      // is also bare and lands here. See bugs/prefer_value_listenable_builder_
      // false_positive_controller_backed_state_bare_setstate.md.
      if (hasBareSetState) return;

      // Third pass: count the non-final fields that represent genuine
      // single-value display state.
      int stateFieldCount = 0;
      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration &&
            !member.isStatic &&
            !member.fields.isFinal) {
          // Skip Future/Stream-typed fields. These are the cached-async idiom
          // backing FutureBuilder/StreamBuilder, where setState exists to
          // invalidate and re-fetch (e.g. `_future = null`), not to publish a
          // synchronous display value. ValueListenableBuilder cannot express
          // "re-run an async fetch", so suggesting it here is a false positive.
          // See bugs/prefer_value_listenable_builder_false_positive_future_
          // cache.md.
          if (_isAsyncBuilderCacheType(member.fields.type)) {
            continue;
          }
          // Skip fields never reassigned inside a setState callback. A cached
          // FutureBuilder commonly carries a non-Future cache-key companion
          // (e.g. `List<String>? _lastKeys` paired with a `Future` field) that
          // is mutated only in plain helper methods to invalidate the cache,
          // never via `setState(() => field = x)`. Such a field is not the
          // synchronous display value the rule targets, so counting it trips a
          // false positive on the FutureBuilder cache idiom. See bugs/prefer_
          // value_listenable_builder_false_positive_future_cache_key_companion_
          // field.md.
          final bool reassignedInSetState = member.fields.variables.any(
            (VariableDeclaration v) =>
                fieldsAssignedInSetState.contains(v.name.lexeme),
          );
          if (!reassignedInSetState) {
            continue;
          }
          stateFieldCount++;
        }
      }

      // Suggest ValueListenableBuilder if state is very simple
      // (1 field with few setState calls) and not async-loaded.
      if (stateFieldCount == 1 &&
          setStateCallCount >= 1 &&
          setStateCallCount <= 3 &&
          !hasAsyncSetState) {
        reporter.atToken(node.nameToken, code);
      }
    });
  }

  /// Returns true when [type] is a `Future`/`Stream` (raw or parameterized).
  ///
  /// Uses the syntactic type name so the check works without resolution: a
  /// state field declared `Future<int>?` / `Stream<T>` is the async-builder
  /// cache idiom, not a ValueListenable-able display value.
  static bool _isAsyncBuilderCacheType(TypeAnnotation? type) {
    if (type is! NamedType) return false;
    final String name = type.name.lexeme;
    return name == 'Future' || name == 'Stream';
  }
}

/// Detects whether a class manually wires an external Listenable via
/// `addListener(...)` — the signal that its rebuilds are listenable-driven, not
/// scalar-driven (Hypothesis C for prefer_value_listenable_builder).
class _AddListenerDetector extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'addListener') found = true;
    super.visitMethodInvocation(node);
  }
}

class _SetStateCounterVisitor extends RecursiveAstVisitor<void> {
  _SetStateCounterVisitor(
    this.onSetState,
    this.finalFieldNames,
    this.onFinalFieldMutated,
    this.nonFinalFieldNames,
    this.fieldsAssignedInSetState,
    this.onBareSetState,
  );

  final void Function() onSetState;

  /// Names of the class's non-static `final` fields. A mutating call against
  /// one of these inside a setState callback signals hidden collection state.
  final Set<String> finalFieldNames;
  final void Function() onFinalFieldMutated;

  /// Names of the class's non-static non-final fields. Used to filter the
  /// assignment collector so closure locals sharing a name are not recorded.
  final Set<String> nonFinalFieldNames;

  /// Output set: non-final field names reassigned inside a setState callback.
  final Set<String> fieldsAssignedInSetState;

  /// Fires when a `setState` callback assigns no non-final field — a bare
  /// rebuild signal for state that lives outside the counted fields (a `final`
  /// controller/Listenable, a parent value). Signals the State is not the
  /// single-value shape the rule targets.
  final void Function() onBareSetState;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'setState') {
      onSetState();
      // Scan the setState callback for in-place mutation of a `final` field;
      // such a field is a second state the field-count heuristic misses.
      node.argumentList.visitChildren(
        _FinalFieldMutationVisitor(finalFieldNames, onFinalFieldMutated),
      );
      // Collect non-final fields reassigned in the callback — only these are
      // the synchronous display values the rule targets. A tear-off argument
      // (`setState(_reinit)`) carries no assignment expressions in its body
      // here, so a field assigned only inside such a helper is intentionally
      // not collected; that is what exempts the FutureBuilder cache-key idiom.
      // Collect into a per-call set first so an empty result identifies this
      // invocation as a bare rebuild (assigns no non-final field).
      final Set<String> assignedHere = <String>{};
      node.argumentList.visitChildren(
        _SetStateAssignmentCollector(nonFinalFieldNames, assignedHere),
      );
      fieldsAssignedInSetState.addAll(assignedHere);
      if (assignedHere.isEmpty) {
        onBareSetState();
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Collects the names of non-final fields reassigned (`=`, compound assignment,
/// or `++`/`--`) inside a setState callback. A field reassigned this way is the
/// synchronous display value `prefer_value_listenable_builder` targets; a field
/// that never appears here (e.g. a FutureBuilder cache key mutated only in a
/// plain helper) is not, and must not be counted toward the single-field gate.
/// In-place index mutation (`_list[i] = v`) is intentionally excluded: it
/// mutates the field's contents, not the field, mirroring the `final`-collection
/// guard. See bugs/prefer_value_listenable_builder_false_positive_future_cache_
/// key_companion_field.md.
class _SetStateAssignmentCollector extends RecursiveAstVisitor<void> {
  _SetStateAssignmentCollector(this.nonFinalFieldNames, this.assigned);

  final Set<String> nonFinalFieldNames;
  final Set<String> assigned;

  void _record(Expression? target) {
    if (target is SimpleIdentifier &&
        nonFinalFieldNames.contains(target.name)) {
      assigned.add(target.name);
    }
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // `_field = x`, `_field += x`, `_field ??= x` — reassignment of the field
    // itself. `_list[i] = v` has an IndexExpression lhs and is skipped by
    // _record (not a SimpleIdentifier).
    _record(node.leftHandSide);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    // `_field++` / `_field--` reassign the field; `_field!` (also a postfix)
    // only reads it, so guard on the operator.
    final String op = node.operator.lexeme;
    if (op == '++' || op == '--') {
      _record(node.operand);
    }
    super.visitPostfixExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    // `++_field` / `--_field` reassign; `!_field`, `-_field`, `~_field` only
    // read it, so guard on the operator.
    final String op = node.operator.lexeme;
    if (op == '++' || op == '--') {
      _record(node.operand);
    }
    super.visitPrefixExpression(node);
  }
}

/// Detects in-place mutation of a `final` collection field within a setState
/// callback: a method call like `_selected.add(x)` / `_map.clear()` or an
/// index-assignment like `_map[k] = v`. Either pattern means the `final` field
/// carries live UI state that `prefer_value_listenable_builder`'s non-final
/// field count cannot see.
class _FinalFieldMutationVisitor extends RecursiveAstVisitor<void> {
  _FinalFieldMutationVisitor(this.finalFieldNames, this.onMutation);

  final Set<String> finalFieldNames;
  final void Function() onMutation;

  /// Mutating members of `List`/`Set`/`Map`. Read-only members (`contains`,
  /// `where`, `map`, …) are intentionally absent so a `final` collection that
  /// is only *read* in setState does not suppress the lint.
  static const Set<String> _mutatingMethods = <String>{
    'add',
    'addAll',
    'insert',
    'insertAll',
    'remove',
    'removeAt',
    'removeLast',
    'removeRange',
    'removeWhere',
    'retainWhere',
    'clear',
    'setAll',
    'setRange',
    'fillRange',
    'replaceRange',
    'sort',
    'shuffle',
    'putIfAbsent',
    'update',
    'updateAll',
    'addEntries',
  };

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final Expression? target = node.target;
    if (target is SimpleIdentifier &&
        finalFieldNames.contains(target.name) &&
        _mutatingMethods.contains(node.methodName.name)) {
      onMutation();
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // `_map[k] = v` / `_list[i] = v` — index-assignment into a final field.
    final Expression lhs = node.leftHandSide;
    if (lhs is IndexExpression) {
      final Expression? indexTarget = lhs.target;
      if (indexTarget is SimpleIdentifier &&
          finalFieldNames.contains(indexTarget.name)) {
        onMutation();
      }
    }
    super.visitAssignmentExpression(node);
  }
}

/// Warns when GlobalKey is overused or misused.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// GlobalKeys are expensive - they persist across rebuilds and maintain
/// global state. Only use them when absolutely necessary (Form validation,
/// accessing state from outside, etc.).
///
/// **BAD:**
/// ```dart
/// // Using GlobalKey for styling or simple references
/// final _containerKey = GlobalKey();
/// final _textKey = GlobalKey();
/// final _buttonKey = GlobalKey();
/// ```
///
/// **GOOD:**
/// ```dart
/// // Only use GlobalKey when needed
/// final _formKey = GlobalKey<FormState>();
///
/// // Use ObjectKey or ValueKey for list items
/// ListView.builder(
///   itemBuilder: (_, i) => ListTile(key: ValueKey(items[i].id)),
/// )
/// ```
class AvoidGlobalKeyMisuseRule extends SaropaLintRule {
  AvoidGlobalKeyMisuseRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_global_key_misuse',
    '[avoid_global_key_misuse] Multiple GlobalKey instances in a single class indicate overuse of an expensive mechanism. Each GlobalKey prevents Flutter from efficiently diffing the widget tree, forces cross-tree reference tracking, and can cause unexpected widget reparenting that corrupts state and degrades rendering performance. {v2}',
    correctionMessage:
        'Use ValueKey or ObjectKey for list item identification. Reserve GlobalKey only for Form validation, accessing widget state, or navigator operations.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Count GlobalKey fields
      final List<VariableDeclaration> globalKeyFields = <VariableDeclaration>[];
      final globalKeyRegex = RegExp(r'\bGlobalKey\b');

      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration) {
          for (final VariableDeclaration variable in member.fields.variables) {
            final String? typeName = member.fields.type?.toSource();
            if (typeName != null && globalKeyRegex.hasMatch(typeName)) {
              globalKeyFields.add(variable);
            }
            // Also check initializer
            final Expression? init = variable.initializer;
            if (init is InstanceCreationExpression) {
              final String initType = init.constructorName.type.name.lexeme;
              if (initType == 'GlobalKey') {
                if (!globalKeyFields.contains(variable)) {
                  globalKeyFields.add(variable);
                }
              }
            }
          }
        }
      }

      // Warn if more than 2 GlobalKeys (likely overuse)
      if (globalKeyFields.length > 2) {
        reporter.atToken(node.nameToken, code);
      }
    });
  }
}

/// Warns when complex animations don't use RepaintBoundary.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// RepaintBoundary isolates paint operations, preventing expensive
/// repaints from affecting the entire widget tree.
///
/// **BAD:**
/// ```dart
/// Stack(
///   children: [
///     AnimatedBuilder(
///       animation: _controller,
///       builder: (_, __) => Transform.rotate(
///         angle: _controller.value * 2 * pi,
///         child: ComplexWidget(),
///       ),
///     ),
///     StaticContent(),
///   ],
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Stack(
///   children: [
///     RepaintBoundary(
///       child: AnimatedBuilder(
///         animation: _controller,
///         builder: (_, __) => Transform.rotate(
///           angle: _controller.value * 2 * pi,
///           child: ComplexWidget(),
///         ),
///       ),
///     ),
///     StaticContent(),
///   ],
/// )
/// ```
class RequireRepaintBoundaryRule extends SaropaLintRule {
  RequireRepaintBoundaryRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_repaint_boundary',
    '[require_repaint_boundary] When animating complex widgets without a RepaintBoundary, the entire widget subtree is repainted on every frame, causing jank, dropped frames, and high CPU/GPU usage. This degrades performance, especially in lists or nested animations. {v2}',
    correctionMessage:
        'Wrap the animated widget or subtree with a RepaintBoundary to isolate repaints and improve performance.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _animatedWidgets = <String>{
    'AnimatedBuilder',
    'AnimatedWidget',
    'Transform',
    'RotationTransition',
    'ScaleTransition',
    'SlideTransition',
    'FadeTransition',
    'AnimatedOpacity',
    'AnimatedRotation',
    'AnimatedScale',
    'AnimatedSlide',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? typeName = node.constructorName.type.element?.name;
      if (typeName == null || !_animatedWidgets.contains(typeName)) return;

      // Check if wrapped in RepaintBoundary
      AstNode? current = node.parent;
      int depth = 0;
      bool hasRepaintBoundary = false;

      while (current != null && depth < 5) {
        if (current is InstanceCreationExpression) {
          final String? parentType = current.constructorName.type.element?.name;
          if (parentType == 'RepaintBoundary') {
            hasRepaintBoundary = true;
            break;
          }
        }
        current = current.parent;
        depth++;
      }

      // Only report if inside Stack or complex layout (where isolation matters)
      if (!hasRepaintBoundary) {
        AstNode? parent = node.parent;
        while (parent != null) {
          if (parent is InstanceCreationExpression) {
            final String? parentType =
                parent.constructorName.type.element?.name;
            if (parentType == 'Stack' ||
                parentType == 'CustomMultiChildLayout') {
              reporter.atNode(node.constructorName, code);
              return;
            }
          }
          parent = parent.parent;
        }
      }
    });
  }
}

/// Warns when TextSpan is created in build method.
///
/// Since: v1.7.0 | Updated: v4.13.0 | Rule version: v4
///
/// TextSpan objects created in build() cannot be cached by Flutter's
/// rendering pipeline, causing unnecessary text layout calculations.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return RichText(
///     text: TextSpan(
///       children: [
///         TextSpan(text: 'Hello ', style: TextStyle(color: Colors.black)),
///         TextSpan(text: 'World', style: TextStyle(color: Colors.blue)),
///       ],
///     ),
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// // Cache as static const or class field
/// static const _textSpan = TextSpan(
///   children: [
///     TextSpan(text: 'Hello ', style: TextStyle(color: Colors.black)),
///     TextSpan(text: 'World', style: TextStyle(color: Colors.blue)),
///   ],
/// );
///
/// Widget build(BuildContext context) {
///   return RichText(text: _textSpan);
/// }
/// ```
class AvoidTextSpanInBuildRule extends SaropaLintRule {
  AvoidTextSpanInBuildRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_text_span_in_build',
    '[avoid_text_span_in_build] TextSpan recreated inside the build() method forces the Flutter rendering pipeline to recalculate expensive text layout metrics on every widget rebuild. This includes glyph positioning, line breaking, and paragraph layout. The repeated computation causes visible jank during scrolling and animations, especially for RichText with multiple styled spans. {v4}',
    correctionMessage:
        'Cache TextSpan as a final field or extract to a method that returns cached spans.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      node.body.visitChildren(_TextSpanVisitor(reporter, code));
    });
  }
}

class _TextSpanVisitor extends RecursiveAstVisitor<void> {
  _TextSpanVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String typeName = node.constructorName.type.name.lexeme;
    if (typeName == 'TextSpan') {
      // Check if it's a const creation (which is fine)
      if (!node.isConst) {
        // Check if it has children (complex TextSpan worth caching)
        final bool hasChildren = node.argumentList.arguments.any((
          Argument arg,
        ) {
          if (arg is NamedArgument) {
            return arg.name.lexeme == 'children';
          }
          return false;
        });

        if (hasChildren) {
          reporter.atNode(node.constructorName, code);
        }
      }
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when List.from() or toList() copies large collections.
///
/// Since: v1.3.0 | Updated: v5.0.0 | Rule version: v4
///
/// These methods copy all elements to a new list, which is expensive
/// for large collections. Consider using lazy operations instead.
///
/// **Exemptions**:
/// - `List<T>.from()` with explicit type arguments (type-casting pattern)
/// - `.toList()` when the result is returned, assigned, or in an assignment
///   (structurally required — the caller needs a concrete List)
///
/// Example of **bad** code:
/// ```dart
/// final copy = List.from(largeList);  // No type args — gratuitous
/// ```
///
/// Example of **good** code:
/// ```dart
/// // Lazy operations
/// final filtered = largeList.where((e) => e > 0);
/// // Type-casting (exempt)
/// final typed = List<int>.from(dynamicList);
/// // Required by return type (exempt)
/// List<int> getPositive() => list.where((e) => e > 0).toList();
/// ```
class AvoidLargeListCopyRule extends SaropaLintRule {
  AvoidLargeListCopyRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_large_list_copy',
    '[avoid_large_list_copy] List.from() and toList() allocate a new list and copy every element, doubling memory consumption for the duration of the operation. For large collections, this triggers garbage collection pauses that freeze the UI and degrade scrolling performance. The unnecessary allocation pressure accumulates rapidly in loops or frequently called methods. List<T>.from() with type args and structurally-required .toList() are exempt. {v4}',
    correctionMessage:
        'Use lazy Iterable operations (like map, where, or take) instead of copying large lists, unless a full copy is required. If you must copy, document why to help maintainers understand the performance tradeoff.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check for List.from() — exempt when type arguments present (type cast)
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'List') return;

      final SimpleIdentifier? constructorName = node.constructorName.name;
      if (constructorName?.name != 'from') return;

      // List<T>.from() with explicit type args is a type-casting pattern,
      // not a gratuitous copy — there is no lazy alternative.
      if (node.constructorName.type.typeArguments != null) return;

      reporter.atNode(node.constructorName, code);
    });

    // Check for .toList() after filtering operations
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'toList') return;

      // Only flag when called on a lazy chain
      final Expression? target = node.target;
      if (target is! MethodInvocation) return;
      final String methodName = target.methodName.name;
      // take(N) caps the result at N elements, so take(...).toList() is never
      // a "large" copy by construction — the developer explicitly bounded it.
      // skip(N) keeps the (potentially large) tail, so it stays a trigger.
      if (methodName != 'where' &&
          methodName != 'map' &&
          methodName != 'expand' &&
          methodName != 'skip') {
        return;
      }

      // Exempt when the .toList() result is structurally required
      if (_isToListRequired(node)) return;

      reporter.atNode(node.methodName, code);
    });
  }

  /// Returns true if the .toList() result is used in a context where a
  /// concrete List is required: returned, assigned, passed as an argument,
  /// fed into a method chain, or made the target of a cascade whose sections
  /// (`..sort()`, `..shuffle()`, `..add()`) are List-only mutators absent from
  /// Iterable. Transparent wrappers (parentheses, ternary branches) are
  /// climbed through so the enclosing context — not the wrapper — decides.
  static bool _isToListRequired(MethodInvocation node) {
    // Climb past wrappers that forward their value unchanged so the
    // requirement check sees the nearest semantically meaningful ancestor.
    // Without this, a .toList() that is a cascade target or a ternary branch
    // is judged against the wrapper (CascadeExpression / ConditionalExpression),
    // which matches none of the cases below — a false positive even though a
    // concrete List is structurally unavoidable.
    AstNode current = node;
    AstNode? parent = current.parent;
    while (parent != null) {
      // .toList() (or a wrapper around it) is the target of a cascade. The
      // cascade sections call List-only mutators (..sort()/..shuffle()/..add())
      // that do not exist on Iterable, so a concrete List is required here.
      if (parent is CascadeExpression && parent.target == current) return true;

      // Parentheses and ternary branches do not change whether a List is
      // needed — keep climbing to whatever consumes their value. A named
      // argument (`children: x.toList()`) is also just a transparent wrapper:
      // its parent is the ArgumentList, where a concrete List is required.
      // Without unwrapping NamedArgument the .toList() is judged against the
      // wrapper and fires a false positive on every `children:`-style call.
      //
      // A switch-expression arm and the switch expression itself are likewise
      // transparent: in `List<T> get k => switch (x) { A => i.map().toList() }`
      // the arm value flows to the ExpressionFunctionBody/ReturnStatement that
      // demands a List. Both SwitchExpressionCase and its SwitchExpression
      // parent must be unwrapped — stopping at either judges the .toList()
      // against a node that matches no case below and fires a false positive on
      // every arm (one getter in a downstream project produced ~62 such hits).
      // A record literal is transparent for the same reason: a `.toList()` at a
      // `List<T>` position in `(i.map().toList(), 'x')` flows to the enclosing
      // return/assignment.
      if (parent is ParenthesizedExpression ||
          parent is ConditionalExpression ||
          parent is NamedArgument ||
          parent is RecordLiteralNamedField ||
          parent is SwitchExpressionCase ||
          parent is SwitchExpression ||
          parent is RecordLiteral) {
        current = parent;
        parent = parent.parent;
        continue;
      }
      break;
    }

    // .toList() result is returned — function contract requires List
    if (parent is ReturnStatement) return true;
    if (parent is ExpressionFunctionBody) return true;

    // .toList() is yielded from a sync*/async* generator. When the generator's
    // element type is List<T> the yielded value must be a concrete List, so the
    // copy is structurally required, not avoidable.
    if (parent is YieldStatement) return true;

    // .toList() result is assigned to a variable
    if (parent is VariableDeclaration) return true;

    // .toList() is the expression in an assignment
    if (parent is AssignmentExpression) return true;

    // .toList() result is used in a method chain — downstream method
    // may be defined on List but not Iterable
    if (parent is MethodInvocation && parent.target == current) return true;

    // .toList() result is passed as an argument
    if (parent is ArgumentList) return true;

    // .toList() is an operand of `??` (`x.toList() ?? <T>[]`). The binary
    // expression's result flows to wherever a List was structurally required
    // (return, assignment, argument). The dominant case is a nullable lazy
    // chain with a concrete fallback list; both operands are List-typed, so
    // the .toList() is unavoidable. Restricted to QUESTION_QUESTION so other
    // operators (`==`, etc.) are not silently exempted.
    if (parent is BinaryExpression &&
        parent.operator.type == TokenType.QUESTION_QUESTION) {
      return true;
    }

    // A property/getter is accessed on the .toList() result
    // (`x.toList().nonEmpty`). The getter is defined on List (or a List
    // extension), not Iterable, so the .toList() is required for it to
    // compile. PropertyAccess covers the `a.b.toList().g` form;
    // PrefixedIdentifier covers the simpler `x.toList().g` form.
    if (parent is PropertyAccess && parent.target == current) return true;
    if (parent is PrefixedIdentifier && parent.prefix == current) return true;

    // .toList() is the value of a map literal entry (`{'k': x.map().toList()}`)
    // or an element of a set/map/list literal (`{x.map().toList()}`,
    // `[x.map().toList()]`). The literal's element/value slot expects a
    // concrete List — a lazy Iterable is not a List and is not JSON-encodable,
    // so these `toJson()`-style map values cannot be left lazy. Guard the map
    // entry on `.value` so a (rare) `.toList()` used as a map KEY is not
    // exempted by accident.
    if (parent is MapLiteralEntry && parent.value == current) return true;
    if (parent is SetOrMapLiteral || parent is ListLiteral) return true;

    return false;
  }
}

// ============================================================================
// Batch 11: Additional Performance Rules
// ============================================================================

/// Warns when widgets that could be const are not declared as const.
///
/// Since: v2.7.0 | Updated: v4.13.0 | Rule version: v4
///
/// Widgets that can be const are created once and reused. Without const,
/// Flutter creates new instances on every parent rebuild.
///
/// **BAD:**
/// ```dart
/// Container(
///   child: Text('Hello'), // Could be const
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// Container(
///   child: const Text('Hello'),
/// )
/// ```
class PreferConstWidgetsRule extends SaropaLintRule {
  PreferConstWidgetsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_const_widgets',
    '[prefer_const_widgets] Widget constructor could use const but is recreated on every build() call. Non-const widgets force Flutter to allocate new instances, compare entire subtrees, and perform unnecessary rebuilds. This wastes CPU cycles and battery, degrading frame rendering performance especially in frequently rebuilt parent widgets. {v4}',
    correctionMessage:
        'Add the const keyword to the widget constructor call to enable compile-time canonicalization and skip unnecessary widget tree comparisons during rebuilds.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _simpleWidgets = <String>{
    'Text',
    'Icon',
    'SizedBox',
    'Spacer',
    'Divider',
    'Placeholder',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (node.isConst) return; // Already const

      final String typeName = node.constructorName.type.name.lexeme;
      if (!_simpleWidgets.contains(typeName)) return;

      // Check if all arguments are literals or const
      bool canBeConst = true;
      for (final Argument arg in node.argumentList.arguments) {
        final Expression expr = arg.argumentExpression;
        if (expr is! Literal && !_isConstExpression(expr)) {
          canBeConst = false;
          break;
        }
      }

      if (canBeConst) {
        reporter.atNode(node.constructorName, code);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferConstWidgetsFix(context: context),
  ];

  bool _isConstExpression(Expression expr) {
    if (expr is Literal) return true;
    if (expr is InstanceCreationExpression) return expr.isConst;
    if (expr is PrefixedIdentifier) return true; // Enum values, etc.
    if (expr is SimpleIdentifier) {
      // Check for known constants
      final String name = expr.name;
      return name == name.toUpperCase() || // SCREAMING_CASE constants
          name.startsWith('k'); // kConstant convention
    }
    return false;
  }
}

/// Warns when expensive computations are performed in build method.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// build() is called frequently (60fps during animations). Sorting,
/// filtering, or complex calculations here cause frame drops.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final sorted = items.toList()..sort(); // Sorts every rebuild!
///   return ListView(children: sorted.map((e) => Text(e)).toList());
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// List<String>? _sortedItems;
///
/// Widget build(BuildContext context) {
///   _sortedItems ??= items.toList()..sort();
///   return ListView(children: _sortedItems!.map((e) => Text(e)).toList());
/// }
/// ```
class AvoidExpensiveComputationInBuildRule extends SaropaLintRule {
  AvoidExpensiveComputationInBuildRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_expensive_computation_in_build',
    '[avoid_expensive_computation_in_build] Expensive computation detected inside build() method. Build runs on every frame during animations and on every state change, so heavy operations here cause jank, dropped frames, and sluggish UI responsiveness. Users will experience visible stuttering especially during transitions and scrolling. {v2}',
    correctionMessage:
        'Cache the computation result in a field, compute it in initState() or didChangeDependencies(), or use memoization to avoid repeated expensive work.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _expensiveMethods = <String>{
    'sort',
    'shuffle',
    'reversed',
    'reduce',
    'fold',
    'join',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      node.body.visitChildren(_ExpensiveMethodVisitor(reporter, code));
    });
  }
}

class _ExpensiveMethodVisitor extends RecursiveAstVisitor<void> {
  _ExpensiveMethodVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (AvoidExpensiveComputationInBuildRule._expensiveMethods.contains(
      node.methodName.name,
    )) {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when widgets are created inside loops in build method.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v3
///
/// Creating widgets inside loops (.map()) in build creates new instances
/// every rebuild. Extract to a method or use ListView.builder.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return Column(
///     children: items.map((item) => ItemWidget(item)).toList(),
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return ListView.builder(
///     itemCount: items.length,
///     itemBuilder: (context, index) => ItemWidget(items[index]),
///   );
/// }
/// ```
class AvoidWidgetCreationInLoopRule extends SaropaLintRule {
  AvoidWidgetCreationInLoopRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_widget_creation_in_loop',
    '[avoid_widget_creation_in_loop] Widgets created in .map() or a loop are all instantiated eagerly on every rebuild, including those currently off-screen. This causes jank, high memory usage, and slow rendering for long lists because Flutter allocates and lays out every item upfront instead of lazily constructing only visible items. {v3}',
    correctionMessage:
        'Use ListView.builder or SliverList.builder for lazy construction that only creates widgets as they scroll into view, reducing memory usage and improving performance.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      node.body.visitChildren(_MapWidgetVisitor(reporter, code));
    });
  }
}

class _MapWidgetVisitor extends RecursiveAstVisitor<void> {
  _MapWidgetVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'map') {
      // Check if the argument creates widgets
      final widgetCtorRegex = RegExp(r'\b[A-Z][a-zA-Z]+\(');
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is FunctionExpression) {
          final String bodySource = arg.body.toSource();
          // Simple heuristic: uppercase first letter suggests widget
          if (widgetCtorRegex.hasMatch(bodySource)) {
            reporter.atNode(node.methodName, code);
          }
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when Theme.of or MediaQuery.of is called multiple times in build.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v3
///
/// These methods traverse the widget tree. Call once and store in a
/// local variable, or use specific methods like MediaQuery.sizeOf().
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return Container(
///     color: Theme.of(context).primaryColor,
///     child: Text(
///       'Hello',
///       style: Theme.of(context).textTheme.bodyLarge, // Second call!
///     ),
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final theme = Theme.of(context);
///   return Container(
///     color: theme.primaryColor,
///     child: Text('Hello', style: theme.textTheme.bodyLarge),
///   );
/// }
/// ```
class AvoidCallingOfInBuildRule extends SaropaLintRule {
  AvoidCallingOfInBuildRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_calling_of_in_build',
    '[avoid_calling_of_in_build] Multiple .of(context) lookups walk the InheritedWidget ancestor chain on every rebuild call. Each lookup traverses the widget tree upward, adding cumulative overhead that slows frame rendering. This is especially costly when called multiple times in a single build method for the same provider type. {v3}',
    correctionMessage:
        'Cache the lookup result in a local variable at the top of build(): final theme = Theme.of(context); then reference the variable throughout the method.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _ofMethods = <String>{
    'Theme',
    'MediaQuery',
    'Navigator',
    'Scaffold',
    'DefaultTextStyle',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      final Map<String, int> ofCallCounts = <String, int>{};
      final List<MethodInvocation> duplicateCalls = <MethodInvocation>[];

      node.body.visitChildren(
        _OfCallVisitor((MethodInvocation call) {
          final Expression? target = call.target;
          if (target is SimpleIdentifier) {
            final String typeName = target.name;
            final int count = (ofCallCounts[typeName] ?? 0) + 1;
            ofCallCounts[typeName] = count;
            if (count > 1) {
              duplicateCalls.add(call);
            }
          }
        }),
      );

      for (final MethodInvocation call in duplicateCalls) {
        reporter.atNode(call);
      }
    });
  }
}

class _OfCallVisitor extends RecursiveAstVisitor<void> {
  _OfCallVisitor(this.onOfCall);

  final void Function(MethodInvocation) onOfCall;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'of') {
      final Expression? target = node.target;
      if (target is SimpleIdentifier &&
          AvoidCallingOfInBuildRule._ofMethods.contains(target.name)) {
        onOfCall(node);
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when image cache is not managed in apps with many images.
///
/// Since: v1.7.0 | Updated: v4.13.0 | Rule version: v3
///
/// Flutter's ImageCache grows unbounded by default. Large images
/// accumulate in memory. Call imageCache.clear() when appropriate.
///
/// **BAD:**
/// ```dart
/// // Loading many images without cache management
/// for (final url in imageUrls) {
///   Image.network(url);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// // Clear cache when navigating away from image-heavy screens
/// @override
/// void dispose() {
///   imageCache.clear();
///   super.dispose();
/// }
/// ```
class RequireImageCacheManagementRule extends SaropaLintRule {
  RequireImageCacheManagementRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_image_cache_management',
    '[require_image_cache_management] Loading many images without cache management causes unbounded memory growth. The default ImageCache retains decoded images indefinitely, and without explicit eviction, memory usage climbs until the OS kills the app. Users on devices with limited RAM will experience crashes and degraded multitasking. {v3}',
    correctionMessage:
        'Call PaintingBinding.instance.imageCache.evict(url) in dispose() or set imageCache.maximumSize to limit retained images and prevent unbounded memory growth.',
    severity: DiagnosticSeverity.INFO,
  );

  static final List<RegExp> _imageMemberSourceRegex = [
    RegExp(r'\bImage\.network\b'),
    RegExp(r'\bImage\.asset\b'),
    RegExp(r'\bCachedNetworkImage\b'),
  ];
  static final List<RegExp> _imageCacheClearRegex = [
    RegExp(r'\bimageCache\.clear\b'),
    RegExp(r'\bimageCache\.evict\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      int imageCount = 0;
      bool hasImageCacheClear = false;

      for (final ClassMember member in node.bodyMembers) {
        final String source = member.toSource();
        if (_imageMemberSourceRegex.any((re) => re.hasMatch(source))) {
          imageCount++;
        }
        if (_imageCacheClearRegex.any((re) => re.hasMatch(source))) {
          hasImageCacheClear = true;
        }
      }

      // Warn if loading 5+ images without cache management
      if (imageCount >= 5 && !hasImageCacheClear) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when memory-intensive operations are detected.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Allocating large lists, loading full images into memory, or string
/// concatenation in loops can cause out-of-memory crashes.
///
/// **BAD:**
/// ```dart
/// String result = '';
/// for (final item in items) {
///   result += item.toString(); // O(n²) string allocation!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// final buffer = StringBuffer();
/// for (final item in items) {
///   buffer.write(item.toString());
/// }
/// final result = buffer.toString();
/// ```
class AvoidMemoryIntensiveOperationsRule extends SaropaLintRule {
  AvoidMemoryIntensiveOperationsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_memory_intensive_operations',
    '[avoid_memory_intensive_operations] String concatenation using += inside a loop creates a new String object on every iteration, resulting in O(n squared) memory allocations. Each iteration copies the entire accumulated string, causing excessive garbage collection pressure, UI thread pauses, and visible jank in animations or scrolling. {v2}',
    correctionMessage:
        'Use StringBuffer to build strings incrementally inside loops. StringBuffer.write() appends in-place without creating intermediate String copies, reducing allocation to O(n).',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addForStatement((ForStatement node) {
      node.body.visitChildren(_StringConcatVisitor(reporter, code));
    });

    context.addForElement((ForElement node) {
      node.body.visitChildren(_StringConcatVisitor(reporter, code));
    });

    context.addWhileStatement((WhileStatement node) {
      node.body.visitChildren(_StringConcatVisitor(reporter, code));
    });
  }
}

/// True when the local variable written by compound assignment [node] is
/// declared inside the nearest loop enclosing [node] — a per-iteration local
/// that is re-created every pass, so it cannot accumulate across iterations.
/// Shared by `avoid_string_concatenation_loop` and
/// `avoid_memory_intensive_operations`.
bool isDeclaredInsideNearestLoop(AssignmentExpression node) {
  AstNode? loop = node.parent;
  while (loop != null &&
      loop is! ForStatement &&
      loop is! ForElement &&
      loop is! WhileStatement &&
      loop is! DoStatement) {
    loop = loop.parent;
  }
  if (loop == null) return false;

  final Element? element = node.writeElement;
  if (element is! LocalVariableElement) return false;
  final int? declOffset = element.firstFragment.nameOffset;
  if (declOffset == null) return false;
  // A for-loop's own variable (`for (var s = ''; ...)`) is declared in the
  // header, inside the loop node's range, but persists across iterations.
  if (loop is ForStatement || loop is ForElement) {
    final ForLoopParts parts = loop is ForStatement
        ? loop.forLoopParts
        : (loop as ForElement).forLoopParts;
    if (parts is ForParts && declOffset < parts.rightSeparator.offset) {
      return false;
    }
  }
  return declOffset > loop.offset && declOffset < loop.end;
}

/// True when [node] is `s += <buffer>.toString()` with a `StringBuffer`
/// receiver: a flush of an already-buffered value, not a per-element append.
bool isStringBufferDrain(AssignmentExpression node) {
  final Expression rhs = node.rightHandSide;
  if (rhs is! MethodInvocation || rhs.methodName.name != 'toString') {
    return false;
  }
  final DartType? targetType = rhs.target?.staticType;
  return targetType is InterfaceType &&
      targetType.element.name == 'StringBuffer';
}

class _StringConcatVisitor extends RecursiveAstVisitor<void> {
  _StringConcatVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // Report only when += is operating on string data.
    if (node.operator.type == TokenType.PLUS_EQ &&
        _isStringLikeExpression(node.leftHandSide, fallback: true) &&
        _isStringLikeExpression(node.rightHandSide) &&
        !isDeclaredInsideNearestLoop(node) &&
        !isStringBufferDrain(node)) {
      reporter.atNode(node);
    }
    super.visitAssignmentExpression(node);
  }

  bool _isStringLikeExpression(Expression expression, {bool fallback = false}) {
    final DartType? expressionType = expression.staticType;
    if (expressionType is InterfaceType && expressionType.isDartCoreString) {
      return true;
    }
    return fallback;
  }
}

/// Warns when closures capture widget references causing memory leaks.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v3
///
/// Closures capture their enclosing scope. A closure referencing `this`
/// in a callback keeps the entire widget alive even after disposal.
///
/// **BAD:**
/// ```dart
/// void initState() {
///   someStream.listen((data) {
///     setState(() => _data = data); // Captures State
///   });
///   super.initState();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// StreamSubscription? _subscription;
///
/// void initState() {
///   _subscription = someStream.listen((data) {
///     if (mounted) setState(() => _data = data);
///   });
///   super.initState();
/// }
///
/// void dispose() {
///   _subscription?.cancel();
///   super.dispose();
/// }
/// ```
class AvoidClosureMemoryLeakRule extends SaropaLintRule {
  AvoidClosureMemoryLeakRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_closure_memory_leak',
    '[avoid_closure_memory_leak] Closure capturing setState retains a strong reference to the State object, preventing garbage collection after the widget is disposed. The entire parent widget subtree leaks memory, and calling setState on an unmounted widget throws a framework error that crashes the app during subsequent navigation. {v3}',
    correctionMessage:
        'Store the subscription in a field, cancel it in dispose(), and add a mounted check before calling setState to prevent leaks and post-disposal crashes.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'initState') return;

      // Check for stream.listen with setState inside
      node.body.visitChildren(_StreamListenVisitor(reporter, code));
    });
  }
}

class _StreamListenVisitor extends RecursiveAstVisitor<void> {
  _StreamListenVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'listen') {
      // Check if callback has setState without mounted check
      final setStateRegex = RegExp(r'\bsetState\b');
      final mountedRegex = RegExp(r'\bmounted\b');
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is FunctionExpression) {
          final String bodySource = arg.body.toSource();
          if (setStateRegex.hasMatch(bodySource) &&
              !mountedRegex.hasMatch(bodySource)) {
            reporter.atNode(node);
          }
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when widgets could be static const for better performance.
///
/// Since: v1.7.0 | Updated: v4.13.0 | Rule version: v3
///
/// `static const` widgets are created once at compile time. Instance
/// widgets are recreated on every parent rebuild.
///
/// **BAD:**
/// ```dart
/// class MyWidget extends StatelessWidget {
///   final divider = const Divider(); // Created per instance
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class MyWidget extends StatelessWidget {
///   static const divider = Divider(); // Created once at compile time
/// }
/// ```
class PreferStaticConstWidgetsRule extends SaropaLintRule {
  PreferStaticConstWidgetsRule() : super(code: _code);

  // The producer declines any shape it cannot rewrite safely.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddStaticToConstFieldFix(context: context),
  ];

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_static_const_widgets',
    '[prefer_static_const_widgets] Non-static const field is created per '
        'instance instead of sharing single compile-time object. {v3}',
    correctionMessage: 'Add static modifier: static const widget = Widget();',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFieldDeclaration((FieldDeclaration node) {
      if (node.isStatic) return; // Already static

      // Check for const widget fields
      if (node.fields.isConst) {
        for (final VariableDeclaration variable in node.fields.variables) {
          final Expression? initializer = variable.initializer;
          if (initializer is InstanceCreationExpression &&
              initializer.isConst) {
            reporter.atNode(variable);
          }
        }
      }
    });
  }
}

/// Warns when dispose pattern is not followed for resource classes.
///
/// Since: v1.7.0 | Updated: v4.13.0 | Rule version: v4
///
/// Objects holding resources (streams, controllers, subscriptions)
/// must be disposed. Undisposed resources leak memory and cause crashes.
///
/// **BAD:**
/// ```dart
/// class MyManager {
///   final _controller = StreamController<int>();
///   // Missing close!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class MyManager {
///   final _controller = StreamController<int>();
///
///   void dispose() {
///     _controller.close();
///   }
/// }
/// ```
class RequireDisposePatternRule extends SaropaLintRule {
  RequireDisposePatternRule() : super(code: _code);
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_dispose_pattern',
    '[require_dispose_pattern] Class has StreamController, AnimationController, or other disposable fields but no cleanup method. These controllers leak memory and can crash when accessed after disposal. {v4}',
    correctionMessage:
        'Add dispose() or close() method to clean up resources. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _disposableTypes = <String>{
    'StreamController',
    'AnimationController',
    'TextEditingController',
    'ScrollController',
    'TabController',
    'FocusNode',
    'Timer',
  };

  static final List<RegExp> _disposableTypeNameRegex = _disposableTypes
      .map((d) => RegExp(r'\b' + RegExp.escape(d) + r'\b'))
      .toList();

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Skip widget and State classes:
      // - State classes are handled by other lifecycle rules
      // - StatefulWidget/StatelessWidget are immutable and receive
      //   controllers as constructor params (they don't own them)
      final ExtendsClause? extendsClause = node.extendsClause;
      if (extendsClause != null) {
        final String superName = extendsClause.superclass.name.lexeme;
        if (superName == 'State' ||
            superName == 'StatefulWidget' ||
            superName == 'StatelessWidget') {
          return;
        }
      }

      // Skip classes with const constructors — they hold borrowed
      // references passed in by the caller, not owned resources.
      // Disposing borrowed references would be a bug.
      final bool hasConstConstructor = node.bodyMembers.any(
        (ClassMember m) =>
            m is ConstructorDeclaration && m.constKeyword != null,
      );
      if (hasConstConstructor) return;

      // An `abstract final` / `abstract` holder of static members cannot be
      // instantiated: there is no instance to dispose.
      if (node.abstractKeyword != null &&
          node.bodyMembers.every(
            (ClassMember m) =>
                (m is FieldDeclaration && m.isStatic) ||
                (m is MethodDeclaration && m.isStatic) ||
                m is ConstructorDeclaration,
          )) {
        return;
      }

      bool hasDisposable = false;
      bool hasDisposeMethod = false;

      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration) {
          final String? typeName = member.fields.type?.toSource();
          if (typeName != null &&
              _disposableTypeNameRegex.any((re) => re.hasMatch(typeName))) {
            hasDisposable = true;
          }
        }
        if (member is MethodDeclaration) {
          final String name = member.name.lexeme;
          if (name == 'dispose' || name == 'close') {
            hasDisposeMethod = true;
          }
        }
      }

      if (hasDisposable && !hasDisposeMethod) {
        reporter.atNode(node);
      }
    });
  }
}

// ============================================================================
// Batch 17: Additional Performance Rules
// ============================================================================

/// Warns when list is grown dynamically instead of preallocated.
///
/// Since: v4.13.0 | Rule version: v1
///
/// Growing a list dynamically with add() in a loop causes multiple
/// reallocations. Preallocate with List.filled() or List.generate().
///
/// **BAD:**
/// ```dart
/// final List<int> squares = [];
/// for (int i = 0; i < 10000; i++) {
///   squares.add(i * i); // Multiple reallocations!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// final List<int> squares = List.generate(10000, (i) => i * i);
/// // Or:
/// final List<int> squares = List.filled(10000, 0);
/// for (int i = 0; i < 10000; i++) {
///   squares[i] = i * i;
/// }
/// ```
class RequireListPreallocateRule extends SaropaLintRule {
  RequireListPreallocateRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_list_preallocate',
    '[require_list_preallocate] Using List.add() inside a loop without preallocating the list causes repeated memory reallocations (O(n^2) time), which slows down your app and wastes resources. This is especially problematic for large lists or performance-critical code. {v1}',
    correctionMessage:
        'Preallocate the list with List.generate(), List.filled(), or use growable: false and set an initial size to avoid repeated reallocations.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'add') return;

      // Check if inside a loop
      final AstNode? loopNode = _findEnclosingLoop(node);
      if (loopNode == null) return;

      // Skip when add() is inside a conditional branch within the loop —
      // the number of additions is data-dependent and preallocation
      // is impossible without running the loop twice.
      if (_isInsideConditionalWithinLoop(node, loopNode)) return;

      // Check if target looks like a list variable
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;

      // Heuristic: Check if the list was declared empty
      // We look for patterns like `final list = <Type>[]` or `List<T>()`
      AstNode? current = node.parent;
      while (current != null) {
        if (current is FunctionBody || current is MethodDeclaration) {
          break;
        }
        current = current.parent;
      }

      if (current == null) return;

      // Search for the variable declaration
      final String listName = target.name;
      final _EmptyListFinder finder = _EmptyListFinder(listName);
      current.visitChildren(finder);

      if (finder.hasFoundEmptyList) {
        reporter.atNode(node);
      }
    });
  }

  /// Returns the enclosing loop node, or null if not inside a loop.
  static AstNode? _findEnclosingLoop(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ForStatement ||
          current is ForElement ||
          current is WhileStatement ||
          current is DoStatement) {
        return current;
      }
      if (current is MethodInvocation && current.methodName.name == 'forEach') {
        return current;
      }
      current = current.parent;
    }
    return null;
  }

  /// Returns true if [node] is inside a conditional (if/switch/ternary)
  /// that is itself inside [loopNode]. This means the add() count per
  /// iteration is data-dependent and preallocation is impossible.
  static bool _isInsideConditionalWithinLoop(AstNode node, AstNode loopNode) {
    AstNode? current = node.parent;
    while (current != null && current != loopNode) {
      if (current is IfStatement ||
          current is SwitchStatement ||
          current is ConditionalExpression) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

class _EmptyListFinder extends RecursiveAstVisitor<void> {
  _EmptyListFinder(this.targetName);

  final String targetName;
  bool hasFoundEmptyList = false;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.name.lexeme != targetName) {
      super.visitVariableDeclaration(node);
      return;
    }

    final Expression? init = node.initializer;
    if (init == null) {
      super.visitVariableDeclaration(node);
      return;
    }

    final String initSource = init.toSource();
    // Check for empty list patterns: [], <Type>[], List(), List<T>()
    if (initSource == '[]' ||
        initSource.endsWith('[]') ||
        initSource == 'List()' ||
        RegExp(r'List<\w+>\(\)').hasMatch(initSource)) {
      hasFoundEmptyList = true;
    }

    super.visitVariableDeclaration(node);
  }
}

/// Suggests using if/return instead of ternary for expensive widgets.
///
/// Since: v4.13.0 | Rule version: v1
///
/// While ternary expressions only return one branch, complex widget
/// constructors in both branches can make the code harder to read.
/// Consider using early return for cleaner code with expensive widgets.
///
/// **OK but verbose:**
/// ```dart
/// Widget build(context) {
///   return isLoading
///     ? CircularProgressIndicator()
///     : ListView.builder(...); // Complex widget in ternary
/// }
/// ```
///
/// **Better - cleaner with early return:**
/// ```dart
/// Widget build(context) {
///   if (isLoading) return CircularProgressIndicator();
///   return ListView.builder(...);
/// }
/// ```
class PreferBuilderForConditionalRule extends SaropaLintRule {
  PreferBuilderForConditionalRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_builder_for_conditional',
    '[prefer_builder_for_conditional] Complex widget in ternary conditional. Prefer if/return for readability. This introduces unnecessary computational overhead that degrades responsiveness and increases battery drain on mobile. {v1}',
    correctionMessage:
        'Use if/return pattern for cleaner code: if (cond) return A(); return B();. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Widget types that are expensive to create
  static const Set<String> _expensiveWidgets = <String>{
    'ListView',
    'GridView',
    'DataTable',
    'CustomScrollView',
    'PageView',
    'TabBarView',
    'ExpansionPanelList',
    'Stepper',
    'ReorderableListView',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addConditionalExpression((ConditionalExpression node) {
      // Check if inside a build method
      final MethodDeclaration? method = node
          .thisOrAncestorOfType<MethodDeclaration>();
      if (method == null || method.name.lexeme != 'build') return;

      // Check thenExpression and elseExpression for expensive widgets
      _checkExpressionForExpensiveWidget(node.thenExpression, reporter);
      _checkExpressionForExpensiveWidget(node.elseExpression, reporter);
    });
  }

  void _checkExpressionForExpensiveWidget(
    Expression expr,
    SaropaDiagnosticReporter reporter,
  ) {
    if (expr is InstanceCreationExpression) {
      final String typeName = expr.constructorName.type.name.lexeme;
      if (_expensiveWidgets.contains(typeName)) {
        // Check if already wrapped in Builder
        final AstNode? parent = expr.parent;
        if (parent is NamedArgument && parent.name.lexeme == 'builder') {
          return; // Already using Builder pattern
        }
        reporter.atNode(expr.constructorName, code);
      }
    }
  }
}

/// Warns when widgets in lists don't have consistent key strategy.
///
/// Since: v4.13.0 | Rule version: v1
///
/// Keys help Flutter efficiently update widget trees. Without keys or with
/// inconsistent keys, Flutter may rebuild more than necessary.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) {
///     // Sometimes uses key, sometimes doesn't
///     if (items[index].important) {
///       return ImportantItem(key: ValueKey(items[index].id));
///     }
///     return NormalItem(); // No key!
///   },
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) {
///     final item = items[index];
///     return item.important
///       ? ImportantItem(key: ValueKey(item.id), item: item)
///       : NormalItem(key: ValueKey(item.id), item: item);
///   },
/// )
/// ```
class RequireWidgetKeyStrategyRule extends SaropaLintRule {
  RequireWidgetKeyStrategyRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'require_widget_key_strategy',
    '[require_widget_key_strategy] Inconsistent key usage in itemBuilder - some returns have keys, others do not. Keys help Flutter efficiently update widget trees. Without keys or with inconsistent keys, Flutter may rebuild more than necessary. {v1}',
    correctionMessage:
        'Apply consistent key strategy: either all items have keys or none do. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Widget types that use itemBuilder pattern
  static const Set<String> _builderWidgets = <String>{
    'ListView',
    'GridView',
    'SliverList',
    'SliverGrid',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (!_builderWidgets.contains(typeName)) return;

      // Find itemBuilder argument
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'itemBuilder') {
          final Expression builderExpr = arg.argumentExpression;
          if (builderExpr is FunctionExpression) {
            _checkBuilderForConsistentKeys(
              builderExpr.body,
              reporter,
              node.constructorName,
            );
          }
        }
      }
    });
  }

  void _checkBuilderForConsistentKeys(
    FunctionBody body,
    SaropaDiagnosticReporter reporter,
    AstNode reportNode,
  ) {
    // Collect all return statements and check for key consistency
    final _KeyConsistencyVisitor visitor = _KeyConsistencyVisitor();
    body.visitChildren(visitor);

    // If we have mixed key usage, report
    if (visitor.hasKeyedReturn && visitor.hasUnkeyedReturn) {
      reporter.atNode(reportNode);
    }
  }
}

class _KeyConsistencyVisitor extends RecursiveAstVisitor<void> {
  bool hasKeyedReturn = false;
  bool hasUnkeyedReturn = false;

  @override
  void visitReturnStatement(ReturnStatement node) {
    final Expression? expr = node.expression;
    if (expr is InstanceCreationExpression) {
      final bool hasKey = expr.argumentList.arguments.any((Argument arg) {
        if (arg is NamedArgument) {
          return arg.name.lexeme == 'key';
        }
        return false;
      });

      if (hasKey) {
        hasKeyedReturn = true;
      } else {
        hasUnkeyedReturn = true;
      }
    }
    super.visitReturnStatement(node);
  }
}

// =============================================================================
// Platform-Specific Rules
// =============================================================================

/// Warns when desktop app lacks menu bar.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v5
///
/// Desktop apps should have a menu bar for keyboard shortcuts and
/// standard desktop interactions.
///
/// **BAD:**
/// ```dart
/// MaterialApp(
///   home: Scaffold(...),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// MaterialApp(
///   builder: (context, child) => PlatformMenuBar(
///     menus: [...],
///     child: child!,
///   ),
///   home: Scaffold(...),
/// )
/// ```
class RequireMenuBarForDesktopRule extends SaropaLintRule {
  RequireMenuBarForDesktopRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_menu_bar_for_desktop',
    '[require_menu_bar_for_desktop] Desktop app without PlatformMenuBar lacks standard keyboard shortcuts. Desktop apps must have a menu bar for keyboard shortcuts and standard desktop interactions. {v5}',
    correctionMessage:
        'Add PlatformMenuBar for standard desktop experience. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // This rule aggregates whole-file state (does a MaterialApp/CupertinoApp
    // exist, and is any menu bar present anywhere in the unit?) before it can
    // decide to report — a per-node callback cannot know the menu bar is
    // missing until the whole file has been seen. The v4 addPostRunCallback
    // that used to gather this is a no-op on the native engine, so aggregate in
    // a single compilation-unit pass and report at its end instead.
    context.addCompilationUnit((CompilationUnit unit) {
      // Only report for desktop platforms.
      final String path = context.filePath;
      final bool isDesktop =
          path.contains('_desktop') ||
          path.contains('_macos') ||
          path.contains('_windows') ||
          path.contains('_linux');
      if (!isDesktop) return;

      final _MenuBarVisitor visitor = _MenuBarVisitor();
      unit.accept(visitor);

      final InstanceCreationExpression? materialApp = visitor.materialApp;
      if (materialApp != null && !visitor.hasPlatformMenuBar) {
        reporter.atNode(materialApp.constructorName, code);
      }
    });
  }
}

/// Collects whether the unit contains a menu bar and the first app widget.
class _MenuBarVisitor extends RecursiveAstVisitor<void> {
  bool hasPlatformMenuBar = false;
  InstanceCreationExpression? materialApp;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final String typeName = node.constructorName.type.name.lexeme;

    if (typeName == 'PlatformMenuBar' || typeName == 'MenuBar') {
      hasPlatformMenuBar = true;
    }

    if (typeName == 'MaterialApp' || typeName == 'CupertinoApp') {
      materialApp ??= node;
    }

    super.visitInstanceCreationExpression(node);
  }
}

/// Warns when desktop app lacks window close confirmation.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// Desktop apps with unsaved data should confirm before closing to
/// prevent data loss.
///
/// **BAD:**
/// ```dart
/// void main() {
///   runApp(MyApp());
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void main() {
///   WidgetsBinding.instance.addObserver(AppLifecycleObserver());
///   runApp(MyApp());
/// }
///
/// class AppLifecycleObserver extends WidgetsBindingObserver {
///   @override
///   Future<bool> didRequestAppExit() async {
///     if (hasUnsavedChanges) {
///       return showSaveDialog();
///     }
///     return true;
///   }
/// }
/// ```
class RequireWindowCloseConfirmationRule extends SaropaLintRule {
  RequireWindowCloseConfirmationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_window_close_confirmation',
    '[require_window_close_confirmation] Desktop app should handle window close confirmation. Desktop apps with unsaved data should confirm before closing to prevent data loss. This introduces unnecessary computational overhead that degrades responsiveness and increases battery drain on mobile. {v4}',
    correctionMessage:
        'Implement didRequestAppExit for save confirmation. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only check desktop-specific files
    final String path = context.filePath;
    if (!path.contains('_desktop') &&
        !path.contains('_macos') &&
        !path.contains('_windows') &&
        !path.contains('_linux') &&
        !path.contains('/macos/') &&
        !path.contains('/windows/') &&
        !path.contains('/linux/')) {
      return;
    }

    // A WidgetsBindingObserver subclass and its didRequestAppExit override may
    // appear in either order, and the override can be nested anywhere in the
    // class body, so the decision needs the whole file. The v4
    // addPostRunCallback that gathered this is a no-op on the native engine;
    // aggregate in one compilation-unit pass and report at its end instead.
    context.addCompilationUnit((CompilationUnit unit) {
      final _WindowCloseVisitor visitor = _WindowCloseVisitor();
      unit.accept(visitor);

      final ClassDeclaration? observerClass = visitor.observerClass;
      if (observerClass != null && !visitor.hasAppExitHandler) {
        reporter.atNode(observerClass, code);
      }
    });
  }
}

/// Collects the WidgetsBindingObserver subclass and whether an app-exit
/// handler is declared anywhere in the unit.
class _WindowCloseVisitor extends RecursiveAstVisitor<void> {
  bool hasAppExitHandler = false;
  ClassDeclaration? observerClass;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.name.lexeme == 'didRequestAppExit') {
      hasAppExitHandler = true;
    }
    super.visitMethodDeclaration(node);
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final ExtendsClause? extendsClause = node.extendsClause;
    if (extendsClause != null &&
        extendsClause.superclass.name.lexeme == 'WidgetsBindingObserver') {
      observerClass ??= node;
    }
    super.visitClassDeclaration(node);
  }
}

/// Warns when custom file dialog is used instead of native on desktop.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Desktop platforms have native file dialogs that users expect.
/// Using custom dialogs creates inconsistent UX.
///
/// **BAD:**
/// ```dart
/// showDialog(
///   context: context,
///   builder: (context) => CustomFilePicker(),
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// final result = await FilePicker.platform.pickFiles();
/// // Or use file_selector package for desktop-native experience
/// ```
class PreferNativeFileDialogsRule extends SaropaLintRule {
  PreferNativeFileDialogsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_native_file_dialogs',
    '[prefer_native_file_dialogs] Use native file dialogs on desktop. Desktop platforms have native file dialogs that users expect. Using custom dialogs creates inconsistent UX. {v2}',
    correctionMessage:
        'Use file_picker or file_selector for native experience. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'showDialog') return;

      // Check if dialog is for file selection
      final ArgumentList args = node.argumentList;
      for (final Argument arg in args.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'builder') {
          final String builderSource = arg.argumentExpression.toSource();
          if (builderSource.contains('File') &&
              (builderSource.contains('Picker') ||
                  builderSource.contains('Selector') ||
                  builderSource.contains('Browser'))) {
            reporter.atNode(node);
          }
        }
      }
    });
  }
}

/// Warns when same InheritedWidget is accessed multiple times in a method.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// Multiple .of(context) calls for the same type trigger redundant lookups.
/// Cache the result in a local variable for better performance.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return Column(
///     children: [
///       Text(Theme.of(context).textTheme.bodyLarge),
///       Icon(color: Theme.of(context).colorScheme.primary),
///       Container(color: Theme.of(context).scaffoldBackgroundColor),
///     ],
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final theme = Theme.of(context);
///   return Column(
///     children: [
///       Text(theme.textTheme.bodyLarge),
///       Icon(color: theme.colorScheme.primary),
///       Container(color: theme.scaffoldBackgroundColor),
///     ],
///   );
/// }
/// ```
class PreferInheritedWidgetCacheRule extends SaropaLintRule {
  PreferInheritedWidgetCacheRule() : super(code: _code);

  /// Performance improvement - reduces widget tree lookups.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_inherited_widget_cache',
    '[prefer_inherited_widget_cache] Multiple .of(context) calls for same type. Cache in local variable. Multiple .of(context) calls for the same type trigger redundant lookups. Cache the result in a local variable to improve performance. {v2}',
    correctionMessage:
        'Extract to: final theme = Theme.of(context); then use theme. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((node) {
      // Only check build methods (most common case)
      if (node.name.lexeme != 'build') {
        return;
      }

      final methodSource = node.toSource();

      // Count .of(context) calls for common types
      final patterns = [
        'Theme.of(context)',
        'MediaQuery.of(context)',
        'Navigator.of(context)',
        'Scaffold.of(context)',
        'DefaultTextStyle.of(context)',
      ];

      for (final pattern in patterns) {
        // Count occurrences
        int count = 0;
        int index = 0;
        while ((index = methodSource.indexOf(pattern, index)) != -1) {
          count++;
          index += pattern.length;
        }

        if (count >= 3) {
          // Report on the method name
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

/// Warns when MediaQuery.of is used inside ListView item builder.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// MediaQuery.of in list item builders causes rebuilds on every scroll.
/// Use LayoutBuilder or pass dimensions from parent for better performance.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) {
///     final width = MediaQuery.of(context).size.width;
///     return SizedBox(width: width * 0.8);
///   },
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// LayoutBuilder(
///   builder: (context, constraints) {
///     return ListView.builder(
///       itemBuilder: (context, index) {
///         return SizedBox(width: constraints.maxWidth * 0.8);
///       },
///     );
///   },
/// );
/// ```
class PreferLayoutBuilderOverMediaQueryRule extends SaropaLintRule {
  PreferLayoutBuilderOverMediaQueryRule() : super(code: _code);

  /// Performance issue in scrolling lists.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_layout_builder_over_media_query',
    '[prefer_layout_builder_over_media_query] MediaQuery.of in list item builder. Causes unnecessary rebuilds. MediaQuery.of in list item builders causes rebuilds on every scroll. Use LayoutBuilder or pass dimensions from parent to improve performance. {v2}',
    correctionMessage:
        'Use LayoutBuilder above the list or pass dimensions from parent. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((node) {
      // Check for MediaQuery.of
      final target = node.target;
      if (target is! SimpleIdentifier || target.name != 'MediaQuery') {
        return;
      }

      if (node.methodName.name != 'of') {
        return;
      }

      // Check if we're inside a list item builder
      AstNode? current = node.parent;
      bool inItemBuilder = false;

      while (current != null) {
        if (current is NamedArgument) {
          final paramName = current.name.lexeme;
          if (paramName == 'itemBuilder' ||
              paramName == 'separatorBuilder' ||
              paramName == 'delegate') {
            inItemBuilder = true;
            break;
          }
        }
        // Stop at method/function boundary
        if (current is MethodDeclaration || current is FunctionDeclaration) {
          break;
        }
        current = current.parent;
      }

      if (inItemBuilder) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// NEW RULES v2.3.11
// =============================================================================

/// Warns when database operations are performed on the main UI thread.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: db_ui_thread, blocking_database, database_main_thread
///
/// Database operations like Hive, sqflite, or Isar can block the UI thread
/// causing jank. Use isolates or async properly for large operations.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final users = box.values.toList(); // Blocking in build!
///   return ListView.builder(...);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> initState() {
///   super.initState();
///   _loadUsers();
/// }
///
/// Future<void> _loadUsers() async {
///   final users = await compute(loadUsersFromBox, null);
///   setState(() => _users = users);
/// }
/// ```
class AvoidBlockingDatabaseUiRule extends SaropaLintRule {
  AvoidBlockingDatabaseUiRule() : super(code: _code);

  /// Database ops in build cause UI jank.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.bloc};

  static const LintCode _code = LintCode(
    'avoid_blocking_database_ui',
    '[avoid_blocking_database_ui] Database operation executed in build() or on the main UI thread blocks rendering until the query completes. Users experience frozen screens, unresponsive touch input, and dropped animation frames. Long-running queries can trigger ANR dialogs on Android and watchdog termination on iOS. {v2}',
    correctionMessage:
        'Move database operations to initState(), a FutureBuilder, or StreamBuilder so queries run asynchronously without blocking the UI rendering pipeline.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Database access patterns to detect.
  static const Set<String> _databaseMethods = <String>{
    'values',
    'keys',
    'toList',
    'toMap',
    'query',
    'rawQuery',
    'getAll',
    'getSync',
    'getAllSync',
    'findSync',
    'findAllSync',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_databaseMethods.contains(methodName)) return;

      // Check if inside build method
      AstNode? current = node.parent;
      while (current != null) {
        if (current is MethodDeclaration && current.name.lexeme == 'build') {
          reporter.atNode(node);
          return;
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when arithmetic operations are performed on double for money.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: money_double, decimal_money, float_currency
///
/// HEURISTIC: Floating point arithmetic causes rounding errors in money
/// calculations. Use int (cents) or a Decimal/Money package.
///
/// **BAD:**
/// ```dart
/// double total = price * quantity; // 0.1 + 0.2 != 0.3
/// double discount = amount * 0.15; // Rounding errors compound
/// ```
///
/// **GOOD:**
/// ```dart
/// int totalCents = priceCents * quantity;
/// Decimal total = Decimal.parse('10.00') * quantity;
/// ```
///
/// **Exempt:** Operands are matched by camelCase word boundary; names like
/// `totalWidth`, `widthTotal`, `trailingTotal`, or `frameRate` are not flagged
/// as financial. `total` is a weak word — it only counts when paired with a
/// true money word (`totalPrice`, `invoiceTotal`).
///
/// A bare `amount` is also the conventional name for a generic magnitude
/// (`darken(double amount)`, `lerp(a, b, amount)`), so it only counts when
/// something else is financial: the other operand (`amount + fee`,
/// `amount * taxRate`), or the name receiving the result (`discount =
/// amount * 0.15`, `double fee(double amount) => amount * 0.03`).
class AvoidMoneyArithmeticOnDoubleRule extends SaropaLintRule {
  AvoidMoneyArithmeticOnDoubleRule() : super(code: _code);

  /// Money rounding errors can cause accounting discrepancies.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_money_arithmetic_on_double',
    '[avoid_money_arithmetic_on_double] Floating point arithmetic on double values introduces rounding errors in financial calculations. For example, 0.1 + 0.2 yields 0.30000000000000004 instead of 0.3. This causes users to see incorrect totals, be charged wrong amounts, and produces accounting discrepancies that compound over multiple transactions and are difficult to trace. {v4}',
    correctionMessage:
        'Use int for cents, Decimal package, or money package for financial calculations.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Variable names that suggest money values.
  static const Set<String> _moneyPatterns = <String>{
    'price',
    'cost',
    'amount',
    // "total" is intentionally a *weak* money word (see _weakMoneyPatterns):
    // it stays here so totalPrice/invoiceTotal still register as financial via
    // the two-money-word path, but on its own it is overwhelmingly a generic
    // aggregation noun (trailingTotal, widthTotal, angleTotal — pixel/geometry
    // sums, not currency). Same call as removing standalone "rate".
    'total',
    'subtotal',
    'tax',
    'discount',
    'balance',
    'payment',
    'fee',
    // Keep "rate" out of standalone money words: most *Rate identifiers
    // (frameRate, sampleRate, heartRate) are non-financial in practice.
    'salary',
    'wage',
    'revenue',
    'profit',
    'expense',
    'budget',
    'invoice',
  };

  /// Generic aggregation words that are financial ONLY when paired with a true
  /// money word. They count toward the two-money-word path (totalPrice,
  /// invoiceTotal) but never make a single-word identifier financial on their
  /// own. `total` alone is far more often a non-financial sum (trailingTotal,
  /// widthTotal, angleTotal). Mirrors the earlier `rate` decision
  /// (frameRate/sampleRate/heartRate are non-financial). This fixes the
  /// asymmetry where leading `total` (totalWidth) was already exempt but
  /// trailing `total` (widthTotal) was not.
  static const Set<String> _weakMoneyPatterns = <String>{'total'};

  /// The one money word that, standing alone as a whole identifier, is just as
  /// often a generic magnitude (color, animation, geometry helpers). It is not
  /// a [_weakMoneyPatterns] entry: that would silence `amount * taxRate`,
  /// where `taxRate` is not financial by [_looksFinancial] on its own.
  static const String _contextualMoneyWord = 'amount';

  static final RegExp _upperCaseRegex = RegExp(r'[A-Z]');
  static final RegExp _wordSplitRegex = RegExp(r'[_ ]+');

  /// Splits a camelCase or snake_case identifier into lowercase words.
  static List<String> _splitIdentifier(String name) {
    return name
        .replaceAllMapped(_upperCaseRegex, (Match m) => ' ${m.group(0)}')
        .toLowerCase()
        .split(_wordSplitRegex)
        .where((String w) => w.isNotEmpty)
        .toList();
  }

  /// Returns true if the identifier looks like a financial variable.
  ///
  /// Requires either two money-related words, or a single money word
  /// as the trailing segment (the semantic "type" in camelCase).
  /// This avoids false positives on names like `totalWidth`, `frameRate`.
  static bool _looksFinancial(String identifier) {
    final List<String> words = _splitIdentifier(identifier);
    if (words.isEmpty) return false;

    final Iterable<String> hits = words.where(
      (String w) => _moneyPatterns.contains(w),
    );
    final int moneyHits = hits.length;

    // Two or more money words: totalPrice, discountAmount, invoiceTotal.
    if (moneyHits >= 2) return true;

    // Single money word at the end: price, itemCost, monthlyFee.
    // A weak word (total) does NOT qualify on its own — trailingTotal /
    // widthTotal / cartTotal are not flagged unless a second money word pairs
    // with them. Avoids the geometry/aggregation false positives.
    final String last = words.last;
    if (moneyHits == 1 &&
        _moneyPatterns.contains(last) &&
        !_weakMoneyPatterns.contains(last)) {
      return true;
    }

    // Zero hits, or one hit that is not the trailing word (`priceTag`-style
    // prefixes) or is weak: not treated as financial.
    return false;
  }

  /// True for `amount` / `_amount`, but not compounds such as `paymentAmount`.
  static bool _isBareAmount(Expression operand) {
    // Only plain identifiers are judged by name; `order.amount` or a call
    // result carries no usable naming evidence, so it is not "bare amount".
    if (operand is! SimpleIdentifier) return false;
    // Exactly one word: `paymentAmount` has its own money word and needs no
    // corroboration, so it must not take the bare-`amount` path.
    final List<String> words = _splitIdentifier(operand.name);
    return words.length == 1 && words.first == _contextualMoneyWord;
  }

  /// True when [identifier] holds a word that is unambiguously about money, so
  /// it can vouch for a bare `amount`. `amount` and `total` cannot vouch: both
  /// are ambiguous themselves.
  static bool _hasStrongMoneyWord(String identifier) {
    return _splitIdentifier(identifier).any(
      (String w) =>
          w != _contextualMoneyWord &&
          _moneyPatterns.contains(w) &&
          !_weakMoneyPatterns.contains(w),
    );
  }

  /// True when any identifier inside [expression] has a strong money word.
  /// Searches the whole subtree so `amount * (1 + taxRate)` and
  /// `amount + order.fee` stay reported.
  static bool _mentionsMoney(Expression expression) {
    // A lone identifier has no children to visit; judge its own name.
    if (expression is SimpleIdentifier) {
      return _hasStrongMoneyWord(expression.name);
    }
    // Compound expression: any financial identifier anywhere below counts,
    // so `1 + taxRate` or `order.fee` can vouch for the bare `amount`.
    final _MoneyWordFinder finder = _MoneyWordFinder();
    expression.visitChildren(finder);
    return finder.found;
  }

  /// True when the name receiving the value of [node] is financial: a declared
  /// variable, an assignment target, or the function returning it. Climbs only
  /// through wrappers that keep the value a number derived from [node], so an
  /// unrelated outer name (`budgetColor = tint(l - amount)`) does not count.
  static bool _resultIsMoney(BinaryExpression node) {
    AstNode current = node;
    AstNode? parent = node.parent;
    while (parent is ParenthesizedExpression ||
        parent is BinaryExpression ||
        parent is ConditionalExpression ||
        // `(amount * 0.1).roundToDouble()`: only when we are the receiver.
        (parent is MethodInvocation && parent.target == current)) {
      current = parent!;
      parent = current.parent;
    }

    // `final fee = amount * rate;` - the declared name names the quantity.
    if (parent is VariableDeclaration) {
      return _hasStrongMoneyWord(parent.name.lexeme);
    }
    // `invoice.total = amount * rate;` - judge the assignment target.
    if (parent is AssignmentExpression) {
      return _mentionsMoney(parent.leftHandSide);
    }
    // `return amount * rate;` - the enclosing function's name stands in for
    // the receiving variable.
    if (parent is ReturnStatement || parent is ExpressionFunctionBody) {
      return _enclosingFunctionIsMoney(parent!);
    }
    // Any other consumer (argument, condition, string interpolation) gives no
    // evidence the value is money, so the bare `amount` stays unflagged.
    return false;
  }

  /// Checks the name of the nearest named function around a returned value.
  /// A closure has no name of its own, so the search stops there.
  static bool _enclosingFunctionIsMoney(AstNode returned) {
    AstNode? current = returned.parent;
    while (current != null) {
      // Named method: its name describes what it returns (`computeTax`).
      if (current is MethodDeclaration) {
        return _hasStrongMoneyWord(current.name.lexeme);
      }
      // Named top-level/local function: same reasoning.
      if (current is FunctionDeclaration) {
        return _hasStrongMoneyWord(current.name.lexeme);
      }
      // Anonymous closure (not the body of a FunctionDeclaration): it has no
      // name to vouch for the value, and an outer function's name would
      // describe a different return value, so stop without claiming money.
      if (current is FunctionExpression &&
          current.parent is! FunctionDeclaration) {
        return false;
      }
      current = current.parent;
    }
    // Reached the top of the tree without a named function.
    return false;
  }

  /// True when [operand] makes [node] financial arithmetic. A bare `amount`
  /// needs corroboration from [other] or from the result's name; every other
  /// financial identifier is enough by itself.
  static bool _isMoneyOperand(
    Expression operand,
    Expression other,
    BinaryExpression node,
  ) {
    // Non-identifier operands (literals, property accesses, calls) are not
    // judged by name here; only a financial-looking identifier qualifies.
    if (operand is! SimpleIdentifier || !_looksFinancial(operand.name)) {
      return false;
    }
    // Any financial name other than a bare `amount` is conclusive alone.
    if (!_isBareAmount(operand)) return true;
    // Bare `amount` is ambiguous (animation/geometry helpers): require the
    // other operand or the receiving name to show a strong money word.
    return _mentionsMoney(other) || _resultIsMoney(node);
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final String op = node.operator.lexeme;
      // Check arithmetic operators
      if (op != '+' && op != '-' && op != '*' && op != '/') return;

      // Check if either operand looks like money
      final Expression left = node.leftOperand;
      final Expression right = node.rightOperand;
      if (!_isMoneyOperand(left, right, node) &&
          !_isMoneyOperand(right, left, node)) {
        return;
      }

      // Only double arithmetic loses precision; int cents/Decimal are fine.
      // A missing static type (unresolved code) yields null and never reports.
      final String? leftType = node.leftOperand.staticType?.element?.name;
      final String? rightType = node.rightOperand.staticType?.element?.name;

      if (leftType == 'double' || rightType == 'double') {
        reporter.atNode(node);
      }
    });
  }
}

/// Finds a strong money word on any identifier below an expression, for
/// [AvoidMoneyArithmeticOnDoubleRule]'s bare-`amount` corroboration.
class _MoneyWordFinder extends RecursiveAstVisitor<void> {
  /// Set once any visited identifier is unambiguously financial.
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (AvoidMoneyArithmeticOnDoubleRule._hasStrongMoneyWord(node.name)) {
      found = true;
    }
  }
}

/// Warns when scroll listeners are registered in build method.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: scroll_listener_build, scroll_handler_build
///
/// Adding scroll listeners in build() causes them to be added multiple
/// times, leading to duplicate callbacks and memory leaks.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   _scrollController.addListener(() => print('scrolling'));
///   return ListView(controller: _scrollController);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void initState() {
///   super.initState();
///   _scrollController.addListener(_onScroll);
/// }
///
/// void dispose() {
///   _scrollController.removeListener(_onScroll);
///   super.dispose();
/// }
/// ```
class AvoidRebuildOnScrollRule extends SaropaLintRule {
  AvoidRebuildOnScrollRule() : super(code: _code);

  /// Listeners added in build leak and duplicate on every rebuild.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_rebuild_on_scroll',
    '[avoid_rebuild_on_scroll] Scroll listener registered inside build() is re-added on every widget rebuild without removing the previous one. Duplicate listeners accumulate over time, firing multiple callbacks per scroll event, causing memory leaks, compounding performance degradation, and eventually crashes from excessive callback execution. {v3}',
    correctionMessage:
        'Register the scroll listener once in initState() and remove it in dispose() to prevent listener accumulation and ensure proper cleanup on widget destruction.',
    severity: DiagnosticSeverity.WARNING,
  );

  static final List<RegExp> _scrollControllerTargetRegex = [
    RegExp(r'\bscroll\b'),
    RegExp(r'\bcontroller\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'addListener') return;

      // Check if target is a scroll-related controller
      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource().toLowerCase();
      if (!_scrollControllerTargetRegex.any(
        (re) => re.hasMatch(targetSource),
      )) {
        return;
      }

      // Check if inside build method
      AstNode? current = node.parent;
      while (current != null) {
        if (current is MethodDeclaration && current.name.lexeme == 'build') {
          reporter.atNode(node);
          return;
        }
        current = current.parent;
      }
    });
  }
}

// =============================================================================
// avoid_animation_in_large_list
// =============================================================================

/// Warns when animations are used inside list item builders.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: list_item_animation, listview_animation
///
/// Animations inside ListView.builder cause performance issues because
/// they run even for off-screen items and can cause jank during scrolling.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemCount: 1000,
///   itemBuilder: (context, index) {
///     return FadeInAnimation( // 1000 animations!
///       child: ListTile(title: Text(items[index].name)),
///     );
///   },
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// // Option 1: Use AnimatedList for add/remove animations
/// AnimatedList(
///   itemBuilder: (context, index, animation) {
///     return SizeTransition(
///       sizeFactor: animation,
///       child: ListTile(title: Text(items[index].name)),
///     );
///   },
/// )
///
/// // Option 2: Animate only visible items
/// ListView.builder(
///   itemBuilder: (context, index) {
///     return VisibilityDetector(
///       onVisibilityChanged: (info) {
///         if (info.visibleFraction > 0.5) startAnimation();
///       },
///       child: ListTile(...),
///     );
///   },
/// )
/// ```
class AvoidAnimationInLargeListRule extends SaropaLintRule {
  AvoidAnimationInLargeListRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_animation_in_large_list',
    '[avoid_animation_in_large_list] Animation widget inside ListView builder. '
        'All items run animations even when off-screen, causing performance issues. {v2}',
    correctionMessage:
        'Use AnimatedList for enter/exit animations, or animate only visible items.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _animationWidgets = <String>{
    'AnimatedContainer',
    'AnimatedOpacity',
    'AnimatedPositioned',
    'AnimatedPadding',
    'AnimatedAlign',
    'AnimatedScale',
    'AnimatedRotation',
    'AnimatedSlide',
    'FadeTransition',
    'ScaleTransition',
    'SlideTransition',
    'RotationTransition',
    'TweenAnimationBuilder',
    'Lottie',
    'Hero',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check if this is ListView.builder or similar
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;

      final String targetName = target.name;
      if (targetName != 'ListView' &&
          targetName != 'GridView' &&
          targetName != 'CustomScrollView') {
        return;
      }

      final String methodName = node.methodName.name;
      if (methodName != 'builder' && methodName != 'separated') return;

      // Check itemBuilder for animation widgets
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument) {
          final String paramName = arg.name.lexeme;
          if (paramName == 'itemBuilder') {
            final String builderSource = arg.argumentExpression.toSource();

            for (final String animWidget in _animationWidgets) {
              if (builderSource.contains(animWidget)) {
                reporter.atNode(node);
                return;
              }
            }
          }
        }
      }
    });
  }
}

// =============================================================================
// prefer_lazy_loading_images
// =============================================================================

/// Warns when images are loaded without lazy loading in scrollable views.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: lazy_load_images, image_preload
///
/// Loading all images immediately in a scrollable list wastes bandwidth and
/// memory. Use lazy loading to fetch images only when they become visible.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) {
///     return Image.network(imageUrls[index]); // Loads all images immediately
///   },
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) {
///     return CachedNetworkImage(
///       imageUrl: imageUrls[index],
///       placeholder: (context, url) => CircularProgressIndicator(),
///       errorWidget: (context, url, error) => Icon(Icons.error),
///     );
///   },
/// )
///
/// // Or use FadeInImage for built-in placeholder support
/// FadeInImage.memoryNetwork(
///   placeholder: kTransparentImage,
///   image: imageUrls[index],
/// )
/// ```
class PreferLazyLoadingImagesRule extends SaropaLintRule {
  PreferLazyLoadingImagesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_lazy_loading_images',
    '[prefer_lazy_loading_images] Image.network in ListView builder without '
        'lazy loading. All images load immediately, wasting bandwidth and memory. {v2}',
    correctionMessage:
        'Use CachedNetworkImage or FadeInImage for lazy loading with placeholders.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for Image.network inside itemBuilder
      if (node.methodName.name != 'network') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Image') return;

      // Check if inside an itemBuilder
      bool isInsideBuilder = false;
      AstNode? current = node.parent;

      while (current != null) {
        if (current is NamedArgument) {
          final String paramName = current.name.lexeme;
          if (paramName == 'itemBuilder' ||
              paramName == 'builder' ||
              paramName == 'separatorBuilder') {
            isInsideBuilder = true;
            break;
          }
        }
        if (current is FunctionDeclaration || current is MethodDeclaration) {
          break;
        }
        current = current.parent;
      }

      if (isInsideBuilder) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// Performance Best Practices (from v4.1.7)
// =============================================================================

/// Warns when widget types change conditionally, destroying Elements.
///
/// Since: v4.1.8 | Updated: v4.13.0 | Rule version: v2
///
/// Returning the same widget type with same key reuses Elements. Changing
/// widget types or keys destroys Elements, losing state and causing expensive
/// rebuilds.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   if (isLoading) {
///     return CircularProgressIndicator(); // Type A
///   }
///   return MyContent(); // Type B - Element destroyed on toggle!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return Stack(children: [
///     MyContent(),
///     if (isLoading) CircularProgressIndicator(),
///   ]);
/// }
/// ```
class PreferElementRebuildRule extends SaropaLintRule {
  PreferElementRebuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'prefer_element_rebuild',
    '[prefer_element_rebuild] Conditional return of different widget types destroys Elements. Returning the same widget type with same key reuses Elements. Changing widget types or keys destroys Elements, losing state and causing expensive rebuilds. {v2}',
    correctionMessage:
        'Use Stack, Visibility, or AnimatedSwitcher to preserve Element state. Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      final FunctionBody body = node.body;

      // Collect all return statements in the build method
      final List<ReturnStatement> returns = <ReturnStatement>[];
      _collectReturnStatementsForElement(body, returns);

      if (returns.length < 2) return;

      // Check if returns are in different branches of conditionals
      final Set<String> returnTypes = <String>{};
      for (final ReturnStatement ret in returns) {
        final Expression? expr = ret.expression;
        if (expr is InstanceCreationExpression) {
          returnTypes.add(expr.constructorName.type.name.lexeme);
        } else if (expr is MethodInvocation) {
          returnTypes.add(expr.methodName.name);
        }
      }

      // If different widget types are returned, warn
      if (returnTypes.length > 1) {
        reporter.atNode(node);
      }
    });
  }

  void _collectReturnStatementsForElement(
    AstNode node,
    List<ReturnStatement> returns,
  ) {
    if (node is ReturnStatement) {
      returns.add(node);
    }
    for (final AstNode child in node.childEntities.whereType<AstNode>()) {
      _collectReturnStatementsForElement(child, returns);
    }
  }
}

/// Warns when heavy computation is done on the main isolate.
///
/// Since: v4.1.8 | Updated: v17.13.0 | Rule version: v4
///
/// Heavy computation on main isolate blocks UI (16ms budget per frame).
/// Use `compute()` or `Isolate.run()` for JSON parsing, image processing,
/// or data transforms.
///
/// Silent in projects without Flutter (server, CLI, pure Dart) unless the file
/// imports `package:flutter/`: there is no frame budget to miss there.
///
/// Limitation: the nearest pubspec decides. A pure-Dart package (e.g. a shared
/// monorepo package) consumed by a Flutter app is not reported, although it can
/// run on the UI isolate. Conversely, `dart:io` server code inside a Flutter
/// project still lints.
///
/// `parse` and `hash` calls declared by `dart:core` (`int.parse`, `Uri.parse`,
/// `Object.hash`) or `package:intl` are exempt everywhere, including in Flutter
/// apps: they are too cheap to justify an isolate.
///
/// Limitation: other calls are matched by method name only (`parse`, `hash`,
/// `compress`, `encrypt`, ...), whatever the receiver, because the cost of a
/// user-defined or third-party method cannot be known from its signature.
///
/// **BAD:**
/// ```dart
/// Future<List<User>> parseUsers(String json) async {
///   return jsonDecode(json); // Blocks main thread for large JSON!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<List<User>> parseUsers(String json) async {
///   return compute(_parseJson, json);
/// }
///
/// List<User> _parseJson(String json) => jsonDecode(json);
/// ```
class RequireIsolateForHeavyRule extends SaropaLintRule {
  RequireIsolateForHeavyRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_isolate_for_heavy',
    '[require_isolate_for_heavy] Heavy computation such as JSON decoding, image processing, or data parsing runs on the main thread, blocking the UI event loop. This prevents frame rendering, freezes animations, and makes the app unresponsive to user input. On lower-end devices, operations exceeding 16ms per frame cause visible stutter and dropped frames that degrade the user experience. {v4}',
    correctionMessage:
        'Use compute(_parse, data) or Isolate.run(() => _parse(data)) to run in background.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _heavyOperations = {
    'jsonDecode',
    'jsonEncode',
    'parse', // Often heavy for large data
    'decompress',
    'compress',
    'encrypt',
    'decrypt',
    'hash',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_heavyOperations.contains(methodName)) return;

      // FP fix: jsonEncode/jsonDecode of a map/list literal has statically
      // bounded (tiny) size, e.g. `jsonEncode({'error': message})`. Isolate
      // spawn overhead exceeds the work, so it is never "heavy".
      if (_isBoundedJsonLiteralCall(node, methodName)) return;

      // FP fix: matching by name alone also caught `int.parse`, `Uri.parse`
      // and `Object.hash`, which are never worth an isolate.
      if ((methodName == 'parse' || methodName == 'hash') &&
          _isCheapPrimitiveParse(node)) {
        return;
      }

      // FP fix: server/CLI/pure-Dart code has no UI event loop to block.
      if (_hasNoUiThread(context.filePath, node)) return;

      // Check if already inside compute() or Isolate.run()
      if (isInsideIsolate(node)) return;

      // Check if in async context (likely handling network response)
      if (!isInAsyncContext(node)) return;
      reporter.atNode(node);
    });
  }

  /// True for `jsonEncode`/`jsonDecode` whose sole positional argument is a
  /// map/list literal. Literal size is fixed at author time, so the call
  /// cannot be large input; non-literal arguments (e.g. file contents) still
  /// lint. Only the JSON names are exempt: other heavy names are unaffected.
  static bool _isBoundedJsonLiteralCall(MethodInvocation node, String name) {
    if (name != 'jsonEncode' && name != 'jsonDecode') return false;
    // Types are inferred on purpose: analyzer 14.x types argument lists as
    // NodeList<Argument>, older versions as NodeList<Expression>. Inference
    // compiles under both; the `is` checks below work on either.
    final args = node.argumentList.arguments;
    if (args.isEmpty) return false;
    final first = args.first;
    return first is SetOrMapLiteral || first is ListLiteral;
  }
}

/// Warns when Dart Finalizers are misused.
///
/// Since: v4.1.8 | Updated: v4.13.0 | Rule version: v2
///
/// Dart Finalizers run non-deterministically and add GC overhead.
/// Prefer explicit dispose() methods. Finalizers are only for native
/// resource cleanup as a safety net.
///
/// **BAD:**
/// ```dart
/// class MyResource {
///   static final Finalizer<MyResource> _finalizer =
///       Finalizer((r) => r._cleanup());
///
///   MyResource() {
///     _finalizer.attach(this, this);
///   }
///
///   void _cleanup() => print('Cleaned up'); // Non-deterministic!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class MyResource {
///   void dispose() {
///     _cleanup(); // Explicit, deterministic
///   }
/// }
/// ```
class AvoidFinalizerMisuseRule extends SaropaLintRule {
  AvoidFinalizerMisuseRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_finalizer_misuse',
    '[avoid_finalizer_misuse] Finalizer used for non-native resources. Prefer explicit dispose(). Dart Finalizers run non-deterministically and add GC overhead. Prefer explicit dispose() methods. Finalizers are only for native resource cleanup as a safety net. {v2}',
    correctionMessage:
        'Use dispose() pattern for deterministic cleanup. Finalizers are only for native FFI resources.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFieldDeclaration((FieldDeclaration node) {
      for (final VariableDeclaration variable in node.fields.variables) {
        final Expression? initializer = variable.initializer;
        if (initializer == null) continue;

        final String initSource = initializer.toSource();
        if (initSource.contains('Finalizer<') ||
            initSource.contains('Finalizer(')) {
          // Check if this class also has dispose() - if so, it's OK
          final ClassDeclaration? classDecl = _findParentClassForFinalizer(
            node,
          );
          if (classDecl != null && !_hasDisposeMethodForFinalizer(classDecl)) {
            reporter.atNode(variable);
          }
        }
      }
    });
  }

  ClassDeclaration? _findParentClassForFinalizer(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ClassDeclaration) return current;
      current = current.parent;
    }
    return null;
  }

  bool _hasDisposeMethodForFinalizer(ClassDeclaration classDecl) {
    for (final ClassMember member in classDecl.bodyMembers) {
      if (member is MethodDeclaration && member.name.lexeme == 'dispose') {
        return true;
      }
    }
    return false;
  }
}

/// Warns when jsonDecode is called on main thread without isolate.
///
/// Since: v4.1.8 | Updated: v17.13.0 | Rule version: v3
///
/// `[HEURISTIC]` - Detects jsonDecode without compute/isolate wrapper.
///
/// `jsonDecode()` for large payloads (>100KB) blocks the main thread.
/// Use `compute()` to parse JSON in a background isolate.
///
/// Silent in projects without Flutter (server, CLI, pure Dart) unless the file
/// imports `package:flutter/`.
///
/// Limitation: the nearest pubspec decides. A pure-Dart package (e.g. a shared
/// monorepo package) consumed by a Flutter app is not reported, although it can
/// run on the UI isolate. Conversely, `dart:io` server code inside a Flutter
/// project still lints.
///
/// **BAD:**
/// ```dart
/// Future<List<Item>> fetchItems() async {
///   final response = await http.get(url);
///   return jsonDecode(response.body); // Blocks UI!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<List<Item>> fetchItems() async {
///   final response = await http.get(url);
///   return compute(jsonDecode, response.body);
/// }
/// ```
class AvoidJsonInMainRule extends SaropaLintRule {
  AvoidJsonInMainRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_json_in_main',
    '[avoid_json_in_main] jsonDecode on main thread blocks UI for large payloads (100KB+). jsonDecode() for large payloads (>100KB) blocks the main thread. Use compute() to parse JSON in a background isolate. {v3}',
    correctionMessage:
        'Use compute(jsonDecode, data) or Isolate.run(() => jsonDecode(data)). Profile the affected code path to confirm the improvement under realistic workloads.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'jsonDecode') return;

      // FP fix: server/CLI/pure-Dart code has no main UI thread to block.
      if (_hasNoUiThread(context.filePath, node)) return;

      // Check if already inside compute() or Isolate.run()
      if (isInsideIsolate(node)) return;

      // Check if in async context (likely handling network response)
      if (isInAsyncContext(node)) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when synchronous I/O methods are called on the main isolate.
///
/// Since: v4.14.0 | Rule version: v1
///
/// `[HEURISTIC]` - Detects `*Sync()` method calls outside compute/Isolate.run.
///
/// Synchronous I/O (readAsStringSync, writeAsStringSync, etc.) blocks the main
/// isolate, freezing the UI and causing jank or ANR errors on mobile platforms.
///
/// **BAD:**
/// ```dart
/// void loadConfig() {
///   final content = File('config.json').readAsStringSync(); // Blocks UI!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> loadConfig() async {
///   final content = await File('config.json').readAsString();
/// }
/// ```
///
/// GitHub: https://github.com/saropa/saropa_lints/issues/17
class AvoidBlockingMainThreadRule extends SaropaLintRule {
  AvoidBlockingMainThreadRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_blocking_main_thread',
    '[avoid_blocking_main_thread] Synchronous I/O blocks the main isolate, '
        'freezing the UI and causing jank or ANR (Application Not Responding) '
        'errors on mobile platforms. Even brief blocking degrades perceived '
        'performance and user experience significantly. {v1}',
    correctionMessage:
        'Use the async equivalent (e.g., readAsString instead of '
        'readAsStringSync) or offload heavy work to an isolate with '
        'compute() or Isolate.run().',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Synchronous I/O methods that block the main thread.
  static const Set<String> _syncMethods = <String>{
    'readAsStringSync',
    'readAsBytesSync',
    'readAsLinesSync',
    'writeAsStringSync',
    'writeAsBytesSync',
    'createSync',
    'deleteSync',
    'existsSync',
    'copySync',
    'renameSync',
    'listSync',
    'createTempSync',
    'mkdirSync',
    'statSync',
    'resolveSymbolicLinksSync',
    'openSync',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // CLI tools and servers have no UI thread — sync I/O is standard practice
    final projectInfo = ProjectContext.getProjectInfo(context.filePath);
    if (projectInfo == null || !projectInfo.isFlutterProject) return;

    context.addMethodInvocation((MethodInvocation node) {
      if (!_syncMethods.contains(node.methodName.name)) return;

      // Skip if inside compute() or Isolate.run()
      if (isInsideIsolate(node)) return;

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// avoid_full_sync_on_every_launch
// =============================================================================

/// Warns when bulk data fetching is performed inside initState.
///
/// Since: v4.15.0 | Rule version: v1
///
/// Downloading an entire dataset on every app launch is slow, expensive,
/// and wastes bandwidth. Use delta sync with timestamps or change feeds
/// instead. Move bulk fetches to a background sync mechanism that only
/// downloads what has changed since the last sync.
///
/// **BAD:**
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   database.getAll(); // Fetches everything on every launch
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   syncService.syncSince(lastSyncTimestamp); // Delta sync
/// }
/// ```
class AvoidFullSyncOnEveryLaunchRule extends SaropaLintRule {
  AvoidFullSyncOnEveryLaunchRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_full_sync_on_every_launch',
    '[avoid_full_sync_on_every_launch] Bulk data fetch detected in '
        'initState. Downloading the entire dataset on every launch is slow '
        'and wastes bandwidth. This causes unnecessary network traffic and '
        'increases startup time, especially on slow connections. Use delta '
        'sync with timestamps or change feeds to only fetch what changed '
        'since the last sync. {v1}',
    correctionMessage:
        'Replace bulk fetch with delta sync using timestamps or change feeds.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Method names that suggest bulk data fetching.
  static const Set<String> _bulkFetchMethods = <String>{
    'getAll',
    'fetchAll',
    'findAll',
    'listAll',
    'queryAll',
    'loadAll',
    'readAll',
    'syncAll',
    'downloadAll',
    'getAllDocuments',
    'getAllRecords',
    'getAllItems',
    'getAllUsers',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Only check initState methods
      if (node.name.lexeme != 'initState') return;

      // Visit the body for bulk fetch calls
      final FunctionBody body = node.body;
      if (body is! BlockFunctionBody) return;

      _checkForBulkFetch(body.block, reporter);
    });
  }

  void _checkForBulkFetch(Block block, SaropaDiagnosticReporter reporter) {
    for (final Statement stmt in block.statements) {
      _visitForBulkFetch(stmt, reporter);
    }
  }

  void _visitForBulkFetch(AstNode node, SaropaDiagnosticReporter reporter) {
    if (node is MethodInvocation) {
      final String name = node.methodName.name;
      if (_bulkFetchMethods.contains(name)) {
        reporter.atNode(node);
        return;
      }
    }

    for (final AstNode child in node.childEntities.whereType<AstNode>()) {
      // Don't descend into nested function declarations
      if (child is FunctionExpression || child is FunctionDeclaration) continue;
      _visitForBulkFetch(child, reporter);
    }
  }
}

// =============================================================================
// avoid_cache_stampede
// =============================================================================

/// Warns when an async method uses a Map cache without in-flight dedup.
///
/// Since: v5.1.0 | Updated: v17.13.0 | Rule version: v3
///
/// A **cache stampede** (thundering herd) occurs when multiple concurrent
/// callers all miss the cache simultaneously and each triggers a separate
/// expensive fetch. In Dart's async event loop, this is real: two `await`
/// calls can both see an empty cache before either completes.
///
/// Reports a method that looks up a field or top-level `Map` (directly or
/// through a `final` local alias) and then writes it (`[]=`, `??=`,
/// `putIfAbsent`, `update`, `addAll`, `addEntries`), with an `await` or
/// `await for` on the way. Needs resolved types.
///
/// Silent when the method, or a method of the same type that it calls, uses a
/// pending-work tracker (`Map<K, Future>`, `Map<K, Completer>`, `Future<Map>`,
/// `Completer<Map>`), or the body uses a lock.
///
/// Silent too for a `Map<K, bool>` busy flag set between the lookup and the
/// first `await`.
///
/// Limitations: only methods are checked, not top-level functions. Local maps,
/// map parameters, and maps reached through a local or parameter
/// (`options.headers`) are never reported, because the map's owner and lifetime
/// are unknown. A lookup is `[]`, `containsKey`, `??=` or `putIfAbsent`;
/// `isEmpty` and `keys` are not. A getter and the field it returns count as
/// different maps. Placeholders of other types written before the `await` are
/// not recognized as claiming the key.
///
/// Control flow is approximated. An `await` is ignored when it is in a closure,
/// in another `if`/`switch`/ternary arm than the write (even inside a loop), or
/// in a branch that returns or throws before the write (unless the write is in
/// that `try`'s `catch` or `finally`). Order across loop iterations is not
/// modeled. Only one level of helper calls is followed for trackers.
///
/// **BAD:**
/// ```dart
/// class DataRepository {
///   final Map<String, Data> _cache = {};
///
///   Future<Data> getData(String id) async {
///     if (_cache.containsKey(id)) return _cache[id]!;
///     final data = await _api.fetch(id); // N concurrent fetches!
///     _cache[id] = data;
///     return data;
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class DataRepository {
///   final Map<String, Data> _cache = {};
///   final Map<String, Future<Data>> _inFlight = {};
///
///   Future<Data> getData(String id) async {
///     final hit = _cache[id];
///     if (hit != null) return hit;
///     return _inFlight[id] ??= _api.fetch(id).then((data) {
///       _cache[id] = data;
///       _inFlight.remove(id);
///       return data;
///     });
///   }
/// }
/// ```
class AvoidCacheStampedeRule extends SaropaLintRule {
  AvoidCacheStampedeRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.high;
  @override
  bool get usesTypeResolution => true;

  @override
  bool get requiresAsync => true;

  static const LintCode _code = LintCode(
    'avoid_cache_stampede',
    '[avoid_cache_stampede] Async method uses a Map cache without in-flight '
        'request deduplication. When multiple concurrent callers miss the cache '
        'simultaneously, each triggers a separate expensive fetch (cache '
        'stampede / thundering herd). Dart\'s async event loop means multiple '
        'awaits can interleave and all see the empty cache before any write '
        'completes. This causes redundant API calls, wasted bandwidth, '
        'potential server overload, and possible data corruption from race '
        'conditions. {v3}',
    correctionMessage:
        'Add an in-flight deduplication Map<String, Future<T>> and use the '
        '??= pattern: _inFlight[key] ??= fetch(key).then((data) { ... }). '
        'Or wrap the cache access in a Lock from package:synchronized.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      final FunctionBody body = node.body;
      // A stampede needs an await between lookup and write, so only async
      // block bodies can contain one (this also skips abstract methods).
      if (body is! BlockFunctionBody || !body.isAsynchronous) return;
      // A lock is an explicit coalescing mechanism.
      if (_lockSourceRegex.hasMatch(body.toSource())) return;

      // Collect lookups, awaits, and writes by resolved element, not by text:
      // matching `[`, `!= null`, or any `x[y] =` flagged methods that merely
      // assembled a local result map and had no cache at all.
      final _CacheAccessCollector access = _CacheAccessCollector();
      body.accept(access);
      if (!access.populatesCacheAcrossAwait) return;

      // Already deduplicated: concurrent callers share one pending future.
      if (access.usesInFlightTracker || _helperUsesTracker(node, access)) {
        return;
      }

      reporter.atToken(node.name, code);
    });
  }

  // `??=` is deliberately absent: `cache[k] ??= await load(k)` still
  // stampedes. A `??=` on a tracker is covered by the tracker check.
  static final RegExp _lockSourceRegex = RegExp(
    r'\bsynchronized\b|\bLock\s*\(',
  );

  /// Whether a sibling method that [node] calls uses a pending-work tracker.
  ///
  /// A tracker only counts when it is actually reached from the method: merely
  /// declaring one (for example an unrelated `Future<Map>` config field)
  /// deduplicates nothing.
  static bool _helperUsesTracker(
    MethodDeclaration node,
    _CacheAccessCollector access,
  ) {
    // The member's parent is the class or its body, depending on the analyzer
    // version; either way its children include the sibling methods.
    final Iterable<MethodDeclaration> siblings =
        node.parent?.childEntities.whereType<MethodDeclaration>() ?? const [];
    return siblings.any((sibling) {
      final Element? element = sibling.declaredFragment?.element;
      if (sibling == node || !access.invoked.contains(element)) return false;
      final _CacheAccessCollector helper = _CacheAccessCollector();
      sibling.body.accept(helper);
      return helper.usesInFlightTracker;
    });
  }
}

/// Records how a method body touches class-level or top-level `Map` variables.
///
/// Local maps and parameters are ignored on purpose (they are not the shared
/// cache this rule is about), except `final` locals aliasing a shared map.
class _CacheAccessCollector extends RecursiveAstVisitor<void> {
  /// Offset of the earliest lookup, per cache variable.
  final Map<VariableElement, int> _firstReads = <VariableElement, int>{};

  /// Writing expressions, per cache variable. The whole expression is kept so
  /// `cache[k] = await fetch(k)` counts as writing after the await.
  final Map<VariableElement, List<AstNode>> _writes =
      <VariableElement, List<AstNode>>{};

  /// `await` expressions and `await for` loops.
  final List<AstNode> _awaits = <AstNode>[];

  /// `final` locals that refer to a shared map.
  final Map<Element, VariableElement> _aliases = <Element, VariableElement>{};

  /// Methods called by the body, for the helper check.
  final Set<Element> invoked = <Element>{};

  /// Set when the body touches a pending-work tracker.
  bool usesInFlightTracker = false;

  /// True when one variable is read, then awaited past, then written.
  bool get populatesCacheAcrossAwait => _writes.entries.any((entry) {
    final int? read = _firstReads[entry.key];
    if (read == null || _isClaimedFlag(entry.key, read)) return false;
    return entry.value.any((write) => _awaitedBetween(read, write));
  });

  /// Whether [cache] is a busy flag: a `bool` map set after the lookup with no
  /// await in between, so concurrent callers already see the key as taken.
  bool _isClaimedFlag(VariableElement cache, int read) {
    final DartType? value = _mapTypeOf(cache.type)?.typeArguments.last;
    if (value == null || !value.isDartCoreBool) return false;
    return (_writes[cache] ?? const <AstNode>[]).any(
      (write) =>
          write.offset > read &&
          !_awaits.any((at) => at.offset > read && at.offset < write.end),
    );
  }

  /// Whether some await after offset [read] can still flow into [write].
  bool _awaitedBetween(int read, AstNode write) => _awaits.any(
    (at) => at.offset > read && at.offset < write.end && _reaches(at, write),
  );

  /// Approximate control flow from [from] to [write]: source order alone
  /// reported awaits that sit in an early-return branch or in a closure.
  static bool _reaches(AstNode from, AstNode write) {
    AstNode node = from;
    // Climb only until the enclosing node also holds the write.
    while (!_contains(node, write)) {
      // A closure's await suspends the closure, not the method around it.
      if (node is FunctionExpression || node is ReturnStatement) {
        return _runsAfterExit(node, write);
      }
      final AstNode? parent = node.parent;
      if (parent == null) break;
      // Only one arm of a branch runs, so its await never precedes the other.
      if (_isInOtherArm(parent, node, write)) return false;
      if (_exitsAfter(parent, node, write)) return _runsAfterExit(node, write);
      node = parent;
    }
    return true;
  }

  static bool _contains(AstNode outer, AstNode inner) =>
      outer.offset <= inner.offset && outer.end >= inner.end;

  /// Whether [child] of [parent] and [write] sit in mutually exclusive arms.
  /// Dart switch cases do not fall through, so they are exclusive too.
  static bool _isInOtherArm(AstNode parent, AstNode child, AstNode write) {
    final List<AstNode?> arms = switch (parent) {
      IfStatement() => [parent.thenStatement, parent.elseStatement],
      ConditionalExpression() => [parent.thenExpression, parent.elseExpression],
      SwitchStatement() => parent.members,
      SwitchExpression() => parent.cases,
      _ => const <AstNode?>[],
    };
    return arms.contains(child) &&
        arms.any((arm) => arm != null && arm != child && _contains(arm, write));
  }

  /// Whether leaving [from] early can still run [write], because the write is
  /// in a `catch` or `finally` of an enclosing `try`. A closure boundary stops
  /// the search: its exit does not leave the surrounding method.
  static bool _runsAfterExit(AstNode from, AstNode write) {
    if (from is FunctionExpression) return false;
    for (AstNode? n = from.parent; n != null; n = n.parent) {
      if (n is FunctionExpression) return false;
      if (n is TryStatement && _isHandlerWrite(n, from, write)) return true;
    }
    return false;
  }

  /// Whether [write] is in [statement]'s `finally`, or in one of its `catch`
  /// clauses while [from] is in the guarded body (the awaited call can throw).
  static bool _isHandlerWrite(
    TryStatement statement,
    AstNode from,
    AstNode write,
  ) {
    final Block? cleanup = statement.finallyBlock;
    if (cleanup != null && _contains(cleanup, write)) return true;
    return _contains(statement.body, from) &&
        statement.catchClauses.any((clause) => _contains(clause, write));
  }

  /// Whether the statement list [parent], not holding [write], returns or
  /// throws at or after [child].
  static bool _exitsAfter(AstNode parent, AstNode child, AstNode write) {
    if (_contains(parent, write)) return false;
    final List<Statement> statements = switch (parent) {
      Block() => parent.statements,
      SwitchMember() => parent.statements,
      _ => const <Statement>[],
    };
    return statements.any((s) => s.offset >= child.offset && _isExit(s));
  }

  static bool _isExit(Statement statement) {
    if (statement is ReturnStatement) return true;
    if (statement is! ExpressionStatement) return false;
    final Expression expression = statement.expression;
    return expression is ThrowExpression || expression is RethrowExpression;
  }

  @override
  void visitAwaitExpression(AwaitExpression node) {
    _awaits.add(node);
    super.visitAwaitExpression(node);
  }

  @override
  void visitForStatement(ForStatement node) {
    // `await for` suspends too, without any AwaitExpression node.
    if (node.awaitKeyword != null) _awaits.add(node);
    super.visitForStatement(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final Element? local = node.declaredFragment?.element;
    final VariableElement? cache = _cacheOf(node.initializer);
    // Only `final`: a reassignable local may stop pointing at the cache.
    if (node.isFinal && local != null && cache != null) {
      _aliases[local] = cache;
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    _noteTracker(node.element);
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // An assignment target such as `_pending ??= load()` has no element on its
    // identifier; the setter is recorded on the assignment instead.
    _noteTracker(node.writeElement);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    final VariableElement? cache = _cacheOf(node.realTarget);
    final AstNode? parent = node.parent;
    if (cache != null) {
      if (parent is AssignmentExpression && parent.leftHandSide == node) {
        // `??=` and `+=` look the entry up before storing; plain `=` does not.
        if (parent.operator.lexeme != '=') _addRead(cache, node.offset);
        _addWrite(cache, parent);
      } else {
        _addRead(cache, node.offset);
      }
    }
    super.visitIndexExpression(node);
  }

  static const Set<String> _readMethods = <String>{
    'containsKey',
    'putIfAbsent',
  };
  static const Set<String> _writeMethods = <String>{
    'putIfAbsent',
    'update',
    'addAll',
    'addEntries',
  };

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = node.methodName.name;
    final Element? method = node.methodName.element;
    if (method != null) invoked.add(method.baseElement);
    final VariableElement? cache = _cacheOf(node.realTarget);
    if (cache != null) {
      if (_readMethods.contains(name)) _addRead(cache, node.offset);
      if (_writeMethods.contains(name)) _addWrite(cache, node);
    }
    super.visitMethodInvocation(node);
  }

  void _noteTracker(Element? element) {
    // Locals are not shared between callers, so only accessors count.
    if (element is! PropertyAccessorElement) return;
    if (_isInFlightTracker(element.variable.type)) usesInFlightTracker = true;
  }

  void _addRead(VariableElement cache, int offset) {
    // Traversal is in source order, so the first insert is the earliest read.
    _firstReads.putIfAbsent(cache, () => offset);
  }

  void _addWrite(VariableElement cache, AstNode write) {
    _writes.putIfAbsent(cache, () => <AstNode>[]).add(write);
  }

  /// The shared `Map` variable that [target] refers to, or null.
  VariableElement? _cacheOf(Expression? target) {
    final Expression? bare = _unwrap(target);
    // Accept `cache`, `this.cache`, and `Owner.cache` spellings.
    final (Expression? owner, SimpleIdentifier? name) = switch (bare) {
      SimpleIdentifier() => (null, bare),
      PrefixedIdentifier() => (bare.prefix, bare.identifier),
      PropertyAccess() => (bare.realTarget, bare.propertyName),
      _ => (null, null),
    };
    final Element? element = name?.element;
    // `options.headers` on a local or parameter object is not a shared cache.
    if (element == null || _isCallScoped(owner)) return null;
    // Fields and top-level variables resolve to an accessor; locals do not.
    final VariableElement? variable = element is PropertyAccessorElement
        ? element.variable
        : _aliases[element];
    if (variable == null || _mapTypeOf(variable.type) == null) return null;
    return variable;
  }

  /// [expression] without parentheses or `!`, which do not change the map.
  static Expression? _unwrap(Expression? expression) {
    final Expression? bare = expression?.unParenthesized;
    if (bare is PostfixExpression && bare.operator.lexeme == '!') {
      return _unwrap(bare.operand);
    }
    return bare;
  }

  /// Whether the object [owner] starts from a local variable or parameter, so
  /// its maps may be new on every call.
  static bool _isCallScoped(Expression? owner) {
    final Expression? root = _unwrap(owner);
    if (root is PrefixedIdentifier) return _isCallScoped(root.prefix);
    if (root is PropertyAccess) return _isCallScoped(root.realTarget);
    if (root is IndexExpression) return _isCallScoped(root.realTarget);
    final Element? element = root is SimpleIdentifier ? root.element : null;
    return element is LocalVariableElement || element is FormalParameterElement;
  }
}

/// The `Map<K, V>` view of [type] (itself or a supertype), or null.
InterfaceType? _mapTypeOf(DartType type) {
  if (type is! InterfaceType) return null;
  if (type.isDartCoreMap) return type;
  // LinkedHashMap, SplayTreeMap, and custom maps are caches too.
  for (final InterfaceType supertype in type.allSupertypes) {
    if (supertype.isDartCoreMap) return supertype;
  }
  return null;
}

/// Whether [type] can hold a pending computation for other callers to join:
/// `Map<K, Future<V>>`, `Map<K, Completer<V>>`, `Future<Map>`, `Completer<Map>`.
bool _isInFlightTracker(DartType type) {
  final InterfaceType? map = _mapTypeOf(type);
  if (map != null) return _isPending(map.typeArguments.last);
  // A single pending load of the whole map also coalesces callers.
  if (type is! InterfaceType || !_isPending(type)) return false;
  return type.typeArguments.any((arg) => _mapTypeOf(arg) != null);
}

/// Whether [type] is a `Future`, `FutureOr`, or `Completer`.
bool _isPending(DartType type) {
  if (type.isDartAsyncFuture || type.isDartAsyncFutureOr) return true;
  final Element? element = type.element;
  return element?.name == 'Completer' && element?.library?.name == 'dart.async';
}

// =============================================================================
// prefer_binary_format
// =============================================================================

/// Prefer Protocol Buffers or MessagePack for high-frequency or large JSON.
///
/// Since: v5.1.0 | Updated: v17.13.0 | Rule version: v2
///
/// jsonDecode in hot paths (Timer.periodic, stream.listen/onData) can block the
/// UI isolate. Suggests protobuf/MessagePack or compute(). Skips when project
/// already uses protobuf, messagepack, or msgpack_dart. Test files skipped.
/// Heuristic: hot path is inferred from enclosing FunctionBody source.
///
/// Silent in projects without Flutter unless the file imports
/// `package:flutter/`: there is no UI isolate to block there.
class PreferBinaryFormatRule extends SaropaLintRule {
  PreferBinaryFormatRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_binary_format',
    '[prefer_binary_format] jsonDecode in a hot path (timer/stream). Consider protobuf or MessagePack for better performance. {v2}',
    correctionMessage:
        'For high-frequency or large payloads, consider Protocol Buffers (package:protobuf) or MessagePack, or use compute() to offload parsing.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final path = context.filePath;
    if (ProjectContext.hasDependency(path, 'protobuf') ||
        ProjectContext.hasDependency(path, 'messagepack') ||
        ProjectContext.hasDependency(path, 'msgpack_dart')) {
      return;
    }
    if (context.isInTestDirectory) return;

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'decode' &&
          node.methodName.name != 'jsonDecode') {
        return;
      }
      final String outer =
          node.thisOrAncestorOfType<FunctionBody>()?.toSource() ?? '';
      if (!outer.contains('Timer.periodic') &&
          !outer.contains('listen(') &&
          !outer.contains('onData')) {
        return;
      }
      // FP fix: server/CLI/pure-Dart code has no UI isolate to block.
      if (_hasNoUiThread(path, node)) return;
      reporter.atNode(node);
    });
  }
}

// =============================================================================
// prefer_pool_pattern
// =============================================================================

/// Prefer object pools for high-frequency allocations in hot loops.
///
/// Non-const object creation inside Timer.periodic, addListener, or
/// addPersistentFrameCallback can cause GC pressure. Skips cheap types (Offset,
/// Size, Rect, Color, BorderRadius, Point). Test files skipped. Heuristic:
/// hot path inferred from enclosing body source; no field-count check.
class PreferPoolPatternRule extends SaropaLintRule {
  PreferPoolPatternRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_pool_pattern',
    '[prefer_pool_pattern] Non-const object creation in a hot path (timer/animation). Consider an object pool to reduce GC pressure.',
    correctionMessage:
        'Consider an object pool to reuse instances. See package:object_pool or implement a custom pool.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _cheapTypes = <String>{
    'Offset',
    'Size',
    'Rect',
    'Color',
    'BorderRadius',
    'Point',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    if (context.isInTestDirectory) return;
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (node.isConst) return;
      final name = node.constructorName.type.name.lexeme;
      if (_cheapTypes.contains(name)) return;
      final String outer =
          node.thisOrAncestorOfType<FunctionBody>()?.toSource() ?? '';
      if (!outer.contains('Timer.periodic') &&
          !outer.contains('addListener') &&
          !outer.contains('addPersistentFrameCallback')) {
        return;
      }
      reporter.atNode(node);
    });
  }
}

// =============================================================================
// prefer_disk_cache_for_persistence
// =============================================================================

/// Prefer disk cache for persistence when data must survive process restarts.
class PreferDiskCacheForPersistenceRule extends SaropaLintRule {
  PreferDiskCacheForPersistenceRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_disk_cache_for_persistence',
    '[prefer_disk_cache_for_persistence] Use disk-backed cache for data '
        'that must persist across app restarts; in-memory cache is lost on kill.',
    correctionMessage:
        'Use a disk cache (e.g. path_provider + file) for persistent data.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}
