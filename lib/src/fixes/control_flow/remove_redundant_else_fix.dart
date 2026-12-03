// ignore_for_file: depend_on_referenced_packages

import '../../native/saropa_fix.dart';
import 'unwrap_else_after_exit_fix.dart';

/// Quick fix for `avoid_redundant_else`: remove `else`, keeping its code.
///
/// An earlier version deleted the else body along with the keyword, which
/// destroyed code. The rewrite (and every case where it declines as unsafe) is
/// inherited from [UnwrapElseAfterExitFix]; only the fix identity differs.
class RemoveRedundantElseFix extends UnwrapElseAfterExitFix {
  RemoveRedundantElseFix({required super.context});

  // The original id is kept so existing references to this fix stay valid.
  static const _fixKind = FixKind(
    'saropa.fix.removeRedundantElseFix',
    50,
    "Remove 'else' and keep its code",
  );

  @override
  FixKind get fixKind => _fixKind;
}
