// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:analyzer/dart/ast/ast.dart';
import 'package:meta/meta.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../fixes/async/specify_future_value_type_fix.dart';
import '../../early_exit_guard_utils.dart';
import '../../cached_future_utils.dart';
import '../../async_context_utils.dart'
    show awaitConfinedToExitingBranches, containsAwait, isMapRemoveCall;
import '../../saropa_lint_rule.dart';
import '../../target_matcher_utils.dart';
import '../../fixes/async/avoid_redundant_async_fix.dart';
import '../../fixes/async/change_to_future_void_function_fix.dart';
import '../../fixes/async/replace_async_callback_with_future_void_function_fix.dart';
import '../../fixes/async/add_to_utc_fix.dart';
import '../../fixes/async/wrap_future_ignore_in_unawaited_fix.dart';
import '../../fixes/async/add_return_await_fix.dart';
import '../../fixes/async/remove_redundant_await_fix.dart';
import '../../fixes/async/replace_future_tostring_with_await_fix.dart';
import '../../fixes/async/replace_void_with_future_void_fix.dart';
import '../../fixes/async/wrap_in_unawaited_fix.dart';
import '../../fixes/async/convert_stateless_to_stateful_for_stream_fix.dart';

/// Warns when calling .ignore() on a Future.
///
/// Since: v0.1.4 | Updated: v17.14.0 | Rule version: v7
///
/// Alias: no_future_ignore, future_ignore_error, silent_future_discard
///
/// Not reported when the same future is awaited or returned later in the same
/// function body: `ignore()` then only keeps an early error from surfacing as
/// unhandled, and the later consumer still receives it.
///
/// **Bad:**
/// ```dart
/// fetch().ignore(); // nobody ever sees the error
/// ```
///
/// **Good:**
/// ```dart
/// completer.future.ignore(); // marks an early error as handled
/// await prepare();
/// return await completer.future; // the error still arrives here
/// ```
///
/// **Quick fix available:** Replaces `x.ignore()` with `unawaited(x)`.
class AvoidFutureIgnoreRule extends SaropaLintRule {
  AvoidFutureIgnoreRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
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

  static const LintCode _code = LintCode(
    'avoid_future_ignore',
    '[avoid_future_ignore] Calling Future.ignore() discards all errors and exceptions from the Future, causing failures to go unnoticed. This can result in silent bugs, missed exceptions, and unreliable app behavior, especially in production where error reporting is critical. {v7}',
    correctionMessage:
        'Use await to handle the Future, unawaited() if you intentionally ignore it, or add .catchError() to log or handle errors. Never ignore errors in production code.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'ignore') return;

      // Check if this is likely called on a Future
      final Expression? target = node.target;
      if (target == null) return;

      // Check the static type if available
      final DartType? type = target.staticType;
      if (type == null || !_staticTypeIsFuture(type)) return;
      // A later await/return of this same future still delivers the error, so
      // nothing is discarded.
      if (_IgnoredFutureUse.isConsumedLater(node, target)) return;
      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        WrapFutureIgnoreInUnawaitedFix(context: context),
  ];
}

/// Decides whether the future behind an `ignore()` call is still awaited or
/// returned afterwards (support for [AvoidFutureIgnoreRule]).
///
/// Deliberately narrow: anything it cannot prove to be the same future object
/// (a method call, a hand-written getter, a reassigned variable) stays reported.
abstract final class _IgnoredFutureUse {
  /// True when a later `await`/`return` in the same function body reads the
  /// same future as [target], on a path reachable from [ignoreCall].
  static bool isConsumedLater(MethodInvocation ignoreCall, Expression target) {
    final List<Element>? receiver = _stablePath(target);
    final FunctionBody? body = ignoreCall.thisOrAncestorOfType<FunctionBody>();
    // No stable receiver or no enclosing body: nothing can be proven.
    if (receiver == null || body == null) return false;

    final _FutureUseCollector uses = _FutureUseCollector();
    body.accept(uses);

    return uses.consumed.any((Expression use) {
      // Only later reads count; `if (x) return f; f.ignore();` discards.
      if (use.offset < ignoreCall.end) return false;
      // A closure's await may never run, so it proves nothing.
      if (use.thisOrAncestorOfType<FunctionBody>() != body) return false;
      final List<Element>? path = _stablePath(use);
      if (path == null || !_samePath(path, receiver)) return false;
      return _isReachable(ignoreCall, use) &&
          !_isReassigned(ignoreCall, use, receiver, uses.writes);
    });
  }

  /// The elements named by [expression] (`f`, `c.future`, `this.pending`), or
  /// null when re-evaluating it could produce a different future.
  static List<Element>? _stablePath(Expression expression) {
    final Expression read = expression.unParenthesized;
    // `this` adds no segment, so `this.pending` and `pending` compare equal.
    if (read is ThisExpression) return <Element>[];
    if (read is SimpleIdentifier) {
      final Element? element = _stableElement(read.element);
      return element == null ? null : <Element>[element];
    }
    final Expression prefix;
    final SimpleIdentifier name;
    if (read is PrefixedIdentifier) {
      prefix = read.prefix;
      name = read.identifier;
    } else if (read is PropertyAccess) {
      // `realTarget` covers cascade sections, where `target` is null.
      prefix = read.realTarget;
      name = read.propertyName;
    } else {
      // Method calls, index reads, etc. can yield a new future each time.
      return null;
    }
    final List<Element>? head = _stablePath(prefix);
    final Element? tail = _stableElement(name.element);
    return head == null || tail == null ? null : <Element>[...head, tail];
  }

  /// [element] without generic substitution, if reading it twice yields the
  /// same object absent an assignment; otherwise null.
  static Element? _stableElement(Element? element) {
    // Variables, plus the static/import qualifiers that can precede them.
    if (element is LocalVariableElement ||
        element is FormalParameterElement ||
        element is InterfaceElement ||
        element is PrefixElement) {
      return element?.baseElement;
    }
    if (element is! GetterElement) return null;
    // Field or top-level variable reads are stable; a hand-written getter may
    // build a new future per call. `Completer.future` is the known exception.
    if (element.isOriginVariable) return element.baseElement;
    final bool isCompleterFuture =
        element.name == 'future' &&
        element.enclosingElement.name == 'Completer' &&
        element.library.uri.toString() == 'dart:async';
    return isCompleterFuture ? element.baseElement : null;
  }

  /// Whether both paths name the same declarations, segment by segment, so
  /// that `a.future` never matches `b.future`.
  static bool _samePath(List<Element> a, List<Element> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// False when control cannot flow from [from] to [to]: they sit in exclusive
  /// branches, or the block holding [from] exits before reaching [to].
  static bool _isReachable(AstNode from, AstNode to) {
    // Walk up from the `ignore()` call one ancestor at a time, stopping at the
    // function body: control cannot leave the function and come back, so
    // nothing above it matters.
    AstNode node = from;
    AstNode? parent = node.parent;
    while (parent != null && parent is! FunctionBody) {
      if (!_contains(parent, to)) {
        // Still inside the branch of `ignore()`: look for an early exit.
        // A `return`/`break`/`throw` after the call in this block means the
        // later read is skipped, so the future is never consumed on this path.
        if (_exitsAfter(parent, node)) return false;
      } else if (!_contains(node, to)) {
        // First common ancestor: reject the exclusive-branch shapes.
        // `if (c) { f.ignore(); } else { await f; }` - the two arms never
        // both run, so the `await` does not consume what `ignore()` dropped.
        if (parent is IfStatement && node == parent.thenStatement) {
          final Statement? other = parent.elseStatement;
          if (other != null && _contains(other, to)) return false;
        }
        // Different `case` bodies of one `switch` are likewise exclusive
        // (Dart has no implicit fall-through between non-empty cases).
        if (parent is SwitchStatement && node is SwitchMember) return false;
      }
      node = parent;
      parent = node.parent;
    }
    // No exit or exclusive-branch split found: the read can follow the call.
    return true;
  }

  /// Whether a statement following [child] in [parent] leaves the block.
  static bool _exitsAfter(AstNode parent, AstNode child) {
    final List<Statement> statements;
    if (parent is Block) {
      statements = parent.statements;
    } else if (parent is SwitchMember) {
      statements = parent.statements;
    } else {
      return false;
    }
    return statements.any(
      (Statement s) =>
          s.offset >= child.end &&
          (s is ReturnStatement ||
              s is BreakStatement ||
              s is ContinueStatement ||
              (s is ExpressionStatement &&
                  (s.expression is ThrowExpression ||
                      s.expression is RethrowExpression))),
    );
  }

  /// Whether the receiver (or a prefix of it, such as `c` in `c.future`) is
  /// assigned between the `ignore()` and the later read, which would make the
  /// read refer to a different future.
  static bool _isReassigned(
    AstNode ignoreCall,
    AstNode use,
    List<Element> receiver,
    List<({int offset, String target})> writes,
  ) {
    int start = ignoreCall.end;
    // A loop around only the `ignore()` re-runs its earlier assignments before
    // the read, so the whole loop is part of the window.
    AstNode? node = ignoreCall.parent;
    while (node != null && node is! FunctionBody && !_contains(node, use)) {
      if (node is ForStatement ||
          node is WhileStatement ||
          node is DoStatement) {
        start = node.offset;
      }
      node = node.parent;
    }
    // Names, not elements: an assignment target resolves to the setter, and a
    // shadowing name only errs toward reporting.
    final String path = receiver.map((Element e) => e.name).join('.');
    return writes.any((({int offset, String target}) write) {
      if (write.offset < start || write.offset >= use.offset) return false;
      final String written = write.target.replaceFirst('this.', '');
      return path == written || path.startsWith('$written.');
    });
  }

  /// Source-range containment, used for the ancestor checks above.
  static bool _contains(AstNode outer, AstNode inner) =>
      outer.offset <= inner.offset && inner.end <= outer.end;
}

/// Collects awaited/returned expressions and assignment targets in one body.
class _FutureUseCollector extends RecursiveAstVisitor<void> {
  /// Operands of `await` and `return`.
  final List<Expression> consumed = <Expression>[];

  /// Every assignment, as source offset plus assigned name.
  final List<({int offset, String target})> writes =
      <({int offset, String target})>[];

  @override
  void visitAwaitExpression(AwaitExpression node) {
    consumed.add(node.expression);
    super.visitAwaitExpression(node);
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    // Returning the future hands its error to the caller.
    final Expression? value = node.expression;
    if (value != null) consumed.add(value);
    super.visitReturnStatement(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    writes.add((offset: node.offset, target: node.leftHandSide.toSource()));
    super.visitAssignmentExpression(node);
  }

  @override
  void visitAssignedVariablePattern(AssignedVariablePattern node) {
    // `(a, b) = ...` reassigns without an AssignmentExpression per name.
    writes.add((offset: node.offset, target: node.name.lexeme));
    super.visitAssignedVariablePattern(node);
  }
}

/// Warns when calling toString() or using string interpolation on a Future.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v7
///
/// Alias: no_future_tostring, future_to_string, await_before_tostring
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidFutureToStringRule extends SaropaLintRule {
  AvoidFutureToStringRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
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

  static const LintCode _code = LintCode(
    'avoid_future_tostring',
    "[avoid_future_tostring] Future.toString() returns 'Instance of Future', not the resolved value. Logs show useless output, error messages fail to include actual data, and debugging async code becomes nearly impossible. {v7}",
    correctionMessage:
        'Use await to get the resolved value first: (await future).toString(). Only call toString() after the Future has completed to log meaningful information.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'toString') return;

      final Expression? target = node.target;
      if (target == null) return;

      final DartType? type = target.staticType;
      if (type != null && _staticTypeIsFuture(type)) {
        reporter.atNode(node);
      }
    });

    context.addInterpolationExpression((InterpolationExpression node) {
      final Expression expr = node.expression;
      final DartType? type = expr.staticType;
      if (type != null && _staticTypeIsFuture(type)) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceFutureToStringWithAwaitFix(context: context),
  ];
}

/// Warns when `Future<Future<T>>` is used (nested futures).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: nested_future, future_future, flatten_future
///
/// Example of **bad** code:
/// ```dart
/// Future<Future<int>> nestedFuture() async { ... }
/// ```
///
/// Example of **good** code:
/// ```dart
/// Future<int> simpleFuture() async { ... }
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidNestedFuturesRule extends SaropaLintRule {
  AvoidNestedFuturesRule() : super(code: _code);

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
    'avoid_nested_futures',
    '[avoid_nested_futures] Future<Future<T>> detected. Outer Future resolves to inner Future, not value - requires double await. Consequence: This pattern makes code harder to read, maintain, and debug, and can introduce subtle async bugs and runtime errors. {v4}',
    correctionMessage:
        'Flatten to Future<T>. If returning async result, just return it directly without wrapping.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedType((NamedType node) {
      if (node.name.lexeme == 'Future') {
        final TypeArgumentList? typeArgs = node.typeArguments;
        if (typeArgs != null && typeArgs.arguments.isNotEmpty) {
          final TypeAnnotation innerType = typeArgs.arguments.first;
          if (innerType is NamedType && innerType.name.lexeme == 'Future') {
            reporter.atNode(node);
          }
        }
      }
    });
  }
}

/// Warns when `Stream<Future<T>>` or `Future<Stream<T>>` is used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: stream_future_mix, nested_stream_future, flatten_stream
///
/// Example of **bad** code:
/// ```dart
/// Stream<Future<int>> streamOfFutures() { ... }
/// ```
///
/// Example of **good** code:
/// ```dart
/// Stream<int> directStream() async* { ... }
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidNestedStreamsAndFuturesRule extends SaropaLintRule {
  AvoidNestedStreamsAndFuturesRule() : super(code: _code);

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
    'avoid_nested_streams_and_futures',
    '[avoid_nested_streams_and_futures] Stream<Future<T>> or Future<Stream<T>> detected. Complex to consume - each item needs await or stream needs await. This increases cognitive load and can lead to memory leaks, unclosed stream subscriptions, or missed events. {v4}',
    correctionMessage:
        'Flatten the nested type by using an async* generator function or Stream.asyncMap() to produce a simpler type.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedType((NamedType node) {
      final String outerType = node.name.lexeme;
      if (outerType != 'Stream' && outerType != 'Future') return;

      final TypeArgumentList? typeArgs = node.typeArguments;
      if (typeArgs == null || typeArgs.arguments.isEmpty) return;

      final TypeAnnotation innerType = typeArgs.arguments.first;
      if (innerType is! NamedType) return;

      final String innerTypeName = innerType.name.lexeme;

      // Skip Future<Future> - already handled by AvoidNestedFuturesRule
      if (outerType == 'Future' && innerTypeName == 'Future') return;

      // Only flag Stream<Future>, Future<Stream>, Stream<Stream>
      if (innerTypeName == 'Stream' || innerTypeName == 'Future') {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when an async function is passed where a sync function is expected.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: async_callback_in_sync, async_where_sync_expected, ignored_future_return
///
/// Passing an async function to a parameter expecting a synchronous function
/// can lead to unexpected behavior where the returned Future is ignored.
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidPassingAsyncWhenSyncExpectedRule extends SaropaLintRule {
  AvoidPassingAsyncWhenSyncExpectedRule() : super(code: _code);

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
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_passing_async_when_sync_expected',
    '[avoid_passing_async_when_sync_expected] Async callback passed to a sync-only method such as forEach, map, or where. The returned Future is silently discarded, which means any errors thrown inside the callback are lost and never reported. This makes debugging extremely difficult and can hide critical failures in your application logic. {v4}',
    correctionMessage:
        'Use Future.wait() with map(), or for-loop with await, instead of forEach/where/etc.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Methods known to NOT handle async callbacks properly.
  /// These expect synchronous functions and will ignore returned Futures.
  static const Set<String> _syncOnlyMethods = <String>{
    'forEach', // List.forEach ignores Future returns
    'map', // Iterable.map doesn't await
    'where', // Iterable.where doesn't await
    'any', // Iterable.any doesn't await
    'every', // Iterable.every doesn't await
    'reduce', // Iterable.reduce doesn't await
    'fold', // Iterable.fold doesn't await
    'sort', // List.sort doesn't await
    'removeWhere', // List.removeWhere doesn't await
    'retainWhere', // List.retainWhere doesn't await
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionExpression((FunctionExpression node) {
      // Check if function is async
      if (!node.body.isAsynchronous) return;

      final AstNode? parent = node.parent;
      // Check if passed as argument
      if (parent is! ArgumentList) return;

      final AstNode? grandparent = parent.parent;

      // Only flag methods known to ignore Future returns
      if (grandparent is MethodInvocation) {
        final String methodName = grandparent.methodName.name;
        if (_syncOnlyMethods.contains(methodName)) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when async is used but no await is present in the function body.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v7
///
/// Alias: unnecessary_async, async_without_await, remove_async, require_await_in_async
///
/// Example of **bad** code:
/// ```dart
/// Future<int> getValue() async {
///   return 42;  // No await needed
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// Future<int> getValue() {
///   return Future.value(42);
/// }
/// // Or if await is actually needed:
/// Future<int> getValue() async {
///   return await someAsyncOp();
/// }
/// ```
class AvoidRedundantAsyncRule extends SaropaLintRule {
  AvoidRedundantAsyncRule() : super(code: _code);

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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AvoidRedundantAsyncFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_redundant_async',
    '[avoid_redundant_async] Declaring a function async without using await adds unnecessary Future wrapping and microtask scheduling overhead. This can make code harder to read, debug, and maintain, and may introduce subtle timing bugs. {v7}',
    correctionMessage:
        'Remove the async keyword if not needed, or add await if asynchronous behavior is required. Keep code clean and efficient.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _checkAsyncBody(node.functionExpression.body, node, reporter);
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      _checkAsyncBody(node.body, node, reporter);
    });
  }

  void _checkAsyncBody(
    FunctionBody body,
    AstNode node,
    SaropaDiagnosticReporter reporter,
  ) {
    // Only check async functions (not async*)
    if (body.isAsynchronous && !body.isGenerator) {
      // Check if body contains any await expressions
      final bool hasAwait = _containsAwait(body);
      if (!hasAwait) {
        reporter.atNode(node);
      }
    }
  }

  bool _containsAwait(AstNode node) {
    bool found = false;
    node.visitChildren(
      _AwaitFinder((AwaitExpression _) {
        found = true;
      }),
    );
    return found;
  }
}

class _AwaitFinder extends RecursiveAstVisitor<void> {
  _AwaitFinder(this.onFound);

  final void Function(AwaitExpression) onFound;

  @override
  void visitAwaitExpression(AwaitExpression node) {
    onFound(node);
    super.visitAwaitExpression(node);
  }
}

// cspell:ignore tolist

/// Warns when a Stream is converted to String via toString().
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: no_stream_tostring, stream_to_string, stream_tolist_instead
///
/// Example of **bad** code:
/// ```dart
/// print(myStream.toString());
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidStreamToStringRule extends SaropaLintRule {
  AvoidStreamToStringRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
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

  // cspell:ignore tostring
  static const LintCode _code = LintCode(
    'avoid_stream_tostring',
    "[avoid_stream_tostring] Calling toString() on a Stream returns only the type name (e.g., 'Instance of Stream'), not the actual stream data. This leads to data loss and can mislead developers or users expecting meaningful output. {v5}",
    correctionMessage:
        'Use await stream.toList() to collect all values, or listen() to process stream data. Never rely on toString() for stream contents.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'toString') return;

      final Expression? target = node.target;
      if (target == null) return;

      // Use staticType instead of string matching to avoid false positives
      // on variables like "upstream", "streamlined", etc.
      final DartType? type = target.staticType;
      if (type != null) {
        final String typeName = type.getDisplayString();
        if (typeName.startsWith('Stream')) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when .listen() result is not assigned to a variable.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: require_stream_subscription_cancel
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidUnassignedStreamSubscriptionsRule extends SaropaLintRule {
  AvoidUnassignedStreamSubscriptionsRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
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

  static const LintCode _code = LintCode(
    'avoid_unassigned_stream_subscriptions',
    '[avoid_unassigned_stream_subscriptions] Stream subscription created by listen() is not assigned to a variable. Without a reference to the StreamSubscription, you cannot cancel it during dispose, which causes memory leaks, prevents garbage collection, and allows callbacks to fire after the StatefulWidget has been destroyed and unmounted from the widget tree. {v5}',
    correctionMessage:
        'Assign to variable: final sub = stream.listen(...); then sub.cancel() in dispose.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'listen') return;

      // Check if the target is a Stream
      final Expression? target = node.target;
      if (target == null) return;

      final DartType? type = target.staticType;
      if (type == null) return;

      final String typeName = type.getDisplayString();
      if (!typeName.startsWith('Stream')) return;

      // Check if result is assigned
      final AstNode? parent = node.parent;
      if (parent is VariableDeclaration) return;
      if (parent is AssignmentExpression) return;
      if (parent is ReturnStatement) return;

      // Check if it's an expression statement (not assigned)
      if (parent is ExpressionStatement) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when .then() is used instead of async/await in async functions.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Alias: use_async_await, then_to_await, avoid_then_chain
///
/// Using async/await is generally more readable than .then() chains.
/// Only flags .then() when used inside an async function where await
/// could be used instead.
class PreferAsyncAwaitRule extends SaropaLintRule {
  PreferAsyncAwaitRule() : super(code: _code);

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
    'prefer_async_await',
    "[prefer_async_await] Using .then() inside an async function can hide errors in nested callbacks and makes code harder to debug, trace, and maintain. This can lead to missed exceptions and subtle bugs in complex async flows. {v6}",
    correctionMessage:
        'Refactor to use async/await syntax for clearer error handling and more readable code.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'then') return;

      // Only flag if inside an async function where await could be used
      final FunctionBody? enclosingBody = _findEnclosingFunctionBody(node);
      if (enclosingBody == null) return;
      if (!enclosingBody.isAsynchronous) return;

      reporter.atNode(node.methodName, code);
    });
  }

  FunctionBody? _findEnclosingFunctionBody(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionBody) return current;
      current = current.parent;
    }
    return null;
  }
}

/// Warns when await is used inline instead of assigning to a variable first.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: prefer_await_completion, inline_await, extract_await, await_variable
class PreferAssigningAwaitExpressionsRule extends SaropaLintRule {
  PreferAssigningAwaitExpressionsRule() : super(code: _code);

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
    'prefer_assigning_await_expressions',
    '[prefer_assigning_await_expressions] Inline await expression. Harder to debug and inspect intermediate values. Consequence: Extracting to a variable improves readability, makes debugging easier, and helps catch errors sooner. {v5}',
    correctionMessage:
        'Extract the await expression to a named variable: final result = await fetch(); then use result in subsequent code.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAwaitExpression((AwaitExpression node) {
      final AstNode? parent = node.parent;

      // OK if direct child of variable declaration or assignment
      if (parent is VariableDeclaration) return;
      if (parent is AssignmentExpression && parent.rightHandSide == node) {
        return;
      }

      // OK if direct child of return or expression statement
      if (parent is ReturnStatement) return;
      if (parent is ExpressionStatement) return;

      // OK if in a list/set/map literal at top level
      if (parent is ListLiteral ||
          parent is SetOrMapLiteral ||
          parent is MapLiteralEntry) {
        return;
      }

      // Warn on await used as argument or nested in expression
      if (parent is ArgumentList ||
          parent is MethodInvocation ||
          parent is BinaryExpression ||
          parent is ConditionalExpression) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Future.delayed doesn't have a comment explaining why.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: document_future_delayed, explain_delay, delay_comment
///
/// Delays should be documented to explain their purpose.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// await Future.delayed(Duration(seconds: 2));
/// ```
///
/// #### GOOD:
/// ```dart
/// // Wait for animation to complete
/// await Future.delayed(Duration(seconds: 2));
/// ```
class PreferCommentingFutureDelayedRule extends SaropaLintRule {
  PreferCommentingFutureDelayedRule() : super(code: _code);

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
    'prefer_commenting_future_delayed',
    '[prefer_commenting_future_delayed] Unexplained delay is a code smell '
        'that often hides race conditions or timing bugs. {v5}',
    correctionMessage: 'Add a comment before the delay explaining its purpose.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Syntactic path: unresolved, `Future.delayed(...)` presents as a
    // MethodInvocation with a `Future` SimpleIdentifier target.
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'Future') return;
      if (node.methodName.name != 'delayed') return;
      _reportIfUncommented(node, reporter);
    });

    // Resolved path: `Future.delayed` is a named constructor, so under
    // resolution it is an InstanceCreationExpression, not a MethodInvocation —
    // the handler above never saw it in a resolved analysis (the real analyzer's
    // mode), so the rule never fired (BUG FIX 2026-07-16).
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ConstructorName cn = node.constructorName;
      if (cn.type.name.lexeme != 'Future') return;
      if (cn.name?.name != 'delayed') return;
      _reportIfUncommented(node, reporter);
    });
  }

  /// Reports [node] when no comment precedes the delay — the "unexplained
  /// delay" the rule flags. Shared by both detection paths.
  ///
  /// The leading comment lives on the begin token of the enclosing STATEMENT,
  /// not of the `Future.delayed` node itself: in `await Future.delayed(...)` the
  /// `await` token owns the leading comment, so checking the node's own begin
  /// token (`Future`) always saw null and would fire even on a commented delay
  /// (BUG FIX 2026-07-16 — checking the statement token both lets the rule fire
  /// under resolution and stops it flagging genuinely-commented delays).
  void _reportIfUncommented(AstNode node, SaropaDiagnosticReporter reporter) {
    final Statement? statement = node.thisOrAncestorOfType<Statement>();
    final Token begin = (statement ?? node).beginToken;
    if (begin.precedingComments == null) {
      reporter.atNode(node);
    }
  }
}

