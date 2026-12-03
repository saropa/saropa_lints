// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_source_guards.dart';

/// Quick fix: replace a one-element-at-a-time `add` loop with `addAll`.
///
/// Offered only for a core `List`/`Set` receiver and a source whose element
/// type already fits it, so no per-element cast or custom `add` is lost.
class PreferAddAllFix extends SaropaFixProducer {
  PreferAddAllFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.preferAddAll',
    50,
    'Replace with addAll()',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node is ForStatement) {
      await _replaceForIn(builder, node);
      return;
    }
    final call = node?.thisOrAncestorOfType<MethodInvocation>();
    if (call != null) await _replaceForEach(builder, call);
  }

  /// `for (final x in src) { dst.add(x); }` becomes `dst.addAll(src);`.
  Future<void> _replaceForIn(ChangeBuilder builder, ForStatement loop) async {
    final parts = loop.forLoopParts;
    if (loop.awaitKeyword != null || parts is! ForEachPartsWithDeclaration) {
      return;
    }
    final body = loop.body;
    if (body is! Block || body.statements.length != 1) return;
    final statement = body.statements.single;
    if (statement is! ExpressionStatement) return;
    final add = statement.expression;
    if (add is! MethodInvocation) return;
    final variable = parts.loopVariable;
    final text = _addAll(
      add,
      variable.name.lexeme,
      parts.iterable,
      variable.type?.type,
    );
    if (text == null) return;
    await _replace(builder, loop, '$text;');
  }

  /// `src.forEach((x) => dst.add(x))` becomes `dst.addAll(src)`.
  Future<void> _replaceForEach(
    ChangeBuilder builder,
    MethodInvocation call,
  ) async {
    final source = call.target;
    // Cascades and `?.` would need a different shape than a plain call.
    if (source == null || source is SuperExpression) return;
    if (call.operator?.lexeme != '.') return;
    final arguments = call.argumentList.arguments;
    if (call.methodName.name != 'forEach' || arguments.length != 1) return;
    final callback = arguments.single;
    if (callback is! FunctionExpression) return;
    final parameters = callback.parameters?.parameters;
    if (parameters == null || parameters.length != 1) return;
    final body = callback.body;
    if (body is! ExpressionFunctionBody || body.isAsynchronous) return;
    final add = body.expression;
    if (add is! MethodInvocation) return;
    final parameter = parameters.single;
    final name = parameter.name?.lexeme;
    if (name == null) return;
    final declared = parameter.declaredFragment?.element.type;
    final text = _addAll(add, name, source, declared);
    if (text == null) return;
    await _replace(builder, call, text);
  }

  /// Writes the edit unless it would drop a comment.
  Future<void> _replace(
    ChangeBuilder builder,
    AstNode node,
    String text,
  ) async {
    if (hasInnerComment(node)) return;
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(SourceRange(node.offset, node.length), text);
    });
  }

  /// `dst.addAll(source)` when [add] appends exactly the loop [variable].
  String? _addAll(
    MethodInvocation add,
    String variable,
    Expression source,
    DartType? declared,
  ) {
    final target = add.target;
    // Only a plain `dst.add(x)`: cascades and `?.add` mean something else.
    if (add.methodName.name != 'add' || add.operator?.lexeme != '.') {
      return null;
    }
    if (target == null || !_isStableReference(target)) return null;
    final arguments = add.argumentList.arguments;
    if (arguments.length != 1) return null;
    final argument = arguments.single;
    if (argument is! SimpleIdentifier || argument.name != variable) return null;
    // The receiver cannot depend on the element, nor feed its own source.
    if (_mentions(target, variable)) return null;
    final targetName = target.endToken.lexeme;
    if (_mentions(source, targetName)) return null;
    if (!_typesFit(target.staticType, source.staticType, declared)) return null;

    final content = unitResult.content;
    final receiver = content.substring(target.offset, target.end);
    final items = content.substring(source.offset, source.end);
    return '$receiver.addAll($items)';
  }

  /// A variable or dotted field path, safe to evaluate once instead of per item.
  bool _isStableReference(Expression target) {
    if (target is SimpleIdentifier || target is PrefixedIdentifier) return true;
    return target is PropertyAccess && target.target is ThisExpression;
  }

  /// True when `receiver.addAll(source)` type-checks and casts nothing.
  bool _typesFit(DartType? receiver, DartType? source, DartType? declared) {
    if (receiver is! InterfaceType || source is! InterfaceType) return false;
    if (!receiver.isDartCoreList && !receiver.isDartCoreSet) return false;
    if (receiver.nullabilitySuffix != NullabilitySuffix.none) return false;
    if (source.nullabilitySuffix != NullabilitySuffix.none) return false;
    final iterable = source.asInstanceOf(
      unitResult.typeProvider.iterableElement,
    );
    if (iterable == null) return false;
    final item = iterable.typeArguments.single;
    final system = unitResult.typeSystem;
    // A declared loop type narrower than the item is an implicit cast.
    if (declared != null && !system.isSubtypeOf(item, declared)) return false;
    return system.isSubtypeOf(item, receiver.typeArguments.single);
  }

  /// True when any identifier below [node] is spelled [name].
  bool _mentions(AstNode node, String name) {
    final finder = _NameFinder(name);
    node.accept(finder);
    return finder.found;
  }
}

/// Looks for an identifier with a given name.
class _NameFinder extends RecursiveAstVisitor<void> {
  _NameFinder(this.name);

  final String name;
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) =>
      found = found || node.name == name;
}
