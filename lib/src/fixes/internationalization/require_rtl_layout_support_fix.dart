// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_dart.dart';

import '../../native/saropa_fix.dart';
import 'build_context_in_scope.dart';

/// Physical `Alignment` members and their directional counterparts.
const Map<String, String> _directionalAlignment = <String, String>{
  'centerLeft': 'centerStart',
  'centerRight': 'centerEnd',
  'topLeft': 'topStart',
  'topRight': 'topEnd',
  'bottomLeft': 'bottomStart',
  'bottomRight': 'bottomEnd',
};

/// Physical `TextAlign` values and their directional counterparts.
const Map<String, String> _directionalTextAlign = <String, String>{
  'left': 'start',
  'right': 'end',
};

/// Which replacement shape the surrounding code can accept for an alignment.
enum _AlignmentForm {
  /// The slot takes any `AlignmentGeometry`.
  directional,

  /// The slot demands a concrete `Alignment`, so the value must be resolved.
  resolved,
}

/// Quick fix: replace a physical left/right value with its start/end form.
///
/// `TextAlign.left/right` becomes `TextAlign.start/end`. `Alignment.*Left` and
/// `*Right` become `AlignmentDirectional.*Start/*End`, with
/// `.resolve(Directionality.of(context))` appended when the slot requires a
/// concrete `Alignment`.
///
/// No fix is offered when the result could fail to compile or the required
/// type is unknown, nor for `EdgeInsets.fromLTRB`, whose arguments cannot be
/// mapped to start/end without knowing the author's intent.
class RequireRtlLayoutSupportFix extends SaropaFixProducer {
  RequireRtlLayoutSupportFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.requireRtlLayoutSupportFix',
    50,
    'Use the directional start/end equivalent',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<PrefixedIdentifier>();
    // `fromLTRB` reports a constructor name, which has no such ancestor.
    // Doc comment references are prose, not code to rewrite.
    if (node == null || node.parent is CommentReference) return;

