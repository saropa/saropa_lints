import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:saropa_lints/src/rules/widget/widget_layout_constraints_rules.dart';
import 'package:test/test.dart';

/// `prefer_ignore_pointer` must not fire when an AbsorbPointer is stacked
/// above an earlier Stack sibling that handles taps (the absorbing is the
/// purpose). Exercised on unresolved `parseString` ASTs, where constructor
/// calls parse as MethodInvocation; the helper handles both shapes.
void main() {
  /// Returns whether the rule would stay silent for the AbsorbPointer in [src].
  bool suppressed(String src) {
    final unit = parseString(
      content: 'Object f() => $src;',
      throwIfDiagnostics: false,
    ).unit;
    final finder = _AbsorbFinder();
    unit.accept(finder);
    return PreferIgnorePointerRule.isAbsorbingSiblingHitTarget(finder.found!);
  }

  group('prefer_ignore_pointer - absorb over sibling hit target', () {
    test('suppressed: Stack sibling GestureDetector below', () {
      expect(
        suppressed(
          'Stack(children: [GestureDetector(onTap: f), '
          'AbsorbPointer(child: Icon())])',
        ),
        isTrue,
      );
    });

    test('suppressed: hit target nested in Positioned, absorber wrapped', () {
      expect(
        suppressed(
          'Stack(children: [Positioned(child: SizedBox(child: '
          'InkWell(onTap: f))), Positioned(child: AbsorbPointer())])',
        ),
        isTrue,
      );
    });

    test('still reports: standalone AbsorbPointer', () {
      expect(suppressed('AbsorbPointer(child: Icon())'), isFalse);
    });

    test('still reports: Stack without a tappable sibling', () {
      expect(
        suppressed('Stack(children: [Icon(), AbsorbPointer(child: Icon())])'),
        isFalse,
      );
    });

    test('still reports: tappable sibling comes AFTER the absorber', () {
      expect(
        suppressed(
          'Stack(children: [AbsorbPointer(), GestureDetector(onTap: f)])',
        ),
        isFalse,
      );
    });

    test('still reports: tappable sibling in a Column, not a Stack', () {
      expect(
        suppressed(
          'Column(children: [GestureDetector(onTap: f), AbsorbPointer()])',
        ),
        isFalse,
      );
    });
  });
}

class _AbsorbFinder extends RecursiveAstVisitor<void> {
  AstNode? found;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'AbsorbPointer') found = node;
    super.visitMethodInvocation(node);
  }
}
