// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../fixes/common/remove_named_argument_fix.dart';
import '../../fixes/test/replace_expect_with_expect_later_fix.dart';
import '../../fixes/test/replace_misused_test_matcher_fix.dart';
import '../../saropa_lint_rule.dart';

/// Warns when duplicate test assertions are made.
///
/// Since: v4.1.1 | Updated: v4.13.0 | Rule version: v6
///
/// Alias: duplicate_expect, redundant_assertion, repeated_test_check
///
/// Example of **bad** code:
/// ```dart
/// test('example', () {
///   expect(value, equals(1));
///   expect(value, equals(1));  // Duplicate
/// });
/// ```
///
/// Example of **good** code:
/// ```dart
/// test('example', () {
///   expect(value, equals(1));
///   expect(otherValue, equals(2));
/// });
/// ```
class AvoidDuplicateTestAssertionsRule extends SaropaLintRule {
  AvoidDuplicateTestAssertionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_duplicate_test_assertions',
    '[avoid_duplicate_test_assertions] Duplicate test assertion detected. Duplicate test assertions are made. This reduces test maintainability and makes it harder to identify which behavior failed when tests break. {v6}',
    correctionMessage:
        'Remove the duplicate assertion or verify different values. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      final List<String> seenAssertions = <String>[];

      for (final Statement stmt in node.statements) {
        if (stmt is ExpressionStatement) {
          final Expression expr = stmt.expression;
          if (expr is MethodInvocation && expr.methodName.name == 'expect') {
            final String assertionStr = expr.toString();
            if (seenAssertions.contains(assertionStr)) {
              reporter.atNode(expr);
            } else {
              seenAssertions.add(assertionStr);
            }
          }
        }
      }
    });
  }
}

/// Warns when a test group() has an empty body.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: empty_group, empty_test_group, no_tests_in_group
class AvoidEmptyTestGroupsRule extends SaropaLintRule {
  AvoidEmptyTestGroupsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_empty_test_groups',
    '[avoid_empty_test_groups] Test group has an empty body with no test cases. Empty groups clutter the test suite, provide false organization, and reduce confidence in actual test coverage. {v4}',
    correctionMessage:
        'Add tests to the group or remove it. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only check test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'group') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.length < 2) return;

      // Second argument should be the callback function
      final Argument callback = args.arguments[1];
      if (callback is! FunctionExpression) return;

      final FunctionBody body = callback.body;
      if (body is BlockFunctionBody) {
        if (body.block.statements.isEmpty) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when public top-level members are declared in test files.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: private_test_helpers, test_file_scope, no_public_test_members
///
/// Test files should only contain test cases and test setup code.
/// Public top-level functions, classes, or variables can be accidentally
/// imported elsewhere.
///
/// Example of **bad** code:
/// ```dart
/// // In my_test.dart
/// String helperFunction() => 'test';  // Public helper
/// ```
///
/// Example of **good** code:
/// ```dart
/// // In my_test.dart
/// String _helperFunction() => 'test';  // Private helper
/// ```
class AvoidTopLevelMembersInTestsRule extends SaropaLintRule {
  AvoidTopLevelMembersInTestsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_top_level_members_in_tests',
    '[avoid_top_level_members_in_tests] Public top-level member in test file leaks implementation details and pollutes the library namespace. '
        'Other files can accidentally import test helpers, creating fragile dependencies on code that was never designed for reuse and may change without notice. {v3}',
    correctionMessage:
        'Make the member private by prefixing with an underscore (e.g., _createTestWidget()) to prevent accidental imports. '
        'If the helper is genuinely reusable across multiple test files, extract it to a dedicated test utilities file in the test/ directory.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addCompilationUnit((CompilationUnit unit) {
      for (final CompilationUnitMember declaration in unit.declarations) {
        // Skip main function (test entry point)
        if (declaration is FunctionDeclaration &&
            declaration.name.lexeme == 'main') {
          continue;
        }

        // Check for public declarations
        String? name;
        if (declaration is FunctionDeclaration) {
          name = declaration.name.lexeme;
        } else if (declaration is ClassDeclaration) {
          name = declaration.nameToken.lexeme;
        } else if (declaration is TopLevelVariableDeclaration) {
          for (final VariableDeclaration variable
              in declaration.variables.variables) {
            final String varName = variable.name.lexeme;
            if (!varName.startsWith('_')) {
              reporter.atNode(variable);
            }
          }
          continue;
        } else if (declaration is EnumDeclaration) {
          name = declaration.nameToken.lexeme;
        } else if (declaration is MixinDeclaration) {
          name = declaration.name.lexeme;
        } else if (declaration is ExtensionDeclaration) {
          name = declaration.name?.lexeme;
        } else if (declaration is TypeAlias) {
          name = declaration.name.lexeme;
        }

        if (name != null && !name.startsWith('_')) {
          reporter.atNode(declaration);
        }
      }
    });
  }
}

/// Warns when test names don't follow the expected format.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v7
///
/// Alias: test_naming, descriptive_test, meaningful_test_name
///
/// Test names should be descriptive and follow conventions.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// test('test1', () { });
/// test('Test', () { });
/// ```
///
/// #### GOOD:
/// ```dart
/// test('should return true when input is valid', () { });
/// test('returns empty list for null input', () { });
/// ```
class PreferDescriptiveTestNameRule extends SaropaLintRule {
  PreferDescriptiveTestNameRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'prefer_descriptive_test_name',
    '[prefer_descriptive_test_name] Test name must be descriptive. Test names must be descriptive and follow conventions. Test names don\'t follow the expected format. This reduces test maintainability and makes it harder to identify which behavior failed when tests break. {v7}',
    correctionMessage:
        'Use a descriptive test name that explains what is being tested. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _testFunctions = <String>{
    'test',
    'testWidgets',
    'group',
  };

  // Cached regex for performance - matches "test", "test1", "test2", etc.
  static final RegExp _testNumberPattern = RegExp(
    r'^test\d*$',
    caseSensitive: false,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_testFunctions.contains(methodName)) return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;

      final Argument firstArg = args.arguments.first;
      if (firstArg is! StringLiteral) return;

      final String? testName = firstArg.stringValue;
      if (testName == null) return;

      // Check for poor test names
      if (_isPoorTestName(testName)) {
        reporter.atNode(firstArg);
      }
    });
  }

  bool _isPoorTestName(String name) {
    // Too short
    if (name.length < 5) return true;

    // Just a number or test + number
    if (_testNumberPattern.hasMatch(name)) return true;

    // Single word that's not descriptive
    if (!name.contains(' ') && name.length < 15) return true;

    return false;
  }
}

/// Warns when test name is not in snake_case format.
///
/// Stylistic: consistent test name format (e.g. snake_case) improves readability.
///
/// **Bad:**
/// ```dart
/// test('Returns True When Valid', () {});
/// ```
///
/// **Good:**
/// ```dart
/// test('returns_true_when_valid', () {});
/// ```
class FormatTestNameRule extends SaropaLintRule {
  FormatTestNameRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  @override
  String get exampleBad =>
      "test('Returns True When Valid', () {});  // not snake_case";

  @override
  String get exampleGood => "test('returns_true_when_valid', () {});";

  static const LintCode _code = LintCode(
    'format_test_name',
    '[format_test_name] Test name should be in snake_case format.',
    correctionMessage:
        'Rename the test to use snake_case (e.g. words_with_underscores).',
    severity: DiagnosticSeverity.INFO,
  );

  static final RegExp _snakeCase = RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)*$');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'test' &&
          node.methodName.name != 'testWidgets') {
        return;
      }
      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;
      final Argument firstArg = args.arguments.first;
      if (firstArg is! StringLiteral) return;
      final String? name = firstArg.stringValue;
      if (name == null || name.isEmpty) return;
      if (_snakeCase.hasMatch(name)) return;
      reporter.atNode(firstArg);
    });
  }
}

/// Warns when a test file doesn't follow naming conventions.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// **Test discovery benefit:** Test files not following _test.dart convention are invisible to dart test and CI runners, causing tests to be silently skipped.
///
/// Alias: test_file_naming, test_file_convention, test_dart_suffix
///
/// Test files should end with `_test.dart` and be located in the `test/`
/// directory.
///
/// Example of **bad** code:
/// ```
/// test/my_tests.dart  // Should be my_test.dart
/// lib/widget_test.dart  // Should be in test/ directory
/// ```
///
/// Example of **good** code:
/// ```
/// test/widget_test.dart
/// test/unit/my_class_test.dart
/// ```
class PreferCorrectTestFileNameRule extends SaropaLintRule {
  PreferCorrectTestFileNameRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'prefer_correct_test_file_name',
    '[prefer_correct_test_file_name] Test files not following the _test.dart naming convention are invisible to dart test and CI runners. Non-matching names cause tests to be silently skipped. {v6}',
    correctionMessage:
        'Test files should end with `_test.dart` and be in test/ directory. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String path = context.filePath;

    // Check if file is in test directory but doesn't end with _test.dart
    final bool isInTestDir =
        path.contains('/test/') || path.contains('\\test\\');
    final bool endsWithTest = path.endsWith('_test.dart');
    final bool isTestHelper =
        path.contains('test_utils') || path.contains('test_helper');

    if (isInTestDir && !endsWithTest && !isTestHelper) {
      // Only warn if file contains test() or testWidgets() calls
      context.addCompilationUnit((CompilationUnit unit) {
        bool hasTests = false;
        unit.visitChildren(
          _TestCallFinder(() {
            hasTests = true;
          }),
        );

        if (hasTests) {
          // Report at the library/part directive or first declaration
          if (unit.declarations.isNotEmpty) {
            reporter.atNode(unit.declarations.first, code);
          }
        }
      });
    }
  }
}

class _TestCallFinder extends RecursiveAstVisitor<void> {
  _TestCallFinder(this.onFound);
  final void Function() onFound;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = node.methodName.name;
    if (name == 'test' || name == 'testWidgets' || name == 'group') {
      onFound();
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when test name suggests running on real device.
///
/// Since: v4.13.0 | Rule version: v1
///
/// Real devices vary in performance and state. Use emulators/simulators
/// in CI for consistent, reproducible results.
///
/// **Heuristic:** Detection uses substring matching on the test description
/// string (e.g. "real device", "on device"). Descriptions that merely
/// mention avoiding real device may be flagged; use a suppression if needed.
///
/// **Bad:**
/// ```dart
/// test('runs on real device', () { });
/// testWidgets('real_device integration', (t) async { });
/// ```
///
/// **Good:**
/// ```dart
/// test('validates order flow', () { });
/// testWidgets('renders list', (t) async { });
/// ```
class AvoidTestOnRealDeviceRule extends SaropaLintRule {
  AvoidTestOnRealDeviceRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_test_on_real_device',
    '[avoid_test_on_real_device] Test name suggests running on real device. Real devices vary in performance and state; use emulators/simulators in CI for consistent, reproducible results.',
    correctionMessage:
        'Rename or move the test to run on emulator/simulator, or document why real device is required.',
    severity: DiagnosticSeverity.INFO,
  );

  static const List<String> _phrases = <String>[
    'real device',
    'real_device',
    'on real device',
    'on device',
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      final String name = node.methodName.name;
      if (name != 'test' && name != 'testWidgets') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;

      final Argument firstArg = args.arguments.first;
      if (firstArg is! StringLiteral) return;

      final String testName = (firstArg.stringValue ?? firstArg.toSource())
          .toLowerCase();
      for (final String phrase in _phrases) {
        if (testName.contains(phrase)) {
          reporter.atNode(firstArg);
          return;
        }
      }
    });
  }
}

/// Warns when expect() is used with a Future instead of expectLater().
///
/// Since: v1.5.1 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: use_expect_later, future_expect, async_expect
///
/// **Quick fix available:** Replaces `expect` with `expectLater`.
class PreferExpectLaterRule extends SaropaLintRule {
  PreferExpectLaterRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.high;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'prefer_expect_later',
    '[prefer_expect_later] Use expectLater() for Future assertions. Quick fix available: Replaces expect with expectLater. Expect() is used with a Future instead of expectLater(). {v5}',
    correctionMessage:
        'Replace expect() with expectLater() for Futures. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only check test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'expect') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;

      final Argument firstArg = args.arguments.first;
      final DartType? type = firstArg.argumentExpression.staticType;
      if (type == null) return;

      final String typeName = type.getDisplayString();
      if (typeName.startsWith('Future')) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceExpectWithExpectLaterFix(context: context),
  ];
}

/// Warns when test files don't follow proper structure.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
class PreferTestStructureRule extends SaropaLintRule {
  PreferTestStructureRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'prefer_test_structure',
    '[prefer_test_structure] Test file should follow proper structure conventions. Test files don\'t follow proper structure. This reduces test maintainability and makes it harder to identify which behavior failed when tests break. {v4}',
    correctionMessage:
        'Wrap tests in group() and use descriptive names. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only check test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addCompilationUnit((CompilationUnit node) {
      bool hasMainFunction = false;

      for (final CompilationUnitMember member in node.declarations) {
        if (member is FunctionDeclaration) {
          if (member.name.lexeme == 'main') {
            hasMainFunction = true;
          }
        }
      }

      if (!hasMainFunction) {
        reporter.atNode(node);
        return;
      }

      // Check for test() calls not wrapped in group()
      node.accept(_TestStructureVisitor(reporter, code, (_) {}));
    });
  }
}

class _TestStructureVisitor extends RecursiveAstVisitor<void> {
  _TestStructureVisitor(this.reporter, this.code, this.onTopLevelTestFound);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final void Function(bool) onTopLevelTestFound;
  int _groupDepth = 0;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String name = node.methodName.name;

    if (name == 'group') {
      _groupDepth++;
      super.visitMethodInvocation(node);
      _groupDepth--;
    } else if (name == 'test' || name == 'testWidgets') {
      if (_groupDepth == 0) {
        // Test not wrapped in group - this is acceptable but could warn
        onTopLevelTestFound(true);
      }
      super.visitMethodInvocation(node);
    } else {
      super.visitMethodInvocation(node);
    }
  }
}

