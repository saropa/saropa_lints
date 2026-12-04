// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// Connectivity lint rules for Flutter applications.
///
/// These rules help ensure proper network connectivity handling with
/// appropriate error handling.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

import '../../saropa_lint_rule.dart';
import '../widget/listview_item_helper_lookup.dart';

// =============================================================================
// require_connectivity_error_handling
// =============================================================================

/// Warns when connectivity check is called without error handling.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: connectivity_error, handle_connectivity_check
///
/// Connectivity checks can fail (e.g., airplane mode, no network interface).
/// Detect checkConnectivity without try-catch.
///
/// **BAD:**
/// ```dart
/// Future<bool> isOnline() async {
///   final result = await Connectivity().checkConnectivity();
///   return result != ConnectivityResult.none;
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Future<bool> isOnline() async {
///   try {
///     final result = await Connectivity().checkConnectivity();
///     return result != ConnectivityResult.none;
///   } catch (e) {
///     // Handle platform exceptions
///     return false;
///   }
/// }
/// ```
class RequireConnectivityErrorHandlingRule extends SaropaLintRule {
  RequireConnectivityErrorHandlingRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'network'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'require_connectivity_error_handling',
    '[require_connectivity_error_handling] Connectivity check without '
        'error handling. checkConnectivity() can throw platform exceptions. {v2}',
    correctionMessage:
        'Wrap connectivity checks in try-catch to handle platform exceptions.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for connectivity-related method calls
      if (methodName != 'checkConnectivity' &&
          methodName != 'onConnectivityChanged') {
        return;
      }

      // Check if inside try-catch
      AstNode? current = node.parent;
      bool isInsideTryCatch = false;

      while (current != null) {
        if (current is TryStatement) {
          isInsideTryCatch = true;
          break;
        }
        if (current is FunctionBody ||
            current is MethodDeclaration ||
            current is FunctionDeclaration) {
          break;
        }
        current = current.parent;
      }

      if (isInsideTryCatch) return;

      // Check for .catchError
      AstNode? parent = node.parent;
      while (parent != null) {
        if (parent is MethodInvocation) {
          final String parentMethod = parent.methodName.name;
          if (parentMethod == 'catchError' || parentMethod == 'onError') {
            return; // Has error handling
          }
        }
        if (parent is! MethodInvocation && parent is! CascadeExpression) {
          break;
        }
        parent = parent.parent;
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// avoid_connectivity_equals_internet
// =============================================================================

/// Warns when `ConnectivityResult` is used as a proxy for internet access.
///
/// Since: v5.1.0 | Rule version: v1
///
/// Alias: connectivity_not_internet, check_real_connectivity
///
/// `ConnectivityResult` only indicates the transport layer (WiFi, mobile,
/// ethernet), not whether the internet is actually reachable. A device can
/// be connected to WiFi behind a captive portal or on a mobile network with
/// no data. Use an actual HTTP ping or DNS lookup to verify connectivity.
///
/// **BAD:**
/// ```dart
/// final result = await Connectivity().checkConnectivity();
/// if (result != ConnectivityResult.none) {
///   // WRONG: assumes internet is available
///   await fetchData();
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// try {
///   final result = await InternetAddress.lookup('example.com');
///   if (result.isNotEmpty && result[0].rawAddress.isNotEmpty) {
///     await fetchData();
///   }
/// } on SocketException {
///   // No internet
/// }
/// ```
class AvoidConnectivityEqualsInternetRule extends SaropaLintRule {
  AvoidConnectivityEqualsInternetRule() : super(code: _code);

  /// Trusting transport type as internet causes silent failures.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'network'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_connectivity_equals_internet',
    '[avoid_connectivity_equals_internet] ConnectivityResult compared as a '
        'proxy for internet availability. ConnectivityResult only indicates '
        'the transport layer (WiFi, mobile, ethernet) and does not verify '
        'actual internet reachability. A device can report WiFi while behind '
        'a captive portal, or mobile data with no route to the internet. '
        'Use an actual HTTP ping or DNS lookup to verify connectivity. {v1}',
    correctionMessage:
        'Use InternetAddress.lookup or an HTTP health-check endpoint '
        'instead of comparing ConnectivityResult values.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _connectivityValues = <String>{
    'none',
    'wifi',
    'mobile',
    'ethernet',
    'bluetooth',
    'vpn',
    'other',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPrefixedIdentifier((PrefixedIdentifier node) {
      if (node.prefix.name != 'ConnectivityResult') return;
      if (!_connectivityValues.contains(node.identifier.name)) return;

      // Walk up to find enclosing binary expression (== or !=)
      AstNode? current = node.parent;
      while (current != null) {
        if (current is BinaryExpression) {
          final String op = current.operator.lexeme;
          if (op == '==' || op == '!=') {
            reporter.atNode(current);
            return;
          }
        }
        // Stop at statement boundary
        if (current is Statement || current is FunctionBody) break;
        current = current.parent;
      }
    });
  }
}

// =============================================================================
// require_connectivity_timeout
// =============================================================================

/// Warns when HTTP requests are made without a timeout.
///
/// Network requests without timeouts can hang indefinitely. Connectivity
/// status can be misleading; always set a timeout so requests fail gracefully.
///
/// **BAD:**
/// ```dart
/// final response = await http.get(Uri.parse(url));
/// ```
///
/// **GOOD:**
/// ```dart
/// final response = await http.get(Uri.parse(url))
///     .timeout(const Duration(seconds: 30));
/// ```
class RequireConnectivityTimeoutRule extends SaropaLintRule {
  RequireConnectivityTimeoutRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'network'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  Set<String>? get requiredPatterns => const <String>{
    '.get(',
    '.post(',
    '.put(',
    '.delete(',
    '.patch(',
    '.head(',
  };

  static const LintCode _code = LintCode(
    'require_connectivity_timeout',
    '[require_connectivity_timeout] Network request has no timeout. Requests can hang indefinitely; set a timeout so they fail gracefully.',
    correctionMessage:
        'Add .timeout(const Duration(seconds: 30)) to the request or configure timeouts on the client.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _httpMethods = <String>{
    'get',
    'post',
    'put',
    'delete',
    'patch',
    'head',
  };

  static final RegExp _httpTargetPattern = RegExp(
    r'\b(http|client|dio)\b',
    caseSensitive: false,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_httpMethods.contains(methodName)) return;

      final Expression? target = node.target;
      if (target == null) return;
      final String targetSource = target.toSource().toLowerCase();
      if (!_httpTargetPattern.hasMatch(targetSource)) {
        return;
      }

      AstNode? parent = node.parent;
      if (parent is MethodInvocation && parent.methodName.name == 'timeout') {
        return;
      }
      if (parent is AwaitExpression) {
        final awaitParent = parent.parent;
        if (awaitParent is MethodInvocation &&
            awaitParent.methodName.name == 'timeout') {
          return;
        }
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// prefer_connectivity_debounce
// =============================================================================

/// Warns when raw connectivity events directly trigger a UI or state update.
///
/// Rule version: v2
///
/// `Connectivity().onConnectivityChanged` can emit several events in quick
/// succession while the device switches networks. Calling `setState`, `emit`,
/// or `notifyListeners` for each one causes flicker and redundant rebuilds.
///
/// Reported only when `listen` is called on the stream itself. Any operator in
/// between (`distinct`, `debounceTime`, `map`, ...) is not reported, nor is a
/// callback that compares against previous state before updating, or that
/// defers the update into a nested closure such as a `Timer`.
///
/// **BAD:**
/// ```dart
/// Connectivity().onConnectivityChanged.listen((result) {
///   setState(() => _result = result);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// Connectivity()
///     .onConnectivityChanged
///     .debounceTime(const Duration(milliseconds: 500))
///     .listen((result) {
///       setState(() => _result = result);
///     });
/// ```
class PreferConnectivityDebounceRule extends SaropaLintRule {
  PreferConnectivityDebounceRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'network'};

  @override
  RuleCost get cost => RuleCost.low;

  /// The stream is identified by the class that declares the getter.
  @override
  bool get usesTypeResolution => true;

  @override
  Set<String>? get requiredPatterns => const <String>{'onConnectivityChanged'};

  static const LintCode _code = LintCode(
    'prefer_connectivity_debounce',
    '[prefer_connectivity_debounce] Connectivity events update the UI or state '
        'directly. onConnectivityChanged can emit several times in quick '
        'succession during a network switch, causing flicker and redundant '
        'rebuilds. {v2}',
    correctionMessage:
        'Debounce the stream before listen, or skip the update when the value '
        'is unchanged. For List results, distinct() needs a list equality.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'listen') return;
      if (!_isConnectivityStream(node.realTarget)) return;

      final Argument? first = node.argumentList.arguments.firstOrNull;
      if (first == null || first is NamedArgument) return;
      final FunctionBody? body = _callbackBody(first.argumentExpression);
      if (body == null) return;

      final _ConnectivityCallbackVisitor visitor = _ConnectivityCallbackVisitor(
        _eventParameters(body),
      );
      body.accept(visitor);
      if (visitor.updatesUi && !visitor.comparesState) {
        reporter.atNode(node.methodName);
      }
    });
  }

  /// The parameters of the listener owning [body]: the incoming event.
  static Set<Element> _eventParameters(FunctionBody body) {
    final AstNode? owner = body.parent;
    final FormalParameterList? list = switch (owner) {
      FunctionExpression() => owner.parameters,
      MethodDeclaration() => owner.parameters,
      _ => null,
    };
    return <Element>{
      for (final FormalParameter p
          in list?.parameters ?? const <FormalParameter>[])
        ?p.declaredFragment?.element,
    };
  }

  /// True only for the `onConnectivityChanged` getter of a `Connectivity`
  /// class declared by a connectivity package. Any intermediate operator makes the target a method call,
  /// so debounced chains never match. Unresolved code is left alone.
  static bool _isConnectivityStream(Expression? target) {
    final SimpleIdentifier? property = switch (target) {
      PrefixedIdentifier() => target.identifier,
      PropertyAccess() => target.propertyName,
      _ => null,
    };
    if (property == null || property.name != 'onConnectivityChanged') {
      return false;
    }
    final Element? element = property.element;
    if (element is! GetterElement) return false;
    if (element.enclosingElement.name != 'Connectivity') return false;
    // A project's own `Connectivity` look-alike makes no emission promises.
    final String uri = element.library.uri.toString();
    return uri.startsWith('package:connectivity_plus/') ||
        uri.startsWith('package:connectivity/');
  }

  /// The body of an inline closure or of a same-file method tear-off.
  static FunctionBody? _callbackBody(Expression callback) {
    if (callback is FunctionExpression) return callback.body;
    if (callback is SimpleIdentifier) {
      return SameFileHelper.lookUp(callback, callback.name)?.helper?.body;
    }
    if (callback is PropertyAccess) {
      return SameFileHelper.member(
        callback.realTarget,
        callback.propertyName.name,
      )?.body;
    }
    return null;
  }
}

/// Inspects a connectivity listener for an immediate UI/state update and for
/// hand-written de-duplication.
class _ConnectivityCallbackVisitor extends RecursiveAstVisitor<void> {
  _ConnectivityCallbackVisitor(this._eventValues);

  /// The event parameters, plus variables assigned from them as the walk
  /// proceeds. Only comparisons touching one of these can filter repeats.
  final Set<Element> _eventValues;

  /// The callback calls `setState`, `emit`, or `notifyListeners` itself.
  bool updatesUi = false;

  /// The callback compares the event with another non-constant value, i.e.
  /// filters repeats.
  bool comparesState = false;

  static const Set<String> _updateCalls = <String>{
    'setState',
    'emit',
    'notifyListeners',
  };

  static const Set<String> _equalityHelpers = <String>{
    'listEquals',
    'setEquals',
  };

  /// Nested closures run later (Timer, debouncer) or only inspect data, so
  /// their contents say nothing about what each event does immediately.
  @override
  void visitFunctionExpression(FunctionExpression node) {}

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = node.methodName.name;
    final Expression? target = node.target;
    // `other.emit()` is some unrelated object's method, not this widget/bloc.
    if (_updateCalls.contains(name) &&
        (target == null || target is ThisExpression)) {
      updatesUi = true;
    }
    if (_equalityHelpers.contains(name) &&
        node.argumentList.arguments.any(_readsEvent)) {
      comparesState = true;
    }
    super.visitMethodInvocation(node);
  }

  /// A resolved Bloc handler's `emit` parameter is a function invocation.
  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    final Expression function = node.function;
    if (function is SimpleIdentifier && function.name == 'emit') {
      updatesUi = true;
    }
    super.visitFunctionExpressionInvocation(node);
  }

  /// Fields compared with a non-constant value in this callback, each paired
  /// with the variables that value reads (`r == _last` gives `_last`, {r}).
  final List<(Element, Set<Element>)> _comparedFields =
      <(Element, Set<Element>)>[];

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final String operator = node.operator.lexeme;
    final bool isEquality = operator == '==' || operator == '!=';
    if (isEquality &&
        !_isConstantOperand(node.leftOperand) &&
        !_isConstantOperand(node.rightOperand)) {
      // `user.id == currentId` says nothing about repeated events.
      if (_readsEvent(node.leftOperand) || _readsEvent(node.rightOperand)) {
        comparesState = true;
      }
      // Remembered for the compare-then-store check in
      // [visitAssignmentExpression]; a value re-queried inside the callback
      // (`await checkConnectivity()`) never reads the event parameter.
      _rememberComparedField(node.leftOperand, node.rightOperand);
      _rememberComparedField(node.rightOperand, node.leftOperand);
    }
    super.visitBinaryExpression(node);
  }

  /// Records [fieldSide] when it names a field, with the variables [other]
  /// reads. Values that read no variable cannot be the "new" state.
  void _rememberComparedField(Expression fieldSide, Expression other) {
    final Element? field = _fieldOf(fieldSide);
    if (field == null) return;
    final Set<Element> reads = _variablesReadBy(other);
    if (reads.isNotEmpty) _comparedFields.add((field, reads));
  }

  /// The field or top-level variable [expr] reads directly (`_last`,
  /// `this._last`); null for anything else.
  static Element? _fieldOf(Expression expr) {
    final Element? element = switch (expr) {
      SimpleIdentifier() => expr.element,
      PropertyAccess(target: ThisExpression()) => expr.propertyName.element,
      _ => null,
    };
    final Element? variable = _variableOf(element);
    return variable is FieldElement || variable is TopLevelVariableElement
        ? variable
        : null;
  }

  /// Every variable element (local, parameter or field) read under [node].
  static Set<Element> _variablesReadBy(AstNode node) {
    final _VariableReadCollector collector = _VariableReadCollector();
    node.accept(collector);
    return collector.variables;
  }

  /// `final online = result != ...` carries the event into a new name.
  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final Expression? value = node.initializer;
    final Element? element = node.declaredFragment?.element;
    if (value != null && element != null && _readsEvent(value)) {
      _eventValues.add(element);
    }
    super.visitVariableDeclaration(node);
  }

  /// Same as above for assignment to an existing local or field.
  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Element? written = _variableOf(node.writeElement);
    if (written != null && _readsEvent(node.rightHandSide)) {
      _eventValues.add(written);
    }
    // FP fix: `final r = await c.checkConnectivity(); if (r == _last) return;
    // _last = r;` re-queries the state instead of using the event, so the
    // comparison never read an event-derived value and the listener was
    // reported. Comparing a field with a value and then storing that value
    // in the same field is hand-written de-duplication whatever the source.
    if (written != null) {
      final Set<Element> stored = _variablesReadBy(node.rightHandSide);
      for (final (Element field, Set<Element> compared) in _comparedFields) {
        if (field == written && compared.any(stored.contains)) {
          comparesState = true;
        }
      }
    }
    super.visitAssignmentExpression(node);
  }

  /// True when anything under [node] reads a value derived from the event.
  bool _readsEvent(AstNode node) {
    final _EventReadFinder finder = _EventReadFinder(_eventValues);
    node.accept(finder);
    return finder.found;
  }

  /// Literals and `ConnectivityResult.x` classify an event; they do not
  /// compare it with what was seen before.
  static bool _isConstantOperand(Expression operand) =>
      operand is Literal ||
      (operand is PrefixedIdentifier &&
          operand.prefix.name == 'ConnectivityResult');
}

