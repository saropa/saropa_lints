// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../../fixes/control_flow/unwrap_else_after_exit_fix.dart';
import '../../saropa_lint_rule.dart';
import '../../fixes/control_flow/collapse_nested_if_fix.dart';
import '../../fixes/control_flow/comment_out_unnecessary_continue_fix.dart';
import '../../fixes/control_flow/invert_operator_fix.dart';
import '../../fixes/control_flow/prefer_null_aware_call_fix.dart';
import '../../fixes/control_flow/remove_constant_assert_fix.dart';
import '../../fixes/control_flow/remove_double_negation_fix.dart';
import '../../fixes/control_flow/replace_assignment_with_comparison_fix.dart';
import '../../fixes/control_flow/remove_duplicate_switch_case_fix.dart';
import '../../fixes/control_flow/simplify_de_morgan_fix.dart';
import '../../fixes/control_flow/prefer_is_num_over_int_double_fix.dart';
import '../../fixes/control_flow/prefer_returning_conditionals_fix.dart';
import '../../fixes/control_flow/remove_redundant_else_fix.dart';
import '../../fixes/control_flow/return_condition_fix.dart';
import '../../fixes/control_flow/remove_unconditional_break_fix.dart';
import '../../fixes/control_flow/replace_with_then_branch_fix.dart';
import '../../fixes/control_flow/simplify_boolean_literal_fix.dart';
import '../../fixes/control_flow/use_positive_form_fix.dart';

/// Warns when an assignment is used inside a condition.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// if (x = 5) { }
/// while (y = getValue()) { }
/// ```
///
/// Example of **good** code:
/// ```dart
/// x = 5;
/// if (x != 0) { }
/// ```
class AvoidAssignmentsAsConditionsRule extends SaropaLintRule {
  AvoidAssignmentsAsConditionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_assignments_as_conditions',
    '[avoid_assignments_as_conditions] Assignment operator (=) used inside a condition expression where a comparison (==) was likely intended. The condition silently assigns a new value instead of testing the current one, causing incorrect control flow and overwriting the original variable value. {v4}',
    correctionMessage:
        'Replace = with == if comparing, or move the assignment to a separate statement before the condition to make the intent explicit.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check if statements
    context.addIfStatement((IfStatement node) {
      _checkCondition(node.expression, reporter);
    });

    // Check while statements
    context.addWhileStatement((WhileStatement node) {
      _checkCondition(node.condition, reporter);
    });

    // Check do-while statements
    context.addDoStatement((DoStatement node) {
      _checkCondition(node.condition, reporter);
    });

    // Check for statements (ForStatement uses forLoopParts)
    context.addForStatement((ForStatement node) {
      final ForLoopParts parts = node.forLoopParts;
      if (parts is ForParts) {
        final Expression? condition = parts.condition;
        if (condition != null) {
          _checkCondition(condition, reporter);
        }
      }
    });

    // Check ternary expressions
    context.addConditionalExpression((ConditionalExpression node) {
      _checkCondition(node.condition, reporter);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceAssignmentWithComparisonFix(context: context),
  ];

  void _checkCondition(
    Expression condition,
    SaropaDiagnosticReporter reporter,
  ) {
    if (condition is AssignmentExpression) {
      reporter.atNode(condition);
    }
    // Check for parenthesized assignment
    if (condition is ParenthesizedExpression) {
      if (condition.expression is AssignmentExpression) {
        reporter.atNode(condition);
      }
    }
  }
}

/// Warns when nested if statements can be collapsed into one.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Nested if statements without else clauses can often be combined
/// using && for cleaner code.
///
/// Example of **bad** code:
/// ```dart
/// if (a) {
///   if (b) {
///     doSomething();
///   }
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (a && b) {
///   doSomething();
/// }
/// ```
///
/// **Quick fix available:** Adds a comment to flag for refactoring.
class AvoidCollapsibleIfRule extends SaropaLintRule {
  AvoidCollapsibleIfRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_collapsible_if',
    '[avoid_collapsible_if] Nested if statement without an else clause can be merged with its parent if. The extra nesting level adds indentation and cognitive load without any logical benefit, making the combined condition harder to scan than a single flattened check. {v5}',
    correctionMessage:
        'Combine into a single if statement using && (e.g. if (a && b) { ... }) to reduce nesting depth and improve readability.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      // Skip if has else clause
      if (node.elseStatement != null) return;

      // Check if the then body is a single if statement
      final Statement thenStmt = node.thenStatement;

      IfStatement? innerIf;
      if (thenStmt is IfStatement) {
        innerIf = thenStmt;
      } else if (thenStmt is Block && thenStmt.statements.length == 1) {
        final Statement single = thenStmt.statements.first;
        if (single is IfStatement) {
          innerIf = single;
        }
      }

      if (innerIf == null) return;

      // Skip if inner if has else clause
      if (innerIf.elseStatement != null) return;

      // Report collapsible if
      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        CollapseNestedIfFix(context: context),
  ];
}

/// Warns when boolean literals are used in logical expressions.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Using boolean literals with `&&` or `||` operators is always redundant:
/// - `x || true` is always `true`
/// - `x || false` is always `x`
/// - `x && true` is always `x`
/// - `x && false` is always `false`
///
/// **Note:** For equality comparisons (`== true`, `== false`), see the
/// `no_boolean_literal_compare` rule which handles nullable type checking.
///
/// Example of **bad** code:
/// ```dart
/// if (y || false) { }  // Redundant: just use y
/// if (z && true) { }   // Redundant: just use z
/// final a = x || true; // Always true!
/// final b = x && false; // Always false!
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (y) { }
/// if (z) { }
/// final a = true;
/// final b = false;
/// ```
///
/// **Quick fix available:** Simplifies to the non-redundant expression.
class AvoidConditionsWithBooleanLiteralsRule extends SaropaLintRule {
  AvoidConditionsWithBooleanLiteralsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_conditions_with_boolean_literals',
    '[avoid_conditions_with_boolean_literals] Boolean literal used in a logical expression where it has no effect or makes the result constant. Expressions like x || true are always true and x && false are always false, indicating dead code or a logic error where a variable was intended. {v6}',
    correctionMessage:
        'Remove the boolean literal and simplify the expression: x || true becomes true, x && false becomes false, '
        'x || false is x, x && true is x.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final TokenType operator = node.operator.type;

      // Only check logical operators (&&, ||)
      // Equality comparisons (==, !=) are handled by no_boolean_literal_compare
      // which has proper nullable type checking
      if (operator == TokenType.BAR_BAR ||
          operator == TokenType.AMPERSAND_AMPERSAND) {
        if (node.leftOperand is BooleanLiteral ||
            node.rightOperand is BooleanLiteral) {
          reporter.atNode(node);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        SimplifyBooleanLiteralFix(context: context),
  ];
}

/// Warns when assert has a constant condition (always true or always false).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// assert(true);
/// assert(false);
/// assert(1 == 1);
/// ```
///
/// #### GOOD:
/// ```dart
/// assert(value != null);
/// assert(list.isNotEmpty);
/// ```
class AvoidConstantAssertConditionsRule extends SaropaLintRule {
  AvoidConstantAssertConditionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_constant_assert_conditions',
    '[avoid_constant_assert_conditions] Assert condition evaluates to a compile-time constant, making it either always pass (true) or always fail (false). A constant assert provides no runtime safety check and misleads readers into thinking a dynamic invariant is being verified. {v5}',
    correctionMessage:
        'Replace the constant with a meaningful runtime expression that validates actual program state, or remove the assert if the check is no longer needed.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAssertStatement((AssertStatement node) {
      final Expression condition = node.condition;

      if (condition is BooleanLiteral) {
        reporter.atNode(node);
        return;
      }

      // Check for constant binary expressions like 1 == 1
      if (condition is BinaryExpression) {
        final Expression left = condition.leftOperand;
        final Expression right = condition.rightOperand;

        // Check if both sides are the same literal
        if (_areSameLiteral(left, right)) {
          reporter.atNode(node);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveConstantAssertFix(context: context),
  ];

  bool _areSameLiteral(Expression left, Expression right) {
    if (left is IntegerLiteral && right is IntegerLiteral) {
      return left.value == right.value;
    }
    if (left is DoubleLiteral && right is DoubleLiteral) {
      return left.value == right.value;
    }
    if (left is SimpleStringLiteral && right is SimpleStringLiteral) {
      return left.value == right.value;
    }
    if (left is BooleanLiteral && right is BooleanLiteral) {
      return left.value == right.value;
    }
    return false;
  }
}

/// Warns when switch statement has a constant expression.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// switch (true) { ... }
/// switch (1) { ... }
/// switch ('constant') { ... }
/// ```
///
/// #### GOOD:
/// ```dart
/// switch (variable) { ... }
/// switch (getValue()) { ... }
/// ```
class AvoidConstantSwitchesRule extends SaropaLintRule {
  AvoidConstantSwitchesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_constant_switches',
    '[avoid_constant_switches] Switch expression matches against a compile-time constant, so only one case ever executes. The switch adds structural complexity without providing any branching value, and the unreachable cases are dead code that misleads readers. {v5}',
    correctionMessage:
        'Replace the switch with the body of the matching case directly, or use a variable expression in the switch if dynamic branching is intended.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSwitchStatement((SwitchStatement node) {
      if (_isConstantExpression(node.expression)) {
        reporter.atNode(node.expression, code);
      }
    });

