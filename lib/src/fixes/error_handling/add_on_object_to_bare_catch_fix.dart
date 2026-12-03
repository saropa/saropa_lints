// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_guard_utils_qf3.dart';

/// Quick fix: `catch (e)` becomes `on Object catch (e)`, which catches exactly
/// the same throwables and gives `e` the same static type.
class AddOnObjectToBareCatchFix extends SaropaFixProducer {
  AddOnObjectToBareCatchFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.addOnObjectToBareCatch',
    50,
    "Add 'on Object'",
  );

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode?.thisOrAncestorOfType<CatchClause>();
    final keyword = node?.catchKeyword;
    if (node == null || keyword == null || node.exceptionType != null) return;
    // A user type named Object, or prefixed dart:core, would change meaning.
    if (visibleElement(unitResult, 'Object')?.library?.isDartCore != true) {
      return;
    }
    await builder.addDartFileEdit(file, (b) {
      b.addSimpleInsertion(keyword.offset, 'on Object ');
    });
  }
}
