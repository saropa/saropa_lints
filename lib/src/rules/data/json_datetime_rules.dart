// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

/// JSON and DateTime parsing rules for Flutter/Dart applications.
///
/// These rules detect common mistakes when parsing JSON and dates
/// that can cause runtime crashes or data corruption.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../guarded_caller_utils.dart';
import '../../local_binding_utils.dart';
import '../../saropa_lint_rule.dart';
import '../../fixes/json_datetime/add_null_aware_access_fix.dart';
import '../../fixes/json_datetime/replace_dateonly_fix.dart';
import '../../fixes/json_datetime/replace_datetime_constructor_fix.dart';
import '../../fixes/json_datetime/use_date_time_try_parse_fix.dart';
import '../../fixes/json_datetime/use_try_parse_fix.dart';

/// Warns when jsonDecode is used without try-catch.
///
/// Since: v1.7.9 | Updated: v17.15.1 | Rule version: v3
///
/// A decode inside a private or local function is not reported when every
/// caller chain in the same library handles the error with a try-catch.
///
/// jsonDecode throws FormatException on malformed JSON. Without
/// error handling, this crashes the app.
///
/// **BAD:**
/// ```dart
/// final data = jsonDecode(response.body);
/// ```
///
/// **GOOD:**
/// ```dart
/// try {
///   final data = jsonDecode(response.body);
/// } on FormatException catch (e) {
///   // Handle malformed JSON
/// }
/// ```
class RequireJsonDecodeTryCatchRule extends SaropaLintRule {
  RequireJsonDecodeTryCatchRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_json_decode_try_catch',
    '[require_json_decode_try_catch] jsonDecode throws on malformed JSON. Unhandled exceptions can crash the app, cause silent data loss, and make debugging difficult. This is a common source of runtime errors in networked and user-input scenarios. {v3}',
    correctionMessage:
        'Wrap jsonDecode in try-catch for FormatException. Provide user feedback and log errors for diagnostics. Audit all JSON parsing for error handling and add tests for malformed input.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'jsonDecode') return;

      // Check if inside try-catch, here or in every caller of a private
      // decoder (the ancestor walk alone reported guarded helpers).
      if (!_isHandled(node)) {
        reporter.atNode(node);
      }
    });

    context.addFunctionExpressionInvocation((
      FunctionExpressionInvocation node,
    ) {
      final String source = node.function.toSource();
      if (source != 'jsonDecode') return;

      if (!_isHandled(node)) {
        reporter.atNode(node);
      }
    });
  }

  /// Whether the decode at [node] is covered by a local `try`, or by the
  /// callers of the private function it sits in.
  bool _isHandled(AstNode node) {
    if (_isInsideTryCatch(node)) return true;
    final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
    return body != null && hasOnlyGuardedCallers(body);
  }

  bool _isInsideTryCatch(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is TryStatement) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when DateTime.parse is used without try-catch or tryParse.
///
/// Since: v1.7.9 | Updated: v4.13.0 | Rule version: v3
///
/// DateTime.parse throws FormatException on invalid date strings.
/// Use tryParse or wrap in try-catch for user-provided dates.
///
/// **BAD:**
/// ```dart
/// final date = DateTime.parse(userInput);
/// ```
///
/// **GOOD:**
/// ```dart
/// final date = DateTime.tryParse(userInput);
/// if (date == null) {
///   // Handle invalid date
/// }
///
/// // Or with try-catch:
/// try {
///   final date = DateTime.parse(userInput);
/// } on FormatException {
///   // Handle invalid date
/// }
/// ```
class AvoidDateTimeParseUnvalidatedRule extends SaropaLintRule {
  AvoidDateTimeParseUnvalidatedRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseTryParseFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_datetime_parse_unvalidated',
    '[avoid_datetime_parse_unvalidated] DateTime.parse throws on invalid input. Unvalidated parsing can crash the app, cause silent failures, and break data flows. This is a common source of bugs in date handling and can lead to missed events or corrupted records. {v3}',
    correctionMessage:
        'Replace with DateTime.tryParse() or wrap in try-catch. Always validate input before parsing and add tests for edge cases. Document date parsing logic for maintainability.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'parse') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'DateTime') return;

      // Check if inside try-catch
      if (!_isInsideTryCatch(node)) {
        reporter.atNode(node);
      }
    });
  }

  bool _isInsideTryCatch(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is TryStatement) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when int/double/num/BigInt/Uri.parse is used without try-catch.
