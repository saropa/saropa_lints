// ignore_for_file: depend_on_referenced_packages, deprecated_member_use, always_specify_types

/// Module overview (comment coverage pass).
/// comment-coverage: module overview (batch).
///
/// Saropa lint rule implementations grouped under `code_quality/`.
///
/// Saropa custom lints: rules register in `lib/src/rules/all_rules.dart`
/// and tiers in `lib/src/tiers.dart` where applicable; see `plans/PLAN_comment_coverage.md`.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

import '../../conditional_import_utils.dart';
import '../../fixes/code_quality/add_late_final_fix.dart';
import '../../fixes/code_quality/move_declaration_closer_fix.dart';
import '../../fixes/code_quality/remove_late_keyword_fix.dart';
import '../../fixes/code_quality/remove_unused_assignment_fix.dart';
import '../../saropa_lint_rule.dart';
import '../../type_annotation_utils.dart';

class AvoidLateFinalReassignmentRule extends SaropaLintRule {
  AvoidLateFinalReassignmentRule() : super(code: _code);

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
    'avoid_late_final_reassignment',
    '[avoid_late_final_reassignment] Late final field has multiple assignment paths, which throws a LateInitializationError at runtime on the second write. The compiler cannot catch this statically, so the crash only surfaces during execution of the specific code path that triggers the duplicate assignment. {v4}',
    correctionMessage:
        'Ensure the late final field is assigned exactly once across all code paths, or convert it to a non-final late field if reassignment is intentional.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration classNode) {
      // Collect late final field names
      final Set<String> lateFinalFields = <String>{};
      for (final ClassMember member in classNode.bodyMembers) {
        if (member is FieldDeclaration) {
          if (member.fields.isLate && member.fields.isFinal) {
            for (final VariableDeclaration field in member.fields.variables) {
              if (field.initializer == null) {
                lateFinalFields.add(field.name.lexeme);
              }
            }
          }
        }
      }

      if (lateFinalFields.isEmpty) return;

      // Track assignments per method
      for (final ClassMember member in classNode.bodyMembers) {
        if (member is MethodDeclaration) {
          final Map<String, int> assignments = <String, int>{};
          member.body.visitChildren(
            _LateFinalAssignmentCounter(
              lateFinalFields,
              assignments,
              reporter,
              _code,
            ),
          );
        }
        if (member is ConstructorDeclaration) {
          final Map<String, int> assignments = <String, int>{};
          member.body.visitChildren(
            _LateFinalAssignmentCounter(
              lateFinalFields,
              assignments,
              reporter,
              _code,
            ),
          );
        }
      }
    });
  }
}

class _LateFinalAssignmentCounter extends RecursiveAstVisitor<void> {
  _LateFinalAssignmentCounter(
    this.lateFinalFields,
    this.assignments,
    this.reporter,
    this.code,
  );

  final Set<String> lateFinalFields;
  final Map<String, int> assignments;
  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression left = node.leftHandSide;
    if (left is SimpleIdentifier && lateFinalFields.contains(left.name)) {
      final int count = assignments[left.name] ?? 0;
      assignments[left.name] = count + 1;
      if (count >= 1) {
        reporter.atNode(node);
      }
    }
    super.visitAssignmentExpression(node);
  }
}

/// Warns when an enum-keyed map literal omits one or more enum constants.
///
/// Rule version: v3
///
/// When a new enum value is later added, an incomplete map silently returns
/// `null` for the missing key instead of failing at compile time, which can
/// surface as an unexpected null or a wrong fallback at runtime.
///
/// Example of **bad** code:
/// ```dart
/// enum Color { red, green, blue }
/// final labels = <Color, String>{
///   Color.red: 'Red',
///   Color.green: 'Green', // Color.blue missing -> labels[Color.blue] == null
/// };
/// ```
///
/// Example of **good** code:
/// ```dart
/// final labels = <Color, String>{
///   Color.red: 'Red',
///   Color.green: 'Green',
///   Color.blue: 'Blue',
/// };
/// ```
///
/// **Exempt:** Maps that include all enum constants (resolved from the
/// actual enum type) are not flagged.
///
/// **Intentionally-sparse tables:** Some maps deliberately omit constants — a
/// lookup table where an absent key is a defined default, consumed only via
/// iteration (`.entries`/`.values`/`.keys`/`.forEach`) or via a null-handled
/// read (`map[k] ?? default`, or a nullable-typed `final v = map[k];
/// if (v != null) ...`). This rule decides purely from the literal's keys and
/// cannot see the read site — which is usually in another file (the literal in
/// a `*_data.dart`, the read in a `*_utils.dart`/view) — so it cannot prove
/// such reads are null-safe and the silent-null harm cannot occur. When the
/// sparseness is intentional and the reads are null-safe, suppress with a
/// `// ignore: avoid_missing_enum_constant_in_map` on the line directly above
/// the declaration plus a one-line reason. The suppression is honored even when
/// the declaration carries a `///` doc comment (see `IgnoreUtils`). See bug
/// `avoid_missing_enum_constant_in_map_false_positive_sparse_null_handled_lookup.md`.
class AvoidMissingEnumConstantInMapRule extends SaropaLintRule {
  AvoidMissingEnumConstantInMapRule() : super(code: _code);

  static const LintCode _code = LintCode(
    'avoid_missing_enum_constant_in_map',
    '[avoid_missing_enum_constant_in_map] Map literal keyed by enum values does not include all enum constants. When a new enum value is added, this map silently returns null for the missing key instead of producing a compile-time error, leading to unexpected null values or fallback behavior at runtime. {v3}',
    correctionMessage:
        'Add entries for all enum constants to the map, or use a switch expression with exhaustiveness checking to ensure every enum value is handled.',
    severity: DiagnosticSeverity.INFO,
  );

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

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      if (!node.isMap) return;
      if (node.elements.isEmpty) return;

      // Resolve the enum type from the first key
      final EnumElement? enumElement = _resolveEnumKeyType(node);
      if (enumElement == null) return;

      // Get all declared enum constants
      final Set<String> allConstants = <String>{};
      for (final FieldElement f in enumElement.fields) {
        if (f.isEnumConstant) {
          final name = f.name;
          if (name != null) allConstants.add(name);
        }
      }

      // Get all used constants from map keys
      final Set<String> usedConstants = <String>{};
      for (final CollectionElement element in node.elements) {
        if (element is MapLiteralEntry) {
          final Expression key = element.key;
          if (key is PrefixedIdentifier) {
            usedConstants.add(key.identifier.name);
          } else if (key is SimpleIdentifier) {
            usedConstants.add(key.name);
          }
        }
      }

      // Only flag if there are actually missing constants
      final Set<String> missing = allConstants.difference(usedConstants);
      if (missing.isEmpty) return;

      // A partial map passed as a named argument alongside a sibling argument
      // that fixes the same enum to a single value is an intentional scoped
      // override, not a dispatch table — e.g. `Dismissible(direction:
      // DismissDirection.up, dismissThresholds: {DismissDirection.up: 0.25})`,
      // where every other direction can never fire so listing it would be dead
      // configuration. The framework supplies defaults for the absent keys, so
      // the silent-null harm the rule guards against cannot occur.
      if (_hasConstrainingEnumSibling(node, enumElement)) return;

      reporter.atNode(node);
    });
  }

  /// True when [mapNode] is a named argument and another named argument in the
  /// same argument list has a value of the same enum type [enumElement] — a
  /// sibling that constrains which constants are reachable (e.g. `direction:`
  /// paired with `dismissThresholds:` on `Dismissible`).
  bool _hasConstrainingEnumSibling(
    SetOrMapLiteral mapNode,
    EnumElement enumElement,
  ) {
    final AstNode? named = mapNode.parent;
    if (named is! NamedArgument) return false;
    final AstNode? argumentList = named.parent;
    if (argumentList is! ArgumentList) return false;

    for (final Argument arg in argumentList.arguments) {
      if (identical(arg, named)) continue;
      if (arg is! NamedArgument) continue;

      final DartType? siblingType = arg.argumentExpression.staticType;
      if (siblingType is InterfaceType &&
          identical(siblingType.element, enumElement)) {
        return true;
      }
    }
    return false;
  }

  /// Resolves the enum element from a map literal's key type.
  EnumElement? _resolveEnumKeyType(SetOrMapLiteral node) {
    for (final CollectionElement element in node.elements) {
      if (element is MapLiteralEntry) {
        final Expression key = element.key;
        final DartType? keyType = key.staticType;
        if (keyType is InterfaceType) {
          final element = keyType.element;
          if (element is EnumElement) return element;
        }
      }
    }
    return null;
  }
}

/// Warns when function parameters are reassigned.
///
/// Since: v4.2.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: avoid_mutating_parameters (deprecated)
///
/// Parameter reassignment changes what the local variable points to, but does
/// NOT affect the caller's variable. This is purely a code clarity issue - it
/// makes it harder to track what a parameter's value is at any point in the
/// function. The original input value is lost for debugging.
///
/// **BAD:**
/// ```dart
/// void process(int value) {
///   value = value * 2;  // Reassigning parameter
/// }
///
/// void count(int n) {
///   n++;  // Postfix reassignment
///   ++n;  // Prefix reassignment
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void process(int value) {
///   final doubled = value * 2;  // Use local variable
/// }
/// ```
///
/// **Alternative:** Use `final` parameters (Dart 2.17+) to get compile-time
/// enforcement:
/// ```dart
/// void process(final int value) {
///   value = value * 2;  // Compile error!
/// }
/// ```
class AvoidParameterReassignmentRule extends SaropaLintRule {
  AvoidParameterReassignmentRule() : super(code: _code);

  /// Style issue - low impact.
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

  @override
  String get exampleBad =>
      'void process(int value) {\n'
      '  value = value * 2;  // reassigning parameter\n'
      '}';

  @override
  String get exampleGood =>
      'void process(int value) {\n'
      '  final doubled = value * 2;  // use local variable\n'
      '}';

  static const LintCode _code = LintCode(
    'avoid_parameter_reassignment',
    '[avoid_parameter_reassignment] Parameter is being reassigned. '
        'This hides the original input value. {v3}',
    correctionMessage:
        'Create a local variable instead of reassigning the parameter.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      final FormalParameterList? params = node.functionExpression.parameters;
      if (params == null) return;

      final Set<String> paramNames = <String>{};
      for (final FormalParameter param in params.parameters) {
        final Token? name = param.name;
        if (name != null) paramNames.add(name.lexeme);
      }

      if (paramNames.isEmpty) return;

      node.functionExpression.body.visitChildren(
        _ParameterReassignmentVisitor(paramNames, reporter, _code),
      );
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      final FormalParameterList? params = node.parameters;
      if (params == null) return;

      final Set<String> paramNames = <String>{};
      for (final FormalParameter param in params.parameters) {
        final Token? name = param.name;
        if (name != null) paramNames.add(name.lexeme);
      }

      if (paramNames.isEmpty) return;

      node.body.visitChildren(
        _ParameterReassignmentVisitor(paramNames, reporter, _code),
      );
    });
  }
}

/// Visitor that detects direct reassignment of parameter variables.
///
/// Checks for: `param = value`, `param++`, `param--`, `++param`, `--param`.
class _ParameterReassignmentVisitor extends RecursiveAstVisitor<void> {
  _ParameterReassignmentVisitor(this.paramNames, this.reporter, this.code);

  final Set<String> paramNames;
  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression left = node.leftHandSide;
    if (left is SimpleIdentifier && paramNames.contains(left.name)) {
      reporter.atNode(node);
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    final Expression operand = node.operand;
    if (operand is SimpleIdentifier && paramNames.contains(operand.name)) {
      reporter.atNode(node);
    }
    super.visitPostfixExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    final TokenType op = node.operator.type;
    if (op == TokenType.PLUS_PLUS || op == TokenType.MINUS_MINUS) {
      final Expression operand = node.operand;
      if (operand is SimpleIdentifier && paramNames.contains(operand.name)) {
        reporter.atNode(node);
      }
    }
    super.visitPrefixExpression(node);
  }
}

