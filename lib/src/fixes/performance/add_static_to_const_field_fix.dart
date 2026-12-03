// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

import '../../native/saropa_fix.dart';

/// Quick fix: add the `static` that a `const` field requires.
///
/// Offered only for private fields whose every use is an unqualified name
/// inside the declaring type, so no instance-style access can break.
class AddStaticToConstFieldFix extends SaropaFixProducer {
  AddStaticToConstFieldFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.addStaticToConstField',
    50,
    "Add 'static'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<FieldDeclaration>();
    if (node == null || node.isStatic || !node.fields.isConst) return;
    // Annotations such as @override are invalid on a static field.
    if (node.metadata.isNotEmpty || node.externalKeyword != null) return;
    if (node.abstractKeyword != null || node.covariantKeyword != null) return;
    // `static` applies to every variable in the list, so all must qualify.
    if (!node.fields.variables.every(_canBeStatic)) return;
    // Static members cannot mention the enclosing type's type parameters.
    final types = _TypeParameterFinder();
    node.fields.accept(types);
    if (types.found) return;

    final offset = node.fields.keyword?.offset;
    if (offset == null) return;
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(offset, 'static ');
    });
  }

  bool _canBeStatic(VariableDeclaration variable) {
    final name = variable.name.lexeme;
    // Public fields may be read through instances in files not visible here.
    if (!name.startsWith('_') || variable.initializer == null) return false;
    final owner = variable.declaredFragment?.element.enclosingElement;
    if (owner is! ClassElement && owner is! MixinElement) return false;
    final type = owner as InterfaceElement;
    // A static may not share a name with an inherited instance member.
    if (type.allSupertypes.any(
      (s) => s.getGetter(name) != null || s.getMethod(name) != null,
    )) {
      return false;
    }
    final uses = _BreakingUseFinder(name, type);
    for (final unit in libraryResult.units) {
      unit.unit.accept(uses);
    }
    return !uses.found;
  }
}

/// Finds any use of [name] that would stop compiling once it is static.
class _BreakingUseFinder extends RecursiveAstVisitor<void> {
  _BreakingUseFinder(this.name, this.owner);

  final String name;
  final InterfaceElement owner;
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name != name) return;
    final parent = node.parent;
    final qualified =
        (parent is PrefixedIdentifier && parent.identifier == node) ||
        (parent is PropertyAccess && parent.propertyName == node) ||
        (parent is MethodInvocation &&
            parent.methodName == node &&
            parent.target != null) ||
        parent is ConstructorFieldInitializer;
    // Subclasses do not inherit statics, so uses outside the type break too.
    final enclosing =
        node
            .thisOrAncestorOfType<ClassDeclaration>()
            ?.declaredFragment
            ?.element ??
        node
            .thisOrAncestorOfType<MixinDeclaration>()
            ?.declaredFragment
            ?.element;
    if (qualified || enclosing != owner) found = true;
  }

  @override
  void visitFieldFormalParameter(FieldFormalParameter node) {
    if (node.name.lexeme == name) found = true;
    super.visitFieldFormalParameter(node);
  }

  @override
  void visitPatternField(PatternField node) {
    if (node.effectiveName == name) found = true;
    super.visitPatternField(node);
  }
}

/// Detects a reference to a type parameter anywhere under the visited node.
class _TypeParameterFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitNamedType(NamedType node) {
    if (node.element is TypeParameterElement) found = true;
    super.visitNamedType(node);
  }
}