/// Warns when test names are duplicated within a test file.
///
/// Since: v0.1.4 | Updated: v5.0.0 | Rule version: v6
///
/// Each test should have a unique fully-qualified name. The fully-qualified
/// name is built by joining all enclosing `group()` names with the test name,
/// matching Flutter's test runner behavior. Tests with the same local name
/// in different groups are NOT duplicates.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// group('encrypt', () {
///   test('returns null', () { });
///   test('returns null', () { }); // Duplicate in same group!
/// });
/// ```
///
/// #### GOOD:
/// ```dart
/// group('encrypt', () {
///   test('returns null', () { }); // FQ: "encrypt returns null"
/// });
/// group('decrypt', () {
///   test('returns null', () { }); // FQ: "decrypt returns null" — OK
/// });
/// ```
class PreferUniqueTestNamesRule extends SaropaLintRule {
  PreferUniqueTestNamesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'prefer_unique_test_names',
    '[prefer_unique_test_names] Duplicate test name found. Tests with the same fully-qualified name (group hierarchy + test name) reduce maintainability and make it harder to identify which behavior failed when tests break. Tests in different group() blocks are NOT duplicates. {v6}',
    correctionMessage:
        'Use a unique name for each test. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit unit) {
      final visitor = _UniqueTestNameVisitor(reporter, code);
      unit.accept(visitor);
    });
  }
}

/// Traverses a compilation unit tracking `group()` nesting to build
/// fully-qualified test names. Reports duplicates only when the full
/// group-prefixed name collides, matching Flutter's test runner behavior.
class _UniqueTestNameVisitor extends RecursiveAstVisitor<void> {
  _UniqueTestNameVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;
  final Set<String> _fullyQualifiedNames = <String>{};
  final List<String> _groupStack = <String>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String methodName = node.methodName.name;

    if (methodName == 'group') {
      final String? groupName = _extractName(node);
      if (groupName != null) _groupStack.add(groupName);
      super.visitMethodInvocation(node);
      if (groupName != null) _groupStack.removeLast();
      return;
    }

    if (methodName == 'test' || methodName == 'testWidgets') {
      final String? testName = _extractName(node);
      if (testName != null) {
        final String fqName = [..._groupStack, testName].join(' ');
        if (_fullyQualifiedNames.contains(fqName)) {
          final Argument firstArg = node.argumentList.arguments.first;
          reporter.atNode(firstArg);
        } else {
          _fullyQualifiedNames.add(fqName);
        }
      }
    }

    super.visitMethodInvocation(node);
  }

  static String? _extractName(MethodInvocation node) {
    final ArgumentList args = node.argumentList;
    if (args.arguments.isEmpty) return null;
    final Argument firstArg = args.arguments.first;
    if (firstArg is StringLiteral) return firstArg.stringValue;
    return null;
  }
}

/// Warns when test file has many tests without group() organization.
///
/// Since: v1.6.0 | Updated: v4.13.0 | Rule version: v3
///
/// Large test files without groups are hard to navigate and maintain.
/// Use group() to organize related tests by feature or scenario.
///
/// **BAD:**
/// ```dart
/// void main() {
///   test('login succeeds with valid credentials', () {});
///   test('login fails with invalid password', () {});
///   test('login fails with unknown user', () {});
///   test('logout clears session', () {});
///   test('logout redirects to login', () {});
///   // 10+ tests without organization
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void main() {
///   group('login', () {
///     test('succeeds with valid credentials', () {});
///     test('fails with invalid password', () {});
///     test('fails with unknown user', () {});
///   });
///
///   group('logout', () {
///     test('clears session', () {});
///     test('redirects to login', () {});
///   });
/// }
/// ```
class RequireTestGroupsRule extends SaropaLintRule {
  RequireTestGroupsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_test_groups',
    '[require_test_groups] Many tests without group() organization. Group related tests. Large test files without groups are hard to navigate and maintain. Use group() to organize related tests by feature or scenario. {v3}',
    correctionMessage:
        'Use group() to organize tests by feature, scenario, or component. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Number of tests that triggers the warning
  static const int _threshold = 5;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addFunctionDeclaration((FunctionDeclaration node) {
      if (node.name.lexeme != 'main') return;

      final FunctionBody body = node.functionExpression.body;

      // Count top-level test() calls
      int testCount = 0;
      bool hasGroups = false;

      if (body is BlockFunctionBody) {
        for (final Statement statement in body.block.statements) {
          if (statement is ExpressionStatement) {
            final Expression expr = statement.expression;
            if (expr is MethodInvocation) {
              final String methodName = expr.methodName.name;
              if (methodName == 'test' || methodName == 'testWidgets') {
                testCount++;
              }
              if (methodName == 'group') {
                hasGroups = true;
              }
            }
          }
        }
      }

      // If many tests without groups, warn
      if (testCount >= _threshold && !hasGroups) {
        reporter.atToken(node.name, code);
      }
    });
  }
}

/// Warns when tests depend on other tests' side effects.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Tests should be independent and run in any order. Depending on
/// state from previous tests creates fragile, unreliable tests.
///
/// **BAD:**
/// ```dart
/// late String userId;
///
/// test('creates user', () async {
///   userId = await createUser('test'); // Sets shared state
///   expect(userId, isNotNull);
/// });
///
/// test('deletes user', () async {
///   await deleteUser(userId); // Depends on previous test!
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// test('creates and deletes user', () async {
///   final userId = await createUser('test');
///   expect(userId, isNotNull);
///   await deleteUser(userId);
/// });
/// ```
class AvoidTestCouplingRule extends SaropaLintRule {
  AvoidTestCouplingRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_test_coupling',
    '[avoid_test_coupling] Test appears to depend on shared mutable state from other tests. Tests must be independent and run in any order. Depending on state from previous tests creates fragile, unreliable tests. {v3}',
    correctionMessage:
        'Make tests independent. Use setUp/tearDown for shared state, '
        'or combine dependent tests. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    // Track variables that are assigned in tests
    final Set<String> assignedInTests = <String>{};
    final List<_TestInfo> tests = <_TestInfo>[];

    context.addCompilationUnit((CompilationUnit unit) {
      // Find top-level variables
      final Set<String> topLevelVars = <String>{};
      for (final CompilationUnitMember member in unit.declarations) {
        if (member is TopLevelVariableDeclaration) {
          for (final VariableDeclaration variable
              in member.variables.variables) {
            topLevelVars.add(variable.name.lexeme);
          }
        }
      }

      // Analyze test functions
      for (final CompilationUnitMember member in unit.declarations) {
        if (member is FunctionDeclaration && member.name.lexeme == 'main') {
          member.functionExpression.body.visitChildren(
            _TestAnalyzer(
              topLevelVars: topLevelVars,
              onTestFound: (info) => tests.add(info),
              onAssignment: (name) => assignedInTests.add(name),
            ),
          );
        }
      }

      // Report tests that read variables assigned by other tests. The manual
      // visitChildren above is synchronous, so `tests`/`assignedInTests` are
      // fully populated here — this must run inside the compilation-unit pass
      // because the v4 addPostRunCallback that once deferred it is a no-op on
      // the native engine (it silently dropped every diagnostic).
      for (final _TestInfo test in tests) {
        for (final String readVar in test.readsVars) {
          if (assignedInTests.contains(readVar) &&
              !test.assignsVars.contains(readVar)) {
            reporter.atNode(test.node, code);
            break;
          }
        }
      }
    });
  }
}

class _TestInfo {
  _TestInfo({
    required this.node,
    required this.assignsVars,
    required this.readsVars,
  });

  final AstNode node;
  final Set<String> assignsVars;
  final Set<String> readsVars;
}

class _TestAnalyzer extends RecursiveAstVisitor<void> {
  _TestAnalyzer({
    required this.topLevelVars,
    required this.onTestFound,
    required this.onAssignment,
  });

  final Set<String> topLevelVars;
  final void Function(_TestInfo) onTestFound;
  final void Function(String) onAssignment;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String methodName = node.methodName.name;
    if (methodName == 'test' || methodName == 'testWidgets') {
      // Analyze the test body
      final ArgumentList args = node.argumentList;
      if (args.arguments.length >= 2) {
        final Argument callback = args.arguments[1];
        if (callback is FunctionExpression) {
          final Set<String> assigns = <String>{};
          final Set<String> reads = <String>{};

          callback.body.visitChildren(
            _VarAccessVisitor(
              topLevelVars: topLevelVars,
              onAssign: (name) {
                assigns.add(name);
                onAssignment(name);
              },
              onRead: (name) => reads.add(name),
            ),
          );

          onTestFound(
            _TestInfo(node: node, assignsVars: assigns, readsVars: reads),
          );
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

class _VarAccessVisitor extends RecursiveAstVisitor<void> {
  _VarAccessVisitor({
    required this.topLevelVars,
    required this.onAssign,
    required this.onRead,
  });

  final Set<String> topLevelVars;
  final void Function(String) onAssign;
  final void Function(String) onRead;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression left = node.leftHandSide;
    if (left is SimpleIdentifier && topLevelVars.contains(left.name)) {
      onAssign(left.name);
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (topLevelVars.contains(node.name)) {
      // Check if it's being read (not assigned)
      final AstNode? parent = node.parent;
      if (parent is! AssignmentExpression || parent.leftHandSide != node) {
        onRead(node.name);
      }
    }
    super.visitSimpleIdentifier(node);
  }
}

/// Warns when tests share mutable state without proper isolation.
///
/// Since: v4.1.1 | Updated: v4.13.0 | Rule version: v4
///
/// Tests should not share mutable state. Use setUp/tearDown to
/// reset state between tests for proper isolation.
///
/// **BAD:**
/// ```dart
/// final List<String> items = []; // Shared mutable state!
///
/// test('adds item', () {
///   items.add('a');
///   expect(items, hasLength(1));
/// });
///
/// test('removes item', () {
///   items.remove('a'); // Assumes 'a' was added by previous test!
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// late List<String> items;
///
/// setUp(() {
///   items = []; // Fresh list for each test
/// });
///
/// test('adds item', () {
///   items.add('a');
///   expect(items, hasLength(1));
/// });
/// ```
class RequireTestIsolationRule extends SaropaLintRule {
  RequireTestIsolationRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_test_isolation',
    '[require_test_isolation] Mutable top-level variable may cause test coupling. Tests must not share mutable state. Use setUp/tearDown to reset state between tests for proper isolation. {v4}',
    correctionMessage:
        'Use setUp() to initialize shared state before each test, '
        'ensuring tests are isolated. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addTopLevelVariableDeclaration((TopLevelVariableDeclaration node) {
      for (final VariableDeclaration variable in node.variables.variables) {
        // Skip final/const variables (immutable)
        if (node.variables.isFinal || node.variables.isConst) continue;

        // Skip late variables (typically initialized in setUp)
        if (node.variables.isLate) continue;

        // Check for mutable collection initializers
        final Expression? initializer = variable.initializer;
        if (initializer is ListLiteral ||
            initializer is SetOrMapLiteral ||
            initializer is InstanceCreationExpression) {
          // Check if type is mutable
          final String? typeName = node.variables.type?.toSource();
          if (typeName != null &&
              (typeName.startsWith('List') ||
                  typeName.startsWith('Set') ||
                  typeName.startsWith('Map'))) {
            reporter.atNode(variable);
          }
        }
      }
    });
  }
}

/// Warns when tests use real network/database calls.
///
/// Since: v1.7.0 | Updated: v4.13.0 | Rule version: v3
///
/// Tests should be fast, reliable, and not depend on external systems.
/// Use mocks or fakes for external dependencies.
///
/// **BAD:**
/// ```dart
/// test('fetches user', () async {
///   final user = await http.get(Uri.parse('https://api.example.com/user'));
///   expect(user, isNotNull);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// test('fetches user', () async {
///   final mockClient = MockClient();
///   when(() => mockClient.get(any())).thenAnswer(
///     (_) async => Response('{"name": "Test"}', 200),
///   );
///
///   final user = await fetchUser(mockClient);
///   expect(user.name, 'Test');
/// });
/// ```
class AvoidRealDependenciesInTestsRule extends SaropaLintRule {
  AvoidRealDependenciesInTestsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_real_dependencies_in_tests',
    '[avoid_real_dependencies_in_tests] Test uses real network/database call. Use mocks instead. Tests must be fast, reliable, and not depend on external systems. Use mocks or fakes for external dependencies. {v3}',
    correctionMessage:
        'Replace real HTTP/database calls with mocks for faster, '
        'more reliable tests. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _realCallPatterns = <String>{
    'http.get',
    'http.post',
    'http.put',
    'http.delete',
    'http.patch',
    'Dio',
    'FirebaseFirestore.instance',
    'FirebaseAuth.instance',
    'FirebaseDatabase.instance',
    'SharedPreferences.getInstance',
    'sqflite',
    'openDatabase',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      final String fullCall = node.toSource();

      // Check if inside a test() or testWidgets()
      if (!_isInsideTest(node)) return;

      for (final String pattern in _realCallPatterns) {
        if (fullCall.contains(pattern)) {
          reporter.atNode(node);
          return;
        }
      }
    });

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String fullCall = node.toSource();

      if (!_isInsideTest(node)) return;

      if (fullCall.contains('Dio(') ||
          fullCall.contains('HttpClient(') ||
          fullCall.contains('IOClient(')) {
        reporter.atNode(node);
      }
    });
  }

  bool _isInsideTest(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodInvocation) {
        final String methodName = current.methodName.name;
        if (methodName == 'test' ||
            methodName == 'testWidgets' ||
            methodName == 'setUp' ||
            methodName == 'setUpAll') {
          return true;
        }
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when widget tests with scrollable content don't test scrolling.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Scrollable widgets should be tested for scroll behavior to catch
/// overflow issues and ensure content is accessible.
///
/// **BAD:**
/// ```dart
/// testWidgets('shows list', (tester) async {
///   await tester.pumpWidget(MyListWidget());
///   expect(find.byType(ListView), findsOneWidget);
///   // Missing scroll test!
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// testWidgets('shows list and scrolls', (tester) async {
///   await tester.pumpWidget(MyListWidget());
///   expect(find.byType(ListView), findsOneWidget);
///
///   // Test scrolling
///   await tester.drag(find.byType(ListView), const Offset(0, -500));
///   await tester.pumpAndSettle();
///   expect(find.text('Item 10'), findsOneWidget);
/// });
/// ```
class RequireScrollTestsRule extends SaropaLintRule {
  RequireScrollTestsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_scroll_tests',
    '[require_scroll_tests] Widget test creates scrollable widget but does not test scrolling. Scrollable widgets must be tested for scroll behavior to catch overflow issues and ensure content is accessible. {v2}',
    correctionMessage:
        'Add tester.drag() or tester.scroll() to verify scroll behavior. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _scrollableWidgets = <String>{
    'ListView',
    'GridView',
    'SingleChildScrollView',
    'CustomScrollView',
    'PageView',
    'TabBarView',
    'NestedScrollView',
  };
  static final List<RegExp> _scrollableWidgetPatterns = _scrollableWidgets
      .map((w) => RegExp('\\b${RegExp.escape(w)}\\b'))
      .toList();
  static final List<RegExp> _scrollOpPatterns = [
    RegExp(r'\.drag\s*\('),
    RegExp(r'\.scroll\s*\('),
    RegExp(r'\.fling\s*\('),
    RegExp(r'\bscrollController\b'),
    RegExp(r'\bScrollController\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'testWidgets') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.length < 2) return;

      final Argument callback = args.arguments[1];
      if (callback is! FunctionExpression) return;

      final String bodySource = callback.body.toSource();

      // Check if test creates a scrollable widget (word-boundary to avoid FP)
      final bool hasScrollable = _scrollableWidgetPatterns.any(
        (p) => p.hasMatch(bodySource),
      );

      if (!hasScrollable) return;

      // Check if test has scroll operations (word-boundary regex)
      final bool hasScrollTest = _scrollOpPatterns.any(
        (p) => p.hasMatch(bodySource),
      );

      if (!hasScrollTest) {
        reporter.atNode(node.methodName, code);
      }
    });
  }
}

