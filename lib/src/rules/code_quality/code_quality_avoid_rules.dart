// ignore_for_file: depend_on_referenced_packages, deprecated_member_use, always_specify_types

/// Module overview (comment coverage pass).
/// comment-coverage: module overview (batch).
///
/// Saropa lint rule implementations grouped under `code_quality/`.
///
/// Saropa custom lints: rules register in `lib/src/rules/all_rules.dart`
/// and tiers in `lib/src/tiers.dart` where applicable; see `plans/PLAN_comment_coverage.md`.
library;

import 'dart:developer' as developer;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:meta/meta.dart';

import '../../guard_proof_utils.dart';
import '../../fixes/stylistic/concatenation_to_interpolation_fix.dart';
import '../../analyzer_metadata_compat_utils.dart';
import '../../literal_context_utils.dart';
import '../../banned_usage_config.dart' as banned_usage_config;
import '../../config/avoid_ignoring_return_values_config.dart' as airv_config;
import '../../element_identifier_utils.dart';
import '../../fixes/code_quality/avoid_substring_todo_fix.dart';
import '../../fixes/code_quality/combine_adjacent_strings_fix.dart';
import '../../fixes/code_quality/add_set_or_map_type_argument_fix.dart';
import '../../fixes/code_quality/delete_duplicate_initializer_fix.dart';
import '../../fixes/code_quality/remove_default_value_argument_fix.dart';
import '../../fixes/code_quality/delete_static_field_assignment_fix.dart';
import '../../fixes/code_quality/remove_empty_build_when_fix.dart';
import '../../fixes/code_quality/delete_unknown_pragma_fix.dart';
import '../../fixes/code_quality/prefix_unused_parameter_fix.dart';
import '../../fixes/code_quality/remove_always_null_argument_fix.dart';
import '../../fixes/code_quality/remove_late_keyword_fix.dart';
import '../../fixes/code_quality/replace_object_with_dynamic_fix.dart';
import '../../fixes/code_quality/remove_inferrable_type_arguments_fix.dart';
import '../../fixes/code_quality/remove_redundant_pragma_inline_fix.dart';
import '../../fixes/code_quality/remove_unnecessary_override_fix.dart';
import '../../fixes/code_quality/remove_unnecessary_statement_fix.dart';
import '../../fixes/code_quality/add_tostring_fix.dart';
import '../../fixes/code_quality/add_use_result_fix.dart';
import '../../fixes/code_quality/convert_to_named_bool_param_fix.dart';
import '../../fixes/code_quality/replace_weak_crypto_fix.dart';
import '../../fixes/code_quality/wrap_unawaited_fix.dart';
import '../../early_exit_guard_utils.dart';
import '../../async_context_utils.dart' show isMapRemoveCall;
import '../../saropa_lint_rule.dart';

class AvoidAdjacentStringsRule extends SaropaLintRule {
  AvoidAdjacentStringsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_adjacent_strings',
    '[avoid_adjacent_strings] Adjacent string literals detected without an explicit concatenation operator. Dart implicitly joins adjacent strings, which can mask accidental line breaks or missing commas in list literals, leading to silently merged values that are difficult to debug. {v4}',
    correctionMessage:
        'Combine into a single string literal, use the + operator for explicit concatenation, or use string interpolation to make the intent clear.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAdjacentStrings((AdjacentStrings node) {
      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        CombineAdjacentStringsFix(context: context),
  ];
}

/// Warns when accessing enum values by index (`EnumName.values[i]`).
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
class AvoidEnumValuesByIndexRule extends SaropaLintRule {
  AvoidEnumValuesByIndexRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_enum_values_by_index',
    '[avoid_enum_values_by_index] Enum value accessed by numeric index on the .values list. If enum members are reordered or new values are inserted, the index silently resolves to the wrong constant, causing incorrect behavior that the compiler cannot catch. {v4}',
    correctionMessage:
        'Use EnumName.values.byName() for string-based lookup, or switch on specific enum values to get compile-time exhaustiveness checking.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIndexExpression((IndexExpression node) {
      final Expression? target = node.target;
      if (target is! PropertyAccess) return;

      // Check for .values property access
      if (target.propertyName.name != 'values') return;

      // Check if target is likely an enum (PascalCase identifier)
      final Expression? enumTarget = target.target;
      if (enumTarget is SimpleIdentifier) {
        final String name = enumTarget.name;
        if (name.isNotEmpty &&
            name[0] == name[0].toUpperCase() &&
            !name.startsWith('_')) {
          reporter.atNode(node);
        }
      } else if (enumTarget is PrefixedIdentifier) {
        final String name = enumTarget.identifier.name;
        if (name.isNotEmpty &&
            name[0] == name[0].toUpperCase() &&
            !name.startsWith('_')) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when Uri constructor is called with an invalid URI string.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// final uri = Uri.parse('not a valid uri[]');
/// ```
///
/// #### GOOD:
/// ```dart
/// final uri = Uri.parse('https://example.com/path');
/// ```
class AvoidIncorrectUriRule extends SaropaLintRule {
  AvoidIncorrectUriRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_incorrect_uri',
    '[avoid_incorrect_uri] URI string appears to be malformed or contains invalid characters. Malformed URIs cause runtime exceptions when parsed by Uri.parse(), leading to unhandled errors in network requests, routing logic, or deep link handling. {v4}',
    correctionMessage:
        'Verify the URI syntax matches RFC 3986, ensure special characters are percent-encoded, and test with Uri.parse() to confirm validity.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;
      if (target.name != 'Uri') return;

      final String methodName = node.methodName.name;
      if (methodName != 'parse' && methodName != 'tryParse') return;

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Argument firstArg = args.first;
      if (firstArg is! SimpleStringLiteral) return;

      final String uriString = firstArg.value;

      // Basic validation checks
      if (_hasInvalidUriCharacters(uriString)) {
        reporter.atNode(firstArg);
      }
    });

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String typeName = node.constructorName.type.name.lexeme;
      if (typeName != 'Uri') return;

      // Check for Uri() constructor with invalid string argument
      // The main Uri constructor uses named parameters, so check Uri.parse pattern above
    });
  }

  bool _hasInvalidUriCharacters(String uri) {
    // Check for obviously invalid characters
    const Set<String> invalidChars = <String>{
      '[',
      ']',
      '{',
      '}',
      '|',
      '\\',
      '^',
      '`',
      '<',
      '>',
    };

    for (int i = 0; i < uri.length; i++) {
      if (invalidChars.contains(uri[i])) {
        // Allow [ ] in IPv6 addresses
        if ((uri[i] == '[' || uri[i] == ']') && uri.contains('://[')) {
          continue;
        }
        return true;
      }
    }

    // Check for spaces (should be encoded)
    if (uri.contains(' ') && !uri.contains('%20')) {
      return true;
    }

    return false;
  }
}

/// Warns when late keyword is used.
///
/// Since: v1.8.2 | Updated: v4.13.0 | Rule version: v7
///
/// Late variables can lead to runtime errors if accessed before initialization.
/// Consider using nullable types or initializing in the constructor.
class AvoidLateKeywordRule extends SaropaLintRule {
  AvoidLateKeywordRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_late_keyword',
    "[avoid_late_keyword] Field declared with the 'late' keyword defers initialization checking to runtime. If the field is accessed before assignment, Dart throws a LateInitializationError that crashes the app, bypassing the null safety guarantees the type system provides at compile time. {v7}",
    correctionMessage:
        'Use a nullable type with a null check, provide a default value, or initialize the field in the constructor to keep initialization errors visible at compile time.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclaration((VariableDeclaration node) {
      final AstNode? parent = node.parent;
      if (parent is VariableDeclarationList && parent.lateKeyword != null) {
        reporter.atNode(node);
      }
    });

    context.addFieldDeclaration((FieldDeclaration node) {
      if (node.fields.lateKeyword != null) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveLateKeywordFix(context: context),
  ];
}

/// Warns when a getter is called without parentheses in print/debugPrint.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// This catches common cases where a method/getter reference is passed to
/// print instead of calling it.
///
/// Example of **bad** code:
/// ```dart
/// print(list.length);  // OK - property
/// print(myMethod);  // BAD - probably meant myMethod()
/// ```
///
/// Example of **good** code:
/// ```dart
/// print(myMethod());  // Method is called
/// ```
class AvoidMissedCallsRule extends SaropaLintRule {
  AvoidMissedCallsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_missed_calls',
    '[avoid_missed_calls] Function reference passed without parentheses where a call was likely intended. Without the () invocation, the function is not executed and the reference is silently discarded, meaning the intended side effect or return value is lost. {v5}',
    correctionMessage:
        'Add parentheses () to invoke the function, or if the reference is intentional, assign it to a variable with an explicit function type.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (methodName != 'print' && methodName != 'debugPrint') {
        return;
      }

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Argument firstArg = args.first;

      // Check if argument is a simple identifier (potential tear-off)
      if (firstArg is SimpleIdentifier) {
        // Check if it looks like a function name (starts with verb)
        final String name = firstArg.name;
        if (_looksLikeFunctionName(name)) {
          reporter.atNode(firstArg);
        }
      }
    });
  }

  bool _looksLikeFunctionName(String name) {
    // Common function prefixes that indicate it should be called
    const List<String> prefixes = <String>[
      'get',
      'set',
      'fetch',
      'load',
      'save',
      'create',
      'build',
      'make',
      'compute',
      'calculate',
      'process',
      'handle',
      'on',
      'do',
      'run',
      'execute',
      'init',
      'dispose',
      'start',
      'stop',
    ];

    final String lower = name.toLowerCase();
    for (final String prefix in prefixes) {
      if (lower.startsWith(prefix) && name.length > prefix.length) {
        // Check if next char is uppercase (camelCase)
        if (name[prefix.length].toUpperCase() == name[prefix.length]) {
          return true;
        }
      }
    }
    return false;
  }
}

/// Warns when a set literal is used where another type is expected.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// This catches cases where an empty `{}` has NO written `Map` annotation
/// and NO other typing context — not a declared type, not an
/// argument/return/default-value context, not a surrounding map/list value
/// slot. With no annotation and no context, Dart silently resolves `{}` to
/// `Map<dynamic, dynamic>`, which can surprise a reader expecting a `Set`.
///
/// An empty `{}` is NOT flagged when EITHER of the following holds:
/// - the enclosing variable has a written `Map` annotation — even a raw
///   `Map` (no type arguments) or a typedef alias for one — because the
///   annotation itself already answers "did you mean Set?"; or
/// - the literal sits in ANY position that supplies a real context type
///   (a declared `Set`/`Iterable` type, a parameter type, a return type, a
///   map value slot, ...), because Dart resolves `{}` against that context
///   directly.
///
/// An unhelpful annotation (`dynamic`, `Object`) does not count as a `Map`
/// annotation, so it still falls through to the "no context" check below
/// and is flagged.
///
/// Example of **bad** code:
/// ```dart
/// var map = {};  // No context anywhere - silently becomes a Map, not a Set!
/// dynamic map = {};  // dynamic gives no disambiguation either
/// ```
///
/// Example of **good** code:
/// ```dart
/// Map<String, int> map = {};  // Explicit declared type - unambiguous
/// Map raw = {};  // Written Map annotation (even raw) - unambiguous
/// var map = <String, int>{};  // Explicit type argument - unambiguous
/// Set<int> items = {1, 2, 3};  // Explicit Set type
/// void f(Map<String, int> m) {}
/// f({});  // Argument context - unambiguous
/// ```
class AvoidMisusedSetLiteralsRule extends SaropaLintRule {
  AvoidMisusedSetLiteralsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.high;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_misused_set_literals',
    '[avoid_misused_set_literals] Set literal may be misused. '
        'Empty `{}` without type annotation creates a Map, not a Set. {v2}',
    correctionMessage:
        'Add explicit type annotation: `<Type>{}` for Set '
        'or `<K, V>{}` for Map.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      // Only check empty literals without type arguments
      if (node.elements.isNotEmpty) return;
      if (node.typeArguments != null) return;

      // A written `Map` annotation on the enclosing variable already
      // answers "did you mean Set?" for the reader — even a raw `Map`
      // (which resolves to `Map<dynamic, dynamic>`, same as no annotation
      // at all) or a typedef alias for one. Checked via the declared
      // element's resolved `type` (so a typedef is followed structurally,
      // not by re-parsing the annotation's source text), and only when
      // the annotation is explicit (`!hasImplicitType`) — `var`/inferred
      // declarations fall through to the general check below.
      final AstNode? parent = node.parent;
      if (parent is VariableDeclaration && parent.initializer == node) {
        final Element? element = parent.declaredFragment?.element;
        if (element is VariableElement && !element.hasImplicitType) {
          final DartType declaredType = element.type;
          if (declaredType is InterfaceType && declaredType.isDartCoreMap) {
            return;
          }
        }
      }

      // `node.staticType` is the analyzer's *resolved* type for this
      // literal, which already reflects Dart's own context-typing —
      // whatever position `{}` sits in (declaration, argument, default
      // value, return, map value, index assignment, `??` operand, ...).
      // When a real context type is available, Dart resolves `{}` against
      // it directly: a `Map`-compatible context yields `Map<K, V>`, an
      // `Iterable`-compatible-but-not-Map context yields `Set<E>`. Only
      // when there is NO context type at all (and no written `Map`
      // annotation, excluded above) does Dart fall back to its hardcoded
      // default of `Map<dynamic, dynamic>` — and that default-with-no-
      // context is the *only* shape where a reader could plausibly have
      // meant `Set`. So: flag exactly that structural default (dart:core
      // `Map` with both type arguments `dynamic`), not a display-string
      // comparison, so it isn't fooled by an unrelated user-defined `Map`
      // shadow or formatting differences.
      final DartType? contextType = node.staticType;
      if (contextType == null) return;
      if (contextType is InterfaceType &&
          contextType.isDartCoreMap &&
          contextType.typeArguments.every((arg) => arg is DynamicType)) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddSetOrMapTypeArgumentFix(context: context),
  ];
}

/// Warns when an object is passed as an argument to its own method.
///
/// Since: v0.1.4 | Updated: v17.14.0 | Rule version: v5
///
/// This rule catches potential circular reference bugs where an object
/// reference is passed to its own method.
///
/// **Note:** Literal values (int, double, string, bool, null) are excluded
/// from this check since they are values, not object references that could
/// cause circular reference issues. For the same reason, receivers whose
/// static type is an immutable `dart:core` value type (`DateTime`,
/// `Duration`, `int`, `double`, `num`, `String`, `bool`, `BigInt`, `Uri`) are
/// excluded: `now.isYesterday(now: now)` cannot mutate or contain itself.
///
/// Example of **bad** code:
/// ```dart
/// list.add(list);  // Adding list to itself
/// map[key] = map;  // Assigning map to itself
/// ```
///
/// Example of **good** code:
/// ```dart
/// list.add(item);
/// map[key] = value;
/// 0.isBetween(0, 10);  // OK - literals are values, not references
/// ```
class AvoidPassingSelfAsArgumentRule extends SaropaLintRule {
  AvoidPassingSelfAsArgumentRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_passing_self_as_argument',
    '[avoid_passing_self_as_argument] Object passed as an argument to its own method, creating a self-referential call. This pattern often indicates a logic error and can lead to infinite recursion, stack overflow, or unexpected mutation of the object state during method execution. {v5}',
    correctionMessage:
        'Extract the shared logic into a separate method, pass a different object, or restructure the call to eliminate the self-reference.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// `dart:core` types whose instances can never change, so passing one to its
  /// own method cannot create a cycle or mutate the receiver mid-call.
  /// Collections and `StringBuffer` are deliberately absent: they are mutable.
  static const Set<String> _immutableCoreTypes = <String>{
    'BigInt',
    'DateTime',
    'Duration',
    'String',
    'Uri',
    'bool',
    'double',
    'int',
    'num',
  };

  /// True if [type] is one of [_immutableCoreTypes] from `dart:core`. The
  /// library check stops a user class that happens to be named `DateTime` or
  /// `Duration` (and may well be mutable) from inheriting the exemption.
  /// Subclasses and implementers are not exempt, for the same reason.
  static bool _isImmutableCoreValue(DartType? type) {
    if (type is! InterfaceType) return false;
    final InterfaceElement element = type.element;
    return element.library.isDartCore &&
        _immutableCoreTypes.contains(element.name);
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target == null) return;

