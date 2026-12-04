// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
// FormalParameterElement: resolved parameter of an argument (bound-pair check).
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../saropa_lint_rule.dart';
import '../../fixes/equality/remove_self_assignment_fix.dart';
import '../../fixes/equality/use_date_time_difference_fix.dart';
import '../../fixes/equality/use_direct_equality_fix.dart';
import '../../fixes/equality/replace_self_compare_with_constant_fix.dart';
import '../../fixes/equality/use_not_equals_fix.dart';

/// Warns when comparing an expression to itself (x == x).
///
/// Since: v0.1.4 | Updated: v13.12.1 | Rule version: v6
///
/// Comparing something to itself is usually a bug, except for NaN checks.
///
/// Only comparison (`==`, `<`, `>`, `<=`, `>=`) and logical (`&&`, `||`)
/// operators are flagged: identical operands there always produce a constant
/// or redundant result. Arithmetic operators (`*`, `+`, `-`, `/`, `%`, `<<`,
/// `>>`, `&`, `|`, `^`) are intentionally NOT flagged because `N op N` is a
/// routine, meaningful value — `1024 * 1024` (1 MiB), `60 * 60` (3600),
/// `x * x` (a square) are all legitimate.
///
/// Example of **bad** code:
/// ```dart
/// if (value == value) {}  // Always true (unless NaN)
/// if (list.length > list.length) {}  // Always false
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (value == expectedValue) {}
/// // For NaN checks:
/// if (value != value) {} // This is intentional for NaN detection
/// final oneMebibyte = 1024 * 1024; // arithmetic, not a comparison bug
/// ```
class AvoidEqualExpressionsRule extends SaropaLintRule {
  AvoidEqualExpressionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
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
    'avoid_equal_expressions',
    '[avoid_equal_expressions] Both sides of a comparison or logical binary expression are identical, meaning the result is always constant (true for ==, false for >, <) or redundant (for && and ||). This is almost always a copy-paste bug where the developer intended to compare two different values, and the redundant comparison masks the real logic error in the code. Arithmetic operators (N * N, N + N, ...) are excluded because identical operands there form a legitimate value. {v6}',
    correctionMessage:
        'Replace one side of the expression with the intended comparison target to fix the copy-paste error.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      // Identical operands are only a defect for comparison and logical
      // operators, where the result is constant or redundant. For arithmetic
      // operators `N op N` is a routine, meaningful value (e.g. `1024 * 1024`
      // for 1 MiB, `60 * 60` for seconds-per-hour, `x * x` for a square), so
      // matching raw source equality there is a false positive. `!=` is also
      // excluded because `x != x` is the canonical NaN check.
      const Set<TokenType> flaggableOps = <TokenType>{
        TokenType.EQ_EQ,
        TokenType.GT,
        TokenType.LT,
        TokenType.GT_EQ,
        TokenType.LT_EQ,
        TokenType.AMPERSAND_AMPERSAND,
        TokenType.BAR_BAR,
      };
      if (!flaggableOps.contains(node.operator.type)) return;

      final String leftSource = node.leftOperand.toSource();
      final String rightSource = node.rightOperand.toSource();

      if (leftSource == rightSource) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceSelfCompareWithConstantFix(context: context),
  ];
}

/// Warns when negation is used in equality checks.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Using negation in equality can be harder to read.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// if (!(a == b)) { ... }
/// if (!list.contains(x)) { ... } // Sometimes ok
/// ```
///
/// #### GOOD:
/// ```dart
/// if (a != b) { ... }
/// ```
///
/// **Quick fix available:** Transforms `!(a == b)` to `a != b`.
class AvoidNegationsInEqualityChecksRule extends SaropaLintRule {
  AvoidNegationsInEqualityChecksRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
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
    'avoid_negations_in_equality_checks',
    '[avoid_negations_in_equality_checks] Equality check is wrapped in a negation operator !(a == b) instead of using the direct != operator. The negated form adds unnecessary cognitive overhead, increases nesting depth, and is harder to scan during code review. The != operator expresses the same intent more clearly and concisely. {v4}',
    correctionMessage:
        'Replace !(a == b) with a != b for direct and readable inequality checking. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPrefixExpression((PrefixExpression node) {
      if (node.operator.lexeme != '!') return;

      final Expression operand = node.operand;