/// Warns when Future-returning functions have incorrect return type annotations.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: async_return_type, future_return_type, explicit_future_type
class PreferCorrectFutureReturnTypeRule extends SaropaLintRule {
  PreferCorrectFutureReturnTypeRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'prefer_correct_future_return_type',
    '[prefer_correct_future_return_type] Missing Future return type causes '
        'callers to handle dynamic, losing type safety and IDE support. {v3}',
    correctionMessage: 'Add explicit Future<T> return type.',
    severity: DiagnosticSeverity.INFO,
  );
  @override
  bool get usesTypeResolution => true;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _checkAsyncFunction(
        node.functionExpression.body,
        node.returnType,
        node.name,
        reporter,
      );
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      _checkAsyncFunction(node.body, node.returnType, node.name, reporter);
    });
  }

  void _checkAsyncFunction(
    FunctionBody body,
    TypeAnnotation? returnType,
    Token nameToken,
    SaropaDiagnosticReporter reporter,
  ) {
    if (!body.isAsynchronous) return;
    if (body.star != null) return; // async* is Stream

    if (returnType == null) {
      reporter.atToken(nameToken);
      return;
    }

    final String typeStr = returnType.toSource();
    if (!typeStr.startsWith('Future')) {
      reporter.atNode(returnType);
    }
  }
}

/// Warns when Stream-returning functions have incorrect return type annotations.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: async_star_return_type, stream_return_type, explicit_stream_type
class PreferCorrectStreamReturnTypeRule extends SaropaLintRule {
  PreferCorrectStreamReturnTypeRule() : super(code: _code);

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
    'prefer_correct_stream_return_type',
    '[prefer_correct_stream_return_type] Missing Stream return type causes '
        'listeners to receive dynamic, losing type safety and IDE support. {v5}',
    correctionMessage: 'Add explicit Stream<T> return type.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _checkAsyncStarFunction(
        node.functionExpression.body,
        node.returnType,
        node.name,
        reporter,
      );
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      _checkAsyncStarFunction(node.body, node.returnType, node.name, reporter);
    });
  }

  void _checkAsyncStarFunction(
    FunctionBody body,
    TypeAnnotation? returnType,
    Token nameToken,
    SaropaDiagnosticReporter reporter,
  ) {
    if (!body.isAsynchronous) return;
    if (body.star == null) return; // Must be async*

    if (returnType == null) {
      reporter.atToken(nameToken);
      return;
    }

    final String typeStr = returnType.toSource();
    if (!typeStr.startsWith('Stream')) {
      reporter.atNode(returnType);
    }
  }
}

/// Warns when Future.value() is called without explicit type argument.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
class PreferSpecifyingFutureValueTypeRule extends SaropaLintRule {
  PreferSpecifyingFutureValueTypeRule() : super(code: _code);

  // The producer declines any shape it cannot rewrite safely.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        SpecifyFutureValueTypeFix(context: context),
  ];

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
    'prefer_specifying_future_value_type',
    '[prefer_specifying_future_value_type] Calling Future.value() without specifying a type returns Future<dynamic>, which loses compile-time safety. This can lead to type errors, runtime bugs, and code that is harder to maintain and refactor. {v5}',
    correctionMessage:
        'Always specify the value type explicitly: Future<Type>.value(...). This improves type safety and code clarity.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ConstructorName constructorName = node.constructorName;
      final NamedType type = constructorName.type;

      // Check for Future.value constructor
      if (type.name.lexeme != 'Future') return;
      if (constructorName.name?.name != 'value') return;

      // Check if type arguments are specified
      if (type.typeArguments == null) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when a Future is returned without await in an async function.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// In async functions, returning a Future without await can cause issues
/// with error handling and stack traces.
///
/// Example of **bad** code:
/// ```dart
/// Future<int> getValue() async {
///   return fetchData();  // Missing await
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// Future<int> getValue() async {
///   return await fetchData();
/// }
/// // Or if not async:
/// Future<int> getValue() {
///   return fetchData();
/// }
/// ```
///
/// **Quick fix available:** Adds `await` before the returned expression.
class PreferReturnAwaitRule extends SaropaLintRule {
  PreferReturnAwaitRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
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

  static const LintCode _code = LintCode(
    'prefer_return_await',
    '[prefer_return_await] Returning a Future directly from an async function skips error propagation and stack trace preservation, making debugging harder. This can hide the source of exceptions and complicate error handling. {v6}',
    correctionMessage:
        'Use return await to ensure errors are properly propagated and stack traces are preserved in async functions.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addReturnStatement((ReturnStatement node) {
      final Expression? expression = node.expression;
      if (expression == null) return;

      // Skip if already awaited
      if (expression is AwaitExpression) return;

      // Check if inside async function
      final AstNode? functionBody = _findEnclosingFunctionBody(node);
      if (functionBody is! FunctionBody) return;
      if (!functionBody.isAsynchronous) return;
      if (functionBody.isGenerator) return; // async* uses yield

      // Check if the return type is a Future
      final DartType? returnType = expression.staticType;
      if (returnType == null) return;

      if (_staticTypeIsFuture(returnType)) {
        reporter.atNode(node);
      }
    });
  }

  AstNode? _findEnclosingFunctionBody(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionBody) return current;
      current = current.parent;
    }
    return null;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddReturnAwaitFix(context: context),
  ];
}

/// Warns when `VoidCallback` is used for a callback that likely performs
/// async operations.
///
/// ## Why This Matters
///
/// `VoidCallback` is defined as `void Function()`. When you pass an async
/// function to a `VoidCallback`, Dart allows it but **silently discards the
/// returned Future**. This causes several problems:
///
/// 1. **Lost errors**: Exceptions thrown in the async callback are swallowed
/// 2. **Race conditions**: The caller can't wait for completion
/// 3. **Unpredictable state**: UI may update before the operation finishes
///
/// ## How Detection Works
///
/// This rule flags `VoidCallback` fields and parameters whose names suggest
/// async behavior:
///
/// - **Data operations**: onSubmit, onSave, onLoad, onFetch, onRefresh, onSync
/// - **Network operations**: onLogin, onLogout, onSend, onRequest
/// - **Database operations**: onDelete, onUpdate, onInsert, onCreate
/// - **File operations**: onExport, onImport, onBackup, onRestore
/// - **Processing**: onProcess, onValidate, onConfirm, onComplete
///
/// Prefixed variants (e.g., `onSubmitForm`, `onDeleteUser`) are also detected.
///
/// ## Example
///
/// ### BAD:
/// ```dart
/// class MyWidget extends StatelessWidget {
///   final VoidCallback? onSubmit;  // Future silently discarded!
///   final VoidCallback? onDelete;  // Errors will be swallowed!
///
///   void _handleTap() {
///     onSubmit?.call();  // Can't await, can't catch errors
///     showSuccessMessage();  // May run before submit completes!
///   }
/// }
/// ```
///
/// ### GOOD:
/// ```dart
/// class MyWidget extends StatelessWidget {
///   final Future<void> Function()? onSubmit;  // Explicit async signature
///   final Future<void> Function()? onDelete;  // Caller can await
///
///   Future<void> _handleTap() async {
///     await onSubmit?.call();  // Properly awaited
///     showSuccessMessage();     // Runs after submit completes
///   }
/// }
/// ```
///
/// ## Why `Future<void> Function()` Instead of `AsyncCallback`?
///
/// While Flutter provides `AsyncCallback` in `package:flutter/foundation.dart`
/// (also available via `widgets.dart`/`material.dart`), we recommend the
/// explicit `Future<void> Function()` form because:

/// 1. **No Flutter-specific type dependency** — works in pure Dart and Flutter
///
/// Since: v1.4.0 | Updated: v4.13.0 | Rule version: v4
///
///    projects alike without importing Flutter foundation types
/// 2. **Self-documenting** - the signature is immediately clear
/// 3. **Consistent** - matches how parameterized async callbacks are written:
///    ```dart
///    final Future<void> Function(String id)? onDeleteItem;  // With params
///    final Future<void> Function()? onRefresh;               // Without params
///    ```
///
/// ## Quick Fix
///
/// This rule provides an automatic fix that replaces:
/// - `VoidCallback` → `Future<void> Function()`
/// - `VoidCallback?` → `Future<void> Function()?`
class PreferAsyncCallbackRule extends SaropaLintRule {
  PreferAsyncCallbackRule() : super(code: _code);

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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ChangeToFutureVoidFunctionFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'prefer_async_callback',
    '[prefer_async_callback] VoidCallback discards Futures silently. Errors will be swallowed and '
        'callers cannot await completion. {v4}',
    correctionMessage:
        'Use Future<void> Function() to allow proper async handling.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  bool get skipFixtureFiles => false;

  /// Callback names that strongly suggest async behavior.
  static const Set<String> _asyncSuggestingNames = <String>{
    // Data operations
    'onSubmit',
    'onSave',
    'onLoad',
    'onFetch',
    'onRefresh',
    'onSync',
    'onUpload',
    'onDownload',

    // Network operations
    'onSend',
    'onRequest',
    'onLogin',
    'onLogout',
    'onSignIn',
    'onSignOut',
    'onAuthenticate',
    'onRegister',

    // Database operations
    'onDelete',
    'onUpdate',
    'onInsert',
    'onCreate',

    // File operations
    'onExport',
    'onImport',
    'onBackup',
    'onRestore',

    // Processing
    'onProcess',
    'onValidate',
    'onConfirm',
    'onComplete',
    'onFinish',
  };

  /// Prefixes that suggest async behavior when combined with other words.
  ///
  /// Example: `onSubmitForm`, `onDeleteUser`, `onProcessPayment`.
  /// These are checked with camelCase validation (next char must be uppercase).
  static const Set<String> _asyncSuggestingPrefixes = <String>{
    'onSubmit',
    'onSave',
    'onLoad',
    'onFetch',
    'onRefresh',
    'onSync',
    'onUpload',
    'onDownload',
    'onSend',
    'onDelete',
    'onUpdate',
    'onInsert',
    'onCreate',
    'onLogin',
    'onLogout',
    'onSignIn',
    'onSignOut',
    'onExport',
    'onImport',
    'onBackup',
    'onRestore',
    'onProcess',
    'onValidate',
    'onConfirm',
  };

  bool _isAsyncSuggestingName(String name) {
    // Direct match
    if (_asyncSuggestingNames.contains(name)) return true;

    // Check if name starts with an async-suggesting prefix
    // (e.g., onSubmitForm, onSaveData, onLoadUser)
    for (final String prefix in _asyncSuggestingPrefixes) {
      if (name.startsWith(prefix) && name.length > prefix.length) {
        // Check that next char is uppercase (proper camelCase)
        final String nextChar = name[prefix.length];
        if (nextChar == nextChar.toUpperCase() &&
            nextChar != nextChar.toLowerCase()) {
          return true;
        }
      }
    }

    return false;
  }

  bool _isVoidCallback(TypeAnnotation? type) {
    if (type == null) return false;
    final String typeStr = type.toSource();
    return typeStr == 'VoidCallback' || typeStr == 'VoidCallback?';
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check field declarations
    context.addFieldDeclaration((FieldDeclaration node) {
      final VariableDeclarationList fields = node.fields;
      final TypeAnnotation? type = fields.type;

      if (!_isVoidCallback(type)) return;

      for (final VariableDeclaration variable in fields.variables) {
        final String name = variable.name.lexeme;
        if (type != null && _isAsyncSuggestingName(name)) {
          reporter.atNode(type, code);
          break; // Only report once per declaration
        }
      }
    });

    // Check parameter declarations (in constructors and functions)
    context.addRegularFormalParameter((RegularFormalParameter node) {
      if (node.functionTypedSuffix != null) return;
      final TypeAnnotation? type = node.type;
      if (!_isVoidCallback(type)) return;

      final Token? nameToken = node.name;
      if (nameToken == null) return;

      final String name = nameToken.lexeme;
      if (type != null && _isAsyncSuggestingName(name)) {
        reporter.atNode(type, code);
      }
    });
  }
}

/// Quick fix that replaces `VoidCallback` with `Future<void> Function()`.
///
/// This fix is applied when the lint detects a VoidCallback used for a
/// callback name that suggests async behavior (e.g., onSubmit, onDelete).

/// Enforces using explicit Future-returning callbacks instead of AsyncCallback.
///
/// Since: v1.7.5 | Updated: v4.13.0 | Rule version: v3
class PreferFutureVoidFunctionOverAsyncCallbackRule extends SaropaLintRule {
  PreferFutureVoidFunctionOverAsyncCallbackRule() : super(code: _code);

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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceAsyncCallbackWithFutureVoidFunctionFix(context: context),
  ];

  @override
  String get exampleBad => 'final AsyncCallback onTap;';

  @override
  String get exampleGood => 'final Future<void> Function() onTap;';

  static const LintCode _code = LintCode(
    'prefer_future_void_function_over_async_callback',
    '[prefer_future_void_function_over_async_callback] Prefer explicit Future<void> Function() instead of AsyncCallback. Enforces using explicit Future-returning callbacks instead of AsyncCallback. {v3}',
    correctionMessage:
        'Use Future<void> Function() instead of AsyncCallback to keep the signature framework-agnostic and self-documenting.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedType((NamedType node) {
      final String source = node.toSource();
      if (source == 'AsyncCallback' || source == 'AsyncCallback?') {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Navigator.pop or context is used after await in a dialog callback.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v5
///
/// After an async operation in a dialog, the dialog may have been dismissed
/// or the context may no longer be valid. Using context after await can crash.
///
/// **BAD:**
/// ```dart
/// onPressed: () async {
///   await saveData();
///   Navigator.pop(context);  // Context may be invalid!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// onPressed: () async {
///   await saveData();
///   if (context.mounted) {
///     Navigator.pop(context);
///   }
/// }
/// ```
class AvoidDialogContextAfterAsyncRule extends SaropaLintRule {
  AvoidDialogContextAfterAsyncRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_dialog_context_after_async',
    '[avoid_dialog_context_after_async] If you call Navigator.pop() or use BuildContext after an await, the widget may have been disposed, causing a "Looking up deactivated widget" crash. This leads to app instability and poor user experience. {v5}',
    correctionMessage:
        'Always check if (context.mounted) before using BuildContext or Navigator.pop() after an await to prevent crashes.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for Navigator.pop or Navigator.of(context).pop
      final String methodName = node.methodName.name;
      if (methodName != 'pop' && methodName != 'maybePop') return;

      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource();
      if (targetSource != 'Navigator' &&
          !targetSource.startsWith('Navigator.')) {
        return;
      }

      // Check if there's an await before this in the same function
      final FunctionBody? body = _findEnclosingFunctionBody(node);
      if (body == null) return;
      if (!body.isAsynchronous) return;

      // Check if there's an await expression before this node
      final bool hasAwaitBefore = _hasAwaitBefore(body, node);
      if (!hasAwaitBefore) return;

      // Check if there's a mounted check between the await and this
      final bool hasMountedCheck = _hasMountedCheckBefore(body, node);
      if (hasMountedCheck) return;

      reporter.atNode(node);
    });
  }

  FunctionBody? _findEnclosingFunctionBody(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionBody) return current;
      current = current.parent;
    }
    return null;
  }

  bool _hasAwaitBefore(FunctionBody body, AstNode target) {
    bool foundAwait = false;
    bool reachedTarget = false;

    body.visitChildren(
      _AwaitBeforeChecker(
        (AwaitExpression awaitNode) {
          if (reachedTarget) return;
          if (awaitNode.offset < target.offset) {
            foundAwait = true;
          }
        },
        () {
          reachedTarget = true;
        },
        target,
      ),
    );

    return foundAwait;
  }

  // Returns true when a `mounted` reference appears textually BEFORE [target].
  //
  // We compare AST node offsets against the ORIGINAL source directly instead of
  // slicing `body.toSource()`. `toSource()` re-renders the body with normalized
  // whitespace and stripped comments, so an original-source offset
  // (`target.offset - body.offset`) does NOT map to the same position in the
  // re-rendered string. With comments/extra whitespace before the call, the
  // original offset runs past the matching index, so the slice wrongly captured
  // text that is actually AFTER the pop — crediting a mounted check that comes
  // later as if it guarded the pop, and silently missing real violations.
  bool _hasMountedCheckBefore(FunctionBody body, AstNode target) {
    final _MountedReferenceFinder finder = _MountedReferenceFinder(
      target.offset,
    );
    body.visitChildren(finder);
    return finder.foundBeforeTarget;
  }
}

