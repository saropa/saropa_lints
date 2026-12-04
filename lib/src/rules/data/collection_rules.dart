// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:meta/meta.dart';

import '../../guard_proof_utils.dart';
import '../../fixes/collection/add_const_to_list_item_fix.dart';
import '../../fixes/collection/add_for_loop_increment_comment_fix.dart';
import '../../fixes/collection/remove_duplicate_collection_element_fix.dart';
import '../../fixes/collection/remove_duplicate_map_entry_fix.dart';
import '../../fixes/collection/replace_from_with_of_fix.dart';
import '../../fixes/collection/replace_with_where_or_null_fix.dart';
import '../../fixes/collection/use_contains_key_fix.dart';
import '../../fixes/collection/use_last_fix.dart';
import '../../fixes/collection/use_where_or_null_fix.dart';
import '../../early_exit_guard_utils.dart';
import '../../fixes/collection/prefer_add_all_fix.dart';
import '../../fixes/collection/use_null_aware_element_fix.dart';
import '../../saropa_lint_rule.dart';
import '../../fixes/collection/use_contains_fix.dart';
import '../../fixes/collection/replace_unnecessary_collection_wrapper_fix.dart';
import '../../fixes/collection/use_first_fix.dart';

/// Warns when comparing collections using == operator.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: no_collection_equality, use_deep_equals
///
/// Collections (List, Set, Map) use reference equality by default,
/// not value equality. Use listEquals, setEquals, or mapEquals instead.
///
/// Example of **bad** code:
/// ```dart
/// if (list1 == list2) {}  // Reference equality, not content
/// ```
///
/// Example of **good** code:
/// ```dart
/// import 'package:collection/collection.dart';
/// if (listEquals(list1, list2)) {}
/// // or
/// if (const DeepCollectionEquality().equals(list1, list2)) {}
/// ```
///
/// **Quick fix available:** Adds a comment to flag for manual review.
class AvoidCollectionEqualityChecksRule extends SaropaLintRule {
  AvoidCollectionEqualityChecksRule() : super(code: _code);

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
    'avoid_collection_equality_checks',
    '[avoid_collection_equality_checks] Comparing collections with == uses reference equality. This can cause false positives/negatives, leading to logic errors and unexpected app behavior. Collections (List, Set, Map) use reference equality by default, not value equality. Use listEquals, setEquals, or mapEquals instead. {v5}',
    correctionMessage:
        'Use listEquals, setEquals, mapEquals, or DeepCollectionEquality. Verify the change works correctly with existing tests and add coverage for the new behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  // dart:collection types that have no `isDartCoreX` predicate. Matched by
  // EXACT name (optionally generic) rather than prefix, so a user model whose
  // name merely starts with one of these (`QueueItem`, `LinkedListNode`) is not
  // misclassified.
  static const Set<String> _namedCollectionTypes = <String>{
    'Queue',
    'LinkedList',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      if (node.operator.type != TokenType.EQ_EQ &&
          node.operator.type != TokenType.BANG_EQ) {
        return;
      }

      final DartType? leftType = node.leftOperand.staticType;
      final DartType? rightType = node.rightOperand.staticType;

      // Allow null checks - comparing collection to null is valid
      if (leftType == null || rightType == null) {
        return;
      }

      // Only report if both sides are collections (actual collection comparison)
      if (_isCollectionType(leftType) && _isCollectionType(rightType)) {
        reporter.atNode(node);
      }
    });
  }

  bool _isCollectionType(DartType? type) {
    if (type == null) return false;
    // Resolved-element checks, NOT a display-name prefix. The old
    // `getDisplayString().startsWith('Map'|'List'|'Set'|...)` misclassified any
    // user model whose class name began with a collection keyword
    // (`MapClusterModel`, `ListTileData`, `SetupConfig`) as a collection, so a
    // plain reference comparison of two models was flagged.
    if (type.isDartCoreList ||
        type.isDartCoreSet ||
        type.isDartCoreMap ||
        type.isDartCoreIterable) {
      return true;
    }
    final String name = type.getDisplayString();
    final String bare = name.endsWith('?')
        ? name.substring(0, name.length - 1)
        : name;
    for (final String c in _namedCollectionTypes) {
      if (bare == c || bare.startsWith('$c<')) return true;
    }
    return false;
  }
}

/// Warns when duplicate keys are used in a map literal.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: no_duplicate_keys, map_duplicate_key
///
/// Example of **bad** code:
/// ```dart
/// final map = {'a': 1, 'b': 2, 'a': 3};
/// ```
///
/// Example of **good** code:
/// ```dart
/// final map = {'a': 1, 'b': 2, 'c': 3};
/// ```
class AvoidDuplicateMapKeysRule extends SaropaLintRule {
  AvoidDuplicateMapKeysRule() : super(code: _code);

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
    'avoid_duplicate_map_keys',
    '[avoid_duplicate_map_keys] Duplicate key in map literal silently overwrites the earlier value, causing data loss and unpredictable behavior. Only the last value assigned to the key will persist in the resulting map. {v4}',
    correctionMessage:
        'Remove the duplicate key entry or rename it to a unique key to preserve all intended values.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      if (!node.isMap) return;

      final Set<String> seenKeys = <String>{};
      for (final CollectionElement element in node.elements) {
        if (element is MapLiteralEntry) {
          final String keySource = element.key.toSource();
          if (seenKeys.contains(keySource)) {
            reporter.atNode(element.key, code);
          } else {
            seenKeys.add(keySource);
          }
        }
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveDuplicateMapEntryFix(context: context),
  ];
}

/// Warns when .keys.contains() is used instead of .containsKey().
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: use_contains_key, no_keys_contains
///
/// Example of **bad** code:
/// ```dart
/// if (map.keys.contains(key)) { ... }
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (map.containsKey(key)) { ... }
/// ```
///
/// **Quick fix available:** Replaces with `map.containsKey(key)`.
class AvoidMapKeysContainsRule extends SaropaLintRule {
  AvoidMapKeysContainsRule() : super(code: _code);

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
    'avoid_map_keys_contains',
    '[avoid_map_keys_contains] Calling .keys.contains() allocates an iterable of all keys and performs a linear search, while .containsKey() uses the map hash table for O(1) lookup. This wastes memory and CPU cycles on every call. {v6}',
    correctionMessage:
        'Replace map.keys.contains(key) with map.containsKey(key) to use the efficient hash-based lookup.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'contains') return;

      // The `.keys` access takes two AST shapes depending on the receiver:
      // `map.keys` on a simple identifier is a PrefixedIdentifier, while
      // `this.map.keys` / `getMap().keys` is a PropertyAccess. Handling only
      // PropertyAccess missed the canonical `map.keys.contains(k)` on a plain
      // variable — the most common shape (BUG FIX 2026-07-16).
      final Expression? target = node.target;
      final bool onKeys =
          (target is PropertyAccess && target.propertyName.name == 'keys') ||
          (target is PrefixedIdentifier && target.identifier.name == 'keys');
      if (onKeys) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseContainsKeyFix(context: context),
  ];
}

/// Warns when unnecessary collection wrappers are used.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: prefer_collection_literals, no_list_of_literal
///
/// Using collection literals is preferred over constructors.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// final list = List.of([1, 2, 3]);
/// final set = Set.of({1, 2, 3});
/// ```
///
/// #### GOOD:
/// ```dart
/// final list = [1, 2, 3];
/// final set = {1, 2, 3};
/// ```
class AvoidUnnecessaryCollectionsRule extends SaropaLintRule {
  AvoidUnnecessaryCollectionsRule() : super(code: _code);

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
    'avoid_unnecessary_collections',
    '[avoid_unnecessary_collections] Wrapping an existing collection literal with List.of() or Set.of() creates a redundant copy, wasting memory and adding unnecessary overhead. The literal itself already produces the correct collection type. {v5}',
    correctionMessage:
        'Remove the List.of() or Set.of() wrapper and use the collection literal directly to eliminate the extra allocation.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _unnecessaryMethods = <String>{'of', 'from'};

  static const Set<String> _collectionTypes = <String>{'List', 'Set', 'Map'};

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Syntactic path (no resolution): the parser cannot tell `List.of(...)` is
    // a constructor, so it presents as a MethodInvocation with a SimpleIdentifier
    // target.
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;

      if (_collectionTypes.contains(target.name) &&
          _unnecessaryMethods.contains(node.methodName.name) &&
          _wrapsCollectionLiteral(node.argumentList)) {
        reporter.atNode(node);
      }
    });

    // Resolved path: `List.of([...])` / `Set.of(...)` / `Map.of(...)` are factory
    // constructors, so under resolution they become InstanceCreationExpression,
    // not MethodInvocation — the method-invocation handler above never saw them
    // in a resolved analysis (the real analyzer's mode), missing every case
    // (BUG FIX 2026-07-16).
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ConstructorName constructorName = node.constructorName;
      final String? name = constructorName.name?.name;
      final String typeName = constructorName.type.name.lexeme;

      if (_collectionTypes.contains(typeName) &&
          name != null &&
          _unnecessaryMethods.contains(name) &&
          _wrapsCollectionLiteral(node.argumentList)) {
        reporter.atNode(node);
      }
    });
  }

  /// True when [args] is a single collection-literal argument, the redundant
  /// wrapping this rule flags (`List.of([1, 2, 3])`). Shared by the syntactic
  /// and resolved detection paths.
  bool _wrapsCollectionLiteral(ArgumentList args) {
    if (args.arguments.length != 1) return false;
    final Argument arg = args.arguments.first;
    return arg is ListLiteral || arg is SetOrMapLiteral;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceUnnecessaryCollectionWrapperFix(context: context),
  ];
}

/// Warns when using .first or .last on potentially empty collections.
///
/// Since: v0.1.8 | Updated: v17.15.1 | Rule version: v11
///
/// Alias: no_unsafe_first_last, prefer_first_or_null
///
/// Calling .first or .last on an empty collection throws a StateError.
/// Use .firstOrNull/.lastOrNull or check isEmpty first.
///
/// Example of **bad** code:
/// ```dart
/// final item = items.first;  // Throws if empty
/// ```
///
/// Example of **good** code:
/// ```dart
/// final item = items.firstOrNull;
/// // or
/// if (items.isNotEmpty) {
///   final item = items.first;
/// }
/// // or
/// final item = items.length > 1 ? items.last : fallback;
/// ```
///
/// `.first`/`.last` are also accepted on a fixed literal (including through
/// `.map`) and after an unconditional `add` with nothing in between that can
/// remove elements.
///
/// For a list that is non-empty by an API contract the rule cannot see, put
/// `// non-empty: <reason>` on the same line or the line above (the reason
/// is required). Use `// ignore: avoid_unsafe_collection_methods` otherwise.
class AvoidUnsafeCollectionMethodsRule extends SaropaLintRule {
  AvoidUnsafeCollectionMethodsRule() : super(code: _code);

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
    'avoid_unsafe_collection_methods',
    '[avoid_unsafe_collection_methods] Calling .first, .last, or .single on an empty collection throws a StateError at runtime, crashing the app. This is especially dangerous when the collection comes from an API response, database query, or user input where emptiness cannot be guaranteed at compile time. {v11}',
    correctionMessage:
        'Use .firstOrNull, .lastOrNull, or .singleOrNull from package:collection, or guard with an isEmpty check before accessing. If the list is non-empty by API contract, add `// non-empty: <reason>` on the same line or the line above.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _unsafeMethods = <String>{'first', 'last', 'single'};

  static final RegExp _nonEmptyMarker = RegExp(r'//\s*non-empty:\s*\S');

  /// True if the access line, or the line directly above, carries
  /// `// non-empty: <reason>` with a non-blank reason.
  static bool _hasNonEmptyMarker(AstNode node, SaropaContext context) {
    final int line = context.lineInfo.getLocation(node.offset).lineNumber;
    final List<String> lines = context.fileContent.split('\n');
    for (final int n in <int>[line, line - 1]) {
      if (n >= 1 &&
          n <= lines.length &&
          _nonEmptyMarker.hasMatch(lines[n - 1])) {
        return true;
      }
    }
    return false;
  }

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addPropertyAccess((PropertyAccess node) {
      final String propertyName = node.propertyName.name;
      if (!_unsafeMethods.contains(propertyName)) return;

      // Check if target is an Iterable type
      final DartType? targetType = node.realTarget.staticType;
      if (targetType == null) return;

      // Check if it's an Iterable (List, Set, etc.)
      final String typeName = targetType.getDisplayString();
      if (typeName.startsWith('List') ||
          typeName.startsWith('Set') ||
          typeName.startsWith('Iterable') ||
          typeName.startsWith('Queue')) {
        // Check if this is a guaranteed non-empty collection
        if (_isGuaranteedNonEmpty(node.realTarget)) {
          return;
        }

        // A fixed literal source or a preceding `add` proves first/last.
        if (_isProvenFirstOrLast(node, node.realTarget, propertyName)) return;

        // Check if collection is a callback parameter guaranteed non-empty
        if (_isNonEmptyCallbackParam(node.realTarget)) return;

        // Get the collection name for guard checking
        final String? collectionName = _collectionNameOf(node.realTarget);

        // Check if guarded by isNotEmpty/length check, early return, or a
        // bounding enclosing loop.
        if (collectionName != null &&
            (_isGuardedAccess(node, collectionName) ||
                _isCollectionGuardedByEarlyReturn(node, collectionName) ||
                _isGuardedByEnclosingLoop(node, collectionName))) {
          return;
        }

        // Last (it scans the file): every caller of a private helper checks
        // the length before passing the list in.
        if (_isProvenByEveryCaller(node, node.realTarget, propertyName)) {
          return;
        }

        if (_hasNonEmptyMarker(node, context)) return;

        reporter.atNode(node);
      }
    });