      // Check for !(a == b)
      if (operand is ParenthesizedExpression) {
        final Expression inner = operand.expression;
        if (inner is BinaryExpression && inner.operator.lexeme == '==') {
          reporter.atNode(node);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseNotEqualsFix(context: context),
  ];
}

/// Warns when a variable is assigned to itself.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// x = x;
/// this.value = this.value;
/// ```
///
/// Example of **good** code:
/// ```dart
/// x = newValue;
/// this.value = other.value;
/// ```
class AvoidSelfAssignmentRule extends SaropaLintRule {
  AvoidSelfAssignmentRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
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
    'avoid_self_assignment',
    '[avoid_self_assignment] Variable is assigned to itself (x = x), which has no effect and indicates a copy-paste error or incomplete refactor. The assignment executes at runtime but produces no state change, wasting CPU cycles and obscuring the developer\'s actual intent. This dead code makes maintenance harder because readers must determine whether the assignment was intentional. {v5}',
    correctionMessage:
        'Remove the self-assignment entirely, or replace the right-hand side with the intended source value.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveSelfAssignmentFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAssignmentExpression((AssignmentExpression node) {
      // Only check simple assignments (not +=, -=, etc.)
      if (node.operator.type != TokenType.EQ) return;

      final String leftSource = node.leftHandSide.toSource();
      final String rightSource = node.rightHandSide.toSource();

      if (leftSource == rightSource) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when a variable is compared to itself.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// if (x == x) { }
/// if (y != y) { }  // Always false for non-NaN
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (x == y) { }
/// if (x.isNaN) { }  // Use isNaN to check for NaN
/// ```
class AvoidSelfCompareRule extends SaropaLintRule {
  AvoidSelfCompareRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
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
    'avoid_self_compare',
    '[avoid_self_compare] Variable is compared to itself (x == x, x > x, etc.), which always produces a constant result (true for ==, false for inequality operators) unless the value is NaN. This is almost always a copy-paste bug where the developer intended to compare two distinct values, and the redundant comparison hides the real logic error in the code. {v4}',
    correctionMessage:
        'Use .isNaN for NaN detection, or replace one operand with the intended comparison target.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final TokenType operator = node.operator.type;

      // Check comparison operators
      if (operator == TokenType.EQ_EQ ||
          operator == TokenType.BANG_EQ ||
          operator == TokenType.LT ||
          operator == TokenType.GT ||
          operator == TokenType.LT_EQ ||
          operator == TokenType.GT_EQ) {
        final String leftSource = node.leftOperand.toSource();
        final String rightSource = node.rightOperand.toSource();

        if (leftSource == rightSource) {
          reporter.atNode(node);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceSelfCompareWithConstantFix(context: context),
  ];
}

/// Warns when compareTo is used for equality instead of ==.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// **Quick fix available:** Transforms `a.compareTo(b) == 0` to `a == b`.
class AvoidUnnecessaryCompareToRule extends SaropaLintRule {
  AvoidUnnecessaryCompareToRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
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
    'avoid_unnecessary_compare_to',
    '[avoid_unnecessary_compare_to] Using compareTo() == 0 for equality checking is unnecessarily verbose when the == operator expresses the same comparison directly. The compareTo method is designed for ordering (less than, greater than), and using it for equality adds cognitive overhead, increases code length, and obscures the developer\'s intent of a simple equality check. {v4}',
    correctionMessage:
        'Replace compareTo(x) == 0 with == x, and compareTo(x) != 0 with != x for clarity.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final String op = node.operator.lexeme;
      if (op != '==' && op != '!=') return;

      // Check for: compareTo(x) == 0 or compareTo(x) != 0
      MethodInvocation? compareToCall;
      IntegerLiteral? zeroLiteral;

      final leftOp = node.leftOperand;
      final rightOp = node.rightOperand;
      if (leftOp is MethodInvocation && rightOp is IntegerLiteral) {
        compareToCall = leftOp;
        zeroLiteral = rightOp;
      } else if (rightOp is MethodInvocation && leftOp is IntegerLiteral) {
        compareToCall = rightOp;
        zeroLiteral = leftOp;
      }