    context.addSwitchExpression((SwitchExpression node) {
      if (_isConstantExpression(node.expression)) {
        reporter.atNode(node.expression, code);
      }
    });
  }

  bool _isConstantExpression(Expression expr) {
    return expr is IntegerLiteral ||
        expr is DoubleLiteral ||
        expr is BooleanLiteral ||
        expr is SimpleStringLiteral ||
        expr is NullLiteral;
  }
}

/// Warns when the continue statement is used.
///
/// Since: v4.8.2 | Updated: v4.13.0 | Rule version: v2
///
/// Example of **bad** code:
/// ```dart
/// for (final item in items) {
///   if (item.isEmpty) continue;
///   process(item);
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// for (final item in items) {
///   if (item.isNotEmpty) {
///     process(item);
///   }
/// }
/// ```
///
/// Formerly: `avoid_continue_statement`
class AvoidContinueRule extends SaropaLintRule {
  AvoidContinueRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  String get exampleBad =>
      'for (final x in items) {\n'
      '  if (x < 0) continue;  // breaks linear flow\n'
      '  process(x);\n'
      '}';

  @override
  String get exampleGood =>
      'for (final x in items) {\n'
      '  if (x >= 0) process(x);\n'
      '}';

  @override
  List<String> get configAliases => const <String>['avoid_continue_statement'];

  static const LintCode _code = LintCode(
    'prefer_no_continue_statement',
    '[prefer_no_continue_statement] Loop body uses a continue statement to skip to the next iteration. Continue statements break the linear flow of the loop, forcing readers to mentally track which paths reach the end of the body and which jump back to the loop header. {v2}',
    correctionMessage:
        'Invert the condition and wrap the remaining body in an if block, or extract the skip logic into an early return within a helper method.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addContinueStatement((ContinueStatement node) {
      // Skip early-skip guards: `if (condition) { continue; }` at top of loop
      if (_isEarlySkipGuard(node)) return;

      reporter.atNode(node);
    });
  }

  /// Returns true when [node] is inside a simple guard `if` at the top of a
  /// loop body: `for (...) { if (cond) { continue; } ... }`.
  /// These act as the loop equivalent of early-return and keep the happy path
  /// at a low nesting level.
  static bool _isEarlySkipGuard(ContinueStatement node) {
    // continue must be the only statement in a block
    final AstNode? block = node.parent;
    if (block is! Block || block.statements.length != 1) return false;

    // That block must be the then-branch of an if with no else
    final AstNode? ifStmt = block.parent;
    if (ifStmt is! IfStatement || ifStmt.elseStatement != null) return false;

    // The if must be a direct child of a loop body block
    final AstNode? loopBody = ifStmt.parent;
    if (loopBody is! Block) return false;

    final AstNode? loop = loopBody.parent;
    return loop is ForStatement ||
        loop is WhileStatement ||
        loop is DoStatement;
  }
}

/// Warns when switch case has duplicate conditions.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Duplicate case conditions are usually a copy-paste error.
///
/// Example of **bad** code:
/// ```dart
/// switch (value) {
///   case 1:
///     doSomething();
///     break;
///   case 1:  // Duplicate!
///     doSomethingElse();
///     break;
/// }
/// ```
class AvoidDuplicateSwitchCaseConditionsRule extends SaropaLintRule {
  AvoidDuplicateSwitchCaseConditionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_duplicate_switch_case_conditions',
    '[avoid_duplicate_switch_case_conditions] Same condition value appears in multiple switch cases. The second occurrence is unreachable because the first matching case always executes, making the duplicate case dead code that indicates a copy-paste error or incomplete refactoring. {v4}',
    correctionMessage:
        'Remove the duplicate case clause entirely, or change one of the values if different conditions were intended for each branch.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSwitchStatement((SwitchStatement node) {
      final Set<String> seenConditions = <String>{};

      for (final SwitchMember member in node.members) {
        if (member is SwitchCase) {
          final String condition = member.expression.toSource();
          if (seenConditions.contains(condition)) {
            reporter.atNode(member.expression, code);
          } else {
            seenConditions.add(condition);
          }
        }
      }
    });

    context.addSwitchExpression((SwitchExpression node) {
      final Set<String> seenConditions = <String>{};

      for (final SwitchExpressionCase switchCase in node.cases) {
        final String pattern = switchCase.guardedPattern.pattern.toSource();
        if (seenConditions.contains(pattern)) {
          reporter.atNode(switchCase.guardedPattern.pattern, code);
        } else {
          seenConditions.add(pattern);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveDuplicateSwitchCaseFix(context: context),
  ];
}

/// Warns when an if statement has too many branches.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// if (a) { }
/// else if (b) { }
/// else if (c) { }
/// else if (d) { }
/// else if (e) { }
/// else { }
/// ```
///
/// Example of **good** code:
/// ```dart
/// switch (value) {
///   case a: ...
///   case b: ...
/// }
/// ```
class AvoidIfWithManyBranchesRule extends SaropaLintRule {
  AvoidIfWithManyBranchesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_if_with_many_branches',
    '[avoid_if_with_many_branches] If/else-if chain has more than 4 branches, making the control flow difficult to follow. Long chains are error-prone because conditions are checked sequentially and later branches depend on all previous conditions being false. {v5}',
    correctionMessage:
        'Refactor to a switch statement for exhaustiveness checking, or extract each branch into a named method to reduce the cognitive load of the chain.',
    severity: DiagnosticSeverity.INFO,
  );

  static const int _maxBranches = 4;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      // Only check top-level if statements (not else-if)
      // Check if this if is the else branch of another if
      final AstNode? parent = node.parent;
      if (parent is IfStatement && parent.elseStatement == node) return;

      int branches = 1;
      Statement? current = node.elseStatement;
      while (current is IfStatement) {
        branches++;
        current = current.elseStatement;
      }
      if (current != null) branches++; // final else

      if (branches > _maxBranches) {
        reporter.atToken(node.ifKeyword, code);
      }
    });
  }
}

/// Warns when an inverted boolean check is used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// if (!(a == b)) { }
/// if (!(a > b)) { }
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (a != b) { }
/// if (a <= b) { }
/// ```
///
/// **Quick fix available:** Inverts the operator (e.g., `!(a > b)` → `a <= b`).
class AvoidInvertedBooleanChecksRule extends SaropaLintRule {
  AvoidInvertedBooleanChecksRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_inverted_boolean_checks',
    '[avoid_inverted_boolean_checks] Boolean expression negated with ! when a direct opposite operator exists. Negated conditions add a mental inversion step for readers and are more error-prone during modification, especially in compound expressions with multiple negations. {v4}',
    correctionMessage:
        'Replace the negated expression with the direct opposite: use != instead of !(==), isNotEmpty instead of !isEmpty, or > instead of !(<=).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPrefixExpression((PrefixExpression node) {
      if (node.operator.type != TokenType.BANG) return;

      final Expression operand = node.operand;
      // Check for !(a == b), !(a != b), !(a > b), etc.
      if (operand is ParenthesizedExpression) {
        final Expression inner = operand.expression;
        if (inner is BinaryExpression) {
          final TokenType op = inner.operator.type;
          if (op == TokenType.EQ_EQ ||
              op == TokenType.BANG_EQ ||
              op == TokenType.LT ||
              op == TokenType.GT ||
              op == TokenType.LT_EQ ||
              op == TokenType.GT_EQ) {
            reporter.atNode(node);
          }
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        InvertOperatorFix(context: context),
  ];
}

/// Warns when a negated condition can be simplified.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// if (!list.isEmpty) { }
/// if (!condition == false) { }
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (list.isNotEmpty) { }
/// if (condition) { }
/// ```
///
/// **Quick fix available:** Replaces `!x.isEmpty` with `x.isNotEmpty`.
class AvoidNegatedConditionsRule extends SaropaLintRule {
  AvoidNegatedConditionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_negated_conditions',
    '[avoid_negated_conditions] Condition uses negation (!) where a positive equivalent exists. Negated conditions force readers to mentally invert the logic, increasing cognitive load and the likelihood of misreading compound boolean expressions during code review. {v4}',
    correctionMessage:
        'Rewrite using the positive form: replace !isEmpty with isNotEmpty, !is with is!, == null with != null, or swap if/else branches to use the positive condition first.',
    severity: DiagnosticSeverity.INFO,
  );