/// Collects whether any `mounted` identifier (e.g. `mounted`, `context.mounted`,
/// `!mounted`) appears at a source offset earlier than [targetOffset]. Offsets
/// come from the original source via the AST, so they are comparable directly —
/// no re-rendered-string slicing (see [_hasMountedCheckBefore]).
class _MountedReferenceFinder extends RecursiveAstVisitor<void> {
  _MountedReferenceFinder(this.targetOffset);

  final int targetOffset;
  bool foundBeforeTarget = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == 'mounted' && node.offset < targetOffset) {
      foundBeforeTarget = true;
    }
    super.visitSimpleIdentifier(node);
  }
}

class _AwaitBeforeChecker extends RecursiveAstVisitor<void> {
  _AwaitBeforeChecker(this.onAwait, this.onReachTarget, this.target);

  final void Function(AwaitExpression) onAwait;
  final void Function() onReachTarget;
  final AstNode target;

  @override
  void visitAwaitExpression(AwaitExpression node) {
    onAwait(node);
    super.visitAwaitExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node == target) {
      onReachTarget();
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when setState or context is accessed after await without mounted check.
///
/// Since: v4.0.1 | Updated: v4.14.4 | Rule version: v5
///
/// After an async gap, the widget may have been disposed. Calling setState
/// or using context without checking mounted will cause errors.
///
/// **BAD:**
/// ```dart
/// Future<void> _loadData() async {
///   final data = await fetchData();
///   setState(() => _data = data);  // Widget may be unmounted!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> _loadData() async {
///   final data = await fetchData();
///   if (mounted) {
///     setState(() => _data = data);
///   }
/// }
/// ```
///
/// **GOOD (early-return guard):**
/// ```dart
/// Future<void> _loadData() async {
///   final data = await fetchData();
///   if (!mounted) return;
///   setState(() => _data = data);
/// }
/// ```
class CheckMountedAfterAsyncRule extends SaropaLintRule {
  CheckMountedAfterAsyncRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'check_mounted_after_async',
    '[check_mounted_after_async] setState() after await without mounted check. '
        'State may be disposed during async gap, causing "setState() called after dispose()" crash. {v5}',
    correctionMessage:
        'Add if (mounted) { setState(...) } or if (!mounted) return; before the call.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for setState or context-using methods
      if (methodName != 'setState' &&
          methodName != 'showDialog' &&
          methodName != 'showModalBottomSheet' &&
          methodName != 'showSnackBar') {
        return;
      }

      // Find enclosing async function
      final FunctionBody? body = _findEnclosingFunctionBody(node);
      if (body == null) return;
      if (!body.isAsynchronous) return;

      // Check if there's an await before this
      if (!_hasAwaitBefore(body, node)) return;

      // Check for mounted check
      if (_hasMountedGuard(body, node)) return;

      reporter.atNode(node);
    });
  }

  FunctionBody? _findEnclosingFunctionBody(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionBody) return current;
      current = current.parent;
    }
    return null;
  }

  bool _hasAwaitBefore(FunctionBody body, AstNode target) {
    bool foundAwait = false;
    bool reachedTarget = false;

    body.visitChildren(
      _AwaitBeforeChecker(
        (AwaitExpression awaitNode) {
          if (reachedTarget) return;
          if (awaitNode.offset < target.offset) {
            // Skip the target's own await (e.g., `await showDialog(...)`)
            if (awaitNode.expression == target) return;
            // Await confined to an always-exiting `if` branch the target is
            // not part of cannot precede the target on any path.
            if (_inExitingBranchExcluding(awaitNode, target, body)) return;
            foundAwait = true;
          }
        },
        () {
          reachedTarget = true;
        },
        target,
      ),
    );

    return foundAwait;
  }

  /// True when [awaitNode] sits inside an `if` (below [body]) whose awaits
  /// all live in always-exiting branches and which does not contain [target].
  bool _inExitingBranchExcluding(
    AwaitExpression awaitNode,
    AstNode target,
    FunctionBody body,
  ) {
    AstNode? current = awaitNode.parent;
    while (current != null && current != body) {
      if (current is IfStatement &&
          !(target.offset >= current.offset && target.end <= current.end) &&
          awaitConfinedToExitingBranches(current)) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  bool _hasMountedGuard(FunctionBody body, AstNode target) {
    // Check 1: Is the target inside a wrapping if-mounted block?
    AstNode? current = target.parent;
    while (current != null && current != body) {
      if (current is IfStatement) {
        final String condition = current.expression.toSource();
        if (condition.contains('mounted')) {
          return true;
        }
      }
      current = current.parent;
    }

    // Check 2: Is there an early-return mounted guard before the target?
    // Walk up from target to find each enclosing block, checking for guards
    // at each level (handles nested blocks like if-statements).
    AstNode? node = target;
    while (node != null && node != body) {
      final AstNode? parent = node.parent;
      if (parent is Block) {
        if (_hasEarlyReturnGuardInBlock(parent, node)) {
          return true;
        }
      }
      node = parent;
    }

    return false;
  }

  /// Checks if [block] contains an early-return mounted guard before [target].
  /// An early-return guard is: `if (!mounted) return;` or similar.
  /// The guard is only valid if there is no await between it and the target.
  bool _hasEarlyReturnGuardInBlock(Block block, AstNode target) {
    for (final Statement statement in block.statements) {
      // Stop when we reach or pass the target statement
      if (statement.offset >= target.offset) break;

      if (statement is! IfStatement) continue;

      final String condition = statement.expression.toSource();
      if (!condition.contains('mounted')) continue;
      // Uses shared exit detection from early_exit_guard_utils.dart
      if (!containsEarlyExit(statement.thenStatement)) continue;

      // Guard found — check no await exists between guard and target
      if (!_hasAwaitInRange(block, statement.end, target.offset)) {
        return true;
      }
    }
    return false;
  }

  // Exit detection uses shared containsEarlyExit from early_exit_guard_utils

  /// Returns true if any await expression exists in [body] between
  /// [startOffset] and [endOffset].
  bool _hasAwaitInRange(AstNode body, int startOffset, int endOffset) {
    bool found = false;
    body.visitChildren(
      _AwaitRangeChecker((AwaitExpression awaitNode) {
        if (found) return;
        if (awaitNode.offset >= startOffset && awaitNode.offset < endOffset) {
          found = true;
        }
      }),
    );
    return found;
  }
}

/// Visitor that finds await expressions and calls a callback for each.
class _AwaitRangeChecker extends RecursiveAstVisitor<void> {
  _AwaitRangeChecker(this.onAwait);

  final void Function(AwaitExpression) onAwait;

  @override
  void visitAwaitExpression(AwaitExpression node) {
    onAwait(node);
    super.visitAwaitExpression(node);
  }
}

/// Warns when WebSocket message is handled without validation.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// WebSocket messages from external sources should be validated
/// before processing to prevent security issues and crashes.
///
/// **BAD:**
/// ```dart
/// socket.listen((message) {
///   final data = jsonDecode(message);
///   processData(data['value']);  // No validation!
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// socket.listen((message) {
///   try {
///     final data = jsonDecode(message);
///     if (data is Map && data.containsKey('value')) {
///       processData(data['value']);
///     }
///   } catch (e) {
///     handleError(e);
///   }
/// });
/// ```
class RequireWebsocketMessageValidationRule extends SaropaLintRule {
  RequireWebsocketMessageValidationRule() : super(code: _code);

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
    'require_websocket_message_validation',
    '[require_websocket_message_validation] Unvalidated WebSocket messages '
        'crash when malformed data arrives, or enable injection attacks. {v3}',
    correctionMessage:
        'Add try-catch and type checking for WebSocket messages.',
    severity: DiagnosticSeverity.WARNING,
  );

  static final List<RegExp> _validationBodyPatterns = [
    RegExp(r'\btry\b'),
    RegExp(r'\bcatch\b'),
    RegExp(r'\bis\s+Map\b'),
    RegExp(r'\bis\s+List\b'),
    RegExp(r'\bcontainsKey\b'),
    RegExp(r'\?\s*\['),
    RegExp(r'\?\s*\.'),
    RegExp(r'\bif\s*\('),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'listen') return;

      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource();
      if (!targetSource.endsWith('socket') &&
          !targetSource.endsWith('Socket') &&
          !targetSource.endsWith('channel') &&
          !targetSource.endsWith('Channel')) {
        return;
      }

      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;

      final Argument firstArg = args.arguments.first;
      if (firstArg is! FunctionExpression) return;

      final String bodySource = firstArg.body.toSource();
      if (_validationBodyPatterns.any((p) => p.hasMatch(bodySource))) {
        return;
      }

      reporter.atNode(node);
    });
  }
}

/// Warns when feature flag is checked without a default/fallback value.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Feature flags may not be available (network issues, not loaded yet).
/// Always provide a default value for graceful degradation.
///
/// **BAD:**
/// ```dart
/// if (remoteConfig.getBool('new_feature')) {
///   // May throw if config not loaded!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// final isEnabled = remoteConfig.getBool('new_feature') ?? false;
/// if (isEnabled) {
///   // Safe with default
/// }
/// ```
class RequireFeatureFlagDefaultRule extends SaropaLintRule {
  RequireFeatureFlagDefaultRule() : super(code: _code);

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
    'require_feature_flag_default',
    '[require_feature_flag_default] Missing default causes null/zero when '
        'remote config fetch fails, breaking expected feature behavior. {v3}',
    correctionMessage:
        'Use ?? operator or provide default in getBool/getString.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _remoteConfigTargetNames = {
    'remoteConfig',
    'RemoteConfig',
    'featureFlag',
    'FeatureFlag',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for RemoteConfig get methods
      final String methodName = node.methodName.name;
      if (!methodName.startsWith('get')) return;

      final Expression? target = node.target;
      if (target == null) return;

      if (!_remoteConfigTargetNames.contains(extractTargetName(target))) return;

      // Check if there's a null-aware operator or default
      final AstNode? parent = node.parent;

      // OK if used with ?? operator
      if (parent is BinaryExpression &&
          parent.operator.type == TokenType.QUESTION_QUESTION) {
        return;
      }

      // OK if passed to a parameter with default
      if (parent is NamedArgument || parent is RecordLiteralNamedField) return;

      // OK if assigned to a variable with default
      if (parent is VariableDeclaration) return;

      reporter.atNode(node);
    });
  }
}