    switch (node.prefix.name) {
      case 'TextAlign':
        await _fixTextAlign(builder, node);
      case 'Alignment':
        await _fixAlignment(builder, node);
    }
  }

  /// Renames the enum value. The static type is unchanged, so only places
  /// where the specific value matters have to be excluded.
  Future<void> _fixTextAlign(
    ChangeBuilder builder,
    PrefixedIdentifier node,
  ) async {
    final name = _directionalTextAlign[node.identifier.name];
    if (name == null || _isValueSensitive(node)) return;

    // Without a resolved element this could be an unrelated `TextAlign`.
    final owner = node.identifier.element?.enclosingElement;
    if (owner is! InterfaceElement || owner.getGetter(name) == null) return;

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(
        SourceRange(node.identifier.offset, node.identifier.length),
        name,
      );
    });
  }

  /// Whether swapping the enum value would change what the code matches
  /// against (comparisons, patterns, keys) rather than how it lays out.
  static bool _isValueSensitive(PrefixedIdentifier node) {
    final parent = node.parent;
    if (parent is ConstantPattern || parent is SwitchCase) return true;
    if (parent is PropertyAccess || parent is MethodInvocation) return true;
    // A set element or map key could collide with an existing start/end entry.
    if (parent is SetOrMapLiteral) return true;
    if (parent is MapLiteralEntry && parent.key == node) return true;
    if (parent is! BinaryExpression) return false;
    final operator = parent.operator.type;
    return operator == TokenType.EQ_EQ || operator == TokenType.BANG_EQ;
  }

  /// Rewrites an `Alignment` constant in whichever form its slot accepts.
  Future<void> _fixAlignment(
    ChangeBuilder builder,
    PrefixedIdentifier node,
  ) async {
    final name = _directionalAlignment[node.identifier.name];
    if (name == null) return;

    // The member must really belong to a class named Alignment.
    final owner = node.identifier.element?.enclosingElement;
    if (owner is! InterfaceElement || owner.name != 'Alignment') return;

    final form = _formFor(_requiredType(node), owner);
    if (form == null) return;
    final resolve = form == _AlignmentForm.resolved;
    // `Directionality.of(context)` is a runtime call: it cannot appear in a
    // const expression and needs a real BuildContext to read from.
    if (resolve && (_isConstOnly(node) || !hasBuildContextInScope(node))) {
      return;
    }

    final suffix = resolve ? '.resolve(Directionality.of(context))' : '';
    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        'AlignmentDirectional.$name$suffix',
      );
      // A `show`/`hide` combinator can expose Alignment but not these names.
      _ensureVisible(builder, 'AlignmentDirectional', 'painting');
      if (resolve) _ensureVisible(builder, 'Directionality', 'widgets');
    });
  }

  /// Imports [name] from the Flutter [library] unless already in scope.
  void _ensureVisible(
    DartFileEditBuilder builder,
    String name,
    String library,
  ) {
    if (unitResult.libraryFragment.scope.lookup(name).getter != null) return;
    builder.importLibrary(
      Uri.parse('package:flutter/$library.dart'),
      showName: name,
    );
  }

  /// Maps the slot's type to a replacement form; null means "offer nothing",
  /// which covers unknown, `dynamic`, and unrelated types.
  static _AlignmentForm? _formFor(DartType? type, InterfaceElement alignment) {
    if (type is! InterfaceType) return null;
    if (type.isDartCoreObject) return _AlignmentForm.directional;
    if (type.element == alignment) return _AlignmentForm.resolved;
    // AlignmentGeometry must be the one this Alignment actually extends.
    final isGeometry =
        type.element.name == 'AlignmentGeometry' &&
        alignment.allSupertypes.any((s) => s.element == type.element);
    return isGeometry ? _AlignmentForm.directional : null;
  }

  /// The type demanded by the slot holding [node], independent of the value
  /// currently in it. Null when nothing declares one (e.g. `final a = ...`),
  /// since changing the inferred type could break later uses.
  static DartType? _requiredType(Expression node) {
    var current = node;
    // Climb through wrappers that forward their context type to the operand.
    while (_forwardsContextType(current)) {
      final parent = current.parent;
      current =
          (parent is SwitchExpressionCase ? parent.parent : parent)
              as Expression;
    }

    final parent = current.parent;
    if (parent is NamedArgument) return parent.correspondingParameter?.type;
    if (parent is ArgumentList) return current.correspondingParameter?.type;
    if (parent is VariableDeclaration) {
      final list = parent.parent;
      return list is VariableDeclarationList ? list.type?.type : null;
    }
    if (parent is FormalParameterDefaultClause) {
      final parameter = parent.parent;
      if (parameter is! FormalParameter) return null;
      return parameter.declaredFragment?.element.type;
    }
    if (parent is AssignmentExpression) return parent.writeType;
    if (parent is ListLiteral) {
      return parent.typeArguments?.arguments.firstOrNull?.type;
    }
    if (parent is ReturnStatement || parent is ExpressionFunctionBody) {
      return _returnType(current);
    }
    return null;
  }

  /// Whether the parent of [node] passes its own context type down to it.
  static bool _forwardsContextType(Expression node) {
    final parent = node.parent;
    if (parent is ParenthesizedExpression) return true;
    if (parent is ConditionalExpression) return parent.condition != node;
    if (parent is SwitchExpressionCase) return parent.expression == node;
    return parent is BinaryExpression &&
        parent.operator.type == TokenType.QUESTION_QUESTION &&
        parent.rightOperand == node;
  }

  /// The declared return type of the function that returns [node]. Closures
  /// and unannotated functions yield null.
  static DartType? _returnType(AstNode node) {
    final body = node.thisOrAncestorOfType<FunctionBody>();
    if (body == null || body.isGenerator) return null;
    final owner = body.parent;
    final annotation = switch (owner) {
      MethodDeclaration() => owner.returnType,
      FunctionExpression(parent: final FunctionDeclaration declaration) =>
        declaration.returnType,
      _ => null,
    };
    final type = annotation?.type;
    if (!body.isAsynchronous) return type;
    // An async body returns the value inside the declared Future.
    return type is InterfaceType ? type.typeArguments.firstOrNull : null;
  }

  /// Whether [node] sits where only constant expressions are legal.
  static bool _isConstOnly(Expression node) =>
      node.inConstantContext ||
      node.thisOrAncestorOfType<FormalParameterDefaultClause>() != null ||
      node.thisOrAncestorOfType<EnumConstantDeclaration>() != null;
}
