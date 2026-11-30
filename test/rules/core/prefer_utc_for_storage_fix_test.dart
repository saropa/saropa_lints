// Applies the prefer_utc_for_storage quick fix to resolved source and checks
// the rewritten code, which a structural smoke test cannot see.
library;

import 'dart:io';

// ignore_for_file: depend_on_referenced_packages
import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/source/file_source.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/fixes/async/add_to_utc_fix.dart';
import 'package:test/test.dart';

import '../../support/safe_delete.dart';

/// Stands in for the rule's own code; the fix reads only the covered range.
const LintCode _code = LintCode('prefer_utc_for_storage', 'Local time stored.');

/// Runs the fix with the selection on [call] inside [source] and returns the
/// rewritten source.
Future<String> _applyFix(String source, String call) async {
  // A real file is needed: the change builder reads it back by path.
  final dir = Directory.systemTemp.createTempSync('utc_fix_');
  final path = p.join(p.normalize(dir.resolveSymbolicLinksSync()), 'a.dart');
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [path]);
  try {
    final session = collection.contextFor(path).currentSession;
    final library = await session.getResolvedLibrary(path);
    if (library is! ResolvedLibraryResult) {
      throw StateError('Source failed to resolve: $library');
    }
    final context = CorrectionProducerContext.createResolved(
      libraryResult: library,
      unitResult: library.units.single,
      // The fix locates its node from the diagnostic, which covers the whole
      // invocation, as the rule reports it.
      diagnostic: Diagnostic.tmp(
        source: FileSource(session.resourceProvider.getFile(path)),
        offset: source.indexOf(call),
        length: call.length,
        diagnosticCode: _code,
      ),
    );
    final builder = ChangeBuilder(session: session);
    await AddToUtcFix(context: context).compute(builder);
    // Apply from the end so earlier offsets stay valid.
    final edits = builder.sourceChange.edits.single.edits.toList()
      ..sort((a, b) => b.offset.compareTo(a.offset));
    return edits.fold<String>(source, (code, edit) => edit.apply(code));
  } finally {
    await collection.dispose();
    safeDeleteDir(dir);
  }
}

void main() {
  // Each entry: the reported call and what it must become.
  const Map<String, String> cases = <String, String>{
    'now.toIso8601String()': 'now.toUtc().toIso8601String()',
    'at?.toIso8601String()': 'at?.toUtc().toIso8601String()',
    '(at ?? now).toIso8601String()': '(at ?? now).toUtc().toIso8601String()',
  };

  cases.forEach((String call, String fixed) {
    test('rewrites $call', () async {
      final source = 'Object? f(DateTime now, DateTime? at) => $call;\n';
      final result = await _applyFix(source, call);
      expect(result, 'Object? f(DateTime now, DateTime? at) => $fixed;\n');
    });
  });
}