/// Warns when function parameters are mutated (object state modified).
///
/// Since: v4.2.0 | Updated: v14.0.5 | Rule version: v3
///
/// Mutating a parameter modifies the caller's object, which is a hidden
/// side effect that can cause bugs. The caller may not expect their data
/// to change. This is different from parameter reassignment (which only
/// affects the local reference).
///
/// Detects:
/// - Collection mutations: `param.add()`, `param.clear()`, `param.sort()`
/// - Field assignments: `param.field = value`
/// - Index assignments: `param[i] = value`
/// - Cascade mutations: `param..add()..remove()`
///
/// **BAD:**
/// ```dart
/// void process(List<String> items) {
///   items.add('new');     // Mutates caller's list
///   items.clear();        // Mutates caller's list
/// }
///
/// void updateUser(User user) {
///   user.name = 'changed';  // Mutates caller's object
/// }
///
/// void modify(Map<String, int> map) {
///   map['key'] = 42;  // Index assignment mutation
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void process(List<String> items) {
///   final newItems = [...items, 'new'];  // Create new list
/// }
///
/// User updateUser(User user) {
///   return user.copyWith(name: 'changed');  // Return new instance
/// }
/// ```
///
/// **Exemptions:** the Flutter render-object override signatures whose entire
/// purpose is to mutate the framework-supplied object are not flagged —
/// `updateRenderObject(BuildContext, RenderObject ro)` (pushing config onto
/// `ro`) and `setupParentData(RenderObject child)` (assigning `child.parentData`).
/// There is no copy alternative; the framework owns the object and requires
/// in-place mutation.
///
/// A `void` or `bool` function/method whose contract is to update the passed
/// object is also exempt: its dartdoc says "in place" or "mutates", or its
/// name starts with a mutator verb (`apply`, `restore`, `rollback`, `inherit`,
/// `carry`, `merge`, `stamp`, `mark`). A neutral name with no such doc, or a
/// function that returns the object, is still flagged.
class AvoidParameterMutationRule extends SaropaLintRule {
  AvoidParameterMutationRule() : super(code: _code);

  /// High impact - can cause bugs in calling code.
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
    'avoid_parameter_mutation',
    '[avoid_parameter_mutation] Parameter object is being mutated. '
        'This modifies the caller\'s data. {v3}',
    correctionMessage:
        'Create a copy of the data instead of mutating the parameter.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _checkFunction(
        node.functionExpression.parameters,
        node.functionExpression.body,
        reporter,
        isVoid: node.returnType?.toSource() == 'void',
        isMutatorContract: _isDocumentedMutator(
          node.name.lexeme,
          node.returnType,
          node.documentationComment,
        ),
      );
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      _checkFunction(
        node.parameters,
        node.body,
        reporter,
        isVoid: node.returnType?.toSource() == 'void',
        isMutatorContract: _isDocumentedMutator(
          node.name.lexeme,
          node.returnType,
          node.documentationComment,
        ),
        exemptParamNames: _renderObjectOverrideMutationTargets(node),
      );
    });
  }

  void _checkFunction(
    FormalParameterList? params,
    FunctionBody body,
    SaropaDiagnosticReporter reporter, {
    Set<String> exemptParamNames = const <String>{},
    bool isVoid = false,
    bool isMutatorContract = false,
  }) {
    if (params == null || isMutatorContract) return;

    // Map each parameter name to its declared type name (syntactic). The
    // declared name lets us recognize mutation-by-design types even under a
    // syntax-only parse (the scan CLI), where staticType is unavailable.
    final Map<String, String?> paramTypeNames = <String, String?>{};
    for (final FormalParameter param in params.parameters) {
      final Token? name = param.name;
      // Skip parameters whose in-place mutation is the framework contract
      // (the render-object the framework hands to updateRenderObject /
      // setupParentData). Dropping them from the map means the visitor never
      // sees them as mutation targets.
      if (name != null && !exemptParamNames.contains(name.lexeme)) {
        // A `void` handler filling a purpose-built `*Draft` / `*Builder` /
        // `*Accumulator` / `*Collector` / `*Buffer` object is the
        // accumulator pattern (same intent as `list.add`).
        if (isVoid && _isAccumulatorTypeName(_declaredTypeName(param))) {
          continue;
        }
        paramTypeNames[name.lexeme] = _declaredTypeName(param);
      }
    }

    if (paramTypeNames.isEmpty) return;

    body.visitChildren(
      _ParameterMutationVisitor(paramTypeNames, reporter, _code),
    );
  }

  /// Returns the names of parameters whose mutation is mandated by a Flutter
  /// render-object override contract, so they must NOT be flagged as
  /// caller-data mutation.
  ///
  /// Two override signatures exist solely to push new configuration onto the
  /// object the framework passes in — there is no copy alternative:
  /// - `RenderObjectWidget.updateRenderObject(BuildContext, RenderObject ro)`
  ///   pushes the widget's new config onto the live render object (the second
  ///   positional parameter).
  /// - `RenderObject.setupParentData(RenderObject child)` assigns the child's
  ///   `parentData` (the sole parameter).
  ///
  /// Detection is syntactic (method name + parameter shape) so it keeps working
  /// under the syntax-only scan CLI where static types are unavailable; the
  /// `BuildContext` first parameter on `updateRenderObject` makes the name match
  /// specific enough that a coincidental same-named method is not exempted.
  static Set<String> _renderObjectOverrideMutationTargets(
    MethodDeclaration node,
  ) {
    final FormalParameterList? params = node.parameters;
    if (params == null) return const <String>{};
    final List<FormalParameter> list = params.parameters;
    final String methodName = node.name.lexeme;

    // updateRenderObject(BuildContext context, RenderObject renderObject):
    // exempt the second parameter (the render object receiving new config).
    if (methodName == 'updateRenderObject' &&
        list.length == 2 &&
        _declaredTypeName(list.first) == 'BuildContext') {
      final Token? second = list[1].name;
      if (second != null) return <String>{second.lexeme};
    }

    // setupParentData(RenderObject child): exempt the sole parameter (its
    // parentData assignment is the documented contract).
    if (methodName == 'setupParentData' && list.length == 1) {
      final Token? only = list.first.name;
      if (only != null) return <String>{only.lexeme};
    }

    return const <String>{};
  }

  static final RegExp _mutatorVerbName = RegExp(
    r'^_*(apply|restore|rollback|inherit|carry|merge|stamp|mark)($|[A-Z0-9_])',
  );

  /// True when a `void`/`bool` function states in-place update as its
  /// contract: dartdoc mentioning "in place" / "mutates", or a mutator-verb
  /// name. Callers read the mutated object afterward, so a copy is not an
  /// alternative. Non-void/bool returns (e.g. returning the object) stay linted.
  static bool _isDocumentedMutator(
    String name,
    TypeAnnotation? returnType,
    Comment? doc,
  ) {
    final String? ret = returnType?.toSource();
    if (ret != 'void' && ret != 'bool') return false;
    if (_mutatorVerbName.hasMatch(name)) return true;
    if (doc == null) return false;
    final String text = doc.tokens.map((Token t) => t.lexeme).join(' ');
    return RegExp(
      r'\bin[- ]place\b|\bmutates\b',
      caseSensitive: false,
    ).hasMatch(text);
  }

  static bool _isAccumulatorTypeName(String? type) =>
      type != null &&
      RegExp(r'(Draft|Builder|Accumulator|Collector|Buffer)$').hasMatch(type);

  /// Returns the simple name of a parameter's declared type, or null when it
  /// has no explicit annotation. Unwraps optional/default parameters.
  static String? _declaredTypeName(FormalParameter param) {
    if (param is RegularFormalParameter && param.functionTypedSuffix == null) {
      final TypeAnnotation? type = param.type;
      if (type is NamedType) return type.name.lexeme;
    }
    return null;
  }
}

/// Visitor that detects mutations of parameter objects.
///
/// Checks for field assignments and cascade field assignments. Index assignment
/// (`param[i] = x`) is flagged only on non-collection parameters; index
/// assignment into a List / typed-data / Map parameter is the fill-buffer /
/// output pattern and is exempt. Collection method calls (add, addAll, etc.) are
/// intentionally skipped — they represent the standard accumulator/output
/// pattern in Dart.
class _ParameterMutationVisitor extends RecursiveAstVisitor<void> {
  _ParameterMutationVisitor(this.paramTypeNames, this.reporter, this.code);

  /// Parameter name -> declared type name (null when unannotated).
  final Map<String, String?> paramTypeNames;
  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Skip collection mutation methods on direct parameters — these are the
    // standard accumulator/output pattern (e.g., results.add(item),
    // visited.add(node)). Only field assignments are flagged.
    super.visitMethodInvocation(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression left = node.leftHandSide;

    // Check for param.field = value pattern
    if (left is PrefixedIdentifier) {
      final SimpleIdentifier prefix = left.prefix;
      if (_isMutableParameter(prefix.name, prefix.staticType)) {
        reporter.atNode(node);
      }
    }

    // param[index] = value. Index assignment into a List / typed-data / Map
    // parameter is the fill-buffer/output pattern — the caller allocates a
    // buffer (e.g. List.filled) and passes it in solely to be populated, so
    // there is no shared caller state to corrupt. That is the same intent as the
    // .add/.addAll method exemption above, so it must be treated symmetrically
    // and NOT flagged. Index assignment through a non-collection parameter (a
    // custom DTO with operator[]=) is still real caller mutation, so it stays
    // flagged.
    if (left is IndexExpression) {
      final Expression? target = left.target;
      if (target is SimpleIdentifier &&
          _isMutableParameter(target.name, target.staticType) &&
          !_isOutputCollectionParameter(target.name, target.staticType)) {
        reporter.atNode(node);
      }
    }

    super.visitAssignmentExpression(node);
  }

  @override
  void visitCascadeExpression(CascadeExpression node) {
    // Check for param..field = value pattern (skip collection method cascades)
    final Expression target = node.target;
    if (target is SimpleIdentifier &&
        _isMutableParameter(target.name, target.staticType)) {
      for (final Expression section in node.cascadeSections) {
        if (section is AssignmentExpression) {
          reporter.atNode(node);
          return; // Report once per cascade
        }
      }
    }
    super.visitCascadeExpression(node);
  }

  /// True when [name] is a parameter whose mutation should be flagged.
  ///
  /// Excludes notifiers/sinks whose mutation IS the contract (e.g.
  /// `ValueNotifier.value = x`): a caller passes one in precisely so the callee
  /// can update it and notify listeners. Flagging that as caller-data
  /// corruption is a false positive — only plain DTOs/collections are the real
  /// target. Recognition uses the declared type name (works under the
  /// syntax-only scan) and, when types are resolved, the supertype chain (so
  /// custom subclasses of ChangeNotifier are also excluded).
  bool _isMutableParameter(String name, DartType? staticType) {
    if (!paramTypeNames.containsKey(name)) return false;
    final String? declaredType = paramTypeNames[name];
    if (declaredType != null &&
        _mutationByDesignTypeNames.contains(declaredType)) {
      return false;
    }
    if (_isMutationByDesignType(staticType)) return false;
    return true;
  }

  /// True when [name] is a parameter whose declared/static type is an indexable
  /// output collection (`List` / typed-data list / `Map`), so `param[index] =
  /// value` is the fill-buffer/output pattern rather than caller-data
  /// corruption. Uses the declared type name (works under the syntax-only scan,
  /// where staticType is unavailable) and, when types are resolved, the
  /// supertype chain — so typed-data lists (which implement `List`) and custom
  /// List/Map subclasses are recognized too.
  bool _isOutputCollectionParameter(String name, DartType? staticType) {
    final String? declaredType = paramTypeNames[name];
    if (declaredType != null &&
        _outputCollectionTypeNames.contains(declaredType)) {
      return true;
    }
    return _isOutputCollectionType(staticType);
  }
}

/// Type names whose mutation IS the designed contract — a caller passes one in
/// precisely so the callee can update it (e.g. `notifier.value = x` to notify
/// listeners, `sink.add(...)` / `controller` writes). These are not the plain
/// caller-owned DTOs/collections that [AvoidParameterMutationRule] targets, so
/// assigning through them must not fire.
const Set<String> _mutationByDesignTypeNames = <String>{
  'ValueNotifier',
  'ChangeNotifier',
  'Listenable',
  'ValueListenable',
  'Sink',
  'EventSink',
  'StreamSink',
  'StreamController',
};

/// True when [type] is, or implements/extends, a mutation-by-design type.
///
/// Walks the supertype chain so subclasses (a custom `class FooNotifier
/// extends ChangeNotifier`) are also recognized, not just the exact names.
bool _isMutationByDesignType(DartType? type) {
  if (type is! InterfaceType) return false;
  if (_mutationByDesignTypeNames.contains(type.element.name)) return true;
  return type.allSupertypes.any(
    (InterfaceType t) => _mutationByDesignTypeNames.contains(t.element.name),
  );
}

/// Indexable collection types whose index assignment (`param[i] = x` /
/// `param[k] = v`) is the fill-buffer / output pattern, not caller-data
/// corruption. A caller that allocates a List/typed-data buffer (or a Map) and
/// passes it in for the callee to populate is using the parameter as an
/// out-parameter — there is no shared caller state to corrupt. This mirrors the
/// accumulator/output exemption the visitor already applies to `.add`/`.addAll`
/// collection method calls; index assignment is the same intent expressed
/// differently, so it is treated symmetrically. (Field/cascade-field assignment
/// — the real DTO-corruption case — is still flagged.)
const Set<String> _outputCollectionTypeNames = <String>{
  'List',
  'Map',
  'Uint8List',
  'Uint8ClampedList',
  'Uint16List',
  'Uint32List',
  'Uint64List',
  'Int8List',
  'Int16List',
  'Int32List',
  'Int64List',
  'Float32List',
  'Float64List',
  'Int32x4List',
  'Float32x4List',
  'Float64x2List',
};

/// True when [type] is, or implements/extends, an indexable output collection
/// (`List` / typed-data list / `Map`).
///
/// Walks the supertype chain so typed-data lists (which implement `List<int>` /
/// `List<double>`) and custom List/Map subclasses are recognized, not just the
/// exact names — mirroring [_isMutationByDesignType].
bool _isOutputCollectionType(DartType? type) {
  if (type is! InterfaceType) return false;
  if (_outputCollectionTypeNames.contains(type.element.name)) return true;
  return type.allSupertypes.any(
    (InterfaceType t) => _outputCollectionTypeNames.contains(t.element.name),
  );
}

// cspell:ignore valuel
/// Warns when variable names are too similar.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// final value1 = 1;
/// final valuel = 2;  // Too similar to value1
/// ```
class AvoidUnnecessaryNullableParametersRule extends SaropaLintRule {
  AvoidUnnecessaryNullableParametersRule() : super(code: _code);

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
    'avoid_unnecessary_nullable_parameters',
    '[avoid_unnecessary_nullable_parameters] Parameter declared as nullable but null is never passed at any call site. The unnecessary nullable type forces every usage within the function body to handle a null case that cannot occur, adding defensive checks and reducing code clarity. {v4}',
    correctionMessage:
        'Change the parameter type to non-nullable. If null support is needed for future callers, add it when the requirement actually arises rather than preemptively.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // This is a simplified version - full implementation would track
    // all call sites across the codebase
    context.addFunctionDeclaration((FunctionDeclaration node) {
      final FormalParameterList? params = node.functionExpression.parameters;
      if (params == null) return;

      for (final FormalParameter param in params.parameters) {
        // Check if parameter type is nullable
        TypeAnnotation? type;
        if (param is RegularFormalParameter &&
            param.functionTypedSuffix == null) {
          type = param.type;
        }

        if (type == null) continue;

        // Check if nullable
        if (type.question != null) {
          // This is a simplified heuristic
          // Full implementation would analyze call sites
        }
      }
    });
  }
}

/// Warns when a function always returns null.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v6
///
/// A function that always returns null likely has the wrong return type (should
/// be `void`) or is missing meaningful implementation. This indicates dead code
/// or an incomplete implementation that should be addressed.
///
/// Note: Void functions (`void`, `Future<void>`, `FutureOr<void>`) and functions
/// with no explicit return type that only use bare `return;` statements are
/// excluded since early-exit returns are valid in those contexts.
///
/// **BAD:**
/// ```dart
/// String? getValue() {
///   if (condition) return null;
///   return null;  // Always null - should return meaningful value or be void
/// }
///
/// int? getNumber() => null;  // Expression body always returns null
/// ```
///
/// **GOOD:**
/// ```dart
/// void doSomething() {
///   if (!ready) return;  // Early exit in void function is fine
///   performAction();
/// }
///
/// String? getValue() {
///   if (condition) return cachedValue;
///   return computeValue();  // Returns meaningful values
/// }
/// ```
class FunctionAlwaysReturnsNullRule extends SaropaLintRule {
  FunctionAlwaysReturnsNullRule() : super(code: _code);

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
    'function_always_returns_null',
    '[function_always_returns_null] Function returns null on every code path, making the return type effectively void. Callers that check or use the return value are performing dead logic, and the nullable return type misleads developers into thinking the function can return meaningful data. {v6}',
    correctionMessage:
        'Change the return type to void if the function is purely side-effecting, or add meaningful return values for different code paths to make the function useful to callers.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Files that are the web/stub branch of a `dart.library.io`/`.ffi`
    // conditional import exist only to mirror a sibling native
    // implementation's same-named members. A stub member that always returns
    // `null` (e.g. `static int? get port => null;`) is honoring that
    // contract, not exhibiting a code smell — the rule cannot see the
    // sibling file to confirm the return type is meaningful there, so it
    // skips the whole file instead.
    if (isConditionalImportStubTarget(context.filePath)) return;

