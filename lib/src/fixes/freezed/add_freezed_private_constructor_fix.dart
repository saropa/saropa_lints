// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';

import '../../analyzer_compat.dart';
import '../../native/saropa_fix.dart';
import '../common/fix_source_guards.dart';

/// Quick fix: add `const ClassName._();` to a Freezed class with methods.
///
/// Offered only for the factory-only Freezed shape; any field, superclass,
/// foreign mixin or generative constructor could make a const `_` invalid.
class AddFreezedPrivateConstructorFix extends SaropaFixProducer {
  AddFreezedPrivateConstructorFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.addFreezedPrivateConstructor',
    50,
    'Add a private constructor',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<ClassDeclaration>();
    if (node == null || !_acceptsConstPrivateConstructor(node)) return;
    final body = node.body;
    if (body is! BlockClassBody) return;

    final eol = eolOf(unitResult.content);
    final indent = getLineIndent(node);
    final name = node.nameToken.lexeme;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(
        body.leftBracket.end,
        '$eol$indent  const $name._();',
      );
    });
  }

  /// True when a `const Name._()` is guaranteed to be legal in [node].
  bool _acceptsConstPrivateConstructor(ClassDeclaration node) {
    // Primary-constructor syntax has its own rules for extra constructors.
    if (node.namePart is PrimaryConstructorDeclaration) return false;
    // A const super call needs a const superclass constructor.
    if (node.extendsClause != null) return false;
    // Only Freezed's generated mixin is known to add no fields.
    final mixins = node.withClause?.mixinTypes ?? const <NamedType>[];
    if (mixins.any((m) => !m.name.lexeme.startsWith(r'_$'))) return false;

    var hasRedirectingFactory = false;
    for (final member in node.bodyMembers) {
      if (member is FieldDeclaration && !member.isStatic) return false;
      if (member is MethodDeclaration && member.name.lexeme == '_') {
        return false;
      }
      if (member is! ConstructorDeclaration) continue;
      if (member.factoryKeyword == null) return false;
      if (member.redirectedConstructor != null) hasRedirectingFactory = true;
    }
    return hasRedirectingFactory;
  }
}
