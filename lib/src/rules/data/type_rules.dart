// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../guard_proof_utils.dart';
import '../../analyzer_metadata_compat_utils.dart';
import '../../fixes/type/prefer_const_declarations_fix.dart';
import '../../fixes/type/remove_type_question_fix.dart';
import '../../fixes/type/prefer_final_locals_fix.dart';
import '../../fixes/type/remove_null_assertion_fix.dart';
import '../../fixes/type/replace_unnecessary_type_assertion_fix.dart';
import '../../fixes/type/remove_unnecessary_type_cast_fix.dart';
import '../../fixes/type/replace_var_with_type_fix.dart';
import '../../early_exit_guard_utils.dart';
import '../../saropa_lint_rule.dart';

/// Warns when casting to an extension type.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Extension types are compile-time only; casting to them can be misleading
/// as the runtime type doesn't change.
///
/// Example of **bad** code:
/// ```dart
/// extension type UserId(int id) implements int {}
/// final userId = 42 as UserId;  // Misleading cast
/// ```
///
/// Example of **good** code:
/// ```dart
/// extension type UserId(int id) implements int {}
/// final userId = UserId(42);  // Proper construction
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidCastingToExtensionTypeRule extends SaropaLintRule {
  AvoidCastingToExtensionTypeRule() : super(code: _code);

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
    'avoid_casting_to_extension_type',
    '[avoid_casting_to_extension_type] Cast to extension type bypasses the constructor invariants and type safety guarantees. '
        'Extension types are erased at runtime, so the cast always succeeds regardless of whether the value satisfies the extension type constraints, silently producing an invalid wrapper. {v5}',
    correctionMessage:
        'Use the extension type constructor (e.g., UserId(42)) instead of casting (42 as UserId). '
        'The constructor enforces any validation logic defined in the extension type and makes the type conversion explicit and self-documenting at the call site.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAsExpression((AsExpression node) {
      // Check if target type is an extension type
      final TypeAnnotation typeAnnotation = node.type;

      // Extension types show as their representation type in staticType
      // but the annotation is a NamedType pointing to the extension
      if (typeAnnotation is NamedType) {
        final Element? element = typeAnnotation.element;
        if (element != null && element.toString().contains('extension type')) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when using collection methods with unrelated types.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Using `contains`, `indexOf`, `remove`, etc. with a type that can never
/// match the collection's element type is likely a bug.
///
/// Example of **bad** code:
/// ```dart
/// List<String> items = ['a', 'b'];
/// items.contains(42);  // int can never be in List<String>
/// ```
///
/// Example of **good** code:
/// ```dart
/// List<String> items = ['a', 'b'];
/// items.contains('a');  // Correct type
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidCollectionMethodsWithUnrelatedTypesRule extends SaropaLintRule {
  AvoidCollectionMethodsWithUnrelatedTypesRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.high;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_collection_methods_with_unrelated_types',
    '[avoid_collection_methods_with_unrelated_types] Collection method called with unrelated type. Using contains, indexOf, remove, etc. with a type that can never match the collection\'s element type is likely a bug. {v5}',
    correctionMessage:
        'The argument type cannot match any element in the collection. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _collectionMethods = <String>{
    'contains',
    'indexOf',
    'lastIndexOf',
    'remove',
    'lookup',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_collectionMethods.contains(methodName)) return;

      final Expression? target = node.realTarget;
      if (target == null) return;

      final DartType? targetType = target.staticType;
      if (targetType == null) return;

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final DartType? argType = args.first.argumentExpression.staticType;
      if (argType == null) return;

      // Get the element type of the collection
      String? elementTypeName;
      final String targetTypeStr = targetType.getDisplayString();

      if (targetTypeStr.startsWith('List<')) {
        elementTypeName = _extractGenericType(targetTypeStr);
      } else if (targetTypeStr.startsWith('Set<')) {
        elementTypeName = _extractGenericType(targetTypeStr);
      } else if (targetTypeStr.startsWith('Iterable<')) {
        elementTypeName = _extractGenericType(targetTypeStr);
      }

      if (elementTypeName == null) return;

      final String argTypeName = argType.getDisplayString();

      // Check if types are definitely unrelated
      if (_areUnrelatedTypes(elementTypeName, argTypeName)) {
        reporter.atNode(args.first, code);
      }
    });
  }

  String? _extractGenericType(String typeStr) {
    final int start = typeStr.indexOf('<');
    final int end = typeStr.lastIndexOf('>');
    if (start != -1 && end != -1 && end > start) {
      return typeStr.substring(start + 1, end);
    }
    return null;
  }

  bool _areUnrelatedTypes(String type1, String type2) {
    // Skip dynamic/Object comparisons
    if (type1 == 'dynamic' ||
        type2 == 'dynamic' ||
        type1 == 'Object' ||
        type2 == 'Object') {
      return false;
    }

    // Check obvious mismatches between primitive types
    const Map<String, Set<String>> typeGroups = <String, Set<String>>{
      'numeric': <String>{'int', 'double', 'num'},
      'string': <String>{'String'},
      'bool': <String>{'bool'},
    };

    String? group1;
    String? group2;
    for (final MapEntry<String, Set<String>> entry in typeGroups.entries) {
      if (entry.value.contains(type1)) group1 = entry.key;
      if (entry.value.contains(type2)) group2 = entry.key;
    }

    // If both are in known groups and different groups, they're unrelated
    if (group1 != null && group2 != null && group1 != group2) {
      return true;
    }

    return false;
  }
}

/// Warns when dynamic type is used.
///
/// Since: v4.1.3 | Updated: v5.0.0 | Rule version: v4
///
/// Using dynamic bypasses the type system and can lead to runtime errors.
/// Prefer using specific types or generics.
///
/// **Exemption**: `Map<String, dynamic>` is the canonical Dart JSON type
/// returned by `jsonDecode()` and used throughout serialization packages.
/// The `dynamic` value type in Map is exempt from this rule.
class AvoidDynamicRule extends SaropaLintRule {
  AvoidDynamicRule() : super(code: _code);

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
    'avoid_dynamic_type',
    "[avoid_dynamic_type] 'dynamic' type disables static type checking, hiding errors until runtime. "
        "Method calls on dynamic values are never verified by the compiler, so typos, missing methods, and wrong argument types only surface as NoSuchMethodError crashes in production. "
        "Exempt: type arguments (e.g. List<dynamic>, Map<String, dynamic>), closure parameters, and for-in loop variables. {v5}",
    correctionMessage:
        "Replace 'dynamic' with a specific type, Object (for truly unknown values with explicit casts), or a generic type parameter. "
        'If the actual type varies, use a sealed class hierarchy or union type to keep the compiler involved in checking correctness.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedType((NamedType node) {
      if (node.name.lexeme == 'dynamic') {
        if (_isExempt(node)) return;
        reporter.atNode(node);
      }
    });
  }

  /// Returns true if this `dynamic` usage is in an exempt context.
  static bool _isExempt(NamedType node) {
    // 1. Type argument of any generic type: List<dynamic>,
    //    Map<String, dynamic>, MapEquality<dynamic, int>, etc.
    if (_isTypeArgument(node)) return true;

    // 2. Closure/lambda formal parameter: (dynamic e) => ...
    //    The type is dictated by the container's generic type.
    if (_isClosureParameter(node)) return true;

    // 3. For-in loop variable: for (dynamic item in list)
    //    The type is dictated by the iterable's element type.
    if (_isForInLoopVariable(node)) return true;

    return false;
  }

  /// Returns true if [node] is a type argument of any generic type.
  ///
  /// Covers `List<dynamic>`, `Map<String, dynamic>`, `Set<dynamic>`,
  /// `MapEquality<dynamic, int>`, etc. These are unavoidable when the
  /// generic container holds untyped data (e.g. JSON).
  static bool _isTypeArgument(NamedType node) {
    return node.parent is TypeArgumentList;
  }

  /// Returns true if [node] is the type of a formal parameter in a
  /// closure or function expression (lambda).
  ///
  /// Lambda parameters inherit their type from the enclosing context
  /// (e.g. `list.forEach((dynamic e) => ...)` where the list is
  /// `List<dynamic>`), so `dynamic` is imposed, not chosen.
  static bool _isClosureParameter(NamedType node) {
    final AstNode? parent = node.parent;
    if (parent is! RegularFormalParameter) return false;
    final AstNode? paramList = parent.parent;
    if (paramList is! FormalParameterList) return false;
    final AstNode? paramListParent = paramList.parent;
    return paramListParent is FunctionExpression;
  }

  /// Returns true if [node] is the type of a for-in loop variable.
  ///
  /// `for (dynamic item in collection)` — the type is dictated by the
  /// collection's element type.
  static bool _isForInLoopVariable(NamedType node) {
    final AstNode? parent = node.parent;
    if (parent is! DeclaredIdentifier) return false;
    return parent.parent is ForEachPartsWithDeclaration;
  }
}

/// Warns when extension type doesn't implement Object and is implicitly nullable.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Extension types whose representation type is nullable (`int?`) or a bare
/// type parameter (`T`) can be implicitly nullable, which may lead to
/// unexpected behavior. Non-nullable representations (`int`, `List<T>`) are
/// not flagged.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// extension type UserId(int? id) { } // Implicitly nullable
/// ```
///
/// #### GOOD:
/// ```dart
/// extension type UserId(int id) { }
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidImplicitlyNullableExtensionTypesRule extends SaropaLintRule {
  AvoidImplicitlyNullableExtensionTypesRule() : super(code: _code);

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
    'avoid_implicitly_nullable_extension_types',
    '[avoid_implicitly_nullable_extension_types] Extension type is implicitly nullable. Extension types that don\'t implement Object can be implicitly nullable, which may lead to unexpected behavior. {v4}',
    correctionMessage:
        'Add "implements Object" to make it non-nullable. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExtensionTypeDeclaration((ExtensionTypeDeclaration node) {
      final ImplementsClause? implementsClause = node.implementsClause;

      // Check if it implements Object
      bool implementsObject = false;
      if (implementsClause != null) {
        for (final NamedType type in implementsClause.interfaces) {
          if (type.name.lexeme == 'Object' ||
              _isNonNullableInterface(type.type)) {
            implementsObject = true;
            break;
          }
        }
      }

      if (!implementsObject) {
        final primaryCtor = node.primaryConstructor;
        // FP fix: an extension type is only "implicitly nullable" when its
        // representation type can be null (e.g. `int?`) or is a bare type
        // parameter (`T` may be instantiated with a nullable type). A
        // non-nullable representation such as `List<PopupMenuEntry<T>>` or
        // `int` yields a non-nullable extension type, so reporting it was
        // wrong. Unresolvable representation types are skipped (no evidence).
        if (!_representationMayBeNullable(primaryCtor)) return;
        reporter.atToken(primaryCtor.typeName, code);
      }
    });
  }

  /// True when the primary constructor's representation type is nullable
  /// (`T?`, `dynamic`, `Null`) or a bare type parameter, i.e. the extension
  /// type can end up nullable.
  static bool _representationMayBeNullable(PrimaryConstructorDeclaration ctor) {
    final NodeList<FormalParameter> params = ctor.formalParameters.parameters;
    if (params.isEmpty) return false;
    final FormalParameter param = params.first;
    // Only a declared (resolved) representation type is inspected; an
    // untyped/unresolved parameter is not reported.
    final DartType? type = param.type?.type;
    if (type == null) return false;
    // `dynamic` and `Null` carry a `none` nullability suffix yet admit null,
    // so the suffix check alone would miss `extension type E(dynamic x)` and
    // `extension type E(Null x)`; they must count as nullable explicitly.
    if (type is DynamicType) return true;
    if (type is InterfaceType && type.isDartCoreNull) return true;
    return type is TypeParameterType ||
        type.nullabilitySuffix == NullabilitySuffix.question;
  }

  /// True when [type] is an interface type that is itself a subtype of
  /// `Object` (e.g. `List<T>`, `String`, or an extension type that in turn
  /// implements such a type), so an extension type implementing it cannot be
  /// implicitly nullable.
  static bool _isNonNullableInterface(DartType? type, [int depth = 0]) {
    if (type is! InterfaceType || depth > 8) return false;
    if (type.nullabilitySuffix == NullabilitySuffix.question) return false;
    final InterfaceElement element = type.element;
    if (element is! ExtensionTypeElement) return true;
    return element.interfaces.any(
      (InterfaceType i) => _isNonNullableInterface(i, depth + 1),
    );
  }
}