    context.addFunctionDeclaration((FunctionDeclaration node) {
      // Top-level functions cannot override anything, but the annotation
      // check is harmless and keeps both call sites symmetrical.
      if (_hasOverrideAnnotation(node.metadata)) return;
      _checkFunctionBody(
        node.functionExpression.body,
        node.returnType,
        node.name,
        reporter,
      );
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      // Skip `@override` declarations. The parent's nullable return type IS
      // the contract: returning `null` is honoring it, not a code smell.
      // Textbook case: `@override Color? get barrierColor => null;`
      // overriding `ModalRoute.barrierColor` to opt out of the modal barrier.
      // A syntactic @override check is sufficient — if the parent declared a
      // non-nullable return type, returning null would already be a compile
      // error (`invalid_override`), so we can trust that an @override
      // returning null is honoring a parent contract that permits null.
      if (_hasOverrideAnnotation(node.metadata)) return;
      _checkFunctionBody(node.body, node.returnType, node.name, reporter);
    });
  }

  bool _hasOverrideAnnotation(NodeList<Annotation> metadata) {
    return metadata.any((Annotation a) => a.name.name == 'override');
  }

  void _checkFunctionBody(
    FunctionBody body,
    TypeAnnotation? returnType,
    Token nameToken,
    SaropaDiagnosticReporter reporter,
  ) {
    // Skip generators — they emit values via yield, not return.
    // A bare `return;` in async*/sync* ends the stream/iterable,
    // it does not "return null".
    if (body.isGenerator) return;
    if (body is BlockFunctionBody && body.star != null) return;

    // Belt-and-suspenders: also check return type for generator types.
    // Catches generators even if body.isGenerator fails to resolve
    // correctly in some analyzer versions.
    if (returnType is NamedType) {
      final String typeName = returnType.name.lexeme;
      if (typeName == 'Stream' || typeName == 'Iterable') return;
    }

    // Skip void functions - bare return statements are valid
    if (_isVoidType(returnType)) return;

    if (body is ExpressionFunctionBody) {
      if (body.expression is NullLiteral) {
        reporter.atToken(nameToken);
      }
      return;
    }

    if (body is BlockFunctionBody) {
      final List<ReturnStatement> returns = <ReturnStatement>[];
      body.block.visitChildren(_ReturnCollector(returns));

      if (returns.isEmpty) return;

      // Check if all returns are bare (no expression) vs explicit null
      final bool allBareReturns = returns.every(
        (ReturnStatement ret) => ret.expression == null,
      );
      final bool allNull = returns.every((ReturnStatement ret) {
        final Expression? expr = ret.expression;
        return expr == null || expr is NullLiteral;
      });

      // If no explicit return type and all returns are bare `return;`,
      // this is likely a void function with inferred type - don't flag
      if (returnType == null && allBareReturns) return;

      if (allNull && returns.isNotEmpty) {
        reporter.atToken(nameToken);
      }
    }
  }

  /// Returns true if [returnType] is void, `Future<void>`, or `FutureOr<void>`.
  /// These return types make bare `return;` statements valid.
  bool _isVoidType(TypeAnnotation? returnType) {
    if (returnType == null) return false;

    // Try to use the resolved DartType first (handles type aliases)
    final DartType? resolvedType = returnType.type;
    if (resolvedType != null) {
      return _isDartTypeVoid(resolvedType);
    }

    // Fall back to syntactic check if resolved type unavailable
    if (returnType is! NamedType) return false;

    final String typeName = returnType.name.lexeme;

    if (typeName == 'void') return true;

    // Check for Future<void> or FutureOr<void>
    if (typeName == 'Future' || typeName == 'FutureOr') {
      final TypeArgumentList? typeArgs = returnType.typeArguments;
      if (typeArgs == null || typeArgs.arguments.length != 1) return false;

      final TypeAnnotation arg = typeArgs.arguments.first;
      return arg is NamedType && arg.name.lexeme == 'void';
    }

    return false;
  }

  /// Returns true if [type] is void, `Future<void>`, or `FutureOr<void>`.
  bool _isDartTypeVoid(DartType type) {
    if (type is VoidType) return true;

    // Check for Future<void> or FutureOr<void>
    if (type is InterfaceType) {
      final String? name = type.element.name;
      if (name == 'Future' || name == 'FutureOr') {
        final List<DartType> typeArgs = type.typeArguments;
        if (typeArgs.length == 1 && typeArgs[0] is VoidType) {
          return true;
        }
      }
    }

    return false;
  }
}

class _ReturnCollector extends RecursiveAstVisitor<void> {
  _ReturnCollector(this.returns);

  final List<ReturnStatement> returns;

  @override
  void visitReturnStatement(ReturnStatement node) {
    returns.add(node);
    super.visitReturnStatement(node);
  }

  // Don't descend into nested functions
  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Skip
  }
}

/// Warns when accessing collection elements by constant index in a loop.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// for (var i = 0; i < items.length; i++) {
///   print(items[0]);  // Always accessing first element
/// }
/// ```
class AvoidUnusedAssignmentRule extends SaropaLintRule {
  AvoidUnusedAssignmentRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unused_assignment',
    '[avoid_unused_assignment] Variable is assigned a value that is never read before being overwritten or going out of scope. The assignment wastes computation, and the unused result often signals a logic error where the value was meant to be used in a subsequent expression or return statement. {v3}',
    correctionMessage:
        'Remove the assignment if the value is not needed, or use the variable in the intended expression. Check for missing return statements or conditional branches.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      final Map<String, List<AstNode>> assignments = <String, List<AstNode>>{};
      final Set<String> usedVariables = <String>{};

      node.visitChildren(_AssignmentUsageVisitor(assignments, usedVariables));

      for (final MapEntry<String, List<AstNode>> entry in assignments.entries) {
        if (entry.value.length <= 1) continue;

        for (int i = 0; i < entry.value.length - 1; i++) {
          final AstNode current = entry.value[i];

          // Don't flag assignments inside loop bodies — the loop
          // condition re-reads the variable on the next iteration.
          if (_isInsideLoop(current)) continue;

          // Don't flag if the NEXT assignment is inside a conditional
          // (may-overwrite): the old value is still live on the else path.
          final AstNode next = entry.value[i + 1];
          if (_isInsideConditionalOnly(next)) continue;

          // Don't flag if the next assignment's RHS reads this variable
          // (e.g. `x = x.toLowerCase()` reads then overwrites).
          if (_nextAssignmentReadsVariable(next, entry.key)) continue;

          // Don't flag if current and next are in opposite branches
          // of the same if/else (mutually exclusive, not sequential).
          if (_areInOppositeBranches(current, next)) continue;

          reporter.atNode(current, code);
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveUnusedAssignmentFix(context: context),
  ];

  /// Returns true if [node] is inside a loop body (while, do, for).
  static bool _isInsideLoop(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is WhileStatement ||
          current is DoStatement ||
          current is ForStatement) {
        return true;
      }
      // Stop at function boundaries
      if (current is FunctionBody) break;
      current = current.parent;
    }
    return false;
  }

  /// Returns true if [node] is inside an if-block that has no else branch
  /// (a may-overwrite, not a must-overwrite).
  static bool _isInsideConditionalOnly(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is IfStatement && current.elseStatement == null) {
        return true;
      }
      if (current is FunctionBody) break;
      current = current.parent;
    }
    return false;
  }

  /// Returns true if the assignment node's RHS references [varName].
  static bool _nextAssignmentReadsVariable(AstNode node, String varName) {
    if (node is! AssignmentExpression) return false;
    return _containsIdentifier(node.rightHandSide, varName);
  }

  static bool _containsIdentifier(AstNode node, String name) {
    if (node is SimpleIdentifier && node.name == name) return true;
    final finder = _QuickIdentifierFinder(name);
    node.visitChildren(finder);
    return finder.isFound;
  }

  /// Returns true if [a] and [b] are in opposite branches of the same
  /// if/else statement (mutually exclusive execution paths).
  static bool _areInOppositeBranches(AstNode a, AstNode b) {
    AstNode? current = a.parent;
    while (current != null) {
      if (current is IfStatement && current.elseStatement != null) {
        final bool aInThen = _isContainedIn(a, current.thenStatement);
        if (aInThen && _isContainedIn(b, current.elseStatement!)) {
          return true;
        }
        final bool aInElse = _isContainedIn(a, current.elseStatement!);
        if (aInElse && _isContainedIn(b, current.thenStatement)) {
          return true;
        }
      }
      if (current is FunctionBody) break;
      current = current.parent;
    }
    return false;
  }

  /// Returns true if [node] is positionally within [container].
  static bool _isContainedIn(AstNode node, AstNode container) {
    return node.offset >= container.offset && node.end <= container.end;
  }
}

class _QuickIdentifierFinder extends GeneralizingAstVisitor<void> {
  _QuickIdentifierFinder(this.name);
  final String name;
  bool isFound = false;

  @override
  void visitNode(AstNode node) {
    if (isFound) return;
    if (node is SimpleIdentifier && node.name == name) {
      isFound = true;
      return;
    }
    super.visitNode(node);
  }
}

class _AssignmentUsageVisitor extends RecursiveAstVisitor<void> {
  _AssignmentUsageVisitor(this.assignments, this.usedVariables);

  final Map<String, List<AstNode>> assignments;
  final Set<String> usedVariables;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression left = node.leftHandSide;
    if (left is SimpleIdentifier) {
      assignments.putIfAbsent(left.name, () => <AstNode>[]);
      final list = assignments[left.name];
      if (list != null) list.add(node);
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final AstNode? parent = node.parent;
    if (parent is AssignmentExpression && parent.leftHandSide == node) {
      return;
    }
    usedVariables.add(node.name);
    super.visitSimpleIdentifier(node);
  }

  // Don't descend into nested closures/local functions: a closure may be
  // invoked repeatedly (e.g. from a loop at its call site), so an
  // assignment inside it that resets state for the closure's OWN next
  // invocation is not dead relative to unrelated assignments elsewhere in
  // the enclosing block's single top-to-bottom source order. Each nested
  // function body is a separate `Block` and gets its own independent
  // `addBlock` pass (see runWithReporter), so genuine same-invocation dead
  // writes inside the closure are still caught there.
  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Skip
  }
}

/// Warns when an instance is created but never used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Skips known fire-and-forget constructors (e.g. `Future.delayed`,
/// `Timer`, `Timer.periodic`) whose side effects are the intended use.
///
/// Example of **bad** code:
/// ```dart
/// void foo() {
///   MyClass();  // Instance created but not used
/// }
/// ```
///
/// Example of **good** code (not flagged):
/// ```dart
/// void foo() {
///   Future.delayed(Duration(seconds: 1), () => print('done'));
///   Timer(Duration(seconds: 1), () => print('done'));
/// }
/// ```
class AvoidUnusedInstancesRule extends SaropaLintRule {
  AvoidUnusedInstancesRule() : super(code: _code);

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

  /// Types whose constructors are intentionally used for side effects
  /// without needing to capture the returned instance.
  static const Set<String> _fireAndForgetTypes = <String>{'Future', 'Timer'};

  static const LintCode _code = LintCode(
    'avoid_unused_instances',
    '[avoid_unused_instances] Object instance created but never assigned to a variable or used in an expression. The constructor runs its side effects (if any) but the resulting object is immediately garbage-collected, wasting memory allocation and usually indicating a missing assignment. {v5}',
    correctionMessage:
        'Assign the instance to a variable for later use, pass it directly as an argument, or remove the creation entirely if the side effects are not needed.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addExpressionStatement((ExpressionStatement node) {
      final Expression expr = node.expression;
      if (expr is! InstanceCreationExpression) return;

      final String typeName = expr.constructorName.type.name.lexeme;
      if (_fireAndForgetTypes.contains(typeName)) return;

      reporter.atNode(node);
    });
  }
}

/// Warns when a variable is null-checked but not used afterward.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// Example of **bad** code:
/// ```dart
/// if (x != null) {
///   print('exists');  // x is not used
/// }
/// ```
class AvoidUnusedAfterNullCheckRule extends SaropaLintRule {
  AvoidUnusedAfterNullCheckRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'avoid_unused_after_null_check',
    '[avoid_unused_after_null_check] Variable is null-checked in a condition but never referenced inside the guarded block. The null check implies the variable is needed, so the missing reference likely indicates a logic error where the intended usage was accidentally omitted. {v3}',
    correctionMessage:
        'Reference the variable inside the guarded block where the null check applies, or remove the null check entirely if the variable is genuinely not needed.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      final Expression condition = node.expression;

      String? checkedVariable;
      if (condition is BinaryExpression) {
        if (condition.operator.type == TokenType.BANG_EQ) {
          final left = condition.leftOperand;
          final right = condition.rightOperand;
          if (right is NullLiteral && left is SimpleIdentifier) {
            checkedVariable = left.name;
          }
          if (left is NullLiteral && right is SimpleIdentifier) {
            checkedVariable = right.name;
          }
        }
      }

      if (checkedVariable == null) return;

      final bool isUsed = _containsIdentifier(
        node.thenStatement,
        checkedVariable,
      );
      if (!isUsed) {
        reporter.atNode(condition);
      }
    });
  }

  bool _containsIdentifier(AstNode node, String name) {
    bool found = false;
    node.visitChildren(_IdentifierFinder(name, () => found = true));
    return found;
  }
}

class _IdentifierFinder extends RecursiveAstVisitor<void> {
  _IdentifierFinder(this.name, this.onFound);

  final String name;
  final void Function() onFound;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == name) onFound();
    super.visitSimpleIdentifier(node);
  }
}

/// Warns when using default/wildcard case with enums.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// switch (status) {
///   case Status.active: ...
///   default: ...  // May hide unhandled enum values
/// }
/// ```
class FunctionAlwaysReturnsSameValueRule extends SaropaLintRule {
  FunctionAlwaysReturnsSameValueRule() : super(code: _code);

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
    'function_always_returns_same_value',
    '[function_always_returns_same_value] Function returns the same value on every code path regardless of input. The function body adds complexity without varying the output, suggesting the logic branches are incomplete or the function can be replaced by a constant. {v5}',
    correctionMessage:
        'Replace the function with a constant or static field if the value is truly fixed, or add the missing branches that return different values based on input.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFunctionDeclaration((FunctionDeclaration node) {
      _checkFunctionBody(node.functionExpression.body, node.name, reporter);
    });

    context.addMethodDeclaration((MethodDeclaration node) {
      _checkFunctionBody(node.body, node.name, reporter);
    });
  }

  void _checkFunctionBody(
    FunctionBody body,
    Token nameToken,
    SaropaDiagnosticReporter reporter,
  ) {
    if (body is! BlockFunctionBody) return;

    final List<ReturnStatement> returns = <ReturnStatement>[];
    body.block.visitChildren(_ReturnCollector(returns));

    if (returns.length < 2) return;

    String? firstValue;
    bool allSame = true;

    for (final ReturnStatement ret in returns) {
      final Expression? expr = ret.expression;
      if (expr == null) {
        allSame = false;
        break;
      }

      final String value = expr.toSource();
      firstValue ??= value;

      if (value != firstValue) {
        allSame = false;
        break;
      }
    }

    if (allSame && firstValue != null) {
      reporter.atToken(nameToken);
    }
  }
}

