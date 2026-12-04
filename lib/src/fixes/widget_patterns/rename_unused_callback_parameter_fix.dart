// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';

/// Quick fix: rename an unused positional callback parameter to `_`.
///
/// Named parameters are part of the callback's signature and are never renamed.
/// Before wildcard variables (Dart 3.7) two parameters cannot both be `_`, so
/// each unused parameter gets its own underscore-only name by position
/// (see [_preWildcardName]), which stays collision-free under Fix All.
class RenameUnusedCallbackParameterFix extends SaropaFixProducer {
  RenameUnusedCallbackParameterFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.renameUnusedCallbackParameter',
    50,
    "Rename the unused parameter to '_'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final parameter = coveringNode?.thisOrAncestorOfType<FormalParameter>();
    final name = parameter?.name;
    if (parameter == null || name == null || parameter.isNamed) return;
    final list = parameter.parent;
    if (list is! FormalParameterList) return;
    final function = list.parent;
    if (function is! FunctionExpression) return;

    // Any other mention in the body (including ones the AST stores as bare
    // tokens, such as pattern assignments) means renaming is not safe.
    final used = _identifiersIn(function.body);
    if (used.contains(name.lexeme)) return;

    // Dart 3.7+ wildcards: any number of parameters may be `_`.
    final replacement =
        unitResult.unit.featureSet.isEnabled(Feature.wildcard_variables)
        ? '_'
        : _preWildcardName(list, used, parameter);
    if (replacement == null) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(name.offset, name.length),
        replacement,
      );
    });
  }

  /// Underscore name for [target] before wildcard variables, or null when
  /// none is assigned.
  ///
  /// Every unused positional parameter of [list] is assigned a distinct name
  /// in source order (`_`, `__`, ...), skipping names already taken, and
  /// [target] gets its slot. Choosing only "the first free name" for one
  /// parameter gave two unused parameters the same `_` when Fix All applied
  /// both fixes computed against the same source: a duplicate-definition
  /// compile error. Because every fix instance derives the same assignment
  /// from the same source, the names never collide however many are applied.
  static String? _preWildcardName(
    FormalParameterList list,
    Set<String> used,
    FormalParameter target,
  ) {
    final taken = <String>{
      ...used,
      for (final other in list.parameters)
        if (other.name != null) other.name!.lexeme,
    };
    for (final other in list.parameters) {
      final name = other.name;
      // Same eligibility test as compute(): named, used, or already
      // underscore-only parameters are not renamed and get no slot.
      if (name == null || other.isNamed || used.contains(name.lexeme)) {
        continue;
      }
      if (RegExp(r'^_+$').hasMatch(name.lexeme)) continue;
      var candidate = '_';
      while (taken.contains(candidate)) {
        candidate = '${candidate}_';
      }
      taken.add(candidate);
      if (identical(other, target)) return candidate;
    }
    return null;
  }

  /// Every identifier-like lexeme between the first and last token of [body],
  /// including those inside string interpolations.
  static Set<String> _identifiersIn(FunctionBody body) {
    final names = <String>{};
    Token? token = body.beginToken;
    while (token != null && token.offset <= body.endToken.offset) {
      if (token.isKeywordOrIdentifier) names.add(token.lexeme);
      if (token == body.endToken || token.isEof) break;
      token = token.next;
    }
    return names;
  }
}