/// Warns when interpolating a nullable value in a string.
///
/// Since: v0.1.4 | Updated: v8 | Rule version: v8
///
/// v6 narrowing — three classes of false-positive suppressed so the
/// rule's remaining hits represent the actual "user sees null in the UI"
/// failure mode it was designed for:
///
/// 1. `${x ?? fallback}` — the `??` operator IS the developer's null
///    handling; trust it even if the fallback type still reads nullable.
/// 2. `expr != null ? '...$expr...' : ...` and `if (expr != null) { ... }`
///    — syntactic null guards on the same source expression. Dart's
///    flow analysis already narrows local variables; this catches the
///    chained-property cases (`widget.contact.uuid`) that flow can't
///    promote.
/// 3. Interpolation inside `debug()`, `breadcrumb()`, `debugPrint()`,
///    `print()`, or `dart:developer log()` — diagnostic output where
///    seeing "null" IS the intended signal.
///
/// v7 — the `!= null` guard in (2) now also recognizes a compound `&&`
/// condition (e.g. `if (a.contains('x') && f.churn != null) { ... }`),
/// not just a bare `if (expr != null)`. Every conjunct of `&&` must hold
/// to reach the then-branch, so the guard is just as valid buried in a
/// larger condition.
///
/// v8 — suppress for `Match[n]` / `Match.group(n)` interpolations.
/// `RegExpMatch.group()` returns `String?` by the type system, but for
/// required (non-optional) capture groups the value is never null when
/// the match succeeded. The rule cannot parse regex patterns to determine
/// which groups are optional, so it exempts all match group accesses —
/// the false-positive rate is very high and invalid indices throw
/// `RangeError` at runtime rather than producing null.
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidNullableInterpolationRule extends SaropaLintRule {
  AvoidNullableInterpolationRule() : super(code: _code);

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
    'avoid_nullable_interpolation',
    "[avoid_nullable_interpolation] Nullable value in string interpolation produces the literal text 'null' instead of a meaningful fallback. "
        "Users may see 'Hello null' or 'Order #null' in the UI, which looks like a bug and erodes trust in the application quality and data integrity. {v8}",
    correctionMessage:
        "Add a null check before interpolation, or use the null-coalescing operator (??) to provide a sensible default (e.g., '\${name ?? \"Guest\"}'). "
        'For complex formatting, consider a helper method that handles null values with appropriate placeholder text.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Call targets whose string arguments are developer-facing diagnostic
  /// output. Interpolating a nullable into one of these is intentional —
  /// the literal "null" IS the diagnostic signal the developer wants to
  /// see in their log channel. Flagging it would push developers to hide
  /// the very nulls they are trying to diagnose.
  static const Set<String> _developerLogCallTargets = <String>{
    'debug', // saropa-specific log helper
    'breadcrumb', // saropa-specific log helper
    'debugPrint', // Flutter SDK
    'print', // Dart core
    'log', // dart:developer
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInterpolationExpression((InterpolationExpression node) {
      final Expression expr = node.expression;
      final DartType? type = expr.staticType;
      if (type == null) return;

      if (type.nullabilitySuffix != NullabilitySuffix.question) return;

      // `${x ?? fallback}`: developer explicitly handled null via `??`.
      // Trust the intent even when the fallback's static type is also
      // nullable — both sides being null is a separate concern, and
      // re-flagging the `??` form drowns the signal in noise.
      final Expression inner = _unwrapParens(expr);
      if (inner is BinaryExpression &&
          inner.operator.type == TokenType.QUESTION_QUESTION) {
        return;
      }

      // Syntactic `expr != null` guard on the same expression: covers
      // chained property access (e.g. `widget.contact.uuid`) that Dart
      // flow analysis refuses to promote, where the user has clearly
      // already proven non-null in the enclosing then-branch.
      if (_hasNotNullAncestorGuard(node)) return;

      // Developer-facing log call: see _developerLogCallTargets.
      if (_isInsideDeveloperLogCall(node)) return;

      // Match.group(n) and Match[n] return String? by the Dart type
      // system, but the value is non-null when the group index refers
      // to a required (non-optional) capture group.
      //
      // When the regex pattern literal is visible in the AST, parse it
      // to count required groups and only suppress if the accessed
      // index is within that count (or is 0, the always-present full
      // match). When the pattern can't be found or parsed, fall back
      // to blanket suppression — the FP rate is very high and an
      // invalid index throws RangeError, not null.
      if (_isMatchGroupAccess(inner)) {
        final int? groupIdx = _extractGroupIndex(inner);
        // Group 0 is always the full match — never null on success.
        if (groupIdx != null && groupIdx == 0) return;
        // Try to find and parse the regex pattern for precision.
        // Pass the unwrapped Expression (inner), not the
        // InterpolationExpression (node) — _findRegExpPattern walks
        // up from the match-access node to find the regexp literal.
        final String? pattern = _findRegExpPattern(inner);
        if (pattern != null) {
          final int? required = countRequiredCaptureGroups(pattern);
          if (required != null) {
            // Suppress only if the group index is within the
            // required count. Groups beyond that are optional and
            // genuinely can be null — let the lint fire.
            if (groupIdx != null && groupIdx <= required) return;
            // If group index is unknown (non-literal), we can't
            // verify — let the lint fire for safety.
            if (groupIdx == null) {
              /* fall through to reporter */
            }
          } else {
            // Pattern too complex to parse — fall back to blanket
            // suppression to avoid false positives.
            return;
          }
        } else {
          // Pattern not found in AST — fall back to blanket
          // suppression to avoid false positives.
          return;
        }
      }

      reporter.atNode(node);
    });
  }

  Expression _unwrapParens(Expression e) {
    Expression current = e;
    while (current is ParenthesizedExpression) {
      current = current.expression;
    }
    return current;
  }

  bool _isInsideDeveloperLogCall(InterpolationExpression node) {
    // Walk up from the interpolation. The string can be inside an
    // ArgumentList (positional or named) feeding a top-level invocation,
    // or wrapped in AdjacentStrings / ParenthesizedExpression first.
    // Stop at any function body — we don't want to attribute a log call
    // in one scope to an interpolation in another.
    AstNode? current = node.parent;
    int hops = 0;
    while (current != null && hops < 12) {
      if (current is MethodInvocation) {
        return _developerLogCallTargets.contains(current.methodName.name);
      }
      if (current is FunctionExpressionInvocation) return false;
      if (current is InstanceCreationExpression) return false;
      // Lazy-message closure form: `debug(() => '...$x')`. Step over the
      // closure to reach the enclosing log call.
      if (current is ExpressionFunctionBody &&
          current.parent is FunctionExpression &&
          current.parent!.parent is ArgumentList) {
        current = current.parent;
        hops++;
        continue;
      }
      if (current is FunctionBody) return false;
      current = current.parent;
      hops++;
    }
    return false;
  }

  /// True when [expr] is `match[n]` or `match.group(n)` where the
  /// receiver is typed as `Match` or `RegExpMatch` (dart:core). These
  /// return `String?` generically, but for required capture groups the
  /// value is never null — and the rule can't parse the regex to tell.
  ///
  /// Expects the caller to pass an already-unwrapped expression (no
  /// enclosing `ParenthesizedExpression`). The type's nullability suffix
  /// is irrelevant here — `DartType.element` resolves identically for
  /// both `Match` and `Match?`, and the caller has already confirmed the
  /// overall type is nullable (otherwise the rule wouldn't fire at all).
  bool _isMatchGroupAccess(Expression expr) {
    // m[n] — IndexExpression on Match/RegExpMatch.
    // `realTarget` is non-nullable on IndexExpression (always has a
    // target), so no `?.` needed.
    if (expr is IndexExpression) {
      final DartType? targetType = expr.realTarget.staticType;
      if (targetType != null && _isMatchType(targetType)) return true;
    }
    // m.group(n) — MethodInvocation on Match/RegExpMatch.
    // `realTarget` CAN be null for implicit-this calls (e.g. `group(1)`
    // inside a Match extension method), hence the `?.` guard.
    if (expr is MethodInvocation) {
      if (expr.methodName.name == 'group') {
        final DartType? targetType = expr.realTarget?.staticType;
        if (targetType != null && _isMatchType(targetType)) return true;
      }
    }
    return false;
  }

  /// Delegates to the shared top-level isDartCoreMatchType() helper.
  bool _isMatchType(DartType type) => isDartCoreMatchType(type);

  /// Extracts the integer group index from a match-group access
  /// expression. Returns null if the index is not a non-negative
  /// integer literal (runtime values can't be statically verified).
  int? _extractGroupIndex(Expression expr) {
    if (expr is IndexExpression) {
      // m[1] — the index is the argument to operator[]
      final Expression idx = expr.index;
      if (idx is IntegerLiteral) return idx.value;
    }
    if (expr is MethodInvocation && expr.methodName.name == 'group') {
      // m.group(1) — the index is the first positional argument
      final args = expr.argumentList.arguments;
      if (args.length == 1 && args.first is IntegerLiteral) {
        return (args.first as IntegerLiteral).value;
      }
    }
    return null;
  }

  /// Walks up from the interpolation node to find the RegExp pattern
  /// literal, if one is visible in the AST. Handles three shapes:
  ///
  /// 1. `str.replaceAllMapped(RegExp(r'...'), (m) => '${m[1]}')`
  ///    Also handles `replaceAllMapped(regexVar, ...)` where `regexVar`
  ///    is a local assigned to `RegExp(r'...')`.
  /// 2. `RegExp(r'...').firstMatch(input)` assigned to a local, then
  ///    accessed inside `if (match != null) { ... match[1] ... }`.
  /// 3. Variable-tracing: `final re = RegExp(r'...');` then
  ///    `re.firstMatch(...)` assigned to the match variable — follows
  ///    the match variable back to its declaration, then the regex
  ///    variable back to the RegExp constructor.
  ///
  /// Returns null when the pattern isn't a compile-time string literal
  /// or the AST shape doesn't match a recognized idiom.
  String? _findRegExpPattern(AstNode startNode) {
    // Strategy 1: walk up to find a callback (FunctionExpression) that
    // is an argument to replaceAllMapped / splitMapJoin / etc.
    AstNode? current = startNode.parent;
    int hops = 0;
    while (current != null && hops < 20) {
      if (current is FunctionExpression) {
        final AstNode? callParent = current.parent?.parent;
        if (callParent is MethodInvocation) {
          return _extractRegExpFromCallArgs(callParent);
        }
      }
      // Stop at function bodies — don't escape the enclosing scope.
      if (current is FunctionBody) break;
      current = current.parent;
      hops++;
    }

    // Strategy 2: trace the match variable back to its declaration.
    // From `m[1]` or `m.group(1)`, resolve `m` to the local variable
    // declaration, then extract the regex from its initializer chain.
    final Expression? matchTarget = _extractMatchTarget(startNode);
    if (matchTarget is SimpleIdentifier) {
      final String? pattern = _traceMatchVarToRegExpPattern(matchTarget);
      if (pattern != null) return pattern;
    }

    return null;
  }

  /// Extracts the target expression from a match-access node.
  /// For `m[1]` returns `m`; for `m.group(1)` returns `m`.
  Expression? _extractMatchTarget(AstNode node) {
    if (node is IndexExpression) return node.realTarget;
    if (node is MethodInvocation) return node.realTarget;
    return null;
  }

  /// Traces a match variable (SimpleIdentifier) back through its
  /// declaration chain to find the RegExp pattern string.
  ///
  /// Handles:
  /// - `final m = RegExp(r'...').firstMatch(input);` — inline ctor
  /// - `final re = RegExp(r'...'); final m = re.firstMatch(input);`
  ///   — one level of variable indirection
  String? _traceMatchVarToRegExpPattern(SimpleIdentifier matchId) {
    final Expression? init = _resolveIdentifierToInitializer(matchId);
    if (init is! MethodInvocation) return null;
    // Expecting `regex.firstMatch(input)` or similar Match-returning
    // method. The regex is the call target.
    final Expression? regexExpr = init.target;
    if (regexExpr is InstanceCreationExpression) {
      // `RegExp(r'...').firstMatch(input)` — inline constructor
      return _extractPatternFromRegExpCtor(regexExpr);
    }
    if (regexExpr is SimpleIdentifier) {
      // `re.firstMatch(input)` — trace `re` to its declaration
      final Expression? reInit = _resolveIdentifierToInitializer(regexExpr);
      if (reInit is InstanceCreationExpression) {
        return _extractPatternFromRegExpCtor(reInit);
      }
    }
    return null;
  }

  /// Resolves a SimpleIdentifier to the initializer of its variable
  /// declaration, if it's a local variable in the enclosing block.
  /// Walks up to the enclosing Block, then scans its statements for
  /// the matching VariableDeclaration.
  Expression? _resolveIdentifierToInitializer(SimpleIdentifier id) {
    final Element? element = id.element;
    if (element == null) return null;
    // Walk up to the nearest enclosing Block.
    AstNode? blockNode = id.parent;
    int hops = 0;
    while (blockNode != null && blockNode is! Block && hops < 20) {
      blockNode = blockNode.parent;
      hops++;
    }
    if (blockNode is! Block) return null;
    // Scan the block's statements for the variable declaration.
    for (final Statement stmt in blockNode.statements) {
      if (stmt is! VariableDeclarationStatement) continue;
      for (final VariableDeclaration decl in stmt.variables.variables) {
        if (decl.declaredFragment?.element == element) {
          return decl.initializer;
        }
      }
    }
    return null;
  }

  /// Extracts the pattern string from `RegExp(r'...')` when it appears
  /// as the first argument of a method call like `replaceAllMapped`.
  /// Also handles variable references: `replaceAllMapped(regexVar, ...)`
  /// where `regexVar` is a local assigned to `RegExp(r'...')`.
  String? _extractRegExpFromCallArgs(MethodInvocation call) {
    final args = call.argumentList.arguments;
    if (args.isEmpty) return null;
    final Argument first = args.first;
    // Direct inline constructor: `replaceAllMapped(RegExp(r'...'), ...)`
    if (first is InstanceCreationExpression) {
      return _extractPatternFromRegExpCtor(first);
    }
    // Variable reference: `replaceAllMapped(regexVar, ...)`
    if (first is SimpleIdentifier) {
      final Expression? init = _resolveIdentifierToInitializer(first);
      if (init is InstanceCreationExpression) {
        return _extractPatternFromRegExpCtor(init);
      }
    }
    return null;
  }

  /// Extracts the pattern string from a `RegExp(r'...')` constructor
  /// call. Returns null if the argument isn't a simple string literal.
  String? _extractPatternFromRegExpCtor(InstanceCreationExpression expr) {
    // Verify this is actually a RegExp constructor
    final String? ctorName = expr.constructorName.type.element?.name;
    if (ctorName != 'RegExp') return null;
    final args = expr.argumentList.arguments;
    if (args.isEmpty) return null;
    final Argument first = args.first;
    if (first is SimpleStringLiteral) return first.value;
    return null;
  }

  bool _hasNotNullAncestorGuard(InterpolationExpression node) {
    final String exprSource = _normalizeSource(node.expression.toSource());
    AstNode child = node;
    AstNode? parent = node.parent;
    while (parent != null) {
      if (parent is ConditionalExpression &&
          identical(parent.thenExpression, child)) {
        if (_isNotNullCheckFor(parent.condition, exprSource)) return true;
      }
      if (parent is IfStatement &&
          identical(parent.thenStatement, child) &&
          _isNotNullCheckFor(parent.expression, exprSource)) {
        return true;
      }
      if (parent is IfElement &&
          identical(parent.thenElement, child) &&
          _isNotNullCheckFor(parent.expression, exprSource)) {
        return true;
      }
      // `guard != null && <interpolation in right operand>`: the right
      // operand only evaluates when the left conjunct held.
      if (parent is BinaryExpression &&
          parent.operator.type == TokenType.AMPERSAND_AMPERSAND &&
          identical(parent.rightOperand, child) &&
          _isNotNullCheckFor(parent.leftOperand, exprSource)) {
        return true;
      }
      // Don't escape past a function body — a guard outside the closure
      // doesn't carry into it.
      if (parent is FunctionBody) return false;
      child = parent;
      parent = parent.parent;
    }
    return false;
  }

  bool _isNotNullCheckFor(Expression condition, String exprSource) {
    Expression c = condition;
    while (c is ParenthesizedExpression) {
      c = c.expression;
    }
    if (c is BinaryExpression && c.operator.type == TokenType.BANG_EQ) {
      final Expression left = c.leftOperand;
      final Expression right = c.rightOperand;
      if (right is NullLiteral) {
        return _guardCovers(_normalizeSource(left.toSource()), exprSource);
      }
      if (left is NullLiteral) {
        return _guardCovers(_normalizeSource(right.toSource()), exprSource);
      }
    }
    // Recurse into `&&` compounds: `if (a.contains('x') && f.churn != null)`
    // guards the then-branch just as well as a bare `if (f.churn != null)`
    // — every conjunct must be true to enter. Deliberately NOT recursing
    // into `||`: an OR does not guarantee any specific conjunct held, so
    // it cannot prove non-null in the then-branch.
    if (c is BinaryExpression &&
        c.operator.type == TokenType.AMPERSAND_AMPERSAND) {
      return _isNotNullCheckFor(c.leftOperand, exprSource) ||
          _isNotNullCheckFor(c.rightOperand, exprSource);
    }
    return false;
  }

  /// True when the guarded source equals the interpolated source, or the
  /// interpolation is a null-aware chain off the guarded receiver
  /// (`x != null` covers `x?.map(...).join()`; the `?.` is redundant there).
  bool _guardCovers(String guarded, String exprSource) =>
      guarded == exprSource || exprSource.startsWith('$guarded?.');

  /// Strip whitespace so `widget.contact.uuid` matches across line breaks
  /// inside multi-line conditions. We deliberately do NOT strip `?` here
  /// (unlike `_getBaseExpression` elsewhere in this file) because the
  /// guard `widget.contact?.uuid != null` proves a different invariant
  /// than `widget.contact.uuid != null`.
  String _normalizeSource(String src) => src.replaceAll(RegExp(r'\s+'), '');
}