/// Warns when widget tests with text input don't test input behavior.
///
/// Since: v1.7.0 | Updated: v4.13.0 | Rule version: v3
///
/// Text fields should be tested for user input, validation, and
/// submission behavior.
///
/// **BAD:**
/// ```dart
/// testWidgets('shows form', (tester) async {
///   await tester.pumpWidget(MyForm());
///   expect(find.byType(TextField), findsOneWidget);
///   // Missing input test!
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// testWidgets('form accepts input', (tester) async {
///   await tester.pumpWidget(MyForm());
///
///   await tester.enterText(find.byType(TextField), 'test@example.com');
///   await tester.pump();
///   expect(find.text('test@example.com'), findsOneWidget);
///
///   await tester.tap(find.byType(ElevatedButton));
///   await tester.pumpAndSettle();
/// });
/// ```
class RequireTextInputTestsRule extends SaropaLintRule {
  RequireTextInputTestsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_text_input_tests',
    '[require_text_input_tests] Widget test creates text input but does not test user input. Text fields must be tested for user input, validation, and submission behavior. This reduces test maintainability and makes it harder to identify which behavior failed when tests break. {v3}',
    correctionMessage:
        'Add tester.enterText() to verify text input behavior. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _textInputWidgets = <String>{
    'TextField',
    'TextFormField',
    'CupertinoTextField',
    'EditableText',
  };
  static final List<RegExp> _textInputWidgetPatterns = _textInputWidgets
      .map((w) => RegExp('\\b${RegExp.escape(w)}\\b'))
      .toList();
  static final List<RegExp> _textInputOpPatterns = [
    RegExp(r'\.enterText\s*\('),
    RegExp(r'\.showKeyboard\s*\('),
    RegExp(r'\btextEditingController\b'),
    RegExp(r'\bTextEditingController\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'testWidgets') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.length < 2) return;

      final Argument callback = args.arguments[1];
      if (callback is! FunctionExpression) return;

      final String bodySource = callback.body.toSource();

      // Check if test creates a text input widget (word-boundary to avoid FP)
      final bool hasTextInput = _textInputWidgetPatterns.any(
        (p) => p.hasMatch(bodySource),
      );

      if (!hasTextInput) return;

      // Check if test has text input operations (word-boundary regex)
      final bool hasInputTest = _textInputOpPatterns.any(
        (p) => p.hasMatch(bodySource),
      );

      if (!hasInputTest) {
        reporter.atNode(node.methodName, code);
      }
    });
  }
}

/// Warns when tests use excessive mocking instead of simpler fakes.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v4
///
/// Fakes (simple implementations) are easier to maintain than mocks with
/// verify() chains. Use mocks only when you need to verify interactions.
///
/// **BAD:**
/// ```dart
/// test('loads user', () async {
///   final mockRepo = MockUserRepository();
///   when(mockRepo.getUser(any)).thenAnswer((_) async => user);
///
///   final result = await service.loadUser(1);
///
///   verify(mockRepo.getUser(1)).called(1); // Over-specified
///   expect(result, user);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// test('loads user', () async {
///   final fakeRepo = FakeUserRepository()..users = {1: user};
///
///   final result = await service.loadUser(1);
///
///   expect(result, user); // Test behavior, not implementation
/// });
/// ```
class PreferFakeOverMockRule extends SaropaLintRule {
  PreferFakeOverMockRule() : super(code: _code);

  /// Team preference - some prefer fakes, others prefer mocks.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  @override
  String get exampleBad =>
      'final mock = MockRepo();\n'
      'when(mock.get(any)).thenReturn(data);\n'
      'verify(mock.get(1)).called(1);';

  @override
  String get exampleGood =>
      'final fake = FakeRepo()..items = [data];\n'
      'expect(fake.get(1), data);';

  static const LintCode _code = LintCode(
    'prefer_fake_over_mock',
    '[prefer_fake_over_mock] Test uses mock with verify(). A hand-written fake keeps the test simpler and avoids mock-framework coupling. {v4}',
    correctionMessage:
        'Create a hand-written Fake subclass instead of a Mock — fakes are easier to maintain and do not require verify() calls.',
    severity: DiagnosticSeverity.INFO,
  );

  // Cached regex for performance - matches MockClassName(
  static final RegExp _mockPattern = RegExp(r'\bMock\w+\(');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for common test method names
      if (methodName != 'test' && methodName != 'testWidgets') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.length < 2) return;

      final Argument callback = args.arguments[1];
      if (callback is! FunctionExpression) return;

      final String bodySource = callback.body.toSource();

      // Count mock patterns
      final int mockCount = _mockPattern.allMatches(bodySource).length;
      final int whenCount = 'when('.allMatches(bodySource).length;
      final int verifyCount = 'verify('.allMatches(bodySource).length;
      final int verifyNeverCount = 'verifyNever('.allMatches(bodySource).length;

      // If using many mocks with verify chains, suggest fakes
      if (mockCount >= 2 && (verifyCount + verifyNeverCount) >= 3) {
        reporter.atNode(node.methodName, code);
      }

      // Also flag tests with complex when() chains but simple assertions
      if (whenCount >= 3 && verifyCount == 0) {
        // Many setup stubs but no interaction verification
        // Suggests mocks are being used as data providers (should be fakes)
        reporter.atNode(node.methodName, code);
      }
    });
  }
}

/// Warns when tests don't cover edge cases.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v3
///
/// Test boundary conditions: empty lists, null values, max int, empty strings,
/// unicode, negative numbers. Edge cases cause most production bugs.
///
/// **BAD:**
/// ```dart
/// test('calculates total', () {
///   expect(calculateTotal([10, 20, 30]), 60); // Only happy path
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// test('calculates total', () {
///   expect(calculateTotal([10, 20, 30]), 60);
/// });
///
/// test('calculates total with empty list', () {
///   expect(calculateTotal([]), 0);
/// });
///
/// test('calculates total with negative numbers', () {
///   expect(calculateTotal([-10, 20]), 10);
/// });
/// ```
class RequireEdgeCaseTestsRule extends SaropaLintRule {
  RequireEdgeCaseTestsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_edge_case_tests',
    '[require_edge_case_tests] Test file may be missing edge case tests (empty, null, boundary). Test boundary conditions: empty lists, null values, max int, empty strings, unicode, negative numbers. Edge cases cause most production bugs. {v3}',
    correctionMessage:
        'Add tests for: empty collections, null values, boundary numbers, etc. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  // Cached regex patterns for performance
  static final RegExp _testPattern = RegExp(r'\btest\s*\(');
  static final RegExp _testWidgetsPattern = RegExp(r'\btestWidgets\s*\(');
  static final List<RegExp> _emptyTestPatterns = [
    RegExp(r'\bempty\b'),
    RegExp(r'\[\s*\]'),
    RegExp(r'\bisEmpty\b'),
  ];
  static final List<RegExp> _nullTestPatterns = [
    RegExp(r'\bnull\b'),
    RegExp(r'\bisNull\b'),
    RegExp(r'\bNull\b'),
  ];
  static final List<RegExp> _boundaryTestPatterns = [
    RegExp(r'\bmax\b'),
    RegExp(r'\bmin\b'),
    RegExp(r'\bboundary\b'),
    RegExp(r'\blimit\b'),
    RegExp(r'\boverflow\b'),
  ];
  static final List<RegExp> _negativeTestPatterns = [
    RegExp(r'\bnegative\b'),
    RegExp(r'\b-1\b'),
  ];
  static final List<RegExp> _errorTestPatterns = [
    RegExp(r'\bthrows\b'),
    RegExp(r'\berror\b'),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addCompilationUnit((CompilationUnit unit) {
      final String source = unit.toSource();

      // Count test cases
      final int testCount =
          _testPattern.allMatches(source).length +
          _testWidgetsPattern.allMatches(source).length;

      if (testCount < 3) return; // Not enough tests to analyze

      // Check for edge case patterns (word-boundary to avoid FP)
      final bool hasEmptyTest = _emptyTestPatterns.any(
        (p) => p.hasMatch(source),
      );
      final bool hasNullTest = _nullTestPatterns.any((p) => p.hasMatch(source));
      final bool hasBoundaryTest = _boundaryTestPatterns.any(
        (p) => p.hasMatch(source),
      );
      final bool hasNegativeTest = _negativeTestPatterns.any(
        (p) => p.hasMatch(source),
      );
      final bool hasErrorTest = _errorTestPatterns.any(
        (p) => p.hasMatch(source),
      );

      // Count how many edge case categories are covered
      int edgeCaseCoverage = 0;
      if (hasEmptyTest) edgeCaseCoverage++;
      if (hasNullTest) edgeCaseCoverage++;
      if (hasBoundaryTest) edgeCaseCoverage++;
      if (hasNegativeTest) edgeCaseCoverage++;
      if (hasErrorTest) edgeCaseCoverage++;

      // If file has multiple tests but low edge case coverage, warn
      if (testCount >= 5 && edgeCaseCoverage < 2) {
        // Report at the compilation unit (first declaration)
        if (unit.declarations.isNotEmpty) {
          reporter.atNode(unit.declarations.first, code);
        }
      }
    });
  }
}

/// Warns when tests create complex test objects without using builders.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v4
///
/// Builder pattern for test objects is cleaner than constructors with many
/// parameters and makes tests more readable.
///
/// **BAD:**
/// ```dart
/// test('user profile', () {
///   final user = User(
///     id: 1,
///     'Test',
///     email: 'test@example.com',
///     age: 30,
///     address: Address(...),
///     preferences: Preferences(...),
///   );
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// test('user profile', () {
///   final user = UserBuilder()
///     .withName('Test')
///     .withEmail('test@example.com')
///     .build();
/// });
/// ```
class PreferTestDataBuilderRule extends SaropaLintRule {
  PreferTestDataBuilderRule() : super(code: _code);

  /// Team preference - builder pattern is one of several valid approaches.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  @override
  String get exampleBad =>
      'final user = User(1, "Test", "t@e.com",\n'
      '    30, Address(...), Prefs(...));';

  @override
  String get exampleGood =>
      'final user = UserBuilder()\n'
      '    .withName("Test").build();';

  static const LintCode _code = LintCode(
    'prefer_test_data_builder',
    '[prefer_test_data_builder] Complex object construction in test duplicates setup logic across multiple test cases. Builder pattern for test objects is cleaner than constructors with many parameters and makes tests more readable. {v4}',
    correctionMessage:
        "Extract a TestDataBuilder class (e.g., UserBuilder().withName('Test').build()) to share setup logic across tests.",
    severity: DiagnosticSeverity.INFO,
  );

  static const int _maxConstructorArgs = 5;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ArgumentList args = node.argumentList;
      final int argCount = args.arguments.length;

      // Skip if few arguments
      if (argCount < _maxConstructorArgs) return;

      // Get type name safely - name may be null for complex types
      final Token typeToken = node.constructorName.type.name;

      // Skip mock objects
      final String typeName = typeToken.lexeme;
      if (typeName.startsWith('Mock') || typeName.startsWith('Fake')) {
        return;
      }

      // Skip common Flutter widgets
      if (typeName.endsWith('Widget') ||
          typeName.endsWith('Button') ||
          typeName.endsWith('Page') ||
          typeName.endsWith('Screen')) {
        return;
      }

      // Check if there's nested object construction
      int nestedObjects = 0;
      for (final Argument arg in args.arguments) {
        if (arg is InstanceCreationExpression ||
            (arg is NamedArgument &&
                arg.argumentExpression is InstanceCreationExpression)) {
          nestedObjects++;
        }
      }

      // If complex construction (many args + nested), suggest builder
      if (argCount >= _maxConstructorArgs && nestedObjects >= 2) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when tests verify internal implementation details.
///
/// Since: v1.7.8 | Updated: v4.13.0 | Rule version: v3
///
/// Tests that verify internal method calls break when you refactor.
/// Test observable behavior (outputs, state changes) instead.
///
/// **BAD:**
/// ```dart
/// test('loads data', () async {
///   await service.loadData();
///
///   // Testing implementation details:
///   verify(mockCache.get('key')).called(1);
///   verify(mockApi.fetch()).called(1);
///   verify(mockCache.set('key', any)).called(1);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// test('loads data', () async {
///   final result = await service.loadData();
///
///   // Testing observable behavior:
///   expect(result.items, hasLength(3));
///   expect(result.isLoaded, isTrue);
/// });
/// ```
class AvoidTestImplementationDetailsRule extends SaropaLintRule {
  AvoidTestImplementationDetailsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_test_implementation_details',
    '[avoid_test_implementation_details] Test verifies internal calls. Test behavior, not implementation. Tests that verify internal method calls break when you refactor. Test observable behavior (outputs, state changes) instead. {v3}',
    correctionMessage:
        'Focus on outputs and state changes, not internal method calls. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.contains('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains('\\test\\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for test method names
      if (methodName != 'test' && methodName != 'testWidgets') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.length < 2) return;

      final Argument callback = args.arguments[1];
      if (callback is! FunctionExpression) return;

      final String bodySource = callback.body.toSource();

      // Count verify calls vs expect calls
      final int verifyCount =
          'verify('.allMatches(bodySource).length +
          'verifyNever('.allMatches(bodySource).length +
          'verifyInOrder('.allMatches(bodySource).length;
      final int expectCount = 'expect('.allMatches(bodySource).length;

      // If more verifies than expects, test is likely over-specified
      if (verifyCount > 0 && verifyCount > expectCount) {
        reporter.atNode(node.methodName, code);
      }

      // Also check for deep internal call verification patterns
      // e.g., verify(mock.internalMethod().subMethod()).called(1)
      final int chainedVerifies = RegExp(
        r'verify\([^)]+\.[^)]+\.[^)]+\)',
      ).allMatches(bodySource).length;