      // Skip literals - they are values, not object references that could
      // cause circular reference issues (e.g., 0.isBetween(0, 10) is fine)
      if (target is Literal) return;

      // Same reasoning for non-literal immutable values: comparing a
      // `DateTime` against itself as a reference date is not self-referential
      // in any hazardous sense. Gated on type, not on the argument being
      // named, so `list.addAll(iterable: list)`-style calls still report.
      if (_isImmutableCoreValue(target.staticType)) return;

      final String targetSource = target.toSource();

      // Check if any argument matches the target
      for (final Argument arg in node.argumentList.arguments) {
        final Expression actualArg = arg.argumentExpression;
        if (actualArg.toSource() == targetSource) {
          reporter.atNode(actualArg);
        }
      }
    });
  }
}

/// Warns when a function calls itself directly with no detected base case.
///
/// Since: v0.1.4 | Updated: v14.0.4 | Rule version: v6
///
/// Recursive functions can lead to stack overflow if not properly guarded.
/// Consider using iteration or ensuring proper base cases.
///
/// To avoid false positives on correct, idiomatic recursion (tree/JSON walks,
/// divide-and-conquer, parser descent), the rule suppresses the diagnostic when
/// the body has a terminating base case: a recursion-free `return`/`throw`
/// guarded by a conditional (`if (n <= 1) return 1;`), or a ternary whose
/// non-recursive branch terminates. Statically proving recursion is unbounded
/// is undecidable, so this is a heuristic that favors correct code — it can
/// miss genuinely-unbounded recursion that happens to contain an unrelated
/// guard clause. See
/// bugs/avoid_recursive_calls_false_positive_bounded_structural_recursion.md.
///
/// Example of **bad** code:
/// ```dart
/// int factorial(int n) {
///   return n * factorial(n - 1);  // Missing base case check
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// int factorial(int n) {
///   if (n <= 1) return 1;
///   return n * factorial(n - 1);
/// }
/// // or use iteration
/// int factorial(int n) {
///   int result = 1;
///   for (int i = 2; i <= n; i++) {
///     result *= i;
///   }
///   return result;
/// }
/// ```
class AvoidRecursiveCallsRule extends SaropaLintRule {
  AvoidRecursiveCallsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_recursive_calls',
    '[avoid_recursive_calls] Function contains a direct recursive call to itself with no detected terminating base case (no guard clause that returns or throws on a non-recursive path before recursing). Unbounded recursion exhausts the call stack and crashes the application with a StackOverflowError, which cannot be caught in Dart. {v6}',
    correctionMessage:
        'Add a terminating base case (an early return or throw) for every input path that does not recurse, or convert the recursion to an iterative approach using a loop or explicit stack.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      final String functionName = node.name.lexeme;
      final FunctionBody body = node.functionExpression.body;

      _checkBodyForRecursion(body, functionName, reporter);
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      final String methodName = node.name.lexeme;
      final FunctionBody body = node.body;

      _checkBodyForRecursion(body, methodName, reporter);
    });
  }

  void _checkBodyForRecursion(
    FunctionBody body,
    String functionName,
    SaropaDiagnosticReporter reporter,
  ) {
    // Suppress when the body has a terminating base case that guards the
    // recursion. The rule's own documented "good" example (factorial with
    // `if (n <= 1) return 1;`) and idiomatic structural recursion (tree/JSON
    // walks, divide-and-conquer) are correct code; reporting the mere presence
    // of a self-call is a high-volume false positive on healthy code.
    final _BaseCaseVisitor baseCaseVisitor = _BaseCaseVisitor(functionName);
    body.accept(baseCaseVisitor);
    if (baseCaseVisitor.hasBaseCase) {
      return;
    }

    final _RecursiveCallVisitor visitor = _RecursiveCallVisitor(
      functionName,
      reporter,
      code,
    );
    body.accept(visitor);
  }
}

/// True when [node] is an unqualified self-call to [functionName] (either a
/// `foo()` method-style invocation with no target, or a `foo(...)` call through
/// a bare identifier). Shared by the reporter and the base-case detector so the
/// two views of "what counts as recursion" cannot drift apart.
bool _isSelfCall(AstNode node, String functionName) {
  if (node is MethodInvocation) {
    return node.methodName.name == functionName && node.realTarget == null;
  }
  if (node is FunctionExpressionInvocation) {
    final Expression function = node.function;
    return function is SimpleIdentifier && function.name == functionName;
  }
  return false;
}

/// True when any descendant of [node] is a self-call to [functionName].
///
/// Descends fully (including into nested closures) so that a `return`/`throw`
/// whose value itself recurses — e.g. `return value.map((e) => f(e)).toList();`
/// — is NOT mistaken for a base case.
bool _containsSelfCall(AstNode node, String functionName) {
  final _SelfCallDetector detector = _SelfCallDetector(functionName);
  node.accept(detector);
  return detector.found;
}

class _RecursiveCallVisitor extends RecursiveAstVisitor<void> {
  _RecursiveCallVisitor(this.functionName, this.reporter, this.code);

  final String functionName;
  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_isSelfCall(node, functionName)) {
      reporter.atNode(node);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (_isSelfCall(node, functionName)) {
      reporter.atNode(node);
    }
    super.visitFunctionExpressionInvocation(node);
  }
}

/// Detects whether a subtree contains a self-call. Descends everywhere.
class _SelfCallDetector extends RecursiveAstVisitor<void> {
  _SelfCallDetector(this.functionName);

  final String functionName;
  bool found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_isSelfCall(node, functionName)) {
      found = true;
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (_isSelfCall(node, functionName)) {
      found = true;
    }
    super.visitFunctionExpressionInvocation(node);
  }
}

/// Detects a terminating base case in a function body: evidence that not every
/// path recurses, so the recursion is plausibly bounded by the input.
///
/// Recognized shapes (all heuristics, favoring correct code):
/// - a recursion-free `return`/`throw` guarded by a conditional construct
///   (`if`, `switch`) — the guard-clause-then-recurse idiom;
/// - a ternary (`cond ? a : b`) where exactly one branch recurses — the other
///   branch is the base case.
///
/// Does not descend into nested closures / local functions: a guarded return
/// inside a callback belongs to that callback, not to the function whose
/// recursion is being judged, so counting it would wrongly silence genuinely
/// unbounded recursion in the outer function.
class _BaseCaseVisitor extends RecursiveAstVisitor<void> {
  _BaseCaseVisitor(this.functionName);

  final String functionName;

  /// Set when a guarded terminating statement or a guarded ternary branch is
  /// found (the explicit base-case shapes).
  bool _hasGuardedTermination = false;

  /// Whether the body contains at least one direct (non-closure) self-call, and
  /// whether every such call sits inside a loop. Recursion driven solely by
  /// iterating a finite collection (tree/graph walks) is bounded by that
  /// collection — the empty-collection case is the implicit base case.
  bool _anyDirectSelfCall = false;
  bool _allDirectSelfCallsInLoop = true;