  static const List<String> _negateableMethods = <String>[
    'isEmpty',
    'isEven',
    'isOdd',
    'isNaN',
    'isInfinite',
    'isNegative',
    'isFinite',
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPrefixExpression((PrefixExpression node) {
      if (node.operator.type != TokenType.BANG) return;

      final Expression operand = node.operand;
      // Check for !x.isEmpty -> x.isNotEmpty
      if (operand is PropertyAccess) {
        final String propertyName = operand.propertyName.name;
        if (_negateableMethods.contains(propertyName)) {
          reporter.atNode(node);
        }
      }
      // Check for !x.isEmpty on simple identifiers
      if (operand is PrefixedIdentifier) {
        final String propertyName = operand.identifier.name;
        if (_negateableMethods.contains(propertyName)) {
          reporter.atNode(node);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UsePositiveFormFix(context: context),
  ];
}

/// Warns when assignment is used inside another expression.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v7
///
/// Nested assignments make code harder to read and can hide bugs.
/// Extract assignments to separate statements.
///
/// Example of **bad** code:
/// ```dart
/// if ((x = getValue()) != null) { ... }
/// list.add(y = compute());
/// ```
///
/// Example of **good** code:
/// ```dart
/// x = getValue();
/// if (x != null) { ... }
///
/// y = compute();
/// list.add(y);
/// ```
///
/// **Exempt:** For-loop update clauses (e.g. `i += step`) and arrow function
/// bodies that are a single assignment (e.g. `() => _field = value`) are
/// not flagged.
class AvoidNestedAssignmentsRule extends SaropaLintRule {
  AvoidNestedAssignmentsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_nested_assignments',
    '[avoid_nested_assignments] Assignment expression embedded inside another expression (e.g. condition, argument, or return). Nested assignments obscure the data flow and make it unclear whether the intent is comparison, assignment, or both, increasing the risk of logic errors. {v7}',
    correctionMessage:
        'Extract the assignment to a separate statement on its own line, then reference the variable in the expression to make the data flow explicit.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAssignmentExpression((AssignmentExpression node) {
      // Check if this assignment is nested inside another expression
      final AstNode? parent = node.parent;

      // Skip if parent is ExpressionStatement (standalone assignment)
      if (parent is ExpressionStatement) return;

      // Skip if parent is ForEachParts (for-in loop variable)
      if (parent is ForEachParts) return;

      // Skip if parent is ForParts (standard for-loop update clause)
      // e.g. for (int i = 0; i < n; i += step)
      if (parent is ForParts) return;

      // Skip if parent is VariableDeclaration
      if (parent is VariableDeclaration) return;

      // Skip if parent is CascadeExpression (e.g. obj..field = value)
      if (parent is CascadeExpression) return;

      // Skip if parent is ExpressionFunctionBody (arrow function body).
      // () => x = value is shorthand for () { x = value; } — the assignment
      // is the sole statement, not embedded inside another expression.
      if (parent is ExpressionFunctionBody) return;

      // Skip the grouping idiom `(map[key] ??= <T>[]).add(item)`: a
      // parenthesized `??=` on an index target used as a call/property/index
      // target. It avoids a second map lookup.
      if (node.operator.type == TokenType.QUESTION_QUESTION_EQ &&
          node.leftHandSide is IndexExpression &&
          parent is ParenthesizedExpression) {
        final AstNode? grand = parent.parent;
        if ((grand is MethodInvocation && grand.target == parent) ||
            (grand is PropertyAccess && grand.target == parent) ||
            (grand is IndexExpression && grand.target == parent)) {
          return;
        }
      }

      // Report nested assignment
      reporter.atNode(node);
    });
  }
}

/// Warns when conditional expressions (ternary operators) are nested.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Nested ternary operators can be hard to read. Consider using if-else
/// statements or extracting logic into separate methods.
class AvoidNestedConditionalExpressionsRule extends SaropaLintRule {
  AvoidNestedConditionalExpressionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_nested_conditional_expressions',
    '[avoid_nested_conditional_expressions] Ternary expression contains another ternary, creating a multi-level conditional that is difficult to parse visually. Nested ternaries lack clear precedence at a glance and are a common source of logic errors during editing. {v4}',
    correctionMessage:
        'Refactor to an if-else statement for clarity, or extract the inner conditional into a named variable or helper method with a descriptive name.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addConditionalExpression((ConditionalExpression node) {
      // Only report on the OUTERMOST conditional to avoid double reporting
      // Check if this conditional is nested inside another conditional
      AstNode? parent = node.parent;
      while (parent != null) {
        if (parent is ConditionalExpression) {
          // This is an inner conditional - don't report, let outer one report
          return;
        }
        // Stop at statement level
        if (parent is Statement || parent is Declaration) break;
        parent = parent.parent;
      }

      // Now check if this outermost conditional has nested conditionals
      if (node.thenExpression is ConditionalExpression ||
          node.elseExpression is ConditionalExpression) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when switch statements are nested.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// switch (a) {
///   case 1:
///     switch (b) {  // Nested switch
///       case 2: break;
///     }
/// }
/// ```
class AvoidNestedSwitchesRule extends SaropaLintRule {
  AvoidNestedSwitchesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_nested_switches',
    '[avoid_nested_switches] Switch statement contains another switch statement, creating multi-dimensional branching that is hard to follow and test. Each nesting level multiplies the number of code paths, making exhaustive testing impractical and bugs harder to locate. {v4}',
    correctionMessage:
        'Extract the inner switch into a named method that handles the secondary dispatch. This flattens the nesting and makes each branching level independently testable.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSwitchStatement((SwitchStatement node) {
      // Check if this switch is inside another switch
      AstNode? current = node.parent;
      while (current != null) {
        if (current is SwitchStatement) {
          reporter.atToken(node.switchKeyword, code);
          return;
        }
        // Stop at function boundaries
        if (current is FunctionBody ||
            current is FunctionExpression ||
            current is MethodDeclaration) {
          break;
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when a switch expression is nested inside another switch.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Nested switch expressions are hard to read. Consider extracting
/// the inner switch to a separate function.
///
/// Example of **bad** code:
/// ```dart
/// final result = switch (a) {
///   1 => switch (b) {  // Nested switch
///     true => 'yes',
///     false => 'no',
///   },
///   _ => 'other',
/// };
/// ```
///
/// Example of **good** code:
/// ```dart
/// String getInnerResult(bool b) => switch (b) {
///   true => 'yes',
///   false => 'no',
/// };
/// final result = switch (a) {
///   1 => getInnerResult(b),
///   _ => 'other',
/// };
/// ```
class AvoidNestedSwitchExpressionsRule extends SaropaLintRule {
  AvoidNestedSwitchExpressionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_nested_switch_expressions',
    '[avoid_nested_switch_expressions] Switch expression contains another switch expression, creating multi-level branching that is extremely difficult to read and reason about. Each nesting level multiplies the number of result paths, making the expression fragile and hard to maintain. {v4}',
    correctionMessage:
        'Extract the inner switch expression into a named helper function that returns the computed value, keeping each switch flat and independently testable.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSwitchExpression((SwitchExpression node) {
      // Check if this switch is inside another switch expression
      AstNode? parent = node.parent;
      while (parent != null) {
        if (parent is SwitchExpression) {
          reporter.atNode(node);
          return;
        }
        // Stop at function boundaries
        if (parent is FunctionExpression ||
            parent is MethodDeclaration ||
            parent is FunctionDeclaration) {
          return;
        }
        parent = parent.parent;
      }
    });
  }
}

/// Warns when try statements are nested.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// try {
///   try {
///     // nested try
///   } catch (e) { }
/// } catch (e) { }
/// ```
class AvoidNestedTryRule extends SaropaLintRule {
  AvoidNestedTryRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_nested_try',
    '[avoid_nested_try] Try-catch block nested inside another try-catch, creating layered error handling that is difficult to trace. Nested try blocks obscure which catch clause handles which error, increasing the risk of swallowing exceptions or applying the wrong recovery logic. {v4}',
    correctionMessage:
        'Extract the inner try-catch into a separate method with a clear name that describes its error handling responsibility, keeping each try block focused on one concern.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addTryStatement((TryStatement node) {
      // Check if this try is inside another try
      AstNode? current = node.parent;
      while (current != null) {
        if (current is TryStatement) {
          reporter.atToken(node.tryKeyword, code);
          return;
        }
        // Stop at function boundaries
        if (current is FunctionBody ||
            current is FunctionExpression ||
            current is MethodDeclaration) {
          break;
        }
        current = current.parent;
      }
    });
  }
}