/// Warns when the same condition appears in nested if statements.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// if (x > 0) {
///   if (x > 0) {  // Same condition
///     ...
///   }
/// }
/// ```
class AvoidUnassignedFieldsRule extends SaropaLintRule {
  AvoidUnassignedFieldsRule() : super(code: _code);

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
    'avoid_unassigned_fields',
    '[avoid_unassigned_fields] Field declared without an initializer and no constructor or method assigns it a value. Reading this field returns the default value (null for nullable types), which may cause unexpected NullPointerExceptions or logic errors if the caller expects a meaningful value. {v4}',
    correctionMessage:
        'Add an initializer at the declaration site, assign the field in the constructor, or mark it as late if initialization is deferred to a lifecycle method.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final Set<String> assignedFields = <String>{};
      final Map<String, Token> nullableFields = <String, Token>{};

      // Collect nullable fields without initializers
      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration) {
          for (final VariableDeclaration variable in member.fields.variables) {
            final DartType? type = variable.declaredFragment?.element.type;
            if (type != null &&
                type.nullabilitySuffix == NullabilitySuffix.question) {
              if (variable.initializer == null) {
                nullableFields[variable.name.lexeme] = variable.name;
              }
            }
          }
        }
      }

      // Check constructors for assignments
      for (final ClassMember member in node.bodyMembers) {
        if (member is ConstructorDeclaration) {
          for (final ConstructorInitializer init in member.initializers) {
            if (init is ConstructorFieldInitializer) {
              assignedFields.add(init.fieldName.name);
            }
          }
          // A field is assigned when a constructor declares it via an
          // initializing formal (`this.x`) or a super formal (`super.x`),
          // including `required this.x` named parameters.
          for (final FormalParameter param in member.parameters.parameters) {
            final FormalParameter inner = param;
            if (inner is FieldFormalParameter) {
              assignedFields.add(inner.name.lexeme);
            } else if (inner is SuperFormalParameter) {
              assignedFields.add(inner.name.lexeme);
            }
          }
        }
      }

      // Check method bodies for assignments
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration) {
          member.body.visitChildren(_FieldAssignmentVisitor(assignedFields));
        }
        if (member is ConstructorDeclaration &&
            member.body is BlockFunctionBody) {
          member.body.visitChildren(_FieldAssignmentVisitor(assignedFields));
        }
      }

      // Report unassigned fields
      for (final MapEntry<String, Token> entry in nullableFields.entries) {
        if (!assignedFields.contains(entry.key)) {
          reporter.atToken(entry.value, code);
        }
      }
    });
  }
}

class _FieldAssignmentVisitor extends RecursiveAstVisitor<void> {
  _FieldAssignmentVisitor(this.assignedFields);

  final Set<String> assignedFields;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final Expression left = node.leftHandSide;
    if (left is SimpleIdentifier) {
      assignedFields.add(left.name);
    }
    if (left is PrefixedIdentifier && left.prefix.name == 'this') {
      assignedFields.add(left.identifier.name);
    }
    if (left is PropertyAccess) {
      final Expression? target = left.target;
      if (target is ThisExpression) {
        assignedFields.add(left.propertyName.name);
      }
    }
    super.visitAssignmentExpression(node);
  }
}

/// Warns when a late field is never assigned a value.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// class Foo {
///   late String name;  // Never assigned - will throw at runtime
/// }
/// ```
class AvoidUnassignedLateFieldsRule extends SaropaLintRule {
  AvoidUnassignedLateFieldsRule() : super(code: _code);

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
    'avoid_unassigned_late_fields',
    '[avoid_unassigned_late_fields] Late field has no assignment in any constructor, initializer, or lifecycle method. Accessing an unassigned late field throws a LateInitializationError at runtime, crashing the app at a point that the compiler cannot check statically. {v4}',
    correctionMessage:
        'Assign the field in the constructor, an initializer list, or a lifecycle method such as initState(). If initialization is conditional, use a nullable type instead of late.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // ParentData fields are commonly initialized during the render/layout
      // lifecycle rather than in constructors or regular methods.
      if (_isRenderObjectParentDataClass(node)) return;

      final Set<String> assignedFields = <String>{};
      final Map<String, Token> lateFields = <String, Token>{};

      // Collect late fields without initializers
      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration && member.fields.isLate) {
          for (final VariableDeclaration variable in member.fields.variables) {
            if (variable.initializer == null) {
              lateFields[variable.name.lexeme] = variable.name;
            }
          }
        }
      }

      if (lateFields.isEmpty) return;

      // Check constructors and methods for assignments
      for (final ClassMember member in node.bodyMembers) {
        if (member is ConstructorDeclaration) {
          for (final ConstructorInitializer init in member.initializers) {
            if (init is ConstructorFieldInitializer) {
              assignedFields.add(init.fieldName.name);
            }
          }
          member.body.visitChildren(_FieldAssignmentVisitor(assignedFields));
        }
        if (member is MethodDeclaration) {
          member.body.visitChildren(_FieldAssignmentVisitor(assignedFields));
        }
      }

      // Report unassigned late fields
      for (final MapEntry<String, Token> entry in lateFields.entries) {
        if (!assignedFields.contains(entry.key)) {
          reporter.atToken(entry.value, code);
        }
      }
    });
  }
}

bool _isRenderObjectParentDataClass(ClassDeclaration node) {
  final ClassElement? classElement = node.declaredFragment?.element;
  if (classElement == null) return false;

  if (_isParentDataTypeName(classElement.name)) return true;

  for (final InterfaceType supertype in classElement.allSupertypes) {
    if (_isParentDataTypeName(supertype.element.name)) return true;
  }

  return false;
}

bool _isParentDataTypeName(String? typeName) =>
    typeName == 'ParentData' || (typeName?.endsWith('ParentData') ?? false);

/// Warns when a public `late final` field has no inline initializer.
///
/// A public `late final` field with no initializer is an implicit contract:
/// something outside the class must assign it exactly once before its first
/// read. Nothing in the public API communicates when that assignment must
/// happen, so callers can easily read the field too early and trigger a
/// `LateInitializationError` at runtime. Private fields (leading `_`) are
/// exempt because the declaring class alone controls every assignment site,
/// so the "external contract" risk this rule targets does not apply.
///
/// Instance fields the declaring class assigns during construction are also
/// exempt: in a library-private class when any generative constructor assigns
/// the field (sentinel constructors may leave it unset), and in a public class
/// only when every generative, non-redirecting constructor assigns it. Class
/// privacy alone is NOT an exemption: a field nothing assigns still throws, and
/// a private class can leak through a public subclass or return value.
///
/// Since: v14.4.0 | Updated: v14.4.0 | Rule version: v2
///
/// Example of **bad** code:
/// ```dart
/// class UploadTask {
///   late final String uploadId; // public, no initializer - crash risk
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class UploadTask {
///   late final String _uploadId; // private - class controls assignment
/// }
///
/// class UploadTask {
///   late final String uploadId = _generateId(); // has an initializer
/// }
/// ```
class AvoidPublicLateFinalWithoutInitializerRule extends SaropaLintRule {
  AvoidPublicLateFinalWithoutInitializerRule() : super(code: _code);

  // Design-contract issue: a public API with a hidden required assignment
  // step. Nothing is broken yet, but it is a LateInitializationError waiting
  // to happen, so this is a warning rather than merely informational.
  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'maintainability'};

  // Syntax-only check on the field declaration; constructors of the enclosing
  // class are scanned (top-level statements only) just for candidate fields.
  @override
  RuleCost get cost => RuleCost.low;

  static const LintCode _code = LintCode(
    'avoid_public_late_final_without_initializer',
    '[avoid_public_late_final_without_initializer] Public late final field '
        'has no inline initializer. This is an implicit contract that '
        'something outside the class must assign the field exactly once '
        'before its first read, but nothing in the public API communicates '
        'when that assignment must happen. Reading the field before it is '
        'assigned throws a LateInitializationError at runtime, a failure '
        'the compiler cannot catch statically because the assignment is '
        'deferred to code outside this declaration. {v2}',
    correctionMessage:
        'Make the field private (prefix with _) so the class controls '
        'when it is assigned, or add an inline initializer if the value '
        'can be computed eagerly or lazily at declaration time.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFieldDeclaration((FieldDeclaration node) {
      final VariableDeclarationList fields = node.fields;

      // Only "late final" is the implicit "assign me exactly once, later"
      // contract this rule targets; late-non-final and non-late fields are
      // out of scope.
      if (fields.lateKeyword == null || !fields.isFinal) return;

      for (final VariableDeclaration variable in fields.variables) {
        // An inline initializer makes the field self-documenting about its
        // value, so it is exempt regardless of visibility.
        if (variable.initializer != null) continue;

        // Private fields are exempt: the declaring class controls every
        // assignment site, so there is no "external contract" risk.
        if (variable.name.lexeme.startsWith('_')) continue;

        // Bug fix: only the field's own name was checked, so a field the
        // class assigns during construction was reported as an external
        // contract. Static fields are excluded: they outlive any instance,
        // and a constructor assigning one does not guarantee it is set.
        if (!node.isStatic &&
            _isAssignedByOwnConstruction(node, variable.name.lexeme)) {
          continue;
        }

        reporter.atToken(variable.name);
      }
    });
  }

  /// Whether the class declaring [field] takes care of assigning [name]
  /// itself, leaving outside code no assign-before-read obligation.
  bool _isAssignedByOwnConstruction(FieldDeclaration field, String name) {
    // Only classes have generative constructors that can assign a late final;
    // mixins have none, so their fields keep being reported.
    final ClassDeclaration? owner = field
        .thisOrAncestorOfType<ClassDeclaration>();
    if (owner == null) return false;

    // Factories never initialize `this`, and a redirecting constructor
    // delegates to one that is checked on its own.
    final List<ConstructorDeclaration> generative = owner.bodyMembers
        .whereType<ConstructorDeclaration>()
        .where(
          (ConstructorDeclaration c) =>
              c.factoryKeyword == null &&
              !c.initializers.any((i) => i is RedirectingConstructorInvocation),
        )
        .toList();
    if (generative.isEmpty) return false;

    bool assigns(ConstructorDeclaration c) => _constructorAssigns(c, name);

    // A private class is not public API, so one assigning constructor shows
    // the library owns the field (others may build sentinels). A public class
    // must assign on every path, else a caller can still receive an instance
    // whose field it has to set.
    final bool isPrivate = owner.namePart.typeName.lexeme.startsWith('_');
    return isPrivate ? generative.any(assigns) : generative.every(assigns);
  }

  /// Whether [ctor] unconditionally assigns the field [name]: initializing
  /// formal, initializer-list entry, or a top-level `=` statement in the body.
  /// Nested (conditional / closure) assignments are ignored on purpose because
  /// they do not guarantee the field is set.
  bool _constructorAssigns(ConstructorDeclaration ctor, String name) {
    final NodeList<FormalParameter> params = ctor.parameters.parameters;
    if (params.any((p) => p is FieldFormalParameter && p.name.lexeme == name)) {
      return true;
    }
    if (ctor.initializers.any(
      (i) => i is ConstructorFieldInitializer && i.fieldName.name == name,
    )) {
      return true;
    }

    final FunctionBody body = ctor.body;
    if (body is! BlockFunctionBody) return false;

    // A same-named parameter shadows the field, so a bare `name = ...` then
    // writes the parameter; only `this.name = ...` reaches the field.
    final bool isShadowed = params.any((p) => p.name?.lexeme == name);
    for (final Statement statement in body.block.statements) {
      if (statement is! ExpressionStatement) continue;
      final Expression expression = statement.expression;
      // `??=` and compound operators read the unset field first and throw.
      if (expression is! AssignmentExpression ||
          expression.operator.type != TokenType.EQ) {
        continue;
      }
      final Expression left = expression.leftHandSide;
      if (left is PropertyAccess &&
          left.target is ThisExpression &&
          left.propertyName.name == name) {
        return true;
      }
      if (!isShadowed && left is SimpleIdentifier && left.name == name) {
        return true;
      }
    }
    return false;
  }
}

/// Warns when late is used but field is assigned in constructor.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// class Foo {
///   late final String name;
///   Foo(this.name);  // late is unnecessary
/// }
/// ```
class AvoidUnnecessaryLateFieldsRule extends SaropaLintRule {
  AvoidUnnecessaryLateFieldsRule() : super(code: _code);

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
    'avoid_unnecessary_late_fields',
    '[avoid_unnecessary_late_fields] Field marked as late but already assigned in the constructor or initializer list. The late keyword is redundant here and misleads readers into thinking initialization is deferred, while also disabling the compile-time guarantee that the field is always initialized. {v5}',
    correctionMessage:
        'Remove the late keyword since the field is already assigned during construction. This restores compile-time initialization checking and clarifies the intent.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveLateKeywordFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final Map<String, FieldDeclaration> lateFields =
          <String, FieldDeclaration>{};

      // Collect late fields
      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration && member.fields.isLate) {
          for (final VariableDeclaration variable in member.fields.variables) {
            lateFields[variable.name.lexeme] = member;
          }
        }
      }

      if (lateFields.isEmpty) return;

      // Check all constructors
      bool allConstructorsAssign(String fieldName) {
        int constructorCount = 0;
        int assignmentCount = 0;

        for (final ClassMember member in node.bodyMembers) {
          if (member is ConstructorDeclaration) {
            constructorCount++;
            bool assigned = false;

            // Check field formal parameters
            for (final FormalParameter param in member.parameters.parameters) {
              if (param is FieldFormalParameter &&
                  param.name.lexeme == fieldName) {
                assigned = true;
                break;
              }
            }

            // Check initializers
            if (!assigned) {
              for (final ConstructorInitializer init in member.initializers) {
                if (init is ConstructorFieldInitializer &&
                    init.fieldName.name == fieldName) {
                  assigned = true;
                  break;
                }
              }
            }

            if (assigned) assignmentCount++;
          }
        }

        return constructorCount > 0 && constructorCount == assignmentCount;
      }

      // Report unnecessary late fields
      for (final MapEntry<String, FieldDeclaration> entry
          in lateFields.entries) {
        if (allConstructorsAssign(entry.key)) {
          reporter.atNode(entry.value, code);
        }
      }
    });
  }
}

/// Warns when a nullable field is always non-null.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// A `this.x` formal whose type is nullable (including an untyped one, which
/// inherits the field's type) can receive null, so it justifies the `?`.
///
/// Example of **bad** code:
/// ```dart
/// class Foo {
///   String? name;  // Always assigned non-null value
///   Foo(String n) : name = n;
/// }
/// ```
class AvoidUnnecessaryNullableFieldsRule extends SaropaLintRule {
  AvoidUnnecessaryNullableFieldsRule() : super(code: _code);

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
    'avoid_unnecessary_nullable_fields',
    '[avoid_unnecessary_nullable_fields] Nullable field is always assigned a non-null value across all constructors and assignment sites. The unnecessary nullable type forces every read site to handle null even though it can never occur, adding redundant null checks and obscuring the actual data flow. {v5}',
    correctionMessage:
        'Change the field type to non-nullable and remove the ? suffix. Add null checks only if a future code path genuinely needs to store null.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      final Map<String, Token> nullableFields = <String, Token>{};
      final Set<String> assignedNullFields = <String>{};
      final Set<String> constructorInitializedFields = <String>{};

