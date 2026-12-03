// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';

/// Quick fix: drop `@alwaysThrows` and declare the return type as `Never`.
///
/// Limited to top-level functions and static methods declared `void`: an
/// instance method may be overridden in another file with a `void` return, and
/// other return types may feed inference at call sites. The body must visibly
/// never complete, otherwise `Never` would not compile.
class ReplaceAlwaysThrowsWithNeverFix extends SaropaFixProducer {
  ReplaceAlwaysThrowsWithNeverFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.replaceAlwaysThrowsWithNever',
    50,
    "Replace @alwaysThrows with a 'Never' return type",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final annotation = coveringNode?.thisOrAncestorOfType<Annotation>();
    if (annotation == null) return;
    final (returnType, body) = switch (annotation.parent) {
      final FunctionDeclaration f => (f.returnType, f.functionExpression.body),
      final MethodDeclaration m when m.isStatic => (m.returnType, m.body),
      _ => (null, null),
    };
    if (returnType is! NamedType || returnType.name.lexeme != 'void') return;
    if (body == null || !_neverCompletes(body)) return;

    // Also remove the whitespace after the annotation so no blank line stays.
    final content = unitResult.content;
    var end = annotation.end;
    while (end < content.length && content[end].trim().isEmpty) {
      end++;
    }
    await builder.addDartFileEdit(file, (b) {
      b.addDeletion(SourceRange(annotation.offset, end - annotation.offset));
      b.addSimpleReplacement(
        SourceRange(returnType.offset, returnType.length),
        'Never',
      );
    });
  }

  /// Whether [body] is synchronous, has no `return`, and ends in an expression
  /// of type `Never` (a `throw` or a call to another `Never` function).
  static bool _neverCompletes(FunctionBody body) {
    if (body.isAsynchronous || body.isGenerator) return false;
    if (body is ExpressionFunctionBody) {
      return body.expression.staticType is NeverType;
    }
    if (body is! BlockFunctionBody) return false;
    final last = body.block.statements.lastOrNull;
    if (last is! ExpressionStatement) return false;
    if (last.expression.staticType is! NeverType) return false;
    final finder = _ReturnFinder();
    body.block.accept(finder);
    return !finder.found;
  }
}

/// Detects a `return` belonging to the visited body itself.
class _ReturnFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitReturnStatement(ReturnStatement node) {
    found = true;
  }

  // Returns inside closures and local functions leave only those functions.
  @override
  void visitFunctionExpression(FunctionExpression node) {}
}