///
/// Since: v1.7.9 | Updated: v17.10.0 | Rule version: v6
///
/// These parse methods throw FormatException on invalid input. Dynamic data
/// (user input, API responses, file contents) should use tryParse instead
/// to return null on failure, preventing runtime crashes.
///
/// **BAD:**
/// ```dart
/// final age = int.parse(userInput); // Throws on "abc"!
/// final price = double.parse(json['price'] as String); // Throws on null/invalid!
/// final uri = Uri.parse(untrustedUrl); // Throws on malformed URL!
/// ```
///
/// **GOOD:**
/// ```dart
/// final age = int.tryParse(userInput) ?? 0;
/// final price = double.tryParse(json['price'] as String?) ?? 0.0;
/// final uri = Uri.tryParse(untrustedUrl); // Returns null on invalid URL
/// ```
class PreferTryParseForDynamicDataRule extends SaropaLintRule {
  PreferTryParseForDynamicDataRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_try_parse_for_dynamic_data',
    '[prefer_try_parse_for_dynamic_data] Using parse methods (like int.parse or double.parse) on dynamic or user-provided data can throw exceptions and crash your app if the input is invalid. This exposes your app to stability and security risks, especially when handling external or untrusted data. Always use tryParse to safely handle potentially malformed input and provide a fallback for invalid values. See https://dart.dev/guides/libraries/library-tour#numbers. {v6}',
    correctionMessage:
        'Replace parse with tryParse when converting dynamic or user-controlled data to prevent runtime exceptions and improve app robustness. This practice aligns with Dart’s recommendations for safe type conversion. See https://dart.dev/guides/libraries/library-tour#numbers for guidance.',
    severity: DiagnosticSeverity.ERROR,
  );

  static const Set<String> _parseTypes = <String>{
    'int',
    'double',
    'num',
    'BigInt',
    'Uri',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'parse') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (!_parseTypes.contains(target.name)) return;

      if (_isInsideTryCatch(node)) return;
      if (_isProvablyParseableArgument(
        node,
        parseType: target.name,
        argument: node.argumentList.arguments,
      )) {
        return;
      }

      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseTryParseFix(context: context),
  ];

  bool _isInsideTryCatch(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is TryStatement) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  bool _isProvablyParseableArgument(
    MethodInvocation parseCall, {
    required String parseType,
    required NodeList<Argument> argument,
  }) {
    if (argument.length != 1) return false;
    final Expression raw = _unwrapExpression(argument.first.argumentExpression);
    return _isValidLiteralForParseType(raw, parseType: parseType) ||
        (parseType == 'Uri' && _isConstOrEncodedInterpolation(raw)) ||
        _isDigitOnlyRegexCapture(raw, parseCall) ||
        _isRegexValidatedSubstring(raw, parseCall);
  }

  /// A `Uri.parse` argument interpolating only compile-time constants and
  /// `Uri.encode*` results cannot be malformed by external data.
  bool _isConstOrEncodedInterpolation(Expression argument) {
    if (argument is! StringInterpolation) return false;
    for (final InterpolationElement element in argument.elements) {
      if (element is! InterpolationExpression) continue;
      final Expression e = element.expression;
      if (_isConstReference(e) || _isUriEncodeCall(e)) continue;
      return false;
    }
    return true;
  }

  bool _isConstReference(Expression e) {
    // The default (unresolved) scan has no elements, so every constant looked
    // dynamic there; fall back to the declarations written in this file.
    final Element? el = e is SimpleIdentifier
        ? e.element
        : e is PrefixedIdentifier
        ? e.identifier.element
        : null;
    if (el is PropertyAccessorElement) {
      final VariableElement? v = el.variable;
      return v != null && v.isConst;
    }
    if (el == null) return _isDeclaredConstInFile(e);
    return el is VariableElement && el.isConst;
  }

  bool _isUriEncodeCall(Expression e) =>
      e is MethodInvocation &&
      const <String>{
        'encodeComponent',
        'encodeQueryComponent',
        'encodeFull',
      }.contains(e.methodName.name) &&
      e.target is SimpleIdentifier &&
      (e.target! as SimpleIdentifier).name == 'Uri';

  Expression _unwrapExpression(Expression expression) {
    Expression current = expression;
    while (true) {
      if (current is ParenthesizedExpression) {
        current = current.expression;
        continue;
      }
      if (current is PostfixExpression && current.operator.lexeme == '!') {
        current = current.operand;
        continue;
      }
      if (current is AsExpression) {
        current = current.expression;
        continue;
      }
      return current;
    }
  }

  bool _isValidLiteralForParseType(
    Expression argument, {
    required String parseType,
  }) {
    if (argument is! StringLiteral) return false;
    final String? value = argument.stringValue;
    if (value == null) return false;

    switch (parseType) {
      case 'int':
      case 'BigInt':
        return int.tryParse(value) != null;
      case 'double':
        return double.tryParse(value) != null;
      case 'num':
        return num.tryParse(value) != null;
      case 'Uri':
        return Uri.tryParse(value) != null;
      default:
        return false;
    }
  }

  /// `int.parse(match[1]!)` where the match comes from a visible `firstMatch`
  /// and that group is a non-empty run of digits.
  bool _isDigitOnlyRegexCapture(
    Expression argument,
    MethodInvocation parseCall,
  ) {
    final _CaptureAccess? capture = _captureAccessFromExpression(argument);
    if (capture == null) return false;
    final String? pattern = _firstMatchPattern(parseCall, capture.variableName);
    if (pattern == null) return false;
    final String? groupPattern = _captureGroupPattern(
      pattern,
      capture.groupIndex,
    );
    if (groupPattern == null) return false;
    return _digitRunMinLength(groupPattern) != null;
  }

  /// `int.parse(token.substring(..))` after an early exit that proves `token`
  /// is all digits, for bounds that cannot produce an empty string.
  bool _isRegexValidatedSubstring(
    Expression argument,
    MethodInvocation parseCall,
  ) {
    if (argument is! MethodInvocation) return false;
    if (argument.methodName.name != 'substring') return false;
    final Expression? target = argument.target;
    if (target is! SimpleIdentifier) return false;

    final IfStatement? guard = _findMatchingRegexGuard(
      parseCall,
      variableName: target.name,
    );
    if (guard == null) return false;
    final String? regexVariableName = _regexVariableNameFromGuard(guard);
    if (regexVariableName == null) return false;
    // The RegExp is often declared outside the loop that holds the guard.
    final NodeList<Argument>? regExpArgs = _regExpArguments(
      _visibleInitializer(guard, regexVariableName),
    );
    if (regExpArgs == null) return false;
    // With multiLine, ^ and $ bound a line, not the whole string.
    if (regExpArgs.any(
      (Argument a) => a.toSource().replaceAll(' ', '') == 'multiLine:true',
    )) {
      return false;
    }
    final String? pattern = _extractPatternFromRegExpArgs(regExpArgs);
    if (pattern == null) return false;
    final int? minLength = _wholeDigitPatternMinLength(pattern);
    if (minLength == null) return false;
    return _isNonEmptySubstring(argument.argumentList.arguments, minLength);
  }

  /// Whether `substring` with [bounds], on a string of at least [minLength]
  /// characters, never returns `''` (which `int.parse` rejects). Bounds past
  /// the end throw `RangeError`, which `tryParse` would not prevent either.
  bool _isNonEmptySubstring(NodeList<Argument> bounds, int minLength) {
    if (bounds.isEmpty || bounds.length > 2) return false;
    final Expression start = bounds.first.argumentExpression;
    // Computed bounds cannot be proven non-empty.
    if (start is! IntegerLiteral) return false;
    final int? from = start.value;
    if (from == null) return false;
    // Open-ended: `substring(6)` on a 6-character string is empty.
    if (bounds.length == 1) return from < minLength;
    final Expression end = bounds[1].argumentExpression;
    if (end is! IntegerLiteral) return false;
    final int? to = end.value;
    return to != null && to > from;
  }

  _CaptureAccess? _captureAccessFromExpression(Expression expression) {
    if (expression is IndexExpression) {
      final Expression? target = expression.target;
      final Expression index = expression.index;
      if (target is SimpleIdentifier && index is IntegerLiteral) {
        final int? groupIndex = index.value;
        if (groupIndex != null && groupIndex > 0) {
          return _CaptureAccess(target.name, groupIndex);
        }
      }
      return null;
    }

    if (expression is MethodInvocation &&
        expression.methodName.name == 'group' &&
        expression.target is SimpleIdentifier &&
        expression.argumentList.arguments.length == 1) {
      final Expression groupArg =
          expression.argumentList.arguments.first.argumentExpression;
      if (groupArg is IntegerLiteral) {
        final int? groupIndex = groupArg.value;
        if (groupIndex != null && groupIndex > 0) {
          return _CaptureAccess(
            (expression.target! as SimpleIdentifier).name,
            groupIndex,
          );
        }
      }
    }
    return null;
  }

  IfStatement? _findMatchingRegexGuard(
    MethodInvocation parseCall, {
    required String variableName,
  }) {
    final Statement? parseStatement = parseCall
        .thisOrAncestorOfType<Statement>();
    final Block? block = parseCall.thisOrAncestorOfType<Block>();
    if (parseStatement == null || block == null) return null;

    final int parseIndex = block.statements.indexOf(parseStatement);
    if (parseIndex <= 0) return null;

    for (int i = parseIndex - 1; i >= 0; i--) {
      final Statement candidate = block.statements[i];
      if (candidate is! IfStatement) continue;
      if (_isNegativeRegexGuardForVariable(
        candidate,
        variableName: variableName,
      )) {
        return candidate;
      }
    }
    return null;
  }

  bool _isNegativeRegexGuardForVariable(
    IfStatement statement, {
    required String variableName,
  }) {
    final Expression condition = statement.expression;
    if (condition is! PrefixExpression || condition.operator.lexeme != '!') {
      return false;
    }
    final Expression operand = _unwrapExpression(condition.operand);
    if (operand is! MethodInvocation || operand.methodName.name != 'hasMatch') {
      return false;
    }

    if (operand.argumentList.arguments.length != 1) return false;
    final Expression arg = _unwrapExpression(
      operand.argumentList.arguments.first.argumentExpression,
    );
    if (arg is! SimpleIdentifier || arg.name != variableName) return false;

    final Statement thenBranch = statement.thenStatement;
    if (thenBranch is ContinueStatement || thenBranch is ReturnStatement) {
      return true;
    }
    if (thenBranch is Block && thenBranch.statements.length == 1) {
      final Statement only = thenBranch.statements.first;
      return only is ContinueStatement || only is ReturnStatement;
    }
    return false;
  }

  String? _regexVariableNameFromGuard(IfStatement statement) {
    final Expression condition = statement.expression;
    if (condition is! PrefixExpression || condition.operator.lexeme != '!') {
      return null;
    }
    final Expression operand = _unwrapExpression(condition.operand);
    if (operand is! MethodInvocation || operand.methodName.name != 'hasMatch') {
      return null;
    }
    final Expression? target = operand.target;
    if (target is SimpleIdentifier) return target.name;
    return null;
  }

  /// Pattern of the RegExp whose `firstMatch` result is stored in [matchName].
  String? _firstMatchPattern(AstNode use, String matchName) {
    final Expression? initializer = _visibleInitializer(use, matchName);
    if (initializer is! MethodInvocation ||
        initializer.methodName.name != 'firstMatch') {
      return null;
    }
    // Either a named RegExp variable or inline `RegExp(r'...').firstMatch(x)`.
    // A name is looked up from the match's declaration, where it was used.
    final Expression? target = initializer.target;
    final NodeList<Argument>? args = _regExpArguments(
      target is SimpleIdentifier
          ? _visibleInitializer(initializer, target.name)
          : target,
    );
    return args == null ? null : _extractPatternFromRegExpArgs(args);
  }

  /// Arguments of a `RegExp(...)` expression. Without type resolution (the
  /// default scan) a call with no `new`/`const` parses as a method invocation,
  /// so both node shapes must be accepted.
  NodeList<Argument>? _regExpArguments(Expression? e) {
    if (e is InstanceCreationExpression &&
        e.constructorName.type.name.lexeme == 'RegExp') {
      return e.argumentList.arguments;
    }
    if (e is MethodInvocation &&
        e.target == null &&
        e.methodName.name == 'RegExp') {
      return e.argumentList.arguments;
    }
    return null;
  }

  /// Initializer of the local variable [name] in scope at [use], searching the
  /// enclosing block first and then outward. Returns null when any other
  /// binding hides the name (parameter, loop variable, catch parameter,
  /// pattern variable, local function; see [bindsNameAt]), or when an
  /// outer-block variable is reassignable (its initializer proves nothing
  /// about its value later).
  Expression? _visibleInitializer(AstNode use, String name) {
    AstNode child = use;
    bool isOuterBlock = false;
    for (AstNode? node = use.parent; node != null; node = node.parent) {
      // Shared binding list: the local `_bindsName` it replaces knew only
      // parameters and declared loop variables, so a catch parameter or an
      // if-case / switch pattern named like an outer `firstMatch` result
      // was read as that result and a parse of it went unreported.
      if (bindsNameAt(node, name)) return null;
      final NodeList<Statement>? statements = node is Block
          ? node.statements
          : node is SwitchMember
          ? node.statements
          : null;
      if (statements != null && child is Statement) {
        for (int i = statements.indexOf(child) - 1; i >= 0; i--) {
          final Statement candidate = statements[i];
          // `final (m, _) = ...;` or `void m() {}` hides an outer `m`, and
          // has no initializer that proves anything: unknown value.
          if (statementBindsName(candidate, name)) return null;
          if (candidate is! VariableDeclarationStatement) continue;
          final VariableDeclarationList list = candidate.variables;
          for (final VariableDeclaration declaration in list.variables) {
            if (declaration.name.lexeme != name) continue;
            if (isOuterBlock && !list.isFinal && !list.isConst) return null;
            return declaration.initializer;
          }
        }
        isOuterBlock = true;
      }
      child = node;
    }
    return null;
  }

  String? _extractPatternFromRegExpArgs(NodeList<Argument> args) {
    if (args.isEmpty) return null;
    final Expression first = _unwrapExpression(args.first.argumentExpression);
    if (first is! StringLiteral) return null;
    return first.stringValue;
  }

  String? _captureGroupPattern(String pattern, int groupIndex) {
    final List<String> groups = <String>[];
    final StringBuffer current = StringBuffer();
    bool inGroup = false;
    bool escaped = false;
    int depth = 0;

    for (int i = 0; i < pattern.length; i++) {
      final String ch = pattern[i];
      if (escaped) {
        if (inGroup) current.write(ch);
        escaped = false;
        continue;
      }
      if (ch == r'\') {
        if (inGroup) current.write(ch);
        escaped = true;
        continue;
      }

      if (ch == '(') {
        final bool isCapturing =
            i + 1 >= pattern.length ||
            pattern[i + 1] != '?' ||
            (i + 2 < pattern.length &&
                (pattern[i + 2] == '<' ||
                    pattern[i + 2] == '\'' ||
                    pattern[i + 2] == 'P'));
        if (isCapturing && depth == 0) {
          inGroup = true;
          current.clear();
        } else if (inGroup) {
          current.write(ch);
        }
        depth++;
        continue;
      }

      if (ch == ')') {
        if (depth == 0) continue;
        depth--;
        if (inGroup && depth == 0) {
          groups.add(current.toString());
          inGroup = false;
          continue;
        }
        if (inGroup) current.write(ch);
        continue;
      }

      if (inGroup) current.write(ch);
    }

    final int index = groupIndex - 1;
    if (index < 0 || index >= groups.length) return null;
    return groups[index];
  }

  /// Minimum length matched by [body] when it is a single run of `\d` that
  /// cannot be empty; null otherwise (`\d*`, `\d?`, `\d{0,n}` allow `''`).
  int? _digitRunMinLength(String body) {
    final RegExpMatch? match = RegExp(
      r'^\\d(?:\{(\d+)(?:,\d+)?\}|\+)?$',
    ).firstMatch(body.replaceAll(' ', ''));
    if (match == null) return null;
    // `\d` and `\d+` carry no explicit count: at least one digit.
    final int minLength = int.tryParse(match.group(1) ?? '1') ?? 0;
    return minLength > 0 ? minLength : null;
  }

  /// As [_digitRunMinLength], for a pattern that must cover the whole string:
  /// without both anchors, `hasMatch` accepts digits surrounded by anything.
  int? _wholeDigitPatternMinLength(String pattern) {
    if (!pattern.startsWith('^') || !pattern.endsWith(r'$')) return null;
    return _digitRunMinLength(pattern.substring(1, pattern.length - 1));
  }
}