/// Warns when else is redundant after a return/throw/continue/break.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Example of **bad** code:
/// ```dart
/// if (condition) {
///   return 1;
/// } else {
///   return 2;
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (condition) {
///   return 1;
/// }
/// return 2;
/// ```
class AvoidRedundantElseRule extends SaropaLintRule {
  AvoidRedundantElseRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'avoid_redundant_else',
    '[avoid_redundant_else] Else clause follows a branch that already exits via return, throw, break, or continue. The else keyword is redundant because the code after the if block only runs when the condition is false, adding unnecessary nesting and indentation. {v3}',
    correctionMessage:
        'Remove the else clause and un-indent the code so it runs at the same level as the if block, reducing nesting depth and improving readability.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      final Statement? elseStatement = node.elseStatement;
      if (elseStatement == null) return;

      // Check if then branch ends with return/throw/break/continue
      final elseKeyword = node.elseKeyword;
      if (elseKeyword != null &&
          _endsWithAbruptCompletion(node.thenStatement)) {
        reporter.atToken(elseKeyword, code);
      }
    });
  }

  bool _endsWithAbruptCompletion(Statement statement) {
    if (statement is ReturnStatement ||
        statement is BreakStatement ||
        statement is ContinueStatement) {
      return true;
    }

    // Check for throw expression statement
    if (statement is ExpressionStatement &&
        statement.expression is ThrowExpression) {
      return true;
    }

    if (statement is Block && statement.statements.isNotEmpty) {
      return _endsWithAbruptCompletion(statement.statements.last);
    }

    return false;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveRedundantElseFix(context: context),
  ];
}

/// Warns when break or continue is unconditionally executed.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// An unconditional break/continue at the start of a loop body means
/// the loop will never execute more than once, which is likely a bug.
///
/// Example of **bad** code:
/// ```dart
/// for (var item in items) {
///   break;  // Loop never iterates
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// for (var item in items) {
///   if (item == target) break;
///   process(item);
/// }
/// ```
class AvoidUnconditionalBreakRule extends SaropaLintRule {
  AvoidUnconditionalBreakRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_unconditional_break',
    '[avoid_unconditional_break] Unconditional break or continue at the start of a loop body causes the loop to execute at most once. This defeats the purpose of the loop construct and usually indicates a logic error where a condition was accidentally omitted. {v5}',
    correctionMessage:
        'Wrap the break/continue in a conditional check, or remove the loop entirely if only one iteration is intended.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check for loops
    context.addForStatement((ForStatement node) {
      _checkLoopBody(node.body, reporter);
    });

    context.addForEachPartsWithDeclaration((ForEachPartsWithDeclaration node) {
      // The body is in the parent ForStatement
    });

    context.addWhileStatement((WhileStatement node) {
      _checkLoopBody(node.body, reporter);
    });

    context.addDoStatement((DoStatement node) {
      _checkLoopBody(node.body, reporter);
    });
  }

  void _checkLoopBody(Statement body, SaropaDiagnosticReporter reporter) {
    // Get the first statement
    Statement? firstStatement;

    if (body is Block) {
      if (body.statements.isNotEmpty) {
        firstStatement = body.statements.first;
      }
    } else {
      firstStatement = body;
    }

    if (firstStatement == null) return;

    // Check if first statement is unconditional break/continue
    if (firstStatement is BreakStatement ||
        firstStatement is ContinueStatement) {
      reporter.atNode(firstStatement);
    }
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveUnconditionalBreakFix(context: context),
  ];
}

/// Warns when a condition is always true or always false.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// if (true) { }  // Always true
/// if (false) { }  // Always false
/// final x = condition ? value : value;  // Same value for both branches
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (someCondition) { }
/// ```
class AvoidUnnecessaryConditionalsRule extends SaropaLintRule {
  AvoidUnnecessaryConditionalsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_conditionals',
    '[avoid_unnecessary_conditionals] Conditional expression or if statement has a condition that always evaluates to the same boolean value. The unnecessary branch adds dead code that will never execute, and it misleads readers into thinking the outcome can vary at runtime. {v4}',
    correctionMessage:
        'Remove the conditional and keep only the reachable branch, or replace the constant condition with the intended dynamic expression.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check if statements with boolean literal conditions
    context.addIfStatement((IfStatement node) {
      if (node.expression is BooleanLiteral) {
        reporter.atNode(node.expression, code);
      }
    });

    // Check while statements
    context.addWhileStatement((WhileStatement node) {
      final condition = node.condition;
      if (condition is BooleanLiteral) {
        // while(true) is often intentional, only flag while(false)
        if (!condition.value) {
          reporter.atNode(node.condition, code);
        }
      }
    });

    // Check ternary with same then/else (already covered by NoEqualThenElseRule)
    // but also check for boolean literal conditions
    context.addConditionalExpression((ConditionalExpression node) {
      if (node.condition is BooleanLiteral) {
        reporter.atNode(node.condition, code);
      }
    });
  }
}

/// Warns when continue is redundant (at end of loop body).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// A continue statement at the end of a loop body has no effect.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// for (final item in items) {
///   process(item);
///   continue; // Redundant
/// }
/// ```
///
/// #### GOOD:
/// ```dart
/// for (final item in items) {
///   process(item);
/// }
/// ```
///
/// **Quick fix available:** Comments out the unnecessary continue.
class AvoidUnnecessaryContinueRule extends SaropaLintRule {
  AvoidUnnecessaryContinueRule() : super(code: _code);

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        CommentOutUnnecessaryContinueFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'avoid_unnecessary_continue',
    '[avoid_unnecessary_continue] Continue statement at the end of a loop body has no effect because the loop would proceed to the next iteration anyway. The redundant statement adds noise and can mislead readers into thinking it skips code that follows. {v3}',
    correctionMessage:
        'Remove the continue statement entirely. The loop will naturally proceed to the next iteration at the end of the body without it.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addContinueStatement((ContinueStatement node) {
      // Check if this is the last statement in a block
      final AstNode? parent = node.parent;
      if (parent is! Block) return;

      final List<Statement> statements = parent.statements;
      if (statements.isEmpty) return;
      if (statements[statements.length - 1] != node) return;

      // Check if the block is directly inside a loop
      final AstNode? blockParent = parent.parent;
      if (blockParent is ForStatement ||
          blockParent is WhileStatement ||
          blockParent is DoStatement ||
          blockParent is ForElement) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns on patterns like if (condition) return true; return false;
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
class AvoidUnnecessaryIfRule extends SaropaLintRule {
  AvoidUnnecessaryIfRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_if',
    '[avoid_unnecessary_if] If statement returns true in one branch and false in the other, which is equivalent to returning the condition expression directly. The extra branching adds visual complexity without changing the result. {v4}',
    correctionMessage:
        'Replace the if/else with a direct return of the condition (e.g. return condition;) or its negation (return !condition;) for clarity.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      // Check for: if (x) return true; followed by return false;
      // Or: if (x) return false; followed by return true;
      if (node.elseStatement != null) return;

      final Statement thenStmt = node.thenStatement;
      ReturnStatement? thenReturn;

      if (thenStmt is ReturnStatement) {
        thenReturn = thenStmt;
      } else if (thenStmt is Block && thenStmt.statements.length == 1) {
        final Statement single = thenStmt.statements.first;
        if (single is ReturnStatement) {
          thenReturn = single;
        }
      }

      if (thenReturn == null) return;
      final Expression? thenExpr = thenReturn.expression;
      if (thenExpr is! BooleanLiteral) return;

      // Check if next statement is return with opposite boolean
      final AstNode? parent = node.parent;
      if (parent is! Block) return;

      final int idx = parent.statements.indexOf(node);
      if (idx < 0 || idx >= parent.statements.length - 1) return;

      final Statement nextStmt = parent.statements[idx + 1];
      if (nextStmt is! ReturnStatement) return;

      final Expression? nextExpr = nextStmt.expression;
      if (nextExpr is! BooleanLiteral) return;

      // Check they return opposite booleans
      if (thenExpr.value != nextExpr.value) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReturnConditionFix(context: context),
  ];
}

/// Warns when the same condition appears multiple times in an if-else chain.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Duplicate conditions indicate dead code or logic errors.
///
/// Example of **bad** code:
/// ```dart
/// if (x > 5) {
///   doA();
/// } else if (x > 5) {  // Same condition!
///   doB();
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (x > 5) {
///   doA();
/// } else if (x > 10) {
///   doB();
/// }
/// ```
class NoEqualConditionsRule extends SaropaLintRule {
  NoEqualConditionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'no_equal_conditions',
    '[no_equal_conditions] Same condition appears more than once in an if/else-if chain. The duplicate branch is unreachable because the first occurrence already handles all cases where the condition is true, making the repeated check dead code. {v5}',
    correctionMessage:
        'Remove the duplicate condition and its branch, or correct the expression if a different condition was intended.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      // Collect all conditions in the if-else chain
      final List<String> conditions = <String>[];
      final List<Expression> conditionNodes = <Expression>[];

      IfStatement? current = node;
      while (current != null) {
        // Include case clause in condition key when present,
        // so different patterns on the same scrutinee are not
        // treated as duplicates (Dart 3 if-case pattern matching).
        String conditionSource = current.expression.toSource();
        final caseClause = current.caseClause;
        if (caseClause != null) {
          conditionSource += ' ${caseClause.toSource()}';
        }
        conditions.add(conditionSource);
        conditionNodes.add(current.expression);

        final Statement? elseStmt = current.elseStatement;
        if (elseStmt is IfStatement) {
          current = elseStmt;
        } else {
          current = null;
        }
      }

      // Check for duplicates
      final Set<String> seen = <String>{};
      for (int i = 0; i < conditions.length; i++) {
        if (seen.contains(conditions[i])) {
          reporter.atNode(conditionNodes[i], code);
        }
        seen.add(conditions[i]);
      }
    });
  }
}