  bool get hasBaseCase =>
      _hasGuardedTermination ||
      (_anyDirectSelfCall && _allDirectSelfCallsInLoop);

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Stop at nested closures/local functions — their bodies are out of scope
    // for the enclosing function's base-case analysis.
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_isSelfCall(node, functionName)) {
      _recordDirectSelfCall(node);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (_isSelfCall(node, functionName)) {
      _recordDirectSelfCall(node);
    }
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    // A conditionally-reachable return that does not itself recurse is a base
    // case (e.g. `if (n <= 1) return 1;`, or `if (value is String) return ...`).
    if (_isConditionallyGuarded(node) &&
        !_containsSelfCall(node, functionName)) {
      _hasGuardedTermination = true;
    }
    super.visitReturnStatement(node);
  }

  @override
  void visitThrowExpression(ThrowExpression node) {
    // A guarded throw terminates the recursion just as a return does
    // (e.g. `if (depth > max) throw StateError(...);`).
    if (_isConditionallyGuarded(node) &&
        !_containsSelfCall(node, functionName)) {
      _hasGuardedTermination = true;
    }
    super.visitThrowExpression(node);
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    // Ternary base case: one branch recurses, the other terminates
    // (e.g. `n <= 1 ? 1 : n * factorial(n - 1)`).
    final bool thenRecurses = _containsSelfCall(
      node.thenExpression,
      functionName,
    );
    final bool elseRecurses = _containsSelfCall(
      node.elseExpression,
      functionName,
    );
    if (thenRecurses != elseRecurses) {
      _hasGuardedTermination = true;
    }
    super.visitConditionalExpression(node);
  }

  void _recordDirectSelfCall(AstNode node) {
    _anyDirectSelfCall = true;
    if (!_isInsideLoop(node)) {
      _allDirectSelfCallsInLoop = false;
    }
  }

  /// Walks ancestors up to (but not into) the enclosing function body, looking
  /// for a conditional construct. A terminating statement directly in the body
  /// with no conditional above it is the function's only exit, not a guard, so
  /// it does not count as a base case.
  bool _isConditionallyGuarded(AstNode node) {
    AstNode? current = node.parent;
    while (current != null && current is! FunctionBody) {
      if (current is IfStatement ||
          current is SwitchStatement ||
          current is SwitchExpression ||
          current is SwitchMember) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  /// Walks ancestors up to (but not into) the enclosing function body, looking
  /// for an iteration construct. A self-call reached only by iterating a finite
  /// collection is bounded by that collection's length.
  bool _isInsideLoop(AstNode node) {
    AstNode? current = node.parent;
    while (current != null && current is! FunctionBody) {
      if (current is ForStatement ||
          current is WhileStatement ||
          current is DoStatement) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when toString() method calls itself, causing infinite recursion.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// class User {
///   @override
///   String toString() => 'User: $this';  // Calls toString() recursively
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class User {
///   final String name;
///   @override
///   String toString() => 'User: $name';
/// }
/// ```
class AvoidRecursiveToStringRule extends SaropaLintRule {
  AvoidRecursiveToStringRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_recursive_tostring',
    '[avoid_recursive_tostring] toString() method references itself through \$this or this.toString(), creating infinite recursion. The runtime repeatedly invokes toString() until the call stack overflows, crashing the application with an unrecoverable StackOverflowError. {v5}',
    correctionMessage:
        'Reference individual fields directly (e.g. \$name, \$id) instead of \$this, or build the string using a StringBuffer to control the representation explicitly.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      if (node.name.lexeme != 'toString') return;
      if (node.returnType?.toSource() != 'String') {
        // Check if it could still be toString override
        final DartType? returnType = node.returnType?.type;
        if (returnType != null && !returnType.isDartCoreString) return;
      }

      final FunctionBody body = node.body;
      final _ToStringRecursionVisitor visitor = _ToStringRecursionVisitor(
        reporter,
        code,
      );
      body.accept(visitor);
    });
  }
}

class _ToStringRecursionVisitor extends RecursiveAstVisitor<void> {
  _ToStringRecursionVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitInterpolationExpression(InterpolationExpression node) {
    // Check for $this in string interpolation
    final Expression expression = node.expression;
    if (expression is ThisExpression) {
      reporter.atNode(node);
    }
    super.visitInterpolationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Check for this.toString() or toString() on this
    if (node.methodName.name == 'toString') {
      final Expression? target = node.realTarget;
      if (target == null || target is ThisExpression) {
        reporter.atNode(node);
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Warns when referencing discarded/underscore-prefixed variables.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Variables starting with underscore are meant to be unused.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// final _unused = getValue();
/// print(_unused); // Using a "discarded" variable
/// ```
///
/// #### GOOD:
/// ```dart
/// final value = getValue();
/// print(value);
/// ```
class AvoidReferencingDiscardedVariablesRule extends SaropaLintRule {
  AvoidReferencingDiscardedVariablesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_referencing_discarded_variables',
    '[avoid_referencing_discarded_variables] Variable prefixed with underscore is referenced after declaration. The underscore prefix signals that the value is intentionally discarded, so reading it later contradicts the naming convention and confuses developers who expect underscore-prefixed variables to be unused. {v5}',
    correctionMessage:
        'Rename the variable without the underscore prefix if it is actually used, or remove the reference if the variable should remain discarded.',
    severity: DiagnosticSeverity.WARNING,
  );

  // Cached regex for performance
  static final RegExp _discardedVarPattern = RegExp(r'^_[a-z]');

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleIdentifier((SimpleIdentifier node) {
      final String name = node.name;

      // Check for underscore-prefixed local variables (not private members)
      // Single underscore is a wildcard, we check for _name pattern
      if (name.length > 1 &&
          name.startsWith('_') &&
          !name.startsWith('__') &&
          _discardedVarPattern.hasMatch(name)) {
        // Use resolved element to distinguish locals from members/methods
        final element = node.element;

        // If we cannot resolve the element, be conservative and skip
        if (element == null) return;

        // Only flag local variables; skip class members/getters/setters/methods/etc.
        if (element is! LocalVariableElement) {
          return;
        }

        // Skip if this identifier is part of its own declaration
        final AstNode? parent = node.parent;
        if (parent is VariableDeclaration && parent.name == node.token) return;

        // Skip assignment on the left-hand side
        if (parent is AssignmentExpression && parent.leftHandSide == node) {
          return;
        }

        reporter.atNode(node);
      }
    });
  }
}

/// Warns when @pragma('vm:prefer-inline') is used redundantly.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Pragma inline annotations should only be used when necessary.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// @pragma('vm:prefer-inline')
/// int get value => 1; // Trivial getter, inlining is automatic
/// ```
///
/// #### GOOD:
/// ```dart
/// int get value => 1; // Let compiler decide
/// // OR for complex cases:
/// @pragma('vm:prefer-inline')
/// Matrix4 computeTransform() => /* complex computation */;
/// ```
class AvoidRedundantPragmaInlineRule extends SaropaLintRule {
  AvoidRedundantPragmaInlineRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_redundant_pragma_inline',
    '[avoid_redundant_pragma_inline] Pragma inline annotation applied to a trivial method that the compiler already inlines automatically. Redundant annotations add noise to the codebase, and overusing pragma inline can prevent the compiler from making better optimization decisions. {v5}',
    correctionMessage:
        'Remove the @pragma(vm:prefer-inline) annotation from simple getters, setters, and one-line methods that the compiler inlines by default.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Check for pragma annotation
      bool hasPragmaInline = false;
      Annotation? pragmaAnnotation;

      for (final Annotation annotation in node.metadata) {
        if (annotation.name.name == 'pragma') {
          final ArgumentList? args = annotation.arguments;
          if (args != null && args.arguments.isNotEmpty) {
            final Argument firstArg = args.arguments.first;
            if (firstArg is SimpleStringLiteral) {
              if (firstArg.value.contains('inline')) {
                hasPragmaInline = true;
                pragmaAnnotation = annotation;
                break;
              }
            }
          }
        }
      }

      if (!hasPragmaInline || pragmaAnnotation == null) return;

      // Check if method is trivial (expression body with simple expression)
      final FunctionBody body = node.body;
      if (body is ExpressionFunctionBody) {
        final Expression expr = body.expression;
        // Simple expressions that would inline anyway
        if (expr is SimpleIdentifier ||
            expr is Literal ||
            expr is ThisExpression ||
            expr is PrefixedIdentifier) {
          reporter.atNode(pragmaAnnotation);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveRedundantPragmaInlineFix(context: context),
  ];
}

/// Warns when String.substring() is used.
///
/// Since: v4.1.3 | Updated: v17.15.1 | Rule version: v4
///
/// `substring` can cause runtime errors if indices are out of bounds.
/// Prefer safer alternatives like pattern matching, split, or replaceRange.
///
/// Example of **bad** code:
/// ```dart
/// final result = text.substring(5, 10);
/// ```
///
/// Example of **good** code:
/// ```dart
/// final result = text.length >= 10 ? text.substring(5, 10) : text;
/// // or use split/pattern matching for extracting parts
/// ```
///
/// ### Known scope limit: bounds proven inside a callee
///
/// This rule reasons about a single `substring()` call site: its receiver,
/// its arguments, and the caller-side control flow (`if`/`while`/`for`
/// guards, indexOf/regex-derived indices) surrounding it. It cannot inline
/// a helper function's body to prove that the helper's return value is
/// always in bounds — e.g. a private, same-file helper whose every `return`
/// is provably `0 <= r <= sql.length`, used as `sql.substring(helper(sql))`
/// with no guard at the call site. Verifying that soundly across arbitrary
/// control flow (including early returns inside loops) is a data-flow/range-
/// analysis problem, not something a single-hop AST/syntax heuristic can
/// decide correctly — an attempted heuristic was reverted for being both
/// unsound (see `plans/declined/avoid_string_substring_false_positive_local_helper_bounds_argument.md`)
/// and unable to soundly change per-call-site severity without also
/// extending `SaropaDiagnosticReporter`, which is out of scope here. When
/// the helper is genuinely bounds-safe, suppress with `// ignore:` at the
/// call site rather than restructuring the code around the lint.
class AvoidSubstringRule extends SaropaLintRule {
  AvoidSubstringRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_string_substring',
    '[avoid_string_substring] substring() throws RangeError if start or end indices are out of bounds, causing runtime crashes when input lengths vary. '
        'This is especially dangerous with user input, API responses, or dynamically sized strings where the length cannot be guaranteed at compile time. {v4}',
    correctionMessage:
        'Check string length before calling substring(), or use safer alternatives such as split(), replaceRange(), or pattern matching. '
        'For optional extraction, consider an extension method that returns null for invalid ranges instead of throwing.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'substring') return;
      final DartType? targetType = node.realTarget?.staticType;
      if (targetType == null || !targetType.isDartCoreString) return;
      // Skip when an enclosing if-statement or conditional-expression
      // already proves the receiver is long enough (startsWith / endsWith /
      // explicit `.length` check on the same receiver). Without this, the
      // rule fires on safe idioms like
      //   `s.startsWith('v') ? s.substring(1) : s`
      // and forces callers to reach for `// ignore:`.
      if (_isGuardedByLengthCheck(node)) return;
      reporter.atNode(node);
    });
  }

  /// Exposed for unit tests: the pure-AST bounds-guard check used by `run`.
  /// It operates entirely on syntax (`toSource` / AST shape) with no resolved
  /// type binding, so it is verifiable on unresolved `parseString` ASTs — the
  /// only place this rule's guard logic can be exercised, since the scan CLI
  /// and most test harnesses do not populate `staticType`.
  @visibleForTesting
  static bool guardsBoundsForTesting(MethodInvocation substringCall) =>
      _isGuardedByLengthCheck(substringCall);

  /// True when [substringCall] is guarded by a bounds check — either a
  /// receiver-specific check (startsWith/endsWith/length) in an enclosing
  /// if/ternary, a loop condition that bounds a substring argument, or a
  /// preceding early-exit guard that validates a substring argument.
  ///
  /// Without these heuristics the rule fires on safe idioms like
  /// `while (offset < len) { ... text.substring(offset) ... }` or
  /// `if (idx == -1) return; text.substring(0, idx)` — both provably
  /// in-bounds from control flow but invisible to the old startsWith/
  /// endsWith/length-only check.
  static bool _isGuardedByLengthCheck(MethodInvocation substringCall) {
    final Expression? receiver = substringCall.realTarget;
    if (receiver == null) return false;
    final String receiverSource = receiver.toSource();
    final argNames = _substringArgNames(substringCall);

    // Data-flow shortcut: if every index argument is itself provably
    // in-bounds (a direct `indexOf`/`lastIndexOf` call, a regex match's
    // `.start`/`.end`/`.group(n)`, or a local variable initialized from one
    // of those), no control-flow guard is needed at all — the API contract
    // of the source already guarantees the index is valid. Without this,
    // `line.substring(0, line.indexOf(pattern))` and
    // `content.substring(headerMatch.end)` are flagged even though nothing
    // upstream needs to be checked; see
    // bugs/avoid_string_substring_false_positive_guarded_by_regex_or_indexof.md.
    if (_hasOnlySafeIndexArguments(substringCall)) return true;
    // Literal indices within a length the receiver is guaranteed to have.
    if (_fitsGuaranteedLength(substringCall)) return true;

    AstNode? prev = substringCall;
    AstNode? current = substringCall.parent;
    while (current != null) {
      if (current is IfStatement &&
          (_isInThen(current, prev) ||
              _nodeWithin(current.expression, substringCall))) {
        // Substring is in the then-branch OR evaluated inside the `if`
        // CONDITION itself (e.g. `if (i > 0 && r.hasMatch(s.substring(0, i)))`).
        // Either way the condition's receiver/arg checks bound it. Also
        // accept a regex `hasMatch(receiver)` guard — a passing match against
        // an anchored pattern (e.g. `^/[A-Za-z]:/`) proves a minimum receiver
        // length just as reliably as an explicit `.length` check, but was
        // previously only recognized in the early-exit-block branch below.
        if (_conditionGuardsLength(current.expression, receiverSource) ||
            _conditionInvolvesArgs(current.expression, argNames) ||
            _conditionHasRegexGuard(current.expression, receiverSource)) {
          return true;
        }
      } else if (current is ConditionalExpression &&
          (current.thenExpression == prev || current.elseExpression == prev)) {
        // Accept BOTH branches. For an indexOf-derived index the safe slice is
        // normally the ELSE branch (`i < 0 ? s : s.substring(0, i)`): the then
        // handles "not found". The arg/receiver checks are polarity-agnostic —
        // a condition mentioning the bounding variable proves intent either way.
        if (_conditionGuardsLength(current.condition, receiverSource) ||
            _conditionInvolvesArgs(current.condition, argNames) ||
            _conditionHasRegexGuard(current.condition, receiverSource)) {
          return true;
        }
      } else if (current is BinaryExpression &&
          current.operator.lexeme == '&&' &&
          current.rightOperand == prev) {
        // `s.startsWith('c') && s.substring(1) == 'x'` — the left operand
        // short-circuits, so the slice only runs when the guard held.
        if (_conditionGuardsLength(current.leftOperand, receiverSource) ||
            _conditionInvolvesArgs(current.leftOperand, argNames) ||
            _conditionHasRegexGuard(current.leftOperand, receiverSource)) {
          return true;
        }
      } else if (current is WhileStatement) {
        // while (offset < length) — loop condition bounds the body.
        if (_conditionInvolvesArgs(current.condition, argNames)) {
          return true;
        }
      } else if (current is ForStatement) {
        // for (...; end >= offset + 3; ...) — condition bounds the body.
        if (_forConditionInvolvesArgs(current, argNames)) return true;
      } else if (current is ForElement) {
        // Collection-for: `[for (var i = 0; i + 1 < s.length; i += 2) ...]`
        // — same loop condition as the statement form bounds the body.
        final forParts = current.forLoopParts;
        if (forParts is ForParts &&
            forParts.condition != null &&
            _conditionInvolvesArgs(forParts.condition!, argNames)) {
          return true;
        }
      } else if (current is Block) {
        // Preceding if-return/break/continue/throw that checks the substring
        // args OR proves the receiver length/format (startsWith / isEmpty /
        // regex hasMatch) — covers `if (semiIndex == -1) return;` before
        // `substring(0, semiIndex)` and `if (!s.startsWith('p/')) return;`
        // before `s.substring(2)`. Also a preceding loop whose condition
        // bounded a slice index against the receiver length (post-loop slice).
        if (_hasPrecedingEarlyExitGuard(
              current,
              prev!,
              argNames,
              receiverSource,
            ) ||
            _hasPrecedingLoopBound(current, prev, argNames, receiverSource)) {
          return true;
        }
      } else if (current is FunctionBody) {
        // Crossed a function boundary — guards above don't apply here.
        return false;
      }
      prev = current;
      current = current.parent;
    }
    return false;
  }

  /// Shortest string `DateTime.toIso8601String()` can return
  /// (`yyyy-MM-ddTHH:mm:ss.mmm`).
  static const int _minIso8601Length = 23;

  /// True when every index is an integer literal, in order, and no larger than
  /// the receiver's guaranteed minimum length. Variable indices prove nothing
  /// here and are left to the guard search.
  static bool _fitsGuaranteedLength(MethodInvocation call) {
    final Expression? receiver = call.realTarget;
    if (receiver == null) return false;
    final List<int> indices = <int>[];
    for (final Argument arg in call.argumentList.arguments) {
      if (arg is! IntegerLiteral) return false;
      final int? value = arg.value;
      if (value == null || value < 0) return false;
      // `substring(5, 2)` throws whatever the length is.
      if (indices.isNotEmpty && value < indices.last) return false;
      indices.add(value);
    }
    return indices.isNotEmpty && indices.last <= _guaranteedLength(receiver);
  }

  /// The length [receiver] is known to reach: an ISO 8601 timestamp, or an
  /// element that passed an earlier `.where((x) => x.length >= N)`.
  static int _guaranteedLength(Expression receiver) {
    if (receiver is MethodInvocation &&
        receiver.methodName.name == 'toIso8601String') {
      // A resolved non-DateTime class may format a shorter string.
      final DartType? type = receiver.realTarget?.staticType;
      if (type == null || type.element?.name == 'DateTime') {
        return _minIso8601Length;
      }
    }
    if (receiver is! SimpleIdentifier) return 0;
    final FunctionExpression? closure = receiver
        .thisOrAncestorOfType<FunctionExpression>();
    if (closure == null || singleParameterName(closure) != receiver.name) {
      return 0;
    }
    int best = 0;
    for (final WhereFilter filter in precedingWhereFilters(closure)) {
      final int length = _minLengthProvenBy(
        filter.condition,
        filter.parameterName,
      );
      if (length > best) best = length;
    }
    return best;
  }

  /// Minimum `name.length` that [condition] being true guarantees. Only `&&`
  /// is decomposed: with `||` neither side is certain to have held.
  static int _minLengthProvenBy(Expression condition, String name) {
    if (condition is PrefixedIdentifier &&
        condition.prefix.name == name &&
        condition.identifier.name == 'isNotEmpty') {
      return 1;
    }
    if (condition is! BinaryExpression) return 0;
    final String op = condition.operator.lexeme;
    final Expression left = condition.leftOperand;
    final Expression right = condition.rightOperand;
    if (op == '&&') {
      final int a = _minLengthProvenBy(left, name);
      final int b = _minLengthProvenBy(right, name);
      return a > b ? a : b;
    }
    if (left is! PrefixedIdentifier ||
        left.prefix.name != name ||
        left.identifier.name != 'length' ||
        right is! IntegerLiteral) {
      return 0;
    }
    final int value = right.value ?? 0;
    if (op == '>=' || op == '==') return value;
    return op == '>' ? value + 1 : 0;
  }

  static bool _isInThen(IfStatement ifStmt, AstNode? prev) {
    return ifStmt.thenStatement == prev;
  }

  static bool _conditionGuardsLength(
    Expression condition,
    String receiverSource,
  ) {
    final source = condition.toSource();
    // Word-boundary RegExp rather than String.contains — substring matching on
    // identifier-bearing source text is this project's #1 false-positive
    // source (see test/integrity/anti_pattern_detection_test.dart). Escape
    // the receiver in case it contains regex metacharacters.
    final guardCheck = RegExp(
      '${RegExp.escape(receiverSource)}\\.(startsWith|endsWith)\\(',
    );
    if (guardCheck.hasMatch(source)) {
      return true;
    }
    // Emptiness guard: `s.isEmpty` / `s.isNotEmpty` proves `length >= 1` in the
    // appropriate branch, which is sufficient for the common `substring(1)` /
    // `substring(0, 1)` idioms (e.g. `s.isEmpty ? s : s.substring(1)`).
    final emptinessCheck = RegExp(
      '${RegExp.escape(receiverSource)}\\.(isEmpty|isNotEmpty)\\b',
    );
    if (emptinessCheck.hasMatch(source)) {
      return true;
    }
    // Explicit length comparison: `s.length >= N`, `s.length > N`,
    // `s.length == N`, etc. The lookahead allows whitespace + comparator.
    final lengthCheck = RegExp(
      '${RegExp.escape(receiverSource)}\\.length\\s*[<>=!]',
    );
    return lengthCheck.hasMatch(source);
  }

  /// True when [condition] source text contains any identifier from
  /// [argNames] at a word boundary. This catches conditions like
  /// `ampIndex > offset`, `semiIndex == -1`, or `offset < length` where
  /// the programmer is clearly managing the bounds of substring arguments.
  static bool _conditionInvolvesArgs(
    Expression condition,
    Set<String> argNames,
  ) {
    if (argNames.isEmpty) return false;
    final source = condition.toSource();
    return argNames.any((arg) {
      // Word-boundary match prevents 'offset' matching 'currentOffset'.
      return RegExp('\\b${RegExp.escape(arg)}\\b').hasMatch(source);
    });
  }

  /// Extracts the for-loop condition and checks if it involves any
  /// substring argument names.
  static bool _forConditionInvolvesArgs(
    ForStatement forStmt,
    Set<String> argNames,
  ) {
    final parts = forStmt.forLoopParts;
    if (parts is! ForParts || parts.condition == null) return false;
    return _conditionInvolvesArgs(parts.condition!, argNames);
  }

  /// True when [block] contains a preceding sibling (before [childStmt])
  /// that is an if-statement with an early exit (return / break / continue /
  /// throw) whose condition references one of the [argNames].
  ///
  /// This is the indexOf-derived-bounds heuristic: code like
  ///   `final idx = s.indexOf(';'); if (idx == -1) return;`
  /// followed by `s.substring(0, idx)` means `idx` is a valid index
  /// because the -1 case already bailed out.
  /// Uses the shared [findPrecedingGuardInBlock] utility to detect preceding
  /// early-exit guards that validate substring arguments or receiver length.
  static bool _hasPrecedingEarlyExitGuard(
    Block block,
    AstNode childStmt,
    Set<String> argNames,
    String receiverSource,
  ) {
    // No `argNames.isEmpty` short-circuit: a receiver-level guard
    // (`if (s.isEmpty) return;`, `if (!s.startsWith('p/')) return;`,
    // `if (!pattern.hasMatch(s)) return;`) proves the bound even when the
    // substring index is a literal (empty arg-name set).
    return findPrecedingGuardInBlock(
      block,
      childStmt,
      requireNoElse: false,
      predicate: (Expression cond) =>
          _conditionInvolvesArgs(cond, argNames) ||
          _conditionGuardsLength(cond, receiverSource) ||
          _conditionHasRegexGuard(cond, receiverSource),
    );
  }

  /// True when [block] contains a preceding loop (`while` / `for` / `do`) whose
  /// condition bounds a substring argument against the receiver's `.length`.
  /// Covers post-loop slices like
  ///   `while (i < source.length && ...) i++; return source.substring(start, i);`
  /// where `i` was bounded to `<= source.length` by the loop it followed.
  static bool _hasPrecedingLoopBound(
    Block block,
    AstNode childStmt,
    Set<String> argNames,
    String receiverSource,
  ) {
    if (argNames.isEmpty) return false;
    for (final stmt in block.statements) {
      if (identical(stmt, childStmt)) break;
      Expression? condition;
      if (stmt is WhileStatement) {
        condition = stmt.condition;
      } else if (stmt is DoStatement) {
        condition = stmt.condition;
      } else if (stmt is ForStatement) {
        final ForLoopParts parts = stmt.forLoopParts;
        if (parts is ForParts) condition = parts.condition;
      }
      if (condition == null) continue;
      final bool boundsReceiverLength = RegExp(
        '${RegExp.escape(receiverSource)}\\.length',
      ).hasMatch(condition.toSource());
      if (boundsReceiverLength && _conditionInvolvesArgs(condition, argNames)) {
        return true;
      }
    }
    return false;
  }

  /// True when [condition] applies a regex format guard to the substring
  /// [receiverSource] — `pattern.hasMatch(receiver)`. A passing regex
  /// (e.g. `^\d{4}$`) validates the receiver's format and, with it, a minimum
  /// length, so a slice gated behind `if (!pattern.hasMatch(key)) return;` is
  /// in-bounds even though the rule cannot parse the pattern itself.
  static bool _conditionHasRegexGuard(
    Expression condition,
    String receiverSource,
  ) {
    final String source = condition.toSource();
    return RegExp(
      '\\.hasMatch\\(\\s*${RegExp.escape(receiverSource)}\\s*\\)',
    ).hasMatch(source);
  }

  /// True when [node] lies textually within [ancestor] (offset containment).
  /// Used to detect a substring evaluated inside an `if` condition rather than
  /// its then-branch.
  static bool _nodeWithin(AstNode ancestor, AstNode node) {
    return ancestor.offset <= node.offset && node.end <= ancestor.end;
  }

  // Exit detection uses shared containsEarlyExit from early_exit_guard_utils

  /// True when every argument passed to [substringCall] is provably a valid
  /// index — either directly ([_isSafeIndexSource]) or via a local variable
  /// whose initializer was one. Requires at least one argument (an empty
  /// argument list, i.e. `substring()` with no args, is meaningless here and
  /// falls through to the normal guard search).
  static bool _hasOnlySafeIndexArguments(MethodInvocation substringCall) {
    final arguments = substringCall.argumentList.arguments;
    if (arguments.isEmpty) return false;
    for (final arg in arguments) {
      if (_isSafeIndexSource(arg.argumentExpression)) continue;
      if (arg is SimpleIdentifier) {
        final Expression? initializer = _findLocalInitializer(arg);
        if (initializer != null && _isSafeIndexSource(initializer)) continue;
      }
      // At least one argument isn't provably safe — fall back to the
      // control-flow guard search in the caller.
      return false;
    }
    return true;
  }

  /// True when [expr] is an expression whose value is guaranteed to be a
  /// valid string index by the API contract of the call/property itself:
  /// `indexOf`/`lastIndexOf` (return `-1` or an offset within the searched
  /// string — callers that don't check for `-1` are a separate concern, not
  /// an out-of-bounds one) or a `RegExpMatch`'s `.start`/`.end`/`.group(n)`
  /// (always within the matched string's bounds). Detected by property/method
  /// name only (no resolved-type check) — see the false-positive doctrine in
  /// Skill(lint-rules): these names are specific enough (`.start`/`.end` on a
  /// match object, not e.g. a generic range type) that the name-based check
  /// is an acceptable, narrowly-scoped exception.
  static bool _isSafeIndexSource(Expression arg) {
    Expression expr = arg;
    while (expr is ParenthesizedExpression) {
      expr = expr.expression;
    }
    if (expr is MethodInvocation) {
      final String name = expr.methodName.name;
      return name == 'indexOf' || name == 'lastIndexOf' || name == 'group';
    }
    if (expr is PropertyAccess) {
      final String name = expr.propertyName.name;
      return name == 'start' || name == 'end';
    }
    if (expr is PrefixedIdentifier) {
      final String name = expr.identifier.name;
      return name == 'start' || name == 'end';
    }
    return false;
  }

  /// Walks up from [arg] through enclosing blocks (stopping at the function
  /// boundary) looking for a local variable declaration matching [arg]'s
  /// name, returning its initializer. This is a single-hop, order-agnostic
  /// lookup (it does not verify the declaration precedes the use, or that
  /// the variable is never reassigned) — deliberately shallow, since the
  /// only thing it feeds into ([_isSafeIndexSource]) is a narrow allowlist
  /// of provably-safe initializers, not general guard reasoning.
  static Expression? _findLocalInitializer(SimpleIdentifier arg) {
    AstNode? node = arg.parent;
    while (node != null && node is! FunctionBody) {
      if (node is Block) {
        for (final stmt in node.statements) {
          if (stmt is VariableDeclarationStatement) {
            for (final decl in stmt.variables.variables) {
              if (decl.name.lexeme == arg.name) {
                return decl.initializer;
              }
            }
          }
        }
      }
      node = node.parent;
    }
    return null;
  }

  /// Collects all identifier names referenced in the substring arguments.
  ///
  /// For `substring(offset)` → `{offset}`.
  /// For `substring(digitStart, semiIndex + 1)` → `{digitStart, semiIndex}`.
  /// Literal integers are ignored — only variable references matter.
  static Set<String> _substringArgNames(MethodInvocation call) {
    final names = <String>{};
    for (final arg in call.argumentList.arguments) {
      _collectIdentifierNames(arg.argumentExpression, names);
    }
    return names;
  }

  /// Recursively collects identifier names from an expression tree.
  /// Handles simple variables, binary expressions (offset + 3), prefix
  /// expressions (-offset), and parenthesized expressions.
  static void _collectIdentifierNames(Expression expr, Set<String> names) {
    if (expr is SimpleIdentifier) {
      names.add(expr.name);
    } else if (expr is BinaryExpression) {
      _collectIdentifierNames(expr.leftOperand, names);
      _collectIdentifierNames(expr.rightOperand, names);
    } else if (expr is PrefixExpression) {
      _collectIdentifierNames(expr.operand, names);
    } else if (expr is ParenthesizedExpression) {
      _collectIdentifierNames(expr.expression, names);
    } else if (expr is PostfixExpression) {
      // `m.i!` — unwrap the null-assertion to reach the target.
      _collectIdentifierNames(expr.operand, names);
    } else if (expr is PrefixedIdentifier) {
      // `prefix.length`, `match.start` — collect BOTH the prefix and the
      // property so a guard referencing either is recognized. Without this the
      // arg-name set is empty and EVERY argument-based guard short-circuits to
      // false, re-flagging provably in-bounds slices (this project's most
      // common avoid_string_substring false-positive class).
      names.add(expr.prefix.name);
      names.add(expr.identifier.name);
    } else if (expr is PropertyAccess) {
      // `m.i`, `obj.field.length`
      final Expression? target = expr.target;
      if (target != null) _collectIdentifierNames(target, names);
      names.add(expr.propertyName.name);
    } else if (expr is IndexExpression) {
      // `split[0]` — the receiver name (`split`) is what a guard would mention.
      _collectIdentifierNames(expr.realTarget, names);
    }
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AvoidSubstringTodoFix(context: context),
  ];
}

/// Warns when unknown pragma annotations are used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Only known pragma values should be used.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// @pragma('unknown:value')
/// void foo() { }
/// ```
///
/// #### GOOD:
/// ```dart
/// @pragma('vm:prefer-inline')
/// void foo() { }
/// ```
class AvoidUnknownPragmaRule extends SaropaLintRule {
  AvoidUnknownPragmaRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unknown_pragma',
    '[avoid_unknown_pragma] Unrecognized pragma annotation detected. Unknown pragmas are silently ignored by the Dart compiler, which means the intended optimization or behavior hint has no effect and may mislead developers into thinking the code is optimized when it is not. {v3}',
    correctionMessage:
        'Use a recognized pragma value such as vm:prefer-inline, vm:never-inline, or dart2js:tryInline, or remove the annotation entirely.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _knownPragmas = <String>{
    'vm:prefer-inline',
    'vm:never-inline',
    'vm:entry-point',
    'vm:external-name',
    'vm:invisible',
    'vm:recognized',
    'vm:idempotent',
    'vm:cachable-idempotent',
    'vm:isolate-unsendable',
    'vm:deeply-immutable',
    'vm:awaiter-link',
    'dart2js:noInline',
    'dart2js:tryInline',
    'dart2js:as:trust',
    'dart2js:late:check',
    'dart2js:late:trust',
    'dart2js:resource-identifier',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAnnotation((Annotation node) {
      if (node.name.name != 'pragma') return;

      final ArgumentList? args = node.arguments;
      if (args == null || args.arguments.isEmpty) return;

      final Argument firstArg = args.arguments.first;
      if (firstArg is! SimpleStringLiteral) return;

      final String pragmaValue = firstArg.value;
      if (!_knownPragmas.contains(pragmaValue)) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        DeleteUnknownPragmaFix(context: context),
  ];
}

/// Warns when a function parameter is unused.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// Unused parameters can indicate dead code or incomplete implementation.
///
/// Example of **bad** code:
/// ```dart
/// void process(String data, int count) {
///   print(data);  // count is never used
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// void process(String data, int count) {
///   print('$data x $count');
/// }
/// // Or mark as intentionally unused:
/// void process(String data, int _) { ... }
/// ```
class AvoidUnusedParametersRule extends SaropaLintRule {
  AvoidUnusedParametersRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unused_parameters',
    '[avoid_unused_parameters] Function parameter is declared but never referenced in the function body. Unused parameters add cognitive overhead for callers who must provide a value that has no effect, and they mask API design issues — either remove the parameter or complete the implementation that was supposed to use it. {v6}',
    correctionMessage:
        'Remove the parameter from the function signature, or prefix it with an underscore to indicate it is intentionally unused for interface conformance.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _checkParameters(
        node.functionExpression.parameters,
        node.functionExpression.body,
        reporter,
      );
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      // Skip overrides (parameters may be required by interface)
      for (final Annotation annotation in node.metadata) {
        if (annotation.name.name == 'override') {
          return;
        }
      }

      _checkParameters(node.parameters, node.body, reporter);
    });
  }

  void _checkParameters(
    FormalParameterList? params,
    FunctionBody? body,
    SaropaDiagnosticReporter reporter,
  ) {
    if (params == null || body == null) return;

    // Only check bodies that contain actual implementation code.
    // Abstract/external methods produce EmptyFunctionBody (`;`), native methods
    // produce NativeFunctionBody — neither has code that could reference params,
    // so flagging them is a false positive (#319).  Checking positively for the
    // two implementation body types (block `{}` and expression `=>`) is more
    // robust than enumerating the no-op types, since any future body subclass
    // without implementation is automatically excluded.
    if (body is! BlockFunctionBody && body is! ExpressionFunctionBody) return;

    // Collect parameter names
    final Map<String, FormalParameter> paramMap = <String, FormalParameter>{};
    for (final FormalParameter param in params.parameters) {
      final String? name = param.name?.lexeme;
      if (name != null && !name.startsWith('_')) {
        paramMap[name] = param;
      }
    }

    if (paramMap.isEmpty) return;

    // Find all used identifiers in the body
    final Set<String> usedNames = <String>{};
    body.visitChildren(_IdentifierCollector(usedNames));

    // Report unused parameters
    for (final MapEntry<String, FormalParameter> entry in paramMap.entries) {
      if (!usedNames.contains(entry.key)) {
        reporter.atNode(entry.value, code);
      }
    }
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PrefixUnusedParameterFix(context: context),
  ];
}