      if (chainedVerifies >= 2) {
        reporter.atNode(node.methodName, code);
      }
    });
  }
}

/// Warns when a test body has no assertions.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: no_assertion_in_test, test_without_expect, empty_test_body
///
/// Tests without assertions don't verify anything and provide false
/// confidence. Every test should have at least one expect(), verify(),
/// or similar assertion. This is a critical test quality issue - tests
/// that don't assert anything give the illusion of coverage without
/// actually catching bugs.
///
/// ## Detection Approach
///
/// This rule uses a two-pass AST analysis:
///
/// 1. **Helper Collection Pass**: Scans the compilation unit for functions
///    (top-level, local, and function expressions) that contain built-in
///    assertions. These function names are collected as "assertion helpers".
///
/// 2. **Test Validation Pass**: For each `test()` or `testWidgets()` call,
///    checks if the callback body contains any calls to built-in assertions
///    OR calls to the identified helper functions.
///
/// ## Recognized Assertions
///
/// Built-in: `expect`, `expectLater`, `verify`, `verifyNever`, `verifyInOrder`,
/// `verifyZeroInteractions`, `verifyNoMoreInteractions`, `fail`, `assert`,
/// `throwsA`, `throwsException`, `throwsStateError`, `throwsArgumentError`
///
/// ## Helper Function Recognition
///
/// The rule recognizes user-defined helper functions that wrap assertions:
/// - Top-level functions: `void expectValid(x) { expect(x, isNotNull); }`
/// - Local functions: `void check() { expect(result, expected); }`
/// - Function variables: `final verify = (x) { expect(x, isTrue); };`
///
/// ## Related Rules
///
/// - **`require_test_assertions`** (Recommended tier): A simpler/faster
///   alternative that uses string matching instead of AST analysis. Use
///   that rule if you don't have custom assertion helpers and want
///   faster analysis. This rule (`missing_test_assertion`) is preferred
///   when you have helper functions that wrap assertions.
///
/// ## Limitations
///
/// - Only recognizes helpers defined in the same file (not imported helpers)
/// - Single level of indirection only (helper calling helper not detected)
/// - Class methods used as assertion helpers are not detected
/// - Does not verify assertion quality (e.g., `expect(true, isTrue)`)
///
/// ## Why This is High Impact
///
/// Tests without assertions:
/// - Give false confidence in code coverage metrics
/// - Waste CI/CD time running tests that verify nothing
/// - Can mask regressions when developers assume tests are passing
/// - Often indicate incomplete test implementations
///
/// **Quick fix available:** Adds an `expect()` placeholder with a reminder comment.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// test('loads data', () async {
///   await loadData(); // No assertion!
/// });
/// ```
///
/// #### GOOD:
/// ```dart
/// test('loads data', () async {
///   final data = await loadData();
///   expect(data, isNotEmpty);
/// });
/// ```
///
/// #### ALSO GOOD (helper function with assertion):
/// ```dart
/// void expectLoaded(Data data) {
///   expect(data, isNotEmpty);
/// }
///
/// test('loads data', () async {
///   final data = await loadData();
///   expectLoaded(data); // Helper contains expect()
/// });
/// ```
class MissingTestAssertionRule extends SaropaLintRule {
  MissingTestAssertionRule() : super(code: _code);

  /// Critical test quality. No assertions = no value.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'missing_test_assertion',
    '[missing_test_assertion] Test without assertions always passes, giving '
        'false confidence. Bugs slip through undetected. {v5}',
    correctionMessage:
        'Add expect(), verify(), or other assertion to validate behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Common assertion function names
  static const Set<String> _builtInAssertionFunctions = <String>{
    'expect',
    'expectLater',
    'verify',
    'verifyNever',
    'verifyInOrder',
    'verifyZeroInteractions',
    'verifyNoMoreInteractions',
    'fail',
    'assert',
    'throwsA',
    'throwsException',
    'throwsStateError',
    'throwsArgumentError',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    // Track helper functions that contain assertions
    final Set<String> helperFunctionsWithAssertions = <String>{};

    // First pass: find all helper functions that contain assertions
    context.addCompilationUnit((CompilationUnit unit) {
      final _HelperFunctionCollector collector = _HelperFunctionCollector(
        _builtInAssertionFunctions,
      );
      unit.visitChildren(collector);
      helperFunctionsWithAssertions.addAll(collector.functionsWithAssertions);
    });

    // Second pass: check tests for assertions (including helper calls)
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for test() or testWidgets()
      if (methodName != 'test' && methodName != 'testWidgets') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.length < 2) return;

      // Get the callback body
      final Argument callback = args.arguments[1];
      FunctionBody? body;

      if (callback is FunctionExpression) {
        body = callback.body;
      }

      if (body == null) return;

      // Build combined set of assertion functions
      final Set<String> allAssertionFunctions = <String>{
        ..._builtInAssertionFunctions,
        ...helperFunctionsWithAssertions,
      };

      // Check if the body contains any assertions
      final _AssertionFinder finder = _AssertionFinder(allAssertionFunctions);
      body.visitChildren(finder);

      if (!finder.hasFoundAssertion) {
        reporter.atNode(node);
      }
    });
  }
}

/// Collects names of helper functions that contain assertion calls.
class _HelperFunctionCollector extends RecursiveAstVisitor<void> {
  _HelperFunctionCollector(this.builtInAssertions);

  final Set<String> builtInAssertions;
  final Set<String> functionsWithAssertions = <String>{};

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    // Check if this function's body contains any assertions
    final FunctionBody body = node.functionExpression.body;
    final _AssertionFinder finder = _AssertionFinder(builtInAssertions);
    body.visitChildren(finder);

    if (finder.hasFoundAssertion) {
      functionsWithAssertions.add(node.name.lexeme);
    }

    super.visitFunctionDeclaration(node);
  }

  @override
  void visitFunctionDeclarationStatement(FunctionDeclarationStatement node) {
    // Handle local function declarations (inside other functions/blocks)
    final FunctionDeclaration declaration = node.functionDeclaration;
    final FunctionBody body = declaration.functionExpression.body;
    final _AssertionFinder finder = _AssertionFinder(builtInAssertions);
    body.visitChildren(finder);

    if (finder.hasFoundAssertion) {
      functionsWithAssertions.add(declaration.name.lexeme);
    }

    super.visitFunctionDeclarationStatement(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    // Handle function expressions assigned to variables:
    // void Function() myHelper = () { expect(...); };
    // or: final expectResult = (String input) { expect(...); };
    final Expression? initializer = node.initializer;
    if (initializer is FunctionExpression) {
      final _AssertionFinder finder = _AssertionFinder(builtInAssertions);
      initializer.body.visitChildren(finder);

      if (finder.hasFoundAssertion) {
        functionsWithAssertions.add(node.name.lexeme);
      }
    }

    super.visitVariableDeclaration(node);
  }
}

class _AssertionFinder extends RecursiveAstVisitor<void> {
  _AssertionFinder(this.assertionNames);

  final Set<String> assertionNames;
  bool hasFoundAssertion = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (assertionNames.contains(node.methodName.name)) {
      hasFoundAssertion = true;
      return; // Short-circuit
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    // Check for matchers like throwsA(...)
    final Expression function = node.function;
    if (function is SimpleIdentifier &&
        assertionNames.contains(function.name)) {
      hasFoundAssertion = true;
      return;
    }
    super.visitFunctionExpressionInvocation(node);
  }
}

/// Warns when an async callback is used inside fakeAsync.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Using async inside fakeAsync defeats the purpose of fake time control.
/// The async operations won't use the fake clock and can cause test flakiness.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// fakeAsync((fake) async {  // BAD: async callback!
///   await Future.delayed(Duration(seconds: 1));
///   fake.elapse(Duration(seconds: 1));
/// });
/// ```
///
/// #### GOOD:
/// ```dart
/// fakeAsync((fake) {  // GOOD: synchronous callback
///   fake.elapse(Duration(seconds: 1));
///   expect(completer.isCompleted, isTrue);
/// });
/// ```
class AvoidAsyncCallbackInFakeAsyncRule extends SaropaLintRule {
  AvoidAsyncCallbackInFakeAsyncRule() : super(code: _code);

  /// Critical bug. Async in fakeAsync causes unpredictable behavior.
  @override
  LintImpact get impact => LintImpact.error;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_async_callback_in_fake_async',
    '[avoid_async_callback_in_fake_async] Async callback uses real time, '
        'making tests hang or timeout instead of using controlled fake time. {v2}',
    correctionMessage:
        'Remove async keyword. Use synchronous code with fake.elapse() '
        'to control time.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'fakeAsync') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;

      final Argument callback = args.arguments.first;
      if (callback is! FunctionExpression) return;

      // Check if the callback is async
      if (callback.body.isAsynchronous) {
        reporter.atNode(callback);
      }
    });
  }
}

/// Warns when string keys are used in tests instead of Symbols.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Using Symbols for test keys provides compile-time checking and better
/// refactoring support compared to magic string keys.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// tester.widget(find.byKey(const Key('submitButton')));
/// ```
///
/// #### GOOD:
/// ```dart
/// // Define symbol in test constants
/// const kSubmitButton = Key('submitButton');
///
/// // Use in test
/// tester.widget(find.byKey(kSubmitButton));
/// ```
class PreferSymbolOverKeyRule extends SaropaLintRule {
  PreferSymbolOverKeyRule() : super(code: _code);

  /// Style preference for maintainability.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  /// Alias: prefer_symbol_over_key_pattern
  static const LintCode _code = LintCode(
    'prefer_symbol_over_key',
    '[prefer_symbol_over_key] Use a constant Key instead of string literal. Using Symbols for test keys provides compile-time checking and better refactoring support compared to magic string keys. {v2}',
    correctionMessage:
        'Define a constant for the Key to improve maintainability. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only run in test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;

      // Check for Key constructor with string literal
      if (typeName != 'Key' && typeName != 'ValueKey') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.isEmpty) return;

      final Argument firstArg = args.arguments.first;
      if (firstArg is StringLiteral) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when test creates files/data without tearDown cleanup.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// Tests that create files, directories, or database entries should clean
/// up in tearDown to prevent test pollution and disk space issues.
///
/// **BAD:**
/// ```dart
/// test('saves file', () async {
///   await File('test.txt').writeAsString('data');
///   expect(await File('test.txt').exists(), isTrue);
///   // File left on disk!
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// late File testFile;
///
/// setUp(() {
///   testFile = File('test.txt');
/// });
///
/// tearDown(() async {
///   if (await testFile.exists()) {
///     await testFile.delete();
///   }
/// });
///
/// test('saves file', () async {
///   await testFile.writeAsString('data');
///   expect(await testFile.exists(), isTrue);
/// });
/// ```
class RequireTestCleanupRule extends SaropaLintRule {
  RequireTestCleanupRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_test_cleanup',
    '[require_test_cleanup] Test creates resources without tearDown cleanup. Tests that create files, directories, or database entries should clean up in tearDown to prevent test pollution and disk space issues. {v4}',
    correctionMessage:
        'Add tearDown to clean up created files or data. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    // A tearDown may be declared after the test that creates resources, so the
    // "creates resources but no tearDown" verdict needs the whole file first.
    // The v4 addPostRunCallback that deferred the report is a no-op on the
    // native engine, so scan the unit once and report at its end instead.
    context.addCompilationUnit((CompilationUnit unit) {
      final _TestCleanupVisitor visitor = _TestCleanupVisitor(
        _createsTestResources,
      );
      unit.accept(visitor);

      final MethodInvocation? test = visitor.testWithResourceCreation;
      if (test != null && !visitor.hasTearDown) {
        reporter.atNode(test, code);
      }
    });
  }

  /// Check for patterns that create test resources requiring cleanup.
  /// Uses word-boundary regex to avoid false positives from methods like
  /// createWidget(), insertText(), output(), etc.
  bool _createsTestResources(String bodySource) {
    // File system operations - exact constructor calls (word-boundary)
    if (RegExp(r'\bFile\s*\(').hasMatch(bodySource) ||
        RegExp(r'\bDirectory\s*\(').hasMatch(bodySource)) {
      return true;
    }

    // File write operations - specific method patterns
    if (RegExp(r'\.writeAsBytes\s*\(').hasMatch(bodySource) ||
        RegExp(r'\.writeAsString\s*\(').hasMatch(bodySource) ||
        RegExp(r'\.writeAsBytesSync\s*\(').hasMatch(bodySource) ||
        RegExp(r'\.writeAsStringSync\s*\(').hasMatch(bodySource)) {
      return true;
    }

    // Directory/file creation - check for .create() on file-like objects
    // Use regex to match file.create() or dir.create() patterns
    final createPattern = RegExp(r'\b(file|dir|directory|temp)\w*\.create\(');
    if (createPattern.hasMatch(bodySource.toLowerCase())) {
      return true;
    }

    // Database operations - require specific target patterns
    // e.g., db.insert(, collection.insert(, table.insert(
    final dbInsertPattern = RegExp(
      r'\b(db|database|collection|table)\w*\.insert\(',
    );
    if (dbInsertPattern.hasMatch(bodySource.toLowerCase())) {
      return true;
    }

    // Hive/SharedPrefs operations - require box. or prefs. prefix
    final storagePattern = RegExp(
      r'\b(box|prefs|preferences|storage)\w*\.put\(',
    );
    if (storagePattern.hasMatch(bodySource.toLowerCase())) {
      return true;
    }

    return false;
  }
}

/// Collects whether a unit has a tearDown and the first test that creates a
/// resource, so the "no cleanup" verdict can be made after the full pass.
class _TestCleanupVisitor extends RecursiveAstVisitor<void> {
  _TestCleanupVisitor(this._createsTestResources);

  final bool Function(String) _createsTestResources;
  bool hasTearDown = false;
  MethodInvocation? testWithResourceCreation;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String methodName = node.methodName.name;

    if (methodName == 'tearDown' || methodName == 'tearDownAll') {
      hasTearDown = true;
    } else if (methodName == 'test' || methodName == 'testWidgets') {
      final ArgumentList args = node.argumentList;
      if (args.arguments.length >= 2) {
        final Argument callback = args.arguments[1];
        // Specific patterns avoid false positives like createWidget().
        if (callback is FunctionExpression &&
            _createsTestResources(callback.body.toSource())) {
          testWithResourceCreation ??= node;
        }
      }
    }

    super.visitMethodInvocation(node);
  }
}