/// Warns when nullable parameters have default values that could be non-null.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// If a parameter has a default value, it doesn't need to be nullable.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// void foo({String? name = 'default'}) { }
/// ```
///
/// #### GOOD:
/// ```dart
/// void foo({String name = 'default'}) { }
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidNullableParametersWithDefaultValuesRule extends SaropaLintRule {
  AvoidNullableParametersWithDefaultValuesRule() : super(code: _code);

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
    'avoid_nullable_parameters_with_default_values',
    '[avoid_nullable_parameters_with_default_values] Parameter with default value must not be nullable. If a parameter has a default value, it doesn\'t need to be nullable. Quick fix available: Adds a comment to flag for manual review. {v5}',
    correctionMessage:
        'Remove the ? from the type since it has a non-null default. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRegularFormalParameter((RegularFormalParameter node) {
      final Expression? defaultValue = node.defaultClause?.value;
      if (defaultValue == null) return;

      // Skip if default value is null
      if (defaultValue is NullLiteral) return;

      // Function-typed parameters keep the old behavior: no type check.
      if (node.functionTypedSuffix != null) return;

      // Check if the parameter type is nullable
      final TypeAnnotation? typeAnnotation = node.type;

      if (typeAnnotation is NamedType && typeAnnotation.question != null) {
        // Tri-state: the body distinguishes `null` from the default, so the
        // `?` carries meaning (e.g. `bool? hidden = false`, null = all).
        if (_bodyComparesToNull(node)) return;
        reporter.atNode(typeAnnotation);
      }
    });
  }

  /// True when the enclosing function body acts on `null` for this parameter:
  /// `name == null` / `!= null`, `name ??`, `name ??=`, or forwards `name` to
  /// a nullable parameter of another call.
  static bool _bodyComparesToNull(RegularFormalParameter node) {
    final String? name = node.name?.lexeme;
    if (name == null) return false;
    final FunctionBody? body = _siblingBody(node);
    if (body == null) return false;
    final _NullCompareFinder finder = _NullCompareFinder(name);
    body.accept(finder);
    return finder.found;
  }

  static FunctionBody? _siblingBody(AstNode node) {
    AstNode? p = node.parent;
    while (p != null) {
      if (p is MethodDeclaration) return p.body;
      if (p is FunctionDeclaration) return p.functionExpression.body;
      if (p is ConstructorDeclaration) return p.body;
      if (p is FunctionExpression) return p.body;
      p = p.parent;
    }
    return null;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveTypeQuestionFix(context: context),
  ];
}

class _NullCompareFinder extends RecursiveAstVisitor<void> {
  _NullCompareFinder(this.name);
  final String name;
  bool found = false;

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final String op = node.operator.lexeme;
    if (op == '==' || op == '!=') {
      final Expression l = node.leftOperand;
      final Expression r = node.rightOperand;
      if ((l is SimpleIdentifier && l.name == name && r is NullLiteral) ||
          (r is SimpleIdentifier && r.name == name && l is NullLiteral)) {
        found = true;
      }
    }
    // `name ?? fallback` resolves null in the body (null = use the fallback).
    if (op == '??') {
      final Expression l = node.leftOperand;
      if (l is SimpleIdentifier && l.name == name) found = true;
    }
    super.visitBinaryExpression(node);
  }

  /// `name` passed directly as an argument whose resolved target parameter is
  /// nullable: the callee gives `null` its meaning, so the `?` is required.
  @override
  void visitArgumentList(ArgumentList node) {
    for (final Argument arg in node.arguments) {
      final Expression e = arg.argumentExpression;
      if (e is SimpleIdentifier && e.name == name) {
        final DartType? t = arg.correspondingParameter?.type;
        if (t != null && t.nullabilitySuffix == NullabilitySuffix.question) {
          found = true;
        }
      }
    }
    super.visitArgumentList(node);
  }

  /// `name ??= fallback` resolves null in the body.
  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression l = node.leftHandSide;
    if (node.operator.lexeme == '??=' &&
        l is SimpleIdentifier &&
        l.name == name) {
      found = true;
    }
    super.visitAssignmentExpression(node);
  }
}

/// Warns when calling `.toString()` on a nullable value without null check.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// String? name;
/// print(name.toString());  // Could be 'null' string
/// ```
///
/// Example of **good** code:
/// ```dart
/// String? name;
/// print(name ?? 'default');
/// // or
/// if (name != null) print(name);
/// ```
class AvoidNullableToStringRule extends SaropaLintRule {
  AvoidNullableToStringRule() : super(code: _code);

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
    'avoid_nullable_tostring',
    '[avoid_nullable_tostring] Calling toString() on a nullable value. Calling .toString() on a nullable value without null check. This type usage can cause unexpected runtime behavior or weaken static analysis effectiveness. {v4}',
    correctionMessage:
        'Check for null first or provide a default value. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'toString') return;

      // Skip null-safe calls: x?.toString() is the proper way to handle nullable
      if (node.isNullAware) return;

      final Expression? target = node.target;
      if (target == null) return;

      // Skip if target is a simple identifier - flow analysis likely handles it
      // (e.g., inside `if (x != null) { x.toString(); }`)
      if (target is SimpleIdentifier) return;

      final DartType? targetType = target.staticType;
      if (targetType == null) return;

      // Check if target is nullable
      if (targetType.nullabilitySuffix == NullabilitySuffix.question) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when the null assertion operator (!) is used unsafely.
///
/// Since: v1.1.18 | Updated: v17.15.1 | Rule version: v9
///
/// The bang operator can cause runtime crashes when the value is unexpectedly null.
/// Use null-safe alternatives instead:
/// - `variable ?? defaultValue` - provide a default
/// - `if (variable != null) { ... }` - null check first
/// - `variable?.property` - optional chaining
///
/// **Safe patterns that are NOT flagged:**
/// - Ternary with null check: `x == null ? null : x!` or `x != null ? x! : null`
/// - Inside if-block with null check: `if (x != null) { use(x!); }`
/// - After `.isNotNullOrEmpty` check: `if (x.isNotNullOrEmpty) { use(x!); }`
/// - Short-circuit `||`: `x == null || x!.length > 0` (x! won't execute if null)
/// - Short-circuit `||`: `x.isListNullOrEmpty || x!.length < 2`
/// - Short-circuit `&&`: `x != null && x!.doSomething()`
/// - After an early exit: `if (x == null) return; x!`, including
///   `if (x?.isEmpty ?? true) return;`
/// - `a ?? b!` under `if (a != null || b != null)`
/// - `.where((e) => e.f != null).map((e) => e.f!)`
/// - A non-null assignment with no call or `await` before the `!`
/// - SDK `lerp` / `lerpDouble` with non-null inputs
/// - `RegExpMatch.group(N)!` on a successful match: the dominant regex idiom
///   where an explicit non-optional capture group is guaranteed non-null.
///
/// Example of **bad** code:
/// ```dart
/// final String name = user.name!; // Crashes if name is null
/// ```
///
/// Example of **good** code:
/// ```dart
/// final String name = user.name ?? 'Unknown';
/// // or
/// if (user.name != null) {
///   final String name = user.name;
/// }
/// // or (safe, not flagged)
/// onTap: callback == null ? null : () => callback!(),
/// ```
class AvoidNullAssertionRule extends SaropaLintRule {
  AvoidNullAssertionRule() : super(code: _code);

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
    'avoid_null_assertion',
    '[avoid_null_assertion] Null assertion operator (!) throws a runtime exception if the value is null, crashing the app without a meaningful error message. '
        'The resulting _CastError provides no context about which value was null or why, making production crashes difficult to diagnose from error reports alone. {v9}',
    correctionMessage:
        'Use null-safe alternatives: ?? for default values (e.g., name ?? \'Unknown\'), if-null checks for conditional logic, or ?. for optional chaining. '
        'When null is truly impossible, add an assert with a descriptive message or use a guard clause that throws a custom exception.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Extension names that return `true` when value is NOT null/empty/zero.
  /// Used for `&&` short-circuit: `x.isNotEmpty && x!.foo`
  /// Used for if-blocks: `if (x.isNotEmpty) x!`
  static const Set<String> _truthyNullCheckNames = <String>{
    'isNotNullOrEmpty',
    'isNotNullOrBlank',
    'isNeitherNullNorEmpty',
    'isNotEmpty',
    'isNotListNullOrEmpty',
    'isNotNullOrZero',
    'isPositive',
  };

  /// Extension names that return `true` when value IS null/empty/zero/negative.
  /// Used for `||` short-circuit: `x.isEmpty || x!.foo`
  /// Used for inverted if-blocks: `if (x.isZeroOrNegative) { } else { x! }`
  static const Set<String> _falsyNullCheckNames = <String>{
    'isListNullOrEmpty',
    'isNullOrEmpty',
    'isNullOrBlank',
    'isEmpty',
    'isNullOrZero',
    'isZeroOrNegative',
    'isNegativeOrZero',
    'isNegative',
  };

  /// All recognized null-check extension names.
  static const Set<String> _nullCheckNames = <String>{
    ..._truthyNullCheckNames,
    ..._falsyNullCheckNames,
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPostfixExpression((PostfixExpression node) {
      // Check if this is a null assertion (!)
      if (node.operator.lexeme != '!') return;

      // Check if this is a safe pattern. Bug fix: these ancestor checks prove
      // the value non-null at the condition only, so a call or `await`
      // between the condition and the `!` (`if (_u != null) { reset();
      // _u!; }`) must also be ruled out before the `!` is exempted.
      final bool guardedByAncestor =
          _isInSafeTernary(node) ||
          _isInSafeIfBlock(node) ||
          _isInShortCircuitSafe(node);
      if (guardedByAncestor &&
          isEnclosingGuardUndisturbed(node, node.operand)) {
        return;
      }
      if (_isAfterNullCoalescingAssignment(node)) return;
      if (_isSafeRegExpMatchGroup(node)) return;
      // Shared flow proofs: sibling early exits, `&&`/`||` chains, `?? true` /
      // `?? false` forms and preceding `.where` filters, which the
      // ancestor-only checks above never looked at.
      if (isProvenNonNullByGuard(node, node.operand)) return;
      // A field assigned a non-null value just above cannot be null here.
      if (isAssignedNonNullBefore(node, node.operand)) return;
      if (_isSdkLerpWithNonNullInputs(node)) return;

      reporter.atNode(node);
    });
  }

  /// True for `lerpDouble(a, b, t)!` / `Color.lerp(a, b, t)!` with non-null
  /// `a` and `b`. SDK `lerp` functions return null only for null inputs; the
  /// `!` is forced by the nullable signature. The element's library is checked
  /// so a user-written `lerp` that can return null is still reported.
  bool _isSdkLerpWithNonNullInputs(PostfixExpression node) {
    final Expression operand = node.operand;
    if (operand is! MethodInvocation) return false;
    final String name = operand.methodName.name;
    if (name != 'lerp' && name != 'lerpDouble') return false;
    final String? library = operand.methodName.element?.library?.uri.toString();
    if (library == null ||
        !(library == 'dart:ui' || library.startsWith('package:flutter/'))) {
      return false;
    }
    final List<Argument> args = operand.argumentList.arguments.toList();
    if (args.length < 2) return false;
    return args
        .take(2)
        .every(
          (Argument a) => isNonNullableType(a.argumentExpression.staticType),
        );
  }

  /// Checks if the null assertion is on a `RegExpMatch.group(N)` call.
  ///
  /// Safe pattern (the common regex idiom this rule previously false-positived on):
  /// ```dart
  /// for (final match in RegExp(r'(\d+):(\w+)').allMatches(s)) {
  ///   final number = match.group(1)!; // guaranteed non-null on a successful match
  ///   final word = match.group(2)!;   // same
  /// }
  /// ```
  ///
  /// Why this is treated as safe without inspecting the regex pattern:
  /// The dominant real-world case is a literal RegExp with explicit, non-optional
  /// capture groups where `group(N >= 1)` (and `group(0)`, the full match) are
  /// statically guaranteed non-null for every successful match. Inspecting the
  /// pattern string to count non-optional groups (full Hypothesis A) is expensive
  /// and brittle (alternations, nested optionals, named groups). Because
  /// `avoid_null_assertion` is INFO severity and the narrow heuristic eliminates
  /// the overwhelming majority of nuisance reports on this idiom, we accept the
  /// edge-case miss where the user wrote a regex with an optional capture group
  /// (e.g. `(a)?b`) and dereferenced its index with `!` — that is genuinely unsafe
  /// but rare and would benefit more from a dedicated regex-group rule later.
  ///
  /// See `bugs/avoid_null_assertion_false_positive_regex_match_group.md` for
  /// the triggering report and the Hypothesis A / B trade-off discussion.
  bool _isSafeRegExpMatchGroup(PostfixExpression node) {
    // Operand must be `something.group(<int literal>)`.
    final Expression operand = node.operand;
    if (operand is! MethodInvocation) return false;
    if (operand.methodName.name != 'group') return false;

    // Reject null-aware `match?.group(1)!` — if `match` is nullable, the outer
    // `!` can still throw on a null receiver regardless of what `group` would
    // have returned. The safe-pattern claim only holds when the call is a
    // plain `.` invocation on a non-null `RegExpMatch` / `Match`.
    final Token? invocationOperator = operand.operator;
    if (invocationOperator != null &&
        invocationOperator.type == TokenType.QUESTION_PERIOD) {
      return false;
    }

    // The argument must be a non-negative integer literal. `group(0)` is the
    // full match (always non-null on a successful match); `group(N >= 1)` is a
    // specific capture group. Non-literal arguments are rejected because we
    // cannot reason about runtime values.
    final NodeList<Argument> args = operand.argumentList.arguments;
    if (args.length != 1) return false;
    final Argument arg = args.first;
    if (arg is! IntegerLiteral) return false;
    final int? groupIndex = arg.value;
    if (groupIndex == null || groupIndex < 0) return false;

    // Receiver must resolve to `dart:core` `RegExpMatch` (or its supertype
    // `Match`). We deliberately check by element + library rather than display
    // string to avoid matching user-defined classes named `Match`.
    final Expression? target = operand.target;
    if (target == null) return false;
    final DartType? type = target.staticType;
    if (type == null) return false;

    // Reject if the receiver itself is still statically nullable — the
    // idiomatic safe case is a non-null `RegExpMatch`, either produced inside
    // a `for (final match in regex.allMatches(...))` loop or after an
    // explicit `if (match != null)` promotion on a `firstMatch(...)` result.
    if (type.nullabilitySuffix == NullabilitySuffix.question) return false;

    // Shared dart:core Match/RegExpMatch check — see isDartCoreMatchType().
    return isDartCoreMatchType(type);
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveNullAssertionFix(context: context),
  ];