    // Also check for prefixed identifier access like list.first
    context.addPrefixedIdentifier((PrefixedIdentifier node) {
      final String propertyName = node.identifier.name;
      if (!_unsafeMethods.contains(propertyName)) return;

      final DartType? targetType = node.prefix.staticType;
      if (targetType == null) return;

      final String typeName = targetType.getDisplayString();
      if (typeName.startsWith('List') ||
          typeName.startsWith('Set') ||
          typeName.startsWith('Iterable') ||
          typeName.startsWith('Queue')) {
        // Check if this is a guaranteed non-empty collection (e.g., EnumType.values)
        if (_isGuaranteedNonEmptyPrefixed(node) ||
            _isGuaranteedNonEmpty(node.prefix)) {
          return;
        }

        // A preceding `add` on the same collection proves first/last.
        if (_isProvenFirstOrLast(node, node.prefix, propertyName)) return;

        // Check if collection is a callback parameter guaranteed non-empty
        if (_isNonEmptyCallbackParam(node.prefix)) return;

        final String collectionName = node.prefix.name;

        // Check if guarded by isNotEmpty/length check, early return, or a
        // bounding enclosing loop.
        if (_isGuardedAccess(node, collectionName) ||
            _isCollectionGuardedByEarlyReturn(node, collectionName) ||
            _isGuardedByEnclosingLoop(node, collectionName)) {
          return;
        }

        // Last (it scans the file): every caller of a private helper checks
        // the length before passing the list in.
        if (_isProvenByEveryCaller(node, node.prefix, propertyName)) return;

        if (_hasNonEmptyMarker(node, context)) return;

        reporter.atNode(node);
      }
    });
  }

  /// FP fix: `_pick(List l) => l.first;` reached only through callers that
  /// check `xs.isEmpty` first was reported, because the guard sits in
  /// another function. Accepted only for `.first`/`.last` on a parameter of
  /// a private same-file function whose every call passes a guarded plain
  /// variable (see [isParameterNonEmptyAtEveryCall] for the conditions).
  /// `.single` is excluded: the caller guards prove "not empty", not "one".
  bool _isProvenByEveryCaller(
    AstNode node,
    Expression target,
    String property,
  ) {
    if (property != 'first' && property != 'last') return false;
    if (target is! SimpleIdentifier) return false;
    return isParameterNonEmptyAtEveryCall(
      node,
      target.name,
      _isProvenCallArgument,
    );
  }

  /// True when [argument] passed in [call] is non-empty at the call: a
  /// split / enum `values` / fixed literal, or a plain variable guarded by
  /// the same checks the rule accepts for a direct access, and untouched
  /// between the guard and the call.
  bool _isProvenCallArgument(MethodInvocation call, Expression argument) {
    if (_isGuaranteedNonEmpty(argument) ||
        isStaticallyNonEmptyIterable(argument)) {
      return true;
    }
    // Property paths and fields reached through other objects are out of
    // scope: any getter could hand back a different list.
    if (argument is! SimpleIdentifier) return false;
    if (!isStableUntilCall(call, argument)) return false;
    final String name = argument.name;
    // The enclosing-loop guard is deliberately not reused: it accepts
    // `while (xs.length < n)`, which also holds for an empty list.
    return _isGuardedAccess(call, name) ||
        _isCollectionGuardedByEarlyReturn(call, name);
  }

  /// Exposed for unit tests: whether the `.first`/`.last`/`.single` access on
  /// [target] (within [node]) is recognized as guaranteed non-empty. Pure
  /// syntactic guard analysis (no resolved types).
  @visibleForTesting
  static bool isAccessGuardedForTesting(AstNode node, Expression target) {
    final String? name = _collectionNameOf(target);
    final AvoidUnsafeCollectionMethodsRule rule =
        AvoidUnsafeCollectionMethodsRule();
    if (rule._isGuaranteedNonEmpty(target)) return true;
    // Recover the accessed member so the test path matches the report path.
    final String property = node is PrefixedIdentifier
        ? node.identifier.name
        : node is PropertyAccess
        ? node.propertyName.name
        : '';
    if (_isProvenFirstOrLast(node, target, property)) return true;
    if (name == null) return false;
    return rule._isGuardedAccess(node, name) ||
        _isCollectionGuardedByEarlyReturn(node, name) ||
        _isGuardedByEnclosingLoop(node, name);
  }

  /// True when `.first`/`.last` is safe because the source is a fixed literal
  /// or was just added to. Both prove "at least one element" only, so `.single`
  /// (which also throws on two) is never exempted here.
  static bool _isProvenFirstOrLast(
    AstNode node,
    Expression target,
    String property,
  ) {
    if (property != 'first' && property != 'last') return false;
    if (isStaticallyNonEmptyIterable(target)) return true;
    final String? name = _collectionNameOf(target);
    return name != null &&
        isNonEmptyByPrecedingAdd(node, normalizeGuardTarget(target));
  }

  /// Checks if an expression is guaranteed to be non-empty.
  /// This includes:
  /// - String.split() results (always returns at least one element)
  /// - EnumType.values (enums must have at least one value)
  bool _isGuaranteedNonEmpty(Expression expr) {
    // Check for .split() result - String.split() always returns at least one element
    if (expr is MethodInvocation && expr.methodName.name == 'split') {
      return true;
    }

    // H: a local initialized from `x.split(...)` and accessed through the
    // variable. split() always yields >= 1 element, so `final p = s.split(';');
    // p.first;` is safe even though the target is a SimpleIdentifier.
    if (expr is SimpleIdentifier) {
      final Expression? init = _localInitializerOf(expr);
      if (init is MethodInvocation && init.methodName.name == 'split') {
        return true;
      }
    }

    // Check for enum .values property access (e.g., MyEnum.values)
    if (expr is PrefixedIdentifier && expr.identifier.name == 'values') {
      // Check the static type of the entire expression (e.g., List<TestEnum>)
      // If it's a List of an enum type, it's guaranteed non-empty
      final DartType? exprType = expr.staticType;
      if (exprType is InterfaceType && exprType.typeArguments.isNotEmpty) {
        final String typeName = exprType.getDisplayString();
        if (typeName.startsWith('List<')) {
          final DartType elementType = exprType.typeArguments.first;
          final Element? element = elementType.element;
          if (element is EnumElement) {
            return true;
          }
        }
      }

      final DartType? prefixType = expr.prefix.staticType;
      if (prefixType != null) {
        // Check if accessing .values on an enum type
        final Element? element = prefixType.element;
        if (element is EnumElement) {
          return true;
        }
        // Type<EnumName> indicates it's accessing static members of an enum
        final String typeStr = prefixType.getDisplayString();
        if (typeStr.startsWith('Type<')) {
          return true;
        }
      }
    }

    // Check for PropertyAccess to .values on enum
    if (expr is PropertyAccess && expr.propertyName.name == 'values') {
      final Expression? target = expr.target;
      if (target != null) {
        final DartType? targetType = target.staticType;
        if (targetType != null) {
          final Element? element = targetType.element;
          if (element is EnumElement) {
            return true;
          }
        }
      }
    }

    return false;
  }

  /// The initializer of the local variable [id] refers to, searched in the
  /// nearest enclosing block. Returns null if not a simple local declaration.
  Expression? _localInitializerOf(SimpleIdentifier id) {
    final String name = id.name;
    final Block? block = id.thisOrAncestorOfType<Block>();
    if (block == null) return null;
    for (final Statement stmt in block.statements) {
      if (stmt is VariableDeclarationStatement) {
        for (final VariableDeclaration v in stmt.variables.variables) {
          if (v.name.lexeme == name) return v.initializer;
        }
      }
    }
    return null;
  }

  /// Checks if a PrefixedIdentifier represents a guaranteed non-empty collection.
  /// e.g., EnumType.values.first where the prefix is the "values" property
  bool _isGuaranteedNonEmptyPrefixed(PrefixedIdentifier node) {
    // Check the static type of the prefix to see if it's an enum values list
    final DartType? prefixType = node.prefix.staticType;
    if (prefixType != null) {
      final String typeStr = prefixType.getDisplayString();
      // List<MyEnum> where MyEnum is an enum - this is what .values returns
      if (typeStr.startsWith('List<')) {
        // Check the element type to see if it's an enum
        if (prefixType is InterfaceType &&
            prefixType.typeArguments.isNotEmpty) {
          final DartType elementType = prefixType.typeArguments.first;
          final Element? element = elementType.element;
          if (element is EnumElement) {
            return true;
          }
        }
      }
    }

    return false;
  }

  /// Checks if the access is guarded by an isNotEmpty or length check.
  bool _isGuardedAccess(AstNode node, String collectionName) {
    // Check for ternary expression guard: list.length > 0 ? list.first : ...
    if (_isGuardedByTernary(node, collectionName)) {
      return true;
    }

    // Check for if statement guard: if (list.isNotEmpty) { ... list.first ... }
    if (_isGuardedByIfStatement(node, collectionName)) {
      return true;
    }

    // Check for collection-if guard: [if (list.isNotEmpty) list.first]
    if (_isGuardedByCollectionIf(node, collectionName)) {
      return true;
    }

    // Check for short-circuit guard: list.isNotEmpty && f(list.first)
    if (_isGuardedByShortCircuit(node, collectionName)) {
      return true;
    }

    return false;
  }

  /// True when [node] is the right operand of `&&` whose left operand proves
  /// non-empty, or of `||` whose left operand is an emptiness check — the
  /// right side is only evaluated when the collection is non-empty.
  bool _isGuardedByShortCircuit(AstNode node, String collectionName) {
    AstNode? prev = node;
    AstNode? current = node.parent;
    while (current != null && current is! FunctionBody) {
      if (current is BinaryExpression && current.rightOperand == prev) {
        final TokenType op = current.operator.type;
        if (op == TokenType.AMPERSAND_AMPERSAND &&
            _isValidGuardCondition(current.leftOperand, collectionName)) {
          return true;
        }
        if (op == TokenType.BAR_BAR &&
            _isInvertedGuardCondition(current.leftOperand, collectionName)) {
          return true;
        }
      }
      prev = current;
      current = current.parent;
    }
    return false;
  }

  /// Checks if inside a ternary with a length/isEmpty guard.
  bool _isGuardedByTernary(AstNode node, String collectionName) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ConditionalExpression) {
        // Check if this node is in the "then" expression (not the "else")
        if (_isDescendantOf(node, current.thenExpression)) {
          if (_isValidGuardCondition(current.condition, collectionName)) {
            return true;
          }
        }
        // For .last in else branch with inverted condition
        if (_isDescendantOf(node, current.elseExpression)) {
          if (_isInvertedGuardCondition(current.condition, collectionName)) {
            return true;
          }
        }
      }
      current = current.parent;
    }
    return false;
  }

  /// Checks if inside an if block with isNotEmpty/length guard.
  bool _isGuardedByIfStatement(AstNode node, String collectionName) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is IfStatement) {
        // Check if we're in the "then" branch
        if (_isDescendantOf(node, current.thenStatement)) {
          if (_isValidGuardCondition(current.expression, collectionName)) {
            return true;
          }
        }
        // Check if we're in the "else" branch with inverted condition
        final Statement? elseStatement = current.elseStatement;
        if (elseStatement != null && _isDescendantOf(node, elseStatement)) {
          if (_isInvertedGuardCondition(current.expression, collectionName)) {
            return true;
          }
        }
      }
      current = current.parent;
    }
    return false;
  }

  /// Checks if inside a collection-if element with isNotEmpty/length guard.
  /// e.g., [if (list.isNotEmpty) list.first] or {if (set.length > 0) set.first}
  bool _isGuardedByCollectionIf(AstNode node, String collectionName) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is IfElement) {
        // Check if we're in the "then" element
        if (_isDescendantOf(node, current.thenElement)) {
          if (_isValidGuardCondition(current.expression, collectionName)) {
            return true;
          }
        }
        // Check if we're in the "else" element with inverted condition
        final CollectionElement? elseElement = current.elseElement;
        if (elseElement != null && _isDescendantOf(node, elseElement)) {
          if (_isInvertedGuardCondition(current.expression, collectionName)) {
            return true;
          }
        }
      }
      current = current.parent;
    }
    return false;
  }

  /// Checks if a condition is a valid guard for the collection.
  /// Valid guards: list.isNotEmpty, !list.isEmpty, list.length > 0, etc.
  bool _isValidGuardCondition(Expression condition, String collectionName) {
    // Handle: list.isNotEmpty
    if (condition is PrefixedIdentifier) {
      if (condition.prefix.name == collectionName &&
          condition.identifier.name == 'isNotEmpty') {
        return true;
      }
    }

    // Handle: list.isNotEmpty (as PropertyAccess)
    if (condition is PropertyAccess) {
      final String targetSource = condition.target?.toSource() ?? '';
      if (targetSource == collectionName &&
          condition.propertyName.name == 'isNotEmpty') {
        return true;
      }
    }

    // Handle: !list.isEmpty
    if (condition is PrefixExpression &&
        condition.operator.type == TokenType.BANG) {
      final Expression operand = condition.operand;
      if (operand is PrefixedIdentifier) {
        if (operand.prefix.name == collectionName &&
            operand.identifier.name == 'isEmpty') {
          return true;
        }
      }
      if (operand is PropertyAccess) {
        final String targetSource = operand.target?.toSource() ?? '';
        if (targetSource == collectionName &&
            operand.propertyName.name == 'isEmpty') {
          return true;
        }
      }
    }

    // Handle: list.length > 0, list.length >= 1, list.length != 0
    if (condition is BinaryExpression) {
      if (_isLengthComparisonGuard(condition, collectionName)) {
        return true;
      }
      // Handle: list.isNotEmpty && otherCondition
      if (condition.operator.type == TokenType.AMPERSAND_AMPERSAND) {
        if (_isValidGuardCondition(condition.leftOperand, collectionName) ||
            _isValidGuardCondition(condition.rightOperand, collectionName)) {
          return true;
        }
      }
    }

    // Handle extension methods like .isNotListNullOrEmpty
    if (condition is PrefixedIdentifier) {
      final String propName = condition.identifier.name;
      if (condition.prefix.name == collectionName &&
          (propName.contains('NotEmpty') || propName.contains('NotNull'))) {
        return true;
      }
    }

    // Fallback: check source text for guard patterns that the structured
    // checks above may miss due to AST node type differences between
    // analyzer versions (PrefixedIdentifier vs PropertyAccess).
    // Null operators are stripped on both sides so a `countries?.length == 1`
    // guard covers `countries!.first`.
    final String src = _stripNullOps(condition.toSource());
    final String bareName = _stripNullOps(collectionName);
    // The name must start at an identifier boundary: `items.length` must not
    // satisfy a guard on `s`.
    final RegExp namedGuard = RegExp(
      '(?<![\\w\$])${RegExp.escape(bareName)}\\.(?:length|isNotEmpty)',
    );
    if (namedGuard.hasMatch(src)) {
      return true;
    }

    return false;
  }

  /// Checks for inverted guard (isEmpty check in condition, access in else).
  bool _isInvertedGuardCondition(Expression condition, String collectionName) {
    // The false branch of `a || b` is reached only when both are false, so one
    // emptiness operand is enough (`s == null || s.isEmpty ? null : s.first`).
    if (condition is BinaryExpression &&
        condition.operator.type == TokenType.BAR_BAR) {
      return _isInvertedGuardCondition(condition.leftOperand, collectionName) ||
          _isInvertedGuardCondition(condition.rightOperand, collectionName);
    }
    // `s?.isEmpty ?? true` is false only when `s?.isEmpty` itself was false.
    if (condition is BinaryExpression &&
        condition.operator.type == TokenType.QUESTION_QUESTION) {
      final Expression fallback = condition.rightOperand;
      return fallback is BooleanLiteral &&
          fallback.value &&
          _isInvertedGuardCondition(condition.leftOperand, collectionName);
    }

    // Handle: list.isEmpty -> access in else is safe
    if (condition is PrefixedIdentifier) {
      if (condition.prefix.name == collectionName &&
          condition.identifier.name == 'isEmpty') {
        return true;
      }
    }

    if (condition is PropertyAccess) {
      final String targetSource = condition.target?.toSource() ?? '';
      if (targetSource == collectionName &&
          condition.propertyName.name == 'isEmpty') {
        return true;
      }
    }

    // Handle: list.length == 0 -> access in else is safe
    if (condition is BinaryExpression) {
      if (_isLengthZeroCheck(condition, collectionName)) {
        return true;
      }
    }

    return false;
  }

  /// Checks if condition is a length comparison that ensures non-empty.
  /// e.g., list.length > 0, list.length >= 1, list.length != 0, list.length == 1
  bool _isLengthComparisonGuard(BinaryExpression expr, String collectionName) {
    final Expression left = expr.leftOperand;
    final Expression right = expr.rightOperand;
    final TokenType op = expr.operator.type;

    // Check for: list.length > N or list.length >= N
    String? lengthTarget;
    if (left is PrefixedIdentifier && left.identifier.name == 'length') {
      lengthTarget = left.prefix.name;
    } else if (left is PropertyAccess && left.propertyName.name == 'length') {
      lengthTarget = left.target?.toSource();
    }

    if (lengthTarget != null &&
        _stripNullOps(lengthTarget) == _stripNullOps(collectionName) &&
        right is IntegerLiteral) {
      final int? value = right.value;
      if (value != null) {
        // list.length > 0, list.length > 1, etc.
        if (op == TokenType.GT && value >= 0) return true;
        // list.length >= 1, list.length >= 2, etc.
        if (op == TokenType.GT_EQ && value >= 1) return true;
        // list.length != 0
        if (op == TokenType.BANG_EQ && value == 0) return true;
        // list.length == 1, list.length == 2, etc. (exact positive length)
        if (op == TokenType.EQ_EQ && value >= 1) return true;
      }
    }

    return false;
  }

  /// Checks if condition is list.length == 0 (for inverted guard).
  bool _isLengthZeroCheck(BinaryExpression expr, String collectionName) {
    final Expression left = expr.leftOperand;
    final Expression right = expr.rightOperand;

    String? lengthTarget;
    if (left is PrefixedIdentifier && left.identifier.name == 'length') {
      lengthTarget = left.prefix.name;
    } else if (left is PropertyAccess && left.propertyName.name == 'length') {
      lengthTarget = left.target?.toSource();
    }

    if (lengthTarget == collectionName &&
        expr.operator.type == TokenType.EQ_EQ &&
        right is IntegerLiteral &&
        right.value == 0) {
      return true;
    }

    return false;
  }

  /// Checks if [node] is a descendant of [potentialAncestor].
  bool _isDescendantOf(AstNode node, AstNode potentialAncestor) {
    AstNode? current = node;
    while (current != null) {
      if (current == potentialAncestor) return true;
      current = current.parent;
    }
    return false;
  }

  /// Flutter callbacks whose collection parameter is guaranteed non-empty.
  static const Set<String> _nonEmptyCallbackNames = <String>{
    'onSelectionChanged', // SegmentedButton enforces min selection of 1
  };

  /// Checks if [expr] is a parameter of a callback known to provide
  /// a non-empty collection (e.g., SegmentedButton.onSelectionChanged).
  bool _isNonEmptyCallbackParam(Expression expr) {
    if (expr is! SimpleIdentifier) return false;

    // Walk up to the enclosing FunctionExpression (the callback lambda)
    final FunctionExpression? callback = expr
        .thisOrAncestorOfType<FunctionExpression>();
    if (callback == null) return false;

    // Check if the callback is the value of a known named argument
    final AstNode? callbackParent = callback.parent;
    if (callbackParent is NamedArgument) {
      final String argName = callbackParent.name.lexeme;
      if (_nonEmptyCallbackNames.contains(argName)) return true;
    }

    return false;
  }
}

