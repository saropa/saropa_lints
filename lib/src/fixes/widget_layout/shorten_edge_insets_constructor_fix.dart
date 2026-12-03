// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_slot_utils_qf2.dart';

/// Quick fix: rewrite `EdgeInsets.fromLTRB`/`only` as `all` or `symmetric`.
///
/// The rewrite mentions each repeated value once, so every value must be free
/// of side effects (a constant, local variable, or parameter).
class ShortenEdgeInsetsConstructorFix extends SaropaFixProducer {
  ShortenEdgeInsetsConstructorFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.shortenEdgeInsetsConstructor',
    50,
    'Use the shorter EdgeInsets constructor',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode
        ?.thisOrAncestorOfType<InstanceCreationExpression>();
    if (node == null) return;
    final constructor = node.constructorName;
    final name = constructor.name;
    final owner = constructor.element?.enclosingElement;
    if (name == null || owner is! InterfaceElement) return;
    if (owner.name != 'EdgeInsets') return;

    final values = _sideValues(name.name, node.argumentList.arguments);
    if (values == null) return;
    final shorter = _shorterForm(values);
    if (shorter == null) return;
    if (owner.getNamedConstructor(shorter.$1) == null) return;
    if (hasCommentBetween(node.argumentList.beginToken, node.endToken)) return;

    // Keep the `const`/prefix text; replace from the constructor name onward.
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(name.offset, node.end - name.offset),
        '${shorter.$1}(${shorter.$2})',
      );
    });
  }

  /// Source text per side (null when omitted), or null when a value cannot
  /// safely be written fewer times.
  Map<String, String?>? _sideValues(
    String constructor,
    List<Argument> arguments,
  ) {
    const sides = <String>['left', 'top', 'right', 'bottom'];
    if (!arguments.every((a) => _isStable(a.argumentExpression))) return null;
    String text(Argument a) => unitResult.content.substring(
      a.argumentExpression.offset,
      a.argumentExpression.end,
    );
    if (constructor == 'fromLTRB' && arguments.length == 4) {
      return {for (var i = 0; i < 4; i++) sides[i]: text(arguments[i])};
    }
    if (constructor != 'only') return null;
    final named = <String, String?>{for (final side in sides) side: null};
    for (final argument in arguments) {
      if (argument is! NamedArgument) return null;
      named[argument.name.lexeme] = text(argument);
    }
    return named;
  }

  /// The replacement constructor name and argument text, or null if none fits.
  static (String, String)? _shorterForm(Map<String, String?> values) {
    final left = values['left'], top = values['top'];
    // A pair is expressible when both sides match or both are omitted.
    if (left != values['right'] || top != values['bottom']) return null;
    if (left != null && left == top) return ('all', left);
    final parts = <String>[
      if (left != null) 'horizontal: $left',
      if (top != null) 'vertical: $top',
    ];
    return parts.isEmpty ? null : ('symmetric', parts.join(', '));
  }

  /// Whether evaluating [value] once instead of several times is unobservable.
  static bool _isStable(Expression value) {
    if (isConstantExpression(value)) return true;
    if (value is! SimpleIdentifier) return false;
    final element = value.element;
    return element is LocalVariableElement || element is FormalParameterElement;
  }
}
