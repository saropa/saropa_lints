// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_source_guards.dart';

/// Quick fix: replace `setState(() { ... })` in a lifecycle method with the
/// callback's own statements.
///
/// The callback runs synchronously, so inlining it keeps the state changes and
/// only drops the redundant (or, in `dispose`, invalid) rebuild request.
class UnwrapLifecycleSetStateFix extends SaropaFixProducer {
  UnwrapLifecycleSetStateFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.unwrapLifecycleSetState',
    50,
    'Remove the setState wrapper',
  );

  static const Set<String> _methods = <String>{
    'initState',
    'dispose',
    'didChangeDependencies',
  };

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final call = coveringNode?.thisOrAncestorOfType<MethodInvocation>();
    if (call == null || call.methodName.name != 'setState') return;
    // `other.setState` belongs to another object and still needs its rebuild.
    if (call.target != null && call.target is! ThisExpression) return;
    final statement = call.parent;
    if (statement is! ExpressionStatement) return;
    // Several statements can only replace one inside a statement list.
    if (statement.parent is! Block && statement.parent is! SwitchMember) return;
    if (!_runsInLifecycle(statement)) return;

    final callback = _callbackOf(call);
    if (callback == null) return;
    final after = restOfLine(unitResult.content, statement.end);
    // A multi-line result ending in `//` would swallow code after the call.
    if (after.isNotEmpty && !after.startsWith('//')) return;

    final replacement = _inline(statement, callback.body);
    if (replacement == null) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(statement.offset, statement.length),
        replacement,
      );
    });
  }

  /// True when [node] executes directly in a synchronous lifecycle method.
  /// Inside a closure or an async body, setState may be required.
  bool _runsInLifecycle(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is FunctionExpression) return false;
      if (current is MethodDeclaration) {
        return _methods.contains(current.name.lexeme) &&
            !current.body.isAsynchronous;
      }
      current = current.parent;
    }
    return false;
  }

  /// The sole zero-parameter synchronous closure passed to setState.
  FunctionExpression? _callbackOf(MethodInvocation call) {
    final arguments = call.argumentList.arguments;
    if (arguments.length != 1) return null;
    final callback = arguments.single;
    // A tear-off argument has no body to inline.
    if (callback is! FunctionExpression) return null;
    if (callback.typeParameters != null) return null;
    if (callback.parameters?.parameters.isNotEmpty ?? true) return null;
    final body = callback.body;
    if (body.isAsynchronous || body.isGenerator) return null;
    return callback;
  }

  /// The source that replaces [statement], or null when it cannot be inlined.
  String? _inline(ExpressionStatement statement, FunctionBody body) {
    if (body is BlockFunctionBody) return _inlineBlock(statement, body.block);
    if (body is! ExpressionFunctionBody || hasInnerComment(statement)) {
      return null;
    }
    final source = unitResult.content.substring(
      body.expression.offset,
      body.expression.end,
    );
    // At statement position these would parse as a block or a statement.
    if (source.startsWith('{') || source.startsWith('switch')) return null;
    return '$source;';
  }

  /// Re-indents the callback block's contents at the statement's position.
  String? _inlineBlock(ExpressionStatement statement, Block block) {
    // Comments outside the braces would be lost with the wrapper.
    if (_hasWrapperComment(statement, block)) return null;
    final content = unitResult.content;
    final inner = content.substring(
      block.leftBracket.end,
      block.rightBracket.offset,
    );
    if (inner.trim().isEmpty) {
      // Nothing to inline: keep the removed call visible as a comment.
      final source = content.substring(statement.offset, statement.end);
      return source.contains('\n') ? null : '// $source';
    }
    final exits = _ReturnFinder();
    block.accept(exits);
    // Re-indenting a multi-line string would change its value.
    final strings = _MultilineStringFinder();
    block.accept(strings);
    if (exits.found || strings.found) return null;
    return _layout(statement, block, _dedent(inner));
  }

  /// Joins dedented [lines], adding braces when the block declares locals.
  String _layout(
    ExpressionStatement statement,
    Block block,
    List<String> lines,
  ) {
    final eol = eolOf(unitResult.content);
    final indent = getLineIndent(statement);
    // Local declarations keep their own scope so names cannot collide.
    final scoped = block.statements.any(
      (s) =>
          s is VariableDeclarationStatement ||
          s is FunctionDeclarationStatement ||
          s is PatternVariableDeclarationStatement,
    );
    if (!scoped) {
      return lines.map((l) => l.isEmpty ? l : '$indent$l').join(eol).trimLeft();
    }
    final nested = lines.map((l) => l.isEmpty ? l : '$indent  $l').join(eol);
    return '{$eol$nested$eol$indent}';
  }

  /// True when a comment sits between the statement start and `{`, or between
  /// `}` and the statement end.
  bool _hasWrapperComment(ExpressionStatement statement, Block block) {
    var token = statement.beginToken;
    while (token != statement.endToken) {
      token = token.next!;
      final inside =
          token.offset > block.leftBracket.offset &&
          token.offset <= block.rightBracket.offset;
      if (!inside && token.precedingComments != null) return true;
    }
    return false;
  }

  /// Splits [inner] into lines with their shared indentation removed.
  List<String> _dedent(String inner) {
    final lines = inner.split('\n').map((l) => l.trimRight()).toList();
    // Text on the `{` line has no meaningful indentation of its own.
    final inlineFirst = lines.first.trim().isNotEmpty;
    if (inlineFirst) lines.first = lines.first.trimLeft();
    while (lines.isNotEmpty && lines.first.isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    final first = inlineFirst ? 1 : 0;
    final widths = lines
        .skip(first)
        .where((l) => l.isNotEmpty)
        .map((l) => l.length - l.trimLeft().length);
    final shared = widths.isEmpty ? 0 : widths.reduce((a, b) => a < b ? a : b);
    return [
      for (var i = 0; i < lines.length; i++)
        i < first || lines[i].isEmpty ? lines[i] : lines[i].substring(shared),
    ];
  }
}

/// Finds a `return` that would exit the lifecycle method once inlined.
class _ReturnFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitReturnStatement(ReturnStatement node) => found = true;

  // A closure's own `return` stays inside the closure.
  @override
  void visitFunctionExpression(FunctionExpression node) {}
}

/// Finds multi-line string literals anywhere below a node.
class _MultilineStringFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) =>
      found = found || node.literal.lexeme.contains('\n');

  @override
  void visitStringInterpolation(StringInterpolation node) =>
      found = found || node.isMultiline;
}