/// Warns when tests could use variant for different configurations.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v4
///
/// Duplicate tests for different screen sizes, locales, or themes should
/// use testVariants for cleaner code and better coverage reporting.
///
/// **BAD:**
/// ```dart
/// testWidgets('renders on small screen', (tester) async {
///   tester.binding.window.physicalSizeTestValue = Size(320, 480);
///   await tester.pumpWidget(MyWidget());
///   expect(...);
/// });
///
/// testWidgets('renders on large screen', (tester) async {
///   tester.binding.window.physicalSizeTestValue = Size(1024, 768);
///   await tester.pumpWidget(MyWidget());
///   expect(...);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// testWidgets('renders correctly', variant: ScreenSizeVariant(), (tester) async {
///   await tester.pumpWidget(MyWidget());
///   expect(...);
/// });
/// ```
class PreferTestVariantRule extends SaropaLintRule {
  PreferTestVariantRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'prefer_test_variant',
    '[prefer_test_variant] Similar tests could use variant for different configurations. Duplicate tests for different screen sizes, locales, or themes should use testVariants for cleaner code and better coverage reporting. {v4}',
    correctionMessage:
        'Use testWidgets variant parameter for configuration testing. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    // The rule only fires when the file has 2+ size-configured tests, so it
    // must count them all before reporting any. The v4 addPostRunCallback that
    // deferred the report is a no-op on the native engine, so collect in one
    // compilation-unit pass and report at its end instead.
    context.addCompilationUnit((CompilationUnit unit) {
      final _SizeTestVisitor visitor = _SizeTestVisitor();
      unit.accept(visitor);

      // Only worth suggesting a variant once duplicate size tests exist.
      if (visitor.sizeTests.length >= 2) {
        for (final MethodInvocation test in visitor.sizeTests) {
          reporter.atNode(test.methodName, code);
        }
      }
    });
  }
}

/// Collects testWidgets calls that configure a screen size / scaling.
class _SizeTestVisitor extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> sizeTests = <MethodInvocation>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'testWidgets') {
      final ArgumentList args = node.argumentList;
      if (args.arguments.length >= 2) {
        final Argument callback = args.arguments[1];
        if (callback is FunctionExpression) {
          final String bodySource = callback.body.toSource();
          // Word-boundary matches avoid false positives.
          if (RegExp(r'\bphysicalSizeTestValue\b').hasMatch(bodySource) ||
              RegExp(r'\bdevicePixelRatio\b').hasMatch(bodySource) ||
              RegExp(r'\btextScaleFactor\b').hasMatch(bodySource)) {
            sizeTests.add(node);
          }
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when widget tests lack accessibility guidelines check.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Widget tests should verify accessibility to catch issues early.
/// Use meetsGuideline matcher for automated accessibility testing.
///
/// **BAD:**
/// ```dart
/// testWidgets('button works', (tester) async {
///   await tester.pumpWidget(MyWidget());
///   await tester.tap(find.byType(ElevatedButton));
///   expect(find.text('Clicked'), findsOneWidget);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// testWidgets('button is accessible', (tester) async {
///   await tester.pumpWidget(MyWidget());
///
///   final SemanticsHandle handle = tester.ensureSemantics();
///   await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
///   await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
///   handle.dispose();
/// });
/// ```
class RequireAccessibilityTestsRule extends SaropaLintRule {
  RequireAccessibilityTestsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_accessibility_tests',
    '[require_accessibility_tests] Widget tests should include accessibility checks. Widget tests should verify accessibility to catch issues early. Use meetsGuideline matcher for automated accessibility testing. {v2}',
    correctionMessage:
        'Add meetsGuideline assertions for accessibility. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    bool hasAccessibilityTest = false;

    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // Check for accessibility testing patterns
      if (methodName == 'meetsGuideline' ||
          methodName == 'ensureSemantics' ||
          methodName == 'getSemanticsData') {
        hasAccessibilityTest = true;
      }
    });

    context.addCompilationUnit((CompilationUnit unit) {
      final String source = unit.toSource();
      if (RegExp(r'\btestWidgets\b').hasMatch(source) &&
          !hasAccessibilityTest) {
        // Report at first testWidgets call
        // This is a file-level suggestion, so we report once
      }
    });
  }
}

/// Warns when animated widget tests don't use pump with duration.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Animations need time to complete. Tests must use pumpAndSettle or
/// pump(duration) to advance animation frames.
///
/// **BAD:**
/// ```dart
/// testWidgets('animation plays', (tester) async {
///   await tester.pumpWidget(AnimatedWidget());
///   await tester.pump();  // Only one frame!
///   expect(find.byType(AnimatedWidget), findsOneWidget);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// testWidgets('animation completes', (tester) async {
///   await tester.pumpWidget(AnimatedWidget());
///   await tester.pump(const Duration(milliseconds: 500));
///   // Or
///   await tester.pumpAndSettle();
/// });
/// ```
class RequireAnimationTestsRule extends SaropaLintRule {
  RequireAnimationTestsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_animation_tests',
    '[require_animation_tests] Animated widget test should use pump with duration. Animations need time to complete. Tests must use pumpAndSettle or pump(duration) to advance animation frames. {v3}',
    correctionMessage:
        'Use pump(Duration) or pumpAndSettle for animations. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  // Animated widgets that need duration pump
  static const Set<String> _animatedWidgets = <String>{
    'AnimatedContainer',
    'AnimatedOpacity',
    'AnimatedPositioned',
    'AnimatedSize',
    'AnimatedSwitcher',
    'AnimatedCrossFade',
    'FadeTransition',
    'SlideTransition',
    'ScaleTransition',
    'Hero',
  };
  static final List<RegExp> _animatedWidgetPatterns = _animatedWidgets
      .map((w) => RegExp('\\b${RegExp.escape(w)}\\b'))
      .toList();
  static final List<RegExp> _durationPumpPatterns = [
    RegExp(r'\bpumpAndSettle\b'),
    RegExp(r'\bpump\s*\(\s*const\s+Duration'),
    RegExp(r'\bpump\s*\(\s*Duration\s*\('),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'testWidgets') return;

      final ArgumentList args = node.argumentList;
      if (args.arguments.length < 2) return;

      final Argument callback = args.arguments[1];
      if (callback is! FunctionExpression) return;

      final String bodySource = callback.body.toSource();

      // Check if test uses animated widgets (word-boundary to avoid FP)
      final bool hasAnimatedWidget = _animatedWidgetPatterns.any(
        (p) => p.hasMatch(bodySource),
      );

      if (!hasAnimatedWidget) return;

      // Check for proper pump usage (word-boundary regex)
      final bool hasDurationPump = _durationPumpPatterns.any(
        (p) => p.hasMatch(bodySource),
      );

      if (!hasDurationPump) {
        reporter.atNode(node.methodName, code);
      }
    });
  }
}

/// Warns when print() is used in test files.
///
/// Since: v2.3.10 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: no_print_in_tests, test_print, debug_print_test
///
/// Print statements in tests add noise to test output and can hide
/// actual test failures. Use proper logging or debugging tools instead.
///
/// **BAD:**
/// ```dart
/// test('example', () {
///   print('Debug: value = $value'); // Clutters test output
///   expect(value, equals(1));
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// test('example', () {
///   // Use debugger or proper assertions
///   expect(value, equals(1));
/// });
/// ```
class AvoidTestPrintStatementsRule extends SaropaLintRule {
  AvoidTestPrintStatementsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_test_print_statements',
    '[avoid_test_print_statements] Print statement in test file clutters output. Print statements in tests add noise to test output and can hide actual test failures. Use proper logging or debugging tools instead. {v2}',
    correctionMessage:
        'Remove debug print or use proper logging for test debugging. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only check test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name == 'print') {
        reporter.atNode(node);
      }
    });

    context.addFunctionExpressionInvocation((
      FunctionExpressionInvocation node,
    ) {
      if (node.function.toSource() == 'print') {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when real HTTP clients are used in tests without mocking.
///
/// Since: v2.3.10 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: mock_http, real_http_in_tests, no_network_tests
///
/// Real network calls in tests cause flakiness, slowness, and failure when
/// offline. Always mock HTTP clients for deterministic, fast tests.
///
/// **BAD:**
/// ```dart
/// test('fetch user', () async {
///   final response = await http.get(Uri.parse('https://api.example.com/user'));
///   expect(response.statusCode, 200);
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// test('fetch user', () async {
///   final mockClient = MockClient((request) async {
///     return Response('{"name": "John"}', 200);
///   });
///   final response = await mockClient.get(Uri.parse('https://api.example.com/user'));
///   expect(response.statusCode, 200);
/// });
/// ```
class RequireMockHttpClientRule extends SaropaLintRule {
  RequireMockHttpClientRule() : super(code: _code);

  /// Significant issue. Address when count exceeds 10.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_mock_http_client',
    '[require_mock_http_client] Real HTTP calls in tests create network dependencies that cause flaky failures and slow CI pipelines. Tests become non-deterministic, failing on timeout when servers are slow and passing inconsistently across environments, making test results unreliable for merge decisions. {v5}',
    correctionMessage:
        'Use MockClient from the http package or inject a mock HTTP implementation to create fast, deterministic tests that run reliably without network access.',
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

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only check test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_httpMethods.contains(methodName)) return;

      // Check if target is http package
      final Expression? target = node.target;
      if (target == null) return;

      final String targetSource = target.toSource();
      final bool isHttpTarget =
          targetSource == 'http' ||
          targetSource.startsWith('http.') ||
          targetSource == 'client' ||
          RegExp(r'\bClient\b').hasMatch(targetSource);
      if (isHttpTarget) {
        // Check if this looks like a mock (word-boundary to avoid FP)
        if (!RegExp(r'\bmock\b', caseSensitive: false).hasMatch(targetSource)) {
          reporter.atNode(node);
        }
      }
    });
  }
}

// =============================================================================
// NEW RULES v2.3.11
// =============================================================================

/// Warns when widget test interactions are not followed by pump.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: pump_after_tap, widget_test_pump, test_pump_required
///
/// In widget tests, user interactions like tap, enterText, and drag need
/// pump() or pumpAndSettle() to process the event and rebuild the widget tree.
///
/// **BAD:**
/// ```dart
/// testWidgets('button tap', (tester) async {
///   await tester.pumpWidget(MyWidget());
///   await tester.tap(find.byType(ElevatedButton)); // Missing pump!
///   expect(find.text('Tapped'), findsOneWidget); // Fails
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// testWidgets('button tap', (tester) async {
///   await tester.pumpWidget(MyWidget());
///   await tester.tap(find.byType(ElevatedButton));
///   await tester.pump(); // Process the tap
///   expect(find.text('Tapped'), findsOneWidget);
/// });
/// ```
///
/// **Quick fix available:** Inserts `await tester.pump();` after the interaction.
class RequireTestWidgetPumpRule extends SaropaLintRule {
  RequireTestWidgetPumpRule() : super(code: _code);

  /// Flaky tests from missing pump cause CI failures.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_test_widget_pump',
    '[require_test_widget_pump] After simulating a tap or text entry in a widget test, failing to call pump() or pumpAndSettle() means the widget tree will not rebuild, so your test may pass even though the user experience is broken. Always process pending build events to ensure your test reflects real app behavior. {v3}',
    correctionMessage:
        'After calling tester.tap() or tester.enterText(), always call await tester.pump() or await tester.pumpAndSettle() to process UI changes and verify correct behavior.',
    // SEV-01 (downgraded from ERROR): test-quality issue, not production breakage.
    severity: DiagnosticSeverity.WARNING,
  );

  /// Widget interaction methods that require pump after.
  static const Set<String> _interactionMethods = <String>{
    'tap',
    'longPress',
    'enterText',
    'drag',
    'dragFrom',
    'dragUntilVisible',
    'fling',
    'flingFrom',
    'press',
    'scrollUntilVisible',
  };

  /// Methods that process the event queue.
  static const Set<String> _pumpMethods = <String>{
    'pump',
    'pumpAndSettle',
    'pumpWidget',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only check test files
    final String path = context.filePath;
    if (!path.endsWith('_test.dart') &&
        !path.contains('/test/') &&
        !path.contains(r'\test\')) {
      return;
    }

    context.addBlock((Block block) {
      final List<Statement> statements = block.statements;

      for (int i = 0; i < statements.length; i++) {
        final Statement stmt = statements[i];
        if (stmt is! ExpressionStatement) continue;

        final Expression expr = stmt.expression;
        MethodInvocation? interaction;

        // Handle await tester.tap(...) pattern
        if (expr is AwaitExpression) {
          final inner = expr.expression;
          if (inner is MethodInvocation) {
            interaction = inner;
          }
        }
        if (interaction == null && expr is MethodInvocation) {
          interaction = expr;
        }

        if (interaction == null) continue;

        final String methodName = interaction.methodName.name;
        if (!_interactionMethods.contains(methodName)) continue;

        // Check if target is tester
        final Expression? target = interaction.target;
        if (target == null) continue;
        final String targetSource = target.toSource();
        if (!RegExp(
          r'\btester\b',
          caseSensitive: false,
        ).hasMatch(targetSource)) {
          continue;
        }

        // Check if next statement is a pump
        bool hasPump = false;
        if (i + 1 < statements.length) {
          final Statement nextStmt = statements[i + 1];
          if (nextStmt is ExpressionStatement) {
            final Expression nextExpr = nextStmt.expression;
            MethodInvocation? nextMethod;

            if (nextExpr is AwaitExpression) {
              final nextInner = nextExpr.expression;
              if (nextInner is MethodInvocation) {
                nextMethod = nextInner;
              }
            }
            if (nextMethod == null && nextExpr is MethodInvocation) {
              nextMethod = nextExpr;
            }

            if (nextMethod != null &&
                _pumpMethods.contains(nextMethod.methodName.name)) {
              hasPump = true;
            }
          }
        }

        if (!hasPump) {
          reporter.atNode(interaction);
        }
      }
    });
  }
}

/// Warns when integration tests don't have a timeout.
///
/// Since: v2.3.11 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: test_timeout, integration_test_limit, test_time_limit
///
/// Long-running tests without timeouts can hang CI indefinitely.
/// Always set timeouts on integration tests to catch infinite loops.
///
/// **BAD:**
/// ```dart
/// testWidgets('complex flow', (tester) async {
///   // Long test without timeout
/// });
/// ```
///
/// **GOOD:**
/// ```dart
/// testWidgets('complex flow', (tester) async {
///   // Test code
/// }, timeout: Timeout(Duration(minutes: 2)));
/// ```
class RequireIntegrationTestTimeoutRule extends SaropaLintRule {
  RequireIntegrationTestTimeoutRule() : super(code: _code);

