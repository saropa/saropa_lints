// ignore_for_file: depend_on_referenced_packages

/// Quick fixes for the dart:io and dart:js_interop SDK migration rules.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/precedence.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_guard_utils_qf3.dart';

/// `FileSystemEntity.isLinkSync(p)` becomes the portable `typeSync` check.
class UseTypeSyncForLinkCheckFix extends SaropaFixProducer {
  UseTypeSyncForLinkCheckFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.useTypeSyncForLinkCheck',
    50,
    'Use FileSystemEntity.typeSync to detect links',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<MethodInvocation>();
    if (node == null || node.methodName.name != 'isLinkSync') return;
    // An unresolved call might not be dart:io at all.
    if (node.methodName.element?.library?.uri.toString() != 'dart:io') return;
    final args = node.argumentList.arguments;
    if (args.length != 1 || args.first is NamedArgument) return;
    // A `show` combinator or import prefix can hide the enum we introduce.
    final type = visibleElement(unitResult, 'FileSystemEntityType');
    if (type?.library?.uri.toString() != 'dart:io') return;
    if (hasInnerComment(node)) return;

    final path = utils.getNodeText(args.first.argumentExpression);
    final check =
        'FileSystemEntity.typeSync($path, followLinks: false) == '
        'FileSystemEntityType.link';
    // `!x` or `x == y` around the call would otherwise regroup the `==`.
    final wrap = needsParentheses(node, Precedence.equality);
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        wrap ? '($check)' : check,
      );
    });
  }
}

/// Drops the `.toDart` left over from when these calls returned `JSBoolean`.
class RemoveLegacyJsBooleanToDartFix extends SaropaFixProducer {
  RemoveLegacyJsBooleanToDartFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.removeLegacyJsBooleanToDart',
    50,
    'Remove the JSBoolean-era .toDart',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<PropertyAccess>();
    if (node == null || node.propertyName.name != 'toDart') return;
    // A null target means a cascade section, which cannot simply be cut.
    Expression? target = node.target;
    while (target is ParenthesizedExpression) {
      target = target.expression;
    }
    // Casts (`as dynamic`) are excluded: dropping `.toDart` would keep them
    // and change the static type seen by the surrounding code.
    if (target is! MethodInvocation) return;
    // On an old SDK the call still returns JSBoolean and `.toDart` is needed.
    if (target.staticType?.isDartCoreBool != true) return;
    if (hasInnerComment(node)) return;

    final replacement = utils.getNodeText(target);
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        replacement,
      );
    });
  }
}

/// Replaces a `value.toJS` argument with the plain Dart `value`.
abstract class _UnwrapToJsArgumentFix extends SaropaFixProducer {
  _UnwrapToJsArgumentFix({required super.context});

  /// Whether [type] is the Dart core type the migrated parameter takes.
  bool isExpectedType(DartType type);

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node is! Expression || node.parent is! ArgumentList) return;
    final receiver = _toJsReceiver(node);
    if (receiver == null) return;
    // Both sides must be the core type, so an old SDK that still expects the
    // JS type, or a `num.toJS`, never gets a rewrite that fails to compile.
    final from = receiver.staticType;
    final to = node.correspondingParameter?.type;
    if (from == null || to == null) return;
    if (from.nullabilitySuffix != NullabilitySuffix.none) return;
    if (!isExpectedType(from) || !isExpectedType(to)) return;
    if (hasInnerComment(node)) return;

    var value = receiver;
    while (value is ParenthesizedExpression) {
      value = value.expression;
    }
    final replacement = utils.getNodeText(value);
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        replacement,
      );
    });
  }

  /// The `x` of a dart:js_interop `x.toJS`, or null for any other shape.
  static Expression? _toJsReceiver(Expression node) {
    final (Expression? receiver, SimpleIdentifier? name) = switch (node) {
      PrefixedIdentifier() => (node.prefix, node.identifier),
      PropertyAccess(operator: Token(type: TokenType.PERIOD)) => (
        node.target,
        node.propertyName,
      ),
      _ => (null, null),
    };
    if (name?.name != 'toJS') return null;
    final library = name?.element?.library?.uri.toString();
    return library == 'dart:js_interop' ? receiver : null;
  }
}

/// `typeofEquals('object'.toJS)` becomes `typeofEquals('object')`.
class UnwrapToJsStringArgumentFix extends _UnwrapToJsArgumentFix {
  UnwrapToJsStringArgumentFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.unwrapToJsStringArgument',
    50,
    'Pass the Dart String directly',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  bool isExpectedType(DartType type) => type.isDartCoreString;
}

/// `JSArray.withLength(n.toJS)` becomes `JSArray.withLength(n)`.
class UnwrapToJsIntArgumentFix extends _UnwrapToJsArgumentFix {
  UnwrapToJsIntArgumentFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.unwrapToJsIntArgument',
    50,
    'Pass the Dart int directly',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  bool isExpectedType(DartType type) => type.isDartCoreInt;
}
