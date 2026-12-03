// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_slot_utils_qf2.dart';

/// Quick fix: use `isTrue`, `isFalse`, `isNull`, or `hasLength` in `expect`.
///
/// The `hasLength` form is offered only for strings, iterables, and maps, since
/// the matcher reads `length` dynamically and would miss an extension getter.
class UseSpecificMatcherFix extends SaropaFixProducer {
  UseSpecificMatcherFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.useSpecificMatcher',
    50,
    'Use a specific matcher',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node is BooleanLiteral) {
      return _replaceLiteral(builder, node, node.value ? 'isTrue' : 'isFalse');
    }
    if (node is NullLiteral) return _replaceLiteral(builder, node, 'isNull');
    // The rule reports the whole `expect` call for the `.length` form.
    final call = node?.thisOrAncestorOfType<MethodInvocation>();
    if (call != null) return _useHasLength(builder, call);
  }

  /// Swaps a literal expected value for the named matcher.
  Future<void> _replaceLiteral(
    ChangeBuilder builder,
    Expression literal,
    String matcher,
  ) async {
    if (!isNameVisible(unitResult, matcher)) return;
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(literal.offset, literal.length),
        matcher,
      );
    });
  }

  /// Rewrites `expect(x.length, n)` as `expect(x, hasLength(n))`.
  Future<void> _useHasLength(
    ChangeBuilder builder,
    MethodInvocation node,
  ) async {
    final arguments = node.argumentList.arguments;
    if (node.methodName.name != 'expect' || arguments.length < 2) return;
    // An explicit `expect<int>` would no longer match the new actual value.
    if (node.typeArguments != null) return;
    final actual = arguments[0];
    final matcher = arguments[1];
    if (actual is! Expression || matcher is! Expression) return;

    final dot = _lengthDot(actual);
    if (dot == null || !isNameVisible(unitResult, 'hasLength')) return;

    await builder.addDartFileEdit(file, (b) {
      b.addDeletion(SourceRange(dot, actual.end - dot));
      b.addSimpleInsertion(matcher.offset, 'hasLength(');
      b.addSimpleInsertion(matcher.end, ')');
    });
  }

  /// Offset of the `.` in a plain `target.length` read on a core collection or
  /// string, otherwise null.
  int? _lengthDot(Expression actual) {
    final (Expression? target, Token? dot, String? name) = switch (actual) {
      PrefixedIdentifier() => (
        actual.prefix,
        actual.period,
        actual.identifier.name,
      ),
      PropertyAccess() => (
        actual.target,
        actual.operator,
        actual.propertyName.name,
      ),
      _ => (null, null, null),
    };
    if (target == null || name != 'length') return null;
    // `?.length` yields null for a null target, which hasLength cannot mirror.
    if (dot?.type != TokenType.PERIOD) return null;
    return _hasCoreLength(target.staticType) ? dot?.offset : null;
  }

  /// Whether [type] is a non-nullable String, Iterable, or Map subtype.
  bool _hasCoreLength(DartType? type) {
    if (type is! InterfaceType || !typeSystem.isNonNullable(type)) return false;
    bool isCore(InterfaceType t) =>
        t.isDartCoreString || t.isDartCoreIterable || t.isDartCoreMap;
    return isCore(type) || type.allSupertypes.any(isCore);
  }
}