/// Syntactic proof that [e] names a `const` declared in the same file. Returns
/// false for anything it cannot prove (imports, inherited members, shadowing),
/// so those calls are still reported.
bool _isDeclaredConstInFile(Expression e) {
  final CompilationUnit? unit = e.thisOrAncestorOfType<CompilationUnit>();
  if (unit == null) return false;

  if (e is SimpleIdentifier) {
    final _BindingCollector all = _BindingCollector(e.name);
    unit.accept(all);
    // A non-const binding in scope may be what the name actually refers to.
    if (all.others.any((AstNode n) => _canShadow(n, e))) return false;
    return all.constants.any((VariableDeclaration d) => _isVisibleFrom(d, e));
  }

  if (e is PrefixedIdentifier) {
    // `Type.name`: the prefix must not be a variable that hides the type.
    final _BindingCollector prefix = _BindingCollector(e.prefix.name);
    unit.accept(prefix);
    if (<AstNode>[
      ...prefix.others,
      ...prefix.constants,
    ].any((AstNode n) => _canShadow(n, e))) {
      return false;
    }
    final _BindingCollector all = _BindingCollector(e.identifier.name);
    unit.accept(all);
    return all.constants.any(
      (VariableDeclaration d) => _isStaticFieldOf(d, e.prefix.name),
    );
  }
  return false;
}

/// Whether [binding] could hide an outer name at [use]: it is declared inside
/// the same class member (or top-level function), or is a field or method of
/// the enclosing type. A parameter of a sibling method cannot.
bool _canShadow(AstNode binding, AstNode use) {
  final AstNode? type = use.thisOrAncestorOfType<CompilationUnitMember>();
  final AstNode? scope =
      use.thisOrAncestorMatching((AstNode n) => n is ClassMember) ?? type;
  if (binding.thisOrAncestorMatching((AstNode n) => identical(n, scope)) !=
      null) {
    return true;
  }
  final bool isTypeMember =
      binding is MethodDeclaration ||
      (binding is VariableDeclaration &&
          binding.parent?.parent is FieldDeclaration);
  return isTypeMember &&
      identical(binding.thisOrAncestorOfType<CompilationUnitMember>(), type);
}

/// Whether the unqualified name at [use] can resolve to [declaration].
bool _isVisibleFrom(VariableDeclaration declaration, AstNode use) {
  final AstNode? owner = declaration.parent?.parent;
  if (owner is TopLevelVariableDeclaration) return true;
  // A field is in scope only inside its own type; a local only in its block.
  final AstNode? scope = owner is FieldDeclaration
      ? owner.thisOrAncestorOfType<CompilationUnitMember>()
      : owner is VariableDeclarationStatement
      ? owner.parent
      : null;
  return scope != null &&
      use.thisOrAncestorMatching((AstNode n) => identical(n, scope)) != null;
}

/// Whether [declaration] is a static field of the type named [typeName].
bool _isStaticFieldOf(VariableDeclaration declaration, String typeName) {
  final AstNode? field = declaration.parent?.parent;
  if (field is! FieldDeclaration || !field.isStatic) return false;
  final CompilationUnitMember? type = field
      .thisOrAncestorOfType<CompilationUnitMember>();
  final String? name = type is ClassDeclaration
      ? type.nameToken.lexeme
      : type is MixinDeclaration
      ? type.name.lexeme
      : type is EnumDeclaration
      ? type.nameToken.lexeme
      : null;
  return name == typeName;
}

/// Collects every declaration that binds [name] below the visited node, split
/// into `const` variables and everything else.
class _BindingCollector extends GeneralizingAstVisitor<void> {
  _BindingCollector(this.name);

  final String name;
  final List<VariableDeclaration> constants = <VariableDeclaration>[];
  final List<AstNode> others = <AstNode>[];

  @override
  void visitNode(AstNode node) {
    if (node is VariableDeclaration && node.name.lexeme == name) {
      if (node.isConst) {
        constants.add(node);
      } else {
        others.add(node);
      }
    } else if ((node is FormalParameter && node.name?.lexeme == name) ||
        (node is DeclaredIdentifier && node.name.lexeme == name) ||
        (node is DeclaredVariablePattern && node.name.lexeme == name) ||
        (node is CatchClauseParameter && node.name.lexeme == name) ||
        (node is FunctionDeclaration && node.name.lexeme == name) ||
        (node is MethodDeclaration && node.name.lexeme == name)) {
      others.add(node);
    }
    super.visitNode(node);
  }
}

class _CaptureAccess {
  const _CaptureAccess(this.variableName, this.groupIndex);

  final String variableName;
  final int groupIndex;
}

/// Warns when Duration constructor can use cleaner units.
///
/// Since: v1.8.2 | Updated: v4.13.0 | Rule version: v2
///
/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Duration(seconds: 60) is clearer as Duration(minutes: 1).
/// This rule suggests using larger units when they divide evenly.
///
/// **BAD:**
/// ```dart
/// Duration(seconds: 60);
/// Duration(milliseconds: 1000);
/// Duration(minutes: 60);
/// ```
///
/// **GOOD:**
/// ```dart
/// Duration(minutes: 1);
/// Duration(seconds: 1);
/// Duration(hours: 1);
/// ```
class PreferDurationConstantsRule extends SaropaLintRule {
  PreferDurationConstantsRule() : super(code: _code);

  /// Stylistic preference only. No performance or correctness benefit.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  String get exampleBad => 'Duration(seconds: 60);';

  @override
  String get exampleGood => 'Duration(minutes: 1);';

  static const LintCode _code = LintCode(
    'prefer_duration_constants',
    '[prefer_duration_constants] Using named Duration constants instead of inline constructors is a naming convention. Both create identical Duration objects with no performance difference. Enable via the stylistic tier. {v2}',
    correctionMessage:
        'Replace with the equivalent larger time unit (e.g., Duration(seconds: 60) becomes Duration(minutes: 1)) for clarity.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Duration') return;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is! NamedArgument) continue;
        final String name = arg.name.lexeme;
        final Expression value = arg.argumentExpression;

        if (value is! IntegerLiteral) continue;
        final int intValue = value.value ?? 0;
        if (intValue <= 0) continue;

        // Check for conversions
        if (name == 'milliseconds' &&
            intValue >= 1000 &&
            intValue % 1000 == 0) {
          reporter.atNode(arg);
        } else if (name == 'seconds' && intValue >= 60 && intValue % 60 == 0) {
          reporter.atNode(arg);
        } else if (name == 'minutes' && intValue >= 60 && intValue % 60 == 0) {
          reporter.atNode(arg);
        } else if (name == 'hours' && intValue >= 24 && intValue % 24 == 0) {
          reporter.atNode(arg);
        }
      }
    });
  }
}

/// Warns when DateTime.now() is used in test files.
///
/// Since: v1.8.2 | Updated: v4.13.0 | Rule version: v2
///
/// Tests using DateTime.now() can be flaky and hard to debug.
/// Use a clock abstraction or fixed datetime values for predictable tests.
///
/// **BAD:**
/// ```dart
/// // In *_test.dart file:
/// test('checks expiry', () {
///   final now = DateTime.now(); // Flaky!
///   expect(isExpired(now), isFalse);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// // Use fixed datetime or clock package
/// test('checks expiry', () {
///   final fixedTime = DateTime(2024, 1, 15, 10, 30);
///   expect(isExpired(fixedTime), isFalse);
/// });
/// ```
class AvoidDatetimeNowInTestsRule extends SaropaLintRule {
  AvoidDatetimeNowInTestsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_datetime_now_in_tests',
    '[avoid_datetime_now_in_tests] DateTime.now() in tests produces non-deterministic values that vary between runs, causing flaky assertions that pass locally but fail in CI, making test failures impossible to reproduce reliably. {v2}',
    correctionMessage:
        'Use fixed DateTime values (e.g., DateTime(2024, 1, 15)) or inject a clock abstraction for deterministic, reproducible tests.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String filePath = context.filePath;
    if (!filePath.endsWith('_test.dart')) return;

    context.addMethodInvocation((MethodInvocation node) {
      // Check for DateTime.now()
      if (node.methodName.name != 'now') return;

      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'DateTime') return;

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// ROADMAP_NEXT: Phase 2 - JSON Serialization Rules
// =============================================================================

/// Warns when toJson methods return non-JSON-encodable types.
///
/// Since: v2.5.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: not_encodable_in_json, toJson_non_encodable, json_serialization_error
///
/// JSON only supports: String, num, bool, null, List, and `Map<String, dynamic>`.
/// Types like DateTime, Function, Widget, and custom classes without toJson
/// will cause runtime errors when jsonEncode is called.
///
/// **BAD:**
/// ```dart
/// Map<String, dynamic> toJson() {
///   return {
///     'date': DateTime.now(),        // DateTime not JSON-encodable!
///     'callback': myFunction,        // Function not JSON-encodable!
///     'widget': MyWidget(),          // Widget not JSON-encodable!
///     'user': User(name: 'John'),    // Custom class without toJson!
///   };
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Map<String, dynamic> toJson() {
///   return {
///     'date': DateTime.now().toIso8601String(),  // Serialize to string
///     'userId': user.id,                          // Use primitive value
///     'user': user.toJson(),                      // Call nested toJson
///   };
/// }
/// ```
///
/// **Quick fix available:** For DateTime, suggests `.toIso8601String()`.
class AvoidNotEncodableInToJsonRule extends SaropaLintRule {
  AvoidNotEncodableInToJsonRule() : super(code: _code);

  /// Non-encodable fields in toJson() cause runtime crashes during JSON encode.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.high;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_not_encodable_in_to_json',
    '[avoid_not_encodable_in_to_json] Value is not JSON-encodable and will cause runtime error. {v2}',
    correctionMessage:
        'Convert to JSON-safe type: use .toIso8601String() for DateTime, '
        '.toJson() for objects, or remove non-serializable values.',
    // SEV-01 (upgraded to ERROR): SDK non-encodable type with no toJson — a
    // deterministic runtime jsonEncode failure. Types that serialize are skipped.
    severity: DiagnosticSeverity.ERROR,
  );

  /// Types that are known to NOT be JSON-encodable.
  static const Set<String> _nonEncodableTypes = <String>{
    'DateTime',
    'Duration',
    'Function',
    'Symbol',
    'Type',
    'Uri', // Must use .toString()
    'BigInt',
    'Uint8List', // Must use base64 encoding
    'Int8List',
    'Uint16List',
    'Int16List',
    'Uint32List',
    'Int32List',
    'Float32List',
    'Float64List',
    // Flutter types
    'Widget',
    'BuildContext',
    'State',
    'Key',
    'GlobalKey',
    'Element',
    'RenderObject',
    // Common non-serializable types
    'File',
    'Directory',
    'Socket',
    'HttpClient',
    'StreamController',
    'StreamSubscription',
    'Timer',
    'Completer',
    'Future',
    'Stream',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Only check methods named toJson
      if (node.name.lexeme != 'toJson') return;

      // Check return type is Map<String, dynamic>
      final returnType = node.returnType?.toSource() ?? '';
      if (!returnType.contains('Map') || !returnType.contains('dynamic')) {
        return;
      }

      final body = node.body;
      // Check the body for non-encodable values
      if (body is BlockFunctionBody) {
        _checkBlockForNonEncodable(body.block, reporter);
      } else if (body is ExpressionFunctionBody) {
        _checkExpressionForNonEncodable(body.expression, reporter);
      }
    });
  }