      // Collect nullable fields
      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration) {
          for (final VariableDeclaration variable in member.fields.variables) {
            final DartType? type = variable.declaredFragment?.element.type;
            if (type != null &&
                type.nullabilitySuffix == NullabilitySuffix.question) {
              // Skip if has initializer that's null
              final Expression? init = variable.initializer;
              if (init == null) {
                nullableFields[variable.name.lexeme] = variable.name;
              } else if (init is! NullLiteral) {
                nullableFields[variable.name.lexeme] = variable.name;
              }
            }
          }
        }
      }

      if (nullableFields.isEmpty) return;

      // Check constructors
      for (final ClassMember member in node.bodyMembers) {
        if (member is ConstructorDeclaration) {
          for (final FormalParameter param in member.parameters.parameters) {
            if (param is FieldFormalParameter) {
              constructorInitializedFields.add(param.name.lexeme);
              // Bug fix: a `this.x` formal was recorded as initializing the
              // field but never as possibly null, so `const R(this.x)` with
              // `final String? x` was reported although callers pass null.
              if (_formalMayBeNull(param)) {
                assignedNullFields.add(param.name.lexeme);
              }
            }
          }
          for (final ConstructorInitializer init in member.initializers) {
            if (init is ConstructorFieldInitializer) {
              constructorInitializedFields.add(init.fieldName.name);
              // Bug fix: only a literal `null` was counted as a null
              // assignment, so `cond ? Value() : null` (static type
              // `Value?`) was reported even though the field is genuinely
              // null for some instances. Any initializer that can yield
              // null keeps the field's nullable type justified.
              if (_initializerMayBeNull(init.expression)) {
                assignedNullFields.add(init.fieldName.name);
              }
            }
          }
        }
      }

      // Check methods for null assignments
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration) {
          member.body.visitChildren(_NullAssignmentChecker(assignedNullFields));
        }
      }

      // Report fields that are always non-null
      for (final MapEntry<String, Token> entry in nullableFields.entries) {
        if (constructorInitializedFields.contains(entry.key) &&
            !assignedNullFields.contains(entry.key)) {
          reporter.atToken(entry.value, code);
        }
      }
    });
  }
}

/// Whether a field-formal parameter (`this.x`) can hand null to its field.
///
/// The resolved parameter type is enough: an untyped formal inherits the
/// field's nullable type, an explicit `String this.x` is non-nullable, and an
/// optional formal with an implicit null default must have a nullable type. An
/// unresolved element counts as nullable so the rule stays silent when unsure.
bool _formalMayBeNull(FieldFormalParameter param) {
  final DartType? type = param.declaredFragment?.element.type;
  return type == null || type.nullabilitySuffix == NullabilitySuffix.question;
}

/// Whether a constructor-initializer expression can evaluate to null.
///
/// Checks syntactically first (null literal, or a conditional / parenthesized
/// expression with a null-yielding branch) so it works even when the static
/// type is unavailable, then falls back to the resolved static type being
/// nullable (covers `??` chains with a nullable right side, nullable calls).
bool _initializerMayBeNull(Expression expr) {
  if (expr is NullLiteral) return true;
  if (expr is ParenthesizedExpression) {
    return _initializerMayBeNull(expr.expression);
  }
  if (expr is ConditionalExpression) {
    return _initializerMayBeNull(expr.thenExpression) ||
        _initializerMayBeNull(expr.elseExpression);
  }
  final DartType? type = expr.staticType;
  return type != null && type.nullabilitySuffix == NullabilitySuffix.question;
}

class _NullAssignmentChecker extends RecursiveAstVisitor<void> {
  _NullAssignmentChecker(this.assignedNullFields);

  final Set<String> assignedNullFields;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (node.rightHandSide is NullLiteral) {
      final Expression left = node.leftHandSide;
      if (left is SimpleIdentifier) {
        assignedNullFields.add(left.name);
      }
      if (left is PrefixedIdentifier && left.prefix.name == 'this') {
        assignedNullFields.add(left.identifier.name);
      }
    }
    super.visitAssignmentExpression(node);
  }
}

/// Warns when a pattern doesn't affect type narrowing.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Example of **bad** code:
/// ```dart
/// void foo(int x) {
///   if (x case int y) {  // Pattern doesn't narrow type
///     print(y);
///   }
/// }
/// ```
class AvoidUnnecessaryPatternsRule extends SaropaLintRule {
  AvoidUnnecessaryPatternsRule() : super(code: _code);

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
    'avoid_unnecessary_patterns',
    '[avoid_unnecessary_patterns] Pattern matching syntax used where it does not narrow types or destructure values. The pattern adds syntactic complexity without any type-safety benefit, making the code harder to read compared to a plain variable declaration or assignment. {v5}',
    correctionMessage:
        'Replace the pattern with a simple variable declaration or assignment. Use pattern matching only when it provides destructuring or type narrowing.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfStatement((IfStatement node) {
      final CaseClause? caseClause = node.caseClause;
      if (caseClause == null) return;

      final GuardedPattern guardedPattern = caseClause.guardedPattern;
      final DartPattern pattern = guardedPattern.pattern;

      // Check if pattern is just a type test on the same type
      if (pattern is DeclaredVariablePattern) {
        final DartType? patternType = pattern.type?.type;
        final DartType? expressionType = node.expression.staticType;

        if (patternType != null && expressionType != null) {
          if (patternType.getDisplayString() ==
              expressionType.getDisplayString()) {
            reporter.atNode(pattern);
          }
        }
      }
    });
  }
}

/// Warns when using default/wildcard case with sealed classes.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// sealed class Shape {}
/// switch (shape) {
///   case Circle(): ...
///   default: ...  // May hide unhandled subclasses
/// }
/// ```
class AvoidUnnecessaryLocalLateRule extends SaropaLintRule {
  AvoidUnnecessaryLocalLateRule() : super(code: _code);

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
    'avoid_unnecessary_local_late',
    '[avoid_unnecessary_local_late] Local variable declared as late but assigned a value on the same line. The late keyword is designed for deferred initialization, so using it on an immediately initialized variable is misleading and disables the compile-time check that ensures the variable is assigned. {v5}',
    correctionMessage:
        'Remove the late keyword and keep the immediate initializer. Use final or var to declare the variable with full compile-time initialization safety.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveLateKeywordFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addVariableDeclarationStatement((
      VariableDeclarationStatement node,
    ) {
      final VariableDeclarationList variables = node.variables;
      if (!variables.isLate) return;

      for (final VariableDeclaration variable in variables.variables) {
        if (variable.initializer != null) {
          // Variable has an initializer, late is unnecessary
          reporter.atNode(node);
        }
      }
    });
  }
}

/// Warns when an overriding method specifies default values that look suspicious.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v3
///
/// This rule flags overriding methods that specify non-standard default values,
/// which may indicate they differ from the parent class definition.
///
/// Example of **bad** code:
/// ```dart
/// class Parent {
///   void foo({int x = 0}) {}
/// }
/// class Child extends Parent {
///   @override
///   void foo({int x = 42}) {}  // Non-zero default is suspicious
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// class Parent {
///   void foo({int x = 0}) {}
/// }
/// class Child extends Parent {
///   @override
///   void foo({int x = 0}) {}  // Matches parent
/// }
/// ```
class MatchBaseClassDefaultValueRule extends SaropaLintRule {
  MatchBaseClassDefaultValueRule() : super(code: _code);

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'match_base_class_default_value',
    '[match_base_class_default_value] Overridden method parameter has a different default value than the parent class. Callers using the parent type see the parent default, while callers using the subtype see the override default, creating inconsistent behavior depending on the variable type. {v3}',
    correctionMessage:
        'Match the parent class default value exactly, or remove the default to inherit it. If a different default is intentional, document why the override diverges.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration classNode) {
      // Get parent class
      final ExtendsClause? extendsClause = classNode.extendsClause;
      if (extendsClause == null) return;

      // Check each method in the class
      for (final ClassMember member in classNode.bodyMembers) {
        if (member is! MethodDeclaration) continue;

        // Check if it's an override
        bool isOverride = false;
        for (final Annotation annotation in member.metadata) {
          if (annotation.name.name == 'override') {
            isOverride = true;
            break;
          }
        }
        if (!isOverride) continue;

        final FormalParameterList? params = member.parameters;
        if (params == null) continue;

        // Check parameters with default values
        for (final FormalParameter param in params.parameters) {
          final Expression? defaultValue = param.defaultClause?.value;
          if (defaultValue == null) continue;

          // Flag non-standard defaults that are likely to differ from parent
          if (_isNonStandardDefault(defaultValue)) {
            reporter.atNode(defaultValue);
          }
        }
      }
    });
  }

  bool _isNonStandardDefault(Expression expr) {
    // Standard defaults that are typically safe: null, false, 0, '', [], {}
    if (expr is NullLiteral) return false;
    if (expr is BooleanLiteral && !expr.value) return false;
    if (expr is IntegerLiteral && expr.value == 0) return false;
    if (expr is DoubleLiteral && expr.value == 0.0) return false;
    if (expr is SimpleStringLiteral && expr.value.isEmpty) return false;
    if (expr is ListLiteral && expr.elements.isEmpty) return false;
    if (expr is SetOrMapLiteral && expr.elements.isEmpty) return false;

    // Non-zero integers, non-empty strings, true booleans are suspicious
    if (expr is IntegerLiteral && expr.value != 0) return true;
    if (expr is BooleanLiteral && expr.value) return true;
    if (expr is SimpleStringLiteral && expr.value.isNotEmpty) return true;

    return false;
  }
}