class _IdentifierCollector extends RecursiveAstVisitor<void> {
  _IdentifierCollector(this.names);
  final Set<String> names;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    names.add(node.name);
    super.visitSimpleIdentifier(node);
  }
}

/// Warns when weak cryptographic algorithms like MD5 or SHA1 are used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// MD5 and SHA1 are considered cryptographically broken and should not be used
/// for security purposes.
///
/// Example of **bad** code:
/// ```dart
/// import 'dart:convert';
/// import 'package:crypto/crypto.dart';
/// final hash = md5.convert(utf8.encode('password'));
/// final hash2 = sha1.convert(utf8.encode('password'));
/// ```
///
/// Example of **good** code:
/// ```dart
/// import 'package:crypto/crypto.dart';
/// final hash = sha256.convert(utf8.encode('password'));
/// ```
class AvoidWeakCryptographicAlgorithmsRule extends SaropaLintRule {
  AvoidWeakCryptographicAlgorithmsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_weak_cryptographic_algorithms',
    '[avoid_weak_cryptographic_algorithms] Weak or deprecated cryptographic algorithm detected (e.g. MD5, SHA-1). These algorithms have known collision vulnerabilities that allow attackers to forge hashes, compromising data integrity verification, password storage, and digital signature validation. {v5}',
    correctionMessage:
        'Replace with a stronger algorithm such as SHA-256, SHA-512, or bcrypt for password hashing. Use the crypto or pointycastle package for secure implementations.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _weakAlgorithms = <String>{
    'md5',
    'sha1',
    'MD5',
    'SHA1',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSimpleIdentifier((SimpleIdentifier node) {
      if (_weakAlgorithms.contains(node.name)) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceWeakCryptoFix(context: context),
  ];
}

/// Warns when a function returns a value that should have @useResult.
///
/// Since: v4.9.5 | Updated: v4.13.0 | Rule version: v5
class MissingUseResultAnnotationRule extends SaropaLintRule {
  MissingUseResultAnnotationRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'missing_use_result_annotation',
    '[missing_use_result_annotation] Function returns a value without @useResult annotation. Callers may accidentally ignore the return value, leading to missed error handling, lost data transformations, or incorrectly assuming the function has side effects when it does not. {v5}',
    correctionMessage:
        'Add @useResult annotation above the function declaration to signal that the returned value must be used. Include a reason parameter explaining what happens if the value is ignored.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddUseResultFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      // Skip void returns and setters
      if (node.isSetter) return;
      final TypeAnnotation? returnType = node.returnType;
      if (returnType == null) return;

      final String typeStr = returnType.toSource();
      if (typeStr == 'void' || typeStr == 'Future<void>') return;

      // Skip if already has useResult annotation
      for (final Annotation annotation in node.metadata) {
        final String name = annotation.name.name;
        if (name == 'useResult' || name == 'UseResult') return;
      }

      // Check for common builder/factory patterns that should use @useResult
      final String methodName = node.name.lexeme;
      const List<String> builderPatterns = <String>[
        'build',
        'create',
        'make',
        'generate',
        'compute',
        'calculate',
        'parse',
        'convert',
        'transform',
      ];

      for (final String pattern in builderPatterns) {
        if (methodName.toLowerCase().startsWith(pattern)) {
          reporter.atToken(node.name, code);
          return;
        }
      }
    });
  }
}

