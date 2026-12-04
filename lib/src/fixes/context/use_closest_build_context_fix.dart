// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../../rules/core/context_rules.dart';

/// Quick fix for `use_closest_build_context`: makes the reference read the
/// enclosing builder's own context.
///
/// A named builder parameter replaces the reference. A wildcard parameter
/// (`_`) has no name to refer to, so it is renamed to `context`, which shadows
/// the outer one and repairs every such reference in the builder at once.
class UseClosestBuildContextFix extends SaropaFixProducer {
  UseClosestBuildContextFix({required super.context});

  @override
  FixKind get fixKind => const FixKind(
    'saropa.fix.useClosestBuildContext',
    50,
    "Use the builder's BuildContext",
  );

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final Expression? reference = _referenceAt(coveringNode);
    if (reference == null) return;
    final FunctionExpression? closest = closestBuilderFor(reference);
    if (closest == null) return;
    final FormalParameter? parameter = builderContextParameter(closest);
    final name = parameter?.name;
    if (parameter == null || name == null) return;

    // The name the outer context was read by (`context` for `this.context`).
    final String outerName = reference is PropertyAccess
        ? reference.propertyName.name
        : reference.toSource();
    final bool isWildcard = RegExp(r'^_+$').hasMatch(name.lexeme);
    final String newName = isWildcard ? outerName : name.lexeme;

    // A closure in between that reuses the name would capture the new
    // reference, so the rewrite would not reach the builder's parameter.
    if (_isShadowed(reference, closest, newName)) return;
    // Renaming a wildcard must not collide with a sibling parameter.
    if (isWildcard && _declares(closest, newName)) return;

    await builder.addDartFileEdit(file, (edit) {
      if (isWildcard) {
        edit.addSimpleReplacement(
          SourceRange(name.offset, name.length),
          newName,
        );
      }
      // After a wildcard rename a bare `context` already binds correctly.
      if (reference.toSource() != newName) {
        edit.addSimpleReplacement(
          SourceRange(reference.offset, reference.length),
          newName,
        );
      }
    });
  }

  /// The reported expression: the identifier, or `this.context` as a whole.
  Expression? _referenceAt(AstNode? node) {
    if (node is PropertyAccess) return node;
    if (node is! SimpleIdentifier) return null;
    return outerContextReference(node);
  }

  /// True when a function between [reference] and [closest] declares [name].
  bool _isShadowed(
    Expression reference,
    FunctionExpression closest,
    String name,
  ) {
    AstNode? current = reference.parent;
    while (current != null && current != closest) {
      if (current is FunctionExpression && _declares(current, name)) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  /// True when [function] has a parameter called [name].
  bool _declares(FunctionExpression function, String name) =>
      function.parameters?.parameters.any((p) => p.name?.lexeme == name) ??
      false;
}
