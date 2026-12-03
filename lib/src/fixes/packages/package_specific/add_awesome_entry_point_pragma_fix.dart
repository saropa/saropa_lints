// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';

import '../../../analyzer_compat.dart';
import '../../../native/saropa_fix.dart';
import '../../common/fix_source_guards.dart';

/// Quick fix: annotate a static notification handler with
/// `@pragma('vm:entry-point')` at its declaration.
///
/// The target is found through the resolved element, not by name, and only in
/// the current file: a handler declared elsewhere gets no fix.
class AddAwesomeEntryPointPragmaFix extends SaropaFixProducer {
  AddAwesomeEntryPointPragmaFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.addAwesomeEntryPointPragma',
    50,
    "Add @pragma('vm:entry-point') to the handler",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final reference = coveringNode;
    final Element? element = switch (reference) {
      PrefixedIdentifier() => reference.identifier.element,
      SimpleIdentifier() => reference.element,
      _ => null,
    };
    if (element == null || !_pragmaIsVisible()) return;
    final method = _declarationOf(element);
    if (method == null || !method.isStatic) return;
    // An existing pragma (any argument) is left for the author to reconcile.
    if (method.metadata.any((a) => a.name.name == 'pragma')) return;

    final eol = eolOf(unitResult.content);
    final indent = getLineIndent(method);

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(
        method.firstTokenAfterCommentAndMetadata.offset,
        "@pragma('vm:entry-point')$eol$indent",
      );
    });
  }

  /// False when an explicit `dart:core` import could hide or prefix `pragma`.
  bool _pragmaIsVisible() {
    return !unitResult.unit.directives.whereType<ImportDirective>().any(
      (d) => d.uri.stringValue == 'dart:core',
    );
  }

  /// The class method in this file that declares [element].
  MethodDeclaration? _declarationOf(Element element) {
    final classes = unitResult.unit.declarations.whereType<ClassDeclaration>();
    for (final declaration in classes) {
      for (final member in declaration.bodyMembers) {
        if (member is MethodDeclaration &&
            member.declaredFragment?.element == element) {
          return member;
        }
      }
    }
    return null;
  }
}