  /// Checks if the null assertion is safe because it follows a ??= assignment.
  ///
  /// Safe pattern:
  /// ```dart
  /// x ??= defaultValue;
  /// x!.doSomething();  // Safe - x is guaranteed non-null after ??=
  /// ```
  bool _isAfterNullCoalescingAssignment(PostfixExpression node) {
    final String assertedExpr = _getBaseExpression(node.operand);

    // Find the enclosing block or function body
    AstNode? current = node.parent;
    Block? enclosingBlock;
    while (current != null) {
      if (current is Block) {
        enclosingBlock = current;
        break;
      }
      if (current is FunctionBody) break;
      current = current.parent;
    }

    if (enclosingBlock == null) return false;

    // Find the statement containing the node
    Statement? nodeStatement;
    for (final Statement stmt in enclosingBlock.statements) {
      if (_containsNode(stmt, node)) {
        nodeStatement = stmt;
        break;
      }
    }

    if (nodeStatement == null) return false;

    // Look for ??= assignment before the node's statement
    for (final Statement stmt in enclosingBlock.statements) {
      // Stop when we reach the statement containing the node
      if (stmt == nodeStatement) break;

      // Check for ??= assignment
      if (stmt is ExpressionStatement) {
        final Expression expr = stmt.expression;
        if (expr is AssignmentExpression && expr.operator.lexeme == '??=') {
          final String assignedExpr = _getBaseExpression(expr.leftHandSide);
          if (assignedExpr == assertedExpr) {
            return true;
          }
        }
      }
    }

    return false;
  }