/// Warns when DateTime is stored or serialized without converting to UTC.
///
/// Since: v2.0.0 | Updated: v17.13.0 | Rule version: v7
///
/// Local DateTime values contain timezone offset information that becomes
/// invalid when restored in a different timezone. A timestamp saved as
/// "2024-01-15T14:30:00" in New York will be interpreted as 2:30 PM local
/// time when read in London, causing a 5-hour discrepancy. This affects
/// database storage, JSON serialization, SharedPreferences, and any
/// persistence mechanism.
///
/// The rule detects `DateTime.toIso8601String()` when used inside storage
/// contexts (database operations, JSON serialization, caching), including a
/// value returned from a block-bodied `toJson`/`toMap`/`serialize`/`encode`
/// member, also through a closure inside the returned expression. The context
/// search never goes past the enclosing statement or declaration.
///
/// A member or call is a serializer when its name, after any leading `_`,
/// starts with the whole camelCase word `encode`, `serialize`, `toJson`,
/// `toJSON` or `toMap` (the last three also in the plural): the word must not
/// be followed by a lowercase letter. `encode`, `encodeUser`, `_encode`,
/// `toJsonString` and `toMapBad` count; `encodedLabel`, `serializerName` and
/// `toMapper` do not. The words after it are not interpreted, so
/// `serializeForLog` counts even though its name suggests log text.
/// `millisecondsSinceEpoch` and `microsecondsSinceEpoch` are not
/// reported: they count from the UTC epoch, so they are the same number for a
/// local DateTime and its UTC form.
///
/// A ternary, `??` or `!` expression counts as UTC when every value it can
/// produce is a UTC expression or `null`.
///
/// Limitation: a block body that builds a map or closure result in a local
/// variable and returns that variable is not detected.
///
/// A `final`, non-`late` field is accepted as UTC in two cases. Its
/// declaration initializer is a UTC expression; or, with no such initializer,
/// every generative constructor assigns it a UTC expression or `null`, or
/// asserts it in the initializer list. A nullable field needs
/// `assert(at == null || at.isUtc)`; a non-nullable one `assert(at.isUtc)`.
/// Redirecting and factory constructors are skipped, because the constructor
/// they reach is checked itself.
///
/// An assert is a declared invariant, not a proof: it runs only when asserts
/// are enabled and is stripped from release builds. It is not legal in a
/// `const` constructor. Constructor callers are never traced, so a caller's
/// `.toUtc()` still warns until the class adds the assert.
///
/// A field is not accepted when a subclass or implementer in the same file
/// overrides its getter, whatever the override returns.
///
/// Limitation: overrides declared in other files (including `part` files) are
/// not detected, so serializing such a read is wrongly accepted.
///
/// **Quick fix available:** Inserts `.toUtc()` before the serialization call.
///
/// **BAD:**
/// ```dart
/// // Database storage
/// await db.insert({'timestamp': DateTime.now().toIso8601String()});
///
/// // JSON serialization
/// Map<String, dynamic> toJson() => {'created': createdAt.toIso8601String()};
///
/// // SharedPreferences
/// prefs.setString('lastSync', DateTime.now().toIso8601String());
/// ```
///
/// **GOOD:**
/// ```dart
/// // Database storage - UTC for consistency
/// await db.insert({'timestamp': DateTime.now().toUtc().toIso8601String()});
///
/// // JSON serialization - UTC for API exchange
/// Map<String, dynamic> toJson() => {'created': createdAt.toUtc().toIso8601String()};
///
/// // SharedPreferences - UTC for cross-device sync
/// prefs.setString('lastSync', DateTime.now().toUtc().toIso8601String());
///
/// // Field set by the caller - the class states and checks the invariant
/// class Entry {
///   Entry({required this.at}) : assert(at.isUtc);
///   final DateTime at;
///   Map<String, dynamic> toJson() => {'at': at.toIso8601String()};
/// }
/// ```
class PreferUtcForStorageRule extends SaropaLintRule {
  PreferUtcForStorageRule() : super(code: _code);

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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddToUtcFix(context: context),
  ];

  // No applicableFileTypes override: DateTime storage patterns appear in models,
  // services, repositories, widgets, and utilities. Early-exit guards on method
  // name and type provide efficient filtering without missing real violations.

  static const LintCode _code = LintCode(
    'prefer_utc_for_storage',
    '[prefer_utc_for_storage] Local time stored without UTC conversion '
        'causes incorrect values when restored in different timezones. {v7}',
    // The second sentence names the only escape hatch for a field whose UTC
    // value comes from the constructor's caller, which is never traced.
    correctionMessage:
        'Call .toUtc() before storing DateTime values. For a final field set '
        'by a constructor parameter, assert(field.isUtc), or '
        'assert(field == null || field.isUtc) if nullable, in the initializer '
        'list of every non-redirecting generative constructor (not allowed in '
        'a const constructor) also satisfies the rule.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Serializer words, shared by the call pattern and the declaration-name
  // match so both agree. The lookahead ends the word at a camelCase boundary:
  // a bare prefix match reported display code such as `encodedLabel`. The
  // match is case-sensitive because the boundary depends on letter case.
  static const String _serializerWords =
      r'(?:[tT]o(?:Json|JSON|Map)s?|[sS]erialize|[eE]ncode)(?![a-z])';

  // Storage and serialization patterns that indicate DateTime persistence.
  // Uses word boundaries (\b) to avoid false positives like 'edgeInsets',
  // 'offset', 'subset', etc.
  //
  // Categories:
  // - Database ops: insert, update, save, store, write, put
  // - Serialization: toJson, toMap, serialize, encode
  // - Caching: cache, persist
  // - Key-value storage: .setItem, .setString, .setData (requires dot prefix
  //   to avoid matching unrelated 'set' methods like setState)
  static final List<RegExp> _storagePatterns = <RegExp>[
    // Database operations
    RegExp(r'\binsert\w*\s*\(', caseSensitive: false),
    RegExp(r'\bupdate\w*\s*\(', caseSensitive: false),
    RegExp(r'\bsave\w*\s*\(', caseSensitive: false),
    RegExp(r'\bstore\w*\s*\(', caseSensitive: false),
    RegExp(r'\bwrite\w*\s*\(', caseSensitive: false),
    RegExp(r'\bput\w*\s*\(', caseSensitive: false),
    // Serialization methods, including private ones such as `_encode`
    RegExp('\\b_*$_serializerWords\\w*\\s*\\('),
    // Caching and persistence
    RegExp(r'\bcache\w*\s*\(', caseSensitive: false),
    RegExp(r'\bpersist\w*\s*\(', caseSensitive: false),
    // Key-value storage APIs (SharedPreferences, localStorage, etc.)
    // Requires dot prefix to avoid matching setState, setRange, etc.
    RegExp(r'\.set\w*\s*\(', caseSensitive: false),
  ];
  // Member names whose returned value is the serialized output. Matched
  // against the declaration's NAME only, never its body source, so unrelated
  // calls elsewhere in the member cannot mark a value as stored.
  static final RegExp _serializerName = RegExp('^_*$_serializerWords');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Only the ISO string loses the time zone; epoch getters do not.
      if (node.methodName.name != 'toIso8601String') return;

      final Expression? target = node.target;
      if (target == null) return;

      // Check if called on DateTime
      final DartType? type = target.staticType;
      if (type == null) return;
      if (!type.getDisplayString().startsWith('DateTime')) return;

      // Check if already UTC. Structural (not text-based), so
      // `DateTime.now().toUtc().toLocal()` is correctly NOT treated as UTC.
      if (_expressionIsUtc(target)) return;
      if (!_isInStorageContext(node)) return;

      // These two walk the compilation unit, so they run only once a
      // storage-context match makes reporting otherwise imminent.
      // A bare identifier (`utcNow`) may have been normalized at its
      // declaration; a field read may be UTC by construction.
      if (target is SimpleIdentifier && _isUpstreamUtc(target)) return;
      if (_fieldIsAlwaysUtc(target)) return;

      reporter.atNode(node);
    });
  }

  /// Whether the value produced at [node] reaches a storage or serialization
  /// context.
  ///
  /// The scan stops at the enclosing statement or declaration, whichever comes
  /// first. Beyond it lie sibling statements or members, so an unrelated
  /// `save(` would otherwise mark a UI label as stored.
  static bool _isInStorageContext(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      // A constructor's source includes its whole body, which an initializer
      // never feeds, so only its name is considered.
      if (current is ConstructorDeclaration) {
        return _isSerializerName(current.name?.lexeme);
      }
      final String source = current.toSource();
      if (_storagePatterns.any((RegExp p) => p.hasMatch(source))) return true;
      // A returned value leaves the member, so the member's name decides.
      if (current is ReturnStatement) return _returnsFromSerializer(current);
      if (current is Statement) return false;
      // `=>` bodies have no Statement. The name is also checked directly,
      // because a getter or generic member has no `name(` text for the
      // patterns above, while its block-bodied form is matched by name.
      if (current is MethodDeclaration) {
        return _isSerializerName(current.name.lexeme);
      }
      if (current is FunctionDeclaration) {
        return _isSerializerName(current.name.lexeme);
      }
      // Field and top-level initializers also have no Statement. Their
      // declaration is the last node scanned, never the enclosing class or file.
      if (current is ClassMember || current is CompilationUnitMember) {
        return false;
      }
      current = current.parent;
    }
    return false;
  }

  /// Whether the value of [statement] becomes the result of a method, function
  /// or constructor whose name marks it as a serializer.
  ///
  /// A closure has no name, so its returned value counts only when the closure
  /// sits inside something the enclosing member itself returns (for example
  /// `return {'all': xs.map((x) { return ...; }).toList()};`). A closure kept
  /// in a local or passed to a plain statement ends the search.
  static bool _returnsFromSerializer(ReturnStatement statement) {
    // True after leaving a closure, until its value is seen to be returned.
    bool leftClosure = false;
    AstNode? current = statement.parent;
    while (current != null) {
      if (current is MethodDeclaration) {
        return _isSerializerName(current.name.lexeme);
      }
      if (current is FunctionDeclaration) {
        return _isSerializerName(current.name.lexeme);
      }
      if (current is ConstructorDeclaration) {
        return _isSerializerName(current.name?.lexeme);
      }
      // A field or top-level variable returns nothing by name.
      if (current is ClassMember || current is CompilationUnitMember) {
        return false;
      }
      if (current is FunctionExpression &&
          current.parent is! FunctionDeclaration) {
        // A FunctionExpression owned by a declaration is that function's own
        // body; any other one is a closure.
        leftClosure = true;
      } else if (leftClosure && current is Statement) {
        // Only a `return` passes the closure's value onward.
        if (current is! ReturnStatement) return false;
        leftClosure = false;
      }
      current = current.parent;
    }
    return false;
  }

  /// Whether [name] (null for an unnamed constructor) marks a serializer.
  static bool _isSerializerName(String? name) =>
      name != null && _serializerName.hasMatch(name);

  /// Whether [expr]'s OUTERMOST form is itself a UTC conversion — a bare
  /// `.toUtc()` call, or a UTC-producing `DateTime` constructor
  /// (see [_isUtcConstructor]) — or UTC-preserving arithmetic (`.add(...)`/`.subtract(...)`) applied to
  /// one, or a compound expression accepted by [_compoundIsUtc]. Structural
  /// (not text-based) so `DateTime.now().toUtc().toLocal()` correctly reads as
  /// NOT UTC: the outermost call is `.toLocal()`, even though the substring
  /// `.toUtc()` appears earlier in the expression.
  static bool _expressionIsUtc(Expression expr) {
    final Expression unwrapped = expr.unParenthesized;
    if (_compoundIsUtc(unwrapped)) return true;
    if (unwrapped is MethodInvocation &&
        unwrapped.methodName.name == 'toUtc' &&
        unwrapped.argumentList.arguments.isEmpty) {
      return true;
    }
    // The element check keeps a look-alike user type's `.utc()` reported.
    if (unwrapped is InstanceCreationExpression &&
        _isDartCoreDateTime(unwrapped.staticType) &&
        _isUtcConstructor(unwrapped)) {
      return true;
    }
    // `.add(Duration)`/`.subtract(Duration)` preserve the UTC-ness of the
    // DateTime they're called on, so recurse into the receiver. Deliberately
    // narrow to just these two: `copyWith` can flip the offset via an
    // `isUtc:` argument, so it is NOT UTC-preserving and must NOT be
    // recursed into (nor any other DateTime method).
    if (unwrapped is MethodInvocation &&
        (unwrapped.methodName.name == 'add' ||
            unwrapped.methodName.name == 'subtract')) {
      final Expression? target = unwrapped.target;
      if (target != null && _isDartCoreDateTime(target.staticType)) {
        return _expressionIsUtc(target);
      }
    }
    return false;
  }

  /// Whether [expr] combines other expressions (`!`, ternary, `??`) such that
  /// every value it can produce is UTC or `null`. Without this,
  /// `x == null ? null : x.toUtc()` was reported although it is never local.
  static bool _compoundIsUtc(Expression expr) {
    // A null-check changes nullability only, never the time zone.
    if (expr is PostfixExpression && expr.operator.type == TokenType.BANG) {
      return _expressionIsUtc(expr.operand);
    }
    if (expr is ConditionalExpression) {
      return _isUtcOrNull(expr.thenExpression) &&
          _isUtcOrNull(expr.elseExpression);
    }
    // Both sides: a non-null left value is the result, else the right one.
    if (expr is BinaryExpression &&
        expr.operator.type == TokenType.QUESTION_QUESTION) {
      return _isUtcOrNull(expr.leftOperand) && _isUtcOrNull(expr.rightOperand);
    }
    return false;
  }

  /// Whether [expr] is UTC or the `null` literal, which stores no timestamp.
  static bool _isUtcOrNull(Expression expr) =>
      expr.unParenthesized is NullLiteral || _expressionIsUtc(expr);

  /// Whether [creation], already known to build a `dart:core` `DateTime`,
  /// always yields a UTC value: `utc(...)`, `timestamp()`, or a from-epoch
  /// constructor given a literal `isUtc: true`. A non-literal `isUtc:`
  /// argument cannot be verified, so it stays reported.
  static bool _isUtcConstructor(InstanceCreationExpression creation) {
    final String? name = creation.constructorName.name?.name;
    if (name == 'utc' || name == 'timestamp') return true;
    if (name != 'fromMillisecondsSinceEpoch' &&
        name != 'fromMicrosecondsSinceEpoch') {
      return false;
    }
    // These default to local time, so the flag must be spelled out as true.
    return creation.argumentList.arguments.any((arg) {
      if (arg is! NamedArgument || arg.name.lexeme != 'isUtc') return false;
      final Expression value = arg.argumentExpression;
      return value is BooleanLiteral && value.value;
    });
  }

  /// Whether [type] is (possibly nullable) `dart:core`'s `DateTime` — a real
  /// element/library check, not a display-string prefix match. A prefix
  /// match on `getDisplayString()` would also match an unrelated look-alike
  /// type such as a user-defined `DateTimeBag`.
  static bool _isDartCoreDateTime(DartType? type) {
    if (type is! InterfaceType) return false;
    return type.element.name == 'DateTime' && type.element.library.isDartCore;
  }

  /// Resolves [identifier] one hop back via its resolved element to see
  /// whether the value was already normalized to UTC where it was defined,
  /// even though the receiver expression's own source text doesn't mention
  /// `.toUtc()`/`.utc`: a local variable declared `final` whose initializer
  /// is UTC (e.g. `final utcNow = DateTime.now().toUtc();`).
  ///
  /// Fields are handled separately by [_fieldIsAlwaysUtc], which inspects
  /// only the declaring class. Do NOT extend it to trace construction sites:
  /// tracing a field back to "every construction site supplies UTC" turns
  /// out to require whole-PROGRAM (not just whole-file) analysis: a field
  /// can be set via a redirecting factory constructor, a subclass
  /// constructor forwarding through `super(...)`, a mixin-application class
  /// alias (`class S = Base with M;`) inheriting the constructor, a tear-off
  /// invoked elsewhere, or — for any non-private class — a construction
  /// site in another file (or another part file of the same library) that
  /// a single-file scan can never see. An earlier version of this rule
  /// attempted a same-file-only, private-class-only approximation of this
  /// and was found to still miss several of those paths, so it was removed
  /// rather than patched further. Only suppresses when upstream UTC-ness
  /// can actually be verified; anything else falls through to reporting so
  /// real violations are never silently dropped.
  bool _isUpstreamUtc(SimpleIdentifier identifier) {
    final Element? element = identifier.element;

    if (element is LocalVariableElement) {
      return _localInitializerIsUtc(identifier, element);
    }

    return false;
  }

  /// Whether [target] reads a `final`, non-`late` instance field of a class
  /// declared in THIS compilation unit whose every initialization is UTC.
  ///
  /// Why this is sound where the removed "trace construction sites"
  /// approach was not: a `final` field can only be given a value by (a) its
  /// own declaration initializer or (b) the initializer list / initializing
  /// formals of generative constructors declared INSIDE the same class body.
  /// Subclasses, redirecting factories, mixin applications, tear-offs and
  /// other files can only reach those same constructors, never assign the
  /// field themselves. So inspecting the class's own constructors covers
  /// every write to the field. It does not cover every read: a subclass (or
  /// implementer) can override the field's getter with a non-UTC one. Only
  /// overrides in this compilation unit are seen ([_isOverriddenInUnit]).
  /// A value supplied by the caller (`this.at`) counts only when
  /// that constructor asserts it is UTC. Anything unverifiable (no assert,
  /// `late`, non-final, class declared elsewhere) returns false => reported.
  static bool _fieldIsAlwaysUtc(Expression target) {
    final SimpleIdentifier? name = _readName(target);
    if (name == null) return false;

    // A field read resolves to its synthetic getter; `.variable` is the field.
    final Element? element = name.element;
    if (element is! GetterElement) return false;
    final Object? variable = element.variable;
    if (variable is! FieldElement) return false;
    // `late final` can be assigned from any method; non-final can be reassigned.
    if (!variable.isFinal || variable.isLate || variable.isStatic) return false;

    final AstNode root = name.root;
    if (root is! CompilationUnit) return false;

    final _FieldSites sites = _FieldSites(variable);
    root.accept(sites);
    final VariableDeclaration? declaration = sites.declaration;
    final ClassDeclaration? owner = sites.owner;
    // Declared in another file/part or inherited: cannot verify.
    if (declaration == null || owner == null) return false;
    // An override replaces the value read, whatever the field itself holds.
    if (_isOverriddenInUnit(root, owner, variable)) return false;

    // (a) `final DateTime at = x.toUtc();` — the only possible assignment.
    final Expression? init = declaration.initializer;
    if (init != null) return _expressionIsUtc(init);

    // (b) No declaration initializer: every generative, non-redirecting
    // constructor must guarantee a UTC value for the field.
    bool sawConstructor = false;
    for (final ClassMember member in owner.bodyMembers) {
      if (member is! ConstructorDeclaration) continue;
      // Factories cannot initialize fields; they delegate to generative ones.
      if (member.factoryKeyword != null) continue;
      // `: this(...)` delegates to another constructor that is checked itself.
      if (member.initializers.any(
        (ConstructorInitializer i) => i is RedirectingConstructorInvocation,
      )) {
        continue;
      }
      sawConstructor = true;
      // One unproven constructor is enough to let a local time into the field.
      if (!_constructorGuaranteesUtc(member, variable.name)) return false;
    }
    return sawConstructor;
  }

  /// Whether any type in [unit] that extends or implements [owner] resolves
  /// the getter for [field] to something other than that field: its own getter
  /// or field, or one supplied by a mixin.
  static bool _isOverriddenInUnit(
    CompilationUnit unit,
    ClassDeclaration owner,
    FieldElement field,
  ) {
    final Element? base = owner.declaredFragment?.element;
    final String? name = field.name;
    if (base == null || name == null) return false;

    return unit.declarations.any((CompilationUnitMember member) {
      final Element? type = member.declaredFragment?.element;
      // Only subtypes can stand in for the owner at the read site.
      if (type is! InterfaceElement ||
          !type.allSupertypes.any((InterfaceType t) => t.element == base)) {
        return false;
      }
      final GetterElement? getter = type.thisType.lookUpGetter(
        name,
        type.library,
        concrete: true,
      );
      // `baseElement` strips generic substitution before comparing.
      return getter != null && getter.baseElement.variable != field.baseElement;
    });
  }

  /// The identifier naming what [target] reads (`at`, `e.at`, `this.at`), or
  /// null for any other shape. A null-check (`at!`) or parentheses do not
  /// change which field is read, so both are unwrapped.
  static SimpleIdentifier? _readName(Expression target) {
    Expression read = target.unParenthesized;
    if (read is PostfixExpression && read.operator.type == TokenType.BANG) {
      read = read.operand.unParenthesized;
    }
    if (read is SimpleIdentifier) return read;
    if (read is PrefixedIdentifier) return read.identifier;
    return read is PropertyAccess ? read.propertyName : null;
  }

  /// Whether [constructor] ensures the field named [field] holds no local
  /// time: it assigns a UTC expression or `null`, or its initializer list
  /// asserts that the parameter supplying the field is UTC.
  static bool _constructorGuaranteesUtc(
    ConstructorDeclaration constructor,
    String? field,
  ) {
    // Names of the parameters whose value ends up in the field unchanged,
    // starting with an initializing formal (`this.at`) for this field.
    final Set<String> sources = <String>{
      for (final FormalParameter p in constructor.parameters.parameters)
        if (p is FieldFormalParameter && p.name.lexeme == field) field!,
    };
    for (final ConstructorInitializer i in constructor.initializers) {
      if (i is! ConstructorFieldInitializer || i.fieldName.name != field) {
        continue;
      }
      final Expression value = i.expression.unParenthesized;
      // `: at = null` stores no timestamp, so it cannot store a local one;
      // without this, an `Entry.empty()` constructor defeats the others.
      if (value is NullLiteral || _expressionIsUtc(value)) return true;
      // `: at = now` copies the parameter, so asserting `now` covers `at`.
      // Parameters only: a static or top-level getter or variable can return a
      // different value on the second read, so asserting it proves nothing.
      if (value is SimpleIdentifier &&
          constructor.parameters.parameters.any(
            (FormalParameter p) => p.name?.lexeme == value.name,
          )) {
        sources.add(value.name);
      }
    }
    // Only initializer-list asserts count: they sit in the signature and
    // cannot be skipped by a branch or early return in a body.
    return constructor.initializers.any(
      (ConstructorInitializer i) =>
          i is AssertInitializer && _conditionProvesUtc(i.condition, sources),
    );
  }

  /// Whether [condition] being true implies that one of the values named in
  /// [names] is UTC (or null, which serializes no timestamp at all).
  static bool _conditionProvesUtc(Expression condition, Set<String> names) {
    final Expression expr = condition.unParenthesized;
    if (expr is BinaryExpression) {
      final TokenType op = expr.operator.type;
      // Either side of `&&` holding on its own is enough.
      if (op == TokenType.AMPERSAND_AMPERSAND) {
        return _conditionProvesUtc(expr.leftOperand, names) ||
            _conditionProvesUtc(expr.rightOperand, names);
      }
      // `x == null || x.isUtc`: the only `||` form accepted, because any
      // other left side could let a local time through.
      return op == TokenType.BAR_BAR &&
          _isNullTest(expr.leftOperand, names) &&
          _conditionProvesUtc(expr.rightOperand, names);
    }
    // `x.isUtc` parses as a PrefixedIdentifier, `x!.isUtc` as PropertyAccess.
    if (expr is PrefixedIdentifier) {
      return expr.identifier.name == 'isUtc' &&
          names.contains(expr.prefix.name);
    }
    if (expr is PropertyAccess && expr.propertyName.name == 'isUtc') {
      Expression? receiver = expr.target?.unParenthesized;
      if (receiver is PostfixExpression) receiver = receiver.operand;
      return receiver is SimpleIdentifier && names.contains(receiver.name);
    }
    return false;
  }

  /// Whether [expr] is `x == null` for some `x` named in [names].
  static bool _isNullTest(Expression expr, Set<String> names) {
    final Expression test = expr.unParenthesized;
    if (test is! BinaryExpression || test.operator.type != TokenType.EQ_EQ) {
      return false;
    }
    final Expression left = test.leftOperand;
    return left is SimpleIdentifier &&
        names.contains(left.name) &&
        test.rightOperand is NullLiteral;
  }

  /// Case 1: local variable declared `final` whose own initializer
  /// expression is already UTC. Not `final` means it could be reassigned to
  /// a non-UTC value later, so that case is left unhandled. Searches the
  /// whole compilation unit (not just the nearest enclosing function body)
  /// so a value captured by a nested closure still resolves back to its
  /// declaration in the enclosing function.
  bool _localInitializerIsUtc(SimpleIdentifier identifier, Element element) {
    final AstNode root = identifier.root;
    if (root is! CompilationUnit) return false;

    VariableDeclaration? declaration;
    root.accept(
      _FindMatchingDeclaration(element, (VariableDeclaration found) {
        declaration = found;
      }),
    );
    if (declaration == null) return false;

    final VariableDeclarationList? list =
        declaration!.parent is VariableDeclarationList
        ? declaration!.parent as VariableDeclarationList
        : null;
    if (list == null || !list.isFinal) return false;

    final Expression? initializer = declaration!.initializer;
    if (initializer == null) return false;

    return _expressionIsUtc(initializer);
  }
}

/// Finds the [VariableDeclaration] of a field and the [ClassDeclaration]
/// that owns it, for [PreferUtcForStorageRule._fieldIsAlwaysUtc].
class _FieldSites extends RecursiveAstVisitor<void> {
  _FieldSites(this._field);

  final FieldElement _field;
  VariableDeclaration? declaration;
  ClassDeclaration? owner;

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    for (final ClassMember member in node.bodyMembers) {
      if (member is! FieldDeclaration) continue;
      for (final VariableDeclaration v in member.fields.variables) {
        if (v.declaredFragment?.element == _field) {
          declaration = v;
          owner = node;
        }
      }
    }
    super.visitClassDeclaration(node);
  }
}

/// Collects the first [VariableDeclaration] whose declared element matches
/// `_target`, reporting it via [_onFound]. Still walks the rest of the
/// compilation unit after a match (`_found` only guards against reporting
/// more than once — elements are unique per declaration, so a second match
/// can't occur in practice, but the traversal itself isn't short-circuited).
class _FindMatchingDeclaration extends RecursiveAstVisitor<void> {
  _FindMatchingDeclaration(this._target, this._onFound);

  final Element _target;
  final void Function(VariableDeclaration) _onFound;
  bool _found = false;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (!_found && node.declaredFragment?.element == _target) {
      _found = true;
      _onFound(node);
    }
    super.visitVariableDeclaration(node);
  }
}

/// Warns when location request is made without a timeout.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Location requests can hang indefinitely if GPS is unavailable.
/// Always specify a timeout to prevent blocking the UI.
///
/// **BAD:**
/// ```dart
/// final position = await Geolocator.getCurrentPosition();
/// ```
///
/// **GOOD:**
/// ```dart
/// final position = await Geolocator.getCurrentPosition(
///   timeLimit: Duration(seconds: 10),
/// );
/// ```
class RequireLocationTimeoutRule extends SaropaLintRule {
  RequireLocationTimeoutRule() : super(code: _code);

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
    'require_location_timeout',
    '[require_location_timeout] Location request without timeout can hang '
        'indefinitely if GPS is unavailable, freezing the app. {v3}',
    correctionMessage:
        'Add timeLimit or timeout parameter to location request.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Methods that actually request GPS coordinates.
  static const Set<String> _gpsRequestMethods = {
    'getCurrentPosition',
    'getLastKnownPosition',
    'getLocation',
    'getPositionStream',
    'requestPosition',
  };

  /// Classes that own GPS-requesting methods.
  static const Set<String> _gpsRequestTargets = {
    'Geolocator',
    'Location', // from location package
  };

  /// Named args that indicate a timeout is configured.
  static const Set<String> _timeoutArgNames = {
    'timeLimit',
    'timeout',
    'duration',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_gpsRequestMethods.contains(methodName)) return;

      final Expression? target = node.target;
      if (target == null) return;

      // Match exact class name, not substrings
      final String targetName = _extractTargetName(target);
      if (!_gpsRequestTargets.contains(targetName)) return;

      // Check for timeout in direct arguments
      if (_hasTimeoutArg(node)) return;

      // Check for chained .timeout() on the returned Future
      if (_hasChainedTimeout(node)) return;

      reporter.atNode(node);
    });
  }

  /// Extracts the simple class/identifier name from the call target,
  /// ignoring instance chains like `widget.geolocator`.
  static String _extractTargetName(Expression target) {
    if (target is SimpleIdentifier) return target.name;
    if (target is PrefixedIdentifier) return target.identifier.name;
    if (target is PropertyAccess) return target.propertyName.name;
    return '';
  }

  /// Checks if any named argument is a timeout parameter.
  static bool _hasTimeoutArg(MethodInvocation node) {
    for (final Argument arg in node.argumentList.arguments) {
      if (arg is NamedArgument && _timeoutArgNames.contains(arg.name.lexeme)) {
        return true;
      }
    }
    return false;
  }

  /// Checks if `.timeout()` is chained anywhere on the returned Future.
  ///
  /// Handles patterns like:
  /// - `call().timeout(...)`
  /// - `call().then(...).timeout(...)`
  /// - `call().catchError(...).timeout(...)`
  static bool _hasChainedTimeout(MethodInvocation node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodInvocation && current.methodName.name == 'timeout') {
        return true;
      }
      // Walk through chained method calls and property accesses
      if (current is MethodInvocation || current is PropertyAccess) {
        current = current.parent;
        continue;
      }
      // Stop at expression boundaries
      break;
    }
    return false;
  }
}

// =============================================================================
// Part 5 Rules: Stream/Future Rules
// =============================================================================