// =============================================================================
// Shared collection guard utilities
// =============================================================================

/// Extracts the collection variable name from an expression.
///
/// Used by [AvoidUnsafeCollectionMethodsRule] and [AvoidUnsafeReduceRule].
String? _collectionNameOf(Expression expr) {
  if (expr is SimpleIdentifier) return expr.name;
  if (expr is PrefixedIdentifier) return expr.toSource();
  if (expr is PropertyAccess) return expr.toSource();
  // `props[k]!` (PostfixExpression over IndexExpression) and `props[k]`.
  // Returning their source lets the source-fallback guard checks
  // (`src.contains('$name.isNotEmpty')`) match an inline `props[k]!.isNotEmpty`
  // guard instead of disabling all guard evaluation when the name is null.
  if (expr is PostfixExpression) return expr.toSource();
  if (expr is IndexExpression) return expr.toSource();
  return null;
}

/// For a `.keys` / `.values` / `.entries` access, the underlying map name, so a
/// guard written on the map itself (`if (map.isEmpty) return;`) is recognized
/// for `map.keys.first`. Returns null when [name] is not such an access.
String? _underlyingMapName(String name) {
  for (final String suffix in const <String>['.keys', '.values', '.entries']) {
    if (name.endsWith(suffix)) {
      return name.substring(0, name.length - suffix.length);
    }
  }
  return null;
}

/// Removes null-aware (`?`) and null-assertion (`!`) operators so a target
/// reached via `x!` (access) and `x?` (guard) compares equal.
String _stripNullOps(String s) => s.replaceAll('!', '').replaceAll('?', '');

/// Checks if there's an early-return guard before [node] in the same block.
///
/// Recognizes patterns like:
/// - `if (list.isEmpty) return;`
/// - `if (list.length < N) return;` where N >= 1
/// - `if (list.length == 0) return;`
///
/// Uses the shared [hasDominatingEarlyExitGuard] utility to walk outward
/// through every ancestor block (not just the nearest), so a guard in the
/// enclosing method body covers accesses nested one block deeper.
bool _isCollectionGuardedByEarlyReturn(AstNode node, String collectionName) {
  // Check the access name AND, for `map.keys`/`.values`/`.entries`, the
  // underlying map name (a guard on the map covers its key/value view).
  final List<String> names = <String>[collectionName];
  final String? mapName = _underlyingMapName(collectionName);
  if (mapName != null) names.add(mapName);

  // Condition predicate: the if-condition must be an emptiness check for
  // any of the tracked collection names.
  return hasDominatingEarlyExitGuard(
    node,
    predicate: (Expression condition) {
      for (final String n in names) {
        if (_isEmptinessCheck(condition, n)) return true;
      }
      return false;
    },
  );
}

/// True when [node] sits inside a `while` / `for` / `do` loop whose condition
/// keeps the collection non-empty — e.g. `while (map.length > n) { map.keys.first }`
/// or `while (list.isNotEmpty) { list.first }`. Checks the access name and, for
/// a `.keys`/`.values`/`.entries` view, the underlying map name.
bool _isGuardedByEnclosingLoop(AstNode node, String collectionName) {
  final List<String> names = <String>[collectionName];
  final String? mapName = _underlyingMapName(collectionName);
  if (mapName != null) names.add(mapName);

  AstNode? current = node.parent;
  while (current != null) {
    Expression? condition;
    if (current is WhileStatement) {
      condition = current.condition;
    } else if (current is DoStatement) {
      condition = current.condition;
    } else if (current is ForStatement) {
      final ForLoopParts parts = current.forLoopParts;
      if (parts is ForParts) condition = parts.condition;
    }
    if (condition != null) {
      final String src = condition.toSource();
      for (final String n in names) {
        // `n.length <comparator>` (bounded above 0 by the loop) or
        // `n.isNotEmpty` keeps the collection non-empty inside the body.
        if (RegExp('${RegExp.escape(n)}\\.length\\s*[<>=!]').hasMatch(src) ||
            src.contains('$n.isNotEmpty')) {
          return true;
        }
      }
    }
    current = current.parent;
  }
  return false;
}

/// Checks if [node] is wrapped in an if-statement or ternary that guards
/// against empty collections.
bool _isCollectionGuardedByWrapper(AstNode node, String collectionName) {
  AstNode? current = node.parent;
  while (current != null) {
    if (current is IfStatement) {
      final String condSrc = current.expression.toSource();
      if (condSrc.contains('$collectionName.isNotEmpty') ||
          condSrc.contains('$collectionName.length')) {
        return true;
      }
    }
    if (current is ConditionalExpression) {
      final String condSrc = current.condition.toSource();
      if (condSrc.contains('$collectionName.isNotEmpty') ||
          condSrc.contains('$collectionName.length')) {
        return true;
      }
    }
    current = current.parent;
  }
  return false;
}

// Exit detection uses shared containsEarlyExit from early_exit_guard_utils

/// True for getter names that are true when EMPTY (`isEmpty`,
/// `isListNullOrEmpty`). `isNotEmpty` / `isNeitherNullNorEmpty` also contain
/// "Empty" but mean the opposite; treating them as emptiness silenced an
/// access guarded by `if (x.isNotEmpty) return;`.
bool _namesEmptiness(String getter) =>
    getter.contains('Empty') &&
    !getter.contains('NotEmpty') &&
    !getter.contains('NorEmpty') &&
    !getter.startsWith('isNot');

/// Checks if [condition] is an emptiness or length check for [name].
bool _isEmptinessCheck(Expression condition, String name) {
  // A: decompose `||` — `x == null || x.isEmpty` (or `... || x.length < 2`)
  // early-returns when EITHER operand holds, so the remainder is non-empty if
  // either operand is an emptiness check. The whole `||` source never equals a
  // bare emptiness expression, so without this the combined guard is missed.
  if (condition is BinaryExpression &&
      condition.operator.type == TokenType.BAR_BAR) {
    return _isEmptinessCheck(condition.leftOperand, name) ||
        _isEmptinessCheck(condition.rightOperand, name);
  }
  // `x?.y.isListNullOrEmpty ?? true` — the real emptiness test is the left
  // operand of the `??`; `?? true` just defaults a null chain to "empty".
  if (condition is BinaryExpression &&
      condition.operator.type == TokenType.QUESTION_QUESTION) {
    return _isEmptinessCheck(condition.leftOperand, name);
  }

  final String src = condition.toSource();
  // Compare with null-aware/null-assertion operators stripped so a guard on
  // `x?.files` matches an access on `x!.files` (the same target reached through
  // different null handling).
  final String bareName = _stripNullOps(name);

  // list.isEmpty
  if (_stripNullOps(src) == '$bareName.isEmpty') return true;

  // F: extension emptiness predicate — `x.isListNullOrEmpty`, `x.isNullOrEmpty`.
  // A getter whose name contains Empty on the collection proves emptiness.
  if (condition is PrefixedIdentifier &&
      _stripNullOps(condition.prefix.name) == bareName &&
      _namesEmptiness(condition.identifier.name)) {
    return true;
  }
  if (condition is PropertyAccess &&
      _stripNullOps(condition.target?.toSource() ?? '') == bareName &&
      _namesEmptiness(condition.propertyName.name)) {
    return true;
  }

  // list.length < N, list.length == 0, list.length <= N
  if (condition is BinaryExpression) {
    final Expression left = condition.leftOperand;
    final Expression right = condition.rightOperand;
    final TokenType op = condition.operator.type;

    String? lengthTarget;
    if (left is PrefixedIdentifier && left.identifier.name == 'length') {
      lengthTarget = left.prefix.name;
    } else if (left is PropertyAccess && left.propertyName.name == 'length') {
      lengthTarget = left.target?.toSource();
    }

    if (lengthTarget == name && right is IntegerLiteral) {
      final int? value = right.value;
      if (value != null) {
        // B: any `length < N (N>=1)`, `length <= N (N>=0)`, or `length == 0`
        // early-return leaves length >= 1 afterward. The old LT_EQ branch only
        // accepted value == 0, missing the common `length <= 1` form.
        if (op == TokenType.LT && value >= 1) return true;
        if (op == TokenType.LT_EQ && value >= 0) return true;
        if (op == TokenType.EQ_EQ && value == 0) return true;
        // `if (c.length != N) continue;` (N>=1) keeps only length == N
        // iterations, so the body sees a non-empty collection. value 0 is
        // excluded: `!= 0` would leave length 0 in the body.
        if (op == TokenType.BANG_EQ && value >= 1) return true;
      }
    }
  }

  return false;
}

/// Warns when reduce() is called on a potentially empty collection.
///
/// Since: v0.1.8 | Updated: v17.15.1 | Rule version: v8
///
/// Alias: no_unsafe_reduce, prefer_fold
///
/// Calling reduce() on an empty collection throws a StateError.
/// Use fold() with an initial value instead.
///
/// Example of **bad** code:
/// ```dart
/// final sum = numbers.reduce((a, b) => a + b);  // Throws if empty
/// ```
///
/// Example of **good** code:
/// ```dart
/// final sum = numbers.fold(0, (a, b) => a + b);
/// // or
/// final sum = numbers.isEmpty ? 0 : numbers.reduce((a, b) => a + b);
/// ```
class AvoidUnsafeReduceRule extends SaropaLintRule {
  AvoidUnsafeReduceRule() : super(code: _code);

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
    'avoid_unsafe_reduce',
    '[avoid_unsafe_reduce] Calling reduce() on an empty collection throws a StateError at runtime, crashing the app. Unlike fold(), reduce() has no initial value and requires at least one element to operate. {v8}',
    correctionMessage:
        'Replace reduce() with fold() and provide an initial value, or guard the call with an isEmpty check first.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'reduce') return;

      // Check if target is an Iterable type
      final Expression? target = node.realTarget;
      if (target == null) return;

      // A fixed-size literal, also through length-preserving calls such as
      // `.map`, can never throw. Spread/`if`/`for` elements and filtering
      // calls such as `where` can yield nothing, so they stay reported.
      if (isStaticallyNonEmptyIterable(target)) return;

      final DartType? targetType = target.staticType;
      if (targetType == null) return;

      final String typeName = targetType.getDisplayString();
      if (typeName.startsWith('List') ||
          typeName.startsWith('Set') ||
          typeName.startsWith('Iterable') ||
          typeName.startsWith('Queue')) {
        final String? collectionName = _collectionNameOf(target);
        if (collectionName != null &&
            (_isCollectionGuardedByEarlyReturn(node, collectionName) ||
                _isCollectionGuardedByWrapper(node, collectionName))) {
          return;
        }

        reporter.atNode(node);
      }
    });
  }
}

/// Prefer fold over reduce for collections when an initial value is needed.
///
/// Flags [MethodInvocation] with method name `reduce` on List/Set/Iterable/Queue.
/// Uses type display name (exact prefix match); no string heuristics. Distinct
/// from [AvoidUnsafeReduceRule], which only flags when collection may be empty.
///
/// **Bad:**
/// ```dart
/// final sum = numbers.reduce((a, b) => a + b);
/// ```
///
/// **Good:**
/// ```dart
/// final sum = numbers.fold(0, (a, b) => a + b);
/// ```
class PreferFoldOverReduceRule extends SaropaLintRule {
  PreferFoldOverReduceRule() : super(code: _code);

  @override
  List<String> get configAliases => const <String>['fold'];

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