  void _checkBlockForNonEncodable(
    Block block,
    SaropaDiagnosticReporter reporter,
  ) {
    for (final statement in block.statements) {
      if (statement is ReturnStatement) {
        final expression = statement.expression;
        if (expression != null) {
          _checkExpressionForNonEncodable(expression, reporter);
        }
      }
    }
  }

  void _checkExpressionForNonEncodable(
    Expression expression,
    SaropaDiagnosticReporter reporter,
  ) {
    // Check for SetOrMapLiteral (map literals)
    if (expression is SetOrMapLiteral) {
      for (final element in expression.elements) {
        if (element is MapLiteralEntry) {
          _checkMapEntryValue(element.value, reporter);
        }
      }
    }
  }

  void _checkMapEntryValue(
    Expression value,
    SaropaDiagnosticReporter reporter,
  ) {
    // Check the static type if available
    final type = value.staticType;
    if (type != null) {
      final typeName = type.element?.name ?? '';
      final typeStr = type.getDisplayString();

      // A value whose type declares a toJson() serializes correctly regardless
      // of its type name. `_nonEncodableTypes` matches by SIMPLE NAME, so a
      // user-defined class that happens to be called File, Key, State, Element,
      // Type, Socket, Stream, etc. (all in the set) would be mis-flagged even
      // though it is JSON-ready. jsonEncode honors a toJson() on the value, so
      // its presence makes this a definite false positive. Skipping here keeps
      // the rule safe to raise to ERROR — SDK types in the set (DateTime, Uri,
      // BigInt, the typed lists, Widget, ...) genuinely have no toJson() and
      // still flag.
      if (_hasToJson(type)) return;

      // Check for known non-encodable types
      if (_nonEncodableTypes.contains(typeName)) {
        reporter.atNode(value);
        return;
      }

      // Check for Function types
      if (typeStr.contains('Function') || typeStr.contains('=>')) {
        reporter.atNode(value);
        return;
      }
    }

    // Check for direct DateTime.now() calls
    if (value is MethodInvocation) {
      final target = value.target;
      if (target is SimpleIdentifier && target.name == 'DateTime') {
        reporter.atNode(value);
        return;
      }
    }

    // Check for constructor calls creating non-encodable types
    if (value is InstanceCreationExpression) {
      final typeName = value.constructorName.type.name.lexeme;
      if (_nonEncodableTypes.contains(typeName)) {
        reporter.atNode(value);
        return;
      }
    }

    // Check for simple identifiers that are DateTime, Function, etc.
    if (value is SimpleIdentifier) {
      final type = value.staticType;
      if (type != null) {
        final typeName = type.element?.name ?? '';
        if (_nonEncodableTypes.contains(typeName)) {
          reporter.atNode(value);
        }
      }
    }

    // Recursively check nested map literals
    if (value is SetOrMapLiteral) {
      for (final element in value.elements) {
        if (element is MapLiteralEntry) {
          _checkMapEntryValue(element.value, reporter);
        }
      }
    }

    // Check list literals for non-encodable elements
    if (value is ListLiteral) {
      for (final element in value.elements) {
        if (element is Expression) {
          _checkMapEntryValue(element, reporter);
        }
      }
    }
  }

  /// True when [type] declares or inherits a `toJson` method, meaning the value
  /// serializes correctly even if its simple name collides with an entry in
  /// [_nonEncodableTypes]. Checks the type's own members and all supertypes so
  /// an inherited `toJson` on a base class is honored. SDK types in the set have
  /// no `toJson`, so they are unaffected.
  bool _hasToJson(DartType type) {
    if (type is! InterfaceType) return false;

    bool declaresToJson(InterfaceElement element) =>
        element.methods.any((MethodElement m) => m.name == 'toJson') ||
        element.getters.any((GetterElement g) => g.name == 'toJson');

    if (declaresToJson(type.element)) return true;
    for (final InterfaceType supertype in type.allSupertypes) {
      // Object is a supertype of everything and never has toJson; the loop
      // simply finds it nowhere and falls through to false for plain SDK types.
      if (declaresToJson(supertype.element)) return true;
    }
    return false;
  }
}

/// Quick fix: Converts DateTime to .toIso8601String().

// =============================================================================
// v4.1.6 Rules - API Response & Date Handling
// =============================================================================

/// Warns when DateTime.parse is used with server dates without format spec.
///
/// Since: v4.1.6 | Updated: v4.13.0 | Rule version: v2
///
/// DateTime.parse assumes ISO 8601 format but servers often return custom
/// formats. Using parse() without understanding the format causes crashes.
///
/// **BAD:**
/// ```dart
/// final date = DateTime.parse(json['created_at']); // May crash!
/// ```
///
/// **GOOD:**
/// ```dart
/// final date = DateFormat('yyyy-MM-dd HH:mm:ss').parse(json['created_at']);
/// // Or use tryParse for safety:
/// final date = DateTime.tryParse(json['created_at']);
/// ```
class RequireDateFormatSpecificationRule extends SaropaLintRule {
  RequireDateFormatSpecificationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseDateTimeTryParseFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'require_date_format_specification',
    '[require_date_format_specification] DateTime.parse may fail on server dates due to format mismatches. Unspecified formats can cause runtime errors, silent failures, and broken data flows. This is a common source of bugs in internationalized and backend-driven apps. {v2}',
    correctionMessage:
        'Use DateTime.tryParse() for safety or DateFormat for specific formats. Always specify expected formats and add tests for edge cases. Document date format logic for maintainability.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for DateTime.parse()
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'DateTime') return;
      if (node.methodName.name != 'parse') return;

      // Check if the argument is from JSON or a variable (not a literal)
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Argument firstArg = args.first;
      // If it's a string literal, it's probably fine (developer knows the format)
      if (firstArg is StringLiteral) return;

      reporter.atNode(node);
    });
  }
}

/// Warns when non-ISO 8601 date formats are used for serialization.
///
/// Since: v4.1.6 | Updated: v4.13.0 | Rule version: v2
///
/// ISO 8601 is the standard for date interchange. Custom formats cause
/// parsing issues across different locales and systems.
///
/// **BAD:**
/// ```dart
/// DateFormat('MM/dd/yyyy').format(date); // US-specific
/// DateFormat('dd.MM.yyyy').format(date); // European
/// ```
///
/// **GOOD:**
/// ```dart
/// date.toIso8601String(); // Standard: 2024-01-15T10:30:00.000Z
/// DateFormat('yyyy-MM-dd').format(date); // ISO date only
/// ```
class PreferIso8601DatesRule extends SaropaLintRule {
  PreferIso8601DatesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_iso8601_dates',
    '[prefer_iso8601_dates] Locale-specific date format detected instead of ISO 8601. Non-standard date formats break cross-system interoperability and can cause parsing failures or timezone-related data corruption. {v2}',
    correctionMessage:
        'Use toIso8601String() or yyyy-MM-dd format for interoperability. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  // Non-ISO formats that are locale-specific
  static final RegExp _nonIsoPattern = RegExp(
    r'^(MM[/.-]dd|dd[/.-]MM|M[/.-]d|d[/.-]M)',
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String constructorName = node.constructorName.type.name.lexeme;
      if (constructorName != 'DateFormat') return;

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Argument firstArg = args.first;
      if (firstArg is! StringLiteral) return;

      final String? format = firstArg.stringValue;
      if (format == null) return;

      if (_nonIsoPattern.hasMatch(format)) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when JSON fields are accessed without null checks.
///
/// Since: v4.1.6 | Updated: v4.13.0 | Rule version: v2
///
/// Optional JSON fields may be missing. Accessing them directly
/// causes null pointer exceptions.
///
/// **BAD:**
/// ```dart
/// final name = json['user']['name']; // Crashes if user is null!
/// final age = json['age'] as int;    // Crashes if age is null!
/// ```
///
/// **GOOD:**
/// ```dart
/// final name = json['user']?['name'];
/// final age = json['age'] as int?;
/// final age = json['age'] ?? 0;
/// ```
class AvoidOptionalFieldCrashRule extends SaropaLintRule {
  AvoidOptionalFieldCrashRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddNullAwareAccessFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_optional_field_crash',
    '[avoid_optional_field_crash] JSON field accessed with direct bracket notation on a Map that may contain null values. When the API response omits an optional field, this direct access throws a runtime exception that crashes the app. Defensive null-aware access with ?[] prevents unexpected null pointer errors and provides graceful handling of incomplete or malformed JSON responses. {v2}',
    correctionMessage:
        'Use the null-aware bracket operator ?[] for optional field access, and provide a fallback default value with the ?? operator to handle missing JSON fields safely.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIndexExpression((IndexExpression node) {
      // Check for chained index access: json['x']['y']
      final Expression? target = node.target;
      if (target is! IndexExpression) return;

      // If already using null-aware (?[]), skip
      if (node.question != null) return;
      if (target.question != null) return;

      // Check if this looks like JSON access
      if (_looksLikeJsonAccess(target)) {
        reporter.atNode(node);
      }
    });
  }

  bool _looksLikeJsonAccess(IndexExpression expr) {
    // Check if the index is a string literal (common for JSON)
    final Expression index = expr.index;
    if (index is! StringLiteral) return false;

    // Check variable names that suggest JSON
    final Expression? target = expr.target;
    if (target is SimpleIdentifier) {
      final String name = target.name.toLowerCase();
      return name.contains('json') ||
          name.contains('data') ||
          name.contains('response') ||
          name.contains('map') ||
          name.contains('result');
    }

    return target != null; // Conservative: flag nested string access
  }
}