/// Warns when a member is declared with type `Object`.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Using Object type is often a sign of missing generics or improper typing.
///
/// Example of **bad** code:
/// ```dart
/// class MyClass {
///   Object data;  // Too generic
///   Object process(Object input) => input;
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class MyClass<T> {
///   T data;
///   T process(T input) => input;
/// }
/// ```
class NoObjectDeclarationRule extends SaropaLintRule {
  NoObjectDeclarationRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'no_object_declaration',
    '[no_object_declaration] Member declared with type Object, which erases all type information. Accessing any property or method requires an unsafe downcast, bypassing compile-time type checking and risking runtime cast errors that could have been prevented with a more specific type. {v4}',
    correctionMessage:
        'Replace Object with the most specific type that applies, use generics to preserve type information, or use a sealed class hierarchy for known subtypes.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFieldDeclaration((FieldDeclaration node) {
      final TypeAnnotation? type = node.fields.type;
      if (type is NamedType && type.name.lexeme == 'Object') {
        reporter.atNode(type);
      }
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      final TypeAnnotation? returnType = node.returnType;
      if (returnType is NamedType && returnType.name.lexeme == 'Object') {
        reporter.atNode(returnType);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceObjectWithDynamicFix(context: context),
  ];
}

/// Warns when only one inlining annotation is used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// If using vm:prefer-inline, also use dart2js:tryInline for consistency.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// @pragma('vm:prefer-inline')
/// void foo() { }
/// ```
///
/// #### GOOD:
/// ```dart
/// @pragma('vm:prefer-inline')
/// @pragma('dart2js:tryInline')
/// void foo() { }
/// ```
class AvoidAlwaysNullParametersRule extends SaropaLintRule {
  AvoidAlwaysNullParametersRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_always_null_parameters',
    '[avoid_always_null_parameters] Parameter is explicitly passed as null at every call site. Passing null as a constant argument adds noise, makes the call site harder to read, and defeats the purpose of optional parameters, which default to null when omitted. {v4}',
    correctionMessage:
        'Omit the parameter entirely and let the default value apply, or if null has semantic meaning, document why it is passed explicitly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check each method invocation for null arguments
    context.addMethodInvocation((MethodInvocation node) {
      for (final Argument arg in node.argumentList.arguments) {
        // Only check named parameters passed as explicit null
        if (arg is NamedArgument && arg.argumentExpression is NullLiteral) {
          reporter.atNode(arg);
        }
      }
    });

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      for (final Argument arg in node.argumentList.arguments) {
        // Only check named parameters passed as explicit null
        if (arg is NamedArgument && arg.argumentExpression is NullLiteral) {
          reporter.atNode(arg);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveAlwaysNullArgumentFix(context: context),
  ];
}

/// Warns when an instance method assigns to a static field.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Example of **bad** code:
/// ```dart
/// class Foo {
///   static int counter = 0;
///   void increment() {
///     counter++;  // Instance method modifying static
///   }
/// }
/// ```
class AvoidAssigningToStaticFieldRule extends SaropaLintRule {
  AvoidAssigningToStaticFieldRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_assigning_to_static_field',
    '[avoid_assigning_to_static_field] Instance method modifies a static field, coupling instance behavior to global state. This makes the class unpredictable because any instance can silently alter shared state, causing race conditions in concurrent code and making tests unreliable. {v3}',
    correctionMessage:
        'Move the assignment to a static method if the modification is class-level, or convert the static field to an instance field if the state should be per-instance.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration classNode) {
      // Collect static field names
      final Set<String> staticFields = <String>{};
      for (final ClassMember member in classNode.bodyMembers) {
        if (member is FieldDeclaration && member.isStatic) {
          for (final VariableDeclaration field in member.fields.variables) {
            staticFields.add(field.name.lexeme);
          }
        }
      }

      if (staticFields.isEmpty) return;

      // Check instance methods
      for (final ClassMember member in classNode.bodyMembers) {
        if (member is MethodDeclaration && !member.isStatic) {
          _checkMethodBody(member.body, staticFields, reporter);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        DeleteStaticFieldAssignmentFix(context: context),
  ];

  void _checkMethodBody(
    FunctionBody body,
    Set<String> staticFields,
    SaropaDiagnosticReporter reporter,
  ) {
    body.visitChildren(
      _StaticFieldAssignmentVisitor(staticFields, reporter, _code),
    );
  }
}

class _StaticFieldAssignmentVisitor extends RecursiveAstVisitor<void> {
  _StaticFieldAssignmentVisitor(this.staticFields, this.reporter, this.code);

  final Set<String> staticFields;
  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression left = node.leftHandSide;
    if (left is SimpleIdentifier && staticFields.contains(left.name)) {
      reporter.atNode(node);
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    final Expression operand = node.operand;
    if (operand is SimpleIdentifier && staticFields.contains(operand.name)) {
      reporter.atNode(node);
    }
    super.visitPostfixExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    final Expression operand = node.operand;
    final TokenType op = node.operator.type;
    if ((op == TokenType.PLUS_PLUS || op == TokenType.MINUS_MINUS) &&
        operand is SimpleIdentifier &&
        staticFields.contains(operand.name)) {
      reporter.atNode(node);
    }
    super.visitPrefixExpression(node);
  }
}

/// Warns when an async method is called in a sync function without await.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// void doWork() {
///   fetchData();  // Async call, result ignored
/// }
/// ```
class AvoidAsyncCallInSyncFunctionRule extends SaropaLintRule {
  AvoidAsyncCallInSyncFunctionRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.high;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_async_call_in_sync_function',
    '[avoid_async_call_in_sync_function] Async function called inside a synchronous function without handling the returned Future. The Future is silently discarded, so any errors thrown by the async operation are swallowed and any result is lost, making failures invisible. {v5}',
    correctionMessage:
        'Mark the enclosing function as async and await the call, chain with .then()/.catchError() for explicit handling, or wrap with unawaited() to document the intentional fire-and-forget.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        WrapUnawaitedFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (_shouldReport(node)) {
        reporter.atNode(node);
      }
    });
  }

  bool _shouldReport(MethodInvocation node) {
    // Map.remove(key) returns the stored value; no Future is created.
    if (isMapRemoveCall(node)) return false;

    // Check if the return type is Future
    final DartType? returnType = node.staticType;
    if (returnType == null) return false;

    final String typeName = returnType.getDisplayString();
    if (!typeName.startsWith('Future')) return false;

    // Check if we're in a sync function
    final FunctionBody? body = _findEnclosingFunctionBody(node);
    if (body == null || body.isAsynchronous) return false;

    // Exempt cleanup calls in lifecycle methods — standard Flutter pattern.
    // dispose/didUpdateWidget/deactivate cannot be async, and
    // cancel()/close() are expected fire-and-forget cleanup calls.
    if (_isCleanupInLifecycle(node, body)) return false;

    // Exempt StreamController.close() in void callbacks (onDone/onError)
    if (_isCloseInVoidCallback(node)) return false;

    // Walk through transparent wrappers (parentheses, postfix !)
    AstNode? parent = node.parent;
    while (parent is ParenthesizedExpression || parent is PostfixExpression) {
      parent = parent?.parent;
    }

    // OK if assigned, awaited, returned, or passed as argument
    if (parent is VariableDeclaration) return false;
    if (parent is AssignmentExpression) return false;
    if (parent is ReturnStatement) return false;
    if (parent is ArgumentList) return false;
    if (parent is AwaitExpression) return false;
    if (parent is MethodInvocation) {
      final String name = parent.methodName.name;
      if (name == 'then' ||
          name == 'catchError' ||
          name == 'whenComplete' ||
          name == 'ignore') {
        return false;
      }
    }

    // Unhandled Future in sync context
    return parent is ExpressionStatement;
  }

  FunctionBody? _findEnclosingFunctionBody(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionBody) return current;
      current = current.parent;
    }
    return null;
  }

  /// Cleanup calls (cancel/close) in lifecycle methods are safe.
  /// These methods cannot be async and fire-and-forget is expected.
  bool _isCleanupInLifecycle(
    MethodInvocation node,
    FunctionBody enclosingBody,
  ) {
    final AstNode? declaration = enclosingBody.parent;
    if (declaration is! MethodDeclaration) return false;

    final String name = declaration.name.lexeme;
    if (name != 'dispose' &&
        name != 'didUpdateWidget' &&
        name != 'deactivate') {
      return false;
    }

    final String called = node.methodName.name;
    return called == 'cancel' || called == 'close';
  }

  /// StreamController.close() in onDone/onError callbacks is safe.
  /// These callbacks are void Function(), so await is impossible.
  bool _isCloseInVoidCallback(MethodInvocation node) {
    if (node.methodName.name != 'close') return false;

    final Expression? target = node.target;
    if (target != null) {
      final DartType? type = target.staticType;
      if (type is InterfaceType && type.element.name != 'StreamController') {
        return false;
      }
    }

    AstNode? current = node.parent;
    while (current != null) {
      if (current is NamedArgument) {
        final String name = current.name.lexeme;
        return name == 'onDone' || name == 'onError';
      }
      if (current is MethodDeclaration || current is FunctionDeclaration) {
        break;
      }
      current = current.parent;
    }
    return false;
  }
}

/// Warns when loop conditions are too complex.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// while (a && b || c && d && e) { }
/// ```
class AvoidContradictoryExpressionsRule extends SaropaLintRule {
  AvoidContradictoryExpressionsRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_contradictory_expressions',
    '[avoid_contradictory_expressions] Contradictory conditions detected where two expressions cannot both be true simultaneously. This creates unreachable code paths that silently skip intended logic, indicating a logic error that may cause incorrect behavior or missed edge cases. {v3}',
    correctionMessage:
        'Review the boolean logic to ensure conditions are compatible, remove the contradictory branch, or correct the expression to reflect the intended behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      if (node.operator.type != TokenType.AMPERSAND_AMPERSAND) return;

      // Check for x == null && x.something
      final Expression left = node.leftOperand;
      final Expression right = node.rightOperand;

      if (_isNullCheck(left, true)) {
        final String? varName = _getNullCheckedVariable(left);
        if (varName != null && _usesVariable(right, varName)) {
          reporter.atNode(node);
        }
      }

      // Check for opposite comparisons like x > 5 && x < 3
      if (left is BinaryExpression && right is BinaryExpression) {
        if (_areOppositeComparisons(left, right)) {
          reporter.atNode(node);
        }
      }
    });
  }

  bool _isNullCheck(Expression expr, bool checkingForNull) {
    if (expr is BinaryExpression) {
      final TokenType op = expr.operator.type;
      if (checkingForNull) {
        return op == TokenType.EQ_EQ &&
            (expr.leftOperand is NullLiteral ||
                expr.rightOperand is NullLiteral);
      }
      return op == TokenType.BANG_EQ &&
          (expr.leftOperand is NullLiteral || expr.rightOperand is NullLiteral);
    }
    return false;
  }

  String? _getNullCheckedVariable(Expression expr) {
    if (expr is BinaryExpression) {
      final right = expr.rightOperand;
      if (expr.leftOperand is NullLiteral && right is SimpleIdentifier) {
        return right.name;
      }
      final left = expr.leftOperand;
      if (expr.rightOperand is NullLiteral && left is SimpleIdentifier) {
        return left.name;
      }
    }
    return null;
  }

  bool _usesVariable(Expression expr, String varName) {
    if (expr is SimpleIdentifier) return expr.name == varName;
    if (expr is PrefixedIdentifier) return expr.prefix.name == varName;
    if (expr is PropertyAccess) {
      final Expression? target = expr.target;
      if (target is SimpleIdentifier) return target.name == varName;
    }
    if (expr is MethodInvocation) {
      final Expression? target = expr.target;
      if (target is SimpleIdentifier) return target.name == varName;
    }
    if (expr is BinaryExpression) {
      return _usesVariable(expr.leftOperand, varName) ||
          _usesVariable(expr.rightOperand, varName);
    }
    return false;
  }

  bool _areOppositeComparisons(BinaryExpression left, BinaryExpression right) {
    // Very basic check for x > a && x < b where b < a
    // Full implementation would be more sophisticated
    final String leftSource = left.leftOperand.toSource();
    final String rightSource = right.leftOperand.toSource();

    if (leftSource != rightSource) return false;

    final TokenType leftOp = left.operator.type;
    final TokenType rightOp = right.operator.type;

    // Check for obvious contradictions like x > 5 && x < 3
    if ((leftOp == TokenType.GT || leftOp == TokenType.GT_EQ) &&
        (rightOp == TokenType.LT || rightOp == TokenType.LT_EQ)) {
      final Expression leftVal = left.rightOperand;
      final Expression rightVal = right.rightOperand;

      if (leftVal is IntegerLiteral && rightVal is IntegerLiteral) {
        // x > 5 && x < 3 is a contradiction
        if (leftVal.value != null &&
            rightVal.value != null &&
            leftVal.value! >= rightVal.value!) {
          return true;
        }
      }
    }

    return false;
  }
}

/// Warns when catch blocks have identical bodies.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// try { ... }
/// on FormatException catch (e) { print(e); }
/// on IOException catch (e) { print(e); }  // Same as above
/// ```
class AvoidIdenticalExceptionHandlingBlocksRule extends SaropaLintRule {
  AvoidIdenticalExceptionHandlingBlocksRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  @override
  Set<FileType>? get applicableFileTypes => {FileType.bloc};

  static const LintCode _code = LintCode(
    'avoid_identical_exception_handling_blocks',
    '[avoid_identical_exception_handling_blocks] Multiple catch blocks contain identical handling code. Duplicated exception handling increases maintenance burden because changes must be applied to every copy, and missed updates lead to inconsistent error recovery behavior. {v5}',
    correctionMessage:
        'Combine the exception types into a single catch clause (e.g. on FormatException, IOException catch (e)) or extract the shared handling into a helper method.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addTryStatement((TryStatement node) {
      final NodeList<CatchClause> catches = node.catchClauses;
      if (catches.length < 2) return;

      final List<String> bodies = <String>[];
      for (final CatchClause clause in catches) {
        bodies.add(clause.body.toSource());
      }

      // Check for duplicates
      final Set<String> seen = <String>{};
      for (int i = 0; i < bodies.length; i++) {
        if (seen.contains(bodies[i])) {
          reporter.atNode(catches[i], code);
        }
        seen.add(bodies[i]);
      }
    });
  }
}

/// Warns when a late final field is assigned twice.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// late final int value;
/// void init() {
///   value = 1;
///   value = 2;  // Error at runtime
/// }
/// ```
class AvoidMissingCompleterStackTraceRule extends SaropaLintRule {
  AvoidMissingCompleterStackTraceRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_missing_completer_stack_trace',
    '[avoid_missing_completer_stack_trace] Completer.completeError() called without passing the stack trace as the second argument. Without the original stack trace, error reports show only the completeError() call site instead of the actual failure origin, making debugging asynchronous errors significantly harder. {v4}',
    correctionMessage:
        'Pass the stack trace as the second argument to completeError(error, stackTrace) to preserve the full async error chain for debugging.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'completeError') return;

      // Check argument count
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.length < 2) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when a map indexed by enum is missing some enum values.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Example of **bad** code:
/// ```dart
/// enum Status { active, inactive, pending }
/// final map = {Status.active: 'A', Status.inactive: 'I'};  // Missing pending
/// ```
class AvoidSimilarNamesRule extends SaropaLintRule {
  AvoidSimilarNamesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_similar_names',
    '[avoid_similar_names] Variable name differs from another in-scope variable by only one or two characters. Near-identical names increase the risk of accidentally using the wrong variable, producing subtle bugs that pass code review because the names look correct at a glance. {v4}',
    correctionMessage:
        'Rename one or both variables to be more distinct, using descriptive names that clearly convey their different purposes (e.g. userInput vs validatedInput).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      final List<String> names = <String>[];
      final List<Token> tokens = <Token>[];

      node.visitChildren(_VariableCollector(names, tokens));

      // Check for similar names
      for (int i = 0; i < names.length; i++) {
        for (int j = i + 1; j < names.length; j++) {
          if (_areTooSimilar(names[i], names[j])) {
            reporter.atToken(tokens[j], code);
          }
        }
      }
    });
  }

  bool _areTooSimilar(String a, String b) {
    // Skip if one is much longer than the other
    if ((a.length - b.length).abs() > 2) return false;

    // Check for common confusable patterns
    // 1 and l, 0 and O
    final String normalizedA = a
        .replaceAll('1', 'l')
        .replaceAll('0', 'O')
        .toLowerCase();
    final String normalizedB = b
        .replaceAll('1', 'l')
        .replaceAll('0', 'O')
        .toLowerCase();

    if (normalizedA == normalizedB && a != b) return true;

    // Check edit distance for short names
    if (a.length <= 5 && b.length <= 5) {
      // Single-character names always have edit distance 1 from each
      // other, which is not meaningful. Confusable chars (1/l, 0/O)
      // are already caught by the normalization check above.
      if (a.length == 1 && b.length == 1) return false;
      final int distance = _editDistance(a.toLowerCase(), b.toLowerCase());
      if (distance == 1) return true;
    }

    return false;
  }

  int _editDistance(String a, String b) {
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    final List<List<int>> dp = List<List<int>>.generate(
      a.length + 1,
      (int i) => List<int>.generate(b.length + 1, (int j) => 0),
    );

    for (int i = 0; i <= a.length; i++) {
      dp[i][0] = i;
    }
    for (int j = 0; j <= b.length; j++) {
      dp[0][j] = j;
    }

    for (int i = 1; i <= a.length; i++) {
      for (int j = 1; j <= b.length; j++) {
        final int cost = a[i - 1] == b[j - 1] ? 0 : 1;
        final int v1 = dp[i - 1][j] + 1;
        final int v2 = dp[i][j - 1] + 1;
        final int v3 = dp[i - 1][j - 1] + cost;
        dp[i][j] = v1 < v2 ? (v1 < v3 ? v1 : v3) : (v2 < v3 ? v2 : v3);
      }
    }

    return dp[a.length][b.length];
  }
}

class _VariableCollector extends RecursiveAstVisitor<void> {
  _VariableCollector(this.names, this.tokens);

  final List<String> names;
  final List<Token> tokens;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    names.add(node.name.lexeme);
    tokens.add(node.name);
    super.visitVariableDeclaration(node);
  }
}

/// Warns when nullable parameters are never passed null.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// void foo(String? x) { }
/// foo('a');  // Never null
/// foo('b');  // Never null
/// ```
class AvoidAccessingCollectionsByConstantIndexRule extends SaropaLintRule {
  AvoidAccessingCollectionsByConstantIndexRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_accessing_collections_by_constant_index',
    '[avoid_accessing_collections_by_constant_index] Collection accessed by a constant index inside a loop body. This retrieves the same element on every iteration, which is wasteful and usually indicates a logic error where the loop variable was intended as the index instead. {v5}',
    correctionMessage:
        'Replace the constant index with the loop variable, or extract the element into a local variable before the loop to make the single-access intent explicit.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addForStatement((ForStatement node) {
      node.body.visitChildren(_ConstantIndexVisitor(reporter, _code));
    });

    context.addWhileStatement((WhileStatement node) {
      node.body.visitChildren(_ConstantIndexVisitor(reporter, _code));
    });

    context.addDoStatement((DoStatement node) {
      node.body.visitChildren(_ConstantIndexVisitor(reporter, _code));
    });
  }
}