      if (compareToCall == null || zeroLiteral == null) return;
      if (compareToCall.methodName.name != 'compareTo') return;
      if (zeroLiteral.value != 0) return;

      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseDirectEqualityFix(context: context),
  ];
}

/// Warns when the same argument value is passed multiple times.
///
/// Since: v0.1.4 | Updated: v17.15.1 | Rule version: v6
///
/// Two equal arguments that bind to the lower and upper bound of an ordered
/// range (`start`/`end`, `low`/`high`, `lo`/`hi`, `from`/`to`, `min`/`max`,
/// `begin`/`end`, `first`/`last`, optionally sharing other name words such as
/// `startIndex`/`endIndex`) express the degenerate range `[x, x]` and are not
/// reported. The bound parameters must be ordered non-String values (numbers,
/// `DateTime`, `Duration`, ...): `rename(String from, String to)` and
/// `move(Object from, Object to)` are source/destination pairs and still lint.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// setPosition(x, x); // Same value twice
/// compare(value, value); // Comparing to itself
/// ```
///
/// #### GOOD:
/// ```dart
/// setPosition(x, y);
/// compare(value, otherValue);
/// ```
class NoEqualArgumentsRule extends SaropaLintRule {
  NoEqualArgumentsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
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
    'no_equal_arguments',
    '[no_equal_arguments] The same identifier is passed as multiple positional arguments to a function call, which typically indicates a copy-paste error where distinct values were intended (e.g., setPosition(x, x) instead of setPosition(x, y)). This silent bug produces incorrect behavior that passes compilation but yields wrong results at runtime. {v6}',
    correctionMessage:
        'Verify whether duplicate arguments are intentional, and replace with the intended distinct values.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addArgumentList((ArgumentList node) {
      final List<Argument> args = node.arguments.toList();
      if (args.length < 2) return;

      // Constructors/factories where equal positional arguments are
      // semantically required, not a copy-paste bug: a neutral gray needs
      // R==G==B, a point-anchor rect needs left==right and top==bottom, a
      // square Size/Offset needs both components equal. Flagging these forced
      // meaningless ignores on every such call site.
      if (_isIdiomaticCallee(node.parent)) {
        return;
      }