/// Warns when manual JSON key mapping is used instead of @JsonKey.
///
/// Since: v4.1.6 | Updated: v4.13.0 | Rule version: v2
///
/// Manual key mapping in fromJson is error-prone and verbose.
/// Use @JsonKey annotation with json_serializable for clarity.
///
/// **BAD:**
/// ```dart
/// factory User.fromJson(Map<String, dynamic> json) => User(
///   userName: json['user_name'],  // Manual mapping
///   emailAddress: json['email'],   // Different name
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// @JsonSerializable()
/// class User {
///   @JsonKey(name: 'user_name')
///   final String userName;
///
///   @JsonKey(name: 'email')
///   final String emailAddress;
/// }
/// ```
class PreferExplicitJsonKeysRule extends SaropaLintRule {
  PreferExplicitJsonKeysRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_explicit_json_keys',
    '[prefer_explicit_json_keys] Use @JsonKey for field name mapping. Manual key mapping in fromJson is error-prone and verbose. Use @JsonKey annotation with json_serializable for clarity. {v2}',
    correctionMessage:
        'Use json_serializable with @JsonKey annotation for cleaner mapping. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addConstructorDeclaration((ConstructorDeclaration node) {
      // Only check factory fromJson constructors
      if (node.factoryKeyword == null) return;
      if (node.name?.lexeme != 'fromJson') return;

      // Check for manual key mapping pattern
      final FunctionBody body = node.body;
      if (body is! ExpressionFunctionBody) return;

      final Expression expr = body.expression;
      if (expr is! InstanceCreationExpression) return;

      // Count manual mappings (json['key'] patterns)
      int manualMappings = 0;
      for (final Argument arg in expr.argumentList.arguments) {
        if (_isManualJsonAccess(arg.argumentExpression)) {
          manualMappings++;
        }
      }

      // If there are multiple manual mappings, suggest @JsonKey
      if (manualMappings >= 3) {
        reporter.atNode(node);
      }
    });
  }

  bool _isManualJsonAccess(Argument expr) {
    if (expr is NamedArgument) {
      return _isManualJsonAccess(expr.argumentExpression);
    }
    if (expr is IndexExpression) {
      final Expression? target = expr.target;
      if (target is SimpleIdentifier && target.name == 'json') {
        return true;
      }
    }
    return false;
  }
}

// =============================================================================
// require_json_schema_validation
// =============================================================================

/// Warns when JSON API responses are used without schema validation.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: validate_json_schema, api_response_validation
///
/// API responses should be validated against a schema before use. Malformed
/// or unexpected data can crash the app or cause security issues.
///
/// **BAD:**
/// ```dart
/// final response = await http.get(Uri.parse('https://api.example.com/user'));
/// final json = jsonDecode(response.body);
/// final user = User(
///   name: json['name'],      // What if null?
///   email: json['email'],    // What if missing?
///   age: json['age'],        // What if string instead of int?
/// );
/// ```
///
/// **GOOD:**
/// ```dart
/// final response = await http.get(Uri.parse('https://api.example.com/user'));
/// final json = jsonDecode(response.body);
///
/// // Option 1: Use json_serializable with error handling
/// try {
///   final user = User.fromJson(json);
/// } on TypeError catch (e) {
///   handleInvalidResponse(e);
/// }
///
/// // Option 2: Validate required fields
/// if (!_validateUserResponse(json)) {
///   throw ApiException('Invalid user response');
/// }
/// final user = User.fromJson(json);
/// ```
class RequireJsonSchemaValidationRule extends SaropaLintRule {
  RequireJsonSchemaValidationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_json_schema_validation',
    '[require_json_schema_validation] JSON API response used without '
        'validation. Malformed data may crash the app or cause unexpected behavior. {v2}',
    correctionMessage:
        'Validate JSON structure with fromJson in try-catch, or check required fields.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      // Check for jsonDecode
      if (node.methodName.name != 'jsonDecode' &&
          node.methodName.name != 'json.decode') {
        return;
      }

      // Check if there's validation nearby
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

      if (RegExp(r'\btry\b').hasMatch(bodySource) ||
          RegExp(r'\bfromJson\b').hasMatch(bodySource) ||
          RegExp(r'\bvalidate\b').hasMatch(bodySource) ||
          RegExp(r'\bcontainsKey\b').hasMatch(bodySource) ||
          RegExp(r'\bis Map\b').hasMatch(bodySource) ||
          RegExp(r'\bis List\b').hasMatch(bodySource) ||
          RegExp(r'\?\s*\[').hasMatch(bodySource) ||
          RegExp(r'\?\?').hasMatch(bodySource)) {
        return;
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// prefer_json_serializable
// =============================================================================

/// Warns when data classes have manual JSON serialization.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: use_json_serializable, json_codegen
///
/// Manual JSON parsing is error-prone and tedious. Use json_serializable
/// or freezed for type-safe, maintainable serialization.
///
/// **BAD:**
/// ```dart
/// class User {
///   final String name;
///   final int age;
///   final DateTime? createdAt;
///
///   User({required this.name, required this.age, this.createdAt});
///
///   factory User.fromJson(Map<String, dynamic> json) {
///     return User(
///       name: json['name'] as String,
///       age: json['age'] as int,
///       createdAt: json['created_at'] != null
///           ? DateTime.parse(json['created_at'] as String)
///           : null,
///     );
///   }
///
///   Map<String, dynamic> toJson() => {
///     'name': name,
///     'age': age,
///     'created_at': createdAt?.toIso8601String(),
///   };
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// @JsonSerializable()
/// class User {
///   final String name;
///   final int age;
///   @JsonKey(name: 'created_at')
///   final DateTime? createdAt;
///
///   User({required this.name, required this.age, this.createdAt});
///
///   factory User.fromJson(Map<String, dynamic> json) => _$UserFromJson(json);
///   Map<String, dynamic> toJson() => _$UserToJson(this);
/// }
/// ```
class PreferJsonSerializableRule extends SaropaLintRule {
  PreferJsonSerializableRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_json_serializable',
    '[prefer_json_serializable] Data class with manual JSON serialization. '
        'Manual parsing is error-prone and hard to maintain. {v2}',
    correctionMessage:
        'Use @JsonSerializable() or @freezed for type-safe serialization.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Check if class has both fromJson factory and toJson method
      bool hasManualFromJson = false;
      bool hasManualToJson = false;
      bool hasCodegenAnnotation = false;

      // Check for annotations
      for (final annotation in node.metadata) {
        final name = annotation.name.name;
        if (name == 'JsonSerializable' ||
            name == 'freezed' ||
            name == 'Freezed') {
          hasCodegenAnnotation = true;
          break;
        }
      }

      if (hasCodegenAnnotation) return;

      // Check members
      for (final ClassMember member in node.bodyMembers) {
        if (member is ConstructorDeclaration) {
          if (member.factoryKeyword != null &&
              member.name?.lexeme == 'fromJson') {
            // Check if it's manual (not calling _$ClassName...)
            final String bodySource = member.body.toSource();
            if (!RegExp(r'_\$').hasMatch(bodySource) &&
                (RegExp(r"json\s*\['").hasMatch(bodySource) ||
                    RegExp(r'json\s*\["').hasMatch(bodySource))) {
              hasManualFromJson = true;
            }
          }
        }
        if (member is MethodDeclaration && member.name.lexeme == 'toJson') {
          final String bodySource = member.body.toSource();
          if (!RegExp(r'_\$').hasMatch(bodySource)) {
            hasManualToJson = true;
          }
        }
      }

      // Warn if has manual serialization
      if (hasManualFromJson && hasManualToJson) {
        reporter.atToken(node.nameToken, code);
      }
    });
  }
}

// =============================================================================
// require_timezone_display
// =============================================================================

/// Warns when DateFormat is used without timezone patterns for display.
///
/// Since: v4.14.0 | Rule version: v1
///
/// `[HEURISTIC]` - Detects DateFormat constructors that include time patterns
/// (H, h, m, s) but lack timezone indicators (z, Z, v, O, x, X).
///
/// Displaying times without timezone context causes user confusion when times
/// are interpreted in the wrong timezone.
///
/// **BAD:**
/// ```dart
/// final fmt = DateFormat('yyyy-MM-dd HH:mm'); // No timezone!
/// ```
///
/// **GOOD:**
/// ```dart
/// final fmt = DateFormat('yyyy-MM-dd HH:mm z');
/// ```
///
/// GitHub: https://github.com/saropa/saropa_lints/issues/22
class RequireTimezoneDisplayRule extends SaropaLintRule {
  RequireTimezoneDisplayRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_timezone_display',
    '[require_timezone_display] DateFormat includes time components but no '
        'timezone indicator. Users may misinterpret displayed times when the '
        'timezone is ambiguous, leading to missed appointments, incorrect '
        'scheduling, and poor user experience across time zones. {v1}',
    correctionMessage:
        'Add a timezone pattern (z, Z, v, O, x, or X) to the format string, '
        'or append the timezone abbreviation separately.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Time patterns that indicate a timezone-variant time is being formatted.
  ///
  /// Deliberately excludes a lone `s` (seconds): timezone offsets are always
  /// whole-minute or coarser (e.g. +05:30, +05:45, +12:45), so the seconds
  /// field is identical in every zone. A seconds-only format cannot be misread
  /// across zones, so requiring a timezone indicator on it is a false positive.
  /// Hours (`H`/`h`) and minutes (`m`) ARE timezone-variant, so they still gate.
  static final RegExp _timePattern = RegExp(r'[Hhm]');

  /// Timezone patterns that indicate timezone is included.
  static final RegExp _timezonePattern = RegExp(r'[zZvOxX]');

  /// Named constructors that produce time-only formats without timezone.
  /// These are ICU DateFormat factory constructors from the intl package.
  static const Set<String> _timeOnlyConstructors = <String>{
    'Hm',
    'Hms',
    'j',
    'jm',
    'jms',
    'jmv',
    'jmz',
    'jv',
    'jz',
  };