class _ConstantIndexVisitor extends RecursiveAstVisitor<void> {
  _ConstantIndexVisitor(this.reporter, this.code);

  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitIndexExpression(IndexExpression node) {
    final Expression index = node.index;
    if (index is IntegerLiteral) {
      // A constant-index WRITE (this IndexExpression is the LHS of an
      // assignment) is a different pattern from a constant-index READ: the
      // rule's premise — "retrieves the same element every iteration" — only
      // applies to reads. A write like `curr[0] = i` in a DP row
      // initialization stores a DIFFERENT value each iteration into a fixed
      // slot, which is intentional, not a copy-paste bug. Suppression here is
      // deliberately unconditional on the RHS value (even `curr[0] = 42`,
      // a genuinely wasteful constant write, is suppressed) rather than
      // trying to detect whether the assigned value varies with the loop —
      // that would need value-flow analysis this rule does not attempt. See
      // plans/history/2026.09/2026.09.05/avoid_accessing_collections_by_constant_index_false_positive_dp_algorithm.md.
      final AstNode? parent = node.parent;
      if (parent is AssignmentExpression && parent.leftHandSide == node) {
        super.visitIndexExpression(node);
        return;
      }

      // A length check on the same collection (`&&` left operand, enclosing
      // `if`/ternary, or a preceding early-exit `if`) means the access is
      // deliberate and in range, not a forgotten loop variable.
      final Expression? target = node.target;
      if (target != null && _isLengthGuarded(node, target.toSource())) {
        super.visitIndexExpression(node);
        return;
      }

      reporter.atNode(node);
    }
    super.visitIndexExpression(node);
  }

  static bool _isLengthGuarded(IndexExpression node, String target) {
    AstNode child = node;
    AstNode? parent = node.parent;
    while (parent != null && parent is! FunctionBody) {
      if (parent is BinaryExpression &&
          parent.operator.lexeme == '&&' &&
          parent.rightOperand == child &&
          _checksLength(parent.leftOperand, target, whenTrue: true)) {
        return true;
      }
      if (parent is IfStatement && child != parent.expression) {
        // Then-branch runs when the condition holds; else-branch when not.
        if (_checksLength(
          parent.expression,
          target,
          whenTrue: child == parent.thenStatement,
        )) {
          return true;
        }
      }
      if (parent is ConditionalExpression && child != parent.condition) {
        if (_checksLength(
          parent.condition,
          target,
          whenTrue: child == parent.thenExpression,
        )) {
          return true;
        }
      }
      if (parent is Block) {
        for (final Statement s in parent.statements) {
          if (s == child) break;
          if (s is IfStatement &&
              s.elseStatement == null &&
              _exitsScope(s.thenStatement) &&
              _checksLength(s.expression, target, whenTrue: false)) {
            return true;
          }
        }
      }
      child = parent;
      parent = parent.parent;
    }
    return false;
  }

  static bool _exitsScope(Statement s) {
    final Statement last = s is Block
        ? (s.statements.isEmpty ? s : s.statements.last)
        : s;
    return last is ContinueStatement ||
        last is BreakStatement ||
        last is ReturnStatement ||
        (last is ExpressionStatement && last.expression is ThrowExpression);
  }

  /// [whenTrue]: the access runs where [condition] is true (`&&` right side,
  /// then-branch); false where it is false (else-branch, after an early exit).
  static bool _checksLength(
    Expression condition,
    String target, {
    required bool whenTrue,
  }) {
    final _LengthCheckFinder finder = _LengthCheckFinder(target, whenTrue);
    condition.accept(finder);
    return finder.found;
  }
}

/// Finds a comparison on `target.length` that proves the collection is
/// non-empty where the guarded access runs (`length > 0`, `length == 2`,
/// `length != 0`, `length >= n`; or, on the false side, `length == 0`,
/// `length < n`, `length != n`). `length == 0` / `length < n` in a then-branch
/// prove nothing and do not count.
class _LengthCheckFinder extends RecursiveAstVisitor<void> {
  _LengthCheckFinder(this.target, this.whenTrue);

  final String target;
  final bool whenTrue;
  bool found = false;

  static const Map<String, String> _negated = <String, String>{
    '==': '!=',
    '!=': '==',
    '<': '>=',
    '<=': '>',
    '>': '<=',
    '>=': '<',
  };

  static const Map<String, String> _flipped = <String, String>{
    '==': '==',
    '!=': '!=',
    '<': '>',
    '<=': '>=',
    '>': '<',
    '>=': '<=',
  };

  /// True when `length <op> n` (n null = not a literal) implies non-empty.
  static bool _impliesNonEmpty(String op, int? n) {
    switch (op) {
      case '==':
        return n == null || n > 0;
      case '!=':
        return n == 0;
      case '>':
        return n == null || n >= 0;
      case '>=':
        return n == null || n >= 1;
    }
    return false;
  }

  bool _isLength(Expression e) {
    if (e is PrefixedIdentifier) {
      return e.identifier.name == 'length' && e.prefix.toSource() == target;
    }
    if (e is PropertyAccess) {
      return e.propertyName.name == 'length' &&
          e.realTarget.toSource() == target;
    }
    return false;
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    String op = node.operator.lexeme;
    Expression? other;
    if (_isLength(node.leftOperand)) {
      other = node.rightOperand;
    } else if (_isLength(node.rightOperand)) {
      other = node.leftOperand;
      op = _flipped[op] ?? op;
    }
    if (other != null && _negated.containsKey(op)) {
      final int? n = other is IntegerLiteral ? other.value : null;
      if (_impliesNonEmpty(whenTrue ? op : _negated[op]!, n)) found = true;
    }
    super.visitBinaryExpression(node);
  }
}

/// Warns when a class doesn't override toString().
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// class User {
///   final String name;
///   User(this.name);
///   // Missing toString override
/// }
/// ```
class AvoidDefaultToStringRule extends SaropaLintRule {
  AvoidDefaultToStringRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_default_tostring',
    '[avoid_default_tostring] Class relies on default toString() implementation which returns unhelpful output like "Instance of \'ClassName\'". During debugging, logging, or error messages, developers see meaningless object identifiers instead of the actual state values needed to diagnose issues. {v5}',
    correctionMessage:
        'Override toString() to return a string representation of the object\'s key fields and current state. Format as "ClassName(field1: value1, field2: value2)" for easy inspection during debugging.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddToStringFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      if (node.abstractKeyword != null) return;
      bool hasFields = false;
      bool hasToString = false;

      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration && !member.isStatic) {
          hasFields = true;
        }
        if (member is MethodDeclaration && member.name.lexeme == 'toString') {
          hasToString = true;
        }
      }

      if (hasFields && !hasToString) {
        reporter.atToken(node.nameToken, code);
      }
    });
  }
}

/// Warns when the same constant value is defined multiple times.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Example of **bad** code:
/// ```dart
/// const errorMessage = 'Error occurred';
/// const failureMessage = 'Error occurred';  // Same value
/// ```
class AvoidDuplicateConstantValuesRule extends SaropaLintRule {
  AvoidDuplicateConstantValuesRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_duplicate_constant_values',
    '[avoid_duplicate_constant_values] Multiple constants share the same value in this scope. Duplicate constant definitions increase maintenance cost because changes must be applied to every copy, and inconsistent updates lead to subtle logic errors when the values diverge. {v3}',
    correctionMessage:
        'Consolidate duplicates into a single named constant and reference it from all usage sites to ensure changes propagate consistently.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addCompilationUnit((CompilationUnit unit) {
      final Map<String, Token> seenConstants = <String, Token>{};

      for (final CompilationUnitMember declaration in unit.declarations) {
        if (declaration is TopLevelVariableDeclaration) {
          if (!declaration.variables.isConst) continue;

          for (final VariableDeclaration variable
              in declaration.variables.variables) {
            final Expression? initializer = variable.initializer;
            if (initializer is StringLiteral) {
              final String value = initializer.toSource();
              if (seenConstants.containsKey(value)) {
                reporter.atToken(variable.name, code);
              } else {
                seenConstants[value] = variable.name;
              }
            }
          }
        }
      }
    });
  }
}

/// Warns when the same initializer expression is used twice.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// class Foo {
///   final int a;
///   final int b;
///   Foo() : a = compute(), b = compute();  // Same initializer
/// }
/// ```
class AvoidDuplicateInitializersRule extends SaropaLintRule {
  AvoidDuplicateInitializersRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_duplicate_initializers',
    '[avoid_duplicate_initializers] Same initialization expression appears in multiple initializer list entries. Duplicate expressions waste computation, increase the risk of inconsistent updates when one copy is changed but others are missed, and obscure the intended initialization logic. {v4}',
    correctionMessage:
        'Extract the shared expression into a local variable or factory method and reference it from each initializer to keep the logic in a single place.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addConstructorDeclaration((ConstructorDeclaration node) {
      final NodeList<ConstructorInitializer> initializers = node.initializers;
      if (initializers.length < 2) return;

      final Set<String> seenExpressions = <String>{};

      for (final ConstructorInitializer init in initializers) {
        if (init is ConstructorFieldInitializer) {
          final String exprSource = init.expression.toSource();
          if (init.expression is Literal) continue;
          if (init.expression is SimpleIdentifier) continue;

          if (seenExpressions.contains(exprSource)) {
            reporter.atNode(init);
          } else {
            seenExpressions.add(exprSource);
          }
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        DeleteDuplicateInitializerFix(context: context),
  ];
}

/// Warns when an override just calls super without additional logic.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// @override
/// void dispose() {
///   super.dispose();  // Just calls super, no additional logic
/// }
/// ```
class AvoidUnnecessaryOverridesRule extends SaropaLintRule {
  AvoidUnnecessaryOverridesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_overrides',
    '[avoid_unnecessary_overrides] Method override only delegates to super without adding any logic. Unnecessary overrides clutter the class, obscure the inheritance chain, and add a maintenance burden because developers must inspect each override to confirm it does nothing beyond the parent implementation. {v4}',
    correctionMessage:
        'Remove the override entirely so the parent class implementation is used directly. Add the override back only when custom behavior is actually needed.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      bool hasOverride = false;
      for (final Annotation annotation in node.metadata) {
        if (annotation.name.name == 'override') {
          hasOverride = true;
          break;
        }
      }
      if (!hasOverride) return;

      final FunctionBody body = node.body;

      if (body is ExpressionFunctionBody) {
        final Expression expr = body.expression;
        if (expr is MethodInvocation) {
          final Expression? target = expr.target;
          if (target is SuperExpression &&
              expr.methodName.name == node.name.lexeme) {
            reporter.atNode(node);
          }
        }
      }

      if (body is BlockFunctionBody) {
        final NodeList<Statement> statements = body.block.statements;
        if (statements.length == 1) {
          final Statement stmt = statements.first;
          if (stmt is ExpressionStatement) {
            final Expression expr = stmt.expression;
            if (expr is MethodInvocation) {
              final Expression? target = expr.target;
              if (target is SuperExpression &&
                  expr.methodName.name == node.name.lexeme) {
                reporter.atNode(node);
              }
            }
          }
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveUnnecessaryOverrideFix(context: context),
  ];
}

/// Warns when a statement has no effect.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// void foo() {
///   x;  // Statement has no effect
///   1 + 2;  // Result is not used
/// }
/// ```
class AvoidUnnecessaryStatementsRule extends SaropaLintRule {
  AvoidUnnecessaryStatementsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_statements',
    '[avoid_unnecessary_statements] Statement produces a value or expression result that is never used and has no side effects. Dead statements clutter the code, mislead readers into thinking meaningful work is being done, and may indicate a missing assignment or function call. {v4}',
    correctionMessage:
        'Remove the statement if it is truly unused, assign the result to a variable, or call the intended method to produce the expected side effect.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExpressionStatement((ExpressionStatement node) {
      final Expression expr = node.expression;

      if (expr is MethodInvocation) return;
      if (expr is FunctionExpressionInvocation) return;
      if (expr is AssignmentExpression) return;
      if (expr is PostfixExpression) return;
      if (expr is PrefixExpression) {
        final TokenType op = expr.operator.type;
        if (op == TokenType.PLUS_PLUS || op == TokenType.MINUS_MINUS) return;
      }
      if (expr is AwaitExpression) return;
      if (expr is ThrowExpression) return;
      if (expr is CascadeExpression) return;

      if (expr is SimpleIdentifier ||
          expr is Literal ||
          expr is BinaryExpression ||
          expr is PropertyAccess ||
          expr is PrefixedIdentifier) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveUnnecessaryStatementFix(context: context),
  ];
}

/// Warns when an assignment is never used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Example of **bad** code:
/// ```dart
/// void foo() {
///   var x = 1;
///   x = 2;  // x is never read after this
/// }
/// ```
class AvoidNestedExtensionTypesRule extends SaropaLintRule {
  AvoidNestedExtensionTypesRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_nested_extension_types',
    '[avoid_nested_extension_types] Extension type wraps another extension type, creating multiple layers of zero-cost abstraction. Each layer adds indirection to the representation type, making the code harder to reason about and increasing the chance of applying the wrong extension methods to the underlying value. {v3}',
    correctionMessage:
        'Use the underlying representation type directly in the outer extension type to flatten the abstraction and reduce confusion about which methods are available.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExtensionTypeDeclaration((ExtensionTypeDeclaration node) {
      final primaryCtor = node.primaryConstructor;
      final params = primaryCtor.formalParameters.parameters;
      if (params.isEmpty) return;
      final param = params.first;
      // Only a plain typed parameter declares a representation type.
      if (param is! RegularFormalParameter ||
          param.functionTypedSuffix != null) {
        return;
      }
      final TypeAnnotation? repType = param.type;
      if (repType == null) return;

      final DartType? fieldType = repType.type;
      if (fieldType == null) return;

      // Check if the field type is itself an extension type
      if (fieldType.element is ExtensionTypeElement) {
        reporter.atNode(repType, code);
      }
    });
  }
}

/// Warns when slow collection methods are used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Methods like `sync*` generators for simple collections can be slow.
///
/// Example of **bad** code:
/// ```dart
/// Iterable<int> getItems() sync* {
///   yield 1;
///   yield 2;
/// }
/// ```
class AvoidSlowCollectionMethodsRule extends SaropaLintRule {
  AvoidSlowCollectionMethodsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_slow_collection_methods',
    '[avoid_slow_collection_methods] sync* generator used for a simple collection that yields a small, fixed number of elements. Generator functions have overhead from creating state machines and lazy iterables that exceeds the cost of building a plain list for small collections. {v5}',
    correctionMessage:
        'Return a List literal directly (e.g. [a, b, c]) for small fixed collections. Reserve sync* generators for large or computed sequences where lazy evaluation provides a real benefit.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _checkForSyncStar(node.functionExpression.body, node.name, reporter);
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      _checkForSyncStar(node.body, node.name, reporter);
    });
  }

  void _checkForSyncStar(
    FunctionBody body,
    Token nameToken,
    SaropaDiagnosticReporter reporter,
  ) {
    if (body.keyword?.lexeme != 'sync') return;
    if (body.star == null) return;

    // Count yield statements
    int yieldCount = 0;
    body.visitChildren(_YieldCounter((int count) => yieldCount = count));

    // Warn if only a few yields (could be a simple list)
    if (yieldCount > 0 && yieldCount <= 5) {
      reporter.atToken(nameToken);
    }
  }
}

class _YieldCounter extends RecursiveAstVisitor<void> {
  _YieldCounter(this.onCount);

  final void Function(int) onCount;
  int _count = 0;

  @override
  void visitYieldStatement(YieldStatement node) {
    _count++;
    onCount(_count);
    super.visitYieldStatement(node);
  }
}

/// Warns when a class field is never assigned a value.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// class Foo {
///   String? name;  // Never assigned
///   void bar() {
///     print(name);  // Always null
///   }
/// }
/// ```
class AvoidInferrableTypeArgumentsRule extends SaropaLintRule {
  AvoidInferrableTypeArgumentsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.high;

  @override
  bool get usesTypeResolution => true;

  @override
  String get exampleBad => "final list = <String>['a', 'b'];";

  @override
  String get exampleGood => "final list = ['a', 'b'];";

  @override
  List<String> get configAliases => const <String>[
    'avoid_inferrable_type_arguments',
  ];