/// Warns when a variable is declared several unrelated statements before its
/// first use and the declaration can move closer without changing semantics.
///
/// Since: v0.1.4 | Updated: v17.15.1 | Rule version: v10
///
/// Alias: move_variable_closer_to_usage
///
/// Distance is measured in intervening sibling statements, not source lines,
/// so a single multi-line initializer never counts as "far". A statement is
/// excluded from that count only when it is genuinely part of the same
/// batch as the declaration being measured: another declaration in the same
/// *contiguous* run of declarations whose own variable is itself used
/// somewhere (not dead clutter that merely sits nearby), or the first-use
/// statement of another variable from that same run. This lets a deliberate
/// "load N, then consume N" batch (e.g. five awaited loads followed by five
/// assignments consuming them in order) read as one legible unit instead of
/// each member accumulating false distance from its position in the group,
/// while an unrelated declaration that just happens to sit next to a lonely
/// one still counts toward the threshold.
///
/// Known limitations, accepted for now: the contiguous-run requirement has
/// zero tolerance for a single incidental non-declaration statement
/// splitting a real batch's load group (e.g. a stray log line between two
/// loads), which would reintroduce the original false positive on the
/// later half of that batch — not yet seen in practice, revisit if
/// reported. A variable counts as "genuinely used" for group-membership
/// purposes even when its only use is nested inside a loop/branch/closure
/// (unlike the direct-child guard the rule itself enforces), on the theory
/// that any recorded use still proves the declaration isn't dead clutter.
///
/// The rule stays silent when the first use is nested inside a loop,
/// branch, nested block, or closure: moving an accumulator into a loop would
/// reset it every iteration, and moving a value into one branch would drop it
/// from sibling branches that also read it. See
/// plans/history/2026.05/2026.05.21/move_variable_closer_to_its_usage_false_positive_loop_accumulator.md
/// and plans/history/2026.08/2026.08.15/move_variable_closer_to_its_usage_false_positive_batch_declaration_grouping.md.
///
/// Example of **bad** code:
/// ```dart
/// void foo() {
///   final x = computeX();
///   stepOne();
///   stepTwo();
///   stepThree();
///   print(x); // x sat unread through three unrelated statements
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// void foo() {
///   stepOne();
///   stepTwo();
///   stepThree();
///   final x = computeX();
///   print(x);
/// }
/// ```
///
/// Example of code that is **left alone** (accumulator must enclose the loop):
/// ```dart
/// List<String> parse(String line) {
///   final fields = <String>[];
///   for (int i = 0; i < line.length; i++) {
///     fields.add(line[i]); // first use is inside the loop — not flagged
///   }
///   return fields;
/// }
/// ```
///
/// Example of code that is **left alone** (deliberate batch load, then batch
/// assign in the same order — the intervening siblings are themselves
/// declarations, not unrelated statements):
/// ```dart
/// Future<StartupResult> loadStartup() async {
///   final driftOk = await initDrift();
///   final prefsOk = await initPrefs();
///   final permsOk = await initPermissions();
///
///   final result = StartupResult();
///   result.driftOk = driftOk; // not flagged: siblings were declarations
///   result.prefsOk = prefsOk;
///   result.permsOk = permsOk;
///   return result;
/// }
/// ```
class MoveVariableCloserToUsageRule extends SaropaLintRule {
  MoveVariableCloserToUsageRule() : super(code: _code);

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
    'move_variable_closer_to_its_usage',
    '[move_variable_closer_to_its_usage] Variable declared far from its first use, with several unrelated statements in between. This forces readers to hold the variable in memory while reading irrelevant code, reducing comprehension and increasing the risk of accidental reuse or shadowing. {v10}',
    correctionMessage:
        'Move the variable declaration to just before its first usage. This narrows the scope, improves readability, and makes the data flow easier to follow.',
    severity: DiagnosticSeverity.INFO,
  );

  /// Minimum number of unrelated sibling statements that must separate a
  /// declaration from its first use before the rule fires.
  ///
  /// Counted as intervening `Statement`s in the same `Block`, not source lines:
  /// a single multi-line initializer (e.g. a `List.generate(...)` spanning a
  /// dozen lines) produces zero intervening statements and must not be flagged.
  static const int _minInterveningStatements = 3;

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      // First pass: collect this block's own top-level declarations.
      final Map<String, VariableDeclaration> declarations =
          <String, VariableDeclaration>{};
      for (final Statement statement in node.statements) {
        if (statement is VariableDeclarationStatement) {
          for (final VariableDeclaration variable
              in statement.variables.variables) {
            declarations[variable.name.lexeme] = variable;
          }
        }
      }
      if (declarations.isEmpty) return;

      // Second pass: capture the first-usage node (not just its line) so the
      // enclosing scope can be inspected, not merely the source distance.
      final Map<String, SimpleIdentifier> firstUsage =
          <String, SimpleIdentifier>{};
      node.visitChildren(
        _FirstUsageVisitor(declarations.keys.toSet(), firstUsage),
      );

      // Third pass: index which statements are themselves declarations, and
      // which direct-child statements hold the first use of a block-declared
      // variable (a use-statement can first-use more than one variable, e.g.
      // `result.driftOk = driftOk` first-uses both `result` and `driftOk`).
      final List<Statement> statements = node.statements;
      final List<bool> isDeclStatement = <bool>[
        for (final Statement s in statements) s is VariableDeclarationStatement,
      ];
      final Map<Statement, List<String>> useStatementVars =
          <Statement, List<String>>{};
      for (final MapEntry<String, SimpleIdentifier> entry
          in firstUsage.entries) {
        final Statement? useStatement = entry.value
            .thisOrAncestorOfType<Statement>();
        if (useStatement != null && useStatement.parent == node) {
          (useStatementVars[useStatement] ??= <String>[]).add(entry.key);
        }
      }
      // A variable counts as "genuinely consumed" (not dead clutter sitting
      // next to a real declaration) if it has any recorded first use at all,
      // even one nested in a loop/branch/closure — that still proves it
      // isn't unused padding, even though a nested use can't itself satisfy
      // the direct-child guard below.
      final Set<String> consumedVars = firstUsage.keys.toSet();

      for (final MapEntry<String, VariableDeclaration> entry
          in declarations.entries) {
        final SimpleIdentifier? useNode = firstUsage[entry.key];
        if (useNode == null) continue;
        if (_canMoveCloser(
          node,
          entry.value,
          useNode,
          isDeclStatement,
          useStatementVars,
          consumedVars,
        )) {
          reporter.atToken(entry.value.name, code);
        }
      }
    });
  }

  /// Returns true only when [decl] can be moved nearer to its first use without
  /// changing semantics — the precondition for flagging it.
  ///
  /// Two guards, each killing a documented false-positive class:
  /// - The first use must sit directly in [block], not nested in a loop,
  ///   branch, nested block, or closure. Relocating into a loop turns an
  ///   accumulator into a per-iteration reset; relocating into one branch drops
  ///   the variable from sibling branches that also read it.
  /// - At least [_minInterveningStatements] sibling statements unrelated to
  ///   this batch's own declare/consume story must separate the declaration
  ///   from the use statement. An intervening statement is exempted only when
  ///   it is (a) another declaration in the same *contiguous* run of
  ///   declarations as [decl] whose variable is itself genuinely used
  ///   somewhere (not dead clutter that merely happens to sit nearby), or (b)
  ///   the first-use statement of another variable declared in that same
  ///   run. Requiring both contiguity and genuine downstream use is what
  ///   distinguishes a deliberate "load N, then consume N" batch — where
  ///   every intervening sibling really is part of that same story — from an
  ///   unrelated declaration that merely happens to sit next to this one;
  ///   the latter must still count toward the threshold.
  bool _canMoveCloser(
    Block block,
    VariableDeclaration decl,
    SimpleIdentifier useNode,
    List<bool> isDeclStatement,
    Map<Statement, List<String>> useStatementVars,
    Set<String> consumedVars,
  ) {
    // The statement holding the first use must be a direct child of the block;
    // anything nested means the declaration must enclose that inner scope.
    final Statement? useStatement = useNode.thisOrAncestorOfType<Statement>();
    if (useStatement == null || useStatement.parent != block) return false;

    final Statement? declStatement = decl
        .thisOrAncestorOfType<VariableDeclarationStatement>();
    if (declStatement == null) return false;

    // A declaration whose own initializer can throw (contains `await`) must
    // not be relocated past sibling statements it currently precedes when it
    // sits directly in the `try` block of a `TryStatement` that has a
    // `catch`/`finally` — moving it later would let those sibling statements'
    // side effects (e.g. HTTP status/header writes) run *before* the
    // possible throw instead of after, changing what the `catch`/`finally`
    // observes. See bugs/move_variable_closer_to_its_usage_false_positive_
    // throwing_await_before_header_writes.md.
    if (decl.initializer != null &&
        _containsAwait(decl.initializer!) &&
        _isDirectTryBodyWithHandler(declStatement)) {
      return false;
    }

    // An awaited initializer is an ordered side effect (e.g. a DB write);
    // relocating it past sibling statements reorders those effects.
    if (decl.initializer != null && _containsAwait(decl.initializer!)) {
      return false;
    }

    final List<Statement> statements = block.statements;
    final int declIndex = statements.indexOf(declStatement);
    final int useIndex = statements.indexOf(useStatement);
    if (declIndex < 0 || useIndex <= declIndex) return false;

    // A state snapshot: the initializer reads mutable state (a call or member
    // read) and an intervening statement awaits (so shared state can change
    // before the use). Moving it would capture the post-change state.
    if (decl.initializer != null &&
        _readsMutableState(decl.initializer!) &&
        statements
            .sublist(declIndex + 1, useIndex)
            .any(_statementContainsAwait)) {
      return false;
    }

    // A `setState` between declaration and use rebuilds the state the
    // initializer read (e.g. `hasFocus` before the focused widget is swapped
    // out), so the read must stay ahead of it.
    if (decl.initializer != null &&
        _readsMutableState(decl.initializer!) &&
        statements
            .sublist(declIndex + 1, useIndex)
            .any(_statementCallsSetState)) {
      return false;
    }

    // The maximal contiguous run of declaration statements containing
    // [decl] — its "load group". Membership in this run, not merely being a
    // declaration anywhere in the block, is what a legitimate batch sibling
    // requires.
    int groupStart = declIndex;
    while (groupStart > 0 && isDeclStatement[groupStart - 1]) {
      groupStart--;
    }
    int groupEnd = declIndex;
    while (groupEnd < statements.length - 1 && isDeclStatement[groupEnd + 1]) {
      groupEnd++;
    }

    int interveningCount = 0;
    for (int i = declIndex + 1; i < useIndex; i++) {
      if (isDeclStatement[i] && i >= groupStart && i <= groupEnd) {
        final VariableDeclarationStatement sibling =
            statements[i] as VariableDeclarationStatement;
        final bool siblingIsConsumed = sibling.variables.variables.any(
          (VariableDeclaration v) => consumedVars.contains(v.name.lexeme),
        );
        if (siblingIsConsumed) continue;
      } else {
        final List<String>? usedVars = useStatementVars[statements[i]];
        if (usedVars != null &&
            usedVars.any(
              (String name) => _declaredWithin(
                statements,
                isDeclStatement,
                name,
                groupStart,
                groupEnd,
              ),
            )) {
          continue;
        }
      }
      interveningCount++;
    }

    return interveningCount >= _minInterveningStatements;
  }

  /// Returns true when [name] is declared by one of the declaration
  /// statements in `statements[groupStart..groupEnd]` — i.e. it belongs to
  /// the same contiguous load group as the declaration currently being
  /// measured.
  bool _declaredWithin(
    List<Statement> statements,
    List<bool> isDeclStatement,
    String name,
    int groupStart,
    int groupEnd,
  ) {
    for (int i = groupStart; i <= groupEnd; i++) {
      if (!isDeclStatement[i]) continue;
      final VariableDeclarationStatement decl =
          statements[i] as VariableDeclarationStatement;
      if (decl.variables.variables.any((v) => v.name.lexeme == name)) {
        return true;
      }
    }
    return false;
  }

  /// True when [expression] contains a method call or member read, i.e. its
  /// value may depend on state that other statements can change.
  bool _readsMutableState(Expression expression) {
    final _StateReadFinder finder = _StateReadFinder();
    expression.accept(finder);
    return finder.found;
  }

  /// True when [statement] is itself a `setState(...)` call on this object. A
  /// `setState` buried in a callback runs later and orders nothing here.
  bool _statementCallsSetState(Statement statement) {
    if (statement is! ExpressionStatement) return false;
    final Expression e = statement.expression;
    if (e is! MethodInvocation || e.methodName.name != 'setState') return false;
    final Expression? target = e.target;
    return target == null || target is ThisExpression;
  }

  bool _statementContainsAwait(Statement statement) {
    final _AwaitFinder finder = _AwaitFinder();
    statement.accept(finder);
    return finder.found;
  }

  /// Returns true when [expression] itself contains an `await` — not one
  /// nested inside a closure, which runs on its own schedule and doesn't
  /// affect the ordering of statements in the enclosing block.
  bool _containsAwait(Expression expression) {
    final _AwaitFinder finder = _AwaitFinder();
    expression.accept(finder);
    return finder.found;
  }

  /// Returns true when [declStatement] is a direct child of the `try` block
  /// of a [TryStatement] that has at least one `catch` clause or a `finally`
  /// block — i.e. a handler that could observe side effects performed by
  /// statements between the declaration and wherever it might be moved.
  bool _isDirectTryBodyWithHandler(Statement declStatement) {
    final AstNode? parent = declStatement.parent;
    if (parent is! Block) return false;
    final AstNode? grandparent = parent.parent;
    if (grandparent is! TryStatement) return false;
    if (grandparent.body != parent) return false;
    return grandparent.catchClauses.isNotEmpty ||
        grandparent.finallyBlock != null;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        MoveDeclarationCloserFix(context: context),
  ];
}

/// Finds a top-level `await` expression, not descending into closures
/// (`FunctionExpression`) since an `await` inside a closure body runs when
/// that closure is later invoked, not as part of evaluating the declaration.
class _AwaitFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitAwaitExpression(AwaitExpression node) {
    found = true;
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not descend: an await inside a nested closure doesn't run inline.
  }
}

/// Finds a method call or member read (`a.b`, `a.b()`, `f()`) in an expression.
class _StateReadFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    found = true;
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    found = true;
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    found = true;
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    found = true;
  }

  /// A bare identifier (implicit `this` / static / top-level) that reads a
  /// mutable field or getter is a state read just like `this.field`.
  ///
  /// Bug fixed: `final int limit = _limit;` before awaits was reported
  /// because only the qualified forms above set [found], so the
  /// "state snapshot" guard never fired for a bare field. `this._limit`
  /// (a [PropertyAccess]) was already protected; the bare form was not.
  /// Locals and parameters are deliberately NOT state reads, so a
  /// local-to-local copy (`final b = a;`) is still reported.
  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    // Declaration names and pure write targets (`x = ...`) are not reads.
    if (node.inDeclarationContext() || !node.inGetterContext()) return;
    final Element? element = node.element;
    if (element is GetterElement) {
      final PropertyInducingElement variable = element.variable;
      // An explicitly declared getter computes its value, so it can change. A field's implicit getter is only mutable
      // when the field is neither final nor const; immutable fields cannot
      // change across an await.
      if (element.isOriginDeclaration ||
          !(variable.isFinal || variable.isConst)) {
        found = true;
      }
    } else if (element is FieldElement) {
      // Defensive: some resolution paths yield the field itself.
      if (!(element.isFinal || element.isConst)) found = true;
    } else if (element is TopLevelVariableElement) {
      if (!(element.isFinal || element.isConst)) found = true;
    }
  }
}

class _FirstUsageVisitor extends RecursiveAstVisitor<void> {
  _FirstUsageVisitor(this.variableNames, this.firstUsage);

  final Set<String> variableNames;
  final Map<String, SimpleIdentifier> firstUsage;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final String name = node.name;
    if (variableNames.contains(name) && !firstUsage.containsKey(name)) {
      // Skip the declaration's own name token; only real references count.
      final AstNode? parent = node.parent;
      if (!(parent is VariableDeclaration && parent.name == node.token)) {
        firstUsage[name] = node;
      }
    }
    super.visitSimpleIdentifier(node);
  }
}

/// Warns when a variable could be moved outside a loop.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: move_variable_outside_iteration
///
/// Example of **bad** code:
/// ```dart
/// for (int i = 0; i < 10; i++) {
///   final regex = RegExp(r'\d+');  // Created every iteration
///   print(regex.hasMatch('$i'));
/// }
/// ```
///
/// Example of **good** code:
/// ```dart
/// final regex = RegExp(r'\d+');
/// for (int i = 0; i < 10; i++) {
///   print(regex.hasMatch('$i'));
/// }
/// ```
class MoveVariableOutsideIterationRule extends SaropaLintRule {
  MoveVariableOutsideIterationRule() : super(code: _code);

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
    'move_variable_outside_iteration',
    '[move_variable_outside_iteration] Variable declared and assigned inside a loop body produces the same value on every iteration. Recreating the same object or computing the same expression repeatedly wastes CPU cycles and puts unnecessary pressure on the garbage collector. {v4}',
    correctionMessage:
        'Move the variable declaration above the loop so it is computed once and reused on each iteration, reducing allocation overhead and improving clarity.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // [writtenLocals] holds every local reassigned anywhere in the loop (the
    // updater, assignments, ++/--, the for-each variable). An initializer that
    // reads one of these is recomputed to a different value each pass on
    // purpose; hoisting it would freeze it at the first iteration's value and
    // break ancestor-walk / accumulator loops, so such declarations are skipped.
    void checkLoopBody(Statement body, Set<String> writtenLocals) {
      if (body is! Block) return;

      for (final Statement statement in body.statements) {
        if (statement is VariableDeclarationStatement) {
          for (final VariableDeclaration variable
              in statement.variables.variables) {
            final Expression? initializer = variable.initializer;
            if (initializer == null) continue;

            // Only "constant-shaped" initializers are candidates; among those,
            // suppress any that read a loop-mutated local (the data-flow guard).
            if (_isLoopInvariant(initializer) &&
                !_readsLoopMutatedLocal(initializer, writtenLocals)) {
              reporter.atToken(variable.name, code);
            }
          }
        }
      }
    }

    context.addForStatement((ForStatement node) {
      checkLoopBody(node.body, _collectLoopWrittenLocals(node));
    });

    context.addWhileStatement((WhileStatement node) {
      checkLoopBody(node.body, _collectLoopWrittenLocals(node));
    });

    context.addDoStatement((DoStatement node) {
      checkLoopBody(node.body, _collectLoopWrittenLocals(node));
    });
  }

  /// Names of locals written anywhere in [loop]: assignment targets, `++`/`--`
  /// operands, the for-each loop variable, and the `for` updater. Visiting the
  /// whole loop (body plus loop parts) over-collects into nested loops, which is
  /// safe — extra entries can only suppress, never produce, a diagnostic.
  Set<String> _collectLoopWrittenLocals(AstNode loop) {
    final _LoopWrittenLocalsCollector collector = _LoopWrittenLocalsCollector();
    loop.accept(collector);
    return collector.writtenNames;
  }

  /// True when [initializer] reads any local that the loop reassigns, meaning
  /// its value is not loop-invariant despite its constant-looking shape.
  bool _readsLoopMutatedLocal(
    Expression initializer,
    Set<String> writtenLocals,
  ) {
    if (writtenLocals.isEmpty) return false;
    final _ReadLocalsCollector collector = _ReadLocalsCollector();
    initializer.accept(collector);
    return collector.readNames.any(writtenLocals.contains);
  }

  bool _isLoopInvariant(Expression expr) {
    // Check for common loop-invariant patterns
    if (expr is InstanceCreationExpression) {
      // Constructor calls with only literal arguments
      for (final Argument arg in expr.argumentList.arguments) {
        if (!_isConstant(arg.argumentExpression)) return false;
      }
      return true;
    }

    if (expr is MethodInvocation) {
      // Static method calls with constant args
      final Expression? target = expr.target;
      if (target is SimpleIdentifier) {
        final String name = target.name;
        // Check if it's a type name (static call)
        if (name.isNotEmpty && name[0] == name[0].toUpperCase()) {
          for (final Argument arg in expr.argumentList.arguments) {
            if (!_isConstant(arg.argumentExpression)) return false;
          }
          return true;
        }
      }
    }

    return false;
  }

  bool _isConstant(Argument expr) {
    if (expr is Literal) return true;
    if (expr is NamedArgument) return _isConstant(expr.argumentExpression);
    return false;
  }
}