/// Warns when a Stream is created inside a widget's build() method.
///
/// Since: v2.1.0 | Updated: v4.14.0 | Rule version: v3
///
/// Detects two patterns that create new stream subscriptions on every rebuild:
/// 1. `StreamController()` instantiation inside build()
/// 2. `StreamBuilder(stream: someMethod())` where stream: is a method call
///
/// Both cause overlapping subscriptions, memory leaks, and lost events.
/// Excludes safe constructors (`Stream.value()`, `Stream.empty()`) and
/// caching idioms (`_stream ??= method()`).
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final controller = StreamController<int>(); // Recreated every build!
///   return StreamBuilder(stream: controller.stream, ...);
/// }
/// ```
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   return StreamBuilder<List<Model>>(
///     stream: DatabaseIO.watchAll(), // New subscription every rebuild!
///     builder: (context, snapshot) => ListView(...),
///   );
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// late final Stream<List<Model>> _stream;
///
/// void initState() {
///   super.initState();
///   _stream = DatabaseIO.watchAll();
/// }
///
/// Widget build(BuildContext context) {
///   return StreamBuilder(stream: _stream, ...); // Cached field reference
/// }
/// ```
///
/// **Quick fix available:** For a `StatelessWidget` whose `build()` passes a
/// bare method call as `StreamBuilder`'s `stream:` argument (Pattern 2),
/// converts the class to a `StatefulWidget` with the stream cached in a
/// `late final` field assigned in `initState()`. Only offered when the class
/// has no fields and no methods besides `build()` — see
/// [ConvertStatelessToStatefulForStreamFix] for why.
class AvoidStreamInBuildRule extends SaropaLintRule {
  AvoidStreamInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  // Pattern 2 walks the full build body with a RecursiveAstVisitor
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_stream_in_build',
    "[avoid_stream_in_build] Creating a Stream or StreamController inside a "
        "widget's build() method causes a new stream instance on every rebuild. "
        "This leads to overlapping subscriptions, memory leaks, and lost or "
        "duplicated events. Always manage streams as persistent fields in the "
        "State class, not as local variables or inline method calls in "
        "build(). {v3}",
    correctionMessage:
        'Move all Stream and StreamController creation out of the build() '
        'method and into the State class, typically initializing them in '
        'initState() and disposing them in dispose(). For StreamBuilder, pass '
        'a cached field reference instead of a method call.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Pattern 1: StreamController() instantiation inside build()
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'StreamController') return;

      // Walk up to confirm we're inside a build() method
      if (isInsideBuildMethod(node)) {
        reporter.atNode(node);
      }
    });

    // Pattern 2: StreamBuilder(stream: method()) inside build()
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      // Confirm this is a widget class build method
      final classDecl = node.thisOrAncestorOfType<ClassDeclaration>();
      if (classDecl == null) return;
      if (!isWidgetOrStateClass(classDecl)) return;

      // Walk the build body looking for StreamBuilder stream: arguments
      node.body.visitChildren(
        _StreamInBuildVisitor((streamArgNode) {
          reporter.atNode(streamArgNode);
        }),
      );
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ConvertStatelessToStatefulForStreamFix(context: context),
  ];
}

/// Visitor that finds method invocations passed as StreamBuilder's stream:
/// argument, excluding safe patterns like Stream.value()/Stream.empty() and
/// the ??= caching idiom.
class _StreamInBuildVisitor extends RecursiveAstVisitor<void> {
  _StreamInBuildVisitor(this._onStreamCreated);

  final void Function(AstNode) _onStreamCreated;

  /// Safe Stream constructors that don't create real subscriptions.
  static const Set<String> _safeStreamConstructors = <String>{
    'value',
    'empty',
    'fromIterable',
  };

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Check for StreamBuilder(stream: method())
    final typeName = node.constructorName.type.name.lexeme;
    if (typeName == 'StreamBuilder') {
      _checkStreamArgument(node.argumentList);
    }
    super.visitInstanceCreationExpression(node);
  }

  /// Inspects the stream: named argument for method invocations.
  void _checkStreamArgument(ArgumentList argList) {
    for (final arg in argList.arguments) {
      if (arg is! NamedArgument) continue;
      if (arg.name.lexeme != 'stream') continue;

      final expr = arg.argumentExpression;
      // Unwrap the actual value — may be wrapped in an assignment
      final effectiveExpr = _unwrapAssignment(expr);
      if (effectiveExpr == null) break;

      // Flag method invocations (e.g., DatabaseIO.watchAll())
      if (effectiveExpr is MethodInvocation &&
          !_isSafeStreamMethod(effectiveExpr)) {
        _onStreamCreated(effectiveExpr);
      }

      // Flag function expression invocations (e.g., getStream()())
      if (effectiveExpr is FunctionExpressionInvocation) {
        _onStreamCreated(effectiveExpr);
      }
      break;
    }
  }

  /// Unwraps assignment expressions to get the actual value being passed.
  /// Returns null for ??= (caching idiom that should not be flagged),
  /// the RHS for plain = (still a rebuild-time creation), or the
  /// expression itself if it's not an assignment.
  Expression? _unwrapAssignment(Expression expr) {
    if (expr is AssignmentExpression) {
      // ??= is a caching idiom — skip it entirely
      if (expr.operator.type == TokenType.QUESTION_QUESTION_EQ) return null;
      // Plain = assignment still creates on every rebuild
      return expr.rightHandSide;
    }
    return expr;
  }

  /// Returns true for Stream.value(), Stream.empty(), Stream.fromIterable().
  bool _isSafeStreamMethod(MethodInvocation node) {
    final target = node.target;
    if (target is SimpleIdentifier && target.name == 'Stream') {
      return _safeStreamConstructors.contains(node.methodName.name);
    }
    return false;
  }
}

/// Warns when StreamController is not closed in dispose().
///
/// Since: v4.7.4 | Updated: v4.13.0 | Rule version: v5
///
/// StreamControllers must be closed to prevent memory leaks and
/// allow garbage collection.
///
/// For exact `StreamController` types, requires `.close()` call.
/// For wrapper types (e.g., `IsarStreamController`), accepts either
/// `.close()` or `.dispose()` since wrapper classes typically close
/// their internal StreamController in their dispose method.
///
/// **BAD:**
/// ```dart
/// final _controller = StreamController<int>();
/// // dispose() never closes it!
/// ```
///
/// **GOOD:**
/// ```dart
/// void dispose() {
///   _controller.close();
///   super.dispose();
/// }
/// ```
///
/// **GOOD (wrapper class):**
/// ```dart
/// late IsarStreamController<T> _controller;
/// void dispose() {
///   _controller.dispose(); // Wrapper's dispose() closes internal stream
///   super.dispose();
/// }
/// ```
///
/// **Quick fix available:** Adds `controller.close()` call to dispose/close method.
class RequireStreamControllerCloseRule extends SaropaLintRule {
  RequireStreamControllerCloseRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_stream_controller_close',
    '[require_stream_controller_close] Failing to close a StreamController in the dispose() method leaves the stream open, causing memory leaks, connection handle exhaustion, and potential app crashes. Unclosed streams can accumulate events and listeners, degrading performance and making debugging difficult. Proper closure is essential for robust, production-quality Flutter apps. {v5}',
    correctionMessage:
        'Call controller.close() in dispose() before super.dispose(). For wrapper types (e.g., IsarStreamController), calling wrapper.dispose() is also acceptable if the wrapper internally closes its StreamController.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Find StreamController fields, tracking if they are exact types or
      // wrappers. Record format: (variable, isExactStreamControllerType)
      final List<(VariableDeclaration, bool)> controllers =
          <(VariableDeclaration, bool)>[];

      for (final member in node.bodyMembers) {
        if (member is FieldDeclaration) {
          final String? typeStr = member.fields.type?.toSource();
          if (typeStr != null &&
              (typeStr.startsWith('StreamController') ||
                  typeStr.startsWith('StreamController?'))) {
            final bool isExactType =
                typeStr == 'StreamController' ||
                typeStr.startsWith('StreamController<') ||
                typeStr.startsWith('StreamController?');
            for (final variable in member.fields.variables) {
              controllers.add((variable, isExactType));
            }
          }
        }
      }

      if (controllers.isEmpty) return;

      // Check for dispose() or close() methods with close()/dispose() calls.
      // Helper classes may use close() instead of dispose().
      bool hasClose = false;
      bool hasDispose = false;
      final closePattern = RegExp(r'\.close\s*\(');
      final disposePattern = RegExp(r'\.dispose\s*\(');

      for (final member in node.bodyMembers) {
        if (member is MethodDeclaration) {
          final methodName = member.name.lexeme;
          if (methodName == 'dispose' || methodName == 'close') {
            final String bodySource = member.body.toSource();
            hasClose = hasClose || closePattern.hasMatch(bodySource);
            hasDispose = hasDispose || disposePattern.hasMatch(bodySource);
          }
        }
      }

      for (final (controller, isExactType) in controllers) {
        if (isExactType) {
          // Exact StreamController requires .close()
          if (!hasClose) {
            reporter.atNode(controller);
          }
        } else {
          // Wrapper type (e.g., IsarStreamController) accepts .close() OR
          // .dispose() since wrappers typically close internally
          if (!hasClose && !hasDispose) {
            reporter.atNode(controller);
          }
        }
      }
    });
  }
}

/// Quick fix that adds `.close()` call to the dispose/close method.

/// Warns when multiple listeners are added to a non-broadcast stream.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// Regular streams can only have one listener. Adding multiple causes an error.
///
/// **BAD:**
/// ```dart
/// final stream = controller.stream;
/// stream.listen((data) => handleA(data));
/// stream.listen((data) => handleB(data)); // Error!
/// ```
///
/// **GOOD:**
/// ```dart
/// final stream = controller.stream.asBroadcastStream();
/// stream.listen((data) => handleA(data));
/// stream.listen((data) => handleB(data)); // OK
/// ```
class AvoidMultipleStreamListenersRule extends SaropaLintRule {
  AvoidMultipleStreamListenersRule() : super(code: _code);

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
    'avoid_multiple_stream_listeners',
    '[avoid_multiple_stream_listeners] Multiple listen() calls detected on the same non-broadcast stream. Single-subscription streams only allow one active listener at a time. Adding a second listener throws a StateError at runtime, which crashes your app and makes the stream connection unusable for all subscribers. {v2}',
    correctionMessage:
        'Convert the stream to a broadcast stream using .asBroadcastStream(), or ensure only one listener is attached.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      // Track stream.listen calls by target
      final Map<String, List<MethodInvocation>> listenCalls =
          <String, List<MethodInvocation>>{};

      _findListenCalls(node, (MethodInvocation call, String targetId) {
        listenCalls.putIfAbsent(targetId, () => <MethodInvocation>[]).add(call);
      });

      // Report streams with multiple listeners
      for (final entry in listenCalls.entries) {
        if (entry.value.length > 1) {
          // Report on second and subsequent listeners
          for (int i = 1; i < entry.value.length; i++) {
            reporter.atNode(entry.value[i], code);
          }
        }
      }
    });
  }

  void _findListenCalls(
    AstNode node,
    void Function(MethodInvocation, String) callback,
  ) {
    if (node is MethodInvocation && node.methodName.name == 'listen') {
      final Expression? target = node.target;
      if (target != null) {
        // Use target source as identifier
        callback(node, target.toSource());
      }
    }

    for (final child in node.childEntities) {
      // Do NOT descend into nested Blocks: each Block fires its own addBlock
      // callback, so recursing here re-walked every inner node once per
      // ancestor block (O(depth) duplication — a top-10 timing offender) and
      // could report the same listen() pair from both scopes. Listens in
      // sibling nested blocks (e.g. if/else branches) are mutually exclusive
      // at runtime, so not pairing them across blocks also removes a
      // false-positive class.
      if (child is Block) continue;
      if (child is AstNode) {
        _findListenCalls(child, callback);
      }
    }
  }
}

/// Warns when stream.listen() is called without onError handler.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// Streams can emit errors. Unhandled errors cause uncaught exceptions.
///
/// **BAD:**
/// ```dart
/// stream.listen((data) => print(data));
/// ```
///
/// **GOOD:**
/// ```dart
/// stream.listen(
///   (data) => print(data),
///   onError: (error) => handleError(error),
/// );
/// ```
class RequireStreamErrorHandlingRule extends SaropaLintRule {
  RequireStreamErrorHandlingRule() : super(code: _code);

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
    'require_stream_error_handling',
    '[require_stream_error_handling] Stream.listen() is called without providing an onError callback or wrapping the stream in a try-catch. Unhandled stream errors propagate as uncaught exceptions, which crash your app in production and terminate the stream connection permanently, preventing any further data from being received. {v2}',
    correctionMessage:
        'Add an onError callback to your stream.listen() to handle errors gracefully and prevent crashes.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'listen') return;

      // Check if target is a stream
      final Expression? target = node.target;
      if (target == null) return;

      // Prefer the resolved static type: a real Stream (or Stream subtype).
      final DartType? targetType = target.staticType;
      final bool isStreamType =
          targetType != null && _staticTypeIsStream(targetType);

      // When the type is unresolved, fall back to two narrow textual signals:
      // an explicit `.stream` property access (e.g. `bloc.stream.listen(...)`)
      // or a target name ending in "stream". The previous `endsWith('controller')`
      // fallback was too broad: `animationController.listen(...)` is NOT a
      // Stream, yet was flagged for a missing onError. A bare AnimationController
      // / TextEditingController / ScrollController is a controller, not a stream,
      // so the name "controller" cannot stand in for a Stream type.
      final bool isStreamAccess =
          target is PropertyAccess && target.propertyName.name == 'stream' ||
          target is PrefixedIdentifier && target.identifier.name == 'stream';
      final String targetNameLower = extractTargetName(target).toLowerCase();
      if (!isStreamType &&
          !isStreamAccess &&
          !targetNameLower.endsWith('stream')) {
        return;
      }

      // Check for onError parameter
      bool hasOnError = false;

      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'onError') {
          hasOnError = true;
          break;
        }
      }

      if (!hasOnError) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when long-running Futures don't have a timeout.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v3
///
/// Futures without timeouts can hang indefinitely, causing poor UX.
///
/// **BAD:**
/// ```dart
/// final result = await expensiveOperation();
/// ```
///
/// **GOOD:**
/// ```dart
/// final result = await expensiveOperation()
///     .timeout(Duration(seconds: 30));
/// ```
class RequireFutureTimeoutRule extends SaropaLintRule {
  RequireFutureTimeoutRule() : super(code: _code);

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
    'require_future_timeout',
    '[require_future_timeout] Executing a long-running Future (such as network or I/O operations) without a timeout can cause your app to hang indefinitely if the operation never completes. This can freeze the UI and degrade user experience. {v3}',
    correctionMessage:
        'Always add .timeout(Duration(...)) to long-running Futures to ensure your app remains responsive and can handle failures gracefully.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Methods that typically involve network or I/O
  static const Set<String> _longRunningMethods = <String>{
    'download',
    'upload',
    'fetch',
    'load',
    'sync',
    'process',
    'compute',
    'analyze',
    'convert',
    'export',
    'import',
  };
  static final List<RegExp> _longRunningMethodPatterns = _longRunningMethods
      .map((s) => RegExp('\\b${RegExp.escape(s)}\\b'))
      .toList();

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAwaitExpression((AwaitExpression node) {
      final Expression expr = node.expression;
      if (expr is! MethodInvocation) return;

      final String methodName = expr.methodName.name.toLowerCase();

      bool isLongRunning = _longRunningMethodPatterns.any(
        (p) => p.hasMatch(methodName),
      );

      if (!isLongRunning) return;

      // Check if .timeout() is called
      AstNode? parent = node.parent;
      while (parent != null) {
        if (parent is MethodInvocation && parent.methodName.name == 'timeout') {
          return; // Has timeout
        }
        if (parent is Statement) break;
        parent = parent.parent;
      }

      reporter.atNode(node);
    });
  }
}

/// Warns when Future.wait is used without error handling for partial failures.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// When one Future in Future.wait fails, all results are lost by default.
/// Use eagerError: false to get partial results on failure.
///
/// **BAD:**
/// ```dart
/// final results = await Future.wait([
///   fetchUser(),
///   fetchPosts(),
///   fetchComments(),
/// ]);
/// ```
///
/// **GOOD:**
/// ```dart
/// final results = await Future.wait([
///   fetchUser(),
///   fetchPosts(),
///   fetchComments(),
/// ], eagerError: false);
/// ```
///
/// **ALSO GOOD:**
/// ```dart
/// // Handle each future individually
/// final results = await Future.wait([
///   fetchUser().catchError((_) => null),
///   fetchPosts().catchError((_) => []),
///   fetchComments().catchError((_) => []),
/// ]);
/// ```
class RequireFutureWaitErrorHandlingRule extends SaropaLintRule {
  RequireFutureWaitErrorHandlingRule() : super(code: _code);

  /// Error handling - partial results lost on failure.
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
    'require_future_wait_error_handling',
    '[require_future_wait_error_handling] Future.wait without eagerError: false. Partial results lost on failure. When one Future in Future.wait fails, all results are lost by default. Use eagerError: false to get partial results on failure. {v2}',
    correctionMessage:
        'Add eagerError: false or wrap individual futures with catchError. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier || target.name != 'Future') return;

      if (node.methodName.name != 'wait') return;

      // Check for eagerError parameter
      bool hasEagerError = false;
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'eagerError') {
          hasEagerError = true;
          break;
        }
      }

      if (!hasEagerError) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when Stream is listened to without onDone handler.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// Streams should handle completion to clean up resources
/// and update UI state appropriately.
///
/// **BAD:**
/// ```dart
/// stream.listen((data) {
///   updateUI(data);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// stream.listen(
///   (data) => updateUI(data),
///   onDone: () => showCompleted(),
///   onError: (e) => showError(e),
/// );
/// ```
class RequireStreamOnDoneRule extends SaropaLintRule {
  RequireStreamOnDoneRule() : super(code: _code);

  /// Resource cleanup and UX issue.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.high;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_stream_on_done',
    '[require_stream_on_done] Stream.listen() is called without an onDone handler. When the stream completes, you will not be notified, which can lead to missed cleanup or UI updates. {v2}',
    correctionMessage:
        'Add an onDone callback to handle stream completion and perform necessary cleanup or state updates.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'listen') return;

      // Check if target is a stream
      final targetType = node.target?.staticType;
      if (targetType == null) return;

      final typeName = targetType.getDisplayString();
      if (!typeName.startsWith('Stream<') && typeName != 'Stream') return;

      // Check for onDone parameter
      bool hasOnDone = false;
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'onDone') {
          hasOnDone = true;
          break;
        }
      }

      if (!hasOnDone) {
        reporter.atNode(node.methodName, code);
      }
    });
  }
}

