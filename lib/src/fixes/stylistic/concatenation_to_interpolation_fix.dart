// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_guard_utils_qf3.dart';

/// One piece of the rebuilt string: literal [text] or an [expression].
typedef _Segment = ({String? text, Expression? expression});

/// Quick fix: turn a `+` chain of strings into one interpolated literal.
///
/// No fix is offered for raw or triple-quoted literals, for operands whose
/// static type is not a non-null `String` (interpolation would silently
/// stringify `dynamic` or `null`), or for operands spanning several lines.
class ConcatenationToInterpolationFix extends SaropaFixProducer {
  ConcatenationToInterpolationFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.concatenationToInterpolation',
    50,
    'Convert to string interpolation',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<BinaryExpression>();
    if (node == null || !_isStringPlus(node) || hasInnerComment(node)) return;
    // The first literal decides the quote style of the merged result.
    final quote = _firstQuote(node);
    final segments = <_Segment>[];
    if (quote == null || !_collect(node, quote, segments)) return;
    final replacement = _render(segments, quote);
    if (replacement == null) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        replacement,
      );
    });
  }

  static bool _isStringPlus(Expression node) =>
      node is BinaryExpression &&
      node.operator.type == TokenType.PLUS &&
      _isString(node.staticType);

  static bool _isString(DartType? type) =>
      type != null &&
      type.isDartCoreString &&
      type.nullabilitySuffix == NullabilitySuffix.none;

  /// The quote character of the leftmost string literal in the chain.
  static String? _firstQuote(Expression node) {
    if (node is BinaryExpression && _isStringPlus(node)) {
      return _firstQuote(node.leftOperand) ?? _firstQuote(node.rightOperand);
    }
    if (node is AdjacentStrings) return _firstQuote(node.strings.first);
    if (node is SingleStringLiteral) return node.isSingleQuoted ? "'" : '"';
    return null;
  }

  /// Appends the segments of [node]; false means no safe rewrite exists.
  bool _collect(Expression node, String quote, List<_Segment> out) {
    if (node is BinaryExpression && _isStringPlus(node)) {
      return _collect(node.leftOperand, quote, out) &&
          _collect(node.rightOperand, quote, out);
    }
    if (node is AdjacentStrings) {
      return node.strings.every((s) => _collect(s, quote, out));
    }
    if (node is SingleStringLiteral) return _collectLiteral(node, quote, out);
    if (!_isString(node.staticType)) return false;
    var value = node;
    while (value is ParenthesizedExpression) {
      value = value.expression;
    }
    out.add((text: null, expression: value));
    return true;
  }

  /// Appends the text and embedded expressions of one string literal.
  bool _collectLiteral(
    SingleStringLiteral node,
    String quote,
    List<_Segment> out,
  ) {
    // Raw text would need re-escaping; triple quotes allow bare newlines.
    if (node.isRaw || node.isMultiline) return false;
    if (node is SimpleStringLiteral) {
      out.add(_text(node.contentsOffset, node.contentsEnd, quote));
    } else if (node is StringInterpolation) {
      for (final element in node.elements) {
        if (element is InterpolationString) {
          out.add(_text(element.contentsOffset, element.contentsEnd, quote));
        } else if (element is InterpolationExpression) {
          out.add((text: null, expression: element.expression));
        }
      }
    }
    return true;
  }

  /// Source text of a literal's contents, with bare [quote] characters
  /// escaped because it may come from a literal using the other quote.
  _Segment _text(int start, int end, String quote) {
    final raw = unitResult.content.substring(start, end);
    // Escape pairs are matched first so existing escapes stay untouched.
    final escaped = raw.replaceAllMapped(
      RegExp('\\\\.|$quote'),
      (m) => m[0] == quote ? '\\$quote' : m[0]!,
    );
    return (text: escaped, expression: null);
  }

  /// Joins [segments] into a literal, or null if an operand is multi-line.
  String? _render(List<_Segment> segments, String quote) {
    final out = StringBuffer(quote);
    for (var i = 0; i < segments.length; i++) {
      final expression = segments[i].expression;
      if (expression == null) {
        out.write(segments[i].text);
        continue;
      }
      final source = utils.getNodeText(expression);
      if (source.contains('\n')) return null;
      // `$name` is only valid if the following text cannot extend the name.
      final next = segments
          .skip(i + 1)
          .where((s) => s.text != '')
          .firstOrNull
          ?.text;
      final short =
          expression is SimpleIdentifier &&
          !source.contains(r'$') &&
          !(next?.startsWith(RegExp('[A-Za-z0-9_]')) ?? false);
      out.write(short ? '\$$source' : '\${$source}');
    }
    out.write(quote);
    return out.toString();
  }
}
