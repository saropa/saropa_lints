// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_source_guards.dart';

/// Quick fix: replace the deprecated `NetworkInterface.listSupported` getter
/// with `true`, the only value it has returned since Dart 2.3.
class ReplaceNetworkInterfaceListSupportedFix extends SaropaFixProducer {
  ReplaceNetworkInterfaceListSupportedFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.replaceNetworkInterfaceListSupported',
    50,
    'Replace with true',
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final name = coveringNode;
    if (name is! SimpleIdentifier || name.name != 'listSupported') return;
    final access = name.parent;
    final Expression? whole = switch (access) {
      // A cascade section has no standalone value to replace.
      PropertyAccess() when !access.isCascaded => access,
      PrefixedIdentifier() when access.identifier == name => access,
      _ => null,
    };
    if (whole == null || hasInnerComment(whole)) return;
    // Anything but a plain bool getter cannot be swapped for a bool literal.
    final type = whole.staticType;
    if (type == null || !type.isDartCoreBool) return;

    await builder.addDartFileEdit(file, (b) {
      b.addSimpleReplacement(SourceRange(whole.offset, whole.length), 'true');
    });
  }
}