/// Warns when Completer is created but never completed in error paths.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v3
///
/// Uncompleted Completers can cause futures to hang forever.
/// Always complete with error in catch blocks.
///
/// **BAD:**
/// ```dart
/// Future<String> fetch() {
///   final completer = Completer<String>();
///   try {
///     completer.complete(await api.get());
///   } catch (e) {
///     // Completer never completed!
///   }
///   return completer.future;
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<String> fetch() {
///   final completer = Completer<String>();
///   try {
///     completer.complete(await api.get());
///   } catch (e) {
///     completer.completeError(e);
///   }
///   return completer.future;
/// }
/// ```
class RequireCompleterErrorHandlingRule extends SaropaLintRule {
  RequireCompleterErrorHandlingRule() : super(code: _code);

  /// Bug - futures may hang indefinitely.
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
    'require_completer_error_handling',
    '[require_completer_error_handling] Using a Completer in a try-catch block without calling completeError in the catch block can cause the Future to hang forever if an error occurs. This leads to memory leaks, dangling stream subscriptions, and unclosed connection handles that degrade app stability over time. {v3}',
    correctionMessage:
        'Always call completer.completeError(e) in the catch block to ensure the Future completes with an error and does not hang.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((node) {
      final typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Completer') return;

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

      if (enclosingMethod == null) return;

      final methodSource = enclosingMethod.toSource();

      // Check if method has try-catch
      if (!methodSource.contains('try') || !methodSource.contains('catch')) {
        return;
      }

      // Check if completeError is called
      if (!methodSource.contains('completeError')) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when stream.listen() is called without capturing the returned
/// StreamSubscription.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v4
///
/// An uncaptured .listen() call means the subscription cannot be canceled
/// later, causing memory leaks and callbacks that fire after disposal.
/// Always assign the result to a StreamSubscription variable.
///
/// **BAD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   // Subscription created but never stored - cannot be canceled!
///   final _ = someStream.listen((data) => print(data));
///
///   // Or assigned to void
///   void _init() {
///     myStream.listen((data) => doSomething(data)); // Lost reference!
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   StreamSubscription<Data>? _subscription;
///
///   @override
///   void initState() {
///     super.initState();
///     _subscription = myStream.listen((data) => doSomething(data));
///   }
///
///   @override
///   void dispose() {
///     _subscription?.cancel();
///     super.dispose();
///   }
/// }
/// ```
class AvoidStreamSubscriptionInFieldRule extends SaropaLintRule {
  AvoidStreamSubscriptionInFieldRule() : super(code: _code);

  /// Eagerly initialized stream subscriptions in fields leak memory and fire callbacks after disposal.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.high;
  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.widget};

  static const LintCode _code = LintCode(
    'avoid_stream_subscription_in_field',
    '[avoid_stream_subscription_in_field] Calling .listen() on a Stream '
        'without capturing the returned StreamSubscription makes it impossible '
        'to cancel the subscription later. This leads to memory leaks, '
        'unexpected callbacks after disposal, and subtle bugs in widgets that '
        'are frequently created and destroyed. The uncaptured subscription '
        'will continue receiving events indefinitely, even after the widget is '
        'removed from the tree. Always assign the StreamSubscription to a '
        'variable so it can be canceled in dispose(). '
        'See https://docs.flutter.dev/perf/memory#dispose-resources. {v4}',
    correctionMessage:
        'Assign the return value of .listen() to a StreamSubscription '
        'variable (e.g., _subscription = stream.listen(...)). This allows you '
        'to call _subscription.cancel() in dispose(), preventing leaks. '
        'See https://docs.flutter.dev/perf/memory#dispose-resources for more '
        'information.',
    // SEV-01 (upgraded to ERROR): structural — an uncaptured/void-stored
    // .listen() on a real Stream, with closure + ownership-transfer guards.
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _subscriptionVarNames = {
    'subscription',
    '_subscription',
    'sub',
    '_sub',
  };

  /// True if [type] is StreamSubscription, StreamSubscription?, or `StreamSubscription<...>`.
  static bool _isStreamSubscriptionType(String? type) {
    return type != null &&
        (type == 'StreamSubscription' ||
            type == 'StreamSubscription?' ||
            type.startsWith('StreamSubscription<'));
  }

  /// True if [type] is `Stream` or extends `Stream` from dart:async.
  ///
  /// Catches rxdart subclasses (MergeStream, BehaviorSubject, etc.) that
  /// `getDisplayString().startsWith('Stream')` misses because their display
  /// names don't start with "Stream".
  static bool _isStreamOrSubclass(DartType type) {
    if (type is! InterfaceType) return false;
    // Exact dart:async Stream match
    if (type.isDartAsyncStream) return true;
    // Subclass match — e.g. MergeStream extends Stream
    return type.allSupertypes.any((DartType t) => t.isDartAsyncStream);
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'listen') return;

      // Check if the target is a Stream or Stream subclass
      final Expression? target = node.target;
      if (target == null) return;

      final DartType? type = target.staticType;
      if (type == null) return;

      // Catches rxdart subclasses (MergeStream, BehaviorSubject, etc.)
      if (!_isStreamOrSubclass(type)) return;

      // Check if this is in a field initializer context
      // Field initializers are problematic because they run before initState
      AstNode? current = node.parent;

      while (current != null) {
        // If we find an assignment to a proper StreamSubscription field, it's OK
        if (current is VariableDeclaration) {
          final AstNode? fieldParent = current.parent?.parent;
          if (fieldParent is FieldDeclaration) {
            final String? fieldType = fieldParent.fields.type?.toSource();
            if (_isStreamSubscriptionType(fieldType)) return;
            // If stored to a non-subscription field (like _ or void), it's bad
            reporter.atNode(node);
            return;
          }
        }

        // If assigned to a variable that IS StreamSubscription, it's OK
        if (current is AssignmentExpression) {
          final Expression leftSide = current.leftHandSide;
          if (leftSide is SimpleIdentifier) {
            // Check if the left side is a StreamSubscription field (exact names)
            final String leftSource = leftSide.name;
            if (_subscriptionVarNames.contains(leftSource) ||
                leftSource.endsWith('Subscription')) {
              return; // Likely storing properly
            }
          }
          // Check static type of left side
          final DartType? leftType = leftSide.staticType;
          if (leftType != null) {
            final String leftTypeName = leftType.getDisplayString();
            if (leftTypeName.startsWith('StreamSubscription')) {
              return;
            }
          }
        }

        // If assigned to a local variable declaration, check its type
        if (current is VariableDeclarationStatement) {
          final String? declType = current.variables.type?.toSource();
          if (_isStreamSubscriptionType(declType)) return;
        }

        // Stop at method, function, or closure boundary — walking past a
        // FunctionExpression would escape the closure scope and match
        // assignments in an outer scope (false negative for bare .listen()
        // inside callbacks, false positive for properly captured outer calls).
        if (current is MethodDeclaration ||
            current is FunctionDeclaration ||
            current is FunctionExpression ||
            current is ClassDeclaration) {
          break;
        }

        current = current.parent;
      }

      // Check if inside an expression statement (bare listen call)
      current = node.parent;
      while (current != null) {
        if (current is ArgumentList) {
          // .listen() return value is passed as an argument to another
          // method (e.g. subscriptions.add(stream.listen(...))).
          // The caller is responsible for managing the subscription.
          return;
        }
        if (current is ExpressionStatement) {
          // This is a bare stream.listen() call without assignment
          reporter.atNode(node);
          return;
        }
        if (current is VariableDeclaration ||
            current is AssignmentExpression ||
            current is ReturnStatement) {
          // Being assigned or returned, check if it's to a subscription type
          break;
        }
        // Stop at block, method, or closure boundary — expression-body
        // closures (e.g. (_) => stream.listen(...)) have no Block node,
        // so FunctionExpression is needed to prevent escaping the closure.
        if (current is Block ||
            current is MethodDeclaration ||
            current is FunctionExpression) {
          break;
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when .then() is used inside an async function.
///
/// Since: v2.3.10 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: then_in_async, prefer_await_over_then
///
/// Using .then() inside an async function mixes two async patterns.
/// Prefer await for cleaner, more readable code.
///
/// **BAD:**
/// ```dart
/// Future<void> loadData() async {
///   fetchData().then((data) {
///     processData(data);
///   });
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> loadData() async {
///   final data = await fetchData();
///   processData(data);
/// }
/// ```
class AvoidFutureThenInAsyncRule extends SaropaLintRule {
  AvoidFutureThenInAsyncRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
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
    'avoid_future_then_in_async',
    '[avoid_future_then_in_async] Using .then() inside async function. Prefer await for consistency. Using .then() inside an async function mixes two async patterns. Prefer await for cleaner, more readable code. {v2}',
    correctionMessage:
        'Use await instead of .then() for cleaner async code. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'then') return;

      // Check if we're inside an async function
      AstNode? current = node.parent;
      while (current != null) {
        if (current is FunctionExpression) {
          if (current.body.isAsynchronous) {
            reporter.atNode(node.methodName, code);
          }
          return;
        }
        if (current is MethodDeclaration) {
          final body = current.body;
          if (body is BlockFunctionBody && body.isAsynchronous) {
            reporter.atNode(node.methodName, code);
          }
          return;
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when a Future is not awaited and not explicitly marked.
///
/// Since: v2.3.10 | Updated: v4.13.0 | Rule version: v3
///
/// **Implementation note for developers:** Expression statements whose
/// expression is a call to `unawaited(...)` are never reported. The check
/// uses `node.expression` (the statement's expression), not `node.parent`,
/// so that `unawaited(someFuture());` is correctly recognized as intentional
/// fire-and-forget regardless of static type resolution. When we don't
/// report: (1) the expression is `unawaited(...)`, (2) safe fire-and-forget
/// patterns (subscription.cancel() in dispose, .catchError()/.ignore(), etc.).
///
/// **Quick fix available:** Wrap in unawaited().
///
/// Alias: unawaited_future, missing_await, fire_and_forget
///
/// Unawaited Futures lose their errors and can cause unexpected behavior.
/// Either await the Future or use unawaited() to explicitly mark it.
///
/// **BAD:**
/// ```dart
/// void doSomething() {
///   saveData(); // Future returned but not awaited
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> doSomething() async {
///   await saveData();
/// }
///
/// // Or if intentionally fire-and-forget:
/// void doSomething() {
///   unawaited(saveData());
/// }
/// ```
///
/// **ALLOWED (safe fire-and-forget patterns):**
/// ```dart
/// // StreamSubscription.cancel() in dispose() - can't await in sync method
/// @override
/// void dispose() {
///   _subscription?.cancel(); // OK - disposal cleanup
///   super.dispose();
/// }
///
/// // Future chains with .catchError() - errors are handled
/// _scrollController.animateTo(100).catchError((e) {
///   debugPrint('Animation failed: $e');
/// }); // OK - error is handled
///
/// // Future.ignore() - explicitly ignored
/// someAsyncOperation().ignore(); // OK - explicitly fire-and-forget
/// ```
class AvoidUnawaitedFutureRule extends SaropaLintRule {
  AvoidUnawaitedFutureRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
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
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        WrapInUnawaitedFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_unawaited_future',
    '[avoid_unawaited_future] Not awaiting a Future means any errors or exceptions it throws may be silently lost, leading to missed bugs and unreliable app behavior. This is especially risky in production code where error reporting is critical. {v3}',
    correctionMessage:
        'Always use await or unawaited() to explicitly handle Futures and ensure errors are not lost.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExpressionStatement((ExpressionStatement node) {
      final Expression expr = node.expression;

      // Explicit unawaited() - recommended by Dart and by this rule's correction message
      if (expr is MethodInvocation && expr.methodName.name == 'unawaited') {
        return;
      }

      // Check if this is a method invocation that returns a Future
      if (expr is MethodInvocation) {
        // Map.remove(key) returns the stored value; no Future is created.
        if (isMapRemoveCall(expr)) return;
        final DartType? returnType = expr.staticType;
        if (returnType != null && _staticTypeIsFuture(returnType)) {
          // Skip safe patterns: subscription.cancel() in dispose(),
          // or chains ending with .catchError()/.ignore()
          if (_isSafeFireAndForget(expr, node)) {
            return;
          }
          reporter.atNode(expr);
        }
      }

      // Also check function invocations
      if (expr is FunctionExpressionInvocation) {
        final DartType? returnType = expr.staticType;
        if (returnType != null && _staticTypeIsFuture(returnType)) {
          reporter.atNode(expr);
        }
      }
    });
  }

  /// Returns true for patterns where unawaited futures are intentional and safe.
  bool _isSafeFireAndForget(MethodInvocation expr, ExpressionStatement node) {
    // Lifecycle methods are sync; subscription cleanup doesn't need await
    if (_isSubscriptionCancelInLifecycle(expr, node)) {
      return true;
    }

    // StreamController.close() in onDone callbacks - callback is void Function()
    if (_isControllerCloseInOnDone(expr, node)) {
      return true;
    }

    // close()/cancel() cleanup in a synchronous void context (a void method, a
    // hand-named teardown, or a void callback closure like onCancel): awaiting
    // is impossible there, so the fire-and-forget is intentional cleanup, not a
    // lost-error risk the caller can act on.
    if (_isSyncVoidCleanup(expr, node)) {
      return true;
    }

    // .catchError()/.ignore() means errors are already handled
    if (_hasCatchErrorOrIgnore(expr)) {
      return true;
    }

    return false;
  }

  /// True for a `close()`/`cancel()` call in a synchronous cleanup context where
  /// awaiting is impossible: a `void`-returning method, a hand-named teardown
  /// method (dispose/close/teardown/deactivate), or a synchronous callback
  /// closure (e.g. `StreamController.onCancel = () { sub.cancel(); }`). Covers
  /// `_queue.close()` in `dispose()`, `sub.cancel()` in `onCancel`, and
  /// `controller?.close()` in a hand-named `disposeController()` — none of which
  /// the narrower lifecycle/onDone whitelists recognized.
  /// Exposed for unit tests: the sync-void-cleanup exemption. Pure-AST,
  /// verifiable on `parseString` ASTs.
  @visibleForTesting
  static bool isSyncVoidCleanupForTesting(
    MethodInvocation expr,
    ExpressionStatement node,
  ) => AvoidUnawaitedFutureRule()._isSyncVoidCleanup(expr, node);

  bool _isSyncVoidCleanup(MethodInvocation expr, ExpressionStatement node) {
    final String method = expr.methodName.name;
    if (method != 'close' && method != 'cancel') return false;

    final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
    if (body == null || body.isAsynchronous) return false;
    return _isVoidCleanupContext(body);
  }

  bool _isVoidCleanupContext(FunctionBody body) {
    final AstNode? parent = body.parent;
    if (parent is MethodDeclaration) {
      if (parent.returnType?.toSource() == 'void') return true;
      final String name = parent.name.lexeme.toLowerCase();
      return name.contains('dispose') ||
          name.contains('close') ||
          name.contains('teardown') ||
          name.contains('deactivate');
    }
    if (parent is FunctionDeclaration) {
      return parent.functionExpression.body == body &&
          parent.returnType?.toSource() == 'void';
    }
    // A synchronous callback closure (onCancel/onListen/onPause/onResume, or any
    // void Function()): awaiting is impossible inside it.
    if (parent is FunctionExpression) {
      return true;
    }
    return false;
  }

  /// StreamSubscription.cancel() in lifecycle methods is safe.
  ///
  /// These methods handle cleanup where awaiting cancel() is unnecessary:
  /// - `dispose()` - widget is dying anyway
  /// - `didUpdateWidget()` - canceling old subscription before creating new one
  /// - `deactivate()` - widget being removed from tree
  bool _isSubscriptionCancelInLifecycle(
    MethodInvocation expr,
    ExpressionStatement node,
  ) {
    if (expr.methodName.name != 'cancel') {
      return false;
    }

    // Verify target is a StreamSubscription
    final Expression? target = expr.target;
    if (target != null) {
      final DartType? targetType = target.staticType;
      if (targetType != null) {
        final String targetTypeName = targetType.getDisplayString();
        if (!targetTypeName.startsWith('StreamSubscription')) {
          return false;
        }
      }
    }

    // Walk up AST to find enclosing method
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodDeclaration) {
        final String name = current.name.lexeme;
        return name == 'dispose' ||
            name == 'didUpdateWidget' ||
            name == 'deactivate';
      }
      current = current.parent;
    }
    return false;
  }

  /// StreamController.close() in onDone/onError callbacks is safe.
  ///
  /// The `onDone` parameter of `Stream.listen()` is `void Function()`, so
  /// you cannot await inside it. Closing the controller here is standard
  /// cleanup for transformed streams.
  bool _isControllerCloseInOnDone(
    MethodInvocation expr,
    ExpressionStatement node,
  ) {
    if (expr.methodName.name != 'close') {
      return false;
    }

    // Verify target is a StreamController
    final Expression? target = expr.target;
    if (target != null) {
      final DartType? targetType = target.staticType;
      if (targetType != null) {
        final String targetTypeName = targetType.getDisplayString();
        if (!targetTypeName.startsWith('StreamController')) {
          return false;
        }
      }
    }

    // Walk up AST to find if we're in an onDone/onError named parameter
    AstNode? current = node.parent;
    while (current != null) {
      if (current is NamedArgument) {
        final String paramName = current.name.lexeme;
        return paramName == 'onDone' || paramName == 'onError';
      }
      // Stop searching if we hit a method or function declaration
      if (current is MethodDeclaration || current is FunctionDeclaration) {
        break;
      }
      current = current.parent;
    }
    return false;
  }

  /// .catchError() handles errors; .ignore() explicitly discards the future.
  bool _hasCatchErrorOrIgnore(MethodInvocation expr) {
    final String methodName = expr.methodName.name;
    return methodName == 'catchError' || methodName == 'ignore';
  }
}

// =============================================================================
// ROADMAP_NEXT: Phase 2 - Async Performance Rules
// =============================================================================

/// Warns when sequential awaits could use Future.wait for parallelism.
///
/// Since: v2.5.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: future_wait, parallel_await, concurrent_futures
///
/// When multiple independent async operations are awaited sequentially,
/// they run one after another. Using `Future.wait` allows them to run
/// in parallel, improving performance.
///
/// **BAD:**
/// ```dart
/// Future<void> loadData() async {
///   final users = await fetchUsers();       // Waits ~100ms
///   final products = await fetchProducts(); // Waits another ~100ms
///   final orders = await fetchOrders();     // Waits another ~100ms
///   // Total: ~300ms
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> loadData() async {
///   final results = await Future.wait([
///     fetchUsers(),
///     fetchProducts(),
///     fetchOrders(),
///   ]);
///   final users = results[0];
///   final products = results[1];
///   final orders = results[2];
///   // Total: ~100ms (parallel)
/// }
///
/// // Or with records (Dart 3):
/// Future<void> loadData() async {
///   final (users, products, orders) = await (
///     fetchUsers(),
///     fetchProducts(),
///     fetchOrders(),
///   ).wait;
/// }
/// ```
///
/// **Note:** Only applies when futures are independent. If one depends on
/// the result of another, sequential awaits are correct.
class PreferFutureWaitRule extends SaropaLintRule {
  PreferFutureWaitRule() : super(code: _code);

  /// Performance improvement. Can significantly speed up data loading.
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
    'prefer_future_wait',
    '[prefer_future_wait] Sequential awaits could run in parallel with Future.wait. {v2}',
    correctionMessage:
        'Use Future.wait([future1, future2]) to run independent futures '
        'concurrently, or (future1, future2).wait in Dart 3.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Minimum number of sequential awaits to trigger the warning.
  static const int _minSequentialAwaits = 2;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlockFunctionBody((BlockFunctionBody body) {
      // Check if function is async
      if (body.keyword?.keyword != Keyword.ASYNC) return;

      final block = body.block;
      _checkBlockForSequentialAwaits(block, reporter);
    });
  }

  void _checkBlockForSequentialAwaits(
    Block block,
    SaropaDiagnosticReporter reporter,
  ) {
    final List<Statement> statements = block.statements;
    final List<VariableDeclarationStatement> sequentialAwaits = [];
    final Set<String> usedVariables = <String>{};

    for (int i = 0; i < statements.length; i++) {
      final statement = statements[i];

      if (statement is VariableDeclarationStatement) {
        final variables = statement.variables.variables;
        if (variables.length == 1) {
          final variable = variables.first;
          final initializer = variable.initializer;

          if (initializer is AwaitExpression) {
            // Check if this await uses any previously declared variables
            final usedVars = _getUsedVariables(initializer);
            final dependsOnPrevious = usedVars.any(
              (v) => usedVariables.contains(v),
            );

            if (dependsOnPrevious) {
              // This await depends on a previous result, break the chain
              _reportIfEnough(sequentialAwaits, reporter);
              sequentialAwaits.clear();
            }

            sequentialAwaits.add(statement);
            usedVariables.add(variable.name.lexeme);
            continue;
          }
        }
      }

      // Non-await statement encountered, check the chain so far
      _reportIfEnough(sequentialAwaits, reporter);
      sequentialAwaits.clear();
    }

    // Check any remaining awaits at the end
    _reportIfEnough(sequentialAwaits, reporter);
  }

  void _reportIfEnough(
    List<VariableDeclarationStatement> awaits,
    SaropaDiagnosticReporter reporter,
  ) {
    if (awaits.length >= _minSequentialAwaits) {
      // Report on the second await (to indicate this is part of a sequence)
      reporter.atNode(awaits[1], code);
    }
  }

  Set<String> _getUsedVariables(Expression expression) {
    final Set<String> variables = <String>{};
    expression.accept(_VariableCollector(variables));
    return variables;
  }
}

class _VariableCollector extends RecursiveAstVisitor<void> {
  _VariableCollector(this.variables);

  final Set<String> variables;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    // Only collect identifiers that look like local variables
    // (not method names, not type names)
    final parent = node.parent;
    if (parent is MethodInvocation && parent.methodName == node) {
      // This is a method name, not a variable
      return;
    }
    if (parent is NamedType) {
      // This is a type name
      return;
    }

    variables.add(node.name);
    super.visitSimpleIdentifier(node);
  }
}

// =============================================================================
// NEW ROADMAP STAR RULES - Stream & Async Rules
// =============================================================================

/// Warns when Stream is listened multiple times without .distinct().
///
/// Since: v4.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Use .distinct() to skip consecutive duplicate values and avoid
/// unnecessary processing or rebuilds.
///
/// **BAD:**
/// ```dart
/// stream.listen((value) {
///   setState(() => _value = value); // Rebuilds even if value unchanged
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// stream.distinct().listen((value) {
///   setState(() => _value = value); // Only rebuilds on actual changes
/// });
/// ```
class PreferStreamDistinctRule extends SaropaLintRule {
  PreferStreamDistinctRule() : super(code: _code);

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
    'prefer_stream_distinct',
    '[prefer_stream_distinct] Stream.listen() without .distinct() may '
        'process duplicate values unnecessarily. {v3}',
    correctionMessage:
        'Add .distinct() before .listen() to skip duplicate consecutive values.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'listen') return;

      final targetType = node.target?.staticType;
      if (targetType == null) return;
      if (targetType is! InterfaceType) return;

      // Verify this is actually a Stream type
      if (targetType.element.name != 'Stream') return;

      // Skip Stream<void> and Stream<Null> — .distinct() would suppress
      // all events after the first since every value is equal.
      if (_hasVoidOrNullTypeArg(targetType)) return;

      // Walk the full method chain to find .distinct() at any position
      if (_chainHasDistinct(node.target)) return;

      // Check if this is inside a setState callback (UI context)
      if (_hasSetStateInListener(node)) {
        reporter.atNode(node);
      }
    });
  }

  /// Returns true if [type] has a single type argument that is void or Null.
  bool _hasVoidOrNullTypeArg(InterfaceType type) {
    final typeArgs = type.typeArguments;
    if (typeArgs.length != 1) return false;
    final arg = typeArgs.firstOrNull;
    return arg != null && (arg is VoidType || arg.isDartCoreNull);
  }

  /// Walks the method invocation chain to find .distinct() at any position.
  bool _chainHasDistinct(Expression? target) {
    Expression? current = target;
    while (current is MethodInvocation) {
      if (current.methodName.name == 'distinct') return true;
      current = current.target;
    }
    return false;
  }

  bool _hasSetStateInListener(MethodInvocation listenNode) {
    final args = listenNode.argumentList.arguments;
    if (args.isEmpty) return false;

    final callback = args.first;
    if (callback is FunctionExpression) {
      // FP fix: a listener that ignores its event value (`(_) => reload()`)
      // is consuming a payload-less "something changed" signal. .distinct()
      // would drop every repeat of the same value and silence the refresh,
      // so the suggestion would break working code.
      if (_ignoresEventParameter(callback)) return false;

      final body = callback.body.toSource();
      return body.contains('setState');
    }
    return false;
  }

  /// True when [callback] never reads its event parameter: no parameter at
  /// all, a wildcard name (`_`, `__`), or a named parameter that the body
  /// never references.
  bool _ignoresEventParameter(FunctionExpression callback) {
    final params = callback.parameters?.parameters;
    // No parameter list or an empty one: nothing from the event is used.
    if (params == null || params.isEmpty) return true;

    final name = params.first.name?.lexeme;
    if (name == null) return true;
    // Wildcard names (`_`, `__`) are the idiomatic "ignored" marker.
    if (RegExp(r'^_+$').hasMatch(name)) return true;

    // Named but unused: word-boundary match so `value` does not match
    // `valueX` or a substring of another identifier.
    final used = RegExp('\\b${RegExp.escape(name)}\\b');
    return !used.hasMatch(callback.body.toSource());
  }
}

/// Warns when single-subscription Stream needs multiple listeners.
///
/// Since: v4.1.4 | Updated: v4.13.0 | Rule version: v2
///
/// Use .asBroadcastStream() when you need multiple listeners on a Stream.
///
/// **BAD:**
/// ```dart
/// final stream = controller.stream;
/// stream.listen((data) => print(data));
/// stream.listen((data) => log(data)); // Error: Stream already listened!
/// ```
///
/// **GOOD:**
/// ```dart
/// final stream = controller.stream.asBroadcastStream();
/// stream.listen((data) => print(data));
/// stream.listen((data) => log(data)); // Works!
/// ```
class PreferBroadcastStreamRule extends SaropaLintRule {
  PreferBroadcastStreamRule() : super(code: _code);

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
    'prefer_broadcast_stream',
    '[prefer_broadcast_stream] Stream from StreamController is single-subscription. '
        'Multiple listeners will cause an error. {v2}',
    correctionMessage:
        'Use .asBroadcastStream() or StreamController.broadcast().',
    severity: DiagnosticSeverity.WARNING,
  );

  static final RegExp _asBroadcastStreamPattern = RegExp(
    r'\basBroadcastStream\b',
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit unit) {
      final streamAccesses = <String, List<AstNode>>{};

      unit.visitChildren(
        _StreamAccessVisitor((name, node) {
          streamAccesses.putIfAbsent(name, () => []).add(node);
        }),
      );

      // Report streams accessed more than once
      for (final entry in streamAccesses.entries) {
        if (entry.value.length > 1) {
          final hasConversion = entry.value.any((node) {
            if (node is MethodInvocation) {
              return _asBroadcastStreamPattern.hasMatch(node.toSource());
            }
            return false;
          });

          if (!hasConversion) {
            reporter.atNode(entry.value.first, code);
          }
        }
      }
    });
  }
}