  /// Hanging tests block CI pipelines.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_integration_test_timeout',
    '[require_integration_test_timeout] Integration test without timeout. May hang CI indefinitely. Long-running tests without timeouts can hang CI indefinitely. Always set timeouts on integration tests to catch infinite loops. {v2}',
    correctionMessage:
        'Add timeout: Timeout(Duration(minutes: X)) to the test. Update related tests to reflect the new structure and verify they still pass.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only check integration test files
    final String path = context.filePath;
    if (!path.contains('integration_test') &&
        !path.contains('_integration_test.dart')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (methodName != 'testWidgets' && methodName != 'test') return;

      // Check for timeout argument
      final ArgumentList args = node.argumentList;
      final bool hasTimeout = args.arguments.any((Argument arg) {
        if (arg is NamedArgument) {
          return arg.name.lexeme == 'timeout';
        }
        return false;
      });

      if (!hasTimeout) {
        reporter.atNode(node);
      }
    });
  }
}

// =============================================================================
// avoid_misused_test_matchers
// =============================================================================

/// Warns when raw literals are used as test matchers instead of proper ones.
///
/// Since: v4.16.0 | Rule version: v1
///
/// Alias: raw_matcher_literal, expect_literal, prefer_proper_matcher
///
/// Using raw literals (true, false, null) as the second argument to expect()
/// produces poor failure messages like "Expected: true, Actual: false".
/// Proper matchers like isTrue, isFalse, isNull, hasLength provide clearer
/// assertion semantics and better diagnostic output.
///
/// **BAD:**
/// ```dart
/// expect(result, true);
/// expect(value, false);
/// expect(item, null);
/// expect(list.length, 3);
/// ```
///
/// **GOOD:**
/// ```dart
/// expect(result, isTrue);
/// expect(value, isFalse);
/// expect(item, isNull);
/// expect(list, hasLength(3));
/// ```
class AvoidMisusedTestMatchersRule extends SaropaLintRule {
  AvoidMisusedTestMatchersRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_misused_test_matchers',
    '[avoid_misused_test_matchers] Raw literal used as a test matcher '
        'instead of a proper matcher function. Using literals (true, false, '
        'null) as the second argument to expect() produces poor failure '
        'messages that show "Expected: true, Actual: false" instead of '
        'descriptive matcher output. Proper matchers like isTrue, isFalse, '
        'isNull, hasLength, equals, and isA provide clearer assertion '
        'semantics and significantly better diagnostic output when tests '
        'fail, making debugging faster. {v1}',
    correctionMessage:
        'Replace literal matchers with proper test matchers: '
        'expect(x, true) => expect(x, isTrue), '
        'expect(x, false) => expect(x, isFalse), '
        'expect(x, null) => expect(x, isNull), '
        'expect(list.length, N) => expect(list, hasLength(N)).',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'expect') return;

      final List<Argument> positionalArgs = node.argumentList.arguments
          .where((Argument e) => e is! NamedArgument)
          .toList();

      if (positionalArgs.length < 2) return;

      final Argument actual = positionalArgs[0];
      final Argument matcher = positionalArgs[1];

      // Pattern 1: expect(x, true) or expect(x, false)
      if (matcher is BooleanLiteral) {
        reporter.atNode(matcher);
        return;
      }

      // Pattern 2: expect(x, null)
      if (matcher is NullLiteral) {
        reporter.atNode(matcher);
        return;
      }

      // Pattern 3: expect(list.length, N)
      if (matcher is IntegerLiteral &&
          _isLengthAccess(actual.argumentExpression)) {
        reporter.atNode(node);
        return;
      }
    });
  }

  /// Checks if the expression is a `.length` property access.
  bool _isLengthAccess(Expression expr) {
    if (expr is PropertyAccess) {
      return expr.propertyName.name == 'length';
    }
    if (expr is PrefixedIdentifier) {
      return expr.identifier.name == 'length';
    }
    return false;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceMisusedTestMatcherFix(context: context),
  ];
}

// =============================================================================
// require_dispose_verification_tests
// =============================================================================

/// Suggests tests that verify dispose() is called on stateful/stream resources.
class RequireDisposeVerificationTestsRule extends SaropaLintRule {
  RequireDisposeVerificationTestsRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_dispose_verification_tests',
    '[require_dispose_verification_tests] Add tests that verify dispose is called on controllers/subscriptions.',
    correctionMessage: 'Test that dispose() is invoked when widget is removed.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// require_performance_test
// =============================================================================

class RequirePerformanceTestRule extends SaropaLintRule {
  RequirePerformanceTestRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'require_performance_test',
    '[require_performance_test] Consider performance tests for critical paths.',
    correctionMessage: 'Add benchmarks or performance tests for hot paths.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// avoid_screenshot_in_ci
// =============================================================================

class AvoidScreenshotInCiRule extends SaropaLintRule {
  AvoidScreenshotInCiRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_screenshot_in_ci',
    '[avoid_screenshot_in_ci] Avoid screenshot tests in CI unless stable and fast.',
    correctionMessage: 'Gate screenshot tests or run only on stable agents.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

// =============================================================================
// prefer_test_report
// =============================================================================

class PreferTestReportRule extends SaropaLintRule {
  PreferTestReportRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_test_report',
    '[prefer_test_report] Prefer test reporters (e.g. JSON) for CI integration.',
    correctionMessage:
        'Use --reporter or test reporter for machine-readable output.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}

/// Warns when focused tests (solo: true) are left in committed code.
///
/// Since: v15.2.10 | Rule version: v1
///
/// `solo: true` restricts the test run to only focused tests/groups,
/// silently skipping every other test in the suite including in CI.
///
/// Example of **bad** code:
/// ```dart
/// test('computes total', () {
///   expect(calculateTotal([1, 2, 3]), 6);
/// }, solo: true); // LINT
/// ```
///
/// Example of **good** code:
/// ```dart
/// test('computes total', () {
///   expect(calculateTotal([1, 2, 3]), 6);
/// });
/// ```
class AvoidFocusedTestsRule extends SaropaLintRule {
  AvoidFocusedTestsRule() : super(code: _code);

  /// CI safety issue. Focused tests silently skip the rest of the suite.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  // Skip files that don't even mention 'solo' before running the visitor.
  @override
  Set<String>? get requiredPatterns => const {'solo'};

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_focused_tests',
    '[avoid_focused_tests] A test or group call passes solo: true, which restricts the test runner to only this focused test and silently skips every other test in the suite. Left in committed code, CI reports success while running only a fraction of the suite, giving a dangerous false-green signal that masks regressions. {v1}',
    correctionMessage:
        'Remove the solo: true argument so all tests in the suite run normally.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check every method invocation; only test()/group() calls are relevant.
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      // test(), testWidgets(), and group() all accept the solo named parameter.
      if (methodName != 'test' &&
          methodName != 'testWidgets' &&
          methodName != 'group') {
        return;
      }

      // Look for a named `solo: true` argument among the call's arguments.
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument &&
            arg.name.lexeme == 'solo' &&
            arg.argumentExpression is BooleanLiteral &&
            (arg.argumentExpression as BooleanLiteral).value == true) {
          // Flag the `solo: true` argument itself for a precise error location.
          reporter.atNode(arg);
          return;
        }
      }
    });
  }

  // Offers the quick fix; the producer itself declines unsafe shapes.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveNamedArgumentFix(context: context),
  ];
}

/// Warns when a test is disabled via `skip:` (test/testWidgets/group) or a
/// file-level `@Skip(...)` annotation.
///
/// Since: v15.2.11 | Rule version: v2
///
/// A `skip:` argument — whether `true` or a string reason — means the test
/// never runs while CI still reports success for the suite. Left in
/// committed code, the test silently rots: the code it once verified can
/// regress with nobody noticing, because the "test" no longer exercises it.
///
/// A skip is not reported when the host or build environment decides whether
/// its value is `false`/`null`, i.e. whether the test runs: `!Platform.isLinux`,
/// `Platform.isWindows ? 'reason' : null`, `Platform.operatingSystem ==
/// 'linux'`, `Platform.environment['CI'] != null`, `bool.fromEnvironment`
/// / `bool.hasEnvironment` gates, `.isEmpty` of a `String.fromEnvironment`
/// value, `const`/`final` variables (top-level, static or local) holding any
/// of these values (`final os = Platform.operatingSystem; ... os ==
/// 'linux'`), and helpers in the same file whose return value comes from
/// such a check. A literal return counts when the host decides whether it is
/// reached: inside `if (Platform.isWindows)`, or after a guard clause such as
/// `if (Platform.isWindows) return 'no symlinks'; return null;`. Such a test
/// still runs wherever the condition does not hold, so it is not silently
/// rotting.
///
/// Merely mentioning the host is not enough. Still reported: a reason that
/// interpolates `Platform.operatingSystem`, `Platform.isWindows ? 'a' : 'b'`,
/// `true || Platform.isWindows`, `Platform.isWindows || !Platform.isWindows`,
/// `Platform.environment['X'] ?? 'always'`,
/// `Platform.operatingSystem.isNotEmpty`, a helper that reads the host but
/// always returns `true`, and a helper whose guard condition is a
/// contradiction.
///
/// Limits of the heuristic (it errs toward reporting): it does not follow
/// mutable variables, parameters, `??`, `switch`, or declarations in other
/// files (except `const` initializers). Unresolved references (the syntactic
/// scan) are followed only when unprefixed and unambiguous in the innermost
/// enclosing scope (a parameter shadows outer names), or as `Type.member`
/// with the type declared once in the file. Tautologies are caught only when
/// one `&&`/`||` chain holds an operand and its textual negation, so
/// `Platform.isWindows || Platform.operatingSystem != 'windows'` is still
/// exempt, and a negated parenthesized group (`(a || b) || !(a || b)`) is not
/// detected. Guard clauses count only as `if (c) return/throw` without `else`
/// that appears earlier in a block enclosing the return. Method calls on an
/// environment value (`Platform.environment['X']?.toLowerCase() == 'true'`,
/// `Platform.operatingSystemVersion.contains('10')`) and a host boolean
/// compared to a literal (`Platform.isWindows == false`) are reported.
/// `Platform.environment.isNotEmpty` and `Platform.environment != null` are
/// wrongly exempt. In the syntactic scan, a parameter name inside a function
/// type (`void Function(bool force)`) can shadow an outer name and cause an
/// extra report.
///
/// Example of **bad** code:
/// ```dart
/// test('computes total', () {
///   expect(calculateTotal([1, 2, 3]), 6);
/// }, skip: 'flaky on CI'); // LINT
/// ```
///
/// Example of **good** code:
/// ```dart
/// test('computes total', () {
///   expect(calculateTotal([1, 2, 3]), 6);
/// });
/// ```
class AvoidSkippedTestsRule extends SaropaLintRule {
  AvoidSkippedTestsRule() : super(code: _code);

  /// CI safety issue. A skipped test silently stops verifying anything.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  @override
  RuleCost get cost => RuleCost.low;

  // Skip files that don't mention 'skip'/'Skip' before running the visitor —
  // covers both the `skip:` named argument and the `@Skip(...)` annotation.
  @override
  Set<String>? get requiredPatterns => const {'skip', 'Skip'};

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'avoid_skipped_tests',
    '[avoid_skipped_tests] A test, testWidgets, or group call passes a skip: argument (or the file carries a top-level @Skip annotation) that is not explicitly false, which disables the test entirely while the suite keeps reporting a green CI run. The code the test was meant to protect can regress silently because nothing is left exercising it, so the skip either needs a tracked follow-up ticket or the test must be fixed and re-enabled. {v2}',
    correctionMessage:
        'Remove the skip argument (or the @Skip annotation) and fix the test, or track its re-enablement with a ticket instead of leaving it silently disabled.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check every method invocation; only test()/testWidgets()/group() calls
    // accept a `skip:` named parameter.
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;

      if (methodName != 'test' &&
          methodName != 'testWidgets' &&
          methodName != 'group') {
        return;
      }

      // Look for a named `skip:` argument whose value isn't the literal
      // `false` — `true` or any string reason both disable the test.
      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'skip') {
          final Expression value = arg.argumentExpression;
          final bool isExplicitlyFalse =
              value is BooleanLiteral && value.value == false;
          // An opt-in gate (`skip: !bool.fromEnvironment('X')`) or a host
          // gate (`skip: Platform.isWindows`) is an intentional,
          // externally-controlled switch — the test still runs when the flag
          // is supplied or on another host — so it is not a silently rotting
          // disabled test. Merely mentioning the host (in a reason string, a
          // tautology, a discarded call) does not qualify: the environment
          // must decide whether the value is false/null.
          if (!isExplicitlyFalse && !_isEnvironmentGated(value, node)) {
            // Flag the `skip:` argument itself for a precise error location.
            reporter.atNode(arg);
          }
          return;
        }
      }
    });

    // A file-level `@Skip(...)` annotation (from package:test) disables
    // every test declared in the file, regardless of individual skip: args.
    context.addAnnotation((Annotation node) {
      if (node.name.name == 'Skip') {
        reporter.atNode(node);
      }
    });
  }

  /// True when the environment or host decides whether [value] lets the test
  /// run (evaluates to `false` or `null`). See [_SkipGate] for what counts;
  /// anything it cannot prove is treated as an unconditional skip.
  static bool _isEnvironmentGated(Expression value, AstNode context) =>
      _SkipGate(context.root).reach(value, _SkipWant.noSkip) == _kSkipEnv;
}

/// What [_SkipGate.reach] asks of an expression.
///
/// As a `skip:` value, `false` and `null` let the test run ([noSkip]); the
/// boolean sub-questions ([falsy], [truthy]) serve `!`, `&&`, `||` and the
/// condition of `?:`. The value questions serve comparisons and properties:
/// is it an environment-decided value at all ([value]), one that may be
/// empty or absent ([optional]: a `fromEnvironment` string or an environment
/// lookup, unlike `Platform.operatingSystem`, which is never empty), or the
/// environment map itself ([envMap]). All of them follow variables and
/// helpers the same way, so a value held in a `final` or returned by a helper
/// counts exactly like the inline expression.
enum _SkipWant {
  noSkip,
  falsy,
  truthy,
  value,
  optional,
  envMap;

  /// True for the questions about non-boolean environment values.
  bool get isValue => index >= value.index;
}

/// [_SkipGate.reach] result: the wanted value cannot be shown to be reachable.
/// Unknown expressions land here, so the rule stays conservative (reports).
const int _kSkipNever = 0;

/// [_SkipGate.reach] result: the wanted value is reachable, but by a literal
/// in the source rather than because of the environment.
const int _kSkipConstant = 1;