  @override
  String get exampleBad => 'final sum = numbers.reduce((a, b) => a + b);';

  @override
  String get exampleGood => 'final sum = numbers.fold(0, (a, b) => a + b);';

  static const LintCode _code = LintCode(
    'prefer_fold_over_reduce',
    '[prefer_fold_over_reduce] Prefer fold() with an explicit initial value for clarity and to avoid empty-collection errors. {v1}',
    correctionMessage:
        'Replace reduce() with fold() and provide an initial value.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'reduce') return;

      final Expression? target = node.realTarget;
      if (target == null) return;

      final DartType? targetType = target.staticType;
      if (targetType == null) return;

      final String typeName = targetType.getDisplayString();
      if (!typeName.startsWith('List') &&
          !typeName.startsWith('Set') &&
          !typeName.startsWith('Iterable') &&
          !typeName.startsWith('Queue')) {
        return;
      }

      reporter.atNode(node);
    });
  }
}

/// Suggests for-in loop over .forEach(callback) for readability and control flow.
///
/// Stylistic: for-in is often clearer and allows break/continue/return.
///
/// **Bad:**
/// ```dart
/// items.forEach((x) => print(x));
/// ```
///
/// **Good:**
/// ```dart
/// for (final x in items) print(x);
/// ```
class PreferForeachRule extends SaropaLintRule {
  PreferForeachRule() : super(code: _code);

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
  String get exampleBad => 'items.forEach((x) => print(x));';

  @override
  String get exampleGood => 'for (final x in items) print(x);';

  static const LintCode _code = LintCode(
    'prefer_for_in_over_foreach',
    '[prefer_for_in_over_foreach] Prefer for-in loop over .forEach() for clarity and to allow break/continue/return.',
    correctionMessage: 'Replace with a for-in loop.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<String> get configAliases => const ['prefer_foreach'];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'forEach') return;
      final Expression? target = node.realTarget;
      if (target == null) return;
      final DartType? type = target.staticType;
      if (type == null) return;
      final String name = type.getDisplayString();
      if (!name.startsWith('Iterable') &&
          !name.startsWith('List') &&
          !name.startsWith('Set')) {
        return;
      }
      reporter.atNode(node);
    });
  }
}

/// Suggests for-in over map.entries when iterating map entries.
///
/// Stylistic: for (final e in map.entries) is often clearer than map.forEach((k,v)=>).
///
/// **Bad:**
/// ```dart
/// map.forEach((k, v) => doSomething(k, v));
/// ```
///
/// **Good:**
/// ```dart
/// for (final e in map.entries) doSomething(e.key, e.value);
/// ```
class PreferForeachOverMapEntriesRule extends SaropaLintRule {
  PreferForeachOverMapEntriesRule() : super(code: _code);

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
  String get exampleBad => 'map.forEach((k, v) => doSomething(k, v));';

  @override
  String get exampleGood =>
      'for (final e in map.entries) doSomething(e.key, e.value);';

  static const LintCode _code = LintCode(
    'prefer_foreach_over_map_entries',
    '[prefer_foreach_over_map_entries] Prefer for-in over map.entries instead of Map.forEach for consistency with iterable style.',
    correctionMessage: 'Replace with for (final e in map.entries) { ... }.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'forEach') return;
      final Expression? target = node.realTarget;
      if (target == null) return;
      final DartType? type = target.staticType;
      if (type == null) return;
      final String name = type.getDisplayString();
      if (!name.startsWith('Map')) return;
      reporter.atNode(node);
    });
  }
}

/// Suggests List.empty()/Map()/Set.empty() over empty literals in some contexts.
///
/// Stylistic: constructor form makes mutability/growability explicit.
///
/// **Bad:**
/// ```dart
/// final list = [];
/// final map = <String, int>{};
/// ```
///
/// **Good:**
/// ```dart
/// final list = List.empty();
/// final map = <String, int>{};
/// ```
class PreferConstructorOverLiteralsRule extends SaropaLintRule {
  PreferConstructorOverLiteralsRule() : super(code: _code);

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
  String get exampleBad => 'final list = [];';

  @override
  String get exampleGood => 'final list = List.empty();';

  static const LintCode _code = LintCode(
    'prefer_constructor_over_literals',
    '[prefer_constructor_over_literals] Prefer List.empty()/Map()/Set.empty() over empty literals for explicitness.',
    correctionMessage:
        'Consider using List.empty(), Map(), or Set.empty() instead of literals.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addListLiteral((ListLiteral node) {
      if (node.elements.isNotEmpty) return;
      reporter.atNode(node);
    });
    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      if (node.elements.isNotEmpty) return;
      reporter.atNode(node);
    });
  }
}

/// Warns when firstWhere/lastWhere/singleWhere is used without orElse.
///
/// Since: v1.4.0 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: no_unsafe_where, require_or_else
///
/// These methods throw StateError if no element matches the predicate.
/// Use firstWhereOrNull/lastWhereOrNull/singleWhereOrNull from
/// package:collection instead.
///
/// Example of **bad** code:
/// ```dart
/// final item = items.firstWhere((e) => e.isActive);  // Throws if none match
/// final last = items.lastWhere((e) => e.id == 5);    // Throws if none match
/// ```
///
/// Example of **good** code:
/// ```dart
/// import 'package:collection/collection.dart';
/// final item = items.firstWhereOrNull((e) => e.isActive);
/// final last = items.lastWhereOrNull((e) => e.id == 5);
/// // or with orElse:
/// final item = items.firstWhere((e) => e.isActive, orElse: () => defaultItem);
/// ```
class AvoidUnsafeWhereMethodsRule extends SaropaLintRule {
  AvoidUnsafeWhereMethodsRule() : super(code: _code);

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
    'avoid_unsafe_where_methods',
    '[avoid_unsafe_where_methods] Calling firstWhere, lastWhere, or singleWhere without an orElse callback throws a StateError when no element matches the predicate. This crashes the app at runtime, especially when filtering data from external sources where matches are not guaranteed. {v4}',
    correctionMessage:
        'Use firstWhereOrNull, lastWhereOrNull, or singleWhereOrNull from package:collection, or provide an orElse callback to handle the no-match case.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _unsafeMethods = <String>{
    'firstWhere',
    'lastWhere',
    'singleWhere',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_unsafeMethods.contains(methodName)) return;

      // Check if target is an Iterable type
      final Expression? target = node.realTarget;
      if (target == null) return;

      final DartType? targetType = target.staticType;
      if (targetType == null) return;

      final String typeName = targetType.getDisplayString();
      if (!typeName.startsWith('List') &&
          !typeName.startsWith('Set') &&
          !typeName.startsWith('Iterable') &&
          !typeName.startsWith('Queue')) {
        return;
      }

      // Check if orElse is provided - if so, it's safe
      final NodeList<Argument> args = node.argumentList.arguments;
      for (final Argument arg in args) {
        if (arg is NamedArgument && arg.name.lexeme == 'orElse') {
          return; // Has orElse callback, safe to use
        }
      }

      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseWhereOrNullFix(context: context),
  ];
}

/// Suggests using *OrNull methods instead of *Where with orElse callback.
///
/// Since: v4.1.1 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: use_where_or_null, prefer_or_null_methods
///
/// While using orElse is safe, the *OrNull pattern from package:collection
/// is more concise and idiomatic.
///
/// Example of **acceptable** code (but can be improved):
/// ```dart
/// final item = items.firstWhere((e) => e.isActive, orElse: () => defaultItem);
/// ```
///
/// Example of **preferred** code:
/// ```dart
/// import 'package:collection/collection.dart';
/// final item = items.firstWhereOrNull((e) => e.isActive) ?? defaultItem;
/// ```
class PreferWhereOrNullRule extends SaropaLintRule {
  PreferWhereOrNullRule() : super(code: _code);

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
    'prefer_where_or_null',
    '[prefer_where_or_null] Using firstWhere/lastWhere/singleWhere with an orElse callback is verbose and harder to read. The *OrNull variant from package:collection combined with ?? produces cleaner, more idiomatic Dart code. {v4}',
    correctionMessage:
        'Replace .firstWhere(..., orElse: () => x) with .firstWhereOrNull(...) ?? x to reduce boilerplate and improve readability.',
    severity: DiagnosticSeverity.INFO,
  );

  static const Set<String> _whereMethods = <String>{
    'firstWhere',
    'lastWhere',
    'singleWhere',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      final String methodName = node.methodName.name;
      if (!_whereMethods.contains(methodName)) return;

      // Check if target exists (has something before the dot)
      final Expression? target = node.realTarget;
      if (target == null) return;

      // Check if target is an Iterable type (if type is resolved)
      final DartType? targetType = target.staticType;
      if (targetType != null) {
        final String typeName = targetType.getDisplayString();
        // Skip if definitely not an iterable type
        if (!RegExp(r'\bList\b').hasMatch(typeName) &&
            !RegExp(r'\bSet\b').hasMatch(typeName) &&
            !RegExp(r'\bIterable\b').hasMatch(typeName) &&
            !RegExp(r'\bQueue\b').hasMatch(typeName)) {
          return;
        }
      }

      // Only flag if orElse IS provided (otherwise AvoidUnsafeWhereMethodsRule handles it)
      final NodeList<Argument> args = node.argumentList.arguments;
      NamedArgument? orElseArg;
      for (final Argument arg in args) {
        if (arg is NamedArgument && arg.name.lexeme == 'orElse') {
          orElseArg = arg;
          break;
        }
      }

      if (orElseArg == null) return; // No orElse, handled by other rule

      reporter.atNode(node);
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceWithWhereOrNullFix(context: context),
  ];
}

/// Warns when map literal keys are not in alphabetical order.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: sort_map_keys, alphabetical_map_keys
///
/// **Stylistic rule (opt-in only).** Key ordering does not affect runtime
/// behavior or performance. This is purely a readability preference.
///
/// ### Example
///
/// #### BAD:
/// ```dart
/// final map = {'zebra': 1, 'apple': 2, 'banana': 3};
/// ```
///
/// #### GOOD:
/// ```dart
/// final map = {'apple': 2, 'banana': 3, 'zebra': 1};
/// ```
class MapKeysOrderingRule extends SaropaLintRule {
  MapKeysOrderingRule() : super(code: _code);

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

  @override
  String get exampleBad => "final map = {'zebra': 1, 'apple': 2};";

  @override
  String get exampleGood => "final map = {'apple': 2, 'zebra': 1};";

  static const LintCode _code = LintCode(
    'map_keys_ordering',
    '[map_keys_ordering] Ordering map keys alphabetically is a stylistic preference for readability. Key order does not affect map behavior or performance at runtime. Enable via the stylistic tier. {v4}',
    correctionMessage:
        'Reorder the map entries alphabetically by key to improve readability and make diffs easier to review.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      if (!node.isMap) return;

      final List<String> stringKeys = <String>[];

      for (final CollectionElement element in node.elements) {
        if (element is MapLiteralEntry) {
          final Expression key = element.key;
          if (key is SimpleStringLiteral) {
            stringKeys.add(key.value);
          } else {
            // Non-string key, skip ordering check
            return;
          }
        }
      }

      // Check if keys are sorted
      for (int i = 1; i < stringKeys.length; i++) {
        if (stringKeys[i].compareTo(stringKeys[i - 1]) < 0) {
          reporter.atNode(node);
          return;
        }
      }
    });
  }
}

/// Warns when indexOf is used to check for element presence.
///
/// Since: v4.1.3 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: no_index_of_for_contains, use_contains
///
/// Example of **bad** code:
/// ```dart
/// if (list.indexOf(item) != -1) { ... }
/// ```
///
/// Example of **good** code:
/// ```dart
/// if (list.contains(item)) { ... }
/// ```
class PreferContainsRule extends SaropaLintRule {
  PreferContainsRule() : super(code: _code);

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

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseContainsFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'prefer_list_contains',
    '[prefer_list_contains] Using indexOf() with a comparison to -1 or 0 to check element presence is verbose and error-prone. The contains() method expresses intent directly, improving readability and reducing off-by-one mistakes. {v3}',
    correctionMessage:
        'Replace the indexOf() comparison with contains() to express the presence check directly and clearly.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBinaryExpression((BinaryExpression node) {
      final Expression left = node.leftOperand;
      if (left is! MethodInvocation) return;
      if (left.methodName.name != 'indexOf') return;

      // Dart has no negative-integer-literal token: `-1` parses as a unary-minus
      // PrefixExpression over the literal `1`, never an IntegerLiteral. Matching
      // only IntegerLiteral therefore missed the canonical presence check
      // `indexOf(x) != -1` entirely (BUG FIX 2026-07-16), so unwrap the negation
      // before comparing. `0` still arrives as a bare literal.
      final int? rightValue = _sentinelIntValue(node.rightOperand);
      if (rightValue == -1 || rightValue == 0) {
        reporter.atNode(node);
      }
    });
  }

  /// Returns the integer value of [expr] when it is an integer literal or a
  /// unary-minus applied to one (`-1`), else null. Needed because Dart has no
  /// negative-integer-literal token — `-1` is `PrefixExpression('-', 1)`.
  int? _sentinelIntValue(Expression expr) {
    if (expr is IntegerLiteral) return expr.value;
    if (expr is PrefixExpression &&
        expr.operator.type == TokenType.MINUS &&
        expr.operand is IntegerLiteral) {
      final int? v = (expr.operand as IntegerLiteral).value;
      return v == null ? null : -v;
    }
    return null;
  }
}

/// Warns when `list[0]` is used instead of `list.first`.
///
/// Since: v4.1.3 | Updated: v5.0.3 | Rule version: v4
///
/// Alias: use_first_not_index, no_list_zero
///
/// **Stylistic rule (opt-in only).** The `.first` getter calls `operator[]`
/// with index 0 internally — there is no performance benefit. This is purely
/// a readability preference.
///
/// **Suppressed when:**
/// - The access is an assignment target (`list[0] = value`)
/// - The target is `String` or `Map` (no `.first` getter)
/// - The same collection is accessed with other indices in the same function
///   (`list[0]` alongside `list[1]`, `list[i]`, etc.)
///
/// Example of **bad** code:
/// ```dart
/// final first = list[0];
/// ```
///
/// Example of **good** code:
/// ```dart
/// final first = list.first;
/// ```
///
/// **Quick fix available:** Replaces `list[0]` with `list.first`.
class PreferFirstRule extends SaropaLintRule {
  PreferFirstRule() : super(code: _code);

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

  @override
  String get exampleBad => 'final first = list[0];';

  @override
  String get exampleGood => 'final first = list.first;';

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseFirstFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'prefer_list_first',
    '[prefer_list_first] Using [0] instead of .first is a stylistic choice. The .first getter calls [0] internally — there is no performance benefit. Enable via the stylistic tier. {v4}',
    correctionMessage:
        'Replace [0] with .first or .firstOrNull to clearly communicate the intent of accessing the first element.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIndexExpression((IndexExpression node) {
      final Expression index = node.index;
      if (index is! IntegerLiteral || index.value != 0) return;