  /// Checks if the null assertion is inside a ternary that guards against null.
  ///
  /// Safe patterns:
  /// - `x == null ? null : x!`
  /// - `x == null ? defaultValue : x!`
  /// - `x != null ? x! : null`
  /// - `x != null ? x! : defaultValue`
  /// - `callback == null ? null : () => callback!(args)`
  bool _isInSafeTernary(PostfixExpression node) {
    // Walk up to find enclosing ConditionalExpression
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ConditionalExpression) {
        final Expression condition = current.condition;

        // Get the expression being null-asserted (without the !)
        final String assertedExpr = _getBaseExpression(node.operand);

        // Check for `x == null ? ... : x!` pattern
        if (condition is BinaryExpression) {
          final String? checkedExpr = _getNullCheckedExpression(condition);
          if (checkedExpr != null && checkedExpr == assertedExpr) {
            // Verify the ! is on the correct branch
            if (condition.operator.lexeme == '==' &&
                _containsNode(current.elseExpression, node)) {
              return true;
            }
            if (condition.operator.lexeme == '!=' &&
                _containsNode(current.thenExpression, node)) {
              return true;
            }
          }
        }

        // Don't traverse further up for ternaries
        break;
      }
      current = current.parent;
    }
    return false;
  }

  /// Checks if the null assertion is inside an if-block that guards against null.
  ///
  /// Safe patterns:
  /// - `if (x != null) { ... x! ... }`
  /// - `if (x == null) return; ... x! ...`
  /// - `if (x.isNotNullOrEmpty) { ... x! ... }`
  /// - `if (x.isNotEmpty) { ... x! ... }` (for String?)
  /// - `[if (x != null) x!]` (collection if elements)
  /// - `if (x?.length == 1) { x!.first }` (null-propagating comparison)
  /// - `if (x!.length == 1) { x!.first }` (prior assertion implies non-null)
  /// - `if (a && x != null) { x! }` (compound && with null check)
  /// - `if (a || x == null) return; x!` (compound || with early return)
  /// - `if (snapshot.hasData) { snapshot.data! }` (Flutter async builder pattern)
  /// - `if (!(x == null)) { x! }` (negated null check)
  bool _isInSafeIfBlock(PostfixExpression node) {
    final String assertedExpr = _getBaseExpression(node.operand);

    // Walk up to find enclosing if statements or if elements
    AstNode? current = node.parent;
    while (current != null) {
      if (current is IfStatement) {
        final Expression condition = current.expression;

        // Check for negated condition: `if (!(x == null)) { x! }`
        if (condition is PrefixExpression && condition.operator.lexeme == '!') {
          final Expression inner = condition.operand;
          // `if (!(x == null))` is equivalent to `if (x != null)`
          if (inner is ParenthesizedExpression) {
            final Expression innerExpr = inner.expression;
            if (innerExpr is BinaryExpression) {
              final String? checkedExpr = _getNullCheckedExpression(innerExpr);
              if (checkedExpr != null && checkedExpr == assertedExpr) {
                // `if (!(x == null)) { x! }` - safe in then branch
                if (innerExpr.operator.lexeme == '==' &&
                    _isInThenBranch(current, node)) {
                  return true;
                }
                // `if (!(x != null)) return; x!` - safe after early return
                if (innerExpr.operator.lexeme == '!=' &&
                    _isAfterEarlyReturn(current, node)) {
                  return true;
                }
              }
            }
          }
        }

        // Check for `if (x != null)` pattern
        if (condition is BinaryExpression) {
          final String? checkedExpr = _getNullCheckedExpression(condition);
          if (checkedExpr != null && checkedExpr == assertedExpr) {
            // `if (x != null) { x! }` - safe in then branch
            if (condition.operator.lexeme == '!=' &&
                _isInThenBranch(current, node)) {
              return true;
            }
            // `if (x == null) return; x!` - safe after the if
            if (condition.operator.lexeme == '==' &&
                _isAfterEarlyReturn(current, node)) {
              return true;
            }
          }

          // Check for compound && conditions: `if (a && x != null) { x! }`
          if (condition.operator.lexeme == '&&') {
            if (_containsNonNullCheckFor(condition, assertedExpr) &&
                _isInThenBranch(current, node)) {
              return true;
            }
          }

          // Check for compound || conditions with early return:
          // `if (a || x == null) return; x!`
          if (condition.operator.lexeme == '||') {
            if (_containsNullCheckFor(condition, assertedExpr) &&
                _isAfterEarlyReturn(current, node)) {
              return true;
            }
          }

          // Check for `if (x?.prop == value)` or `if (x!.prop == value)` patterns
          // If condition uses x?. or x!. and compares to non-null, x! in body is safe
          if (_isNullPropagatingGuard(condition, assertedExpr) &&
              _isInThenBranch(current, node)) {
            return true;
          }
        }

        // Check for truthy/falsy null-check extension methods
        // Truthy (isNotEmpty): safe in then branch
        // Falsy (isEmpty): safe in else branch
        final String? methodName = _getExtensionMethodName(condition);
        if (methodName != null) {
          final String? target = _getExtensionMethodTarget(condition);
          if (target == assertedExpr) {
            // Truthy check: `if (x.isNotEmpty) { x! }` - safe in then branch
            if (_truthyNullCheckNames.contains(methodName) &&
                _isInThenBranch(current, node)) {
              return true;
            }
            // Falsy check: `if (x.isEmpty) { } else { x! }` - safe in else branch
            if (_falsyNullCheckNames.contains(methodName) &&
                _isInElseBranch(current, node)) {
              return true;
            }
          }
        }

        // Check for Flutter async builder patterns:
        // `if (snapshot.hasData) { snapshot.data! }`
        // `if (!snapshot.hasData || snapshot.data == null) return; snapshot.data!`
        if (_isFlutterAsyncGuard(condition, assertedExpr, current, node)) {
          return true;
        }
      }

      // Handle while loops: `while (x != null) { x! }`
      if (current is WhileStatement) {
        final Expression condition = current.condition;
        if (_isNonNullGuardCondition(condition, assertedExpr) &&
            _containsNode(current.body, node)) {
          return true;
        }
      }

      // Handle do-while loops: `do { x! } while (x != null)` is NOT safe
      // (body executes before condition check)

      // Handle for loops: `for (; x != null; ) { x! }`
      if (current is ForStatement) {
        final ForLoopParts forLoopParts = current.forLoopParts;
        Expression? condition;
        if (forLoopParts is ForParts) {
          condition = forLoopParts.condition;
        }
        if (condition != null &&
            _isNonNullGuardCondition(condition, assertedExpr) &&
            _containsNode(current.body, node)) {
          return true;
        }
      }

      // Handle IfElement in collection literals: [if (x != null) x!]
      if (current is IfElement) {
        final Expression condition = current.expression;

        // Check for `if (x != null) x!` pattern in collection
        if (condition is BinaryExpression) {
          final String? checkedExpr = _getNullCheckedExpression(condition);
          if (checkedExpr != null && checkedExpr == assertedExpr) {
            // `if (x != null) x!` - safe in then element
            if (condition.operator.lexeme == '!=' &&
                _containsNode(current.thenElement, node)) {
              return true;
            }
            // `if (x == null) ... else x!` - safe in else element
            final CollectionElement? elseElement = current.elseElement;
            if (condition.operator.lexeme == '==' &&
                elseElement != null &&
                _containsNode(elseElement, node)) {
              return true;
            }
          }
        }

        // Check for truthy/falsy null-check extension methods in collection
        final String? methodName = _getExtensionMethodName(condition);
        if (methodName != null) {
          final String? target = _getExtensionMethodTarget(condition);
          if (target == assertedExpr) {
            // Truthy check: `[if (x.isNotEmpty) x!]` - safe in then element
            if (_truthyNullCheckNames.contains(methodName) &&
                _containsNode(current.thenElement, node)) {
              return true;
            }
            // Falsy check: `[if (x.isEmpty) fallback else x!]` - safe in else
            final CollectionElement? elseElement = current.elseElement;
            if (_falsyNullCheckNames.contains(methodName) &&
                elseElement != null &&
                _containsNode(elseElement, node)) {
              return true;
            }
          }
        }
      }

      current = current.parent;
    }
    return false;
  }

  /// Gets the base expression string (for comparison).
  /// For `widget.callback`, returns `widget.callback`.
  /// For `list?.first`, returns `list`.
  String _getBaseExpression(Expression expr) {
    // Remove any trailing ?. chains for comparison
    final String source = expr.toSource();
    // Normalize by removing trailing ?
    return source.replaceAll('?', '');
  }

  /// Extracts the expression being null-checked from a binary expression.
  /// Returns null if not a null check pattern.
  String? _getNullCheckedExpression(BinaryExpression expr) {
    final String op = expr.operator.lexeme;
    if (op != '==' && op != '!=') return null;

    final Expression left = expr.leftOperand;
    final Expression right = expr.rightOperand;

    if (right is NullLiteral) {
      return _getBaseExpression(left);
    }
    if (left is NullLiteral) {
      return _getBaseExpression(right);
    }
    return null;
  }

  /// Checks if condition uses null-propagating access on the asserted expression.
  ///
  /// Safe patterns:
  /// - `if (x?.length == 1) { x!.first }` - if x is null, condition is false
  /// - `if (x!.length == 1) { x!.first }` - if we got here, x! succeeded
  /// - `if (x?.prop != null) { x!.prop }` - explicit non-null comparison
  ///
  /// The key insight: if `x?.something == nonNullValue` is true, x cannot be null.
  /// Similarly, if `x!.something` didn't throw, x was not null.
  bool _isNullPropagatingGuard(
    BinaryExpression condition,
    String assertedExpr,
  ) {
    final Expression left = condition.leftOperand;
    final Expression right = condition.rightOperand;
    final String op = condition.operator.lexeme;

    // We need: left uses x?. or x!., and right is non-null, and op is == or !=
    // For ==: if comparing to non-null value, x must be non-null for it to be true
    // For !=: if comparing to null and result is true, x is non-null

    // Check if left operand starts with our expression using ?. or !.
    final String? guardedExpr = _extractNullAwareTarget(left);
    if (guardedExpr == null || guardedExpr != assertedExpr) {
      return false;
    }

    // For `x?.prop == nonNullValue` - if true, x is not null
    if (op == '==' && right is! NullLiteral) {
      return true;
    }

    // For `x?.prop != null` - if true, x is not null
    if (op == '!=' && right is NullLiteral) {
      return true;
    }

    // For numeric comparisons like `x?.length > 0`
    if ((op == '>' || op == '>=' || op == '<' || op == '<=') &&
        right is IntegerLiteral) {
      return true;
    }

    return false;
  }

  /// Extracts the base expression from a null-aware or force-unwrap chain.
  ///
  /// For `widget.items?.length`, returns `widget.items`
  /// For `widget.items!.length`, returns `widget.items`
  /// For `x?.foo?.bar`, returns `x`
  String? _extractNullAwareTarget(Expression expr) {
    if (expr is PropertyAccess) {
      // e.g., widget.items?.length or widget.items!.length
      final Expression? target = expr.target;
      if (target == null) return null;

      // Check if this is a null-aware or force-unwrap access
      if (expr.operator.type == TokenType.QUESTION_PERIOD) {
        // x?.prop - return the target
        return _getBaseExpression(target);
      }
      // Regular property access - check if target is null-aware
      if (target is PostfixExpression && target.operator.lexeme == '!') {
        // x!.prop - return x
        return _getBaseExpression(target.operand);
      }
      // Recurse to find nested null-aware access
      return _extractNullAwareTarget(target);
    }

    if (expr is MethodInvocation) {
      // e.g., widget.items?.map(...)
      final Expression? target = expr.target;
      if (target == null) return null;

      if (expr.operator?.type == TokenType.QUESTION_PERIOD) {
        return _getBaseExpression(target);
      }
      if (target is PostfixExpression && target.operator.lexeme == '!') {
        return _getBaseExpression(target.operand);
      }
      return _extractNullAwareTarget(target);
    }

    if (expr is IndexExpression) {
      // e.g., x?[0]
      final Expression? target = expr.target;
      if (target == null) return null;

      if (expr.question != null) {
        return _getBaseExpression(target);
      }
      if (target is PostfixExpression && target.operator.lexeme == '!') {
        return _getBaseExpression(target.operand);
      }
      return _extractNullAwareTarget(target);
    }

    if (expr is PrefixedIdentifier) {
      // e.g., widget.items (simple property access, no ?.)
      // This doesn't have null-aware operator, but we might have
      // cases like `items!.length` where items is a simple identifier
      return null;
    }

    return null;
  }

  /// Checks if an AST node contains another node by traversing the tree.
  bool _containsNode(AstNode container, AstNode target) {
    if (container == target) return true;
    final _NodeContainsFinder finder = _NodeContainsFinder(target);
    container.visitChildren(finder);
    return finder.wasFound;
  }

  /// Checks if the node is in the then-branch of an if statement.
  bool _isInThenBranch(IfStatement ifStmt, AstNode node) {
    return _containsNode(ifStmt.thenStatement, node);
  }

  /// Checks if the node is in the else-branch of an if statement.
  bool _isInElseBranch(IfStatement ifStmt, AstNode node) {
    final Statement? elseStmt = ifStmt.elseStatement;
    if (elseStmt == null) return false;
    return _containsNode(elseStmt, node);
  }

  /// Extracts the extension method/property name from a condition expression.
  /// Returns the method/property name for MethodInvocation, PrefixedIdentifier,
  /// or PropertyAccess.
  String? _getExtensionMethodName(Expression condition) {
    if (condition is MethodInvocation) {
      return condition.methodName.name;
    }
    if (condition is PrefixedIdentifier) {
      return condition.identifier.name;
    }
    if (condition is PropertyAccess) {
      return condition.propertyName.name;
    }
    return null;
  }

  /// Extracts the target expression from an extension method call.
  /// Returns the base expression string that the method is called on.
  String? _getExtensionMethodTarget(Expression condition) {
    if (condition is MethodInvocation) {
      final Expression? target = condition.target;
      if (target == null) return null;
      return _getBaseExpression(target);
    }
    if (condition is PrefixedIdentifier) {
      return _getBaseExpression(condition.prefix);
    }
    if (condition is PropertyAccess) {
      final Expression? target = condition.target;
      if (target == null) return null;
      return _getBaseExpression(target);
    }
    return null;
  }

  /// Checks if the node comes after an early return in the if statement.
  /// Uses [endsWithEarlyExit] from the shared early_exit_guard_utils.
  bool _isAfterEarlyReturn(IfStatement ifStmt, AstNode node) {
    // The then-branch must end with an exit (return/throw)
    if (!endsWithEarlyExit(ifStmt.thenStatement)) return false;

    // The node should NOT be in the then branch
    return !_containsNode(ifStmt.thenStatement, node);
  }

  /// Recursively checks if a compound && condition contains a non-null check
  /// for the given expression.
  ///
  /// Handles: `if (a && x != null) { x! }` or `if (a && b && x != null) { x! }`
  bool _containsNonNullCheckFor(Expression condition, String assertedExpr) {
    if (condition is BinaryExpression) {
      final String op = condition.operator.lexeme;

      // Direct non-null check: `x != null`
      if (op == '!=') {
        final String? checkedExpr = _getNullCheckedExpression(condition);
        if (checkedExpr == assertedExpr) {
          return true;
        }
      }

      // Recurse into && operands
      if (op == '&&') {
        return _containsNonNullCheckFor(condition.leftOperand, assertedExpr) ||
            _containsNonNullCheckFor(condition.rightOperand, assertedExpr);
      }
    }

    // Check for truthy extension methods: `x.isNotEmpty && ...`
    final String? methodName = _getExtensionMethodName(condition);
    if (methodName != null && _truthyNullCheckNames.contains(methodName)) {
      final String? target = _getExtensionMethodTarget(condition);
      if (target == assertedExpr) {
        return true;
      }
    }

    return false;
  }

  /// Recursively checks if a compound || condition contains a null check
  /// for the given expression.
  ///
  /// Handles: `if (a || x == null) return; x!` or `if (a || b || x == null) return; x!`
  bool _containsNullCheckFor(Expression condition, String assertedExpr) {
    if (condition is BinaryExpression) {
      final String op = condition.operator.lexeme;

      // Direct null check: `x == null`
      if (op == '==') {
        final String? checkedExpr = _getNullCheckedExpression(condition);
        if (checkedExpr == assertedExpr) {
          return true;
        }
      }

      // Recurse into || operands
      if (op == '||') {
        return _containsNullCheckFor(condition.leftOperand, assertedExpr) ||
            _containsNullCheckFor(condition.rightOperand, assertedExpr);
      }
    }

    // Check for negated truthy check: `!x.isNotEmpty` (equivalent to x.isEmpty)
    if (condition is PrefixExpression && condition.operator.lexeme == '!') {
      final Expression inner = condition.operand;
      final String? methodName = _getExtensionMethodName(inner);
      if (methodName != null && _truthyNullCheckNames.contains(methodName)) {
        final String? target = _getExtensionMethodTarget(inner);
        if (target == assertedExpr) {
          return true;
        }
      }
    }

    // Check for falsy extension methods: `x.isEmpty || ...`
    final String? methodName = _getExtensionMethodName(condition);
    if (methodName != null && _falsyNullCheckNames.contains(methodName)) {
      final String? target = _getExtensionMethodTarget(condition);
      if (target == assertedExpr) {
        return true;
      }
    }

    return false;
  }

  /// Checks if condition is a non-null guard for the given expression.
  ///
  /// Returns true for:
  /// - `x != null`
  /// - `x.isNotEmpty`
  /// - `a && x != null`
  bool _isNonNullGuardCondition(Expression condition, String assertedExpr) {
    if (condition is BinaryExpression) {
      final String op = condition.operator.lexeme;

      // Direct non-null check
      if (op == '!=') {
        final String? checkedExpr = _getNullCheckedExpression(condition);
        if (checkedExpr == assertedExpr) {
          return true;
        }
      }

      // Compound condition
      if (op == '&&') {
        return _containsNonNullCheckFor(condition, assertedExpr);
      }
    }

    // Truthy extension methods
    final String? methodName = _getExtensionMethodName(condition);
    if (methodName != null && _truthyNullCheckNames.contains(methodName)) {
      final String? target = _getExtensionMethodTarget(condition);
      if (target == assertedExpr) {
        return true;
      }
    }

    return false;
  }

  /// Checks for Flutter async builder patterns where a property check guards
  /// a related nullable property.
  ///
  /// Patterns:
  /// - `if (snapshot.hasData) { snapshot.data! }` - hasData implies data != null
  /// - `if (snapshot.hasError) { snapshot.error! }` - hasError implies error != null
  /// - `if (!snapshot.hasData) return; snapshot.data!` - negated early return
  /// - `if (!snapshot.hasData || snapshot.data == null) return; snapshot.data!`
  bool _isFlutterAsyncGuard(
    Expression condition,
    String assertedExpr,
    IfStatement ifStmt,
    AstNode node,
  ) {
    // Map of "hasX" properties to their corresponding nullable properties
    const Map<String, String> hasPropertyMap = <String, String>{
      'hasData': 'data',
      'hasError': 'error',
      'hasValue': 'value',
    };

    // Extract the property being asserted (e.g., "data" from "snapshot.data")
    final int lastDot = assertedExpr.lastIndexOf('.');
    if (lastDot == -1) return false;

    final String targetBase = assertedExpr.substring(0, lastDot);
    final String assertedProp = assertedExpr.substring(lastDot + 1);

    // Find which "has" property would guard this
    String? guardProperty;
    for (final MapEntry<String, String> entry in hasPropertyMap.entries) {
      if (entry.value == assertedProp) {
        guardProperty = entry.key;
        break;
      }
    }
    if (guardProperty == null) return false;

    // Check for `if (snapshot.hasData) { snapshot.data! }`
    final String? methodName = _getExtensionMethodName(condition);
    final String? condTarget = _getExtensionMethodTarget(condition);

    if (methodName == guardProperty && condTarget == targetBase) {
      if (_isInThenBranch(ifStmt, node)) {
        return true;
      }
    }

    // Check for negated pattern: `if (!snapshot.hasData) return; snapshot.data!`
    if (condition is PrefixExpression && condition.operator.lexeme == '!') {
      final Expression inner = condition.operand;
      final String? innerMethod = _getExtensionMethodName(inner);
      final String? innerTarget = _getExtensionMethodTarget(inner);

      if (innerMethod == guardProperty && innerTarget == targetBase) {
        if (_isAfterEarlyReturn(ifStmt, node)) {
          return true;
        }
      }
    }

    // Check for compound || with negated hasData and explicit null check:
    // `if (!snapshot.hasData || snapshot.data == null) return;`
    if (condition is BinaryExpression && condition.operator.lexeme == '||') {
      // Check if either operand guards the property
      if (_containsNullCheckFor(condition, assertedExpr) &&
          _isAfterEarlyReturn(ifStmt, node)) {
        return true;
      }

      // Also check for negated hasData in the || chain
      if (_containsNegatedHasCheck(condition, targetBase, guardProperty) &&
          _isAfterEarlyReturn(ifStmt, node)) {
        return true;
      }
    }

    return false;
  }

  /// Checks if an || chain contains a negated "has" property check.
  ///
  /// E.g., `!snapshot.hasData` in `!snapshot.hasData || snapshot.data == null`
  bool _containsNegatedHasCheck(
    Expression condition,
    String targetBase,
    String guardProperty,
  ) {
    if (condition is PrefixExpression && condition.operator.lexeme == '!') {
      final Expression inner = condition.operand;
      final String? innerMethod = _getExtensionMethodName(inner);
      final String? innerTarget = _getExtensionMethodTarget(inner);

      if (innerMethod == guardProperty && innerTarget == targetBase) {
        return true;
      }
    }

    if (condition is BinaryExpression && condition.operator.lexeme == '||') {
      return _containsNegatedHasCheck(
            condition.leftOperand,
            targetBase,
            guardProperty,
          ) ||
          _containsNegatedHasCheck(
            condition.rightOperand,
            targetBase,
            guardProperty,
          );
    }

    return false;
  }

  /// Checks if the null assertion is safe due to short-circuit evaluation.
  ///
  /// Safe patterns:
  /// - `x == null || x!.length` - if x is null, right side won't execute
  /// - `x.isListNullOrEmpty || x!.length` - same short-circuit logic
  /// - `x != null && x!.length` - if x is null, right side won't execute
  /// - Ternary conditions: `(x == null || x!.length > 0) ? a : b`
  bool _isInShortCircuitSafe(PostfixExpression node) {
    final String assertedExpr = _getBaseExpression(node.operand);

    // Walk up to find enclosing binary expression with || or &&
    AstNode? current = node.parent;
    while (current != null) {
      if (current is BinaryExpression) {
        final String op = current.operator.lexeme;

        if (op == '||') {
          // For ||, check if left side is a null check and node is on right
          if (_isNullCheckOnLeft(current.leftOperand, assertedExpr) &&
              _containsNode(current.rightOperand, node)) {
            return true;
          }
        } else if (op == '&&') {
          // For &&, check if left side is a non-null check and node is on right
          if (_isNonNullCheckOnLeft(current.leftOperand, assertedExpr) &&
              _containsNode(current.rightOperand, node)) {
            return true;
          }
        }
      }
      current = current.parent;
    }
    return false;
  }

  /// Checks if the expression is a null check for the given variable.
  /// Returns true for: `x == null`, `x.isListNullOrEmpty`, `x.isNullOrEmpty`
  bool _isNullCheckOnLeft(Expression expr, String assertedExpr) {
    // Direct null check: `x == null`
    if (expr is BinaryExpression && expr.operator.lexeme == '==') {
      if (expr.rightOperand is NullLiteral) {
        return _getBaseExpression(expr.leftOperand) == assertedExpr;
      }
      if (expr.leftOperand is NullLiteral) {
        return _getBaseExpression(expr.rightOperand) == assertedExpr;
      }
    }

    // Extension method check: `x.isListNullOrEmpty`, `x.isNullOrEmpty`
    if (expr is MethodInvocation) {
      final String methodName = expr.methodName.name;
      if (_nullCheckNames.contains(methodName)) {
        final Expression? target = expr.target;
        if (target != null && _getBaseExpression(target) == assertedExpr) {
          return true;
        }
      }
    }

    // Property access: `x.isListNullOrEmpty`
    if (expr is PrefixedIdentifier) {
      final String propertyName = expr.identifier.name;
      if (_nullCheckNames.contains(propertyName)) {
        return _getBaseExpression(expr.prefix) == assertedExpr;
      }
    }

    if (expr is PropertyAccess) {
      final String propertyName = expr.propertyName.name;
      if (_nullCheckNames.contains(propertyName)) {
        final Expression? target = expr.target;
        if (target != null && _getBaseExpression(target) == assertedExpr) {
          return true;
        }
      }
    }

    // Recurse into nested || on the left side
    // e.g., `a == null || b == null || x == null || x!.foo`
    if (expr is BinaryExpression && expr.operator.lexeme == '||') {
      if (_isNullCheckOnLeft(expr.leftOperand, assertedExpr) ||
          _isNullCheckOnLeft(expr.rightOperand, assertedExpr)) {
        return true;
      }
    }

    return false;
  }

  /// Checks if the expression is a non-null check for the given variable.
  /// Returns true for: `x != null`, `x.isNotNullOrEmpty`
  bool _isNonNullCheckOnLeft(Expression expr, String assertedExpr) {
    // Direct non-null check: `x != null`
    if (expr is BinaryExpression && expr.operator.lexeme == '!=') {
      if (expr.rightOperand is NullLiteral) {
        return _getBaseExpression(expr.leftOperand) == assertedExpr;
      }
      if (expr.leftOperand is NullLiteral) {
        return _getBaseExpression(expr.rightOperand) == assertedExpr;
      }
    }

    // Extension method check: `x.isNotNullOrEmpty`
    if (expr is MethodInvocation) {
      final String methodName = expr.methodName.name;
      if (_truthyNullCheckNames.contains(methodName)) {
        final Expression? target = expr.target;
        if (target != null && _getBaseExpression(target) == assertedExpr) {
          return true;
        }
      }
    }

    // Property access: `x.isNotNullOrEmpty`
    if (expr is PrefixedIdentifier) {
      final String propertyName = expr.identifier.name;
      if (_truthyNullCheckNames.contains(propertyName)) {
        return _getBaseExpression(expr.prefix) == assertedExpr;
      }
    }

    if (expr is PropertyAccess) {
      final String propertyName = expr.propertyName.name;
      if (_truthyNullCheckNames.contains(propertyName)) {
        final Expression? target = expr.target;
        if (target != null && _getBaseExpression(target) == assertedExpr) {
          return true;
        }
      }
    }

    // Recurse into nested && on the left side
    if (expr is BinaryExpression && expr.operator.lexeme == '&&') {
      if (_isNonNullCheckOnLeft(expr.leftOperand, assertedExpr) ||
          _isNonNullCheckOnLeft(expr.rightOperand, assertedExpr)) {
        return true;
      }
    }

    return false;
  }
}

/// Quick fix to convert `x!.prop` to `x?.prop` in conditions.
///
/// This is useful when the null assertion is used in a condition that
/// would make the body safe anyway. For example:
/// ```dart
/// // Before:
/// if (widget.items!.length == 1) { widget.items!.first }
///
/// // After applying fix to condition:
/// if (widget.items?.length == 1) { widget.items!.first }
/// ```

/// Helper visitor to find if a target node exists within a container.
class _NodeContainsFinder extends GeneralizingAstVisitor<void> {
  _NodeContainsFinder(this.target);

  final AstNode target;
  bool wasFound = false;

  @override
  void visitNode(AstNode node) {
    if (wasFound) return;
    if (node == target) {
      wasFound = true;
      return;
    }
    super.visitNode(node);
  }
}

/// Warns when a type assertion (is check) is unnecessary.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Redundant `is` checks occur when the type is already known statically.
///
/// Example of **bad** code:
/// ```dart
/// final String x = 'hello';
/// if (x is String) { ... }  // Always true
/// ```
///
/// Example of **good** code:
/// ```dart
/// final Object x = getValue();
/// if (x is String) { ... }  // Useful check
/// ```
class AvoidUnnecessaryTypeAssertionsRule extends SaropaLintRule {
  AvoidUnnecessaryTypeAssertionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.high;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_type_assertions',
    '[avoid_unnecessary_type_assertions] Unnecessary type assertion. '
        'The expression is already known to be of this type. {v2}',
    correctionMessage: 'Remove the redundant type check.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIsExpression((IsExpression node) {
      final DartType? expressionType = node.expression.staticType;
      final DartType? testedType = node.type.type;