/// Warns when if and else branches have identical code.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// if (condition) {
///   doSomething();
/// } else {
///   doSomething();  // Same as if branch
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// doSomething();  // No need for the condition
/// ```
class NoEqualThenElseRule extends SaropaLintRule {
  NoEqualThenElseRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'no_equal_then_else',
    '[no_equal_then_else] If and else branches contain identical code, so the condition has no effect on behavior. The branch structure misleads readers into thinking different paths produce different results, when in fact the outcome is the same regardless of the condition. {v4}',
    correctionMessage:
        'Remove the if/else entirely and keep only the common code. If different behavior was intended, correct one of the branches.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      final Statement? elseStatement = node.elseStatement;
      if (elseStatement == null) return;

      // Compare the source code of both branches
      final String thenSource = node.thenStatement.toSource();
      final String elseSource = elseStatement.toSource();

      if (thenSource == elseSource) {
        reporter.atNode(node);
      }
    });

    // Also check conditional expressions (ternary)
    context.addConditionalExpression((ConditionalExpression node) {
      final String thenSource = node.thenExpression.toSource();
      final String elseSource = node.elseExpression.toSource();

      if (thenSource == elseSource) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceWithThenBranchFix(context: context),
  ];
}

/// Warns when an if-else could be simplified to a conditional expression.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Simple if-else statements that assign to the same variable or return
/// values can often be replaced with a ternary operator.
class PreferConditionalExpressionsRule extends SaropaLintRule {
  PreferConditionalExpressionsRule() : super(code: _code);

  /// Stylistic preference only. No performance or correctness benefit.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  String get exampleBad =>
      'if (dark) {\n'
      '  color = black;\n'
      '} else {\n'
      '  color = white;\n'
      '}';

  @override
  String get exampleGood => 'color = dark ? black : white;';

  static const LintCode _code = LintCode(
    'prefer_conditional_expressions',
    '[prefer_conditional_expressions] Using ternary expressions instead of if-else is a code shape preference. Both compile to equivalent code with no performance impact. Enable via the stylistic tier. {v4}',
    correctionMessage:
        'Replace with a conditional expression (condition ? thenValue : elseValue) for concise value selection. Ternary expressions make the intent clear, reduce nesting levels, and improve code density for simple branching.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      // Check if both branches are single return or assignment statements
      final Statement thenStatement = node.thenStatement;
      final Statement? elseStatement = node.elseStatement;

      if (elseStatement == null) return;

      // Check for simple return statements
      if (thenStatement is ReturnStatement &&
          elseStatement is ReturnStatement) {
        if (thenStatement.expression != null &&
            elseStatement.expression != null) {
          reporter.atNode(node);
        }
      }

      // Check for simple assignment to same variable
      if (thenStatement is ExpressionStatement &&
          elseStatement is ExpressionStatement) {
        final Expression thenExpr = thenStatement.expression;
        final Expression elseExpr = elseStatement.expression;

        if (thenExpr is AssignmentExpression &&
            elseExpr is AssignmentExpression) {
          if (thenExpr.leftHandSide.toSource() ==
              elseExpr.leftHandSide.toSource()) {
            reporter.atNode(node);
          }
        }
      }
    });
  }
}

/// Warns when switch statements are too short or too long.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Very short switches might be better as if-else, very long ones
/// should be refactored.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// switch (value) {
///   case 1:
///     return 'one';
/// }
/// ```
///
/// #### GOOD:
/// ```dart
/// if (value == 1) return 'one';
/// // OR for multiple cases:
/// switch (value) {
///   case 1: return 'one';
///   case 2: return 'two';
///   case 3: return 'three';
/// }
/// ```
class PreferCorrectSwitchLengthRule extends SaropaLintRule {
  PreferCorrectSwitchLengthRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const int _minCases = 2;

  static const LintCode _code = LintCode(
    'prefer_correct_switch_length',
    '[prefer_correct_switch_length] Switch statement has fewer cases than the minimum threshold, making the switch overhead unnecessary. A switch with one or two cases is more verbosely expressed than an equivalent if/else and adds boilerplate (case, break) without benefit. {v4}',
    correctionMessage:
        'Replace the switch with an if/else statement for simple branching, or add the missing cases if the switch is incomplete.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSwitchStatement((SwitchStatement node) {
      final int caseCount = node.members.length;

      if (caseCount < _minCases) {
        reporter.atToken(node.switchKeyword, code);
      }
    });
  }
}

/// Warns when returning a conditional could be simplified.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Handles the pattern: `if (cond) return true; return false;`
/// For if-else patterns, see PreferReturningConditionRule.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// bool isValid(int x) {
///   if (x > 0) {
///     return true;
///   }
///   return false;
/// }
/// ```
///
/// #### GOOD:
/// ```dart
/// bool isValid(int x) => x > 0;
/// ```
class PreferReturningConditionalsRule extends SaropaLintRule {
  PreferReturningConditionalsRule() : super(code: _code);

  /// Stylistic preference only. No performance or correctness benefit.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  String get exampleBad =>
      'if (x > 0) {\n'
      '  return true;\n'
      '}\n'
      'return false;';

  @override
  String get exampleGood => 'return x > 0;';

  static const LintCode _code = LintCode(
    'prefer_returning_conditionals',
    '[prefer_returning_conditionals] Simplifying return logic to a single conditional expression is a code shape preference. Both forms produce equivalent compiled output. Enable via the stylistic tier. {v4}',
    correctionMessage:
        'Replace the if/else with return condition; (or return !condition; if the branches are swapped) to communicate the intent more concisely.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      // Only handle pattern: if (cond) return true; return false;
      // Skip if-else patterns - handled by PreferReturningConditionRule
      if (node.elseStatement != null) return;

      final Statement thenStmt = node.thenStatement;

      // Check if then branch returns true
      if (!_returnsBoolLiteral(thenStmt, true)) return;

      // Check next statement after the if
      final AstNode? parent = node.parent;
      if (parent is! Block) return;

      final List<Statement> statements = parent.statements;
      final int index = statements.indexOf(node);
      if (index < 0 || index >= statements.length - 1) return;

      final Statement next = statements[index + 1];
      if (_returnsBoolLiteral(next, false)) {
        reporter.atToken(node.ifKeyword, code);
      }
    });

    // Also check ternary: return cond ? true : false;
    context.addReturnStatement((ReturnStatement node) {
      final Expression? expr = node.expression;
      if (expr is! ConditionalExpression) return;

      final Expression thenExpr = expr.thenExpression;
      final Expression elseExpr = expr.elseExpression;

      if (thenExpr is BooleanLiteral &&
          thenExpr.value &&
          elseExpr is BooleanLiteral &&
          !elseExpr.value) {
        reporter.atNode(expr);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferReturningConditionalsFix(context: context),
  ];

  bool _returnsBoolLiteral(Statement stmt, bool value) {
    if (stmt is ReturnStatement) {
      final Expression? expr = stmt.expression;
      if (expr is BooleanLiteral) {
        return expr.value == value;
      }
    } else if (stmt is Block && stmt.statements.length == 1) {
      return _returnsBoolLiteral(stmt.statements.first, value);
    }
    return false;
  }
}

/// Warns when using `if (x) return true; else return false;` instead of `return x;`.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Example of **bad** code:
/// ```dart
/// bool isValid(int x) {
///   if (x > 0) {
///     return true;
///   } else {
///     return false;
///   }
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// bool isValid(int x) {
///   return x > 0;
/// }
/// ```
class PreferReturningConditionRule extends SaropaLintRule {
  PreferReturningConditionRule() : super(code: _code);

  /// Stylistic preference only. No performance or correctness benefit.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  String get exampleBad =>
      'if (x > 0) {\n'
      '  return true;\n'
      '} else {\n'
      '  return false;\n'
      '}';

  @override
  String get exampleGood => 'return x > 0;';

  static const LintCode _code = LintCode(
    'prefer_returning_condition',
    '[prefer_returning_condition] Returning a condition directly instead of if-else with true/false is a simplification preference. No performance or correctness difference. Enable via the stylistic tier. {v4}',
    correctionMessage:
        'Return the condition expression directly instead of assigning to a temporary variable, reducing the code to a single return statement.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      // Check for if-else pattern
      final Statement? elseStatement = node.elseStatement;
      if (elseStatement == null) return;

      // Get the return values from both branches
      final bool? thenReturnsBool = _returnsBoolLiteral(node.thenStatement);
      final bool? elseReturnsBool = _returnsBoolLiteral(elseStatement);

      if (thenReturnsBool == null || elseReturnsBool == null) return;

      // Check if one returns true and the other returns false
      if ((thenReturnsBool && !elseReturnsBool) ||
          (!thenReturnsBool && elseReturnsBool)) {
        reporter.atNode(node);
      }
    });
  }

  /// Returns true if the statement returns `true`, false if it returns `false`,
  /// null otherwise.
  bool? _returnsBoolLiteral(Statement statement) {
    ReturnStatement? returnStmt;

    if (statement is ReturnStatement) {
      returnStmt = statement;
    } else if (statement is Block && statement.statements.length == 1) {
      final Statement single = statement.statements.first;
      if (single is ReturnStatement) {
        returnStmt = single;
      }
    }

    if (returnStmt == null) return null;

    final Expression? expr = returnStmt.expression;
    if (expr is BooleanLiteral) {
      return expr.value;
    }

    return null;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReturnConditionFix(context: context),
  ];
}