class _StreamAccessVisitor extends RecursiveAstVisitor<void> {
  _StreamAccessVisitor(this.onAccess);

  final void Function(String name, AstNode node) onAccess;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'listen') {
      final target = node.target;
      if (target is SimpleIdentifier) {
        onAccess(target.name, node);
      } else if (target is PrefixedIdentifier) {
        onAccess(target.toSource(), node);
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when Future is created inside build() method.
///
/// Since: v4.1.4 | Updated: v17.15.1 | Rule version: v4
///
/// A call to a same-file, non-`async` method is not reported when every value
/// it returns is cached: a field reassigned only under a `== null` test, a
/// `??=` expression, or `storedMap.putIfAbsent(...)`.
///
/// Creating futures in build() can cause repeated async calls on every rebuild.
/// Create futures in initState() and store the result.
///
/// **BAD:**
/// ```dart
/// Widget build(BuildContext context) {
///   final future = fetchData(); // Called on every rebuild!
///   return FutureBuilder(future: future, ...);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// late final Future<Data> _dataFuture;
///
/// @override
/// void initState() {
///   super.initState();
///   _dataFuture = fetchData();
/// }
///
/// Widget build(BuildContext context) {
///   return FutureBuilder(future: _dataFuture, ...);
/// }
/// ```
class AvoidFutureInBuildRule extends SaropaLintRule {
  AvoidFutureInBuildRule() : super(code: _code);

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
    'avoid_future_in_build',
    '[avoid_future_in_build] Creating Future in build() causes repeated '
        'async calls on every rebuild. {v4}',
    correctionMessage:
        'Create the Future in initState() and store it in a field.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      // Check if this is a widget's build method
      final classDecl = node.thisOrAncestorOfType<ClassDeclaration>();
      if (classDecl == null) return;
      if (!isWidgetOrStateClass(classDecl)) return;

      // Look for async function calls in build
      node.body.visitChildren(
        _FutureCreationVisitor((asyncNode) {
          reporter.atNode(asyncNode);
        }),
      );
    });
  }
}

class _FutureCreationVisitor extends RecursiveAstVisitor<void> {
  _FutureCreationVisitor(this.onFutureCreated);

  final void Function(AstNode) onFutureCreated;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Flag ANY method invocation passed as FutureBuilder's `future:` argument.
    // The old prefix heuristic (`fetch`, `load`, etc.) missed most call sites.
    //
    // The ??= caching idiom (`_f ??= method()`) is naturally safe here:
    // the MethodInvocation's parent is AssignmentExpression, not
    // NamedArgument, so the guard below never matches it.
    final parent = node.parent;
    if (parent is NamedArgument &&
        parent.name.lexeme == 'future' &&
        _isInsideFutureBuilder(parent) &&
        // A same-file method proven to hand back a cached Future starts no
        // new work on rebuild, so reporting it was a false positive.
        !returnsCachedFuture(node)) {
      onFutureCreated(node);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Flag Future constructors in FutureBuilder's `future:` arg, but exempt
    // Future.value() and Future.error() since they're deterministic / no I/O.
    final parent = node.parent;
    if (parent is NamedArgument &&
        parent.name.lexeme == 'future' &&
        _isInsideFutureBuilder(parent)) {
      final typeName = node.constructorName.type.name.lexeme;
      if (typeName == 'Future') {
        final constructorName = node.constructorName.name?.name;
        if (constructorName != 'value' && constructorName != 'error') {
          onFutureCreated(node);
        }
      }
    }
    super.visitInstanceCreationExpression(node);
  }

  /// Walks up from a NamedArgument to check if it's inside a FutureBuilder
  /// constructor. Prevents false positives on custom widgets with `future:`
  /// parameters that may not have the same rebuild-subscription semantics.
  bool _isInsideFutureBuilder(NamedArgument namedExpr) {
    // NamedArgument → ArgumentList → InstanceCreationExpression
    final argList = namedExpr.parent;
    if (argList is! ArgumentList) return false;
    final creation = argList.parent;
    if (creation is! InstanceCreationExpression) return false;
    return creation.constructorName.type.name.lexeme == 'FutureBuilder';
  }
}

/// Warns when setState is called after await without mounted check.
///
/// Since: v4.1.4 | Updated: v4.13.0 | Rule version: v2
///
/// After an await, the widget may have been disposed. Always check mounted
/// before calling setState.
///
/// **BAD:**
/// ```dart
/// Future<void> loadData() async {
///   final data = await fetchData();
///   setState(() => _data = data); // Widget may be disposed!
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> loadData() async {
///   final data = await fetchData();
///   if (!mounted) return;
///   setState(() => _data = data);
/// }
/// ```
class RequireMountedCheckAfterAwaitRule extends SaropaLintRule {
  RequireMountedCheckAfterAwaitRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_mounted_check_after_await',
    '[require_mounted_check_after_await] setState called after await '
        'without mounted check. Widget may have been disposed. {v2}',
    correctionMessage:
        'Add "if (!mounted) return;" before setState after await.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (!node.body.isAsynchronous) return;

      // Check if in a State class
      final classDecl = node.thisOrAncestorOfType<ClassDeclaration>();
      if (classDecl == null) return;

      final extendsClause = classDecl.extendsClause;
      if (extendsClause == null) return;

      final superclass = extendsClause.superclass;
      if (superclass.name.lexeme != 'State') return;
      if (superclass.typeArguments == null) return;

      // Analyze the method body
      node.body.visitChildren(_MountedCheckVisitor(reporter, code));
    });
  }
}

class _MountedCheckVisitor extends RecursiveAstVisitor<void> {
  _MountedCheckVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  bool _didSeeAwait = false;
  bool _hasMountedCheck = false;

  static final RegExp _mountedInCondition = RegExp(r'\bmounted\b');

  @override
  void visitAwaitExpression(AwaitExpression node) {
    _didSeeAwait = true;
    _hasMountedCheck = false;
    super.visitAwaitExpression(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    // An await confined to an always-exiting branch (`if (c) { await x;
    // return; }`) never precedes code after the `if`: scope its effects.
    if (awaitConfinedToExitingBranches(node) && containsAwait(node)) {
      final bool seen = _didSeeAwait;
      final bool checked = _hasMountedCheck;
      _visitIfBody(node);
      _didSeeAwait = seen;
      _hasMountedCheck = checked;
      return;
    }
    _visitIfBody(node);
  }

  void _visitIfBody(IfStatement node) {
    if (_mountedInCondition.hasMatch(node.expression.toSource())) {
      _hasMountedCheck = true;
    }
    super.visitIfStatement(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'setState' &&
        _didSeeAwait &&
        !_hasMountedCheck) {
      if (!_hasAncestorMountedCheck(node)) {
        reporter.atNode(node);
      }
    }
    super.visitMethodInvocation(node);
  }

  bool _hasAncestorMountedCheck(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is IfStatement) {
        if (_mountedInCondition.hasMatch(current.expression.toSource())) {
          return true;
        }
      }
      if (current is FunctionExpression || current is MethodDeclaration) break;
      current = current.parent;
    }
    return false;
  }
}

/// Warns when build() method is marked async.
///
/// Since: v4.1.4 | Updated: v4.13.0 | Rule version: v2
///
/// Build methods should never be async. Use FutureBuilder or AsyncBuilder
/// for async data.
///
/// **BAD:**
/// ```dart
/// @override
/// Future<Widget> build(BuildContext context) async {
///   final data = await fetchData();
///   return Text(data);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// @override
/// Widget build(BuildContext context) {
///   return FutureBuilder(
///     future: _dataFuture,
///     builder: (context, snapshot) => Text(snapshot.data ?? 'Loading'),
///   );
/// }
/// ```
class AvoidAsyncInBuildRule extends SaropaLintRule {
  AvoidAsyncInBuildRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dart-core'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_async_in_build',
    '[avoid_async_in_build] Build method should never be async. '
        'This will cause rendering issues. {v2}',
    correctionMessage: 'Use FutureBuilder or fetch data in initState instead.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'build') return;

      // Only Flutter widget/State builds; skips non-widget `build` methods
      // such as Serverpod's WidgetRoute.build(Session, Request).
      final classDecl = node.parent?.parent;
      if (classDecl is! ClassDeclaration || !isWidgetOrStateClass(classDecl)) {
        return;
      }

      if (node.body.isAsynchronous) {
        reporter.atToken(node.name, code);
      }
    });
  }
}

/// Warns when async operations should use FutureBuilder in initState pattern.
///
/// Since: v4.1.4 | Updated: v4.13.0 | Rule version: v2
///
/// For widgets that need async initialization, use the initState + FutureBuilder
/// pattern for proper loading states.
///
/// **BAD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   String? _data;
///
///   @override
///   void initState() {
///     super.initState();
///     fetchData().then((data) {
///       setState(() => _data = data);
///     });
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyState extends State<MyWidget> {
///   late final Future<String> _dataFuture;
///
///   @override
///   void initState() {
///     super.initState();
///     _dataFuture = fetchData();
///   }
///
///   @override
///   Widget build(BuildContext context) {
///     return FutureBuilder(
///       future: _dataFuture,
///       builder: (context, snapshot) => ...
///     );
///   }
/// }
/// ```
class PreferAsyncInitStateRule extends SaropaLintRule {
  PreferAsyncInitStateRule() : super(code: _code);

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
    'prefer_async_init_state',
    '[prefer_async_init_state] Using .then().setState() pattern in initState. '
        'Store the Future in a field and use FutureBuilder to manage loading states declaratively. {v2}',
    correctionMessage:
        'Store the Future in a field and use FutureBuilder in build().',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'initState') return;

      // Look for .then() calls with setState
      node.body.visitChildren(
        _ThenSetStateVisitor((thenNode) {
          reporter.atNode(thenNode);
        }),
      );
    });
  }
}

class _ThenSetStateVisitor extends RecursiveAstVisitor<void> {
  _ThenSetStateVisitor(this.onFound);

  final void Function(AstNode) onFound;

  static final RegExp _setStateInBodyPattern = RegExp(r'\bsetState\b');

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'then') {
      // Check if the callback contains setState
      final args = node.argumentList.arguments;
      if (args.isNotEmpty) {
        final callback = args.first;
        if (callback is FunctionExpression) {
          if (_setStateInBodyPattern.hasMatch(callback.body.toSource())) {
            onFound(node);
          }
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

// =============================================================================
// require_network_status_check
// =============================================================================

/// Check connectivity before making requests that will obviously fail.
///
/// Since: v4.1.5 | Updated: v8.0.12 | Rule version: v3
///
/// Making network requests without checking connectivity results in
/// confusing timeout errors instead of appropriate offline UI.
///
/// **BAD:**
/// ```dart
/// Future<void> fetchData() async {
///   final response = await http.get(Uri.parse(url));
///   // May timeout with confusing error if offline
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> fetchData() async {
///   final connectivity = await Connectivity().checkConnectivity();
///   if (connectivity == ConnectivityResult.none) {
///     throw OfflineException('No internet connection');
///   }
///   final response = await http.get(Uri.parse(url));
/// }
/// ```
class RequireNetworkStatusCheckRule extends SaropaLintRule {
  RequireNetworkStatusCheckRule() : super(code: _code);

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
    'require_network_status_check',
    '[require_network_status_check] `[HEURISTIC]` Network call without '
        'connectivity check. Verify network status before making requests to avoid silent failures. {v3}',
    correctionMessage:
        'Check Connectivity().checkConnectivity() before making requests.',
    severity: DiagnosticSeverity.INFO,
  );

  static final List<RegExp> _networkCallPatterns = [
    // dart:io / http package
    RegExp(r'\bhttp\.get\b'),
    RegExp(r'\bhttp\.post\b'),
    RegExp(r'\bhttp\.put\b'),
    RegExp(r'\bhttp\.delete\b'),
    RegExp(r'\bhttp\.head\b'),
    RegExp(r'\bhttp\.patch\b'),
    RegExp(r'\bhttp\.read\b'),
    RegExp(r'\bHttpClient\b'),
    // Dio package
    RegExp(r'\bDio\s*\(\s*\)'),
    RegExp(r'\bdio\.get\s*\('),
    RegExp(r'\bdio\.post\s*\('),
    RegExp(r'\bdio\.put\s*\('),
    RegExp(r'\bdio\.delete\s*\('),
    RegExp(r'\bdio\.patch\s*\('),
    // Qualified client calls (e.g., httpClient.get, apiClient.post)
    RegExp(r'\bclient\.get\s*\('),
    RegExp(r'\bclient\.post\s*\('),
    RegExp(r'\bclient\.put\s*\('),
    RegExp(r'\bclient\.delete\s*\('),
    RegExp(r'\bclient\.patch\s*\('),
    // Common API client class names
    RegExp(r'\bApiClient\b'),
  ];
  static final List<RegExp> _connectivityCheckPatterns = [
    RegExp(r'\bConnectivity\b'),
    RegExp(r'\bcheckConnectivity\b'),
    RegExp(r'\bConnectivityResult\b'),
    RegExp(r'\bisConnected\b'),
    RegExp(r'\bhasConnection\b'),
    RegExp(r'\bnetworkStatus\b'),
  ];

  /// Parameter type names indicating a server-side request handler.
  /// Methods receiving these types ARE the endpoint — they don't make
  /// outbound network calls that need connectivity checks.
  static const Set<String> _serverHandlerParamTypes = <String>{
    'HttpRequest',
    'HttpResponse',
    'Request', // shelf
    'RequestContext', // dart_frog
  };

  /// Returns true if the method has a server-side handler parameter.
  static bool _isServerHandler(MethodDeclaration node) {
    final FormalParameterList? params = node.parameters;
    if (params == null) return false;

    for (final FormalParameter param in params.parameters) {
      final String? paramType = _extractParamType(param);
      if (paramType != null &&
          _serverHandlerParamTypes.any(paramType.contains)) {
        return true;
      }
    }
    return false;
  }

  static String? _extractParamType(FormalParameter param) {
    if (param is RegularFormalParameter && param.functionTypedSuffix == null) {
      return param.type?.toSource();
    }
    return null;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (!node.body.isAsynchronous) return;

      // Skip server-side request handlers — they ARE the endpoint,
      // they don't make outbound network calls.
      if (_isServerHandler(node)) return;

      final bodySource = node.body.toSource();

      if (!_networkCallPatterns.any((p) => p.hasMatch(bodySource))) return;
      if (_connectivityCheckPatterns.any((p) => p.hasMatch(bodySource))) {
        return;
      }
      reporter.atNode(node);
    });
  }
}

// =============================================================================
// avoid_sync_on_every_change
// =============================================================================

/// Syncing each keystroke wastes battery and bandwidth.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Batch changes and sync on intervals or app background instead of
/// syncing after every small change.
///
/// **BAD:**
/// ```dart
/// TextField(
///   onChanged: (value) async {
///     await api.saveNote(value); // Syncs on every keystroke!
///   },
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// TextField(
///   onChanged: (value) {
///     _pendingValue = value;
///     _debouncer.run(() => api.saveNote(_pendingValue));
///   },
/// )
/// // Or sync when user stops typing or leaves screen
/// ```
class AvoidSyncOnEveryChangeRule extends SaropaLintRule {
  AvoidSyncOnEveryChangeRule() : super(code: _code);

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
    'avoid_sync_on_every_change',
    '[avoid_sync_on_every_change] `[HEURISTIC]` API call in onChanged '
        'callback may fire on every keystroke. Add a debounce timer to batch rapid inputs before syncing. {v2}',
    correctionMessage:
        'Use a debouncer or batch changes before syncing to server.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorName = node.constructorName.type.name.lexeme;
      if (constructorName != 'TextField' &&
          constructorName != 'TextFormField') {
        return;
      }

      // Check onChanged callback
      for (final arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'onChanged') {
          final callback = arg.argumentExpression;
          final callbackSource = callback.toSource();

          // Check for API/network calls in onChanged
          if (callbackSource.contains('await') ||
              callbackSource.contains('.post') ||
              callbackSource.contains('.put') ||
              callbackSource.contains('.save') ||
              callbackSource.contains('.update') ||
              callbackSource.contains('api.') ||
              callbackSource.contains('Api.')) {
            // Check if debounced
            if (!callbackSource.contains('debounce') &&
                !callbackSource.contains('Debouncer') &&
                !callbackSource.contains('throttle') &&
                !callbackSource.contains('Timer')) {
              reporter.atNode(arg);
            }
          }
        }
      }
    });
  }
}