      if (expressionType == null || testedType == null) return;

      // If the expression is already a subtype of the tested type,
      // the check is always true (unless negated)
      if (!node.notOperator.toString().contains('!')) {
        // Positive is check - check if types are exactly equal
        // (simplified check without TypeSystem)
        if (expressionType == testedType) {
          reporter.atNode(node);
        }
        // Also check by name for common cases
        final String exprTypeName = expressionType.getDisplayString();
        final String testedTypeName = testedType.getDisplayString();
        if (exprTypeName == testedTypeName &&
            !testedType.isDartCoreObject &&
            testedTypeName != 'dynamic') {
          reporter.atNode(node);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceUnnecessaryTypeAssertionFix(context: context),
  ];
}

/// Warns when a type cast (as) is unnecessary.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// Redundant `as` casts occur when the expression is already of the target type.
///
/// Example of **bad** code:
/// ```dart
/// final String x = 'hello';
/// final y = x as String;  // Unnecessary cast
/// ```
///
/// Example of **good** code:
/// ```dart
/// final Object x = getValue();
/// final y = x as String;  // Necessary cast
/// ```
class AvoidUnnecessaryTypeCastsRule extends SaropaLintRule {
  AvoidUnnecessaryTypeCastsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.high;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unnecessary_type_casts',
    '[avoid_unnecessary_type_casts] Unnecessary type cast. '
        'The expression is already of this type. {v2}',
    correctionMessage: 'Remove the redundant cast.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAsExpression((AsExpression node) {
      final DartType? expressionType = node.expression.staticType;
      final DartType? castType = node.type.type;

      if (expressionType == null || castType == null) return;

      // If the expression type equals the cast type, the cast is redundant
      if (expressionType == castType) {
        reporter.atNode(node);
        return;
      }

      // Also check by display name for common cases
      final String exprTypeName = expressionType.getDisplayString();
      final String castTypeName = castType.getDisplayString();
      if (exprTypeName == castTypeName &&
          !castType.isDartCoreObject &&
          castTypeName != 'dynamic') {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveUnnecessaryTypeCastFix(context: context),
  ];
}

/// Warns when an 'is' type check can never be true.
///
/// Since: v1.7.2 | Updated: v4.13.0 | Rule version: v2
///
/// This catches impossible type assertions where the expression type
/// and tested type have no relationship.
///
/// Example of **bad** code:
/// ```dart
/// int x = 5;
/// if (x is String) { ... }  // Always false
/// ```
///
/// Example of **good** code:
/// ```dart
/// Object x = getValue();
/// if (x is String) { ... }  // Could be true
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidUnrelatedTypeAssertionsRule extends SaropaLintRule {
  AvoidUnrelatedTypeAssertionsRule() : super(code: _code);

  /// Code quality issue. Review when count exceeds 100.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.high;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unrelated_type_assertions',
    '[avoid_unrelated_type_assertions] Type assertion can never be true. '
        'The types are unrelated. {v2}',
    correctionMessage: 'Remove the impossible type check or fix the types.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIsExpression((IsExpression node) {
      final DartType? expressionType = node.expression.staticType;
      final DartType? testedType = node.type.type;

      if (expressionType == null || testedType == null) return;

      // Skip if either is dynamic or Object (always possible)
      if (expressionType.isDartCoreObject || testedType.isDartCoreObject) {
        return;
      }
      final String exprStr = expressionType.getDisplayString();
      final String testedStr = testedType.getDisplayString();
      if (exprStr == 'dynamic' || testedStr == 'dynamic') {
        return;
      }

      // Check for unrelated primitive types
      final bool exprIsPrimitive = _isPrimitiveType(exprStr);
      final bool testedIsPrimitive = _isPrimitiveType(testedStr);

      if (exprIsPrimitive && testedIsPrimitive && exprStr != testedStr) {
        // Check for num relationships
        if ((exprStr == 'int' || exprStr == 'double') && testedStr == 'num') {
          return; // int/double is num
        }
        if (exprStr == 'num' && (testedStr == 'int' || testedStr == 'double')) {
          return; // num could be int/double
        }
        reporter.atNode(node);
      }
    });
  }

  bool _isPrimitiveType(String typeName) {
    return const <String>{
      'int',
      'double',
      'num',
      'String',
      'bool',
    }.contains(typeName);
  }
}

/// Flags a type test with `Null` (e.g. `x is Null`, `x is! Null`) as
/// redundant; use `x == null` or `x != null` instead.
///
/// **Bad:**
/// ```dart
/// if (x is Null) {}
/// if (x is! Null) {}
/// ```
///
/// **Good:**
/// ```dart
/// if (x == null) {}
/// if (x != null) {}
/// ```
class TypeCheckWithNullRule extends SaropaLintRule {
  TypeCheckWithNullRule() : super(code: _code);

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
    'type_check_with_null',
    '[type_check_with_null] Prefer "x == null" or "x != null" instead of "x is Null" or "x is! Null".',
    correctionMessage:
        'Replace "x is Null" with "x == null" and "x is! Null" with "x != null".',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIsExpression((IsExpression node) {
      final DartType? testedType = node.type.type;
      if (testedType == null) return;

      final String? typeName = testedType.element?.name;
      final String? libName = testedType.element?.library?.name;
      if (typeName == 'Null' && libName == 'dart.core') {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when using `is` or `is!` with a JS interop type at runtime; JS
/// interop types are not real Dart types at runtime and the check is invalid
/// or unreliable.
///
/// Only runs in projects that use dart:js_interop or package:js.
///
/// **Bad (in JS project):**
/// ```dart
/// if (x is JSAny) {}
/// ```
///
/// **Good:**
/// ```dart
/// if (x is SomeDartClass) {}
/// ```
class InvalidRuntimeCheckWithJsInteropTypesRule extends SaropaLintRule {
  InvalidRuntimeCheckWithJsInteropTypesRule() : super(code: _code);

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
  Set<String>? get requiredPatterns => {'is ', 'is! '};

  static const LintCode _code = LintCode(
    'invalid_runtime_check_with_js_interop_types',
    '[invalid_runtime_check_with_js_interop_types] Using is/is! with a JS interop type at runtime is invalid or unreliable; JS interop types are not real Dart types at runtime.',
    correctionMessage:
        'Remove the check or use a different pattern (e.g. try-catch or explicit tag).',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    final String path = context.filePath;
    final String content = context.fileContent;
    final bool usesJs =
        content.contains('dart:js_interop') ||
        content.contains('package:js') ||
        ProjectContext.hasDependency(path, 'js');
    if (!usesJs) return;

    context.addIsExpression((IsExpression node) {
      final DartType? testedType = node.type.type;
      if (testedType == null) return;

      final String? libName = testedType.element?.library?.name;
      final String lib = libName ?? '';
      if (lib == 'dart.js_interop' ||
          lib == 'package:js' ||
          lib.startsWith('package:js/')) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when `Native.addressOf` (and similar FFI APIs) is called with an
/// argument that is not annotated with `@Native` or is not a known native type.
///
/// Only runs in projects/files that use dart:ffi.
///
/// **Bad (in FFI project):**
/// ```dart
/// class NotNative { }
/// Native.addressOf(notNativeVariable);
/// ```
///
/// **Good:**
/// ```dart
/// @Native()
/// class MyStruct extends Struct { }
/// Native.addressOf(nativeTypedVariable);
/// ```
class ArgumentMustBeNativeRule extends SaropaLintRule {
  ArgumentMustBeNativeRule() : super(code: _code);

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
  Set<String>? get requiredPatterns => {'Native.addressOf', 'dart:ffi'};

  static const LintCode _code = LintCode(
    'argument_must_be_native',
    '[argument_must_be_native] Native.addressOf requires the argument to be annotated with @Native or to be a native type.',
    correctionMessage:
        'Add @Native() (or the correct annotation) to the argument type, or use a proper native struct.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    if (!context.fileContent.contains('dart:ffi') &&
        !context.fileContent.contains('Native.addressOf')) {
      return;
    }

    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'addressOf') return;

      final Expression? target = node.target;
      if (target == null) return;
      final DartType? targetType = target.staticType;
      if (targetType != null) {
        final String? tName = targetType.element?.name;
        final String? tLib = targetType.element?.library?.name;
        if (tName == 'Native' && tLib == 'dart.ffi') {
          // Confirmed dart:ffi Native; continue to check argument.
        } else {
          return;
        }
      } else {
        final String targetStr = target.toSource();
        if (targetStr != 'Native' && !targetStr.endsWith('.Native')) return;
      }

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Argument arg = args.first;
      final DartType? argType = arg.argumentExpression.staticType;
      if (argType == null) return;

      final Element? el = argType.element;
      if (el == null) return;

      final String? libName = el.library?.name;
      if (libName == 'dart.ffi') return;

      final bool hasNativeAnnotation =
          readElementAnnotationsFromMetadata(el.metadata).any((
            ElementAnnotation a,
          ) {
            final String? annName = a.element?.name;
            return annName == 'Native';
          });
      if (hasNativeAnnotation) return;

      reporter.atNode(arg);
    });
  }
}

/// Warns when type names don't follow Dart conventions.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Type names should be UpperCamelCase.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// class my_class { }
/// typedef myCallback = void Function();
/// ```
///
/// #### GOOD:
/// ```dart
/// class MyClass { }
/// typedef MyCallback = void Function();
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class PreferCorrectTypeNameRule extends SaropaLintRule {
  PreferCorrectTypeNameRule() : super(code: _code);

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
    'prefer_correct_type_name',
    '[prefer_correct_type_name] Type name is not UpperCamelCase. Nonstandard type names reduce code readability and break Dart conventions. Quick fix available: Adds a comment to flag for manual review. {v4}',
    correctionMessage:
        'Rename type to use UpperCamelCase. Example: MyType, UserProfile, HttpClient. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    void checkName(Token nameToken) {
      final String name = nameToken.lexeme;
      if (name.isEmpty) return;

      // Skip private types (checked elsewhere)
      if (name.startsWith('_')) {
        final String publicPart = name.substring(1);
        if (publicPart.isNotEmpty && !_isUpperCamelCase(publicPart)) {
          reporter.atToken(nameToken);
        }
        return;
      }

      if (!_isUpperCamelCase(name)) {
        reporter.atToken(nameToken);
      }
    }

    context.addClassDeclaration((ClassDeclaration node) {
      checkName(node.nameToken);
    });

    context.addMixinDeclaration((MixinDeclaration node) {
      checkName(node.name);
    });

    context.addEnumDeclaration((EnumDeclaration node) {
      checkName(node.nameToken);
    });

    context.addExtensionTypeDeclaration((ExtensionTypeDeclaration node) {
      final primaryCtor = node.primaryConstructor;
      checkName(primaryCtor.typeName);
    });

    context.addGenericTypeAlias((GenericTypeAlias node) {
      checkName(node.name);
    });
  }

  bool _isUpperCamelCase(String name) {
    if (name.isEmpty) return false;

    // Must start with uppercase
    if (!name[0].toUpperCase().contains(name[0])) return false;

    // Should not contain underscores (except for private prefix)
    if (name.contains('_')) return false;

    // Should not be all uppercase (that's SCREAMING_CASE)
    if (name == name.toUpperCase() && name.length > 1) return false;

    return true;
  }
}

/// Warns when using bare 'Function' type instead of specific function type.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// The bare 'Function' type is too permissive and loses type information.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// void execute(Function callback) { ... }
/// Function? handler;
/// ```
///
/// #### GOOD:
/// ```dart
/// void execute(void Function() callback) { ... }
/// void Function(String)? handler;
/// ```
class PreferExplicitFunctionTypeRule extends SaropaLintRule {
  PreferExplicitFunctionTypeRule() : super(code: _code);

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
    'prefer_explicit_function_type',
    '[prefer_explicit_function_type] Use explicit function type instead of bare "Function". The bare \'Function\' type is too permissive and loses type information. Using bare \'Function\' type instead of specific function type. {v5}',
    correctionMessage:
        'Specify the function signature (e.g., void Function()). Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addNamedType((NamedType node) {
      final String name = node.name.lexeme;
      if (name == 'Function') {
        // Check if it's the bare Function type (no type arguments)
        if (node.typeArguments == null) {
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Prefer inline function types over typedef for function types.
///
/// **Bad:**
/// ```dart
/// typedef Predicate = bool Function(int);
/// void f(Predicate p) {}
/// ```
///
/// **Good:**
/// ```dart
/// void f(bool Function(int) p) {}
/// ```
class PreferInlineFunctionTypesRule extends SaropaLintRule {
  PreferInlineFunctionTypesRule() : super(code: _code);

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
  String get exampleBad =>
      'typedef Predicate = bool Function(int);\n'
      'void f(Predicate p) {}';

  @override
  String get exampleGood => 'void f(bool Function(int) p) {}';

  static const LintCode _code = LintCode(
    'prefer_inline_function_types',
    '[prefer_inline_function_types] Prefer inline function type over typedef for clarity at use site.',
    correctionMessage:
        'Consider inlining the function type where it is used instead of a typedef.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addGenericTypeAlias((GenericTypeAlias node) {
      final TypeAnnotation type = node.type;
      if (type is! GenericFunctionType) return;
      reporter.atNode(node);
    });
  }
}

/// Prefer explicit return type on function declarations.
///
/// **Bad:**
/// ```dart
/// doSomething() => 1;
/// ```
///
/// **Good:**
/// ```dart
/// int doSomething() => 1;
/// ```
class PreferResultTypeRule extends SaropaLintRule {
  PreferResultTypeRule() : super(code: _code);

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
    'prefer_result_type',
    '[prefer_result_type] Prefer explicit return type on function declarations for clarity.',
    correctionMessage: 'Add an explicit return type to the function.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      if (node.returnType != null) return;
      if (node.name.lexeme == 'main') return;
      reporter.atNode(node);
    });
  }
}

/// Warns when `var` is used instead of explicit type.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// **Stylistic rule (opt-in only).** Conflicts with prefer_var_over_explicit_type. No performance or correctness benefit.
///
/// Explicit types improve code readability and catch type errors earlier.
///
/// Example of **bad** code:
/// ```dart
/// var name = 'John';
/// var count = 42;
/// ```
///
/// Example of **good** code:
/// ```dart
/// String name = 'John';
/// int count = 42;
/// // or use final for immutable values
/// final String name = 'John';
/// ```
class PreferTypeOverVarRule extends SaropaLintRule {
  PreferTypeOverVarRule() : super(code: _code);

  /// Stylistic preference only. Conflicts with prefer_var_over_explicit_type.
  @override
  LintImpact get impact => LintImpact.info;
  @override
  bool get usesTypeResolution => true;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  List<String> get conflictingRules => const <String>[
    'prefer_var_over_explicit_type',
  ];

  @override
  String get exampleBad => "var name = 'John';";