      // Skip: list[0] = value (assignment target)
      final parent = node.parent;
      if (parent is AssignmentExpression && parent.leftHandSide == node) {
        return;
      }

      // Skip: String[0] or Map[0] — no .first getter
      final targetType = node.target?.staticType;
      if (targetType != null &&
          (targetType.isDartCoreString || targetType.isDartCoreMap)) {
        return;
      }

      // Skip: sibling index accesses on same target in scope
      if (_hasSiblingIndexAccess(node)) return;

      reporter.atNode(node);
    });
  }
}

/// Returns true if the same target has other index accesses with different
/// indices in the enclosing function body.
///
/// Used by [PreferFirstRule] and [PreferLastRule] to suppress the lint when
/// `target[0]` appears alongside `target[1]`, `target[i]`, etc.
bool _hasSiblingIndexAccess(IndexExpression node) {
  final target = node.target;
  if (target == null) return false;

  final targetSource = target.toSource();
  final scope = node.thisOrAncestorOfType<FunctionBody>();
  if (scope == null) return false;

  final visitor = _SiblingIndexVisitor(targetSource, node);
  scope.accept(visitor);
  return visitor.hasFound;
}

/// Searches for [IndexExpression] nodes on the same target that use a
/// non-zero integer literal index, a variable index, or `[0]` as an
/// assignment target.
class _SiblingIndexVisitor extends RecursiveAstVisitor<void> {
  _SiblingIndexVisitor(this._targetSource, this._excludeNode);

  final String _targetSource;
  final IndexExpression _excludeNode;
  bool hasFound = false;

  @override
  void visitIndexExpression(IndexExpression node) {
    if (hasFound) return;
    if (identical(node, _excludeNode)) return;
    if (node.target?.toSource() != _targetSource) {
      super.visitIndexExpression(node);
      return;
    }

    final index = node.index;
    // Another integer literal index (e.g. [1], [2])
    if (index is IntegerLiteral && index.value != 0) {
      hasFound = true;
      return;
    }
    // A variable index (e.g. [i] in a loop)
    if (index is SimpleIdentifier) {
      hasFound = true;
      return;
    }
    // Same target[0] used as assignment target elsewhere
    if (index is IntegerLiteral && index.value == 0) {
      final parent = node.parent;
      if (parent is AssignmentExpression && parent.leftHandSide == node) {
        hasFound = true;
        return;
      }
    }
    super.visitIndexExpression(node);
  }
}

/// Warns when List.from/Set.from/Map.from is used instead of .of constructors.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: prefer_of_over_from, no_collection_from
///
/// The `.of` constructors are more efficient for creating collections from iterables
/// when you don't need the type casting behavior of `.from`.
///
/// Example of **bad** code:
/// ```dart
/// final list = List<int>.from(items);
/// final set = Set<String>.from(names);
/// ```
///
/// Example of **good** code:
/// ```dart
/// final list = List<int>.of(items);
/// final set = Set<String>.of(names);
/// ```
class PreferIterableOfRule extends SaropaLintRule {
  PreferIterableOfRule() : super(code: _code);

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
    'prefer_iterable_of',
    '[prefer_iterable_of] Using .from() performs a runtime cast on each element, which can silently succeed with wrong types and throw later. The .of() constructor enforces type safety at the call site, catching type mismatches immediately. {v4}',
    correctionMessage:
        'Replace .from() with .of() to enforce compile-time type checking and prevent silent runtime cast failures.',
    severity: DiagnosticSeverity.WARNING,
  );

  static const Set<String> _collectionTypes = <String>{
    'List',
    'Set',
    'Queue',
    'LinkedList',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ConstructorName constructorName = node.constructorName;
      final String? name = constructorName.name?.name;

      if (name != 'from') return;

      final String typeName = constructorName.type.name.lexeme;
      if (_collectionTypes.contains(typeName)) {
        reporter.atNode(node);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        ReplaceFromWithOfFix(context: context),
  ];
}

/// Warns when `list[length-1]` is used instead of `list.last`.
///
/// Since: v4.1.3 | Updated: v5.0.3 | Rule version: v3
///
/// Alias: use_last_not_index, no_length_minus_one
///
/// **Stylistic rule (opt-in only).** The `.last` getter performs the same
/// index computation internally — there is no performance benefit. This is
/// purely a readability preference.
///
/// **Suppressed when:**
/// - The access is an assignment target (`list[list.length - 1] = value`)
/// - The target is `String` or `Map` (no `.last` getter)
/// - The same collection is accessed with other indices in the same function
///
/// Example of **bad** code:
/// ```dart
/// final last = list[list.length - 1];
/// ```
///
/// Example of **good** code:
/// ```dart
/// final last = list.last;
/// ```
class PreferLastRule extends SaropaLintRule {
  PreferLastRule() : super(code: _code);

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

  @override
  String get exampleBad => 'final last = list[list.length - 1];';

  @override
  String get exampleGood => 'final last = list.last;';

  static const LintCode _code = LintCode(
    'prefer_list_last',
    '[prefer_list_last] Using [length-1] instead of .last is a stylistic choice. The .last getter does the same indexing internally — no performance benefit. Enable via the stylistic tier. {v3}',
    correctionMessage:
        'Replace list[list.length - 1] with list.last to improve readability and reduce off-by-one error risk.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIndexExpression((IndexExpression node) {
      if (!_isLengthMinusOnePattern(node)) return;

      // Skip: list[length-1] = value (assignment target)
      final parent = node.parent;
      if (parent is AssignmentExpression && parent.leftHandSide == node) {
        return;
      }

      // Skip: String or Map — no .last getter
      final targetType = node.target?.staticType;
      if (targetType != null &&
          (targetType.isDartCoreString || targetType.isDartCoreMap)) {
        return;
      }

      // Skip: sibling index accesses on same target in scope
      if (_hasSiblingIndexAccess(node)) return;

      reporter.atNode(node);
    });
  }

  /// Returns true if [node] matches `target[target.length - 1]`.
  static bool _isLengthMinusOnePattern(IndexExpression node) {
    final Expression index = node.index;
    if (index is! BinaryExpression) return false;
    if (index.operator.type != TokenType.MINUS) return false;

    final Expression right = index.rightOperand;
    if (right is! IntegerLiteral || right.value != 1) return false;

    final Expression left = index.leftOperand;
    final Expression? indexTarget = node.target;
    if (indexTarget == null) return false;

    // PropertyAccess pattern: obj.length
    if (left is PropertyAccess && left.propertyName.name == 'length') {
      return indexTarget.toSource() == left.target?.toSource();
    }

    // PrefixedIdentifier pattern: name.length
    if (left is PrefixedIdentifier && left.identifier.name == 'length') {
      return indexTarget is SimpleIdentifier &&
          indexTarget.name == left.prefix.name;
    }

    return false;
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseLastFix(context: context),
  ];
}

/// Warns when forEach with add is used instead of addAll.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: use_add_all, no_foreach_add
///
/// Example of **bad** code:
/// ```dart
/// items.forEach((item) => list.add(item));
/// for (final item in items) { list.add(item); }
/// ```
///
/// Example of **good** code:
/// ```dart
/// list.addAll(items);
/// ```
class PreferAddAllRule extends SaropaLintRule {
  PreferAddAllRule() : super(code: _code);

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

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        PreferAddAllFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'prefer_add_all',
    '[prefer_add_all] Looping with forEach or for-in to call add() one element at a time is verbose and slower than addAll(), which can pre-allocate capacity and copy elements in bulk. This pattern also obscures the intent of batch insertion. {v4}',
    correctionMessage:
        'Replace the forEach/for loop with list.addAll(items) to reduce boilerplate and enable bulk insertion optimization.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Check forEach pattern: items.forEach((item) => list.add(item))
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'forEach') return;

      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.isEmpty) return;

      final Argument firstArg = args.first;
      if (firstArg is! FunctionExpression) return;

      final FunctionBody body = firstArg.body;
      if (body is ExpressionFunctionBody) {
        final Expression expr = body.expression;
        if (expr is MethodInvocation && expr.methodName.name == 'add') {
          // Check if the argument to add is the forEach parameter
          final FormalParameterList? params = firstArg.parameters;
          if (params != null && params.parameters.isNotEmpty) {
            final String? paramName = params.parameters.first.name?.lexeme;
            final NodeList<Argument> addArgs = expr.argumentList.arguments;
            final firstAddArg = addArgs.isNotEmpty ? addArgs.first : null;
            if (firstAddArg is SimpleIdentifier &&
                firstAddArg.name == paramName) {
              reporter.atNode(node);
            }
          }
        }
      }
    });

    // Check for-in pattern: for (final item in items) { list.add(item); }
    context.addForStatement((ForStatement node) {
      final ForLoopParts parts = node.forLoopParts;
      if (parts is! ForEachPartsWithDeclaration) return;

      final Statement body = node.body;
      if (body is! Block) return;
      if (body.statements.length != 1) return;

      final Statement stmt = body.statements.first;
      if (stmt is! ExpressionStatement) return;

      final Expression expr = stmt.expression;
      if (expr is! MethodInvocation) return;
      if (expr.methodName.name != 'add') return;

      // Check if add argument matches loop variable
      final String loopVar = parts.loopVariable.name.lexeme;
      final NodeList<Argument> addArgs = expr.argumentList.arguments;
      final firstAddArg = addArgs.isNotEmpty ? addArgs.first : null;
      if (firstAddArg is SimpleIdentifier && firstAddArg.name == loopVar) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when duplicate numeric elements appear in collection literals.
///
/// Since: v4.4.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: no_duplicate_numbers, unique_number_elements
///
/// Duplicate numeric values in lists or sets are usually unintentional and
/// indicate copy-paste errors or logic mistakes. However, some legitimate
/// use cases exist (e.g., days-in-month arrays), which is why this rule
/// can be suppressed independently from string and object duplicate rules.
///
/// **Why this matters:**
/// - Duplicate numbers waste memory and may cause logic errors
/// - Sets silently ignore duplicates, leading to unexpected behavior
/// - Often indicates copy-paste mistakes
///
/// Example of **bad** code:
/// ```dart
/// final list = [1, 2, 1, 3];  // 1 is duplicated
/// final doubles = [1.5, 2.0, 1.5];  // 1.5 is duplicated
/// final prices = {9.99, 19.99, 9.99};  // Set silently ignores duplicate
/// ```
///
/// Example of **good** code:
/// ```dart
/// final list = [1, 2, 3, 4];
/// // ignore: avoid_duplicate_number_elements
/// const daysInMonth = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
/// ```
///
/// **Quick fix available:** Removes the duplicate element.
///
/// **Only flags Set literals.** List literals with duplicate values at
/// different indices (e.g. days-in-month arrays) are not flagged.
///
/// See also:
/// - `avoid_duplicate_string_elements` for string duplicates
/// - `avoid_duplicate_object_elements` for other duplicates
class AvoidDuplicateNumberElementsRule extends SaropaLintRule {
  AvoidDuplicateNumberElementsRule() : super(code: _code);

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
    'avoid_duplicate_number_elements',
    '[avoid_duplicate_number_elements] Duplicate numeric element in collection literal typically indicates a copy-paste error or logic mistake. In Sets, the duplicate is silently ignored, producing a smaller collection than expected. {v2}',
    correctionMessage:
        'Remove the duplicate numeric element. If intentional (e.g., days-in-month arrays), suppress with // ignore.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveDuplicateCollectionElementFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Only flag Set literals — duplicates in Sets are silently dropped
    // (producing a smaller collection than expected), which is almost
    // always a bug.  In Lists, duplicate numeric values at different
    // indices are semantically distinct and commonly intentional
    // (e.g. days-in-month arrays, quarter mappings).
    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      if (node.isSet) {
        _checkForDuplicateNumbers(node.elements, reporter, code);
      }
    });
  }
}

/// Warns when duplicate string elements appear in collection literals.
///
/// Since: v4.4.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: no_duplicate_strings, unique_string_elements
///
/// Duplicate string values in lists or sets indicate copy-paste errors or
/// unintentional repetition. This rule can be suppressed independently from
/// number and object duplicate rules.
///
/// **Why this matters:**
/// - Duplicate strings waste memory
/// - Sets silently ignore duplicates, leading to unexpected behavior
/// - Often indicates copy-paste mistakes or incomplete refactoring
///
/// Example of **bad** code:
/// ```dart
/// final list = ['a', 'b', 'a'];  // 'a' is duplicated
/// final set = {'hello', 'world', 'hello'};  // Set silently ignores duplicate
/// final urls = ['https://api.com', 'https://backup.com', 'https://api.com'];
/// ```
///
/// Example of **good** code:
/// ```dart
/// final list = ['a', 'b', 'c'];
/// final set = {'hello', 'world', 'foo'};
/// ```
///
/// **Quick fix available:** Removes the duplicate element.
///
/// See also:
/// - `avoid_duplicate_number_elements` for numeric duplicates
/// - `avoid_duplicate_object_elements` for other duplicates
class AvoidDuplicateStringElementsRule extends SaropaLintRule {
  AvoidDuplicateStringElementsRule() : super(code: _code);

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
    'avoid_duplicate_string_elements',
    '[avoid_duplicate_string_elements] Duplicate string element in collection literal typically indicates a copy-paste error or incomplete refactoring. In Sets, the duplicate is silently ignored, producing a smaller collection than expected. {v2}',
    correctionMessage:
        'Remove the duplicate string element or verify the values are intentionally repeated. In Sets, duplicates are silently discarded.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveDuplicateCollectionElementFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addListLiteral((ListLiteral node) {
      // Lists where position carries meaning may legitimately repeat values.
      if (_isPositionalStringList(node)) return;
      _checkForDuplicateStrings(node.elements, reporter, code, skipEmpty: true);
    });

    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      if (node.isSet) {
        _checkForDuplicateStrings(node.elements, reporter, code);
      }
    });
  }

  /// A list is positional when it is an argument to a call or constructor
  /// (fixed slots, e.g. `VCardValue.structured([...])`), or a const lookup
  /// table of 6+ elements indexed by position.
  static bool _isPositionalStringList(ListLiteral node) {
    final AstNode? parent = node.parent;
    if (parent is ArgumentList) return true;
    if (node.elements.length < 6) return false;
    if (node.constKeyword != null) return true;
    final AstNode? decl = parent is VariableDeclaration ? parent.parent : null;
    return decl is VariableDeclarationList && decl.isConst;
  }
}