      // Check positional arguments for duplicates
      final Set<String> seen = <String>{};
      // Earlier arguments per repeated value, so a repeat can be matched to
      // the parameter each earlier occurrence bound to.
      final Map<String, List<Argument>> previousByValue =
          <String, List<Argument>>{};
      for (final Argument arg in args) {
        // Skip named arguments for this check
        if (arg is NamedArgument) continue;

        // Skip numeric literals - it's common to have Alignment(0.7, 0.7),
        // Offset(10, 10), Size(100, 100), etc.
        if (arg is IntegerLiteral || arg is DoubleLiteral) continue;

        // Skip complex expressions, only check simple identifiers and literals
        String? argSource;
        if (arg is SimpleIdentifier) {
          argSource = arg.name;
        } else if (arg is BooleanLiteral) {
          argSource = arg.toSource();
        }

        if (argSource != null && argSource.isNotEmpty) {
          // A repeat is only a smell when it does not fill a lower/upper bound
          // pair. Without this, `rangeSum(i, i)` / `queryRange(p, p)` (a
          // single-element or point query) forced an ignore at every call
          // site. The check pairs the repeat with EVERY earlier argument that
          // carried the same value, so a third use (`f(x, x, x)` over
          // start/end/step) is still reported.
          if (seen.contains(argSource) &&
              !_fillsBoundPair(arg, previousByValue[argSource]!)) {
            reporter.atNode(arg);
          }
          seen.add(argSource);
          (previousByValue[argSource] ??= <Argument>[]).add(arg);
        }
      }
    });
  }

  /// Name words that denote the lower end of a range, mapped to the word that
  /// denotes the matching upper end. Whole words only (see [_nameWords]) so
  /// `fromage`/`tomato` never match.
  static const Map<String, String> _lowerToUpperWord = <String, String>{
    'start': 'end',
    'begin': 'end',
    'low': 'high',
    'lo': 'hi',
    'from': 'to',
    'min': 'max',
    'first': 'last',
  };

  /// Splits a parameter name into lower-cased words on camelCase, digit and
  /// underscore boundaries: `startIndex` -> [start, index].
  static List<String> _nameWords(String name) => RegExp(
    r'[A-Z]+(?![a-z])|[A-Z]?[a-z]+|[0-9]+',
  ).allMatches(name).map((Match m) => m.group(0)!.toLowerCase()).toList();

  /// True when [a] and [b] are the two ends of one bound pair: the names have
  /// the same number of words, all words but one are identical, and the
  /// differing word is a lower/upper pair in either order.
  static bool _isBoundPairName(String a, String b) {
    final List<String> wa = _nameWords(a);
    final List<String> wb = _nameWords(b);
    if (wa.length != wb.length) return false;

    int differing = -1;
    for (int i = 0; i < wa.length; i++) {
      if (wa[i] == wb[i]) continue;
      // More than one differing word (`minX`/`maxY`) is two unrelated
      // parameters, not a bound pair.
      if (differing != -1) return false;
      differing = i;
    }
    if (differing == -1) return false;

    final String x = wa[differing];
    final String y = wb[differing];
    // Either order: `(start, end)` and `(end, start)` are the same range.
    return _lowerToUpperWord[x] == y || _lowerToUpperWord[y] == x;
  }

  /// True for types whose values are ordered and so can form a range:
  /// anything implementing dart:core `Comparable` (num, DateTime, Duration,
  /// BigInt, ...) or a type parameter bounded by one. `String` is excluded:
  /// `rename(String from, String to)` is a source/destination pair, and
  /// `setName(String first, String last)` is given/family name, so equal
  /// arguments there remain a real copy-paste smell.
  static bool _isOrderedNonString(DartType? type) {
    if (type == null) return false;
    // A type parameter is judged by its bound (`T extends Comparable<T>`).
    final DartType resolved = type is TypeParameterType ? type.bound : type;
    if (resolved is! InterfaceType) return false;
    if (resolved.isDartCoreString) return false;
    return <InterfaceType>[resolved, ...resolved.allSupertypes].any(
      (InterfaceType t) =>
          t.element.name == 'Comparable' && t.element.library.isDartCore,
    );
  }

  /// True when [arg] and some earlier argument in [previous] bind to the two
  /// ends of a bound pair of ordered parameters. Needs a resolved parameter
  /// for both; an unresolved call stays reportable.
  static bool _fillsBoundPair(Argument arg, List<Argument> previous) {
    final FormalParameterElement? current = arg.correspondingParameter;
    final String? currentName = current?.name;
    if (current == null ||
        currentName == null ||
        !_isOrderedNonString(current.type)) {
      return false;
    }
    for (final Argument earlier in previous) {
      final FormalParameterElement? other = earlier.correspondingParameter;
      final String? otherName = other?.name;
      if (other == null || otherName == null) continue;
      if (!_isOrderedNonString(other.type)) continue;
      if (_isBoundPairName(currentName, otherName)) return true;
    }
    return false;
  }

  /// Names unique enough that matching the callee alone is safe.
  static const Set<String> _unconditionalIdiomaticCallees = <String>{
    'fromRGBO', // Color.fromRGBO(r, g, b, opacity) — grayscale: r==g==b
    'fromARGB', // Color.fromARGB(a, r, g, b)        — grayscale: r==g==b
    'fromLTRB', // RelativeRect/Rect.fromLTRB        — point anchor: l==r, t==b
    'Size', // Size(w, h)                        — square: w==h
    'Offset', // Offset(dx, dy)                    — diagonal: dx==dy
    // Alignment(x, y) with x==y names a point on the diagonal.
    'Alignment',
    'AlignmentDirectional',
    'scaleByDouble', // Matrix4..scaleByDouble(sx, sy, sz, sw)
    'diagonal3Values', // Matrix4.diagonal3Values(x, y, z)
  };

  /// Generic names that need a receiver-type guard to avoid false exemptions.
  static const Map<String, Set<String>> _guardedIdiomaticCallees =
      <String, Set<String>>{
        'scale': <String>{'Matrix4'},
      };

  static bool _isIdiomaticCallee(AstNode? parent) {
    final String? name = _calleeName(parent);
    if (name == null) return false;
    if (_unconditionalIdiomaticCallees.contains(name)) return true;
    final Set<String>? receivers = _guardedIdiomaticCallees[name];
    if (receivers == null) return false;
    final String? receiver = _receiverName(parent);
    return receiver != null && receivers.contains(receiver);
  }

  static String? _calleeName(AstNode? parent) {
    if (parent is MethodInvocation) {
      return parent.methodName.name;
    }
    if (parent is InstanceCreationExpression) {
      final ConstructorName ctor = parent.constructorName;
      return ctor.name?.name ?? ctor.type.name.lexeme;
    }
    return null;
  }

  /// Extracts the receiver type name for a method call, handling cascades.
  static String? _receiverName(AstNode? parent) {
    if (parent is! MethodInvocation) return null;

    Expression? target = parent.target;
    if (target == null) {
      // Cascade: walk up to the CascadeExpression's target.
      final AstNode? cascade = parent.parent;
      if (cascade is CascadeExpression) {
        target = cascade.target;
      }
    }
    if (target == null) return null;

    final DartType? type = target.staticType;
    if (type is InterfaceType) return type.element.name;

    // Syntactic fallback for unresolved contexts.
    if (target is SimpleIdentifier) return target.name;
    if (target is PrefixedIdentifier) return target.identifier.name;
    if (target is MethodInvocation) return target.methodName.name;
    if (target is InstanceCreationExpression) {
      return target.constructorName.type.name.lexeme;
    }
    return null;
  }
}