  @override
  String get exampleGood => "String name = 'John';";

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceVarWithTypeFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'prefer_type_over_var',
    '[prefer_type_over_var] Preferring explicit type annotations over var is a style choice. Both produce identical compiled code. Conflicts with prefer_var_over_explicit_type. Enable via the stylistic tier. {v4}',
    correctionMessage:
        'Replace var with the explicit type. '
        'Tip: enable "source.fixAll" in your editor\'s code-actions-on-save to auto-fix these on every save.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclarationList((VariableDeclarationList node) {
      // Check if using var (no type annotation and not final/const)
      if (node.type == null && node.keyword?.lexeme == 'var') {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when an external field or variable has an initializer.
///
/// External declarations have no Dart implementation; an initializer is invalid.
/// Detection: [SaropaContext.addVariableDeclarationList], first token after metadata is
/// `external`, then report any variable in the list that has a non-null
/// initializer (covers top-level and field declarations).
///
/// **Bad:**
/// ```dart
/// external int x = 0;
/// ```
///
/// **Good:**
/// ```dart
/// external int x;
/// int x = 0;
/// ```
class ExternalWithInitializerRule extends SaropaLintRule {
  ExternalWithInitializerRule() : super(code: _code);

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
    'external_with_initializer',
    '[external_with_initializer] An external field or variable must not have an initializer; external declarations have no Dart implementation.',
    correctionMessage: 'Remove the initializer from the external declaration.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclarationList((VariableDeclarationList node) {
      final Token first = node.firstTokenAfterCommentAndMetadata;
      if (first.lexeme != 'external') return;

      for (final VariableDeclaration v in node.variables) {
        if (v.initializer != null) {
          reporter.atNode(v);
        }
      }
    });
  }
}

/// Warns when a method's type parameter shadows the enclosing class's
/// type parameter.
///
/// Since: v5.1.0 | Rule version: v1
///
/// Using the same type parameter name in a method as in the enclosing class
/// creates a new, unrelated type that shadows the class-level one. This
/// causes confusing type mismatches.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// class Box<T> {
///   T? convert<T>(T input) => input; // ← T shadows class T
/// }
/// ```
///
/// #### GOOD:
/// ```dart
/// class Box<T> {
///   R? convert<R>(R input) => input; // ← different name
/// }
/// ```
class AvoidShadowingTypeParametersRule extends SaropaLintRule {
  AvoidShadowingTypeParametersRule() : super(code: _code);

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
  bool get requiresClassDeclaration => true;

  static const LintCode _code = LintCode(
    'avoid_shadowing_type_parameters_class_methods',
    '[avoid_shadowing_type_parameters_class_methods] A method type parameter with the same '
        'name as the enclosing class type parameter creates a new, unrelated '
        'type that shadows the outer one. This causes confusing compile errors '
        'where values of the "same" type T are incompatible. Rename the method '
        'type parameter to avoid the collision. {v1}',
    correctionMessage:
        'Rename the method type parameter to a different letter (e.g., R, U, '
        'S) that does not conflict with the class type parameters.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodDeclaration((MethodDeclaration node) {
      final TypeParameterList? methodTypeParams = node.typeParameters;
      if (methodTypeParams == null) return;

      // Find enclosing class
      final ClassDeclaration? enclosingClass = node
          .thisOrAncestorOfType<ClassDeclaration>();
      if (enclosingClass == null) return;

      final TypeParameterList? classTypeParams =
          enclosingClass.nameTypeParameters;
      if (classTypeParams == null) return;

      // Build set of class type parameter names
      final Set<String> classNames = {
        for (final TypeParameter tp in classTypeParams.typeParameters)
          tp.name.lexeme,
      };

      // Check each method type parameter for shadowing
      for (final TypeParameter methodTp in methodTypeParams.typeParameters) {
        if (classNames.contains(methodTp.name.lexeme)) {
          reporter.atToken(methodTp.name);
        }
      }
    });
  }
}

/// Prefer final for local variables that are never reassigned.
///
/// Flags local variable declarations (var or typed) that are never reassigned
/// anywhere after the declaration within the enclosing block, INCLUDING
/// reassignments buried inside nested `if`/`else`, `for`/`while`/`do-while`,
/// `try`/`catch`/`finally`, `switch` cases, nested `Block`s, and closures
/// passed as arguments. Detection resolves by element identity so an inner
/// scope that shadows the same name does NOT mask a reassignment of the
/// outer variable.
///
/// **Bad:** `var count = items.length;` or `String message = 'Hi';` with no later assignment.
/// **Good:** `final count = items.length;` or `final String message = 'Hi';`
class PreferFinalLocalsRule extends SaropaLintRule {
  PreferFinalLocalsRule() : super(code: _code);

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
    'prefer_final_locals_with_fix',
    '[prefer_final_locals_with_fix] Local variable that is never reassigned should be declared final.',
    correctionMessage: 'Add the final modifier (or replace var with final).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclarationList((VariableDeclarationList node) {
      final parent = node.parent;
      if (parent is! VariableDeclarationStatement) return;
      final stmt = parent;
      if (node.keyword?.lexeme == 'final') return;
      if (node.keyword?.lexeme == 'const') return;

      final block = stmt.parent;
      if (block is! Block) return;

      for (final variable in node.variables) {
        // Skip private-named locals — intent is to leave underscore-prefixed
        // locals alone, matching the pre-existing policy.
        if (variable.name.lexeme.startsWith('_')) continue;

        // Element-based comparison handles shadowing: an inner-scope
        // declaration of the same name resolves to a DIFFERENT element, so
        // its assignments do not mask (or falsely satisfy) the outer check.
        final Element? declaredElement = variable.declaredFragment?.element;
        if (declaredElement == null) continue;

        // Bound the search to positions after the declaration statement so
        // the variable's own initializer — and anything syntactically prior —
        // is excluded. `stmt.end` is one past the trailing `;`.
        final _ReassignmentVisitor visitor = _ReassignmentVisitor(
          declaredElement,
          stmt.end,
        );
        block.accept(visitor);
        if (!visitor.found) {
          reporter.atToken(variable.name);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferFinalLocalsFix(context: context),
  ];
}

/// Detects any write to [target] (assignment or `++`/`--`) at an offset at or
/// after [afterOffset]. A descendant walk — not a sibling-statement scan —
/// because reassignments commonly live inside nested control flow and closures
/// that a shallow walk cannot see.
class _ReassignmentVisitor extends RecursiveAstVisitor<void> {
  _ReassignmentVisitor(this.target, this.afterOffset);

  final Element target;
  final int afterOffset;
  bool found = false;

  // Identity / equality on the resolved element gives shadow-safe matching:
  // an inner `var name = ...` resolves to a different LocalVariableElement,
  // so its writes do not spuriously count as reassignments of the outer.
  bool _matches(Element? element) {
    if (element == null) return false;
    return identical(element, target) || element == target;
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (!found && node.offset >= afterOffset) {
      final Expression lhs = node.leftHandSide;
      if (lhs is SimpleIdentifier && _matches(lhs.element)) {
        found = true;
        return;
      }
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    if (!found && _isIncDec(node.operator.type) && node.offset >= afterOffset) {
      final Expression operand = node.operand;
      if (operand is SimpleIdentifier && _matches(operand.element)) {
        found = true;
        return;
      }
    }
    super.visitPrefixExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    if (!found && _isIncDec(node.operator.type) && node.offset >= afterOffset) {
      final Expression operand = node.operand;
      if (operand is SimpleIdentifier && _matches(operand.element)) {
        found = true;
        return;
      }
    }
    super.visitPostfixExpression(node);
  }

  // Only `++`/`--` mutate; other unary/prefix forms (`!`, `-`, `~`) are reads.
  bool _isIncDec(TokenType t) =>
      t == TokenType.PLUS_PLUS || t == TokenType.MINUS_MINUS;
}

/// Warns when a final variable could be const.
///
/// Since: v6.0.8 | Rule version: v1
///
/// **Bad:**
/// ```dart
/// final pi = 3.14159;
/// final greeting = 'Hello';
/// ```
///
/// **Good:**
/// ```dart
/// const pi = 3.14159;
/// const greeting = 'Hello';
/// ```
class PreferConstDeclarationsRule extends SaropaLintRule {
  PreferConstDeclarationsRule() : super(code: _code);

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
    'prefer_const_declarations_with_fix',
    '[prefer_const_declarations_with_fix] Variable with constant initializer could be declared const for better performance and clarity.',
    correctionMessage: 'Use const instead of final for this declaration.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclarationList((VariableDeclarationList node) {
      if (node.keyword?.lexeme != 'final') return;
      if (node.isLate) return;
      final AstNode? parent = node.parent;
      if (parent is FieldDeclaration && !parent.isStatic) return;

      for (final VariableDeclaration v in node.variables) {
        final Expression? init = v.initializer;
        if (init == null) continue;
        if (!_isConstExpression(init)) continue;
        reporter.atToken(v.name, _code);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferConstDeclarationsFix(context: context),
  ];

  static bool _isConstExpression(Expression e) {
    if (e is NullLiteral ||
        e is BooleanLiteral ||
        e is IntegerLiteral ||
        e is DoubleLiteral ||
        e is SimpleStringLiteral) {
      return true;
    }
    if (e is InstanceCreationExpression && e.isConst) return true;
    if (e is ListLiteral && e.constKeyword != null) return true;
    if (e is SetOrMapLiteral && e.constKeyword != null) return true;
    return false;
  }
}

// =============================================================================
// invalid_visible_outside_template_annotation
// =============================================================================

/// Warns when `@visibleOutsideTemplate` is used incorrectly.
///
/// Since: v9.10.0 | Rule version: v1
///
/// The `@visibleOutsideTemplate` annotation is specific to AngularDart and
/// should only be applied to concrete instance members of component classes.
/// Applying it to top-level declarations, static members, or non-component
/// classes has no effect and indicates a misunderstanding of the annotation.
///
/// **BAD:**
/// ```dart
/// @visibleOutsideTemplate  // Wrong: top-level function
/// void myHelper() {}
///
/// class NotAComponent {
///   @visibleOutsideTemplate  // Wrong: not a component class
///   void method() {}
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// @Component(selector: 'my-comp')
/// class MyComponent {
///   @visibleOutsideTemplate  // Correct: instance member of a component
///   String get title => _title;
/// }
/// ```
class InvalidVisibleOutsideTemplateAnnotationRule extends SaropaLintRule {
  InvalidVisibleOutsideTemplateAnnotationRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'angular', 'annotations'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'invalid_visible_outside_template_annotation',
    '[invalid_visible_outside_template_annotation] The @visibleOutsideTemplate annotation is used incorrectly. This annotation is specific to AngularDart and should only appear on concrete instance members of @Component classes. Applying it elsewhere has no effect and misleads developers about the member\'s visibility intent. {v1}',
    correctionMessage:
        'Remove @visibleOutsideTemplate or move it to an instance member of a @Component class.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addAnnotation((Annotation node) {
      if (node.name.name != 'visibleOutsideTemplate') return;

      final parent = node.parent;

      // Top-level declarations — always invalid
      if (parent is FunctionDeclaration ||
          parent is TopLevelVariableDeclaration ||
          parent is ClassDeclaration ||
          parent is EnumDeclaration ||
          parent is MixinDeclaration ||
          parent is ExtensionDeclaration ||
          parent is ExtensionTypeDeclaration) {
        reporter.atNode(node);
        return;
      }

      // Constructors — annotation has no effect on constructors
      if (parent is ConstructorDeclaration) {
        reporter.atNode(node);
        return;
      }

      // Instance members — only valid inside @Component classes
      if (parent is MethodDeclaration || parent is FieldDeclaration) {
        // Check if static — annotation only applies to instance members
        if (parent is MethodDeclaration && parent.isStatic) {
          reporter.atNode(node);
          return;
        }
        if (parent is FieldDeclaration && parent.isStatic) {
          reporter.atNode(node);
          return;
        }

        // Check enclosing class for @Component annotation
        final classDecl = parent.thisOrAncestorOfType<ClassDeclaration>();
        if (classDecl == null || !_hasComponentAnnotation(classDecl)) {
          reporter.atNode(node);
        }
      }
    });
  }

  bool _hasComponentAnnotation(ClassDeclaration classDecl) {
    for (final annotation in classDecl.metadata) {
      if (annotation.name.name == 'Component') return true;
    }
    return false;
  }
}

// -----------------------------------------------------------------------------
// Record types & extension overrides — compile-time shape (plan batch 21–30).
//
// These rules use [addRecordLiteral], [addRecordTypeAnnotation], and
// [addExtensionOverride] only; they do not scan raw source strings for names.
// -----------------------------------------------------------------------------

// =============================================================================
// duplicate_field_name (records)
// =============================================================================

/// Record literal or record type annotation uses the same field name twice.
///
/// **Bad:**
/// ```dart
/// typedef T = ({int a, String a});
/// final x = (a: 1, a: 2);
/// ```
class DuplicateRecordFieldNameRule extends SaropaLintRule {
  DuplicateRecordFieldNameRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'duplicate_field_name',
    '[duplicate_field_name] Record literal or record type declares the same field name more than once. Duplicate record fields are invalid Dart. {v1}',
    correctionMessage:
        'Remove or rename duplicate field names so each name is unique within the record.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    void reportDuplicates(List<(Token nameTok, AstNode reportNode)> fields) {
      final Map<String, List<(Token, AstNode)>> byName =
          <String, List<(Token, AstNode)>>{};
      for (final (Token t, AstNode n) in fields) {
        final String lex = t.lexeme;
        byName.putIfAbsent(lex, () => <(Token, AstNode)>[]).add((t, n));
      }
      for (final List<(Token, AstNode)> group in byName.values) {
        if (group.length <= 1) continue;
        for (final (_, AstNode n) in group) {
          // Record literal fields: report the label only, not `a: value`.
          if (n is RecordLiteralNamedField) {
            reporter.atToken(n.name, code);
          } else {
            reporter.atNode(n, code);
          }
        }
      }
    }

    context.addRecordLiteral((RecordLiteral node) {
      final List<(Token, AstNode)> fields = <(Token, AstNode)>[];
      for (final RecordLiteralField e in node.fields) {
        if (e is RecordLiteralNamedField) {
          fields.add((e.name, e));
        }
      }
      reportDuplicates(fields);
    });

    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      final List<(Token, AstNode)> fields = <(Token, AstNode)>[];
      for (final RecordTypeAnnotationField p in node.positionalFields) {
        final Token? n = p.name;
        if (n != null) fields.add((n, p));
      }
      final RecordTypeAnnotationNamedFields? named = node.namedFields;
      if (named != null) {
        for (final RecordTypeAnnotationNamedField f in named.fields) {
          fields.add((f.name, f));
        }
      }
      reportDuplicates(fields);
    });
  }
}

// =============================================================================
// invalid_field_name (records)
// =============================================================================

