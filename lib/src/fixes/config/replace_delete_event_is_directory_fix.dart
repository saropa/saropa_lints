// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_guard_utils_qf3.dart';

/// Quick fix: `deleteEvent.isDirectory` is always `false`, so write `false`.
class ReplaceDeleteEventIsDirectoryFix extends SaropaFixProducer {
  ReplaceDeleteEventIsDirectoryFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.replaceDeleteEventIsDirectory',
    50,
    "Replace with 'false' (the value it always has)",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final identifier = coveringNode;
    if (identifier is! SimpleIdentifier) return;
    final node = identifier.parent;
    final Expression? receiver = switch (node) {
      PrefixedIdentifier() => node.prefix,
      PropertyAccess(operator: Token(type: TokenType.PERIOD)) => node.target,
      _ => null,
    };
    // Doc comment references are prose, not code to rewrite.
    if (node == null || node.parent is CommentReference) return;
    // Dropping the receiver must not drop a side effect: only a plain local
    // or parameter qualifies (a getter or call could do work or throw).
    if (receiver is! SimpleIdentifier) return;
    final element = receiver.element;
    final isLocal = element is LocalVariableElement && !element.isLate;
    if (!isLocal && element is! FormalParameterElement) return;
    // A nullable receiver is already an error or yields null, not false.
    if (receiver.staticType?.nullabilitySuffix != NullabilitySuffix.none) {
      return;
    }
    if (hasInnerComment(node)) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(SourceRange(node.offset, node.length), 'false');
    });
  }
}
