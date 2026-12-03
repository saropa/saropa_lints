// ignore_for_file: depend_on_referenced_packages

/// Small source-text guards shared by quick fixes that rewrite or move code.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

/// The line terminator used by [content], so inserted lines do not mix endings.
String eolOf(String content) => content.contains('\r\n') ? '\r\n' : '\n';

/// True when a comment sits inside [node] (comments ahead of its first token
/// are outside the node's range and do not count). A rewrite that rebuilds the
/// node from parts would silently drop such a comment.
bool hasInnerComment(AstNode node) {
  Token? token = node.beginToken;
  while (token != null && token != node.endToken) {
    token = token.next;
    if (token?.precedingComments != null) return true;
  }
  return false;
}

/// True when only whitespace precedes [offset] on its line.
bool startsLine(String content, int offset) =>
    content.substring(lineStartOf(content, offset), offset).trim().isEmpty;

/// Offset of the first character on the line containing [offset].
int lineStartOf(String content, int offset) =>
    offset == 0 ? 0 : content.lastIndexOf('\n', offset - 1) + 1;

/// The text from [offset] up to the end of its line, trimmed.
String restOfLine(String content, int offset) {
  final newline = content.indexOf('\n', offset);
  return content
      .substring(offset, newline < 0 ? content.length : newline)
      .trim();
}