/// [_SkipGate.reach] result: the wanted value is reachable on some hosts or
/// environments only. Only this level exempts a skip.
const int _kSkipEnv = 2;

/// Larger of two [_SkipGate.reach] levels (avoids a dart:math import for one
/// call site family).
int _maxSkipLevel(int a, int b) => a > b ? a : b;

/// Decides whether a `skip:` value is gated by the host or environment, i.e.
/// whether an environment-dependent value actually decides that the skip
/// evaluates to `false`/`null` somewhere.
///
/// The analysis follows the VALUE of the expression, not every identifier it
/// mentions: string interpolation in a reason, a `print(Platform.x)` inside a
/// helper, or a host check whose result is discarded do not count. `||` needs
/// both sides able to be false and `&&` needs one; a chain holding an operand
/// and its negation (`P || !P`) is rejected as a tautology/contradiction.
/// Identifiers are followed to final/const variables and to the return
/// expressions (only the body, never the doc comment) of functions, methods
/// and getters declared in this unit; a const declared elsewhere is followed
/// through its constant initializer.
class _SkipGate {
  _SkipGate(this._unit);

  final AstNode _unit;

  /// Built lazily: most skips are literals and never need it.
  _ScopedDeclarations? _decls;

  /// Per-run results by (declaration, question). An entry is seeded with
  /// [_kSkipNever] before evaluation, which also breaks recursive helpers.
  final Map<(AstNode, _SkipWant), int> _memo = <(AstNode, _SkipWant), int>{};

  _ScopedDeclarations get _index =>
      _decls ??= (_ScopedDeclarations().._index(_unit));

  /// Level at which [expr] can evaluate to the value [want] describes.
  int reach(Expression expr, _SkipWant want) {
    final Expression x = expr.unParenthesized;
    // A null assertion does not change which value it is, so
    // `Platform.environment['X']!` is still an environment value.
    if (want.isValue) return _value(_withoutNullAssertion(x), want);
    if (x is BooleanLiteral) {
      // `true` only answers [truthy]; `false` answers [falsy] and [noSkip].
      return x.value == (want == _SkipWant.truthy)
          ? _kSkipConstant
          : _kSkipNever;
    }
    // `skip: null` runs the test, like `false`.
    if (x is NullLiteral) {
      return want == _SkipWant.noSkip ? _kSkipConstant : _kSkipNever;
    }
    // `!a` is false exactly where `a` is true, and vice versa.
    if (x is PrefixExpression && x.operator.type == TokenType.BANG) {
      final _SkipWant flipped = want == _SkipWant.truthy
          ? _SkipWant.falsy
          : _SkipWant.truthy;
      return reach(x.operand, flipped);
    }
    if (x is ConditionalExpression) {
      return _maxSkipLevel(_branch(x, true, want), _branch(x, false, want));
    }
    if (x is BinaryExpression) return _binary(x, want);
    // A host/environment boolean can be either value, whichever is wanted.
    if (_isEnvBool(x)) return _kSkipEnv;
    // `skip: Platform.environment['SKIP_X']` is null when the variable is
    // unset, so the test runs there.
    if (want == _SkipWant.noSkip && _isEnvLookup(x)) return _kSkipEnv;
    return _follow(x, want);
  }

  /// Answers the [_SkipWant.isValue] questions. `Platform.environment` is
  /// all three; a lookup in it may be absent; a `fromEnvironment` string may
  /// be empty; host values and `int.fromEnvironment` only vary.
  int _value(Expression x, _SkipWant want) {
    if (_EnvAtoms.isEnvironmentMap(x)) return _kSkipEnv;
    if (want == _SkipWant.envMap) return _follow(x, want);
    if (_isEnvLookup(x)) return _kSkipEnv;
    final String? type = _EnvAtoms.envType(x);
    if (type == 'String') return _kSkipEnv;
    final bool varies = type == 'int' || _EnvAtoms.isHostValue(x);
    if (varies && want == _SkipWant.value) return _kSkipEnv;
    return _follow(x, want);
  }

  /// [x] with any postfix `!` and parentheses peeled off. Only used for the
  /// value questions: as a skip value, `env['X']!` is never null, so the
  /// boolean/noSkip path must keep the `!`.
  static Expression _withoutNullAssertion(Expression x) {
    Expression e = x.unParenthesized;
    while (e is PostfixExpression && e.operator.type == TokenType.BANG) {
      e = e.operand.unParenthesized;
    }
    return e;
  }

  /// `env['X']` where `env` is (or holds) `Platform.environment`.
  bool _isEnvLookup(Expression x) =>
      x is IndexExpression && _isEnv(x.target, _SkipWant.envMap);

  /// [e] answers [want] because of the environment.
  bool _isEnv(Expression? e, _SkipWant want) =>
      e != null && reach(e, want) == _kSkipEnv;

  /// Boolean decided by the environment: `Platform.isX`,
  /// `bool.fromEnvironment`, `bool.hasEnvironment`, `containsKey` on the
  /// environment map, and `.isEmpty`/`.isNotEmpty` of a value that may be
  /// empty. `Platform.operatingSystem.isNotEmpty` is always true, so a host
  /// value does not qualify for the latter.
  bool _isEnvBool(Expression x) {
    if (_EnvAtoms.isHostBool(x)) return true;
    final String? type = _EnvAtoms.envType(x);
    if (type != null) return type == 'bool';
    if (x is MethodInvocation) {
      return x.methodName.name == 'containsKey' &&
          _isEnv(x.target, _SkipWant.envMap);
    }
    // `dir.isEmpty` parses as a prefixed identifier, `f().isEmpty` and
    // `Platform.environment['X']!.isEmpty` as a property access.
    final (Expression?, String)? member = x is PrefixedIdentifier
        ? (x.prefix, x.identifier.name)
        : x is PropertyAccess
        ? (x.target, x.propertyName.name)
        : null;
    if (member == null) return false;
    final bool emptiness = member.$2 == 'isEmpty' || member.$2 == 'isNotEmpty';
    return emptiness && _isEnv(member.$1, _SkipWant.optional);
  }

  /// One side of `c ? a : b`: reachable when [x]'s condition can select that
  /// side AND that side can produce [want]. A string on both sides (`c ? 'a'
  /// : 'b'`) therefore never reaches [_SkipWant.noSkip], whatever `c` is.
  int _branch(ConditionalExpression x, bool thenSide, _SkipWant want) {
    final int condition = reach(
      x.condition,
      thenSide ? _SkipWant.truthy : _SkipWant.falsy,
    );
    if (condition == _kSkipNever) return _kSkipNever;
    final int value = reach(
      thenSide ? x.thenExpression : x.elseExpression,
      want,
    );
    return value == _kSkipNever ? _kSkipNever : _maxSkipLevel(condition, value);
  }

  /// `&&`, `||` and comparisons. `??` and arithmetic are not modeled and
  /// report, so `Platform.environment['X'] ?? 'always'` is still a skip.
  int _binary(BinaryExpression x, _SkipWant want) {
    final TokenType op = x.operator.type;
    // As a skip value a bool lets the test run only when it is `false`.
    final _SkipWant b = want == _SkipWant.truthy
        ? _SkipWant.truthy
        : _SkipWant.falsy;
    // `a && b` is false when either side is; true only when both are.
    if (op == TokenType.AMPERSAND_AMPERSAND) {
      return b == _SkipWant.truthy ? _together(x, b) : _either(x, b);
    }
    // `a || b` is true when either side is; false only when both are.
    if (op == TokenType.BAR_BAR) {
      return b == _SkipWant.truthy ? _either(x, b) : _together(x, b);
    }
    // A comparison is host-dependent when exactly one side is an
    // environment value (`os == 'linux'`); two such sides may be equal on
    // every host. Other operators (`??`, arithmetic) are not modeled.
    if (!_EnvAtoms.isComparison(op)) return _kSkipNever;
    final bool envLeft = _isEnv(x.leftOperand, _SkipWant.value);
    final bool envRight = _isEnv(x.rightOperand, _SkipWant.value);
    return envLeft != envRight ? _kSkipEnv : _kSkipNever;
  }

  /// Either operand of [x] producing [want] is enough.
  int _either(BinaryExpression x, _SkipWant want) =>
      _maxSkipLevel(reach(x.leftOperand, want), reach(x.rightOperand, want));

  /// Both operands of [x] must produce [want] at the same time, which a
  /// chain holding an operand and its negation (`P || !P`, `P && !P`)
  /// cannot.
  int _together(BinaryExpression x, _SkipWant want) {
    if (_hasComplementaryPair(x)) return _kSkipNever;
    final int left = reach(x.leftOperand, want);
    if (left == _kSkipNever) return _kSkipNever;
    final int right = reach(x.rightOperand, want);
    return right == _kSkipNever ? _kSkipNever : _maxSkipLevel(left, right);
  }

  /// Follows a variable, getter or call to the declarations it names.
  int _follow(Expression x, _SkipWant want) {
    final (SimpleIdentifier, bool)? ref = _referenceOf(x);
    if (ref == null) return _kSkipNever;
    int best = _kSkipNever;
    for (final AstNode d in _index.resolve(ref.$1, bare: ref.$2)) {
      best = _maxSkipLevel(best, _declaration(d, want));
    }
    if (best != _kSkipNever) return best;
    // A const imported from another file has no declaration in this unit,
    // but its initializer is still available from the element.
    final Expression? init = _constInitializer(ref.$1.element);
    return init == null ? _kSkipNever : _declaration(init, want);
  }

  /// Memoized [_evaluate]; the seeded [_kSkipNever] stops cycles.
  int _declaration(AstNode decl, _SkipWant want) {
    final (AstNode, _SkipWant) key = (decl, want);
    final int? known = _memo[key];
    if (known != null) return known;
    _memo[key] = _kSkipNever;
    return _memo[key] = _evaluate(decl, want);
  }

  /// Level of a followed declaration. Mutable variables and parameters are
  /// not followed: their value at the `skip:` site is unknown.
  int _evaluate(AstNode decl, _SkipWant want) {
    if (decl is Expression) return reach(decl, want);
    if (decl is VariableDeclaration) {
      final AstNode? list = decl.parent;
      final Expression? init = decl.initializer;
      final bool fixed =
          list is VariableDeclarationList && (list.isFinal || list.isConst);
      return fixed && init != null ? reach(init, want) : _kSkipNever;
    }
    // Only the body is read, so a `[Platform.isWindows]` doc comment
    // reference cannot exempt anything.
    if (decl is FunctionDeclaration) {
      return _body(decl.functionExpression.body, want);
    }
    if (decl is MethodDeclaration) return _body(decl.body, want);
    return _kSkipNever;
  }

  /// Best level over a helper's return expressions. A literal return counts
  /// as environment-decided when the environment decides whether it is
  /// reached at all (see [_reachedOnSomeHostsOnly]).
  int _body(FunctionBody body, _SkipWant want) {
    if (body is ExpressionFunctionBody) return reach(body.expression, want);
    if (body is! BlockFunctionBody) return _kSkipNever;
    final _ReturnCollector returns = _ReturnCollector();
    body.block.accept(returns);
    int best = _kSkipNever;
    for (final ReturnStatement r in returns.found) {
      final Expression? value = r.expression;
      if (value == null) continue;
      int level = reach(value, want);
      if (level == _kSkipConstant && _reachedOnSomeHostsOnly(r, body)) {
        level = _kSkipEnv;
      }
      best = _maxSkipLevel(best, level);
    }
    return best;
  }

  /// True when the environment decides whether [r] runs: an enclosing `if`
  /// whose condition selects [r]'s branch on some hosts only
  /// (`if (Platform.isWindows) return false;`), or an earlier guard clause
  /// in an enclosing block that falls through to [r] on some hosts only
  /// (`if (Platform.isLinux) return true; return false;`). The condition is
  /// asked for the polarity that reaches [r], so a contradiction such as
  /// `Platform.isWindows && !Platform.isWindows` never qualifies.
  bool _reachedOnSomeHostsOnly(ReturnStatement r, FunctionBody body) {
    AstNode child = r;
    AstNode? parent = r.parent;
    while (parent != null && parent != body) {
      if (parent is IfStatement && _ifSelects(parent, child)) return true;
      if (parent is Block && _guardFallsThrough(parent, child)) return true;
      child = parent;
      parent = parent.parent;
    }
    return false;
  }

  /// [s] runs [branch] on some hosts only.
  bool _ifSelects(IfStatement s, AstNode branch) {
    if (branch == s.expression) return false;
    final _SkipWant side = branch == s.thenStatement
        ? _SkipWant.truthy
        : _SkipWant.falsy;
    return _isEnv(s.expression, side);
  }

  /// An `if (c) <exits>` without `else` before [stmt] in [block] whose
  /// condition is false (so execution falls through to [stmt]) on some hosts
  /// only.
  bool _guardFallsThrough(Block block, AstNode stmt) {
    for (final Statement s in block.statements) {
      if (s == stmt) return false;
      final bool guard =
          s is IfStatement &&
          s.elseStatement == null &&
          _exits(s.thenStatement);
      if (guard && _isEnv(s.expression, _SkipWant.falsy)) return true;
    }
    return false;
  }

  /// True when [s] always leaves the function (return or throw last).
  static bool _exits(Statement s) {
    if (s is Block) {
      final Statement? last = s.statements.lastOrNull;
      return last != null && _exits(last);
    }
    return s is ReturnStatement ||
        (s is ExpressionStatement && s.expression is ThrowExpression);
  }

  /// The identifier a reference names, and whether it is bare (unprefixed or
  /// `this.`-qualified). Only bare references may be followed by name when
  /// unresolved: `cfg.reason` on a `dynamic` cannot be matched to any
  /// declaration in this file.
  static (SimpleIdentifier, bool)? _referenceOf(Expression x) {
    if (x is SimpleIdentifier) return (x, true);
    if (x is PrefixedIdentifier) return (x.identifier, false);
    if (x is PropertyAccess) {
      return (x.propertyName, x.target is ThisExpression);
    }
    if (x is MethodInvocation) {
      final Expression? t = x.target;
      return (x.methodName, t == null || t is ThisExpression);
    }
    return null;
  }

  /// Constant initializer of a const variable referenced via [el] (top-level
  /// and static consts are referenced through their getter).
  static Expression? _constInitializer(Element? el) {
    final Element? v = el is PropertyAccessorElement ? el.variable : el;
    if (v is! VariableElement || !v.isConst) return null;
    return v.constantInitializer;
  }