/// Collects the names of locals that are written (reassigned) within a loop.
///
/// Used by [MoveVariableOutsideIterationRule] to detect initializers whose
/// value changes each iteration because they read a mutated local.
class _LoopWrittenLocalsCollector extends RecursiveAstVisitor<void> {
  final Set<String> writtenNames = <String>{};

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    // `x = ...`, `x += ...`, etc. — the left-hand identifier is reassigned.
    final Expression lhs = node.leftHandSide;
    if (lhs is SimpleIdentifier) writtenNames.add(lhs.name);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    // Only `x++` / `x--` mutate; `x!` does not.
    if (node.operator.lexeme == '++' || node.operator.lexeme == '--') {
      final Expression operand = node.operand;
      if (operand is SimpleIdentifier) writtenNames.add(operand.name);
    }
    super.visitPostfixExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    // Only `++x` / `--x` mutate; `-x`, `!x`, `~x` do not.
    if (node.operator.lexeme == '++' || node.operator.lexeme == '--') {
      final Expression operand = node.operand;
      if (operand is SimpleIdentifier) writtenNames.add(operand.name);
    }
    super.visitPrefixExpression(node);
  }

  @override
  void visitDeclaredIdentifier(DeclaredIdentifier node) {
    // The for-each loop variable takes a new value on every iteration.
    writtenNames.add(node.name.lexeme);
    super.visitDeclaredIdentifier(node);
  }

  @override
  void visitForEachPartsWithIdentifier(ForEachPartsWithIdentifier node) {
    // `for (existingVar in items)` rebinds an existing local each iteration.
    writtenNames.add(node.identifier.name);
    super.visitForEachPartsWithIdentifier(node);
  }
}

/// Collects the names of locals read by an expression, ignoring property names,
/// method names, named-argument labels, and declarations so only genuine value
/// reads are counted.
class _ReadLocalsCollector extends RecursiveAstVisitor<void> {
  final Set<String> readNames = <String>{};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (!node.inDeclarationContext() && !_isMemberOrLabel(node)) {
      readNames.add(node.name);
    }
    super.visitSimpleIdentifier(node);
  }

  // The trailing identifier of `a.b`, the method name of `a.foo()`, and a named
  // argument's label are not value reads of a local — exclude them.
  bool _isMemberOrLabel(SimpleIdentifier node) {
    final AstNode? parent = node.parent;
    if (parent is PropertyAccess && parent.propertyName == node) return true;
    if (parent is PrefixedIdentifier && parent.identifier == node) return true;
    if (parent is MethodInvocation && parent.methodName == node) return true;
    if (parent is Label) return true;
    return false;
  }
}

/// Warns when a class overrides == but not the parent's ==.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// class Parent {
///   @override
///   bool operator ==(Object other) => other is Parent;
/// }
/// class Child extends Parent {
///   @override
///   bool operator ==(Object other) =>
///       other is Child;  // Doesn't call super or check Parent equality
/// }
/// ```
class UseExistingDestructuringRule extends SaropaLintRule {
  UseExistingDestructuringRule() : super(code: _code);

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
    'use_existing_destructuring',
    '[use_existing_destructuring] Property accessed through the original object despite an existing destructured variable that already holds the same value. The redundant access obscures the data flow and ignores the destructuring that was set up to simplify property access. {v5}',
    correctionMessage:
        'Replace the property access with the destructured variable name. This communicates that the value was already extracted and avoids redundant lookups.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      final Map<String, Set<String>> destructuredVars = <String, Set<String>>{};

      for (final Statement statement in node.statements) {
        // Find pattern variable declarations
        if (statement is PatternVariableDeclarationStatement) {
          final PatternVariableDeclaration decl = statement.declaration;
          final Expression initializer = decl.expression;
          final DartPattern pattern = decl.pattern;

          if (initializer is SimpleIdentifier) {
            final String sourceName = initializer.name;
            final Set<String> fields = <String>{};

            // Extract field names from pattern
            pattern.visitChildren(_PatternFieldCollector(fields));

            if (fields.isNotEmpty) {
              destructuredVars[sourceName] = fields;
            }
          }
        }

        // Check for property accesses on destructured sources
        statement.visitChildren(
          _DestructuredPropertyAccessChecker(destructuredVars, reporter, _code),
        );
      }
    });
  }
}

class _PatternFieldCollector extends RecursiveAstVisitor<void> {
  _PatternFieldCollector(this.fields);

  final Set<String> fields;

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    fields.add(node.name.lexeme);
    super.visitDeclaredVariablePattern(node);
  }

  @override
  void visitPatternField(PatternField node) {
    final PatternFieldName? name = node.name;
    if (name != null && name.name != null) {
      fields.add(name.name!.lexeme);
    }
    super.visitPatternField(node);
  }
}

class _DestructuredPropertyAccessChecker extends RecursiveAstVisitor<void> {
  _DestructuredPropertyAccessChecker(
    this.destructuredVars,
    this.reporter,
    this.code,
  );

  final Map<String, Set<String>> destructuredVars;
  final SaropaDiagnosticReporter reporter;
  final LintCode code;

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final Expression? target = node.target;
    if (target is SimpleIdentifier) {
      final Set<String>? fields = destructuredVars[target.name];
      if (fields != null && fields.contains(node.propertyName.name)) {
        reporter.atNode(node);
      }
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    final Set<String>? fields = destructuredVars[node.prefix.name];
    if (fields != null && fields.contains(node.identifier.name)) {
      reporter.atNode(node);
    }
    super.visitPrefixedIdentifier(node);
  }
}

/// Visitor that detects if an expression contains any method or function
/// invocation. Used to avoid treating "same source" as "same value" when
/// the expression can produce different values (e.g. Random().nextDouble()).
///
/// Does not call [super] after setting [hasInvocation] to avoid unnecessary
/// descent; one invocation is enough to exclude the initializer.
class _InvocationPresenceVisitor extends RecursiveAstVisitor<void> {
  bool hasInvocation = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    hasInvocation = true;
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    hasInvocation = true;
  }
}

/// Returns true if [expression] contains any MethodInvocation or
/// FunctionExpressionInvocation. Such expressions may produce different
/// values or have side effects, so they are not treated as duplicate-by-source.
bool _expressionContainsInvocation(Expression expression) {
  final visitor = _InvocationPresenceVisitor();
  expression.visitChildren(visitor);
  return visitor.hasInvocation;
}

/// Well-known RNG method names (dart:math Random and common variants).
/// Used to exclude same-source initializers that produce different values per call.
const Set<String> _rngMethodNames = <String>{
  'nextDouble',
  'nextInt',
  'nextBool',
  'next',
};

/// Common variable names used for Random (or RNG) instances.
/// Heuristic: receiver with one of these names calling an RNG method is excluded.
const Set<String> _rngReceiverNames = <String>{'rng', 'random', 'rand', 'rnd'};

/// Type names that indicate an RNG (any library), so projects can have their
/// own Random/RNG classes or re-exports without being treated as duplicates.
const Set<String> _rngTypeNames = <String>{
  'Random',
  'RNG',
  'RandomNumberGenerator',
};

/// Returns true if [type] looks like an RNG type: any [InterfaceType] whose
/// name is [Random], `RNG`, or `RandomNumberGenerator` from any library.
/// Covers dart:math [Random] and project-specific overloads or custom RNG types.
bool _isRngLikeType(DartType? type) {
  if (type is! InterfaceType) return false;
  final String? name = type.element.name;
  return name != null && _rngTypeNames.contains(name);
}

/// Visitor that detects if an expression uses Random (or RNG-like) APIs.
/// Used to exclude such initializers from duplicate detection: same source
/// (e.g. `rng.nextDouble()`) evaluates to different values each time.
class _RandomPresenceVisitor extends RecursiveAstVisitor<void> {
  bool hasRandomOrRngUsage = false;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final DartType? type = node.constructorName.type.type ?? node.staticType;
    if (_isRngLikeType(type)) {
      hasRandomOrRngUsage = true;
      return;
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String methodName = node.methodName.name;
    if (!_rngMethodNames.contains(methodName)) {
      super.visitMethodInvocation(node);
      return;
    }
    final Expression? target = node.target;
    if (target != null) {
      final DartType? receiverType = target.staticType;
      if (_isRngLikeType(receiverType)) {
        hasRandomOrRngUsage = true;
        return;
      }
      if (target is SimpleIdentifier &&
          _rngReceiverNames.contains(target.name)) {
        hasRandomOrRngUsage = true;
        return;
      }
    }
    super.visitMethodInvocation(node);
  }
}

/// Returns true if [expression] uses Random or RNG-like APIs: any type named
/// [Random], `RNG`, or `RandomNumberGenerator` (from any library), or a
/// variable named like an RNG (rng, random, rand, rnd) calling nextDouble/
/// nextInt/nextBool/next. Such initializers are excluded from duplicate
/// detection because each evaluation yields a different value.
bool _expressionUsesRandomOrRng(Expression expression) {
  final visitor = _RandomPresenceVisitor();
  expression.visitChildren(visitor);
  return visitor.hasRandomOrRngUsage;
}

/// Warns when a new variable is created that duplicates an existing one.
///
/// **For developers:**
///
/// **Detection:** Redundant variable declarations within the same block are
/// detected by comparing initializer source code (`toSource`). Only
/// initializers that are not literals and not simple identifiers are
/// considered. Registry: `addBlock`; runs once per block; single pass over
/// [Block.statements]; no recursion.
///
/// **Exclusions (false positive avoidance):** The following are excluded from
/// duplicate detection so that same-source initializers are not reported when
/// they can evaluate to different values or have side effects:
///
/// 1. **Any invocation:** Initializers whose AST contains a [MethodInvocation]
///    or [FunctionExpressionInvocation] (e.g. [DateTime.now], getters with side
///    effects). Same source can evaluate to different values per call.
///
/// 2. **Random / RNG usage:** Initializers that use Random or RNG-like APIs:
///    - Any type named [Random], `RNG`, or `RandomNumberGenerator` from any
///      library (dart:math [Random] or project overloads/custom RNG types).
///    - Instance methods `nextDouble`, `nextInt`, `nextBool`, `next` on such
///      a type, or on a variable with a common RNG-like name (rng, random,
///      rand, rnd). Each call yields a different value.
///
/// **Impact:** medium (maintainability). **Cost:** low (block-scoped, one
/// visitor per candidate initializer).
///
/// **Heuristic:** "Contains any invocation" is conservative: some pure
/// getters may be excluded. RNG type names are a heuristic; see
/// CONTRIBUTING.md § Avoiding False Positives.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Example of **bad** code:
/// ```dart
/// final name = user.name;
/// final userName = user.name;  // Redundant
/// print('$name, $userName');
/// ```
///
/// Example of **good** code:
/// ```dart
/// final name = user.name;
/// print('$name, $name');
/// ```
///
/// Same-source initializers that contain invocations are not reported:
/// ```dart
/// final x = 0.2 + rng.nextDouble() * 0.6;
/// final y = 0.2 + rng.nextDouble() * 0.6;  // OK: different values per call
/// ```
///
/// Same-source initializers that use Random or RNG are also not reported:
/// ```dart
/// final a = Random().nextInt(10);
/// final b = Random().nextInt(10);  // OK: each call yields a different value
/// ```
class UseExistingVariableRule extends SaropaLintRule {
  UseExistingVariableRule() : super(code: _code);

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
    'use_existing_variable',
    '[use_existing_variable] New variable created with the same value as an existing in-scope variable. The duplicate adds an unnecessary name to the scope, increases cognitive load, and risks divergence if one copy is later modified while the other is not. {v4}',
    correctionMessage:
        'Reference the existing variable directly instead of creating a new one. If a different name is needed for clarity, consider renaming the original.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block node) {
      final Map<String, Token> expressionToVariable = <String, Token>{};

      for (final Statement statement in node.statements) {
        if (statement is VariableDeclarationStatement) {
          for (final VariableDeclaration variable
              in statement.variables.variables) {
            final Expression? initializer = variable.initializer;
            if (initializer == null) continue;

            // Skip literals and simple values
            if (initializer is Literal) continue;
            if (initializer is SimpleIdentifier) continue;

            // Skip initializers that contain invocations; same source can
            // produce different values (e.g. rng.nextDouble(), DateTime.now()).
            if (_expressionContainsInvocation(initializer)) continue;

            // Skip initializers that use Random or RNG: each call yields a
            // different value (e.g. rng.nextDouble(), Random().nextInt(10)).
            if (_expressionUsesRandomOrRng(initializer)) continue;

            final String exprSource = initializer.toSource();

            if (expressionToVariable.containsKey(exprSource)) {
              // This expression was already assigned to another variable
              reporter.atToken(variable.name, code);
            } else {
              expressionToVariable[exprSource] = variable.name;
            }
          }
        }
      }
    });
  }
}