  /// Named constructors that include timezone (safe to skip).
  static const Set<String> _timeWithTzConstructors = <String>{
    'jmv',
    'jmz',
    'jv',
    'jz',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'DateFormat') return;

      // Skip when the DateFormat is built only to read its `.pattern` string
      // (the locale-hour-detection idiom: `DateFormat.jm(l).pattern`). Nothing
      // is rendered, so the rule's premise ("a displayed time misleads users")
      // is structurally impossible and reporting here is a false positive.
      if (_isPatternIntrospection(node)) return;

      // Skip `DateFormat.jm(l).format(local)`: a time of day shown on the
      // user's own device needs no zone suffix. Still reported when the
      // formatted value is visibly UTC (`.toUtc()`, `DateTime.utc`, `isUtc`)
      // and when the formatter is stored/returned without an immediate format.
      if (_isFormatOfLocalValue(node)) return;

      final String? namedCtor = node.constructorName.name?.name;

      // Check named constructors (e.g., DateFormat.Hm())
      if (namedCtor != null) {
        if (_timeOnlyConstructors.contains(namedCtor) &&
            !_timeWithTzConstructors.contains(namedCtor)) {
          reporter.atNode(node);
        }
        return;
      }

      // Check format string in default constructor
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Argument firstArg = args.first;
      String? formatString;
      if (firstArg is SimpleStringLiteral) {
        formatString = firstArg.value;
      } else if (firstArg is NamedArgument) {
        if (firstArg.argumentExpression case SimpleStringLiteral s) {
          formatString = s.value;
        }
      }

      if (formatString == null) return;

      if (_timePattern.hasMatch(formatString) &&
          !_timezonePattern.hasMatch(formatString)) {
        reporter.atNode(node);
      }
    });
  }

  /// True when the `DateFormat` is immediately applied via `.format(value)`
  /// and `value` shows no sign of being UTC.
  static bool _isFormatOfLocalValue(InstanceCreationExpression node) {
    final AstNode? parent = node.parent;
    if (parent is! MethodInvocation ||
        parent.target != node ||
        parent.methodName.name != 'format') {
      return false;
    }
    final String arg = parent.argumentList.toSource().toLowerCase();
    return !arg.contains('utc');
  }

  /// True when the constructed `DateFormat`'s immediate consumer is its
  /// `.pattern` getter, e.g. `DateFormat.jm(locale).pattern`. The result is a
  /// `String?` read for introspection (locale-hour detection), never rendered,
  /// so no displayed time can mislead a user. A conservative immediate-parent
  /// check covers the common idiom without full data-flow analysis.
  static bool _isPatternIntrospection(InstanceCreationExpression node) {
    final AstNode? parent = node.parent;
    return parent is PropertyAccess &&
        parent.target == node &&
        parent.propertyName.name == 'pattern';
  }
}

// =============================================================================
// prefer_correct_json_casts
// =============================================================================

/// Prefer proper type casts when working with JSON (null-safe).
///
/// **Bad:**
/// ```dart
/// final name = (json['name']) as String;
/// ```
///
/// **Good:**
/// ```dart
/// final name = json['name'] as String?;
/// final name = json['name'] != null ? json['name'] as String : null;
/// ```
class PreferCorrectJsonCastsRule extends SaropaLintRule {
  PreferCorrectJsonCastsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_correct_json_casts',
    '[prefer_correct_json_casts] JSON map access cast to non-nullable type '
        'can throw at runtime if the key is missing or null. Use nullable '
        'casts or null checks.',
    correctionMessage:
        'Use "as String?" or check for null before casting to non-nullable.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAsExpression((AsExpression node) {
      final Expression operand = node.expression;
      if (operand is! IndexExpression) return;
      final String typeStr = node.type.toSource();
      if (typeStr.endsWith('?')) return;
      if (typeStr == 'dynamic' || typeStr == 'Object') return;
      reporter.atNode(node, code);
    });
  }
}

// =============================================================================
// prefer_json_codegen
// =============================================================================

/// Suggests json_serializable or freezed for JSON serialization.
///
/// Hand-written fromJson/toJson is error-prone. Use code generation.
///
/// **Bad:** Class with manual fromJson factory and toJson method.
///
/// **Good:** @JsonSerializable() or @freezed with generated serialization.
class PreferJsonCodegenRule extends SaropaLintRule {
  PreferJsonCodegenRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_json_codegen',
    '[prefer_json_codegen] Manual fromJson/toJson is error-prone. '
        'Use json_serializable or freezed for code-generated serialization.',
    correctionMessage:
        'Add @JsonSerializable() or use @freezed and run build_runner.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      bool hasManualFromJson = false;
      bool hasManualToJson = false;
      bool hasCodegen = false;

      for (final annotation in node.metadata) {
        final String name = annotation.name.name;
        if (name == 'JsonSerializable' ||
            name == 'freezed' ||
            name == 'Freezed') {
          hasCodegen = true;
          break;
        }
      }
      if (hasCodegen) return;

      for (final ClassMember member in node.bodyMembers) {
        if (member is ConstructorDeclaration &&
            member.factoryKeyword != null &&
            member.name?.lexeme == 'fromJson') {
          final String body = member.body.toSource();
          if (!RegExp(r'_\$').hasMatch(body) &&
              (RegExp(r"json\s*\['").hasMatch(body) ||
                  RegExp(r'json\s*\["').hasMatch(body))) {
            hasManualFromJson = true;
          }
        }
        if (member is MethodDeclaration && member.name.lexeme == 'toJson') {
          final String body = member.body.toSource();
          if (!RegExp(r'_\$').hasMatch(body)) hasManualToJson = true;
        }
      }

      if (hasManualFromJson && hasManualToJson) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// avoid_datetime_constructor
// =============================================================================

/// Warns when the `DateTime()` or `DateTime.utc()` constructor is used directly.
///
/// Since: v14.3.14 | Updated: v17.14.0 | Rule version: v3
///
/// The `DateTime` constructor silently rolls over out-of-range values:
/// `DateTime(2026, 13, 1)` produces `2027-01-01` with no error. This makes
/// it impossible to detect invalid date components at the call site.
/// `DateTime.parse()` throws on invalid input and `DateTime.tryParse()`
/// returns null, making them safer alternatives.
///
/// **BAD:**
/// ```dart
/// final date = DateTime(year, month, day);
/// final utc = DateTime.utc(year, month, day);
/// ```
///
/// **GOOD:**
/// ```dart
/// final date = DateTime.tryParse('$year-$month-$day');
/// final date = DateTime.parse(iso8601String);
/// ```
///
/// Not reported when no component can silently roll over: in-range literals
/// and consts, fields of a valid `DateTime`, range-checked values, a varying
/// year with a fixed month and day, and `DateTime(y, m + 1, 0).day`.
///
/// **Quick fix available:** Replace with DateTime.tryParse().
class AvoidDateTimeConstructorRule extends SaropaLintRule {
  AvoidDateTimeConstructorRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.trivial;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String> get requiredPatterns => const {'DateTime'};

  @override
  List<String> get relatedRules => const [
    'avoid_datetime_constructor_unvalidated',
    'avoid_datetime_parse_unvalidated',
    'avoid_datetime_now_in_tests',
  ];

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    // DateUtils.dateOnly() fix takes priority for the strip-time idiom.
    ({required CorrectionProducerContext context}) =>
        ReplaceDateOnlyFix(context: context),
    ({required CorrectionProducerContext context}) =>
        ReplaceDateTimeConstructorFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_datetime_constructor',
    '[avoid_datetime_constructor] The DateTime constructor silently rolls '
        'over out-of-range values — DateTime(2026, 13, 1) quietly produces '
        '2027-01-01 with no error, warning, or exception. Code that builds '
        'dates from variables (user input, API responses, computed fields) '
        'has no way to detect invalid components after construction. '
        'Calls whose components cannot roll over (in-range constants, '
        'fields of a valid DateTime, range-checked values) are allowed. '
        'Use DateTime.tryParse() or DateTime.parse() for validated date '
        'creation. {v3}',
    correctionMessage:
        'Use DateTime.tryParse() (returns null on invalid input) or '
        'DateTime.parse() (throws FormatException). For component-based '
        'construction, validate ranges before calling the constructor.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ConstructorName constructorName = node.constructorName;
      final String typeName = constructorName.type.name.lexeme;
      if (typeName != 'DateTime') return;

      final String? namedConstructor = constructorName.name?.name;
      if (namedConstructor != null && namedConstructor != 'utc') return;

      // Suppress when no component can silently roll over (constants,
      // valid-DateTime fields, range-checked values, days-in-month idiom).
      if (hasSafeComponents(node)) return;

      // Suppress when the result is stored in a local and a later `if` in
      // the same block compares its components back to the inputs.
      if (isRoundTripValidated(node)) return;