/// Warns when a switch case uses a nested if statement that could be a when guard.
///
/// Since: v1.3.0 | Updated: v4.13.0 | Rule version: v2
///
/// Dart 3.0 introduced `when` guards for switch cases, which provide a cleaner
/// syntax for conditional case matching.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// switch (shape) {
///   case Circle(radius: var r):
///     if (r > 0) {
///       print('Positive radius');
///     }
///     break;
/// }
/// ```
///
/// #### GOOD:
/// ```dart
/// switch (shape) {
///   case Circle(radius: var r) when r > 0:
///     print('Positive radius');
/// }
/// ```
class PreferWhenGuardOverIfRule extends SaropaLintRule {
  PreferWhenGuardOverIfRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'prefer_when_guard_over_if',
    '[prefer_when_guard_over_if] Switch case body starts with an if statement that could be expressed as a when guard on the case pattern. Moving the condition into the when clause reduces nesting and lets the switch handle the filtering directly. {v2}',
    correctionMessage:
        'Replace the nested if with a when guard: change "case pattern:" + if (condition) to "case pattern when condition:" for flatter, more readable switch cases.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSwitchPatternCase((SwitchPatternCase node) {
      // Check if the case body is just an if statement (possibly in a block)
      final List<Statement> statements = node.statements;
      if (statements.isEmpty) return;

      Statement? firstStatement;
      if (statements.length == 1) {
        firstStatement = statements.first;
      } else if (statements.length == 2 && statements[1] is BreakStatement) {
        // Allow if + break pattern
        firstStatement = statements.first;
      }

      if (firstStatement == null) return;

      // Check if it's an if statement or a block with just an if
      IfStatement? ifStmt;
      if (firstStatement is IfStatement) {
        ifStmt = firstStatement;
      } else if (firstStatement is Block &&
          firstStatement.statements.length == 1) {
        final Statement inner = firstStatement.statements.first;
        if (inner is IfStatement) {
          ifStmt = inner;
        }
      }

      if (ifStmt == null) return;

      // Check that the if statement doesn't already have a when guard on the case
      if (node.guardedPattern.whenClause != null) return;

      // Check that the if has no else branch (simpler to convert)
      if (ifStmt.elseStatement != null) return;

      // The if condition could be moved to a when guard
      reporter.atNode(ifStmt);
    });

    // Note: Traditional SwitchCase (`case 1:`) does NOT support when guards.
    // Only SwitchPatternCase (`case int n:`, `case Circle():`) supports when.
    // We intentionally do not flag traditional SwitchCase.
  }
}

/// Warns when boolean expressions can be simplified using De Morgan's laws
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v3
///
/// or by removing double negation.
///
/// De Morgan's laws state:
/// - `!(a && b)` is equivalent to `!a || !b`
/// - `!(a || b)` is equivalent to `!a && !b`
///
/// This rule also detects double negation (`!!x`).
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// if (!(a && b)) { }  // Use !a || !b
/// if (!(a || b)) { }  // Use !a && !b
/// if (!!condition) { }  // Use condition
/// ```
///
/// #### GOOD:
/// ```dart
/// if (!a || !b) { }
/// if (!a && !b) { }
/// if (condition) { }
/// ```
///
/// **Quick fix available:** Applies De Morgan's law or removes double negation.
class PreferSimplerBooleanExpressionsRule extends SaropaLintRule {
  PreferSimplerBooleanExpressionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.medium;

  static const LintCode _code = LintCode(
    'prefer_simpler_boolean_expressions',
    '[prefer_simpler_boolean_expressions] Boolean expression contains redundant negations or can be reduced using De Morgan\'s law. Complex negated compound expressions are harder to read and more error-prone during modification than their simplified equivalents. {v3}',
    correctionMessage:
        'Simplify using De Morgan\'s law: !(a && b) becomes !a || !b, !(a || b) becomes !a && !b. Remove double negations (!!x becomes x).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPrefixExpression((PrefixExpression node) {
      if (node.operator.type != TokenType.BANG) return;

      final Expression operand = node.operand;

      // Check for double negation: !!x
      if (operand is PrefixExpression &&
          operand.operator.type == TokenType.BANG) {
        reporter.atNode(node, _codeDoubleNegation);
        return;
      }

      // Check for De Morgan's law opportunities: !(a && b) or !(a || b)
      if (operand is ParenthesizedExpression) {
        final Expression inner = operand.expression;
        if (inner is BinaryExpression) {
          final TokenType op = inner.operator.type;
          if (op == TokenType.AMPERSAND_AMPERSAND || op == TokenType.BAR_BAR) {
            // Check if both operands are simple enough that De Morgan's
            // would actually improve readability
            if (_isSimpleExpression(inner.leftOperand) &&
                _isSimpleExpression(inner.rightOperand)) {
              reporter.atNode(node, _codeDeMorgan);
            }
          }
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveDoubleNegationFix(context: context),
    ({required CorrectionProducerContext context}) =>
        SimplifyDeMorganFix(context: context),
  ];

  /// Check if an expression is simple enough that negating it is readable.
  /// We want to avoid suggesting De Morgan's for complex nested expressions.
  bool _isSimpleExpression(Expression expr) {
    // Simple identifiers, property accesses, method calls are OK
    if (expr is SimpleIdentifier ||
        expr is PrefixedIdentifier ||
        expr is PropertyAccess ||
        expr is MethodInvocation ||
        expr is BooleanLiteral ||
        expr is IndexExpression) {
      return true;
    }
    // Already negated expressions are OK
    if (expr is PrefixExpression && expr.operator.type == TokenType.BANG) {
      return true;
    }
    // Simple comparisons are OK
    if (expr is BinaryExpression) {
      final TokenType op = expr.operator.type;
      if (op == TokenType.EQ_EQ ||
          op == TokenType.BANG_EQ ||
          op == TokenType.LT ||
          op == TokenType.GT ||
          op == TokenType.LT_EQ ||
          op == TokenType.GT_EQ) {
        return true;
      }
    }
    // Parenthesized simple expressions are OK
    if (expr is ParenthesizedExpression) {
      return _isSimpleExpression(expr.expression);
    }
    return false;
  }

  static const LintCode _codeDoubleNegation = LintCode(
    'prefer_simpler_boolean_expressions',
    '[prefer_simpler_boolean_expressions] Double negation (!!x) applied to a boolean expression, which cancels out and returns the original value. The redundant negations add visual complexity without changing the result and may confuse readers into thinking a type coercion is intended. {v3}',
    correctionMessage:
        'Remove both negation operators to use the boolean expression directly (!!x becomes x), keeping the code concise and clear.',
    severity: DiagnosticSeverity.INFO,
  );

  static const LintCode _codeDeMorgan = LintCode(
    'prefer_simpler_boolean_expressions',
    '[prefer_simpler_boolean_expressions] Negated compound expression can be simplified using De Morgan\'s law. De Morgan\'s laws state: - !(a && b) is equivalent to !a || !b - !(a || b) is equivalent to !a && !b. {v3}',
    correctionMessage:
        'Use !(a && b) → !a || !b, or !(a || b) → !a && !b. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );
}

/// Warns when combining `is int` and `is double` checks on the same expression.
///
/// `value is int && value is double` is always false (disjoint types).
/// `value is int || value is double` is equivalent to `value is num`.
///
/// **Bad:**
/// ```dart
/// if (value is int && value is double) { }
/// return value is int || value is double;
/// ```
///
/// **Good:**
/// ```dart
/// if (value is num) { }
/// return value is num;
/// ```
class AvoidDoubleAndIntChecksRule extends SaropaLintRule {
  AvoidDoubleAndIntChecksRule() : super(code: _codeAlwaysFalse);
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};
  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _codeAlwaysFalse = LintCode(
    'avoid_double_and_int_checks_extended',
    '[avoid_double_and_int_checks_extended] Condition is always false: int and double are disjoint types in Dart; no value can be both.',
    correctionMessage:
        'Remove this dead condition or use a single type check (e.g. is num).',
    severity: DiagnosticSeverity.INFO,
  );
  static const LintCode _codePreferNum = LintCode(
    'avoid_double_and_int_checks_extended',
    '[avoid_double_and_int_checks_extended] Prefer "value is num" instead of "value is int || value is double".',
    correctionMessage: 'Replace with: value is num',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final TokenType op = node.operator.type;
      if (op != TokenType.AMPERSAND_AMPERSAND && op != TokenType.BAR_BAR) {
        return;
      }
      final Expression left = node.leftOperand;
      final Expression right = node.rightOperand;
      final IsExpression? leftIs = left is IsExpression ? left : null;
      final IsExpression? rightIs = right is IsExpression ? right : null;
      if (leftIs == null || rightIs == null) return;
      final String? leftName = _typeName(leftIs.type);
      final String? rightName = _typeName(rightIs.type);
      if (leftName == null || rightName == null) return;
      final bool oneInt = leftName == 'int' || rightName == 'int';
      final bool oneDouble = leftName == 'double' || rightName == 'double';
      if (!oneInt || !oneDouble) return;
      if (_targetSource(leftIs) != _targetSource(rightIs)) return;
      if (op == TokenType.AMPERSAND_AMPERSAND) {
        reporter.atNode(node, _codeAlwaysFalse);
      } else {
        reporter.atNode(node, _codePreferNum);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferIsNumOverIntDoubleFix(context: context),
  ];

  String? _typeName(TypeAnnotation type) {
    if (type is NamedType) return type.name.lexeme;
    return null;
  }

  String _targetSource(IsExpression node) => node.expression.toSource();
}

/// Prefer if element over ternary with null in collection literals.
///
/// Detects ternary expressions inside list/set/map literals where one branch is
/// null (e.g. `condition ? widget : null`). Use `if (condition) widget` instead
/// to avoid null entries and downstream .whereType/.whereNotNull.
///
/// **Bad:** `[condition ? Widget() : null]`
/// **Good:** `[if (condition) Widget()]`
class PreferIfElementsToConditionalExpressionsRule extends SaropaLintRule {
  PreferIfElementsToConditionalExpressionsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_if_elements_to_conditional_expressions_null_branch',
    '[prefer_if_elements_to_conditional_expressions_null_branch] Use if element instead of ternary with null in collection literals.',
    correctionMessage:
        'Replace with if (condition) expr or if (!condition) expr for the non-null branch.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addConditionalExpression((ConditionalExpression node) {
      final parent = node.parent;
      if (parent is! ListLiteral && parent is! SetOrMapLiteral) return;
      final thenNull = node.thenExpression is NullLiteral;
      final elseNull = node.elseExpression is NullLiteral;
      if (!thenNull && !elseNull) return;
      reporter.atNode(node);
    });
  }
}