/// A field is read through its getter and written through its setter; both
/// map to the one variable.
Element? _variableOf(Element? element) =>
    element is PropertyAccessorElement ? element.variable : element;

/// Collects every variable a subtree reads, mapping getters to their field.
class _VariableReadCollector extends RecursiveAstVisitor<void> {
  final Set<Element> variables = <Element>{};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final Element? element = _variableOf(node.element);
    // Only variables carry state between events; methods and types do not.
    if (element is VariableElement) variables.add(element);
  }
}

/// Records whether a subtree reads one of the event-derived variables.
class _EventReadFinder extends RecursiveAstVisitor<void> {
  _EventReadFinder(this.eventValues);

  final Set<Element> eventValues;
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final Element? element = _variableOf(node.element);
    if (element != null && eventValues.contains(element)) found = true;
  }
}

// =============================================================================
// prefer_internet_connection_checker
// =============================================================================

/// Suggests internet_connection_checker for actual internet verification.
///
/// Connectivity (e.g. connectivity_plus) only reports interface state; it does
/// not verify that the device can reach the internet. For real connectivity
/// checks, use internet_connection_checker or similar.
///
/// **Bad:** Relying only on checkConnectivity() for "is user online?".
///
/// **Good:** Use InternetConnectionChecker() or package for actual reachability.
class PreferInternetConnectionCheckerRule extends SaropaLintRule {
  PreferInternetConnectionCheckerRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'network'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_internet_connection_checker',
    '[prefer_internet_connection_checker] checkConnectivity() only reports '
        'interface state. For actual internet verification, consider '
        'internet_connection_checker package.',
    correctionMessage:
        'Use internet_connection_checker or similar for real reachability checks.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String content = context.fileContent;
    if (RegExp(r'\bInternetConnectionChecker\b').hasMatch(content)) return;
    if (RegExp(r'internet_connection_checker').hasMatch(content)) return;

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'checkConnectivity') return;
      reporter.atNode(node);
    });
  }
}