      reporter.atNode(node);
    });
  }

  /// True when [node] initializes a local variable and a following `if` in
  /// the same block reads that local's `month` or `day` in its condition and
  /// exits (return / throw / continue / break) when the check fails. That is
  /// the round-trip validation (`date.month != month || date.day != day`)
  /// the correction message recommends.
  static bool isRoundTripValidated(InstanceCreationExpression node) {
    // Only `final d = DateTime(...);` inside a block qualifies: any other
    // shape (argument, return, field initializer) leaves no local to check.
    final AstNode? decl = node.parent;
    if (decl is! VariableDeclaration) return false;
    final AstNode? stmt = decl.parent?.parent;
    if (stmt is! VariableDeclarationStatement) return false;
    final AstNode? block = stmt.parent;
    if (block is! Block) return false;
    final String name = decl.name.lexeme;

    for (final Statement next in block.statements) {
      // Checks written before the declaration cannot validate it.
      if (next.offset <= stmt.offset) continue;
      // The `if` must exit on failure; a check that only logs still lets the
      // rolled-over date through.
      if (next is! IfStatement || !_exits(next.thenStatement)) continue;
      final String cond = next.expression.toSource();
      if (cond.contains('$name.month') || cond.contains('$name.day')) {
        return true;
      }
    }
    return false;
  }

  /// True when [s] always leaves the surrounding flow (return, throw,
  /// rethrow, break, continue), so code after it only runs when the `if`
  /// holding it was not taken.
  static bool _exits(Statement s) =>
      s is ReturnStatement ||
      s is BreakStatement ||
      s is ContinueStatement ||
      (s is ExpressionStatement &&
          (s.expression is ThrowExpression ||
              s.expression is RethrowExpression)) ||
      (s is Block && s.statements.isNotEmpty && _exits(s.statements.last));

  /// True when no argument of [node] can make the constructor silently
  /// produce a different date than the one written. Shared by both
  /// `avoid_datetime_constructor` rules so they agree on what is safe.
  static bool hasSafeComponents(InstanceCreationExpression node) {
    final NodeList<Argument> args = node.argumentList.arguments;

    // All-constant calls keep their older, calendar-unaware day bound (31).
    if (allLiteralsInRange(args)) return true;

    // Named arguments are not part of the DateTime signature; cannot judge.
    if (args.isEmpty || args.any((a) => a is NamedArgument)) return false;
    if (_isDaysInMonthIdiom(node)) return true;

    final List<Expression> values = [
      for (final Argument a in args) a.argumentExpression,
    ];

    // The year never rolls over, but a `dynamic` value is unknowable.
    if (values[0].staticType?.isDartCoreInt != true) return false;
    // Year only: month and day default to 1.
    if (values.length == 1) return true;

    final Expression? day = values.length > 2 ? values[2] : null;
    final String? dayReceiver = day == null ? null : _dayReceiver(day);

    // A day taken from a DateTime is only valid next to that DateTime's own
    // month. Time arguments stay unrestricted, as day arithmetic on a valid
    // date is deliberate calendar math.
    if (dayReceiver != null) {
      return _isOwnYearMonth(values[0], values[1], dayReceiver);
    }

    if (!_isSafeMonthAndDay(values[1], day, node)) return false;

    // Hour, minute, second, millisecond, microsecond.
    for (int i = 3; i < values.length; i++) {
      if (!_isSafeTimePart(values[i], i, node)) return false;
    }
    return true;
  }

  /// `DateTime(y, m + 1, 0).day`: day 0 is the computation (last day of the
  /// previous month) and only `.day` is read, so no wrong date escapes.
  static bool _isDaysInMonthIdiom(InstanceCreationExpression node) {
    final NodeList<Argument> args = node.argumentList.arguments;
    // Time arguments could shift the result onto another day.
    if (args.length != 3) return false;
    if (_constInt(args[2].argumentExpression) != 0) return false;

    AstNode? parent = node.parent;
    while (parent is ParenthesizedExpression) {
      parent = parent.parent;
    }
    return parent is PropertyAccess && parent.propertyName.name == 'day';
  }

  /// The receiver of a day argument shaped `x.day`, `x.day + n`,
  /// `n + x.day` or `x.day - n` (any int `n`), else null.
  static String? _dayReceiver(Expression day) {
    final String? direct = _dateTimeFieldReceiver(day, 'day');
    if (direct != null || day is! BinaryExpression) return direct;

    final String op = day.operator.lexeme;
    if (op != '+' && op != '-') return null;
    final Expression left = day.leftOperand;
    final Expression right = day.rightOperand;

    final String? fromLeft = _dateTimeFieldReceiver(left, 'day');
    if (fromLeft != null && right.staticType?.isDartCoreInt == true) {
      return fromLeft;
    }
    // `n - x.day` is not an offset from the date, so only `+` is mirrored.
    if (op == '+' && left.staticType?.isDartCoreInt == true) {
      return _dateTimeFieldReceiver(right, 'day');
    }
    return null;
  }

  /// True when [month] is `receiver.month` and [year] is `receiver.year` or a
  /// constant leap year. Any other year is rejected: Feb 29 carried into a
  /// non-leap year silently becomes Mar 1.
  static bool _isOwnYearMonth(
    Expression year,
    Expression month,
    String receiver,
  ) {
    // The month must come from the same DateTime as the day, otherwise the
    // day may not exist in that month.
    if (_dateTimeFieldReceiver(month, 'month') != receiver) return false;
    // Same DateTime's year: its Feb 29 stays in a leap year.
    if (_dateTimeFieldReceiver(year, 'year') == receiver) return true;

    // A constant year is safe only if leap (Gregorian rule), so Feb 29 exists.
    final int? y = _constInt(year);
    return y != null && y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
  }

  /// True when [month] stays meaningful and [day] (null means omitted, which
  /// defaults to 1) exists in every month that [month] can name. A day that
  /// comes from a DateTime is handled by the caller, not here.
  static bool _isSafeMonthAndDay(
    Expression month,
    Expression? day,
    InstanceCreationExpression use,
  ) {
    final int maxDay;
    final int? constMonth = _constInt(month);
    if (constMonth != null) {
      // Month 0 or 13 rolls into the neighboring year: always a surprise.
      if (constMonth < 1 || constMonth > 12) return false;
      // Non-leap lengths: Feb 29 with a varying year can roll over.
      const List<int> lengths = [
        31,
        28,
        31,
        30,
        31,
        30,
        31,
        31,
        30,
        31,
        30,
        31,
      ];
      maxDay = lengths[constMonth - 1];
    } else {
      // The month is only known at run time: 28 days exist in all of them.
      maxDay = 28;
      if (!_isValidMonthSource(month, use) && !_isMonthOffset(month, use)) {
        return false;
      }
    }

    // Omitted day defaults to 1, which exists in every month.
    if (day == null) return true;
    // A constant day must fit the shortest month the month argument can name.
    final int? constDay = _constInt(day);
    if (constDay != null) return constDay >= 1 && constDay <= maxDay;
    // A runtime day is safe only when an exiting `if` bounded it already.
    return _isRangeGuarded(day, 1, maxDay, use);
  }

  /// A non-constant month known to be in 1..12: a DateTime's `.month`, or a
  /// value range-checked before the call.
  static bool _isValidMonthSource(
    Expression month,
    InstanceCreationExpression use,
  ) =>
      _dateTimeFieldReceiver(month, 'month') != null ||
      _isRangeGuarded(month, 1, 12, use);

  /// `validMonth + k` / `validMonth - k` with a constant `k`. The overflow
  /// moves to a neighboring year as intended; the caller limits the day to 28
  /// so `Jan 31 + 1 month` style rollover stays reported.
  static bool _isMonthOffset(Expression month, InstanceCreationExpression use) {
    if (month is! BinaryExpression) return false;
    final String op = month.operator.lexeme;
    if (op != '+' && op != '-') return false;
    final Expression left = month.leftOperand;
    final Expression right = month.rightOperand;

    // `month + 1` / `month - 1`: constant on the right, source on the left.
    if (_constInt(right) != null) return _isValidMonthSource(left, use);
    // `1 + month` is the same; `1 - month` is not an offset of the month.
    return op == '+' &&
        _constInt(left) != null &&
        _isValidMonthSource(right, use);
  }

  /// True when the time argument at [position] (3..7) is an in-range constant,
  /// the matching field of a valid DateTime, or range-checked.
  static bool _isSafeTimePart(
    Expression value,
    int position,
    InstanceCreationExpression use,
  ) {
    const List<String> names = [
      'hour',
      'minute',
      'second',
      'millisecond',
      'microsecond',
    ];
    const List<int> maxValues = [23, 59, 59, 999, 999];
    final int index = position - 3;
    // More than 8 positional arguments is not a valid DateTime call.
    if (index >= names.length) return false;

    // Constants must fit the field's range; every time field starts at 0.
    final int? constant = _constInt(value);
    if (constant != null) return constant >= 0 && constant <= maxValues[index];
    // Runtime value: the same-named field of a valid DateTime is in range,
    // and so is a value an earlier exiting `if` bounded.
    return _dateTimeFieldReceiver(value, names[index]) != null ||
        _isRangeGuarded(value, 0, maxValues[index], use);
  }

  /// The compile-time int value of a literal or a reference to a `const`
  /// (local, top-level or static, such as `DateTime.december`), else null.
  static int? _constInt(Expression expr) {
    if (expr is IntegerLiteral) return expr.value;
    // `(12)` is still the constant 12.
    if (expr is ParenthesizedExpression) return _constInt(expr.expression);

    // Resolve the referenced element for each identifier shape; anything else
    // (calls, arithmetic) is not a compile-time constant we can read here.
    final Element? element = switch (expr) {
      SimpleIdentifier() => expr.element,
      PrefixedIdentifier() => expr.identifier.element,
      PropertyAccess() => expr.propertyName.element,
      _ => null,
    };
    // Top-level and static consts are read through their synthetic getter.
    final VariableElement? variable = switch (element) {
      PropertyAccessorElement() => element.variable,
      VariableElement() => element,
      _ => null,
    };
    // A non-const variable can change, so it is never a known value.
    if (variable == null || !variable.isConst) return null;
    return variable.computeConstantValue()?.toIntValue();
  }

  /// True when exiting `if`s that run before [use] limit the local or
  /// parameter [value] to [min]..[max]. Fields and getters are not accepted
  /// (they can change between the check and the call), and neither is a
  /// variable that is written anywhere in the function.
  static bool _isRangeGuarded(
    Expression value,
    int min,
    int max,
    InstanceCreationExpression use,
  ) {
    // Only a plain variable read can be tracked across statements.
    if (value is! SimpleIdentifier) return false;
    final Element? element = value.element;
    // Fields and getters may change between the check and the call.
    if (element is! LocalVariableElement &&
        element is! FormalParameterElement) {
      return false;
    }

    final _GuardBounds bounds = _GuardBounds(element!);
    FunctionBody? outermost;
    // Only earlier statements of enclosing blocks are certain to have run.
    for (AstNode child = use; child.parent != null; child = child.parent!) {
      final AstNode parent = child.parent!;
      if (parent is FunctionBody) outermost = parent;
      if (parent is! Block) continue;
      for (final Statement s in parent.statements) {
        if (identical(s, child)) break;
        if (s is IfStatement &&
            s.caseClause == null &&
            _exits(s.thenStatement)) {
          bounds.readExitCondition(s.expression);
        }
      }
    }

    final int? lower = bounds.lower;
    final int? upper = bounds.upper;
    // Both sides must be proven and inside the wanted range; a one-sided
    // guard (`if (m > 12) return;`) still allows 0 or negatives.
    if (lower == null || upper == null || lower < min || upper > max) {
      return false;
    }
    // A write after the guard (or in a loop) could undo the proven range.
    final _WriteFinder writes = _WriteFinder(element);
    outermost?.accept(writes);
    return !writes.found;
  }

  /// Returns true when every positional argument is an integer literal or
  /// `const` within the valid range for its position in the DateTime
  /// constructor. Day upper bound is 31 (not calendar-aware — Feb 31 passes).
  static bool allLiteralsInRange(NodeList<Argument> args) {
    if (args.isEmpty) return false;

    // DateTime constructor takes up to 8 positional int args, no named args.
    // Position:  0=year  1=month  2=day  3=hour  4=min  5=sec  6=ms  7=us
    const List<int> maxValues = [9999, 12, 31, 23, 59, 59, 999, 999];
    const List<int> minValues = [0, 1, 0, 0, 0, 0, 0, 0];

    for (int i = 0; i < args.length; i++) {
      final Argument arg = args[i];
      if (arg is NamedArgument) return false;
      final int? value = _constInt(arg.argumentExpression);
      if (value == null) return false;
      if (i < minValues.length) {
        if (value < minValues[i] || value > maxValues[i]) return false;
      }
    }
    return true;
  }

  /// The receiver text when [expr] reads [field] from a core `DateTime`:
  /// `x.field`, `a.b.field`, or a bare `field` that resolves to the DateTime
  /// getter on an implicit `this` (as inside `extension on DateTime`).
  static String? _dateTimeFieldReceiver(Expression expr, String field) {
    if (expr is SimpleIdentifier) {
      final Element? element = expr.element;
      if (expr.name != field || element is! GetterElement) return null;
      final Element? owner = element.enclosingElement;
      // `this` so that bare and `this.`-qualified reads compare equal.
      return owner is InterfaceElement && _isCoreDateTime(owner.thisType)
          ? 'this'
          : null;
    }

    final Expression? target;
    final String name;
    if (expr is PropertyAccess) {
      target = expr.target;
      name = expr.propertyName.name;
    } else if (expr is PrefixedIdentifier) {
      target = expr.prefix;
      name = expr.identifier.name;
    } else {
      return null;
    }
    if (name != field || target == null) return null;
    final DartType? type = target.staticType;
    if (type == null || !_isCoreDateTime(type)) return null;
    return target.toSource();
  }

  /// Returns true if [type] is the core `dart:core` DateTime type,
  /// regardless of nullability — a nullable DateTime still holds valid
  /// date components when non-null.
  static bool _isCoreDateTime(DartType type) {
    if (type is! InterfaceType) return false;
    return type.element.name == 'DateTime' &&
        type.element.library.uri.toString() == 'dart:core';
  }
}

