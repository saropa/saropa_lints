// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';

/// Quick fix: Add .toUtc() before serialization
///
/// Converts the receiver, not the result: `at.toIso8601String()` becomes
/// `at.toUtc().toIso8601String()`.
class AddToUtcFix extends SaropaFixProducer {
  AddToUtcFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.addToUtcFix',
    50,
    'Add .toUtc() before serialization',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node == null) return;

    final call = node is MethodInvocation
        ? node
        : node.thisOrAncestorOfType<MethodInvocation>();
    // `.` or `?.`; absent only without a receiver, which cannot be converted.
    final operator = call?.operator;
    if (operator == null) return;

    // The call's own operator is kept in front of `toUtc()`, so `at?.` stays
    // null-safe; the plain `.` after it is covered by null short-circuiting.
    // Appending to the end of the call would apply `toUtc()` to the String.
    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(
        SourceRange(operator.offset, operator.length),
        '${operator.lexeme}toUtc().',
      );
    });
  }
}