/// Record field label uses a reserved keyword (invalid identifier for the label).
///
/// **Note:** Most invalid labels are rejected by the parser before a record
/// AST is built; this rule covers recovered or keyword-typed identifier tokens.
class InvalidRecordFieldNameRule extends SaropaLintRule {
  InvalidRecordFieldNameRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.low;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'invalid_field_name',
    '[invalid_field_name] Record field name is not a valid Dart identifier (for example a reserved keyword). {v1}',
    correctionMessage: 'Rename the field to a valid Dart identifier.',
    severity: DiagnosticSeverity.ERROR,
  );

  /// True only for RESERVED words (`if`, `class`, `null`, ...).
  ///
  /// WHY: the previous check was `t.type is Keyword`, which is also true for
  /// built-in and contextual keywords such as `when`, `on`, `show`, `async`.
  /// Those are legal record field names (e.g. `({DateTime when, bool isMoved})`
  /// dictated by a called API), so flagging them was a false positive.
  static bool isReservedKeywordToken(Token t) =>
      t.keyword?.isReservedWord ?? false;

  static bool _tokenIsReservedKeyword(Token t) => isReservedKeywordToken(t);

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addRecordLiteral((RecordLiteral node) {
      for (final RecordLiteralField e in node.fields) {
        if (e is! RecordLiteralNamedField) continue;
        if (_tokenIsReservedKeyword(e.name)) {
          reporter.atToken(e.name, code);
        }
      }
    });

    context.addRecordTypeAnnotation((RecordTypeAnnotation node) {
      for (final RecordTypeAnnotationField p in node.positionalFields) {
        final Token? n = p.name;
        if (n != null && _tokenIsReservedKeyword(n)) {
          reporter.atNode(p, code);
        }
      }
      final RecordTypeAnnotationNamedFields? named = node.namedFields;
      if (named != null) {
        for (final RecordTypeAnnotationNamedField f in named.fields) {
          if (_tokenIsReservedKeyword(f.name)) {
            reporter.atNode(f, code);
          }
        }
      }
    });
  }
}

// =============================================================================
// invalid_extension_argument_count
// =============================================================================

/// Extension override must pass exactly one argument (the extended value).
///
/// **Bad:**
/// ```dart
/// extension E on int { void m() {} }
/// void f() { E().m(); }
/// ```
class InvalidExtensionArgumentCountRule extends SaropaLintRule {
  InvalidExtensionArgumentCountRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'invalid_extension_argument_count',
    '[invalid_extension_argument_count] An extension override must supply exactly one argument: the receiver value for the extension. The Dart analyzer reports the same issue natively; this rule aligns messaging within saropa_lints. {v1}',
    correctionMessage:
        'Pass exactly one expression to the extension override (the object being extended).',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExtensionOverride((ExtensionOverride node) {
      final int n = node.argumentList.arguments.length;
      if (n != 1) {
        reporter.atNode(node.argumentList, code);
      }
    });
  }
}

// =============================================================================
// subtype_of_disallowed_type
// =============================================================================

/// Class, mixin, or enum must not extend / implement / mix in disallowed types.
///
/// Since: v10.0.3 | Rule version: v1
///
/// **BAD:**
/// ```dart
/// class C extends int {}
/// ```
///
/// **GOOD:**
/// ```dart
/// class C extends Object {}
/// ```
class SubtypeOfDisallowedTypeRule extends SaropaLintRule {
  SubtypeOfDisallowedTypeRule() : super(code: _code);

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

  static const LintCode _code = LintCode(
    'subtype_of_disallowed_type',
    '[subtype_of_disallowed_type] This type cannot be extended, implemented, or used as a mixin constraint (e.g. bool, int, String, Null). Use a valid superclass or interface. {v1}',
    correctionMessage:
        'Replace the disallowed type with a proper class, mixin, or enum supertype.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    void checkNamedType(NamedType? typeNode) {
      if (typeNode == null) return;
      final DartType? t = typeNode.type;
      if (t == null) return;
      if (_isDisallowedPrimitiveOrNull(t)) {
        reporter.atNode(typeNode, code);
      }
    }

    void checkTypes(NodeList<NamedType> types) {
      for (final NamedType n in types) {
        checkNamedType(n);
      }
    }

    context.addClassDeclaration((ClassDeclaration node) {
      checkNamedType(node.extendsClause?.superclass);
      final ImplementsClause? impl = node.implementsClause;
      if (impl != null) checkTypes(impl.interfaces);
      final WithClause? withClause = node.withClause;
      if (withClause != null) checkTypes(withClause.mixinTypes);
    });

    context.addMixinDeclaration((MixinDeclaration node) {
      final MixinOnClause? on = node.onClause;
      if (on != null) checkTypes(on.superclassConstraints);
      final ImplementsClause? impl = node.implementsClause;
      if (impl != null) checkTypes(impl.interfaces);
    });

    context.addEnumDeclaration((EnumDeclaration node) {
      final ImplementsClause? impl = node.implementsClause;
      if (impl != null) checkTypes(impl.interfaces);
    });
  }

  static bool _isDisallowedPrimitiveOrNull(DartType type) {
    if (type is VoidType) return true;
    return type.isDartCoreBool ||
        type.isDartCoreInt ||
        type.isDartCoreDouble ||
        type.isDartCoreNum ||
        type.isDartCoreString ||
        type.isDartCoreNull;
  }
}

// =============================================================================
// abi_specific_integer_invalid
// =============================================================================

/// `dart:ffi` [AbiSpecificInteger] subclass must follow SDK layout rules.
///
/// Since: v10.0.3 | Rule version: v1
///
/// Requires a single `const` constructor, no other members, no type
/// parameters, and an `@AbiSpecificIntegerMapping` annotation (mirrors
/// analyzer `abi_specific_integer_invalid` cases we can detect syntactically).
///
/// **BAD:**
/// ```dart
/// import 'dart:ffi';
/// @AbiSpecificIntegerMapping({Abi.macosX64: Int8()})
/// class Bad extends AbiSpecificInteger {
///   Bad();
/// }
/// ```
class AbiSpecificIntegerInvalidRule extends SaropaLintRule {
  AbiSpecificIntegerInvalidRule() : super(code: _code);

  @override
  Set<String>? get requiredPatterns => const {'AbiSpecificInteger'};

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'native', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;
  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'abi_specific_integer_invalid',
    '[abi_specific_integer_invalid] A class extending AbiSpecificInteger must be final, have no type parameters, declare exactly one const constructor, no other members, and an AbiSpecificIntegerMapping annotation. {v1}',
    correctionMessage:
        'Follow the dart:ffi AbiSpecificInteger requirements (see Dart diagnostic docs).',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final NamedType? supertype = node.extendsClause?.superclass;
      if (supertype == null) return;
      final Element? rawSuper = supertype.element;
      if (rawSuper is! InterfaceElement) return;
      if (rawSuper.name != 'AbiSpecificInteger' ||
          rawSuper.library.uri.toString() != 'dart:ffi') {
        return;
      }

      final CompilationUnit unit = node.root as CompilationUnit;
      if (!_compilationUnitImportsDartFfi(unit)) return;

      if (node.nameTypeParameters != null) {
        reporter.atToken(node.nameToken, code);
        return;
      }

      bool hasMapping = false;
      for (final Annotation a in node.metadata) {
        if (a.name.name == 'AbiSpecificIntegerMapping') {
          hasMapping = true;
          break;
        }
      }
      if (!hasMapping) {
        reporter.atToken(node.nameToken, code);
        return;
      }

      if (node.finalKeyword == null) {
        reporter.atToken(node.nameToken, code);
        return;
      }

      final List<ConstructorDeclaration> ctors = node.bodyMembers
          .whereType<ConstructorDeclaration>()
          .toList();
      final int otherMembers = node.bodyMembers
          .where((ClassMember m) => m is! ConstructorDeclaration)
          .length;

      if (ctors.length != 1 ||
          ctors.single.constKeyword == null ||
          otherMembers != 0) {
        reporter.atToken(node.nameToken, code);
      }
    });
  }

  static bool _compilationUnitImportsDartFfi(CompilationUnit unit) {
    for (final Directive d in unit.directives) {
      if (d is! ImportDirective) continue;
      final StringLiteral uri = d.uri;
      if (uri is SimpleStringLiteral && uri.value == 'dart:ffi') {
        return true;
      }
    }
    return false;
  }
}

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

/// True when [type] is `Match` or `RegExpMatch` (or a subtype) from
/// dart:core. Checks by element name + library — not display string — to
/// avoid false-matching a user-defined class also named `Match`.
///
/// The `element.library.name == 'dart.core'` idiom is the standard
/// pattern used throughout this codebase (see lines checking for
/// `dart.core` Null, bool, int, etc.) and is stable across Dart SDK
/// versions. `DartType.element` resolves identically regardless of
/// the type's nullability suffix.
///
/// Used by both `AvoidNullableInterpolationRule` (v8) and
/// `AvoidNullAssertionRule` (v5) to recognize match-group accesses.
bool isDartCoreMatchType(DartType type) {
  final Element? element = type.element;
  if (element == null) return false;
  final String? name = element.name;
  if (name != 'Match' && name != 'RegExpMatch') return false;
  return element.library?.name == 'dart.core';
}

/// Counts the number of required (non-optional) capture groups in a
/// regex [pattern]. Returns null if the pattern is too complex to
/// analyze reliably (e.g. contains constructs this parser doesn't
/// handle).
///
/// A capture group is "required" when it is NOT:
/// - Followed by `?` or `*` (zero-or-more / zero-or-one quantifier)
/// - Inside an alternation (`|`) at its nesting level
/// - A non-capturing group `(?:...)`, lookahead `(?=...)` / `(?!...)`,
///   or lookbehind `(?<=...)` / `(?<!...)`
///
/// Group 0 (the full match) is always required on a successful match
/// and is not counted here — callers should treat index 0 as safe
/// unconditionally.
int? countRequiredCaptureGroups(String pattern) {
  // Each capture group is tracked by its 1-based index and whether
  // it's optional. The group stack maps opening parens to their
  // capture group index (or -1 for non-capturing groups).
  final List<bool> groupOptional = <bool>[]; // indexed by groupIndex-1
  // Stack of (captureGroupIndex or -1, hadAlternation) per open paren.
  final List<_OpenGroup> stack = <_OpenGroup>[];
  // Top-level alternation flag — groups at top level with `|` are
  // all optional because only one side matches.
  bool topLevelAlternation = false;

  int i = 0;
  int groupIndex = 0;

  while (i < pattern.length) {
    final String c = pattern[i];

    // Skip escaped characters — they are literal, not metacharacters.
    if (c == r'\') {
      i += 2;
      continue;
    }

    // Skip character classes `[...]` — parens inside are literal.
    if (c == '[') {
      i++;
      // Handle negated class `[^...]`
      if (i < pattern.length && pattern[i] == '^') i++;
      // Handle `]` as first char in class (literal `]`)
      if (i < pattern.length && pattern[i] == ']') i++;
      while (i < pattern.length && pattern[i] != ']') {
        if (pattern[i] == r'\') i++; // skip escaped char in class
        i++;
      }
      i++; // skip closing `]`
      continue;
    }

    if (c == '(') {
      // Check for non-capturing and special groups
      if (i + 1 < pattern.length && pattern[i + 1] == '?') {
        // Non-capturing (?:...), lookahead (?=...), (?!...),
        // lookbehind (?<=...), (?<!...), named (?<name>...), etc.
        i += 2; // skip '(?'
        if (i < pattern.length) {
          if (pattern[i] == ':' || pattern[i] == '=' || pattern[i] == '!') {
            // Non-capturing or lookahead — push with -1
            stack.add(
              _OpenGroup(
                captureIndex: -1,
                childStartIndex: groupOptional.length,
              ),
            );
            i++;
          } else if (pattern[i] == '<') {
            if (i + 1 < pattern.length &&
                (pattern[i + 1] == '=' || pattern[i + 1] == '!')) {
              // Lookbehind — not a capture group
              stack.add(
                _OpenGroup(
                  captureIndex: -1,
                  childStartIndex: groupOptional.length,
                ),
              );
              i += 2;
            } else {
              // Named capture group (?<name>...) — IS a capture group
              groupIndex++;
              groupOptional.add(false);
              stack.add(
                _OpenGroup(
                  captureIndex: groupIndex,
                  childStartIndex: groupOptional.length,
                ),
              );
              // Skip to `>`
              while (i < pattern.length && pattern[i] != '>') {
                i++;
              }
              i++; // skip `>`
            }
          } else {
            // Unknown special group — bail out as too complex
            return null;
          }
        }
        continue;
      }

      // Regular capturing group
      groupIndex++;
      groupOptional.add(false);
      stack.add(
        _OpenGroup(
          captureIndex: groupIndex,
          childStartIndex: groupOptional.length,
        ),
      );
      i++;
      continue;
    }

    if (c == ')') {
      if (stack.isEmpty) {
        // Unbalanced parens — bail out
        return null;
      }
      final _OpenGroup closed = stack.removeLast();

      // Check if this group is followed by `?` or `*` (optional)
      final bool isOptional =
          (i + 1 < pattern.length &&
          (pattern[i + 1] == '?' || pattern[i + 1] == '*'));

      // Mark the group itself as optional only when followed by a
      // zero-match quantifier (`?`/`*`). Internal alternation does NOT
      // make the containing group optional — `(a|b)` always captures
      // whichever side matches. Alternation only makes CHILDREN
      // optional because only one branch executes.
      if (closed.captureIndex > 0 && isOptional) {
        groupOptional[closed.captureIndex - 1] = true;
      }
      // Propagate optionality to all child capture groups nested
      // inside this group when:
      //  - the group is optional (`?`/`*`): children can't match
      //    when the enclosing group doesn't, OR
      //  - the group has alternation: children on the non-matching
      //    side of `|` won't capture.
      if (isOptional || closed.hadAlternation) {
        for (int gi = closed.childStartIndex; gi < groupOptional.length; gi++) {
          groupOptional[gi] = true;
        }
      }
      i++;
      continue;
    }

    // Alternation at current nesting level.
    if (c == '|') {
      if (stack.isNotEmpty) {
        // Mark the innermost open group as having alternation
        stack.last.hadAlternation = true;
      } else {
        // Top-level alternation — all groups become optional
        topLevelAlternation = true;
      }
      i++;
      continue;
    }

    i++;
  }

  // Unbalanced parens — bail out
  if (stack.isNotEmpty) return null;

  // If there's top-level alternation, all groups are optional
  if (topLevelAlternation) {
    return 0;
  }

  // Count required (non-optional) groups
  int requiredCount = 0;
  for (final bool opt in groupOptional) {
    if (!opt) requiredCount++;
  }
  return requiredCount;
}

/// Tracks an open parenthesis during regex pattern parsing.
class _OpenGroup {
  _OpenGroup({required this.captureIndex, required this.childStartIndex});

  /// 1-based capture group index, or -1 for non-capturing groups.
  final int captureIndex;

  /// Index into groupOptional where child capture groups start. Any
  /// group at this index or later was opened inside this group and
  /// should inherit its optionality when this group closes with `?`
  /// or `*`.
  final int childStartIndex;

  /// True when an alternation `|` was seen at this nesting level.
  bool hadAlternation = false;
}
