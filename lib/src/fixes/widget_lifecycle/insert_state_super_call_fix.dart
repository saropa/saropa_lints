// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_source_guards.dart';

/// Shared logic for adding a missing `super.initState()` / `super.dispose()`.
///
/// Offers nothing unless the method is a synchronous, parameterless block body
/// whose superclass has a concrete member to call, so the edit always compiles.
abstract class _InsertStateSuperCallFix extends SaropaFixProducer {
  _InsertStateSuperCallFix({required super.context});

  /// The lifecycle method this fix repairs.
  String get methodName;

  /// The covered method when it is safe to edit, otherwise null.
  MethodDeclaration? get eligibleMethod {
    final method = coveringNode?.thisOrAncestorOfType<MethodDeclaration>();
    if (method == null || method.name.lexeme != methodName) return null;
    if (method.isStatic) return null;
    if (method.parameters?.parameters.isNotEmpty ?? true) return null;
    final body = method.body;
    // Expression bodies would need a rewrite; async bodies make the position of
    // the super call a behavior decision.
    if (body is! BlockFunctionBody) return null;
    if (body.isAsynchronous || body.isGenerator) return null;
    return _hasConcreteSuper(method) ? method : null;
  }

  /// Without a resolved concrete super member the inserted call may not compile.
  bool _hasConcreteSuper(MethodDeclaration method) {
    final owner = method.thisOrAncestorOfType<ClassDeclaration>();
    final element = owner?.declaredFragment?.element;
    if (element == null) return false;
    final inherited = element.thisType.lookUpMethod(
      methodName,
      element.library,
      concrete: true,
      inherited: true,
    );
    return inherited != null;
  }
}

/// Quick fix: call `super.initState()` first in `initState`.
class InsertSuperInitStateCallFix extends _InsertStateSuperCallFix {
  InsertSuperInitStateCallFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.insertSuperInitStateCall',
    50,
    'Add super.initState()',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  String get methodName => 'initState';

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final method = eligibleMethod;
    if (method == null) return;
    final block = (method.body as BlockFunctionBody).block;
    final eol = eolOf(unitResult.content);
    final indent = getLineIndent(method);
    final brace = block.leftBracket.end;
    // An empty one-line `{}` also needs the closing brace pushed down.
    final closeOnSameLine =
        block.statements.isEmpty && block.rightBracket.offset == brace;
    final suffix = closeOnSameLine ? '$eol$indent' : '';

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(brace, '$eol$indent  super.initState();$suffix');
    });
  }
}

/// Quick fix: call `super.dispose()` last in `dispose`.
class InsertSuperDisposeCallFix extends _InsertStateSuperCallFix {
  InsertSuperDisposeCallFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.insertSuperDisposeCall',
    50,
    'Add super.dispose()',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  String get methodName => 'dispose';

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final method = eligibleMethod;
    if (method == null) return;
    final block = (method.body as BlockFunctionBody).block;
    // An early exit would skip a call appended at the end.
    final exits = _ExitFinder();
    block.accept(exits);
    if (exits.found) return;

    final content = unitResult.content;
    final eol = eolOf(content);
    final indent = getLineIndent(method);
    final close = block.rightBracket.offset;
    final ownLine = startsLine(content, close);
    // With the brace on its own line, insert a whole line above it; otherwise
    // break the line so both the call and the brace get their own.
    final offset = ownLine ? lineStartOf(content, close) : close;
    final text = ownLine
        ? '$indent  super.dispose();$eol'
        : '$eol$indent  super.dispose();$eol$indent';

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(offset, text);
    });
  }
}

/// Finds a `return` or `throw` that leaves the method before its last line.
class _ExitFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitReturnStatement(ReturnStatement node) => found = true;

  @override
  void visitThrowExpression(ThrowExpression node) => found = true;

  // Exits inside a closure leave the closure, not `dispose`.
  @override
  void visitFunctionExpression(FunctionExpression node) {}
}