/// The range a variable is left in after the exiting guards that precede a
/// constructor call. Used by [AvoidDateTimeConstructorRule].
class _GuardBounds {
  _GuardBounds(this.element);

  /// The local or parameter being bounded.
  final Element element;

  /// Tightest inclusive bounds proven so far; null while unbounded.
  int? lower;
  int? upper;

  /// Reads the condition of an exiting `if`. Code after it runs only when the
  /// condition was false, so every `||` operand is false there. `&&` proves
  /// nothing about a single operand and is ignored.
  void readExitCondition(Expression condition) {
    if (condition is ParenthesizedExpression) {
      readExitCondition(condition.expression);
      return;
    }
    // Only comparisons carry bounds; calls, negations, etc. are ignored.
    if (condition is! BinaryExpression) return;
    String op = condition.operator.lexeme;
    final Expression left = condition.leftOperand;
    final Expression right = condition.rightOperand;
    if (op == '||') {
      readExitCondition(left);
      readExitCondition(right);
      return;
    }

    final int? limit;
    if (_isElement(left)) {
      limit = AvoidDateTimeConstructorRule._constInt(right);
    } else if (_isElement(right)) {
      limit = AvoidDateTimeConstructorRule._constInt(left);
      // `1 > month` reads as `month < 1`.
      op = const {'<': '>', '<=': '>=', '>': '<', '>=': '<='}[op] ?? op;
    } else {
      // Neither side is the bounded variable: nothing to learn about it.
      return;
    }
    // The other side is not a known constant: no usable bound.
    if (limit == null) return;

    // Each case is the negation of the comparison that caused the exit.
    if (op == '<') _raiseLower(limit);
    if (op == '<=') _raiseLower(limit + 1);
    if (op == '>') _dropUpper(limit);
    if (op == '>=') _dropUpper(limit - 1);
  }

  /// True when [e] is a plain read of the bounded variable.
  bool _isElement(Expression e) =>
      e is SimpleIdentifier && e.element == element;

  /// Keeps the largest lower bound seen.
  void _raiseLower(int value) {
    final int? current = lower;
    if (current == null || value > current) lower = value;
  }

  /// Keeps the smallest upper bound seen.
  void _dropUpper(int value) {
    final int? current = upper;
    if (current == null || value < current) upper = value;
  }
}

/// Finds any write to [element] (`=`, `+=`, `++`, `--`, pattern assignment);
/// a written variable may no longer hold the range-checked value.
class _WriteFinder extends RecursiveAstVisitor<void> {
  _WriteFinder(this.element);

  final Element element;
  bool found = false;

  /// Records a write when the written element is the tracked one.
  void _check(Element? written) {
    if (written == element) found = true;
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    _check(node.writeElement);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    // writeElement is set only for `++` / `--`.
    _check(node.writeElement);
    super.visitPrefixExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    _check(node.writeElement);
    super.visitPostfixExpression(node);
  }

  @override
  void visitAssignedVariablePattern(AssignedVariablePattern node) {
    _check(node.element);
    super.visitAssignedVariablePattern(node);
  }
}

// =============================================================================
// avoid_datetime_constructor_unvalidated
// =============================================================================

/// Warns when a `DateTime()` or `DateTime.utc()` constructor result is used
/// directly without the opportunity to validate.
///
/// Since: v14.4.0 | Updated: v17.14.0 | Rule version: v3
///
/// Unlike `avoid_datetime_constructor` (which flags every call whose
/// components can roll over), this rule only fires when the constructed DateTime
/// is consumed immediately — passed as an argument, returned, used in a
/// field initializer, or embedded in an expression — without being
/// assigned to a local variable where range checks could follow.
///
/// **BAD:**
/// ```dart
/// return DateTime(year, month, day);
/// schedule(DateTime(year, month, day));
/// final Widget w = DateWidget(date: DateTime(year, month, day));
/// ```
///
/// **GOOD:**
/// ```dart
/// final date = DateTime(year, month, day);
/// if (date.month != month || date.day != day) throw ArgumentError();
/// return date;
/// ```
class AvoidDateTimeConstructorUnvalidatedRule extends SaropaLintRule {
  AvoidDateTimeConstructorUnvalidatedRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<String> get requiredPatterns => const {'DateTime'};

  @override
  List<String> get relatedRules => const [
    'avoid_datetime_constructor',
    'avoid_datetime_parse_unvalidated',
  ];

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    // DateUtils.dateOnly() fix for the strip-time idiom.
    ({required CorrectionProducerContext context}) =>
        ReplaceDateOnlyFix(context: context),
    ({required CorrectionProducerContext context}) =>
        ReplaceDateTimeConstructorFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_datetime_constructor_unvalidated',
    '[avoid_datetime_constructor_unvalidated] This DateTime constructor '
        'result is consumed directly without being assigned to a local '
        'variable where its components (month, day, hour) could be '
        'validated against the input values. The constructor silently rolls '
        'over out-of-range values, so without a post-construction check '
        'the caller has no way to detect invalid input. Assign the result '
        'to a local variable and verify the components match the input '
        'before using it. {v3}',
    correctionMessage:
        'Assign the DateTime to a local variable, then verify '
        'date.month == month && date.day == day before using it. '
        'Or use DateTime.tryParse() which returns null on invalid input.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ConstructorName constructorName = node.constructorName;
      final String typeName = constructorName.type.name.lexeme;
      if (typeName != 'DateTime') return;

      final String? named = constructorName.name?.name;
      if (named != null && named != 'utc') return;

      // Same suppression as the primary rule: a call that cannot roll over
      // needs no post-construction check.
      if (AvoidDateTimeConstructorRule.hasSafeComponents(node)) return;

      if (_isConsumedInline(node)) {
        reporter.atNode(node);
      }
    });
  }

  /// True when the constructed value does not land in a local variable where
  /// its components could be checked.
  static bool _isConsumedInline(InstanceCreationExpression node) {
    final AstNode? parent = node.parent;
    if (parent == null) return false;

    // Passed as a function/constructor argument.
    if (parent is ArgumentList) return true;

    // Returned directly.
    if (parent is ReturnStatement) return true;

    // Used in a named expression (widget parameter).
    if (parent is NamedArgument || parent is RecordLiteralNamedField) {
      return true;
    }

    // Field initializer (not a local variable).
    if (parent is VariableDeclaration) {
      final AstNode? grandparent = parent.parent?.parent;
      if (grandparent is FieldDeclaration) return true;
      // Local variable assignment — opportunity to validate.
      return false;
    }

    // A ternary branch is consumed inline unless the (possibly nested or
    // parenthesized) ternary itself is what a local receives.
    if (parent is ConditionalExpression) return !_flowsIntoLocal(parent);

    // Operand of an operator, including null-coalescing.
    if (parent is BinaryExpression) return true;

    // `local = DateTime(...)` is as checkable as `final local = ...`.
    if (parent is AssignmentExpression) {
      return parent.leftHandSide != node && !_isPlainLocalWrite(parent);
    }

    return false;
  }

  /// True when [value], looking out through ternaries and parentheses,
  /// initializes a local variable or is assigned to one.
  static bool _flowsIntoLocal(Expression value) {
    AstNode? parent = value.parent;
    while (parent is ConditionalExpression ||
        parent is ParenthesizedExpression) {
      parent = parent?.parent;
    }
    if (parent is VariableDeclaration) {
      return parent.parent?.parent is VariableDeclarationStatement;
    }
    return parent is AssignmentExpression && _isPlainLocalWrite(parent);
  }

  /// True for `x = value` where `x` is a local variable or parameter. Fields,
  /// properties, indexes, top-level variables and compound operators are not.
  static bool _isPlainLocalWrite(AssignmentExpression node) {
    if (node.operator.lexeme != '=') return false;
    if (node.leftHandSide is! SimpleIdentifier) return false;
    final Element? target = node.writeElement;
    return target is LocalVariableElement || target is FormalParameterElement;
  }
}

// =============================================================================
// require_json_date_format_consistency
// =============================================================================

class RequireJsonDateFormatConsistencyRule extends SaropaLintRule {
  RequireJsonDateFormatConsistencyRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'require_json_date_format_consistency',
    '[require_json_date_format_consistency] Use consistent date format (ISO 8601) in JSON.',
    correctionMessage:
        'Serialize/parse dates with a single format (e.g. toIso8601String).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}