/// Warns when a `late` field is assigned exactly once, suggesting `late final`.
///
/// Since: v2.3.7 | Updated: v17.15.1 | Rule version: v4
///
/// Reported only when the single assignment is an inline initializer or sits in
/// a constructor or `initState`: any other method may run again.
///
/// A `late` field that is only ever assigned once is a candidate for
/// `late final`, which catches accidental reassignment at compile time
/// instead of leaving the field open to silent mutation.
///
/// A method that assigns the field is treated as an additional call site
/// (not just its own literal `field = ...` statement) when called from more
/// than one place, or when referenced anywhere as a bare tear-off (e.g.
/// `setState(_initFutures)`) — a tear-off's true runtime call count can't be
/// bounded statically, so the field is exempted rather than risking a
/// `late final` suggestion that would crash with `LateInitializationError`
/// the next time the callback runs.
///
/// **BAD:**
/// ```dart
/// class _ExampleState extends State<Example> {
///   late Future<int> dataFuture; // Assigned exactly once — flag it
///   void initState() {
///     super.initState();
///     dataFuture = Future<int>.value(1);
///   }
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _ExampleState extends State<Example> {
///   // Reassigned every time _refresh() runs, including via the tear-off
///   // passed to setState() below, so late final would crash on refresh.
///   late Future<int> dataFuture;
///   void initState() {
///     super.initState();
///     _refresh();
///   }
///
///   void _refresh() {
///     dataFuture = Future<int>.value(1);
///   }
///
///   void onRefreshPressed() {
///     setState(_refresh); // Tear-off — exempts dataFuture from the rule
///   }
/// }
/// ```
class PreferLateFinalRule extends SaropaLintRule {
  PreferLateFinalRule() : super(code: _code);

  /// Code quality improvement - prevents accidental mutation.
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
    'prefer_late_final',
    '[prefer_late_final] Late variable is never reassigned after its initial assignment, so it can be declared as late final for stronger immutability guarantees. {v4}',
    correctionMessage:
        'Change late to late final so that any accidental reassignment is caught at compile time, preventing unintended state mutations.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddLateFinalFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addClassDeclaration((ClassDeclaration node) {
      // Find late non-final fields
      final List<_LateFinalFieldInfo> lateFields = <_LateFinalFieldInfo>[];

      for (final ClassMember member in node.bodyMembers) {
        if (member is FieldDeclaration) {
          final VariableDeclarationList fields = member.fields;
          if (fields.lateKeyword != null && !fields.isFinal) {
            for (final VariableDeclaration variable in fields.variables) {
              lateFields.add(
                _LateFinalFieldInfo(
                  name: variable.name.lexeme,
                  declaration: variable,
                  field: member,
                ),
              );
            }
          }
        }
      }

      if (lateFields.isEmpty) return;

      // Count assignments to each late field
      // Include inline initializers as the first assignment
      final Map<String, int> assignmentCounts = <String, int>{};
      for (final _LateFinalFieldInfo field in lateFields) {
        // If field has inline initializer, count starts at 1
        final bool hasInitializer = field.declaration.initializer != null;
        assignmentCounts[field.name] = hasInitializer ? 1 : 0;
      }

      // Track which methods assign to which fields, so we can check
      // if those methods are called from multiple sites
      final Map<String, Set<String>> methodFieldAssignments =
          <String, Set<String>>{};

      // Fields assigned somewhere that can run more than once. Counting
      // assignment sites is not counting executions: one site in `paint()` or
      // in a loop runs again and again, and `late final` would then throw
      // LateInitializationError.
      final Set<String> repeatable = <String>{};

      // Visit all methods to count assignments
      for (final ClassMember member in node.bodyMembers) {
        if (member is MethodDeclaration) {
          final _LateFinalAssignmentCounterVisitor visitor =
              _LateFinalAssignmentCounterVisitor(assignmentCounts);
          member.body.visitChildren(visitor);
          // Only `initState` is guaranteed by the framework to run once.
          repeatable.addAll(
            member.name.lexeme == 'initState'
                ? visitor.repeatedFields
                : visitor.assignedFields,
          );

          if (visitor.assignedFields.isNotEmpty) {
            methodFieldAssignments[member.name.lexeme] = visitor.assignedFields;
          }
        }
        if (member is ConstructorDeclaration) {
          if (member.body is BlockFunctionBody) {
            final _LateFinalAssignmentCounterVisitor visitor =
                _LateFinalAssignmentCounterVisitor(assignmentCounts);
            member.body.visitChildren(visitor);
            // A loop or callback inside a constructor can still repeat.
            repeatable.addAll(visitor.repeatedFields);
          }
          // Count initializer list assignments
          for (final ConstructorInitializer initializer
              in member.initializers) {
            if (initializer is ConstructorFieldInitializer) {
              final String fieldName = initializer.fieldName.name;
              if (assignmentCounts.containsKey(fieldName)) {
                assignmentCounts[fieldName] =
                    (assignmentCounts[fieldName] ?? 0) + 1;
              }
            }
          }
        }
      }

      // Adjust counts for methods called from multiple sites.
      // A single assignment in a method called N times means the field
      // is effectively assigned N times at runtime.
      _adjustForMethodCallSites(node, methodFieldAssignments, assignmentCounts);

      // Report fields that are assigned exactly once
      // Skip never-assigned fields (count == 0) - those are bugs, not candidates
      for (final _LateFinalFieldInfo field in lateFields) {
        final int count = assignmentCounts[field.name] ?? 0;
        if (count == 1 && !repeatable.contains(field.name)) {
          reporter.atNode(field.declaration, code);
        }
      }
    });
  }

  /// Counts how many times each assigning method is called within the class.
  /// If a method that assigns to a late field is called from N > 1 sites,
  /// adds (N - 1) to the field's assignment count since the AST visitor
  /// already counted the assignment node once.
  static void _adjustForMethodCallSites(
    ClassDeclaration node,
    Map<String, Set<String>> methodFieldAssignments,
    Map<String, int> assignmentCounts,
  ) {
    if (methodFieldAssignments.isEmpty) return;

    final Map<String, int> methodCallCounts = <String, int>{
      for (final String name in methodFieldAssignments.keys) name: 0,
    };

    final _LateFinalMethodCallCounterVisitor callVisitor =
        _LateFinalMethodCallCounterVisitor(methodCallCounts);

    // Every class member, not just method/constructor bodies: a tear-off in a
    // field initializer (`final VoidCallback _retry = _loadUser;`) or in a
    // constructor's initializer list is just as unbounded a call site as one
    // inside a body, and missing it let `prefer_late_final` recommend the
    // change that throws `LateInitializationError` at run time.
    for (final ClassMember member in node.bodyMembers) {
      member.visitChildren(callVisitor);
    }

    for (final MapEntry<String, Set<String>> entry
        in methodFieldAssignments.entries) {
      // A method torn off as a value (e.g. `setState(_initFutures)`) may be
      // invoked any number of times through that callback, so its true call
      // count is not statically knowable from the declaration site. Bail out
      // of the arithmetic adjustment entirely for fields it assigns rather
      // than folding an unbounded count into `callCount - 1`.
      if (callVisitor.tornOffMethods.contains(entry.key)) {
        for (final String fieldName in entry.value) {
          assignmentCounts[fieldName] = (assignmentCounts[fieldName] ?? 0) + 1;
        }
        continue;
      }
      final int callCount = methodCallCounts[entry.key] ?? 0;
      if (callCount > 1) {
        for (final String fieldName in entry.value) {
          assignmentCounts[fieldName] =
              (assignmentCounts[fieldName] ?? 0) + (callCount - 1);
        }
      }
    }
  }
}

class _LateFinalFieldInfo {
  const _LateFinalFieldInfo({
    required this.name,
    required this.declaration,
    required this.field,
  });

  final String name;
  final VariableDeclaration declaration;
  final FieldDeclaration field;
}

/// Counts writes to the tracked late fields inside one member body and
/// records which fields are written in a way that can run more than once.
class _LateFinalAssignmentCounterVisitor extends RecursiveAstVisitor<void> {
  _LateFinalAssignmentCounterVisitor(this.counts);

  final Map<String, int> counts;

  /// Fields that were assigned in the visited scope.
  final Set<String> assignedFields = <String>{};

  /// Fields assigned inside a loop or closure, which may execute many times
  /// even when the enclosing member runs once.
  final Set<String> repeatedFields = <String>{};

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    _recordWrite(node.leftHandSide, node, node.writeElement);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    // Bug fix: `++_c` / `--_c` reassign the field but were not counted, so a
    // field incremented elsewhere was still offered `late final`.
    if (node.operator.type.isIncrementOperator) {
      _recordWrite(node.operand, node, node.writeElement);
    }
    super.visitPrefixExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    // Same bug fix as [visitPrefixExpression] for `_c++` / `_c--`.
    if (node.operator.type.isIncrementOperator) {
      _recordWrite(node.operand, node, node.writeElement);
    }
    super.visitPostfixExpression(node);
  }

  /// Counts a write of [target] (made by [write]) when it targets one of the
  /// tracked late fields.
  ///
  /// Only `_c = v` and `this._c = v` are "plain" first assignments. Every
  /// other write form (`++`/`--`, a cascade `this.._c = v`, another
  /// instance's `o._c = v`) is counted AND marked repeatable: those are the
  /// shapes that previously went uncounted, and none of them is a one-time
  /// initialization the `late final` fix could rely on.
  void _recordWrite(Expression target, AstNode write, Element? element) {
    final String? fieldName = _writtenName(target, element);
    if (fieldName == null || !counts.containsKey(fieldName)) return;
    counts[fieldName] = (counts[fieldName] ?? 0) + 1;
    assignedFields.add(fieldName);
    final bool isPlain =
        write is AssignmentExpression &&
        (target is SimpleIdentifier ||
            (target is PropertyAccess && target.target is ThisExpression));
    if (!isPlain || _canRepeat(write)) repeatedFields.add(fieldName);
  }

  /// The field name [target] writes, preferring the resolved [element]: a
  /// setter or field reports its variable's name, a local of the same name
  /// reports nothing. Unresolved code falls back to the syntactic member
  /// name of `_c`, `this._c`, `o._c` or the cascade section `.._c`.
  static String? _writtenName(Expression target, Element? element) {
    if (element is SetterElement) return element.variable.name;
    if (element is FieldElement) return element.name;
    // A resolved non-field write (a local or parameter that shadows the
    // field) never touches the field.
    if (element != null) return null;
    return switch (target) {
      SimpleIdentifier() => target.name,
      PrefixedIdentifier() => target.identifier.name,
      PropertyAccess() => target.propertyName.name,
      _ => null,
    };
  }
}

/// True when a loop or closure sits between [node] and its class member.
///
/// Why: a write there can execute many times even when the member itself
/// runs once (an `initState` loop, a listener registered in a constructor),
/// and `late final` would then throw LateInitializationError.
bool _canRepeat(AstNode node) {
  AstNode? current = node.parent;
  while (current != null && current is! ClassMember) {
    if (current is ForStatement ||
        current is ForElement ||
        current is WhileStatement ||
        current is DoStatement ||
        current is FunctionExpression) {
      return true;
    }
    current = current.parent;
  }
  return false;
}

/// Counts calls to specific methods within a class body.
///
/// Used by [PreferLateFinalRule] to detect when a method that assigns
/// to a late field is called from multiple sites, making the field
/// effectively reassigned at runtime.
class _LateFinalMethodCallCounterVisitor extends RecursiveAstVisitor<void> {
  _LateFinalMethodCallCounterVisitor(this.counts);

  final Map<String, int> counts;

  /// Tracked method names seen used as a bare tear-off (e.g. passed as a
  /// callback: `setState(_initFutures)`) rather than invoked directly.
  /// A tear-off's runtime call count can't be bounded from the declaration
  /// site, so callers must treat these as "called more than once" rather
  /// than relying on [counts] for these methods.
  final Set<String> tornOffMethods = <String>{};

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final String methodName = node.methodName.name;
    if (counts.containsKey(methodName)) {
      final Expression? target = node.target;
      // Only count calls on this instance (implicit or explicit this)
      if (target == null || target is ThisExpression) {
        counts[methodName] = (counts[methodName] ?? 0) + 1;
      }
    }

    super.visitMethodInvocation(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    // Skip the identifier when it IS the invocation's method name - that
    // case is already handled by visitMethodInvocation above and is not a
    // tear-off reference.
    final AstNode? parent = node.parent;
    if (parent is MethodInvocation && parent.methodName == node) {
      super.visitSimpleIdentifier(node);
      return;
    }
    if (counts.containsKey(node.name) && node.element is MethodElement) {
      tornOffMethods.add(node.name);
    }
    super.visitSimpleIdentifier(node);
  }
}

/// Returns true if the declaration is `late final` with all variables having
/// inline initializers. Such fields use lazy evaluation and cannot throw
/// [LateInitializationError] — the initializer runs on first access.
bool _allVariablesHaveInitializers(VariableDeclarationList fields) {
  if (!fields.isFinal) return false;
  return fields.variables.every(
    (VariableDeclaration v) => v.initializer != null,
  );
}

/// Warns when late is used for a value that could simply be nullable.
///
/// Since: v2.3.7 | Updated: v4.13.0 | Rule version: v4
///
/// Using `late` for optional values that might not be initialized is risky.
/// A nullable type with null checks is safer and more explicit.
///
/// Exempts `late final` fields with inline initializers, where `late`
/// provides lazy evaluation rather than deferred assignment.
///
/// **BAD:**
/// ```dart
/// class UserProfile {
///   late String? avatarUrl; // late for nullable is redundant
///   late User user; // Might never be set - crash risk
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class UserProfile {
///   String? avatarUrl; // Simply nullable
///   User? user; // Null-safe access
///   late final Stream<bool>? stream = _init(); // OK: lazy evaluation
/// }
/// ```
class AvoidLateForNullableRule extends SaropaLintRule {
  AvoidLateForNullableRule() : super(code: _code);

  /// Crash path - accessing before assignment throws LateInitializationError.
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
    'avoid_late_for_nullable',
    '[avoid_late_for_nullable] Nullable type declared with late keyword. Since the type already accepts null, the late keyword adds no initialization safety and instead introduces a hidden crash path: accessing the variable before assignment throws LateInitializationError rather than returning null. {v4}',
    correctionMessage:
        'Remove the late keyword and rely on the nullable type (T?) with null checks. The variable will default to null until explicitly assigned, which is safer and more predictable.',
    // SEV-01 (downgraded from ERROR): latent footgun (LateInit on misuse), not broken-now code.
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveLateKeywordFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFieldDeclaration((FieldDeclaration node) {
      final VariableDeclarationList fields = node.fields;
      if (fields.lateKeyword == null) return;

      // Exempt: late final with inline initializer — late provides lazy
      // evaluation, not deferred assignment. No LateInitializationError risk.
      if (_allVariablesHaveInitializers(fields)) return;

      // Check if type is nullable
      final TypeAnnotation? typeAnnotation = fields.type;
      if (typeAnnotation == null) return;

      // Check outer type nullability via AST question token
      if (isOuterTypeNullable(typeAnnotation)) {
        reporter.atNode(node);
      }
    });

    context.addVariableDeclarationStatement((node) {
      final VariableDeclarationList variables = node.variables;
      if (variables.lateKeyword == null) return;

      // Exempt: late final with inline initializer
      if (_allVariablesHaveInitializers(variables)) return;

      final TypeAnnotation? typeAnnotation = variables.type;
      if (typeAnnotation == null) return;

      // Check outer type nullability via AST question token
      if (isOuterTypeNullable(typeAnnotation)) {
        for (final VariableDeclaration variable in variables.variables) {
          reporter.atNode(variable);
        }
      }
    });
  }
}

// =============================================================================
// prefer_late_lazy_initialization
// =============================================================================

/// Suggests late for expensive lazy initialization.
///
/// Eagerly initializing rarely-used fields wastes memory and startup time.
/// Use late for fields that are only used on certain code paths.
///
/// **Bad:** final heavy = Expensive(); at field level when rarely used.
///
/// **Good:** late final heavy = Expensive(); or initialize in method when needed.
class PreferLateLazyInitializationRule extends SaropaLintRule {
  PreferLateLazyInitializationRule() : super(code: _code);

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
    'prefer_late_lazy_initialization',
    '[prefer_late_lazy_initialization] Field has non-const constructor '
        'initializer. Consider late if this field is rarely used.',
    correctionMessage:
        'Use late for lazy initialization when the field is not always used.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addFieldDeclaration((FieldDeclaration node) {
      if (node.fields.isLate) return;
      if (node.fields.isConst) return;
      final TypeAnnotation? type = node.fields.type;
      if (type == null) return;
      for (final VariableDeclaration variable in node.fields.variables) {
        final Expression? init = variable.initializer;
        if (init is! InstanceCreationExpression) continue;
        if (init.constructorName.type.typeArguments != null) continue;
        reporter.atNode(variable);
        return;
      }
    });
  }
}
