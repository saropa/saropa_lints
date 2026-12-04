// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../../firebase_rule_utils.dart';
import '../../../native/saropa_fix.dart';

/// Replaces `likes + 1` with `FieldValue.increment(1)` inside an `update` map,
/// when `likes` is shown to be read from the document being written.
class UseFieldValueIncrementFix extends SaropaFixProducer {
  UseFieldValueIncrementFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.useFieldValueIncrement',
    50,
    'Use FieldValue.increment',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final AstNode? node = coveringNode;
    if (node is! BinaryExpression) return;
    final MapLiteralEntry? entry = node.thisOrAncestorOfType<MapLiteralEntry>();
    final AstNode? map = entry?.parent;
    // Explicit `<String, int>{}` type arguments would reject a FieldValue.
    if (entry == null || map is! SetOrMapLiteral || map.typeArguments != null) {
      return;
    }
    // Only `update`: a non-merge `set` replaces the whole document, so the
    // swap is not offered as a safe rewrite there.
    final AstNode? call = map.parent?.parent;
    if (call is! MethodInvocation || call.methodName.name != 'update') return;
    if (!_canNameFieldValue(node)) return;

    // A value copied from elsewhere is reported but must not become an
    // increment of whatever the target document currently holds.
    final Expression? target = call.realTarget;
    if (target == null || !isCounterReadFromTarget(node, entry.key, target)) {
      return;
    }
    final Expression? amount = firestoreCounterAmount(node, entry.key);
    if (amount == null) return;
    String step = amount.toSource();
    if (node.operator.lexeme == '-') {
      // Parenthesize anything compound so the negation covers all of it.
      final bool atomic = amount is Literal || amount is SimpleIdentifier;
      step = atomic ? '-$step' : '-($step)';
    }

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        'FieldValue.increment($step)',
      );
    });
  }

  /// True when `FieldValue` is in scope unprefixed, so the edit compiles.
  static bool _canNameFieldValue(AstNode node) {
    final CompilationUnit? unit = node.thisOrAncestorOfType<CompilationUnit>();
    if (unit == null) return false;
    return unit.directives.whereType<ImportDirective>().any(
      (ImportDirective d) =>
          d.uri.stringValue == 'package:cloud_firestore/cloud_firestore.dart' &&
          d.prefix == null &&
          d.combinators.isEmpty,
    );
  }
}
