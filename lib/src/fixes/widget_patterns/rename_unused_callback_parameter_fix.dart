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
/// extra underscores are added until the name is free.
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

    var replacement = '_';
    if (!unitResult.unit.featureSet.isEnabled(Feature.wildcard_variables)) {
      final taken = <String>{
        ...used,
        for (final other in list.parameters)
          if (other.name != null) other.name!.lexeme,
      };
      while (taken.contains(replacement)) {
        replacement = '${replacement}_';
      }
    }

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(name.offset, name.length),
        replacement,
      );
    });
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
