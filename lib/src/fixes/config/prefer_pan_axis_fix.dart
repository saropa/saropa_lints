// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_guard_utils_qf3.dart';
import '../common/remove_named_argument_fix.dart';

/// Quick fix: migrate `alignPanAxis:` on `InteractiveViewer`.
///
/// `true` becomes `panAxis: PanAxis.aligned`; `false` is the default and is
/// removed. Non-literal values get no fix.
class PreferPanAxisFix extends RemoveNamedArgumentFix {
  PreferPanAxisFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.preferPanAxis',
    50,
    'Migrate alignPanAxis to panAxis',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<NamedArgument>();
    if (node == null || node.name.lexeme != 'alignPanAxis') return;
    final creation = node.parent?.parent;
    if (creation is! InstanceCreationExpression) return;
    // A same-named local widget has its own parameters; leave it alone.
    final constructor = creation.constructorName.element;
    if (constructor == null || !_isFlutter(constructor.library.uri)) return;
    final value = node.argumentExpression;
    if (value is! BooleanLiteral) return;
    // `false` equals the PanAxis.free default, so deleting it is enough.
    if (!value.value) return super.compute(builder);

    // The new argument must exist, be unused so far, and be nameable here.
    if (!constructor.formalParameters.any((p) => p.name == 'panAxis')) return;
    final alreadySet = creation.argumentList.arguments.any(
      (a) => a is NamedArgument && a.name.lexeme == 'panAxis',
    );
    final panAxis = visibleElement(unitResult, 'PanAxis')?.library?.uri;
    if (alreadySet || panAxis == null || !_isFlutter(panAxis)) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        'panAxis: PanAxis.aligned',
      );
    });
  }

  static bool _isFlutter(Uri uri) =>
      uri.toString().startsWith('package:flutter/');
}