// =============================================================================
// DateTime Comparison Rules
// =============================================================================

/// Warns when DateTime values are compared using == or !=.
///
/// Since: v4.12.0 | Updated: v4.13.0 | Rule version: v2
///
/// DateTime equality checks fail due to microsecond differences between
/// timestamps that represent the "same" moment. Two DateTimes created
/// independently almost never have identical microsecond values.
///
/// **BAD:**
/// ```dart
/// if (startTime == endTime) { ... }
/// if (created != modified) { ... }
/// ```
///
/// **GOOD:**
/// ```dart
/// if (startTime.difference(endTime).abs() < const Duration(seconds: 1)) { ... }
/// if (startTime.isAtSameMomentAs(endTime)) { ... }
/// ```
class AvoidDatetimeComparisonWithoutPrecisionRule extends SaropaLintRule {
  AvoidDatetimeComparisonWithoutPrecisionRule() : super(code: _code);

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
        UseDateTimeDifferenceFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_datetime_comparison_without_precision',
    '[avoid_datetime_comparison_without_precision] Direct equality comparison (== or !=) on DateTime objects is unreliable because two timestamps representing the same logical moment almost never share identical microsecond values. Network latency, clock drift, serialization rounding, and independent construction all introduce sub-second differences that cause equality checks to silently fail, leading to missed cache hits, duplicate entries, and incorrect conditional logic. {v2}',
    correctionMessage:
        'Use DateTime.difference().abs() < Duration(threshold) with an appropriate precision, or use isAtSameMomentAs() for UTC-normalized comparison.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final TokenType op = node.operator.type;
      if (op != TokenType.EQ_EQ && op != TokenType.BANG_EQ) return;

      final leftType = node.leftOperand.staticType;
      final rightType = node.rightOperand.staticType;

      // Check if both sides are DateTime
      final bool leftIsDateTime =
          leftType != null && leftType.getDisplayString() == 'DateTime';
      final bool rightIsDateTime =
          rightType != null && rightType.getDisplayString() == 'DateTime';

      if (leftIsDateTime && rightIsDateTime) {
        // Skip when either operand is a compile-time constant — exact
        // equality is intentional (e.g., epoch sentinel checks)
        if (_isConstantRef(node.leftOperand) ||
            _isConstantRef(node.rightOperand)) {
          return;
        }

        reporter.atNode(node);
      }
    });
  }

  /// Returns true when [expr] is likely a compile-time constant reference.
  ///
  /// **Heuristic:** Uses uppercase-first-letter convention to identify
  /// `ClassName.field` patterns.  This is reliable for Dart code where class
  /// names are PascalCase by convention.
  ///
  /// Covers const constructors, static field access (`ClassName.field`),
  /// and property access chains targeting static members.
  static bool _isConstantRef(Expression expr) {
    // const constructor: `const DateTime(1970, 1, 1)`
    if (expr is InstanceCreationExpression && expr.isConst) return true;

    // Static field access: `DateConstants.unixEpochDate`
    // PrefixedIdentifier with an uppercase prefix is a ClassName.field pattern
    if (expr is PrefixedIdentifier) {
      final String prefix = expr.prefix.name;
      if (prefix.isNotEmpty && prefix[0] == prefix[0].toUpperCase()) {
        return true;
      }
    }

    // PropertyAccess to a static field: `SomeClass.someField`
    if (expr is PropertyAccess) {
      final Expression? target = expr.target;
      if (target is SimpleIdentifier) {
        final String name = target.name;
        if (name.isNotEmpty && name[0] == name[0].toUpperCase()) {
          return true;
        }
      }
    }

    return false;
  }
}

// =============================================================================
// operator== Null-Check Rules
// =============================================================================