  static const LintCode _code = LintCode(
    'prefer_inferred_type_arguments',
    '[prefer_inferred_type_arguments] Explicit generic type arguments match what the compiler already infers from context. Redundant type parameters add visual noise without providing additional type safety, and they must be manually updated if the underlying types change. {v3}',
    correctionMessage:
        'Remove the explicit type arguments and let the compiler infer them. This reduces verbosity and keeps the code in sync with the actual types automatically.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addListLiteral((ListLiteral node) {
      final TypeArgumentList? typeArgs = node.typeArguments;
      if (typeArgs == null) return;
      if (node.elements.isEmpty) return;

      // Check if all elements are the same type as the declared type
      final String declaredType = typeArgs.arguments.first.toSource();
      bool allMatch = true;

      for (final CollectionElement element in node.elements) {
        if (element is Expression) {
          final DartType? elementType = element.staticType;
          if (elementType == null) {
            allMatch = false;
            break;
          }
          final String elementTypeName = elementType.getDisplayString();
          if (elementTypeName != declaredType &&
              !elementTypeName.startsWith(declaredType)) {
            allMatch = false;
            break;
          }
        }
      }

      if (allMatch && node.elements.isNotEmpty) {
        reporter.atNode(typeArgs);
      }
    });

    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      final TypeArgumentList? typeArgs = node.typeArguments;
      if (typeArgs == null) return;
      if (node.elements.isEmpty) return;

      // For non-empty literals with type args, the types can often be inferred
      reporter.atNode(typeArgs);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveInferrableTypeArgumentsFix(context: context),
  ];
}

/// Warns when an empty collection default value is passed explicitly.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// This is a conservative rule that only flags clearly redundant patterns:
/// - Empty list literals: `[]` or `const []`
/// - Empty map literals: `{}` or `const {}`
///
/// Example of **bad** code:
/// ```dart
/// void foo({List<int> items = const []}) {}
/// foo(items: const []);  // Passing default value explicitly
/// ```
///
/// Example of **good** code:
/// ```dart
/// void foo({List<int> items = const []}) {}
/// foo();  // Omit argument when using default
/// ```
class AvoidPassingDefaultValuesRule extends SaropaLintRule {
  AvoidPassingDefaultValuesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_passing_default_values',
    '[avoid_passing_default_values] Argument explicitly passes a value that matches the parameter default (e.g. empty list, false, 0). Passing the default adds noise to the call site without changing behavior, and if the library updates its default, this call site will not benefit from the change. {v4}',
    correctionMessage:
        'Omit the argument to use the default value. This keeps call sites concise and automatically picks up any default changes from the callee.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      _checkArguments(node.argumentList, reporter);
    });

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      _checkArguments(node.argumentList, reporter);
    });
  }

  void _checkArguments(
    ArgumentList argList,
    SaropaDiagnosticReporter reporter,
  ) {
    for (final Argument arg in argList.arguments) {
      if (arg is! NamedArgument) continue;

      final Expression value = arg.argumentExpression;

      // Only flag empty collection literals - these are almost always defaults
      if (_isEmptyCollectionLiteral(value)) {
        reporter.atNode(arg);
      }
    }
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveDefaultValueArgumentFix(context: context),
  ];

  bool _isEmptyCollectionLiteral(Expression expr) {
    // Check for empty list literal
    if (expr is ListLiteral && expr.elements.isEmpty) {
      return true;
    }
    // Check for empty set/map literal
    if (expr is SetOrMapLiteral && expr.elements.isEmpty) {
      return true;
    }
    return false;
  }
}

/// Warns when an extension method shadows a class method.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Example of **bad** code:
/// ```dart
/// extension StringExt on String {
///   int get length => 0;  // Shadows String.length
/// }
/// ```
class AvoidShadowedExtensionMethodsRule extends SaropaLintRule {
  AvoidShadowedExtensionMethodsRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_shadowed_extension_methods',
    '[avoid_shadowed_extension_methods] Extension method has the same name as an instance method on the target class. The instance method always takes precedence, so the extension method is never called through normal dispatch, making it dead code that misleads developers. {v3}',
    correctionMessage:
        'Rename the extension method to a unique name, or remove it if the instance method already provides the needed behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExtensionDeclaration((ExtensionDeclaration node) {
      final ExtensionOnClause? onClause = node.onClause;
      if (onClause == null) return;

      final TypeAnnotation extendedType = onClause.extendedType;
      final DartType? type = extendedType.type;
      if (type == null) return;

      final Element? typeElement = type.element;
      if (typeElement is! InterfaceElement) return;

      // Get all method names from the extended type
      final Set<String> classMethods = <String>{};
      for (final MethodElement method in typeElement.methods) {
        final String? name = method.name;
        if (name != null) classMethods.add(name);
      }

      // Check extension members
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration) {
          final String methodName = member.name.lexeme;
          if (classMethods.contains(methodName)) {
            reporter.atToken(member.name, code);
          }
        }
      }
    });
  }
}

/// Warns when a late local variable is initialized immediately.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// void foo() {
///   late final x = compute();  // late is unnecessary
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// void foo() {
///   final x = compute();  // No late needed
/// }
/// ```
///
/// **Exempt:** Domain-inherent literals (`'true'`, `'false'`, `'null'`,
/// `'none'`) are self-documenting and are not flagged.
class AvoidDuplicateStringLiteralsRule extends SaropaLintRule {
  AvoidDuplicateStringLiteralsRule() : super(code: _code);

  /// Style/consistency issue. Large counts acceptable in legacy code.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_duplicate_string_literals',
    '[avoid_duplicate_string_literals] String literal appears 3+ times in this file. Consider extracting '
        'to a constant. {v1}',
    correctionMessage:
        'Extract this string to a named constant for maintainability.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Minimum occurrences to trigger this rule
  static const int _minOccurrences = 3;

  /// Minimum string length to consider (shorter strings are often intentional)
  static const int _minLength = 4;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Track occurrences and report when threshold is reached.
    // Note: Map state is per-file since runWithReporter is called per-file.
    final Map<String, List<AstNode>> stringOccurrences =
        <String, List<AstNode>>{};

    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;

      // Skip short strings
      if (value.length < _minLength) return;

      // Skip directive URIs (import/export/part): Dart requires these to be
      // string literals, so there is no legal way to extract them to a
      // constant. See isInImportOrExport doc for details.
      if (isInImportOrExport(node)) return;

      // Skip excluded patterns
      if (_shouldSkipString(value)) return;

      final List<AstNode> occurrences = stringOccurrences.putIfAbsent(
        value,
        () => <AstNode>[],
      );
      occurrences.add(node);

      // Report when we hit the threshold (report the current node)
      // and when we exceed it (each subsequent occurrence)
      if (occurrences.length >= _minOccurrences) {
        reporter.atNode(node);
      }
    });
  }

  bool _shouldSkipString(String value) {
    if (_isDomainInherentLiteral(value)) return true;

    // Skip import-like strings
    if (value.startsWith('package:') || value.startsWith('dart:')) {
      return true;
    }

    // Skip URLs
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return true;
    }

    // Skip interpolation-only strings (e.g., '$foo')
    if (value.startsWith(r'$') && !value.contains(' ')) {
      return true;
    }

    // Skip file paths that look like asset paths
    if (value.startsWith('assets/') || value.startsWith('images/')) {
      return true;
    }

    return false;
  }

  /// Self-documenting literals that gain nothing from extraction to a
  /// named constant. These are domain vocabulary (bool parsing, sentinels)
  /// where the literal IS the documentation.
  ///
  /// Only includes strings >= [_minLength] chars (shorter ones are already
  /// filtered before reaching this check).
  static bool _isDomainInherentLiteral(String value) =>
      _domainLiterals.contains(value);

  static const Set<String> _domainLiterals = <String>{
    'true', 'false', 'null', 'none', // Language/sentinel literals as strings
  };
}

/// Warns when the same string literal appears 2 or more times in a file.
///
/// Since: v4.13.0 | Rule version: v1
///
/// This is a stricter version of `avoid_duplicate_string_literals` that
/// triggers at just 2 occurrences (Comprehensive tier).
///
/// Duplicate string literals are candidates for extraction to constants,
/// which improves maintainability and reduces the risk of typos.
///
/// **Excluded strings:**
/// - Strings shorter than 4 characters
/// - Package/dart import prefixes
/// - URLs (http://, https://)
/// - Interpolation-only strings
///
/// **BAD:**
/// ```dart
/// void process() {
///   print('Processing data...');
///   log('Processing data...');
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// const kProcessingMessage = 'Processing data...';
///
/// void process() {
///   print(kProcessingMessage);
///   log(kProcessingMessage);
/// }
/// ```
class AvoidDuplicateStringLiteralsPairRule extends SaropaLintRule {
  AvoidDuplicateStringLiteralsPairRule() : super(code: _code);

  /// Style/consistency issue. Large counts acceptable in legacy code.
  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_duplicate_string_literals_pair',
    '[avoid_duplicate_string_literals_pair] String literal appears 2+ times in this file. Consider extracting '
        'to a constant. {v1}',
    correctionMessage:
        'Extract this string to a named constant for maintainability.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Minimum occurrences to trigger this rule
  static const int _minOccurrences = 2;

  /// Minimum string length to consider
  static const int _minLength = 4;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Track occurrences and report when threshold is reached.
    // Note: Map state is per-file since runWithReporter is called per-file.
    final Map<String, List<AstNode>> stringOccurrences =
        <String, List<AstNode>>{};

    context.addSimpleStringLiteral((SimpleStringLiteral node) {
      final String value = node.value;

      // Skip short strings
      if (value.length < _minLength) return;

      // Skip directive URIs (import/export/part): Dart requires these to be
      // string literals, so there is no legal way to extract them to a
      // constant. See isInImportOrExport doc for details.
      if (isInImportOrExport(node)) return;

      // Skip excluded patterns
      if (_shouldSkipString(value)) return;

      final List<AstNode> occurrences = stringOccurrences.putIfAbsent(
        value,
        () => <AstNode>[],
      );
      occurrences.add(node);

      // Report when we hit the threshold (report the current node)
      // and when we exceed it (each subsequent occurrence)
      if (occurrences.length >= _minOccurrences) {
        reporter.atNode(node);
      }
    });
  }

  bool _shouldSkipString(String value) {
    if (AvoidDuplicateStringLiteralsRule._isDomainInherentLiteral(value)) {
      return true;
    }

    // Skip import-like strings
    if (value.startsWith('package:') || value.startsWith('dart:')) {
      return true;
    }

    // Skip URLs
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return true;
    }

    // Skip interpolation-only strings (e.g., '$foo')
    if (value.startsWith(r'$') && !value.contains(' ')) {
      return true;
    }

    // Skip file paths that look like asset paths
    if (value.startsWith('assets/') || value.startsWith('images/')) {
      return true;
    }

    return false;
  }
}

/// Don't build expensive strings for logs that won't print.
///
/// Flags [MethodInvocation] where method name is `log` and the first argument
/// is a [StringInterpolation]. No level guard detection (single-file only).
/// Heuristic: any `log(...)` with interpolated first arg may be expensive.
///
/// **Bad:**
/// ```dart
/// log('User $id did $action');  // Always evaluates interpolation
/// ```
///
/// **Good:**
/// ```dart
/// if (Logger.level <= Level.FINE) log('User $id did $action');
/// // or use a logging API that accepts a closure: log(() => 'User $id');
/// ```
class AvoidExpensiveLogStringConstructionRule extends SaropaLintRule {
  AvoidExpensiveLogStringConstructionRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_expensive_log_string_construction',
    '[avoid_expensive_log_string_construction] Log call uses string interpolation; the string is built even when the log level would not print it. Add a level guard or use a lazy message. {v1}',
    correctionMessage:
        'Guard the log call with a level check or use a logging API that accepts a closure for the message.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'log') return;

      final List<Argument> args = node.argumentList.arguments;
      final Argument? first = args.isEmpty ? null : args.first;
      if (first == null) return;
      if (first is! StringInterpolation) return;

      reporter.atNode(node);
    });
  }
}

/// Suggests using typedefs for callback function types.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Inline function types are harder to read and reuse.
///
/// **BAD:**
/// ```dart
/// void doAsync(void Function(String error) onError) {}
/// ```
///
/// **GOOD:**
/// ```dart
/// typedef ErrorCallback = void Function(String error);
/// void doAsync(ErrorCallback onError) {}
/// ```
class AvoidEmptyBuildWhenRule extends SaropaLintRule {
  AvoidEmptyBuildWhenRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_empty_build_when',
    '[avoid_empty_build_when] buildWhen callback always returns true, which is the default behavior. The callback adds code without filtering any rebuilds, defeating the purpose of the optimization that buildWhen provides in BlocBuilder and BlocListener. {v2}',
    correctionMessage:
        'Add a meaningful state comparison that returns false for states that do not require a rebuild, or remove buildWhen entirely to use the default behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final String? typeName = node.constructorName.type.element?.name;
      if (typeName != 'BlocBuilder' && typeName != 'BlocConsumer') return;

      for (final Argument arg in node.argumentList.arguments) {
        if (arg is NamedArgument && arg.name.lexeme == 'buildWhen') {
          final Expression expr = arg.argumentExpression;
          if (expr is FunctionExpression) {
            final FunctionBody body = expr.body;
            // Check for => true
            if (body is ExpressionFunctionBody) {
              final Expression returnExpr = body.expression;
              if (returnExpr is BooleanLiteral && returnExpr.value) {
                reporter.atNode(arg);
              }
            }
            // Check for { return true; }
            else if (body is BlockFunctionBody) {
              final List<Statement> statements = body.block.statements;
              final Statement? single = statements.length == 1
                  ? statements.first
                  : null;
              if (single is ReturnStatement) {
                final Expression? returnExpr = single.expression;
                if (returnExpr is BooleanLiteral && returnExpr.value) {
                  reporter.atNode(arg);
                }
              }
            }
          }
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveEmptyBuildWhenFix(context: context),
  ];
}

/// Suggests using 'use' prefix for custom hooks.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// **Stylistic rule (opt-in only).** No performance or correctness benefit.
///
/// Flutter Hooks convention requires hooks to start with 'use'.
///
/// **BAD:**
/// ```dart
/// T myHook<T>() => useHook(); // Missing use prefix
/// ```
///
/// **GOOD:**
/// ```dart
/// T useMyHook<T>() => useHook();
/// ```
class AvoidMissingInterpolationRule extends SaropaLintRule {
  AvoidMissingInterpolationRule() : super(code: _code);

  // The producer declines any shape it cannot rewrite safely.
  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ConcatenationToInterpolationFix(context: context),
  ];

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_missing_interpolation',
    '[avoid_missing_interpolation] String concatenation using the + operator combines a string literal with a variable or expression. String interpolation (\$variable or \${expression}) is the idiomatic Dart approach that is more readable, less error-prone (no accidental space omission between segments), and avoids creating intermediate String objects for each + operation, improving both clarity and performance in concatenation-heavy code paths.',
    correctionMessage:
        'Replace string concatenation with string interpolation using \$variable or \${expression} syntax for cleaner, more idiomatic Dart code.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      if (node.operator.type != TokenType.PLUS) return;

      final leftType = node.leftOperand.staticType;
      final rightType = node.rightOperand.staticType;

      // At least one side must be a String
      final bool leftIsString = leftType?.isDartCoreString ?? false;
      final bool rightIsString = rightType?.isDartCoreString ?? false;
      if (!leftIsString && !rightIsString) return;

      // At least one side must be a string literal
      final bool leftIsLiteral = node.leftOperand is StringLiteral;
      final bool rightIsLiteral = node.rightOperand is StringLiteral;
      if (!leftIsLiteral && !rightIsLiteral) return;

      if (expressionContainsRawStringLiteral(node.leftOperand) ||
          expressionContainsRawStringLiteral(node.rightOperand)) {
        return;
      }

      // Skip if this is a child of another + expression (report only root)
      final AstNode? parent = node.parent;
      if (parent is BinaryExpression &&
          parent.operator.type == TokenType.PLUS) {
        final parentLeftType = parent.leftOperand.staticType;
        final parentRightType = parent.rightOperand.staticType;
        if ((parentLeftType?.isDartCoreString ?? false) ||
            (parentRightType?.isDartCoreString ?? false)) {
          return;
        }
      }

      reporter.atNode(node);
    });
  }
}

// =============================================================================
// avoid_ignoring_return_values
// =============================================================================