/// Warns when duplicate object elements appear in collection literals.
///
/// Since: v4.4.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: no_duplicate_objects, unique_object_elements
///
/// This rule detects duplicate boolean literals, null literals, and
/// identifier references in collections. It complements the number and
/// string duplicate rules.
///
/// **Why this matters:**
/// - Duplicate references in lists are usually unintentional
/// - Boolean lists like `[true, false, true]` are typically errors
/// - Sets silently ignore duplicates, leading to unexpected size
///
/// Example of **bad** code:
/// ```dart
/// final list = [myObj, otherObj, myObj];  // myObj is duplicated
/// final bools = [true, false, true];  // true is duplicated
/// final nulls = [null, value, null];  // null is duplicated
/// ```
///
/// Example of **good** code:
/// ```dart
/// final list = [myObj, otherObj, thirdObj];
/// final bools = [true, false];
/// ```
///
/// **Quick fix available:** Removes the duplicate element.
///
/// See also:
/// - `avoid_duplicate_number_elements` for numeric duplicates
/// - `avoid_duplicate_string_elements` for string duplicates
class AvoidDuplicateObjectElementsRule extends SaropaLintRule {
  AvoidDuplicateObjectElementsRule() : super(code: _code);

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
    'avoid_duplicate_object_elements',
    '[avoid_duplicate_object_elements] Duplicate object reference or literal (bool, null, identifier) in collection typically indicates a copy-paste error. In Sets, the duplicate is silently ignored, producing a smaller collection than expected. {v2}',
    correctionMessage:
        'Remove the duplicate object element or verify the references are intentionally repeated. In Sets, duplicates are silently discarded.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        RemoveDuplicateCollectionElementFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addListLiteral((ListLiteral node) {
      // A list bound to a position-sensitive sequence parameter (gradient
      // `colors:`/`stops:`) routinely repeats an element on purpose — a
      // symmetric shimmer ramp is `[base, highlight, base]`, and the bookend
      // repetition is required by the visual shape, not a copy-paste error.
      // Flagging it forced ignores on every symmetric gradient.
      if (_isPositionSensitiveSequenceList(node)) return;

      _checkForDuplicateObjects(node.elements, reporter, code);
    });

    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      if (node.isSet) {
        _checkForDuplicateObjects(node.elements, reporter, code);
      }
    });
  }
}

/// Named parameters whose list values are ordered, position-sensitive
/// sequences where deliberate repetition (e.g. a symmetric gradient ramp or a
/// matched color/stop pair) is idiomatic rather than a duplicate-object bug.
const Set<String> _positionSensitiveSequenceParams = <String>{
  'colors',
  'stops',
};

/// True when [node] is the value of a `colors:`/`stops:` named argument, where
/// a repeated entry is part of the intended ordered sequence.
bool _isPositionSensitiveSequenceList(ListLiteral node) {
  final AstNode? parent = node.parent;
  if (parent is! NamedArgument) return false;
  return _positionSensitiveSequenceParams.contains(parent.name.lexeme);
}

/// Suggests const constructor calls in list literals when possible.
///
/// Since: v4.13.0 | Rule version: v1
///
/// List items should be const when possible. Non-const static items
/// (e.g. no-argument constructor calls) in list literals can be marked
/// const to avoid repeated allocation. Only no-argument constructor
/// calls are flagged; constructors with arguments are skipped.
///
/// **Bad:**
/// ```dart
/// const list = [SizedBox(), Icon(Icons.add)];
/// ```
///
/// **Good:**
/// ```dart
/// const list = [const SizedBox(), Icon(Icons.add)];
/// ```
class RequireConstListItemsRule extends SaropaLintRule {
  RequireConstListItemsRule() : super(code: _code);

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
    'require_const_list_items',
    '[require_const_list_items] List item could be const. Prefer const for static constructor calls in list literals when possible.',
    correctionMessage:
        'Add const before the constructor call so the item is const.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addListLiteral((ListLiteral node) {
      for (final CollectionElement element in node.elements) {
        if (element is! InstanceCreationExpression) continue;
        final expr = element;
        if (expr.keyword?.lexeme == 'const') continue;
        if (expr.argumentList.arguments.isNotEmpty) continue;
        reporter.atNode(expr, _code);
      }
    });
  }

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddConstToListItemFix(context: context),
  ];
}

/// Prefer asMap().entries for indexed iteration over manual index.
///
/// Since: v4.13.0 | Rule version: v2
///
/// Reports only the plain walk `for (i = 0; i < x.length; i++)` where the
/// rewrite is possible. It stays silent when the bounded receiver is not a
/// [List] (`String`, `Set`, custom types have no `asMap()`), when the body
/// moves the index itself, reads a neighbor such as `x[i + 1]`, or indexes a
/// separate state list that it also writes.
///
/// **Bad:**
/// ```dart
/// for (var i = 0; i < list.length; i++) {
///   print(list[i]);
/// }
/// ```
///
/// **Good:**
/// ```dart
/// for (final entry in list.asMap().entries) {
///   print('${entry.key}: ${entry.value}');
/// }
/// ```
class PreferAsmapOverIndexedIterationRule extends SaropaLintRule {
  PreferAsmapOverIndexedIterationRule() : super(code: _code);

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
    'prefer_asmap_over_indexed_iteration',
    '[prefer_asmap_over_indexed_iteration] Prefer asMap().entries for indexed iteration over manual index variable. {v2}',
    // `.indexed` is the Dart 3 alternative that avoids building a map view.
    correctionMessage:
        'Consider using list.asMap().entries or list.indexed to iterate with index and value.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addForStatement((ForStatement node) {
      final parts = node.forLoopParts;
      if (parts is! ForPartsWithDeclarations) return;
      final NodeList<VariableDeclaration> vars = parts.variables.variables;
      if (vars.length != 1) return;
      final indexVar = vars.first;
      final indexName = indexVar.name.lexeme;
      final condition = parts.condition;
      if (condition is! BinaryExpression) return;
      if (condition.operator.type != TokenType.LT) return;
      // The left side must be the bare index: `i + 1 < x.length` is an
      // adjacent-pair walk that needs the index after any rewrite.
      if (!_isIdentifierNamed(condition.leftOperand, indexName)) return;
      // `list.length` on a simple-identifier receiver is a PrefixedIdentifier,
      // not a PropertyAccess; matching only PropertyAccess missed the canonical
      // `i < list.length` loop bound on a plain variable (BUG FIX 2026-07-16).
      final rightOperand = condition.rightOperand;
      final Expression? bound = switch (rightOperand) {
        PropertyAccess(propertyName: SimpleIdentifier(name: 'length')) =>
          rightOperand.realTarget,
        PrefixedIdentifier(identifier: SimpleIdentifier(name: 'length')) =>
          rightOperand.prefix,
        _ => null,
      };
      // asMap() is declared on List only. A String, Set or custom type with
      // `length` + `[]` would not compile after the suggested rewrite.
      if (bound == null || !_isList(bound.staticType)) return;
      // asMap().entries and .indexed visit every element once, so only a
      // unit stride can be rewritten (`i += 2` cannot).
      if (parts.updaters.length != 1) return;
      if (!_isUnitStep(parts.updaters.first, indexName)) return;
      // The index is the algorithm, not bookkeeping, when the loop does not
      // start at 0 (e.g. the inner `j = i + 1` of a pairwise scan) or when
      // it seeds a nested loop's range (the outer `i` of that scan).
      final Expression? init = indexVar.initializer;
      if (init is! IntegerLiteral || init.value != 0) return;
      if (_indexFeedsNestedLoop(node.body, indexName)) return;
      final Set<String> targets = _indexedTargets(node.body, indexName);
      if (targets.isEmpty) return;
      // The index also addresses a second collection: asMap() on one list
      // would not remove the index.
      if (targets.length > 1) return;
      final String boundTarget = bound.toSource();
      if (_indexDrivesBody(node.body, indexName, boundTarget, targets.first)) {
        return;
      }
      // The iterated list grows/shrinks in the loop (BFS style): asMap()
      // would throw ConcurrentModificationError.
      if (_mutatesTarget(node.body, boundTarget)) return;
      reporter.atNode(node);
    });
  }

  /// True when [type] is a [List] or a subtype of it. Unresolved and `dynamic`
  /// receivers return false, because `asMap()` cannot be proven to exist.
  static bool _isList(DartType? type) {
    // A type parameter (`T extends List<int>`) is judged by its bound.
    if (type is TypeParameterType) return _isList(type.bound);
    if (type is! InterfaceType) return false;
    return type.isDartCoreList ||
        type.allSupertypes.any((InterfaceType t) => t.isDartCoreList);
  }

  static bool _isIdentifierNamed(Expression node, String name) =>
      node is SimpleIdentifier && node.name == name;

  /// True for `i++`, `++i` and `i += 1`.
  static bool _isUnitStep(Expression updater, String indexName) {
    return switch (updater) {
      PostfixExpression(:final operator, :final operand) =>
        operator.type == TokenType.PLUS_PLUS &&
            _isIdentifierNamed(operand, indexName),
      PrefixExpression(:final operator, :final operand) =>
        operator.type == TokenType.PLUS_PLUS &&
            _isIdentifierNamed(operand, indexName),
      AssignmentExpression(
        :final operator,
        :final leftHandSide,
        rightHandSide: IntegerLiteral(value: 1),
      ) =>
        operator.type == TokenType.PLUS_EQ &&
            _isIdentifierNamed(leftHandSide, indexName),
      _ => false,
    };
  }

  /// True when the body uses the index in a way an element-wise loop cannot
  /// express. [indexed] is the single receiver indexed by the bare index.
  static bool _indexDrivesBody(
    Statement body,
    String indexName,
    String boundTarget,
    String indexed,
  ) {
    // A bare-indexed list other than the bounded one is only a problem when it
    // is written (visited/used flags). A read-only parallel list is still a
    // genuine `.indexed` candidate.
    final visitor = _IndexDrivenVisitor(
      indexName,
      boundTarget,
      indexed == boundTarget ? null : indexed,
    );
    body.accept(visitor);
    return visitor.found;
  }

  static bool _indexFeedsNestedLoop(Statement body, String indexName) {
    var found = false;
    body.accept(_NestedLoopBoundVisitor(indexName, () => found = true));
    return found;
  }

  static Set<String> _indexedTargets(Statement body, String indexName) {
    final Set<String> targets = <String>{};
    body.visitChildren(_IndexAccessVisitor(indexName, targets.add));
    return targets;
  }

  static const Set<String> _mutators = <String>{
    'add',
    'addAll',
    'insert',
    'insertAll',
    'remove',
    'removeAt',
    'removeLast',
    'removeWhere',
    'removeRange',
    'clear',
  };

  static bool _mutatesTarget(Statement body, String target) {
    var found = false;
    body.accept(_MutationVisitor(target, _mutators, () => found = true));
    return found;
  }
}

/// Detects a call to a growing/shrinking method on `_target`.
class _MutationVisitor extends RecursiveAstVisitor<void> {
  _MutationVisitor(this._target, this._mutators, this._onMatch);

  final String _target;
  final Set<String> _mutators;
  final void Function() _onMatch;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_mutators.contains(node.methodName.name) &&
        node.target?.toSource() == _target) {
      _onMatch();
    }
    super.visitMethodInvocation(node);
  }
}

/// Sets [found] when a loop body shows that the index is load-bearing:
/// it writes the index (`i++` to skip an escape), reads a neighbor of the
/// bounded list (`x[i + 1]`), or assigns an element of [_stateTarget].
class _IndexDrivenVisitor extends RecursiveAstVisitor<void> {
  _IndexDrivenVisitor(this._indexName, this._boundTarget, this._stateTarget);

  final String _indexName;
  final String _boundTarget;

  /// Parallel list indexed instead of the bounded one; null when they match.
  final String? _stateTarget;

  bool found = false;

  /// Records a write to the index itself or to a state list element.
  void _checkWrite(Expression written) {
    if (written is SimpleIdentifier && written.name == _indexName) found = true;
    // Any element counts: entries not yet visited can be overwritten.
    if (_stateTarget != null &&
        written is IndexExpression &&
        written.target?.toSource() == _stateTarget) {
      found = true;
    }
  }

  /// Only `++`/`--` write; `x!`, `-i` and `!x` are plain reads.
  void _checkStep(TokenType operator, Expression operand) {
    if (operator == TokenType.PLUS_PLUS || operator == TokenType.MINUS_MINUS) {
      _checkWrite(operand);
    }
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    _checkWrite(node.leftHandSide);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    _checkStep(node.operator.type, node.operand);
    super.visitPostfixExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    _checkStep(node.operator.type, node.operand);
    super.visitPrefixExpression(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    final Expression index = node.index;
    final bool isBare = index is SimpleIdentifier && index.name == _indexName;
    // `x[i + 1]`, `x[i - 1]` and the like keep the index after any rewrite.
    if (!isBare && node.target?.toSource() == _boundTarget) {
      index.accept(_IdentifierMentionVisitor(_indexName, () => found = true));
    }
    super.visitIndexExpression(node);
  }
}

/// Detects a nested `for` whose declaration or condition reads [_indexName].
class _NestedLoopBoundVisitor extends RecursiveAstVisitor<void> {
  _NestedLoopBoundVisitor(this._indexName, this._onMatch);

  final String _indexName;
  final void Function() _onMatch;

  @override
  void visitForStatement(ForStatement node) {
    final ForLoopParts parts = node.forLoopParts;
    if (parts is ForPartsWithDeclarations) {
      final Iterable<AstNode?> bounds = <AstNode?>[
        ...parts.variables.variables.map(
          (VariableDeclaration v) => v.initializer,
        ),
        parts.condition,
      ];
      for (final AstNode? bound in bounds) {
        if (bound != null && _mentions(bound)) {
          _onMatch();
          return;
        }
      }
    }
    super.visitForStatement(node);
  }

  bool _mentions(AstNode node) {
    var hit = false;
    node.accept(_IdentifierMentionVisitor(_indexName, () => hit = true));
    return hit;
  }
}

class _IdentifierMentionVisitor extends RecursiveAstVisitor<void> {
  _IdentifierMentionVisitor(this._name, this._onMatch);

  final String _name;
  final void Function() _onMatch;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == _name) _onMatch();
  }
}

class _IndexAccessVisitor extends RecursiveAstVisitor<void> {
  _IndexAccessVisitor(this._indexName, this._onMatch);

  final String _indexName;
  final void Function(String target) _onMatch;

  @override
  void visitIndexExpression(IndexExpression node) {
    final index = node.index;
    if (index is SimpleIdentifier && index.name == _indexName) {
      _onMatch(node.target?.toSource() ?? '');
    }
    super.visitIndexExpression(node);
  }
}

// =============================================================================
// Shared helpers for duplicate element detection
// =============================================================================

/// Checks for duplicate numeric literals in a collection.
void _checkForDuplicateNumbers(
  NodeList<CollectionElement> elements,
  SaropaDiagnosticReporter reporter,
  LintCode code,
) {
  final Set<String> seen = <String>{};
  for (final CollectionElement element in elements) {
    if (element is! Expression) continue;
    if (element is! IntegerLiteral && element is! DoubleLiteral) continue;

    final String source = element.toSource();
    if (seen.contains(source)) {
      reporter.atNode(element);
    } else {
      seen.add(source);
    }
  }
}