/// Prefer null-aware call (?.) over explicit null check then call.
///
/// Flags `if (x != null) { x.method(); }` and `x != null ? x.method() : null`
/// when the guarded expression is a simple identifier. Replacing with `x?.method()`
/// is idiomatic and avoids redundant branches.
class PreferNullAwareMethodCallsRule extends SaropaLintRule {
  PreferNullAwareMethodCallsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'prefer_null_aware_method_calls_extended',
    '[prefer_null_aware_method_calls_extended] Use null-aware operator (?.) instead of explicit null check and call.',
    correctionMessage: 'Replace with receiver?.method().',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      if (node.elseStatement != null) return;
      final expr = node.expression;
      if (expr is! BinaryExpression ||
          expr.operator.type != TokenType.BANG_EQ) {
        return;
      }
      final left = expr.leftOperand;
      final right = expr.rightOperand;
      final isNullLeft = left is NullLiteral;
      final isNullRight = right is NullLiteral;
      if (!isNullLeft && !isNullRight) return;
      final guarded = isNullLeft ? right : left;
      if (guarded is! SimpleIdentifier && guarded is! PrefixedIdentifier) {
        return;
      }
      Statement thenStmt = node.thenStatement;
      if (thenStmt is Block && thenStmt.statements.length == 1) {
        thenStmt = thenStmt.statements.single;
      }
      if (thenStmt is! ExpressionStatement) return;
      final inner = thenStmt.expression;
      Expression? target;
      if (inner is MethodInvocation) {
        target = inner.target;
      } else if (inner is PropertyAccess) {
        target = inner.target;
      } else {
        return;
      }
      if (target == null) return;
      String? guardedName;
      if (guarded is SimpleIdentifier) {
        guardedName = guarded.name;
      } else if (guarded is PrefixedIdentifier) {
        guardedName = guarded.identifier.name;
      }
      if (guardedName == null) return;
      if (target is SimpleIdentifier && target.name == guardedName) {
        reporter.atNode(node);
      } else if (target is PrefixedIdentifier &&
          target.identifier.name == guardedName) {
        reporter.atNode(node);
      }
    });

    context.addConditionalExpression((ConditionalExpression node) {
      final cond = node.condition;
      if (cond is! BinaryExpression ||
          cond.operator.type != TokenType.BANG_EQ) {
        return;
      }
      final left = cond.leftOperand;
      final right = cond.rightOperand;
      final isNullLeft = left is NullLiteral;
      final isNullRight = right is NullLiteral;
      if (!isNullLeft && !isNullRight) return;
      final guarded = isNullLeft ? right : left;
      if (guarded is! SimpleIdentifier && guarded is! PrefixedIdentifier) {
        return;
      }
      if (node.elseExpression is! NullLiteral) return;
      final thenExpr = node.thenExpression;
      Expression? target;
      if (thenExpr is MethodInvocation) {
        target = thenExpr.target;
      } else if (thenExpr is PropertyAccess) {
        target = thenExpr.target;
      } else {
        return;
      }
      if (target == null) return;
      final String guardedName;
      if (guarded is SimpleIdentifier) {
        guardedName = guarded.name;
      } else if (guarded is PrefixedIdentifier) {
        guardedName = guarded.identifier.name;
      } else {
        return;
      }
      if (target is SimpleIdentifier && target.name == guardedName) {
        reporter.atNode(node);
      } else if (target is PrefixedIdentifier &&
          target.identifier.name == guardedName) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferNullAwareCallFix(context: context),
  ];
}

// =============================================================================
// return_in_generator
// =============================================================================

/// Generator (`async*` / `sync*`) must not use `return` with a value.
///
/// Since: v10.0.3 | Rule version: v1
///
/// **BAD:**
/// ```dart
/// Stream<int> f() async* {
///   return 1;
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Stream<int> f() async* {
///   yield 1;
/// }
/// ```
class ReturnInGeneratorRule extends SaropaLintRule {
  ReturnInGeneratorRule() : super(code: _code);

  @override
  Set<String>? get requiredPatterns => const {'async*', 'sync*'};

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'dart-core', 'reliability'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'return_in_generator',
    '[return_in_generator] Cannot return a value from a generator function (async* or sync*). Use yield or yield* instead. {v1}',
    correctionMessage:
        'Replace return <expr> with yield <expr>, or use yield* for another stream/iterable.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addReturnStatement((ReturnStatement node) {
      if (node.expression == null) return;
      final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
      if (body == null || !body.isGenerator) return;
      reporter.atNode(node, code);
    });
  }
}

// =============================================================================
// yield_in_non_generator
// =============================================================================

/// `yield` / `yield*` only allowed in `async*` / `sync*` functions.
///
/// Since: v10.0.3 | Rule version: v1
///
/// **BAD:**
/// ```dart
/// Future<void> f() async {
///   yield 1;
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// Stream<int> f() async* {
///   yield 1;
/// }
/// ```
class YieldInNonGeneratorRule extends SaropaLintRule {
  YieldInNonGeneratorRule() : super(code: _code);

  @override
  Set<String>? get requiredPatterns => const {'yield'};

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'dart-core', 'reliability'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'yield_in_non_generator',
    '[yield_in_non_generator] Yield is only valid inside a generator function (marked with async* or sync*). {v1}',
    correctionMessage:
        'Change the function to async* or sync*, or remove the yield statement.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addYieldStatement((YieldStatement node) {
      final FunctionBody? body = node.thisOrAncestorOfType<FunctionBody>();
      if (body == null || body.isGenerator) return;
      reporter.atNode(node, code);
    });
  }
}

// =============================================================================
// avoid_exit_outside_entrypoint
// =============================================================================

/// Warns when exit() is called outside the top-level main() function.
///
/// Since: v15.2.10 | Rule version: v1
///
/// Calling exit() deep inside application logic terminates the entire
/// process immediately, skips finally blocks, and bypasses cleanup.
///
/// Example of **bad** code:
/// ```dart
/// void validateConfig(Config config) {
///   if (!config.isValid) {
///     exit(1); // LINT — exit() outside main()
///   }
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// void main(List<String> args) {
///   final config = loadConfig(args);
///   if (!config.isValid) {
///     exit(1); // OK — top-level entrypoint
///   }
/// }
/// ```
class AvoidExitOutsideEntrypointRule extends SaropaLintRule {
  AvoidExitOutsideEntrypointRule() : super(code: _code);

