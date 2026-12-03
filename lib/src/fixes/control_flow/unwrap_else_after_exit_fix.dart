// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';

/// Quick fix: remove `else` after a branch that exits, keeping its code.
///
/// The else body moves after the `if`. No fix is offered when the `if` is not
/// in a statement list (the moved code would escape the enclosing branch), when
/// the body declares names (they could clash once the braces are gone), or when
/// re-indenting would alter a multi-line string or drop a comment.
class UnwrapElseAfterExitFix extends SaropaFixProducer {
  UnwrapElseAfterExitFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.unwrapElseAfterExit',
    50,
    "Remove 'else' and keep its code",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<IfStatement>();
    final elseKeyword = node?.elseKeyword;
    final elseStatement = node?.elseStatement;
    if (node == null || elseKeyword == null || elseStatement == null) return;
    if (node.parent is! Block && node.parent is! SwitchMember) return;

    final moved = elseStatement is Block
        ? elseStatement.statements
        : <Statement>[elseStatement];
    if (moved.any(_declaresName)) return;
    // Comments around the `else` keyword sit in the text being removed.
    if (elseKeyword.precedingComments != null) return;
    if (elseStatement.beginToken.precedingComments != null) return;
    if (_hasMultilineToken(elseStatement)) return;

    final content = unitResult.content;
    final eol = content.contains('\r\n') ? '\r\n' : '\n';
    // A block contributes only what sits between its braces.
    final body = elseStatement is Block
        ? content.substring(
            elseStatement.leftBracket.end,
            elseStatement.rightBracket.offset,
          )
        : content.substring(elseStatement.offset, elseStatement.end);
    final lines = _reindent(body, getLineIndent(node));
    final replacement = lines.map((line) => '$eol$line').join();
    final start = node.thenStatement.end;
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(SourceRange(start, node.end - start), replacement);
    });
  }

  /// Whether [statement] introduces a name into its enclosing block.
  static bool _declaresName(Statement statement) =>
      statement is VariableDeclarationStatement ||
      statement is PatternVariableDeclarationStatement ||
      statement is FunctionDeclarationStatement;

  /// Whether any token (such as a triple-quoted string) spans several lines.
  static bool _hasMultilineToken(AstNode node) {
    Token? token = node.beginToken;
    while (token != null && token.offset <= node.endToken.offset) {
      if (token.lexeme.contains('\n')) return true;
      if (token == node.endToken || token.isEof) break;
      token = token.next;
    }
    return false;
  }

  /// Shifts [body] so its least indented line lands at [indent]. The first
  /// segment follows `{` (or is the statement itself), so its own leading
  /// whitespace carries no indentation meaning.
  static List<String> _reindent(String body, String indent) {
    final lines = body.split('\n').map((line) => line.trimRight()).toList();
    final first = lines.removeAt(0).trimLeft();
    final widths = <int>[
      for (final line in lines)
        if (line.isNotEmpty) line.length - line.trimLeft().length,
    ];
    final common = widths.isEmpty ? 0 : widths.reduce((a, b) => a < b ? a : b);
    final result = <String>[
      if (first.isNotEmpty) '$indent$first',
      for (final line in lines)
        line.isEmpty ? '' : '$indent${line.substring(common)}',
    ];
    // Drop the blank edges left over from the lines holding the braces.
    while (result.isNotEmpty && result.first.isEmpty) {
      result.removeAt(0);
    }
    while (result.isNotEmpty && result.last.isEmpty) {
      result.removeLast();
    }
    return result;
  }
}
