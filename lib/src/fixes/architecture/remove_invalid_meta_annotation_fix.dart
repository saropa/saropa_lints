// ignore_for_file: depend_on_referenced_packages

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';

import '../../native/saropa_fix.dart';
import '../common/fix_source_guards.dart';

/// Shared logic: delete a misplaced `package:meta` annotation.
///
/// The annotations carry no runtime meaning, so removal cannot change behavior.
abstract class _RemoveMetaAnnotationFix extends SaropaFixProducer {
  _RemoveMetaAnnotationFix({required super.context});

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final annotation = coveringNode?.thisOrAncestorOfType<Annotation>();
    if (annotation == null) return;

    final content = unitResult.content;
    var start = annotation.offset;
    var end = annotation.end;
    // Swallow the spacing that separated the annotation from what follows.
    while (end < content.length && ' \t'.contains(content[end])) {
      end++;
    }
    final endsLine = end >= content.length || '\r\n'.contains(content[end]);
    // An annotation alone on its line takes the whole line with it.
    if (endsLine && startsLine(content, start)) {
      start = lineStartOf(content, start);
      final newline = content.indexOf('\n', end);
      end = newline < 0 ? content.length : newline + 1;
    }

    await builder.addDartFileEdit(file, (b) {
      b.addDeletion(SourceRange(start, end - start));
    });
  }
}

/// Quick fix: remove a `@literal` that is not on a const constructor.
class RemoveInvalidLiteralAnnotationFix extends _RemoveMetaAnnotationFix {
  RemoveInvalidLiteralAnnotationFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.removeInvalidLiteralAnnotation',
    50,
    'Remove the @literal annotation',
  );

  @override
  FixKind get fixKind => _fixKind;
}

/// Quick fix: remove a `@nonVirtual` from a declaration it cannot apply to.
class RemoveInvalidNonVirtualAnnotationFix extends _RemoveMetaAnnotationFix {
  RemoveInvalidNonVirtualAnnotationFix({required super.context});

  static const _fixKind = FixKind(
    'saropa.fix.removeInvalidNonVirtualAnnotation',
    50,
    'Remove the @nonVirtual annotation',
  );

  @override
  FixKind get fixKind => _fixKind;
}