/// Warns when a function's return value is ignored.
///
/// Since: v4.15.0 | Updated: v17.15.1 | Rule version: v4
///
/// Ignoring a return value often means the result of a computation or an
/// error check is silently discarded. This can hide bugs where an important
/// result (e.g., a Future, a boolean success flag, or a parsed value) is
/// not being used.
///
/// **BAD:**
/// ```dart
/// void example() {
///   list.map((e) => e * 2); // Return value ignored
///   int.parse('42');        // Parsed value discarded
/// }
/// ```
///
/// **Exempt:** Map mutation methods (`update`, `putIfAbsent`, `updateAll`) and
/// property setter assignments (e.g. `obj.value = x`) are not flagged when
/// used for their in-place side effect. Project-local `extension` methods
/// following the same convention — a mutate-verb name (`add*`, `append*`,
/// `insert*`, `remove*`, `update*`, `set*`) returning `bool` — are exempt
/// too, since they are structurally identical to `List.add`.
///
/// In-place removals (`remove`, `removeAt`, `removeFirst`, `removeLast`,
/// `removeWhere`, `removeObserver`) are exempt: the removed element is a convenience.
///
/// **Project config:** Add method names to the built-in allowlist via
/// `analysis_options_custom.yaml`:
/// ```yaml
/// avoid_ignoring_return_values:
///   safe_to_ignore:
///     - myCustomMethod
/// ```
///
/// **GOOD:**
/// ```dart
/// void example() {
///   final doubled = list.map((e) => e * 2).toList();
///   final value = int.parse('42');
///   target.appendNamePart(givenName); // extension bool-mutator, exempt
/// }
/// ```
class AvoidIgnoringReturnValuesRule extends SaropaLintRule {
  AvoidIgnoringReturnValuesRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_ignoring_return_values',
    '[avoid_ignoring_return_values] Return value of this invocation is '
        'ignored. Discarding return values can hide bugs where an important '
        'result (a Future, a boolean success flag, or a parsed value) is '
        'silently lost. Assign the result to a variable or remove the call '
        'if it is truly unnecessary. {v4}',
    correctionMessage:
        'Assign the return value to a variable, or use it in an expression.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Methods whose return values are commonly and safely ignored.
  static const Set<String> _safeToIgnore = <String>{
    'print',
    'debugPrint',
    'debugPrintStack',
    'log',
    'setState',
    'add',
    'addAll',
    'addEntries',
    'remove',
    'removeAt',
    // `WidgetsBinding.removeObserver` returns "was it registered"; teardown
    // calls it for the effect only.
    'removeObserver',
    // `Queue` head counterpart of `removeLast`: draining or trimming a queue
    // is done for the mutation, not for the returned element.
    'removeFirst',
    'removeLast',
    'removeWhere',
    'retainWhere',
    'clear',
    'insert',
    'insertAll',
    'sort',
    'shuffle',
    'fillRange',
    'setAll',
    'setRange',
    'replaceRange',
    // Map mutation methods — return value is a convenience, primary purpose
    // is the in-place mutation of the map.
    'update',
    'putIfAbsent',
    'updateAll',
    'addPostFrameCallback',
    'addPersistentFrameCallback',
    'scheduleMicrotask',
    'runZoned',
    'close',
    'dispose',
    'cancel',
    'write',
    'writeln',
    'writeAll',
    'writeCharCode',
  };

  /// Verb prefixes conventionally used by mutate-in-place builder methods
  /// (stdlib and project-local alike) whose `bool` return is a "did it
  /// happen" convenience flag, not the primary result of the call.
  static const List<String> _mutateVerbPrefixes = <String>[
    'add',
    'append',
    'insert',
    'remove',
    'update',
    'set',
  ];

  /// True if [methodName] starts with one of [_mutateVerbPrefixes], using a
  /// camelCase-aware boundary (next char is absent or uppercase) so names
  /// like `setup` or `additional` don't false-match on `set`/`add`.
  static bool _isMutateVerbName(String methodName) {
    for (final String prefix in _mutateVerbPrefixes) {
      if (!methodName.startsWith(prefix)) continue;
      if (methodName.length == prefix.length) return true;
      final String nextChar = methodName[prefix.length];
      if (nextChar == nextChar.toUpperCase() &&
          nextChar != nextChar.toLowerCase()) {
        return true;
      }
    }
    // Domain-prefixed names put the verb later (`dbActivityAdd`,
    // `dbActivityAddForContact`): accept any camelCase word that is a verb.
    for (final RegExpMatch m in _camelWord.allMatches(methodName)) {
      if (_mutateVerbPrefixes.contains(m.group(0)!.toLowerCase())) return true;
    }
    return false;
  }

  static final RegExp _camelWord = RegExp('[A-Z]?[a-z0-9]+|[A-Z]+(?![a-z])');

  /// True if [element] is a method declared inside an `extension` block
  /// AND that extension is defined in the current project's own package
  /// (not a third-party dependency). Both conditions matter: a third-party
  /// extension's `bool` return (e.g. a real validation result) is exactly
  /// the kind of ignored-value bug this rule exists to catch — the
  /// exemption only applies to the project's own builder-pattern mutators,
  /// mirroring `AvoidDeprecatedUsageRule._isSamePackage` above.
  static bool _isDeclaredOnLocalExtension(Element? element, String filePath) {
    if (element?.enclosingElement is! ExtensionElement) return false;
    final String uri = element?.library?.uri.toString() ?? '';
    if (!uri.startsWith('package:')) return true;
    final String rest = uri.substring(8);
    final int slash = rest.indexOf('/');
    final String elementPackage = slash >= 0 ? rest.substring(0, slash) : rest;
    final String? root = ProjectContext.findProjectRoot(filePath);
    if (root == null) return true;
    final String? currentPackage = ProjectContext.getPackageName(root);
    return elementPackage == currentPackage;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExpressionStatement((ExpressionStatement node) {
      final Expression expression = node.expression;

      // Property setter assignments (e.g. obj.prop = value) have no
      // meaningful return value — skip them unconditionally.
      if (expression is AssignmentExpression) return;

      // Only check method invocations and function invocations
      if (expression is! MethodInvocation &&
          expression is! FunctionExpressionInvocation) {
        return;
      }

      // Get method name and return type
      String? methodName;
      DartType? returnType;

      if (expression is MethodInvocation) {
        methodName = expression.methodName.name;
        returnType = expression.staticType;
      } else if (expression is FunctionExpressionInvocation) {
        returnType = expression.staticType;
      }

      // Skip methods that are safe to ignore (built-in allowlist).
      if (methodName != null && _safeToIgnore.contains(methodName)) return;

      // Skip methods the project explicitly allowlisted via config
      // (`avoid_ignoring_return_values: safe_to_ignore:` in
      // analysis_options_custom.yaml).
      if (methodName != null &&
          airv_config.userSafeToIgnoreMethods.contains(methodName)) {
        return;
      }

      // Skip cascade targets (they return the cascade target)
      if (expression is MethodInvocation && expression.isCascaded) return;

      // Skip project-local extension methods that follow the same
      // mutate-in-place-and-return-a-convenience-bool convention as the
      // stdlib names above (e.g. `list.add`). The fixed name allowlist can
      // never cover project-defined builder-pattern mutators, so fall back
      // to a structural check: declared on an `extension`, named with a
      // known mutate verb, and returning `bool`.
      if (expression is MethodInvocation &&
          methodName != null &&
          returnType != null &&
          returnType.isDartCoreBool &&
          _isMutateVerbName(methodName) &&
          _isDeclaredOnLocalExtension(
            expression.methodName.element,
            context.filePath,
          )) {
        return;
      }

      // Skip void, dynamic, and Null return types
      if (returnType == null || returnType is VoidType) return;
      if (returnType is DynamicType) return;
      if (returnType.isDartCoreNull) return;
      // `Never` calls (throw helpers, exit) never return a value.
      if (returnType is NeverType) return;

      // Skip Future<void>
      if (returnType.isDartAsyncFuture && returnType is InterfaceType) {
        final InterfaceType futureType = returnType;
        if (futureType.typeArguments.isNotEmpty) {
          final DartType typeArg = futureType.typeArguments.first;
          if (typeArg is VoidType) return;
        }
      }

      reporter.atNode(expression);
    });
  }
}

// =============================================================================
// avoid_deprecated_usage
// =============================================================================

/// Warns when using deprecated APIs from other packages (WARNING severity).
///
/// Dart's built-in `deprecated_member_use` is INFO and often suppressed; this
/// rule provides a WARNING-level signal visible in CI. Same-package usage is
/// ignored by default so migrations can call their own deprecated APIs.
/// Generated files (`.g.dart`, `.freezed.dart`) are skipped.
///
/// **Trigger:** MethodInvocation, PropertyAccess, or InstanceCreationExpression
/// that resolves to an element (or constructor's class) with `@Deprecated` or
/// `@deprecated` from a different package.
///
/// **BAD:**
/// ```dart
/// final text = someWidget.textTheme.headline1; // deprecated in Material3
/// ```
///
/// **GOOD:**
/// ```dart
/// final text = someWidget.textTheme.displayLarge;
/// ```
///
/// **Heuristic:** Same-package is inferred from element.library.uri vs
/// current project package name. No config yet (ignore_own_package Phase 2).
class AvoidDeprecatedUsageRule extends SaropaLintRule {
  AvoidDeprecatedUsageRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_deprecated_usage',
    '[avoid_deprecated_usage] Using a deprecated API from another package. '
        'Migrate to the replacement API. No migration guidance provided.',
    correctionMessage:
        'Replace with the non-deprecated API. Check the @Deprecated message for migration guidance.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Element-identity memo for [_isDeprecated]. An Expando so entries are
  /// garbage-collected with their elements — no retention risk in the
  /// long-lived analysis server, unlike a static Map keyed by element.
  ///
  /// PERF: the same element (a popular API like setState or a common getter)
  /// is referenced thousands of times per project, and metadata iteration per
  /// REFERENCE cost 2.3s on a 1,480-file scan (the #1 rule in that profile).
  /// Deprecation is a property of the declaration, not the call site, so one
  /// computation per element is exactly right.
  static final Expando<bool> _deprecatedByElement = Expando<bool>();

  static bool _isDeprecated(Element? element) {
    if (element == null) return false;
    final bool? cached = _deprecatedByElement[element];
    if (cached != null) return cached;
    final bool result = _computeIsDeprecated(element);
    _deprecatedByElement[element] = result;
    return result;
  }

  /// Uncached deprecation check — see [_isDeprecated] for the memo.
  static bool _computeIsDeprecated(Element element) {
    try {
      if (hasDeprecatedFlag(element)) return true;

      final meta = element.metadata;
      for (final ann in readElementAnnotationsFromMetadata(meta)) {
        if (ann.isDeprecated) return true;
      }
      if (element is ConstructorElement) {
        final enclosing = element.enclosingElement;
        if (hasDeprecatedFlag(enclosing)) return true;

        final enclosingMeta = enclosing.metadata;
        for (final ann in readElementAnnotationsFromMetadata(enclosingMeta)) {
          if (ann.isDeprecated) return true;
        }
      }
    } on Object {
      return false;
    }
    return false;
  }

  static bool _isSamePackage(Element? element, String filePath) {
    if (element == null) return true;
    final uri = element.library?.uri.toString() ?? '';
    if (!uri.startsWith('package:')) return true;
    final rest = uri.substring(8);
    final slash = rest.indexOf('/');
    final elementPackage = slash >= 0 ? rest.substring(0, slash) : rest;
    final root = ProjectContext.findProjectRoot(filePath);
    if (root == null) return true;
    final currentPackage = ProjectContext.getPackageName(root);
    return elementPackage == currentPackage;
  }

  static bool _isGeneratedFile(String path) {
    return path.endsWith('.g.dart') ||
        path.endsWith('.freezed.dart') ||
        path.endsWith('.gen.dart');
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final path = context.filePath;
    if (_isGeneratedFile(path)) return;

    void checkElement(Element? element, AstNode node) {
      try {
        if (element == null) return;
        if (!_isDeprecated(element)) return;
        if (_isSamePackage(element, path)) return;
        reporter.atNode(node);
      } on Object catch (e, st) {
        developer.log(
          'checkElement element API throw',
          name: 'saropa_lints',
          error: e,
          stackTrace: st,
        );
        // Plugin must not crash on any element API throw (e.g. metadata).
      }
    }

    context.addMethodInvocation((MethodInvocation node) {
      checkElement(
        elementFromAstIdentifier(node.methodName, logFailures: true),
        node,
      );
    });
    context.addPropertyAccess((PropertyAccess node) {
      checkElement(
        elementFromAstIdentifier(node.propertyName, logFailures: true),
        node,
      );
    });
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      checkElement(
        elementFromAstIdentifier(node.constructorName, logFailures: true),
        node,
      );
    });
  }
}

/// Warns when a function or constructor has positional bool parameters.
///
/// Named parameters make call sites readable: `login(rememberMe: true)` vs `login(true)`.
///
/// **Bad:**
/// ```dart
/// void setPermissions(bool canRead, bool canWrite) {}
/// ```
///
/// **Good:**
/// ```dart
/// void setPermissions({required bool canRead, required bool canWrite}) {}
/// ```
///
/// Alias: `prefer_named_boolean_parameters` (removed duplicate rule; old
/// `analysis_options.yaml` keys still resolve to this rule).
class AvoidPositionalBooleanParametersRule extends SaropaLintRule {
  AvoidPositionalBooleanParametersRule() : super(code: _code);

  // The former standalone rule `prefer_named_boolean_parameters` was a full
  // duplicate of this one (same detection, no quick fix). It was removed; this
  // alias keeps existing `diagnostics:` / severity config entries naming the
  // old rule working (disable and severity override resolve to this rule).
  @override
  List<String> get configAliases => const ['prefer_named_boolean_parameters'];

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_positional_boolean_parameters_with_fix',
    '[avoid_positional_boolean_parameters_with_fix] Positional bool parameter makes call sites unreadable. Use named parameters for clarity.',
    correctionMessage:
        'Convert to a named parameter so call sites are self-documenting.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ConvertToNamedBoolParamFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFormalParameterList((FormalParameterList node) {
      final AstNode? parent = node.parent;
      if (parent is MethodDeclaration) {
        if (parent.isOperator || parent.isSetter) return;
        if (parent.metadata.any((a) => a.name.name == 'override')) return;
      } else if (parent is FunctionExpression) {
        return;
      } else if (parent is FunctionTypedFormalParameterSuffix) {
        return;
      }
      for (final FormalParameter p in node.parameters) {
        if (p is RegularFormalParameter && p.functionTypedSuffix == null) {
          if (!_isPositional(node, p)) continue;
          if (_isBoolType(p)) reporter.atNode(p);
        }
      }
    });
  }

  bool _isPositional(FormalParameterList list, FormalParameter p) {
    return p.isNamed == false;
  }

  bool _isBoolType(RegularFormalParameter p) {
    final TypeAnnotation? type = p.type;
    if (type is! NamedType) return false;
    final String name = type.name.lexeme;
    return name == 'bool';
  }
}

/// Reports usage of identifiers banned via `banned_usage` in
/// `analysis_options_custom.yaml`.
///
/// Each banned entry carries its own configured reason. (Previously this doc
/// was a misplaced copy of the positional-bool rule description.)
class BannedUsageRule extends SaropaLintRule {
  BannedUsageRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'banned_identifier_usage',
    '[banned_identifier_usage] Usage of this identifier is banned. See analysis_options_custom.yaml banned_usage for the configured reason.',
    correctionMessage:
        'Replace with an allowed alternative from your project config.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  List<String> get configAliases => const ['banned_usage'];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final entries = banned_usage_config.bannedUsageEntries;
    if (entries.isEmpty) return;

    final filePath = context.filePath.replaceAll('\\', '/');

    context.addSimpleIdentifier((SimpleIdentifier node) {
      final name = node.name;
      for (final ban in entries) {
        if (!ban.matchesName(name)) continue;
        if (ban.allowedFiles != null) {
          final allowed = ban.allowedFiles!.any((p) {
            if (p.endsWith('*')) {
              final prefix = p.substring(0, p.length - 1);
              return filePath.contains(prefix) ||
                  filePath.endsWith(prefix.replaceAll('/', ''));
            }
            return filePath == p || filePath.endsWith(p);
          });
          if (allowed) return;
        }
        reporter.atNode(node);
        return;
      }
    });
  }
}

// =============================================================================
// use_specific_deprecation
// =============================================================================

class UseSpecificDeprecationRule extends SaropaLintRule {
  UseSpecificDeprecationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'use_specific_deprecation',
    '[use_specific_deprecation] Prefer @Deprecated with a specific replacement and expiry.',
    correctionMessage: 'Add replacement and since/expiry to @Deprecated.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {}
}
