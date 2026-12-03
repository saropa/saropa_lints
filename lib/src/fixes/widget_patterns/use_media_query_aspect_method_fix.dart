// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';

/// `MediaQueryData` properties that have a dedicated `MediaQuery.xOf` method.
const Map<String, String> _aspectMethods = <String, String>{
  'size': 'sizeOf',
  'padding': 'paddingOf',
  'viewInsets': 'viewInsetsOf',
  'viewPadding': 'viewPaddingOf',
  'orientation': 'orientationOf',
  'devicePixelRatio': 'devicePixelRatioOf',
  'textScaler': 'textScalerOf',
  'platformBrightness': 'platformBrightnessOf',
};

/// Quick fix: replace `MediaQuery.of(c).size` with `MediaQuery.sizeOf(c)`.
///
/// Requires the property to be read directly off the reported call. A stored or
/// passed-along `MediaQueryData` has no single-aspect equivalent, so those get
/// no fix, as does a Flutter version lacking the dedicated method.
class UseMediaQueryAspectMethodFix extends SaropaFixProducer {
  UseMediaQueryAspectMethodFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.useMediaQueryAspectMethod',
    50,
    'Use the dedicated MediaQuery method',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final call = coveringNode;
    if (call is! MethodInvocation) return;
    final access = call.parent;
    // `?.` or a cascade would change meaning, so require a plain `.` read.
    if (access is! PropertyAccess || access.target != call) return;
    if (access.operator.type != TokenType.PERIOD) return;

    final method = _aspectMethods[access.propertyName.name];
    if (method == null || call.argumentList.arguments.length != 1) return;
    final owner = call.methodName.element?.enclosingElement;
    if (owner is! InterfaceElement) return;
    if (owner.getMethod(method)?.isStatic != true) return;

    // Slice the original text so an import prefix on MediaQuery is preserved.
    final content = unitResult.content;
    final head = content.substring(call.offset, call.methodName.offset);
    final tail = content.substring(call.methodName.end, call.end);
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(
        SourceRange(access.offset, access.length),
        '$head$method$tail',
      );
    });
  }
}
