// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';

/// Quick fix: rename a catch clause's exception parameter to `e` (or `error`)
/// together with every reference in the clause.
///
/// Offers nothing when a new name is already spelled anywhere in the clause, or
/// when some use of the old name cannot be tied to the parameter (assignment,
/// shadowing, shorthand pattern or record field).
class RenameCatchParameterFix extends SaropaFixProducer {
  RenameCatchParameterFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.renameCatchParameter',
    50,
    'Rename the exception parameter',
  );

  static const List<String> _candidates = <String>['e', 'error'];

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final clause = coveringNode?.thisOrAncestorOfType<CatchClause>();
    final parameter = clause?.exceptionParameter;
    final element = parameter?.declaredFragment?.element;
    if (clause == null || parameter == null || element == null) return;

    final tokens = _tokensOf(clause);
    final used = {for (final t in tokens) t.lexeme};
    // A name already in the clause could capture or shadow another variable.
    final free = _candidates.where((c) => !used.contains(c));
    if (free.isEmpty) return;
    // Nested catches: when this clause reads an enclosing catch's exception,
    // that outer clause can be renamed to the same candidate in the same Fix
    // All run (each fix is computed against the original source). This
    // clause's new `e` would then shadow the outer `e`, silently rebinding
    // the outer reference to the inner exception. Decline instead.
    if (_readsEnclosingCatchParameter(clause)) return;

    final oldName = parameter.name.lexeme;
    final references = _ReferenceCollector(element, oldName);
    clause.body.accept(references);
    final offsets = <int>{parameter.name.offset, ...references.offsets};
    final unexplained = tokens.any(
      (t) =>
          t.lexeme == oldName &&
          !offsets.contains(t.offset) &&
          !references.unrelated.contains(t.offset),
    );
    if (unexplained) return;

    await builder.addDartFileEdit(file, (b) {
      for (final offset in offsets) {
        b.addSimpleReplacement(SourceRange(offset, oldName.length), free.first);
      }
    });
  }

  /// True when [clause] references the exception parameter of any catch
  /// clause that encloses it.
  static bool _readsEnclosingCatchParameter(CatchClause clause) {
    final outer = <Element>{};
    for (AstNode? n = clause.parent; n != null; n = n.parent) {
      final element = n is CatchClause
          ? n.exceptionParameter?.declaredFragment?.element
          : null;
      if (element != null) outer.add(element);
    }
    if (outer.isEmpty) return false;
    final finder = _ElementUseFinder(outer);
    clause.accept(finder);
    return finder.found;
  }

  /// Every token of [clause], including those inside string interpolations.
  List<Token> _tokensOf(CatchClause clause) {
    final tokens = <Token>[clause.beginToken];
    while (tokens.last != clause.endToken) {
      tokens.add(tokens.last.next!);
    }
    return tokens;
  }
}

/// Records whether any identifier resolves to one of [targets].
class _ElementUseFinder extends RecursiveAstVisitor<void> {
  _ElementUseFinder(this.targets);

  final Set<Element> targets;

  /// True once a reference to a target is seen.
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (targets.contains(node.element)) found = true;
  }
}

/// Sorts uses of a name into references to [target] and unrelated members.
class _ReferenceCollector extends RecursiveAstVisitor<void> {
  _ReferenceCollector(this.target, this.name);

  final Element target;
  final String name;

  /// Offsets that must be renamed.
  final Set<int> offsets = <int>{};

  /// Offsets spelled like the parameter that name some other member.
  final Set<int> unrelated = <int>{};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name != name) return;
    if (node.element == target) {
      offsets.add(node.offset);
      return;
    }
    final parent = node.parent;
    // `x.name` and `x.name()` select a member of `x`, so they stay as written.
    final isMember =
        (parent is PropertyAccess && parent.propertyName == node) ||
        (parent is PrefixedIdentifier && parent.identifier == node) ||
        (parent is MethodInvocation &&
            parent.methodName == node &&
            parent.target != null);
    if (isMember) unrelated.add(node.offset);
  }
}