// =============================================================================
// require_pending_changes_indicator
// =============================================================================

/// Users should see when local changes haven't synced.
///
/// Since: v4.1.5 | Updated: v4.13.0 | Rule version: v2
///
/// Show "Saving..." or pending count to set user expectations about
/// sync status.
///
/// **BAD:**
/// ```dart
/// // Silent save with no indication
/// void save() {
///   _pendingChanges.add(change);
///   _syncLater();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void save() {
///   _pendingChanges.add(change);
///   notifyListeners(); // Shows pending indicator
///   _syncLater();
/// }
///
/// // In UI:
/// if (pendingCount > 0) Text('Saving $pendingCount changes...')
/// ```
class RequirePendingChangesIndicatorRule extends SaropaLintRule {
  RequirePendingChangesIndicatorRule() : super(code: _code);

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
    'require_pending_changes_indicator',
    '[require_pending_changes_indicator] `[HEURISTIC]` Pending changes '
        'collection without UI notification. Users cannot see sync status. {v2}',
    correctionMessage:
        'Call notifyListeners() or setState() when pending changes update.',
    severity: DiagnosticSeverity.INFO,
  );

  static final List<RegExp> _pendingChangesPatterns = [
    RegExp(r'\b_pending\b'),
    RegExp(r'\bpending\.add\b'),
    RegExp(r'\b_queue\.add\b'),
    RegExp(r'\b_unsaved\b'),
    RegExp(r'\b_dirty\b'),
  ];
  static final List<RegExp> _pendingNotificationPatterns = [
    RegExp(r'\bnotifyListeners\b'),
    RegExp(r'\bsetState\b'),
    RegExp(r'\bemit\s*\('),
    RegExp(r'\badd\s*\('),
    RegExp(r'\bstate\s*='),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      final bodySource = node.body.toSource();

      if (!_pendingChangesPatterns.any((p) => p.hasMatch(bodySource))) return;
      if (_pendingNotificationPatterns.any((p) => p.hasMatch(bodySource))) {
        return;
      }
      reporter.atNode(node);
    });
  }
}

// =============================================================================
// avoid_stream_sync_events
// =============================================================================

/// Warns when synchronous events are added to a stream.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: stream_sync_add, async_stream_events
///
/// Adding events synchronously to a stream can cause issues if listeners
/// aren't yet attached or if the stream is paused. Use scheduleMicrotask
/// or Future.microtask for the first event.
///
/// **BAD:**
/// ```dart
/// StreamController<int> _controller;
///
/// void init() {
///   _controller = StreamController<int>();
///   _controller.add(0); // Sync add - listeners may miss this!
///   return _controller.stream;
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// StreamController<int> _controller;
///
/// void init() {
///   _controller = StreamController<int>();
///   // Give listeners time to attach
///   scheduleMicrotask(() => _controller.add(0));
///   return _controller.stream;
/// }
///
/// // Or use sync: true if you intend synchronous delivery
/// _controller = StreamController<int>.broadcast(sync: true);
/// ```
class AvoidStreamSyncEventsRule extends SaropaLintRule {
  AvoidStreamSyncEventsRule() : super(code: _code);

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
    'avoid_stream_sync_events',
    '[avoid_stream_sync_events] Stream event added synchronously right '
        'after controller creation. Listeners may not be attached yet. {v2}',
    correctionMessage:
        'Use scheduleMicrotask() or Future.microtask() to delay first event, '
        'or use StreamController(sync: true) if synchronous delivery is intended.',
    severity: DiagnosticSeverity.WARNING,
  );

  static final List<RegExp> _streamControllerCreationPatterns = [
    RegExp(r'\bStreamController\s*\('),
    RegExp(r'\bStreamController\s*<'),
  ];
  static final List<RegExp> _streamSyncMitigationPatterns = [
    RegExp(r'\bscheduleMicrotask\b'),
    RegExp(r'\bFuture\.microtask\b'),
    RegExp(r'\bTimer\.run\b'),
  ];
  static final RegExp _syncTruePattern = RegExp(r'\bsync\s*:\s*true\b');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      if (methodName != 'add' && methodName != 'addError') return;

      // Check if target is a StreamController (exact name/endsWith to avoid FP)
      final Expression? target = node.target;
      if (target == null) return;

      final String targetNameLower = extractTargetName(target).toLowerCase();
      if (!targetNameLower.endsWith('controller') &&
          !targetNameLower.endsWith('stream')) {
        return;
      }

      // Check if this is immediately after controller creation
      AstNode? current = node.parent;
      FunctionBody? functionBody;

      while (current != null) {
        if (current is FunctionBody) {
          functionBody = current;
          break;
        }
        current = current.parent;
      }

      if (functionBody == null) return;

      final String bodySource = functionBody.toSource();
      final int nodeOffset = node.offset;
      final int bodyOffset = functionBody.offset;

      if (!_streamControllerCreationPatterns.any(
        (p) => p.hasMatch(bodySource),
      )) {
        return;
      }

      final String beforeAdd = bodySource.substring(0, nodeOffset - bodyOffset);

      if (_streamSyncMitigationPatterns.any((p) => p.hasMatch(beforeAdd)) ||
          _syncTruePattern.hasMatch(bodySource)) {
        return;
      }

      // Check if StreamController creation is within last 200 chars (rough heuristic)
      final int controllerIndex = beforeAdd.lastIndexOf('StreamController');
      if (controllerIndex != -1 && (beforeAdd.length - controllerIndex) < 200) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// avoid_sequential_awaits
// =============================================================================

/// Warns when multiple independent awaits are performed sequentially.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: parallel_await, concurrent_futures
///
/// Sequential awaits for independent operations waste time. Use Future.wait
/// for concurrent execution when operations don't depend on each other.
///
/// **BAD:**
/// ```dart
/// Future<void> loadData() async {
///   final users = await fetchUsers();      // Takes 2 seconds
///   final products = await fetchProducts(); // Takes 2 seconds
///   final orders = await fetchOrders();     // Takes 2 seconds
///   // Total: 6 seconds
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<void> loadData() async {
///   final results = await Future.wait([
///     fetchUsers(),
///     fetchProducts(),
///     fetchOrders(),
///   ]);
///   final users = results[0];
///   final products = results[1];
///   final orders = results[2];
///   // Total: 2 seconds (max of all three)
/// }
///
/// // Or with record destructuring (Dart 3+):
/// final (users, products, orders) = await (
///   fetchUsers(),
///   fetchProducts(),
///   fetchOrders(),
/// ).wait;
/// ```
class AvoidSequentialAwaitsRule extends SaropaLintRule {
  AvoidSequentialAwaitsRule() : super(code: _code);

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
    'avoid_sequential_awaits',
    '[avoid_sequential_awaits] Multiple sequential awaits on independent '
        'operations. Total time is sum of all; could run in parallel. {v3}',
    correctionMessage:
        'Use Future.wait([...]) to run independent futures concurrently.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // addFunctionBody is a no-op stub in the native engine (FunctionBody is not
    // a visitable node there), so this rule never fired for anyone.
    // addBlockFunctionBody is the real registration and hands us the
    // BlockFunctionBody directly (BUG FIX 2026-07-16).
    context.addBlockFunctionBody((BlockFunctionBody body) {
      // Find all await expressions in the body
      final List<AwaitExpression> awaits = <AwaitExpression>[];
      body.accept(_AwaitCollector(awaits));

      if (awaits.length < 3) return; // Need at least 3 sequential awaits

      // Check for sequential awaits that don't depend on each other
      for (int i = 0; i < awaits.length - 2; i++) {
        final AwaitExpression first = awaits[i];
        final AwaitExpression second = awaits[i + 1];
        final AwaitExpression third = awaits[i + 2];

        // Check if they are in sequential statements
        if (!_areSequentialStatements(first, second, third)) continue;

        // Check if they look independent (don't use each other's results)
        if (_areIndependentAwaits(first, second, third, body)) {
          reporter.atNode(second);
          break; // Only report once per function
        }
      }
    });
  }

  bool _areSequentialStatements(
    AwaitExpression first,
    AwaitExpression second,
    AwaitExpression third,
  ) {
    // Check if all three are direct children of expression statements
    // in the same block
    final firstStmt = first.thisOrAncestorOfType<Statement>();
    final secondStmt = second.thisOrAncestorOfType<Statement>();
    final thirdStmt = third.thisOrAncestorOfType<Statement>();

    if (firstStmt == null || secondStmt == null || thirdStmt == null) {
      return false;
    }

    // Check they're in the same block
    final firstBlock = firstStmt.parent;
    final secondBlock = secondStmt.parent;
    final thirdBlock = thirdStmt.parent;

    return firstBlock == secondBlock && secondBlock == thirdBlock;
  }

  bool _areIndependentAwaits(
    AwaitExpression first,
    AwaitExpression second,
    AwaitExpression third,
    FunctionBody body,
  ) {
    // Get variable names assigned from first two awaits
    final Set<String> assignedVars = <String>{};

    for (final await in [first, second]) {
      AstNode? parent = await.parent;
      while (parent != null) {
        if (parent is VariableDeclaration) {
          assignedVars.add(parent.name.lexeme);
          break;
        }
        final left = parent is AssignmentExpression
            ? parent.leftHandSide
            : null;
        if (left is SimpleIdentifier) {
          assignedVars.add(left.name);
          break;
        }
        if (parent is Statement) break;
        parent = parent.parent;
      }
    }

    // Check if second and third await expressions use first's result
    final String secondSource = second.expression.toSource();
    final String thirdSource = third.expression.toSource();

    for (final varName in assignedVars) {
      if (secondSource.contains(varName) || thirdSource.contains(varName)) {
        return false; // Not independent - uses result of previous await
      }
    }

    return true;
  }
}

class _AwaitCollector extends RecursiveAstVisitor<void> {
  _AwaitCollector(this.awaits);

  final List<AwaitExpression> awaits;

  @override
  void visitAwaitExpression(AwaitExpression node) {
    awaits.add(node);
    super.visitAwaitExpression(node);
  }
}

/// Warns when an async function returns `void` instead of `Future<void>`.
///
/// Since: v5.1.0 | Rule version: v1
///
/// An `async void` function silently swallows exceptions and prevents
/// callers from awaiting its completion. Always return `Future<void>` so
/// errors propagate and callers can coordinate execution.
///
/// Excludes common framework overrides (main, initState, dispose, build,
/// setUp, tearDown) and @override methods on void interfaces.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// void fetchData() async {     // ← fires and forgets
///   final data = await api.get();
/// }
/// ```
///
/// #### GOOD:
/// ```dart
/// Future<void> fetchData() async {
///   final data = await api.get();
/// }
/// ```
class AvoidVoidAsyncRule extends SaropaLintRule {
  AvoidVoidAsyncRule() : super(code: _code);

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
    'avoid_void_async_extended',
    '[avoid_void_async_extended] Async functions returning void silently swallow '
        'exceptions — callers cannot catch errors or await completion. '
        'Changing the return type to Future<void> lets errors propagate and '
        'enables callers to coordinate execution order. This is especially '
        'dangerous in error-handling paths where silent failure masks bugs. '
        '{v1}',
    correctionMessage: 'Change the return type from void to Future<void>.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _exemptNames = {
    'main',
    'initState',
    'dispose',
    'didChangeDependencies',
    'didUpdateWidget',
    'deactivate',
    'build',
    'setUp',
    'tearDown',
    'setUpAll',
    'tearDownAll',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _check(node.name, node.returnType, node.functionExpression, reporter);
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      // Skip @override methods — they must match the interface signature
      for (final Annotation annotation in node.metadata) {
        if (annotation.name.name == 'override') return;
      }
      _check(node.name, node.returnType, null, reporter, body: node.body);
    });
  }

  void _check(
    Token nameToken,
    TypeAnnotation? returnType,
    FunctionExpression? funcExpr,
    SaropaDiagnosticReporter reporter, {
    FunctionBody? body,
  }) {
    // Must have explicit void return type
    final DartType? type = returnType?.type;
    if (type == null || type is! VoidType) return;

    // Must be async
    final FunctionBody? actualBody = body ?? funcExpr?.body;
    if (actualBody == null || !actualBody.isAsynchronous) return;

    // Exempt well-known lifecycle methods
    if (_exemptNames.contains(nameToken.lexeme)) return;

    reporter.atToken(nameToken);
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceVoidWithFutureVoidFix(context: context),
  ];
}

/// True when static analysis can tell [type] is awaitable: [Future], [FutureOr],
/// [Stream], or a class that implements or extends them (e.g. builders that
/// `implements Future<T>`).
bool _staticTypeIsAwaitable(DartType type) {
  if (type.isDartAsyncFuture) return true;
  if (type.isDartAsyncFutureOr) return true;
  if (type.isDartAsyncStream) return true;
  if (type is! InterfaceType) return false;
  return type.allSupertypes.any(
    (DartType t) =>
        t.isDartAsyncFuture || t.isDartAsyncFutureOr || t.isDartAsyncStream,
  );
}

/// True when static analysis can tell [type] is a [Future] or a class that
/// implements/extends [Future] (e.g. `PostgrestBuilder implements Future<T>`).
///
/// Use this instead of `type.getDisplayString().startsWith('Future')`: the
/// prefix test wrongly matches `FutureOr<T>` (whose display also starts with
/// "Future" but which is NOT a Future — it has no `.then()`/`.ignore()` and
/// `.toString()`/interpolation on it should not be flagged as a Future leak),
/// and it MISSES Future subtypes whose own name does not begin with "Future".
bool _staticTypeIsFuture(DartType type) {
  if (type.isDartAsyncFuture) return true;
  if (type is! InterfaceType) return false;
  return type.allSupertypes.any((DartType t) => t.isDartAsyncFuture);
}

/// True when static analysis can tell [type] is a [Stream] or a class that
/// implements/extends [Stream]. Used instead of `element?.name == 'Stream'`
/// so Stream subtypes (custom stream wrappers) are recognized, and instead of
/// a target-name heuristic so non-Stream "controller" objects are not flagged.
bool _staticTypeIsStream(DartType type) {
  if (type.isDartAsyncStream) return true;
  if (type is! InterfaceType) return false;
  return type.allSupertypes.any((DartType t) => t.isDartAsyncStream);
}

bool _isAnimationControllerTickerAwait(Expression expression) {
  if (expression is! MethodInvocation) return false;
  final String methodName = expression.methodName.name;
  // All AnimationController methods that return TickerFuture and are
  // intentionally awaited for animation sequencing (see Flutter
  // animation_controller.dart: forward, reverse, animateTo, animateBack,
  // animateWith, repeat, fling).
  const Set<String> tickerFutureMethods = <String>{
    'forward',
    'reverse',
    'animateTo',
    'animateBack',
    'animateWith',
    'repeat',
    'fling',
  };
  if (!tickerFutureMethods.contains(methodName)) return false;

  final DartType? targetType = expression.realTarget?.staticType;
  if (targetType == null) return false;

  final String targetTypeName = targetType.getDisplayString(
    withNullability: false,
  );
  return targetTypeName == 'AnimationController';
}

/// Warns when `await` is used on a non-Future expression.
///
/// Since: v5.1.0 | Rule version: v3
///
/// Awaiting a value whose static type is not a real asynchronous value
/// (`Future`, `FutureOr`, `Stream`, or a class that implements one of them)
/// is a no-op that adds misleading indirection and a microtask scheduling
/// delay.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// final value = await 42;        // int is not a Future
/// final name = await getName();   // if getName() returns String
/// ```
///
/// #### GOOD:
/// ```dart
/// final value = 42;
/// final name = getName();
/// ```
class AvoidRedundantAwaitRule extends SaropaLintRule {
  AvoidRedundantAwaitRule() : super(code: _code);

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
    'avoid_redundant_await',
    '[avoid_redundant_await] Awaiting a non-Future expression is redundant '
        'and misleading. It wraps the value in a resolved Future only to '
        'immediately unwrap it, adding an unnecessary microtask delay and '
        'confusing readers who expect asynchronous behavior. Remove the '
        'await keyword to clarify that the expression is synchronous. {v3}',
    correctionMessage: 'Remove the redundant await keyword.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAwaitExpression((AwaitExpression node) {
      final DartType? type = node.expression.staticType;
      if (type == null) return;

      // AnimationController TickerFuture-returning methods are intentionally
      // awaited to coordinate animation flow.
      if (_isAnimationControllerTickerAwait(node.expression)) return;

      // Skip unresolvable types — the analyzer couldn't determine the type,
      // so we can't know whether it's a Future.
      if (type is InvalidType) return;

      // Skip dynamic and Object — could be a Future at runtime
      if (type is DynamicType) return;
      if (type.isDartCoreObject) return;

      // Allow Future, FutureOr, Stream, and types that implement them (e.g.
      // PostgrestBuilder implements Future<T>).
      if (_staticTypeIsAwaitable(type)) return;

      // Fallback: when staticType fails to resolve as awaitable for
      // invocations (e.g. static methods across files), check the invoked
      // method signature's return type via staticInvokeType.
      final Expression expr = node.expression;
      if (expr is MethodInvocation || expr is FunctionExpressionInvocation) {
        final DartType? invokeType = expr is MethodInvocation
            ? expr.staticInvokeType
            : (expr as FunctionExpressionInvocation).staticInvokeType;
        if (invokeType is FunctionType &&
            _staticTypeIsAwaitable(invokeType.returnType)) {
          return;
        }
      }

      // Skip type parameters — T could be a Future at runtime
      if (type is TypeParameterType) return;

      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveRedundantAwaitFix(context: context),
  ];
}

// =============================================================================
// prefer_cancellation_token_pattern
// =============================================================================

/// Prefer cancellation token (e.g. CancelToken in Dio) for cancelable operations.
class PreferCancellationTokenPatternRule extends SaropaLintRule {
  PreferCancellationTokenPatternRule() : super(code: _code);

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
    'prefer_cancellation_token_pattern',
    '[prefer_cancellation_token_pattern] Prefer passing a cancellation '
        'token (e.g. Dio CancelToken) to async operations so they can be '
        'canceled when the caller is disposed.',
    correctionMessage:
        'Use CancelToken or similar to support cancellation of in-flight requests.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// prefer_stream_transformer
// =============================================================================

/// Suggests Stream.transform() for reusable stream pipelines.
class PreferStreamTransformerRule extends SaropaLintRule {
  PreferStreamTransformerRule() : super(code: _code);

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
    'prefer_stream_transformer',
    '[prefer_stream_transformer] Consider Stream.transform() for reusable stream pipelines.',
    correctionMessage:
        'Use Stream.transform() with a custom StreamTransformer.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'map' && node.methodName.name != 'where') {
        return;
      }
      final String? typeStr = node.realTarget?.staticType?.getDisplayString();
      if (typeStr == null || !typeStr.startsWith('Stream')) return;
      reporter.atNode(node);
    });
  }
}

// =============================================================================
// prefer_streams_over_polling
// =============================================================================

/// Suggests Streams over Timer.periodic for reactive data.
class PreferStreamsOverPollingRule extends SaropaLintRule {
  PreferStreamsOverPollingRule() : super(code: _code);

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
    'prefer_streams_over_polling',
    '[prefer_streams_over_polling] Timer.periodic used for polling. Consider a Stream instead.',
    correctionMessage:
        'Use a Stream (e.g. Stream.periodic or broadcast) for reactive updates.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      if (node.constructorName.type.name.lexeme != 'Timer') return;
      if (node.constructorName.name?.name != 'periodic') return;
      reporter.atNode(node);
    });
  }
}

// =============================================================================
// require_cancellable_operations
// =============================================================================

/// Suggests making long-running operations cancellable.
class RequireCancellableOperationsRule extends SaropaLintRule {
  RequireCancellableOperationsRule() : super(code: _code);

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
    'require_cancellable_operations',
    '[require_cancellable_operations] Long-running async operation. Consider supporting cancellation.',
    correctionMessage:
        'Accept CancelToken or similar and check cancellation in loops.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// require_stream_cancel_on_error
// =============================================================================

class RequireStreamCancelOnErrorRule extends SaropaLintRule {
  RequireStreamCancelOnErrorRule() : super(code: _code);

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
    'require_stream_cancel_on_error',
    '[require_stream_cancel_on_error] Cancel stream subscriptions on error to avoid leaks.',
    correctionMessage: 'Use takeUntil or handleError and cancel in cleanup.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// require_subscription_composite
// =============================================================================

class RequireSubscriptionCompositeRule extends SaropaLintRule {
  RequireSubscriptionCompositeRule() : super(code: _code);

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
    'require_subscription_composite',
    '[require_subscription_composite] Multiple stream subscriptions should be combined (e.g. Rx.combineLatest) for single cancel.',
    correctionMessage:
        'Use combineLatest/zip or a single subscription to simplify disposal.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}
