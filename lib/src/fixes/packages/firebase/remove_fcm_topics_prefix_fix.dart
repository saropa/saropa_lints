// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../../firebase_rule_utils.dart';
import '../../../native/saropa_fix.dart';

/// Deletes a leading `/topics/` when the rest of the literal is a valid topic.
class RemoveFcmTopicsPrefixFix extends SaropaFixProducer {
  RemoveFcmTopicsPrefixFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.removeFcmTopicsPrefix',
    50,
    "Remove '/topics/' prefix",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final AstNode? node = coveringNode;
    if (node is! SimpleStringLiteral) return;
    const String prefix = fcmTopicsPrefix;
    if (!node.value.startsWith(prefix)) return;
    // Offer the fix only when it fully resolves the diagnostic.
    final String rest = node.value.substring(prefix.length);
    if (!fcmTopicPattern.hasMatch(rest)) return;
    // An escaped spelling (`\/topics\/`) would not occupy these offsets.
    if (!node.literal.lexeme.startsWith(
      prefix,
      node.contentsOffset - node.offset,
    )) {
      return;
    }

    await builder.addDartFileEdit(file, (b) {
      b.addDeletion(SourceRange(node.contentsOffset, prefix.length));
    });
  }
}