  // Cheap pre-filter: skip files that don't even mention 'exit' before
  // running the (more expensive) AST visitor and ancestor walk.
  @override
  Set<String>? get requiredPatterns => const {'exit'};

  /// Correctness issue. Process-kill hidden in non-entrypoint code.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability'};

  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_exit_outside_entrypoint',
    '[avoid_exit_outside_entrypoint] The exit() function is called outside the top-level main() function. Calling exit() deep inside application logic terminates the entire process immediately, skips finally blocks and stream close handlers, bypasses any async cleanup, and makes the code path untestable since the test runner is also killed. {v1}',
    correctionMessage:
        'Move the exit() call to main(), or throw an exception and let main() decide the exit code.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check all method invocations for exit() calls.
    context.addMethodInvocation((MethodInvocation node) {
      // Only match exit() calls, not Isolate.exit() which has different
      // semantics (terminates only the isolate, can carry a result).
      if (node.methodName.name != 'exit') return;

      // Skip Isolate.exit() — the target is a SimpleIdentifier named 'Isolate'.
      // Allow prefix-imported calls like io.exit(1) — those are the same
      // dart:io exit() through a library prefix, still a process-kill.
      // Without type resolution, heuristic: skip targets that look like class
      // names (uppercase start), allow everything else (library prefixes are
      // conventionally lowercase).
      if (node.target is SimpleIdentifier) {
        final String targetName = (node.target! as SimpleIdentifier).name;
        // Uppercase-start target = class/type receiver (e.g. Isolate.exit)
        if (targetName.isNotEmpty &&
            targetName[0] == targetName[0].toUpperCase() &&
            targetName[0] != targetName[0].toLowerCase()) {
          return;
        }
      }

      // Walk up the AST to find the enclosing function declaration; exit()
      // is only acceptable when it lives directly in the top-level main().
      if (_isInsideMain(node)) return;

      // Flag exit() calls outside main().
      reporter.atNode(node);
    });
  }

  /// Checks whether [node] is inside a top-level main() function by walking
  /// up the AST until a matching FunctionDeclaration or the root is found.
  static bool _isInsideMain(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      // Top-level function declaration named 'main' (parent is the
      // CompilationUnit, not a class) is the recognized entrypoint.
      if (current is FunctionDeclaration &&
          current.name.lexeme == 'main' &&
          current.parent is CompilationUnit) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

// =============================================================================
// avoid_labeled_statements
// =============================================================================

/// Warns when labeled statements are used for loop/switch control flow.
///
/// Since: v15.2.10 | Rule version: v1
///
/// Alias: avoid_labels
///
/// Labeled statements force readers to track a name across nested blocks
/// instead of reasoning locally. Extract the labeled block into a helper
/// method with an early return.
///
/// Example of **bad** code:
/// ```dart
/// outer:
/// for (final row in grid) {
///   for (final value in row) {
///     if (value == target) break outer;
///   }
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// bool _contains(List<List<int>> grid, int target) {
///   for (final row in grid) {
///     for (final value in row) {
///       if (value == target) return true;
///     }
///   }
///   return false;
/// }
/// ```
class AvoidLabeledStatementsRule extends SaropaLintRule {
  AvoidLabeledStatementsRule() : super(code: _code);

  /// Readability issue. Labels obscure control flow.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'readability'};

  // Uses RecursiveAstVisitor over the whole compilation unit, not a single
  // node callback, so the cost is high (full AST walk per file).
  @override
  RuleCost get cost => RuleCost.high;

  @override
  List<String> get configAliases => const <String>['avoid_labels'];

  static const LintCode _code = LintCode(
    'avoid_labeled_statements',
    '[avoid_labeled_statements] A labeled statement is used to control flow across nested loops or switches. Labels force readers to scan outward to find the target, breaking local reasoning about the innermost block. Extracting the labeled construct into a helper method with an early return almost always reads better and is independently testable. {v1}',
    correctionMessage:
        'Extract the labeled block into a helper method that uses a normal return instead of a labeled break or continue.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // LabeledStatement has no dedicated addXxx callback in the native
    // RuleVisitorRegistry, so walk the whole compilation unit with a
    // RecursiveAstVisitor to find every labeled statement in the file.
    context.addCompilationUnit((CompilationUnit node) {
      node.visitChildren(_LabeledStatementVisitor(reporter));
    });
  }
}

/// Walks an AST subtree reporting every [LabeledStatement] found, so labels
/// nested anywhere in the file (not just at the top level) are flagged.
class _LabeledStatementVisitor extends RecursiveAstVisitor<void> {
  _LabeledStatementVisitor(this.reporter);

  final SaropaDiagnosticReporter reporter;

  @override
  void visitLabeledStatement(LabeledStatement node) {
    // Flag the label token(s) themselves, not the whole statement, so the
    // diagnostic underlines exactly what should be removed.
    for (final Label label in node.labels) {
      reporter.atNode(label);
    }
    // Continue visiting in case a labeled statement contains another one.
    super.visitLabeledStatement(node);
  }
}

/// Warns when an `else` block follows an `if` body that already exits via
/// return, throw, break, or continue.
///
/// Since: v15.3.0 | Rule version: v1
///
/// The `else` is dead structure: since the `if` branch unconditionally
/// exits the enclosing scope, the code in the `else` branch would run
/// regardless of whether it is wrapped in `else` or simply placed after the
/// `if` block. Keeping the `else` adds an unnecessary indentation level and
/// forces readers to mentally verify that the branches are in fact
/// mutually exclusive by control flow rather than by the `else` keyword.
///
/// This rule is closely related to [AvoidRedundantElseRule], but is scoped
/// to Professional tier as a simplification suggestion rather than a
/// reliability-tagged issue, and reports readability/simplification tags.
///
/// Example of **bad** code:
/// ```dart
/// if (x == null) {
///   return;
/// } else {
///   doSomething();
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (x == null) return;
/// doSomething();
/// ```
class AvoidUnnecessaryElseAfterControlFlowRule extends SaropaLintRule {
  AvoidUnnecessaryElseAfterControlFlowRule() : super(code: _code);

  /// Readability issue, not a correctness risk — the else is dead structure
  /// but produces identical runtime behavior either way.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'readability', 'simplification'};

  @override
  RuleCost get cost => RuleCost.low;

  // Gate the visitor to files that actually contain an `else` keyword so
  // files with only bare `if` statements skip this rule's callback entirely.
  @override
  Set<String>? get requiredPatterns => const {'else'};

  static const LintCode _code = LintCode(
    'avoid_unnecessary_else_after_control_flow',
    '[avoid_unnecessary_else_after_control_flow] Else block follows an if branch that already exits unconditionally via return, throw, break, or continue. Because the if branch never falls through, the else block executes in exactly the same cases as unwrapped code placed after the if statement, so the else adds an indentation level with no effect on behavior. {v1}',
    correctionMessage:
        'Remove the else keyword and un-indent its block so the code runs directly after the if statement, reducing nesting depth without changing behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      // Only relevant when there is an else branch to potentially remove.
      final Statement? elseStatement = node.elseStatement;
      if (elseStatement == null) return;

      // The else keyword is the token we flag — removing it (and
      // un-indenting the else block) is the entire suggested fix.
      final Token? elseKeyword = node.elseKeyword;
      if (elseKeyword == null) return;

      // Only flag when the if-branch already exits the enclosing scope;
      // otherwise the else is structurally required to separate the paths.
      if (_endsInControlFlowExit(node.thenStatement)) {
        reporter.atToken(elseKeyword, code);
      }
    });
  }

  /// Returns true when [statement] unconditionally exits the enclosing
  /// scope via return, throw, break, or continue — making a following
  /// `else` redundant.
  bool _endsInControlFlowExit(Statement statement) {
    // A block's exit behavior is determined by its LAST statement, since
    // that is the statement that actually determines whether control falls
    // through past the if-body.
    if (statement is Block) {
      if (statement.statements.isEmpty) return false;
      return _endsInControlFlowExit(statement.statements.last);
    }

    // return/break/continue are direct exit statements.
    if (statement is ReturnStatement ||
        statement is BreakStatement ||
        statement is ContinueStatement) {
      return true;
    }

    // throw expr; is parsed as an ExpressionStatement wrapping a
    // ThrowExpression, not a dedicated statement type.
    if (statement is ExpressionStatement &&
        statement.expression is ThrowExpression) {
      return true;
    }

    return false;
  }

  // Offers the quick fix; the producer itself declines unsafe shapes.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UnwrapElseAfterExitFix(context: context),
  ];
}
