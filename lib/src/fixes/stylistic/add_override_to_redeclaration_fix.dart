// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_guard_utils_qf3.dart';

/// Quick fix: mark a member that overrides an inherited one with `@override`.
class AddOverrideToRedeclarationFix extends SaropaFixProducer {
  AddOverrideToRedeclarationFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.addOverrideToRedeclaration',
    50,
    'Add @override',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<MethodDeclaration>();
    if (node == null || node.isStatic) return;
    final element = node.declaredFragment?.element;
    if (element == null || !_overridesInstanceMember(element)) return;
    // A local `override` or a prefixed dart:core import changes the meaning.
    if (visibleElement(unitResult, 'override')?.library?.isDartCore != true) {
      return;
    }
    // Keep the annotation on its own line when the member starts one.
    final indent = getLineIndent(node);
    final line = unitResult.lineInfo.getLocation(node.offset);
    final ownLine = line.columnNumber == indent.length + 1;
    final eol = unitResult.content.contains('\r\n') ? '\r\n' : '\n';
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(
        node.offset,
        ownLine ? '@override$eol$indent' : '@override ',
      );
    });
  }

  /// Whether a supertype has an instance member of the same name AND kind;
  /// a static or different-kind namesake is not something to override.
  static bool _overridesInstanceMember(ExecutableElement member) {
    final owner = member.enclosingElement;
    final name = member.name;
    if (owner is! InterfaceElement || name == null) return false;
    return owner.allSupertypes.any((type) {
      final ExecutableElement? found = switch (member) {
        GetterElement() => type.getGetter(name),
        SetterElement() => type.getSetter(name),
        _ => type.getMethod(name),
      };
      return found != null && !found.isStatic;
    });
  }
}