/// Warns when `operator ==` overrides contain a redundant null check on the
/// parameter.
///
/// Since: v15.2.11 | Rule version: v1
///
/// Under sound null safety, `operator ==(Object other)` declares `other` as
/// non-nullable `Object`. A check like `other == null` can therefore never be
/// true — it is dead code left over from a pre-null-safety codebase, or
/// copied from Java/C# `equals()` boilerplate where the parameter really
/// could be null. The check silently never executes its branch, which can
/// mask an actual equality bug (e.g. an early `return false` that never
/// fires) and adds noise for reviewers who must reason about an impossible
/// path.
///
/// Example of **bad** code:
/// ```dart
/// class Point {
///   @override
///   bool operator ==(Object other) {
///     if (other == null) return false; // dead: other is Object, non-nullable
///     return other is Point && other.x == x && other.y == y;
///   }
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class Point {
///   @override
///   bool operator ==(Object other) =>
///       other is Point && other.x == x && other.y == y;
/// }
/// ```
class AvoidNullChecksInEqualityOperatorsRule extends SaropaLintRule {
  AvoidNullChecksInEqualityOperatorsRule() : super(code: _code);

  /// Dead-code smell, not a correctness bug — informational severity.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'dead-code', 'null-safety'};

  // Requires walking the method body with a visitor, not a single-node
  // check, so classify as medium cost.
  @override
  RuleCost get cost => RuleCost.medium;

  // Cheap pre-filter: a file with no literal `null` token cannot contain a
  // null-vs-parameter comparison, so skip the AST walk entirely for it.
  @override
  Set<String>? get requiredPatterns => const {'null'};

  static const LintCode _code = LintCode(
    'avoid_null_checks_in_equality_operators_extended',
    '[avoid_null_checks_in_equality_operators_extended] The operator== override contains a null check on its parameter (e.g. other == null, identical(other, null)), but under sound null safety the parameter is declared as non-nullable Object, so this comparison can never be true and the branch is unreachable dead code. This is typically leftover from a pre-null-safety codebase or copied from Java/C# equals() boilerplate where the parameter really could be null, and it can mask a real equality bug by making an early-return branch look like it handles a case it never actually reaches. {v1}',
    correctionMessage:
        'Remove the redundant null check on the operator== parameter; it is unreachable under sound null safety.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Only inspect operator== overrides — other operators (<, +, etc.)
      // can legitimately compare a nullable operand, so must not be flagged.
      if (!node.isOperator || node.name.lexeme != '==') return;

      // Extract the single parameter's name so the visitor can match null
      // comparisons specifically against it (not any other identifier).
      final FormalParameter? firstParam =
          node.parameters?.parameters.firstOrNull;
      if (firstParam is! RegularFormalParameter) return;
      final String? paramName = firstParam.name?.lexeme;
      if (paramName == null) return;

      // Walk the method body (block or expression form) looking for
      // `param == null` / `identical(param, null)` in any shape.
      node.body.accept(_NullCheckVisitor(reporter, paramName));
    });
  }
}

/// Walks an `operator ==` body to find redundant comparisons of the
/// non-nullable parameter against `null`.
class _NullCheckVisitor extends RecursiveAstVisitor<void> {
  _NullCheckVisitor(this._reporter, this._paramName);

  final SaropaDiagnosticReporter _reporter;
  final String _paramName;

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final TokenType op = node.operator.type;
    // Only == and != comparisons are relevant; other operators can't form
    // a null check.
    if (op == TokenType.EQ_EQ || op == TokenType.BANG_EQ) {
      if (_isParamNullPair(node.leftOperand, node.rightOperand)) {
        _reporter.atNode(node);
      }
    }
    // Continue descending so nested null checks (inside && / || chains,
    // for example) are still found.
    super.visitBinaryExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // `identical(other, null)` / `identical(null, other)` is the other
    // idiomatic spelling of a reference-equality null check.
    if (node.methodName.name == 'identical' &&
        node.argumentList.arguments.length == 2) {
      final Argument a = node.argumentList.arguments[0];
      final Argument b = node.argumentList.arguments[1];
      if (_isParamNullPair(a.argumentExpression, b.argumentExpression)) {
        _reporter.atNode(node);
      }
    }
    super.visitMethodInvocation(node);
  }

  /// True when one side is a bare reference to the operator's parameter and
  /// the other side is the `null` literal, in either order.
  bool _isParamNullPair(Expression left, Expression right) {
    return (_isParamRef(left) && right is NullLiteral) ||
        (_isParamRef(right) && left is NullLiteral);
  }

  /// True when [expr] is a plain identifier referring to the operator's
  /// parameter (not a property access or method call on it).
  bool _isParamRef(Expression expr) =>
      expr is SimpleIdentifier && expr.name == _paramName;
}
