// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../../native/saropa_fix.dart';

/// Quick fix: `BlocProvider.of<T>(context)` to `context.read<T>()`, or
/// `context.watch<T>()` when `listen: true` is passed. Also covers
/// `RepositoryProvider.of`.
///
/// Offered only with an explicit type argument (the extensions would otherwise
/// infer differently) and a plain `flutter_bloc` import, which is what brings
/// `read`/`watch` into scope. `BlocProvider.value` has no extension form.
class UseContextReadWatchFix extends SaropaFixProducer {
  UseContextReadWatchFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.useContextReadWatch',
    50,
    'Use context.read / context.watch',
  );

  static const Set<String> _providers = <String>{
    'BlocProvider',
    'RepositoryProvider',
  };

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final call = coveringNode?.thisOrAncestorOfType<MethodInvocation>();
    if (call == null || call.methodName.name != 'of') return;
    final target = call.target;
    if (target is! SimpleIdentifier || !_providers.contains(target.name)) {
      return;
    }
    final library = target.element?.library?.uri.toString() ?? '';
    if (!library.startsWith('package:flutter_bloc/')) return;
    final types = call.typeArguments;
    if (types == null || !_importsExtensions()) return;

    final arguments = call.argumentList.arguments;
    if (arguments.isEmpty || arguments.length > 2) return;
    final receiver = arguments.first;
    // Only simple references can take `.read` without extra parentheses.
    if (receiver is! SimpleIdentifier &&
        receiver is! PrefixedIdentifier &&
        receiver is! PropertyAccess) {
      return;
    }
    final method = _methodFor(arguments.length == 2 ? arguments[1] : null);
    if (method == null) return;

    final content = unitResult.content;
    final context = content.substring(receiver.offset, receiver.end);
    final typeText = content.substring(types.offset, types.end);
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(call.offset, call.length),
        '$context.$method$typeText()',
      );
    });
  }

  /// `read` or `watch` for the optional `listen:` argument; null when the flag
  /// is not a literal and so the choice cannot be made statically.
  static String? _methodFor(Argument? listen) {
    if (listen == null) return 'read';
    if (listen is! NamedArgument || listen.name.lexeme != 'listen') return null;
    final value = listen.argumentExpression;
    if (value is! BooleanLiteral) return null;
    return value.value ? 'watch' : 'read';
  }

  /// Whether `flutter_bloc` is imported without a prefix or combinator, either
  /// of which could hide the `BuildContext` extensions.
  bool _importsExtensions() =>
      unitResult.unit.directives.whereType<ImportDirective>().any(
        (d) =>
            d.uri.stringValue == 'package:flutter_bloc/flutter_bloc.dart' &&
            d.prefix == null &&
            d.combinators.isEmpty,
      );
}