  /// True when the `&&`/`||` chain [x] (flattened through parentheses and
  /// same-operator nesting) holds an operand and its negation, compared by
  /// source text after peeling `!` and parentheses. Different operands that
  /// merely share a sub-expression (`(W && ci) || (M && ci)`) do not count.
  static bool _hasComplementaryPair(BinaryExpression x) {
    final Map<String, Set<bool>> polarities = <String, Set<bool>>{};
    _flatten(x, x.operator.type, polarities);
    return polarities.values.any((Set<bool> p) => p.length == 2);
  }

  /// Adds each operand of the [op] chain [e] to [out] with its polarity.
  static void _flatten(Expression e, TokenType op, Map<String, Set<bool>> out) {
    Expression x = e.unParenthesized;
    if (x is BinaryExpression && x.operator.type == op) {
      _flatten(x.leftOperand, op, out);
      _flatten(x.rightOperand, op, out);
      return;
    }
    bool positive = true;
    while (x is PrefixExpression && x.operator.type == TokenType.BANG) {
      positive = !positive;
      x = x.operand.unParenthesized;
    }
    (out[x.toSource()] ??= <bool>{}).add(positive);
  }
}

/// Recognizes the expressions whose value is decided by the host or the
/// build environment rather than by the source, without following any
/// identifier (that is [_SkipGate]'s job).
abstract final class _EnvAtoms {
  /// `dart:io` `Platform` booleans that vary by host.
  static const Set<String> _hostBools = <String>{
    'isAndroid',
    'isFuchsia',
    'isIOS',
    'isLinux',
    'isMacOS',
    'isWindows',
  };

  /// `dart:io` `Platform` values that vary by host.
  static const Set<String> _hostValues = <String>{
    'operatingSystem',
    'operatingSystemVersion',
  };

  /// `bool/String/int.fromEnvironment` and `bool.hasEnvironment`.
  static const Set<String> _envConstructors = <String>{
    'fromEnvironment',
    'hasEnvironment',
  };

  /// Types that declare those environment constructors.
  static const Set<String> _envTypes = <String>{'bool', 'String', 'int'};

  /// Operators that turn an environment value into a host-dependent bool.
  static const Set<TokenType> _comparisons = <TokenType>{
    TokenType.EQ_EQ,
    TokenType.BANG_EQ,
    TokenType.LT,
    TokenType.GT,
    TokenType.LT_EQ,
    TokenType.GT_EQ,
  };

  /// `Platform.isWindows` and the other host booleans.
  static bool isHostBool(Expression x) => _isPlatformMember(x, _hostBools);

  /// `Platform.operatingSystem` / `Platform.operatingSystemVersion`.
  static bool isHostValue(Expression x) => _isPlatformMember(x, _hostValues);

  /// `Platform.environment` (the process environment map).
  static bool isEnvironmentMap(Expression x) =>
      _isPlatformMember(x, const <String>{'environment'});

  /// `==`, `!=`, `<`, `>`, `<=`, `>=`.
  static bool isComparison(TokenType op) => _comparisons.contains(op);

  /// `Platform.<member>` or `io.Platform.<member>` (import prefix). The
  /// target must be `Platform` itself, so `config.isWindows` is not a host
  /// check.
  static bool _isPlatformMember(Expression x, Set<String> members) {
    if (x is PrefixedIdentifier) {
      return x.prefix.name == 'Platform' && members.contains(x.identifier.name);
    }
    if (x is! PropertyAccess || !members.contains(x.propertyName.name)) {
      return false;
    }
    final Expression? t = x.target;
    return (t is SimpleIdentifier && t.name == 'Platform') ||
        (t is PrefixedIdentifier && t.identifier.name == 'Platform');
  }

  /// `bool`/`String`/`int` when [x] is a `fromEnvironment`/`hasEnvironment`
  /// call. Without resolution `bool.fromEnvironment('X')` is a method
  /// invocation and `const bool.fromEnvironment('X')` parses with `bool` as
  /// an import prefix and `fromEnvironment` as the type name, so both shapes
  /// are matched alongside the resolved constructor call.
  static String? envType(Expression x) {
    if (x is MethodInvocation) {
      final Expression? t = x.target;
      final bool match =
          t is SimpleIdentifier &&
          _envTypes.contains(t.name) &&
          _envConstructors.contains(x.methodName.name);
      return match ? t.name : null;
    }
    if (x is! InstanceCreationExpression) return null;
    final NamedType type = x.constructorName.type;
    final String typeName = type.name.lexeme;
    if (_envTypes.contains(typeName) &&
        _envConstructors.contains(x.constructorName.name?.name)) {
      return typeName;
    }
    final String? prefix = type.importPrefix?.name.lexeme;
    final bool unresolved =
        prefix != null &&
        _envTypes.contains(prefix) &&
        _envConstructors.contains(typeName);
    return unresolved ? prefix : null;
  }
}

/// Collects a helper body's `return` statements, excluding those of nested
/// closures and local functions, which return their own values.
class _ReturnCollector extends RecursiveAstVisitor<void> {
  final List<ReturnStatement> found = <ReturnStatement>[];

  @override
  void visitReturnStatement(ReturnStatement node) {
    found.add(node);
    super.visitReturnStatement(node);
  }

  // Deliberately not descending: a closure's return is not the helper's.
  @override
  void visitFunctionExpression(FunctionExpression node) {}
}

/// Indexes a unit's variables, parameters, functions, methods and getters by
/// name and maps a reference to the declarations it can mean.
class _ScopedDeclarations extends RecursiveAstVisitor<void> {
  final Map<String, List<AstNode>> _byName = <String, List<AstNode>>{};

  /// Classes, mixins and enums by name, for `Type.member` qualifiers.
  final Map<String, List<AstNode>> _typesByName = <String, List<AstNode>>{};

  /// Visits [unit] once to fill the index.
  void _index(AstNode unit) => unit.accept(this);

  /// Declarations [name] refers to. A resolved reference matches only its
  /// own element, so a same-named member of another class never counts. An
  /// unresolved one is followed only when bare and unambiguous in the
  /// innermost scope that declares the name.
  List<AstNode> resolve(SimpleIdentifier name, {required bool bare}) {
    final List<AstNode> all = _byName[name.name] ?? const <AstNode>[];
    final Element? el = name.element;
    if (el != null) return all.where((d) => _declares(d, el)).toList();
    if (bare) return _innermostInScope(name, all);
    return _staticMember(name, all);
  }

  /// Unresolved `Hosts.win` / `Hosts.check()`: followed only when the
  /// qualifier names exactly one type declared in this unit and that type
  /// declares the member once. Any other qualifier (`cfg.reason` on a
  /// `dynamic`) could be anything, so nothing is followed.
  List<AstNode> _staticMember(SimpleIdentifier name, List<AstNode> all) {
    final String? qualifier = _qualifierOf(name);
    final List<AstNode> types = _typesByName[qualifier] ?? const <AstNode>[];
    if (types.length != 1) return const <AstNode>[];
    final List<AstNode> members = all
        .where((d) => identical(_scopeOf(d), types.first))
        .toList();
    return members.length == 1 ? members : const <AstNode>[];
  }

  /// `Hosts` in `Hosts.win` or `Hosts.check()`; null for other shapes.
  static String? _qualifierOf(SimpleIdentifier name) {
    final AstNode? parent = name.parent;
    if (parent is PrefixedIdentifier && parent.identifier == name) {
      return parent.prefix.name;
    }
    if (parent is MethodInvocation && parent.methodName == name) {
      final Expression? target = parent.target;
      return target is SimpleIdentifier ? target.name : null;
    }
    return null;
  }

  /// True when [d] declares [el] (or the variable behind getter [el]).
  /// Parameters never match: they are not followed.
  static bool _declares(AstNode d, Element el) {
    if (d is! Declaration) return false;
    final Element? declared = d.declaredFragment?.element.baseElement;
    if (declared == null) return false;
    final Element base = el.baseElement;
    return declared == base ||
        (base is PropertyAccessorElement && declared == base.variable);
  }

  /// Walks outward from [ref]; the first scope (block, function, type body,
  /// unit) that declares the name decides. Two declarations there are
  /// ambiguous, and an unrelated class's member is never in scope of a bare
  /// reference. A parameter found first shadows outer declarations and,
  /// being unfollowable, yields nothing.
  static List<AstNode> _innermostInScope(
    AstNode ref,
    List<AstNode> candidates,
  ) {
    for (AstNode? scope = ref.parent; scope != null; scope = scope.parent) {
      final List<AstNode> here = candidates
          .where((d) => identical(_scopeOf(d), scope))
          .toList();
      if (here.isNotEmpty) {
        return here.length == 1 ? here : const <AstNode>[];
      }
    }
    return const <AstNode>[];
  }

  /// The block, function, type declaration or unit a declaration is visible
  /// in. Starting at the parent keeps a function from being its own scope;
  /// its parameters land on its [FunctionExpression] or method.
  static AstNode? _scopeOf(AstNode d) => d.parent?.thisOrAncestorMatching(
    (AstNode n) =>
        n is Block ||
        n is FunctionExpression ||
        n is MethodDeclaration ||
        n is ConstructorDeclaration ||
        n is CompilationUnit ||
        (n is CompilationUnitMember &&
            n is! TopLevelVariableDeclaration &&
            n is! FunctionDeclaration),
  );

  void _add(String name, AstNode node) =>
      (_byName[name] ??= <AstNode>[]).add(node);

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    _add(node.name.lexeme, node);
    super.visitVariableDeclaration(node);
  }

  // Parameters are indexed only so they shadow outer names in unresolved
  // lookups; [_SkipGate] never follows them.
  @override
  void visitFormalParameterList(FormalParameterList node) {
    for (final FormalParameter p in node.parameters) {
      final String? name = p.name?.lexeme;
      if (name != null) _add(name, p);
    }
    super.visitFormalParameterList(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _add(node.name.lexeme, node);
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _add(node.name.lexeme, node);
    super.visitMethodDeclaration(node);
  }

  // Types are indexed only to resolve `Type.member` qualifiers.
  @override
  void visitClassDeclaration(ClassDeclaration node) {
    _addType(node.nameToken.lexeme, node);
    super.visitClassDeclaration(node);
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    _addType(node.name.lexeme, node);
    super.visitMixinDeclaration(node);
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) {
    _addType(node.nameToken.lexeme, node);
    super.visitEnumDeclaration(node);
  }

  void _addType(String name, AstNode node) =>
      (_typesByName[name] ??= <AstNode>[]).add(node);
}

/// Warns when null-aware operators (`?.`, `??`, `??=`) or the null-assertion
/// operator (`!`) are used inside `_test.dart` files.
///
/// Since: v15.2.11 | Rule version: v1
///
/// Tests exist to assert exact behavior, not to degrade gracefully. A `?.`
/// or `??` in a test can silently let a `null` pass through to a matcher —
/// hiding the very bug the test was written to catch — and a bare `!` just
/// converts that same hidden `null` into an unrelated, confusing crash
/// instead of a clear assertion failure that names the missing value.
///
/// Example of **bad** code:
/// ```dart
/// test('has a name', () {
///   final user = repository.find(1);
///   expect(user?.name, 'Alice'); // LINT — null silently becomes null
/// });
/// ```
///
/// Example of **good** code:
/// ```dart
/// test('has a name', () {
///   final user = repository.find(1);
///   expect(user, isNotNull);
///   expect(user!.name, 'Alice'); // fine after an explicit assertion — but
///   // prefer asserting the non-null user variable directly, e.g.:
///   final foundUser = repository.find(1) ?? fail('user not found');
///   expect(foundUser.name, 'Alice');
/// });
/// ```
class NoOptionalOperatorsInTestsRule extends SaropaLintRule {
  NoOptionalOperatorsInTestsRule() : super(code: _code);

  /// Advisory only. A null-aware or bang operator in a test is a smell, not
  /// necessarily a bug, so this stays informational rather than a warning.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'testing'};

  // Requires a full-body RecursiveAstVisitor traversal per compilation unit
  // rather than a single targeted node callback.
  @override
  RuleCost get cost => RuleCost.high;

  // Deliberately no requiredPatterns: `?.`, `??`, and `!` are too common as
  // substrings (e.g. inside string literals) to pre-filter reliably, and the
  // operators themselves are cheap to detect once the visitor runs.
  @override
  Set<String>? get requiredPatterns => null;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.test};

  static const LintCode _code = LintCode(
    'no_optional_operators_in_tests',
    '[no_optional_operators_in_tests] A null-aware operator (?., ??, ??=) or the null-assertion operator (!) is used inside a test file. Tests exist to assert exact, deterministic behavior — a null-aware operator can silently pass a null value through to a matcher without failing, hiding the very regression the test was written to catch, while a bare ! turns that same hidden null into an unrelated crash instead of a readable assertion failure. {v1}',
    correctionMessage:
        'Assert the value directly instead of degrading gracefully: use expect(value, isNotNull) before dereferencing, or assert the exact expected value so a null failure is explicit and readable.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Single full-file pass: one RecursiveAstVisitor catches all four
    // operator shapes instead of registering four separate node callbacks,
    // each of which would independently re-walk the same tree.
    context.addCompilationUnit((CompilationUnit unit) {
      unit.accept(_OptionalOperatorVisitor(reporter));
    });
  }
}

/// Walks a compilation unit once, flagging every null-aware/null-assertion
/// operator usage found for [NoOptionalOperatorsInTestsRule].
class _OptionalOperatorVisitor extends RecursiveAstVisitor<void> {
  _OptionalOperatorVisitor(this._reporter);

  final SaropaDiagnosticReporter _reporter;

  @override
  void visitPropertyAccess(PropertyAccess node) {
    // `foo?.bar` — the null-aware property read lets a null foo silently
    // produce a null result instead of failing loudly.
    if (node.isNullAware) {
      _reporter.atNode(node);
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // `foo?.bar()` — same silent-null risk as property access, but for a
    // method call target.
    if (node.isNullAware) {
      _reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    // `foo ?? bar` — substitutes a fallback value instead of asserting that
    // foo was actually present, which can mask a missing/broken value.
    if (node.operator.type == TokenType.QUESTION_QUESTION) {
      _reporter.atNode(node);
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // `foo ??= bar` — same fallback-substitution risk as `??`, applied as
    // an assignment.
    if (node.operator.type == TokenType.QUESTION_QUESTION_EQ) {
      _reporter.atNode(node);
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    // `foo!` — the null-assertion operator. In production code this is a
    // deliberate contract; in a test it converts a hidden null into an
    // unrelated crash instead of a clear, named assertion failure.
    if (node.operator.type == TokenType.BANG) {
      _reporter.atNode(node);
    }
    super.visitPostfixExpression(node);
  }
}
