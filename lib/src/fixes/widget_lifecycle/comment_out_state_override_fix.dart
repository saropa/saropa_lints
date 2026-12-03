// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_source_guards.dart';

/// Quick fix: comment out a State lifecycle override that only forwards to super.
///
/// Stricter than a plain delete: the rule matches on the method name alone, so
/// this checks the forwarded arguments, modifiers and annotations before
/// claiming the removal keeps behavior.
class CommentOutStateOverrideFix extends SaropaFixProducer {
  CommentOutStateOverrideFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.commentOutStateOverride',
    50,
    'Comment out the unnecessary override',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final method = coveringNode?.thisOrAncestorOfType<MethodDeclaration>();
    if (method == null || !_isPureForward(method)) return;

    final content = unitResult.content;
    // Line comments swallow neighbors, so the method must own its lines.
    if (!startsLine(content, method.offset)) return;
    if (restOfLine(content, method.end).isNotEmpty) return;

    final start = lineStartOf(content, method.offset);
    final eol = eolOf(content);
    final commented = content
        .substring(start, method.end)
        .split(eol)
        .map(_commentLine)
        .join(eol);

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(SourceRange(start, method.end - start), commented);
    });
  }

  /// Puts `//` after the indentation so the commented block stays aligned.
  String _commentLine(String line) {
    final code = line.trimLeft();
    if (code.isEmpty) return line;
    return '${line.substring(0, line.length - code.length)}// $code';
  }

  /// True when removing [method] leaves the inherited member doing the same.
  bool _isPureForward(MethodDeclaration method) {
    // Any other annotation (mustCallSuper, protected) changes the contract.
    if (method.metadata.any((a) => a.name.name != 'override')) return false;
    final body = method.body;
    if (body is! BlockFunctionBody || body.isAsynchronous) return false;
    if (body.block.statements.length != 1) return false;
    final statement = body.block.statements.single;
    if (statement is! ExpressionStatement) return false;
    final call = statement.expression;
    if (call is! MethodInvocation || call.target is! SuperExpression) {
      return false;
    }
    if (call.methodName.name != method.name.lexeme) return false;
    return _forwardsParameters(method, call);
  }

  /// True when super receives exactly this method's parameters, in order.
  bool _forwardsParameters(MethodDeclaration method, MethodInvocation call) {
    final parameters = method.parameters?.parameters;
    if (parameters == null) return false;
    final arguments = call.argumentList.arguments;
    if (arguments.length != parameters.length) return false;
    for (var i = 0; i < arguments.length; i++) {
      final argument = arguments[i];
      if (argument is! SimpleIdentifier) return false;
      if (argument.name != parameters[i].name?.lexeme) return false;
    }
    return true;
  }
}