/// Checks for duplicate string literals in a collection.
void _checkForDuplicateStrings(
  NodeList<CollectionElement> elements,
  SaropaDiagnosticReporter reporter,
  LintCode code, {
  bool skipEmpty = false,
}) {
  final Set<String> seen = <String>{};
  for (final CollectionElement element in elements) {
    if (element is! Expression) continue;
    if (element is! StringLiteral) continue;
    if (skipEmpty && element is SimpleStringLiteral && element.value.isEmpty) {
      continue;
    }

    final String source = element.toSource();
    if (seen.contains(source)) {
      reporter.atNode(element);
    } else {
      seen.add(source);
    }
  }
}

/// Checks for duplicate object literals/identifiers in a collection.
void _checkForDuplicateObjects(
  NodeList<CollectionElement> elements,
  SaropaDiagnosticReporter reporter,
  LintCode code,
) {
  final Set<String> seen = <String>{};
  for (final CollectionElement element in elements) {
    if (element is! Expression) continue;

    // Skip numeric and string literals (handled by other rules)
    if (element is IntegerLiteral ||
        element is DoubleLiteral ||
        element is StringLiteral) {
      continue;
    }

    // Check other literals (bool, null) and identifiers
    if (element is! Literal && element is! SimpleIdentifier) continue;

    final String source = element.toSource();
    if (seen.contains(source)) {
      reporter.atNode(element);
    } else {
      seen.add(source);
    }
  }
}

/// Quick fix that removes a duplicate element from a collection.

/// Warns when a List is used for frequent contains() checks.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Alias: use_set_for_contains, set_over_list_lookup
///
/// Using Set for lookups is O(1) vs O(n) for List.
///
/// Example of **bad** code:
/// ```dart
/// final allowedItems = ['a', 'b', 'c'];
/// if (allowedItems.contains(value)) { ... }  // O(n) lookup
/// ```
///
/// Example of **good** code:
/// ```dart
/// final allowedItems = {'a', 'b', 'c'};
/// if (allowedItems.contains(value)) { ... }  // O(1) lookup
/// ```
class PreferSetForLookupRule extends SaropaLintRule {
  PreferSetForLookupRule() : super(code: _code);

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
    'prefer_set_for_lookup',
    '[prefer_set_for_lookup] Calling contains() on a List performs a linear O(n) scan through every element, while a Set uses hash-based O(1) lookup. For collections used primarily for membership testing, this causes unnecessary performance degradation. {v5}',
    correctionMessage:
        'Change the collection type from List to Set to use hash-based O(1) lookup instead of linear O(n) scanning.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'contains') return;

      final Expression? target = node.realTarget;
      if (target == null) return;

      final DartType? targetType = target.staticType;
      if (targetType == null) return;

      final String typeName = targetType.getDisplayString();
      // Only warn for List types (not Set or other collections)
      if (typeName.startsWith('List<')) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when a for loop uses a non-standard increment (e.g. `i += 2`, `i = i + 3`).
///
/// **Developer notes:**
/// - Only [ForParts] (C-style) loops are checked; for-in and for-elements are ignored.
/// - Exemption: if a comment on the same line as the `for` or the line immediately
///   above contains one of (step, increment, spacing, stride, non-standard, intentional),
///   the rule does not report. This aligns with the correction message and allows
///   intentional patterns (e.g. drawing at fixed step sizes) without false positives.
/// - Comment text is matched case-insensitively; heuristics avoid unrelated prose.
/// - Performance: one [LineInfo] lookup and a bounded comment walk per for statement.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v2
///
/// Alias: standard_for_increment, no_non_standard_increment
///
/// **BAD:**
/// ```dart
/// for (int i = 0; i < 10; i += 2) { } // Non-standard increment
/// for (int i = 0; i < 10; i = i + 3) { } // Verbose increment
/// ```
///
/// **GOOD:**
/// ```dart
/// for (int i = 0; i < 10; i++) { } // Standard increment
/// for (int i = 0; i < 10; i += 1) { } // Also acceptable
/// // Step by 8 for fixed horizontal spacing (intentional).
/// for (var x = 0; x < width; x += 8) { }
/// ```
class PreferCorrectForLoopIncrementRule extends SaropaLintRule {
  PreferCorrectForLoopIncrementRule() : super(code: _code);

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
    'prefer_correct_for_loop_increment',
    '[prefer_correct_for_loop_increment] Non-standard for loop increment (e.g., i += 2, i = i + 3) reduces readability and can hide off-by-one errors. Standard i++ makes the iteration pattern immediately recognizable to all developers. {v2}',
    correctionMessage:
        'Use i++ for standard iteration, or add a comment explaining why a non-standard increment step is necessary.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        AddForLoopIncrementCommentFix(context: context),
  ];

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addForStatement((ForStatement node) {
      final ForLoopParts parts = node.forLoopParts;
      if (parts is! ForParts) return;

      // Check for updaters (the part after the second semicolon)
      final NodeList<Expression> updaters = parts.updaters;
      if (updaters.isEmpty) return;

      final bool hasExemption = _hasExplanatoryIncrementComment(
        node,
        context.lineInfo,
      );

      for (final Expression updater in updaters) {
        // Check for compound assignment like i += 2
        if (updater is AssignmentExpression) {
          final String op = updater.operator.lexeme;
          if (op == '+=' || op == '-=') {
            final Expression right = updater.rightHandSide;
            if (right is IntegerLiteral && right.value != 1) {
              if (!hasExemption) reporter.atNode(updater);
            }
          }
        }
        // Check for verbose i = i + n pattern
        if (updater is AssignmentExpression && updater.operator.lexeme == '=') {
          final Expression right = updater.rightHandSide;
          if (right is BinaryExpression) {
            // i = i + n or i = i - n
            if (right.operator.type == TokenType.PLUS ||
                right.operator.type == TokenType.MINUS) {
              final Expression rightOperand = right.rightOperand;
              if (rightOperand is IntegerLiteral && rightOperand.value != 1) {
                if (!hasExemption) reporter.atNode(updater);
              }
            }
          }
        }
      }
    });
  }

  /// True if the for statement has a comment on its line or the line above
  /// that explains the non-standard increment (e.g. step, spacing, intentional).
  static bool _hasExplanatoryIncrementComment(
    ForStatement node,
    LineInfo lineInfo,
  ) {
    final int forLine = lineInfo.getLocation(node.offset).lineNumber;
    final List<String> commentTexts = [];

    void collectRelevantComments(Token? token) {
      Token? comment = token?.precedingComments;
      while (comment != null) {
        final int commentLine = lineInfo.getLocation(comment.offset).lineNumber;
        if (commentLine == forLine || commentLine == forLine - 1) {
          commentTexts.add(comment.lexeme);
        }
        comment = comment.next;
      }
    }

    collectRelevantComments(node.beginToken);
    final Statement body = node.body;
    if (body is Block) {
      collectRelevantComments(body.beginToken);
    }
    if (commentTexts.isEmpty) return false;

    final String combined = commentTexts.join(' ').toLowerCase();
    return _incrementExplanationPattern.hasMatch(combined);
  }

  static final RegExp _incrementExplanationPattern = RegExp(
    r'\b(step|increment|spacing|stride|non-?standard|intentional)\b',
    caseSensitive: false,
  );
}

/// Warns when a for loop has impossible or unreachable bounds.
///
/// Since: v2.0.0 | Updated: v4.13.0 | Rule version: v3
///
/// Alias: no_impossible_for_loop, unreachable_loop_body
///
/// For loops with impossible conditions never execute or run infinitely.
///
/// **BAD:**
/// ```dart
/// for (int i = 10; i < 5; i++) { } // Never executes
/// for (int i = 0; i > 10; i++) { } // Never executes
/// for (int i = 0; i < 10; i--) { } // Infinite loop
/// ```
///
/// **GOOD:**
/// ```dart
/// for (int i = 0; i < 10; i++) { } // Standard ascending
/// for (int i = 10; i > 0; i--) { } // Standard descending
/// ```
class AvoidUnreachableForLoopRule extends SaropaLintRule {
  AvoidUnreachableForLoopRule() : super(code: _code);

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
    'avoid_unreachable_for_loop',
    '[avoid_unreachable_for_loop] For loop with impossible bounds will never execute, resulting in dead code. This often indicates a logic error, typo, or incorrect increment direction. Unreachable loops can hide bugs, confuse maintainers, and lead to missed updates or calculations. {v3}',
    correctionMessage:
        'Review the loop condition and increment direction. Ensure the bounds allow the loop to execute at least once, and correct any off-by-one errors or typos. Add tests to verify loop behavior.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addForStatement((ForStatement node) {
      final ForLoopParts parts = node.forLoopParts;
      if (parts is! ForParts) return;

      // Get initialization value if it's a simple integer
      int? initValue;
      if (parts is ForPartsWithDeclarations) {
        final NodeList<VariableDeclaration> vars = parts.variables.variables;
        if (vars.length == 1) {
          final Expression? init = vars.first.initializer;
          if (init is IntegerLiteral) {
            initValue = init.value;
          }
        }
      }

      // Get condition
      final Expression? condition = parts.condition;
      if (condition is! BinaryExpression) return;

      final TokenType op = condition.operator.type;
      final Expression left = condition.leftOperand;
      final Expression right = condition.rightOperand;

      // Get bound value if it's a simple integer
      int? boundValue;
      if (right is IntegerLiteral) {
        boundValue = right.value;
      }

      // Check for impossible initial conditions
      if (initValue != null && boundValue != null) {
        // i = 10; i < 5 (start > end with <)
        if ((op == TokenType.LT || op == TokenType.LT_EQ) &&
            initValue > boundValue) {
          reporter.atNode(condition);
          return;
        }
        // i = 5; i > 10 (start < end with >)
        if ((op == TokenType.GT || op == TokenType.GT_EQ) &&
            initValue < boundValue) {
          reporter.atNode(condition);
          return;
        }
      }

      // Check for mismatched increment direction
      final NodeList<Expression> updaters = parts.updaters;
      if (updaters.isEmpty) return;

      final Expression updater = updaters.first;
      bool? isIncrementing;

      if (updater is PostfixExpression) {
        isIncrementing = updater.operator.type == TokenType.PLUS_PLUS;
      } else if (updater is PrefixExpression) {
        isIncrementing = updater.operator.type == TokenType.PLUS_PLUS;
      } else if (updater is AssignmentExpression) {
        final String opLex = updater.operator.lexeme;
        if (opLex == '+=') {
          final Expression r = updater.rightHandSide;
          if (r is IntegerLiteral && r.value != null) {
            isIncrementing = r.value! > 0;
          }
        } else if (opLex == '-=') {
          final Expression r = updater.rightHandSide;
          if (r is IntegerLiteral && r.value != null) {
            isIncrementing = r.value! < 0;
          }
        }
      }

      if (isIncrementing == null) return;

      // Check for mismatched direction: i < n with i-- or i > n with i++
      final String varName = left is SimpleIdentifier ? left.name : '';
      if (varName.isEmpty) return;

      // i < bound with decrement = infinite loop
      if ((op == TokenType.LT || op == TokenType.LT_EQ) && !isIncrementing) {
        reporter.atNode(condition);
      }
      // i > bound with increment = infinite loop (if start < bound)
      if ((op == TokenType.GT || op == TokenType.GT_EQ) && isIncrementing) {
        reporter.atNode(condition);
      }
    });
  }
}

/// Warns when collections handle nullable items without null-aware spread.
///
/// Since: v0.1.4 | Updated: v4.13.0 | Rule version: v5
///
/// Dart 3 supports null-aware elements (?element) in collections.
/// This avoids explicit null checks when adding nullable items.
///
/// **BAD:**
/// ```dart
/// final items = [
///   item1,
///   if (item2 != null) item2,
/// ];
/// ```
///
/// **GOOD:**
/// ```dart
/// final items = [
///   item1,
///   ?item2,
/// ];
/// ```
class PreferNullAwareElementsRule extends SaropaLintRule {
  PreferNullAwareElementsRule() : super(code: _code);

  /// Code style improvement.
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

  @override
  List<SaropaFixGenerator> get fixGenerators => [
    ({required CorrectionProducerContext context}) =>
        UseNullAwareElementFix(context: context),
  ];

  static const LintCode _code = LintCode(
    'prefer_null_aware_elements',
    '[prefer_null_aware_elements] Explicit null check with if (x != null) x in collection literals is verbose. Dart 3 supports the ?element syntax, which eliminates the boilerplate and expresses nullable inclusion more concisely. {v5}',
    correctionMessage:
        'Replace `if (x != null) x` with `?x` to use the Dart 3 null-aware element syntax and reduce collection boilerplate.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addIfElement((node) {
      // Check for pattern: if (x != null) x
      final condition = node.expression;
      if (condition is! BinaryExpression) {
        return;
      }

      if (condition.operator.lexeme != '!=') {
        return;
      }

      // Check if comparing to null
      final right = condition.rightOperand;
      if (right is! NullLiteral) {
        return;
      }

      // Get the variable being checked
      final left = condition.leftOperand;
      if (left is! SimpleIdentifier) {
        return;
      }

      final varName = left.name;

      // Check if then element is just that variable
      final thenElement = node.thenElement;
      if (thenElement is! Expression) {
        return;
      }

      if (thenElement is SimpleIdentifier && thenElement.name == varName) {
        reporter.atNode(node);
      }
    });
  }
}

/// Warns when iterable operations chain to List when lazy iteration suffices.
///
/// Since: v2.1.0 | Updated: v4.13.0 | Rule version: v2
///
/// Chaining .map().where().toList() creates intermediate lists.
/// If only iterating once, keep it lazy for better memory usage.
///
/// **BAD:**
/// ```dart
/// for (final item in items.map((x) => x.name).where((n) => n.isNotEmpty).toList()) {
///   print(item);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// for (final item in items.map((x) => x.name).where((n) => n.isNotEmpty)) {
///   print(item);
/// }
/// ```
///
/// **ALSO OK:**
/// ```dart
/// // toList() is fine when you need the list itself
/// final names = items.map((x) => x.name).toList();
/// names.add('extra');
/// ```
class PreferIterableOperationsRule extends SaropaLintRule {
  PreferIterableOperationsRule() : super(code: _code);

  /// Performance improvement for large collections.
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
    'prefer_iterable_operations',
    '[prefer_iterable_operations] Calling .toList() at the end of an iterable chain inside a for-in loop forces eager evaluation and allocates an intermediate list that is iterated once and then discarded. This wastes memory and CPU cycles. {v2}',
    correctionMessage:
        'Remove .toList() to keep the iteration lazy and eliminate the unnecessary intermediate list allocation.',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addForStatement((node) {
      final forParts = node.forLoopParts;
      if (forParts is! ForEachPartsWithDeclaration) {
        return;
      }

      // Check if iterable ends with toList()
      final iterable = forParts.iterable;
      if (iterable is! MethodInvocation) {
        return;
      }

      if (iterable.methodName.name != 'toList' &&
          iterable.methodName.name != 'toSet') {
        return;
      }

      // Check if there's a chain before toList
      final target = iterable.target;
      if (target is! MethodInvocation) {
        return;
      }

      // Common chained methods that return iterables
      final chainMethods = ['map', 'where', 'expand', 'take', 'skip'];
      if (chainMethods.contains(target.methodName.name)) {
        reporter.atNode(iterable.methodName, code);
      }
    });
  }
}

/// Warns when widgets in lists lack a Key for efficient updates.
///
/// Since: v2.3.9 | Updated: v4.13.0 | Rule version: v4
///
/// Alias: list_item_key, require_widget_key, no_keyless_list_items
///
/// Flutter uses keys to identify widgets in lists. Without keys, Flutter
/// may inefficiently rebuild widgets or lose widget state during reordering.
///
/// **BAD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) => ListTile(title: Text(items[index])),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, index) => ListTile(
///     key: ValueKey(items[index].id),
///     title: Text(items[index].name),
///   ),
/// )
/// ```
class RequireKeyForCollectionRule extends SaropaLintRule {
  RequireKeyForCollectionRule() : super(code: _code);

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
    'require_key_for_collection',
    '[require_key_for_collection] List items in dynamic collections (ListView, GridView, etc.) must have a Key to preserve child widget state (e.g., TextField input, animations) when the list reorders or updates. Missing keys can cause UI bugs, loss of user input, broken animations, and confusing user experiences. This is a common source of hard-to-debug Flutter widget tree issues. {v5}',
    correctionMessage:
        'Add a Key (such as ValueKey, ObjectKey, or UniqueKey) to each list item. Ensure the key is unique and stable for each item, especially when items are reordered or updated. Document key usage in your builder methods to prevent state loss.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// List builder widgets that need keyed children.
  static const Set<String> _listBuilderWidgets = <String>{
    'ListView',
    'GridView',
    'CustomScrollView',
    'SliverList',
    'SliverGrid',
    'ReorderableListView',
    'AnimatedList',
  };

  /// Builder methods that indicate dynamic list building.
  static const Set<String> _builderMethods = <String>{
    'builder',
    'separated',
    'custom',
  };

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Syntactic path: unresolved, `ListView.builder(...)` presents as a
    // MethodInvocation with a SimpleIdentifier target.
    context.addMethodInvocation((MethodInvocation node) {
      final Expression? target = node.target;
      if (target is! SimpleIdentifier) return;

      if (_listBuilderWidgets.contains(target.name) &&
          _builderMethods.contains(node.methodName.name)) {
        _scanItemBuilderArg(node.argumentList, reporter);
      }
    });

    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      final ConstructorName cn = node.constructorName;
      final String typeName = cn.type.name.lexeme;
      final String? ctorName = cn.name?.name;

      // Resolved path: `ListView.builder` / `GridView.builder` are named
      // constructors, so under resolution they become InstanceCreationExpression
      // and the MethodInvocation handler above never sees them — missing the
      // primary case in a resolved scan (BUG FIX 2026-07-16). Read the type
      // syntactically (`name.lexeme`) so the check does not depend on the widget
      // type resolving.
      final bool isBuilderConstructor =
          _listBuilderWidgets.contains(typeName) &&
          ctorName != null &&
          _builderMethods.contains(ctorName);

      // Unnamed constructors that take an itemBuilder directly.
      final bool isDirectBuilderWidget =
          typeName == 'ReorderableListView' ||
          typeName == 'AnimatedList' ||
          typeName == 'SliverAnimatedList';

      if (isBuilderConstructor || isDirectBuilderWidget) {
        _scanItemBuilderArg(node.argumentList, reporter);
      }
    });
  }

  /// Runs the missing-key check on the `itemBuilder:` argument of [args], when
  /// present. Shared by the syntactic (method-invocation) and resolved
  /// (instance-creation) detection paths.
  void _scanItemBuilderArg(
    ArgumentList args,
    SaropaDiagnosticReporter reporter,
  ) {
    for (final Argument arg in args.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'itemBuilder') {
        final Expression builderExpr = arg.argumentExpression;
        if (builderExpr is FunctionExpression) {
          _checkBuilderForKey(builderExpr, reporter);
        }
      }
    }
  }

  void _checkBuilderForKey(
    FunctionExpression builder,
    SaropaDiagnosticReporter reporter,
  ) {
    final FunctionBody body = builder.body;

    // Get the returned widget expression
    Expression? returnedWidget;

    if (body is ExpressionFunctionBody) {
      returnedWidget = body.expression;
    } else if (body is BlockFunctionBody) {
      // Find return statement
      for (final Statement stmt in body.block.statements) {
        if (stmt is ReturnStatement && stmt.expression != null) {
          returnedWidget = stmt.expression;
          break;
        }
      }
    }

    if (returnedWidget == null) return;

    // Check if the returned widget has a key
    if (returnedWidget is InstanceCreationExpression) {
      if (!_hasKeyArgument(returnedWidget)) {
        reporter.atNode(returnedWidget.constructorName, code);
      }
    }
  }

  bool _hasKeyArgument(InstanceCreationExpression widget) {
    for (final Argument arg in widget.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'key') {
        return true;
      }
    }
    return false;
  }
}

/// Warns when .forEach() is called with a function literal instead of a for-in loop.
///
/// For-in supports break, continue, return, and await; forEach does not.
///
/// **Bad:**
/// ```dart
/// items.forEach((e) => print(e));
/// items.forEach((e) { doSomething(e); });
/// ```
///
/// **Good:**
/// ```dart
/// for (final e in items) { print(e); }
/// items.forEach(print);  // tearoff is OK
/// ```
class AvoidFunctionLiteralsInForeachCallsRule extends SaropaLintRule {
  AvoidFunctionLiteralsInForeachCallsRule() : super(code: _code);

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
  String get exampleBad =>
      'items.forEach((e) { process(e); });  // function literal';

  @override
  String get exampleGood => 'items.forEach(process);  // tear-off, OK';

  static const LintCode _code = LintCode(
    'avoid_function_literals_in_foreach_calls_no_maps',
    '[avoid_function_literals_in_foreach_calls_no_maps] forEach called with a function literal. Prefer a for-in loop for break/continue/return/await support.',
    correctionMessage: 'Replace with: for (final element in target) { ... }',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addMethodInvocation((MethodInvocation node) {
      if (node.methodName.name != 'forEach') return;
      final NodeList<Argument> args = node.argumentList.arguments;
      if (args.length != 1) return;
      if (args.first is! FunctionExpression) return;
      final DartType? targetType = node.realTarget?.staticType;
      if (targetType != null && _isMapType(targetType)) return;
      reporter.atNode(node);
    });
  }

  bool _isMapType(DartType type) {
    if (type is InterfaceType) {
      final String? name = type.element.name;
      if (name == 'Map') return true;
    }
    return false;
  }
}

/// Prefer inline collection literal over empty literal followed by add/addAll.
///
/// Flags a local variable initialized with an empty list/set literal and
/// immediately followed by one or more .add() or .addAll() calls on the same
/// variable with no other use in between. Only applies to consecutive
/// statements in the same block (conditional or loop adds are not inlined).
///
/// **Bad:** `final items = <String>[];` then `items.add('a'); items.add('b');`
/// **Good:** `final items = <String>['a', 'b'];`
class PreferInlinedAddsRule extends SaropaLintRule {
  PreferInlinedAddsRule() : super(code: _code);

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
    'prefer_inlined_adds_strict',
    '[prefer_inlined_adds_strict] Prefer inline collection literal instead of empty literal followed by add/addAll.',
    correctionMessage:
        'Replace with a single literal containing the elements (e.g. <String>[\'a\', \'b\']).',
    severity: DiagnosticSeverity.INFO,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addBlock((Block block) {
      final statements = block.statements;
      for (int i = 0; i < statements.length - 1; i++) {
        final stmt = statements[i];
        if (stmt is! VariableDeclarationStatement) continue;
        final decl = stmt.variables;
        if (decl.variables.length != 1) continue;
        final variable = decl.variables.first;
        final init = variable.initializer;
        if (!_isEmptyListOrSet(init)) continue;
        final varName = variable.name.lexeme;
        int j = i + 1;
        while (j < statements.length && _isAddCall(statements[j], varName)) {
          j++;
        }
        if (j > i + 1) {
          reporter.atNode(variable);
        }
      }
    });
  }

  bool _isEmptyListOrSet(Expression? expr) {
    if (expr is ListLiteral) return expr.elements.isEmpty;
    if (expr is SetOrMapLiteral) return expr.elements.isEmpty;
    return false;
  }

  bool _isAddCall(Statement stmt, String varName) {
    if (stmt is! ExpressionStatement) return false;
    final expr = stmt.expression;
    if (expr is! MethodInvocation) return false;
    final target = expr.target;
    if (target is! SimpleIdentifier) return false;
    if (target.name != varName) return false;
    final name = expr.methodName.name;
    return name == 'add' || name == 'addAll';
  }
}

// =============================================================================
// prefer_for_elements_to_map_from_iterable
// =============================================================================

/// Warns when `Map.fromIterable` can be replaced with a for-element map
/// literal.
///
/// Since: v9.10.0 | Rule version: v1
///
/// The for-element syntax `{ for (final e in items) key: value }` is more
/// concise and idiomatic than `Map.fromIterable(items, key: ..., value: ...)`.
///
/// **BAD:**
/// ```dart
/// final map = Map.fromIterable(items, key: (e) => e.id, value: (e) => e.name);
/// ```
///
/// **GOOD:**
/// ```dart
/// final map = { for (final e in items) e.id: e.name };
/// ```
class PreferForElementsToMapFromIterableRule extends SaropaLintRule {
  PreferForElementsToMapFromIterableRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.info;

  @override
  RuleType? get ruleType => RuleType.codeSmell;

  @override
  Set<String> get tags => const {'collections', 'style'};

  @override
  RuleCost get cost => RuleCost.low;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'prefer_for_elements_to_map_from_iterable',
    '[prefer_for_elements_to_map_from_iterable] Map.fromIterable can be replaced with a for-element map literal. The for-element syntax { for (final e in items) key: value } is more concise, avoids unnecessary closure allocation, and is the idiomatic Dart pattern recommended by the language team. {v1}',
    correctionMessage:
        'Replace with a for-element map literal: { for (final e in iterable) keyExpr: valueExpr }.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    // Map.fromIterable is a named constructor — always parsed as
    // InstanceCreationExpression in the Dart analyzer AST.
    context.addInstanceCreationExpression((InstanceCreationExpression node) {
      _checkFromIterable(node, reporter);
    });
  }

  void _checkFromIterable(
    InstanceCreationExpression node,
    SaropaDiagnosticReporter reporter,
  ) {
    final constructorName = node.constructorName;
    final type = constructorName.type;
    final name = constructorName.name;

    // Check for Map.fromIterable(...)
    if (name?.name != 'fromIterable') return;
    if (type.name.lexeme != 'Map') return;

    // Must have key and value named arguments with simple closures
    if (!_hasSimpleKeyValueArgs(node.argumentList)) return;
    reporter.atNode(node);
  }

  /// Returns true when the argument list has `key:` and `value:` named
  /// arguments whose values are simple single-expression closures.
  bool _hasSimpleKeyValueArgs(ArgumentList args) {
    bool hasKey = false;
    bool hasValue = false;

    for (final arg in args.arguments) {
      if (arg is! NamedArgument) continue;
      final label = arg.name.lexeme;

      if (label == 'key' && _isSimpleClosure(arg.argumentExpression)) {
        hasKey = true;
      } else if (label == 'value' && _isSimpleClosure(arg.argumentExpression)) {
        hasValue = true;
      }
    }

    return hasKey && hasValue;
  }

  /// A simple closure is a function expression with an expression body
  /// (e.g. `(e) => e.id`), not a block body.
  bool _isSimpleClosure(Expression expr) {
    if (expr is! FunctionExpression) return false;
    return expr.body is ExpressionFunctionBody;
  }
}

// =============================================================================
// non_constant_map_element
// =============================================================================

/// `if` or spread element in a const map must be a constant expression.
///
/// Since: v10.0.3 | Rule version: v1
///
/// Aligns with the analyzer `non_constant_map_element` diagnostic; flags
/// collection elements in `const {}` maps that are not compile-time constant.
///
/// **BAD:**
/// ```dart
/// bool flag = true;
/// void f() {
///   const m = {if (flag) 1: 2};
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// void f() {
///   const m = {if (true) 1: 2};
/// }
/// ```
class NonConstantMapElementRule extends SaropaLintRule {
  NonConstantMapElementRule() : super(code: _code);

  @override
  LintImpact get impact => LintImpact.warning;

  @override
  RuleType? get ruleType => RuleType.bug;

  @override
  Set<String> get tags => const {'reliability', 'type-safety'};

  @override
  RuleCost get cost => RuleCost.medium;

  @override
  bool get usesTypeResolution => true;

  static const LintCode _code = LintCode(
    'non_constant_map_element',
    '[non_constant_map_element] A const map literal contains an if-element or spread whose sub-expressions are not compile-time constants. Remove const from the literal or make the elements constant. {v1}',
    correctionMessage:
        'Use only constant conditions and constant spreads inside const map literals, or drop const from the map.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  void runWithReporter(
    SaropaDiagnosticReporter reporter,
    SaropaContext context,
  ) {
    context.addSetOrMapLiteral((SetOrMapLiteral node) {
      if (node.constKeyword == null || !node.isMap) return;

      for (final CollectionElement el in node.elements) {
        if (el is IfElement) {
          if (!_isEffectivelyConstantCondition(el.expression)) {
            reporter.atNode(el, code);
          }
        } else if (el is SpreadElement) {
          if (!_isConstCollectionSpread(el.expression)) {
            reporter.atNode(el, code);
          }
        }
      }
    });
  }

  static bool _isEffectivelyConstantCondition(Expression e) {
    if (e is BooleanLiteral ||
        e is IntegerLiteral ||
        e is DoubleLiteral ||
        e is NullLiteral ||
        e is SimpleStringLiteral) {
      return true;
    }
    if (e is SimpleIdentifier) {
      final Element? el = e.element;
      if (el is VariableElement && el.isConst) return true;
      if (el is PropertyAccessorElement && el.variable.isConst) return true;
      return false;
    }
    if (e is ParenthesizedExpression) {
      return _isEffectivelyConstantCondition(e.expression);
    }
    if (e is BinaryExpression) {
      return _isEffectivelyConstantCondition(e.leftOperand) &&
          _isEffectivelyConstantCondition(e.rightOperand);
    }
    if (e is PrefixExpression) {
      return _isEffectivelyConstantCondition(e.operand);
    }
    return false;
  }

  static bool _isConstCollectionSpread(Expression e) {
    if (e is ListLiteral && e.constKeyword != null) return true;
    if (e is SetOrMapLiteral && e.constKeyword != null) return true;
    if (e is SimpleIdentifier) {
      final Element? el = e.element;
      if (el is VariableElement && el.isConst) return true;
      if (el is PropertyAccessorElement && el.variable.isConst) return true;
    }
    return false;
  }
}
