// ignore_for_file: depend_on_referenced_packages
//
// Runs a rule on resolved source, applies the rule's own quick fix to one of
// its diagnostics, and checks the result introduces no new compile error.
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/file_system/overlay_file_system.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:analyzer/source/file_source.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:path/path.dart' as p;
import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import 'resolved_rule_harness.dart';

/// Stands in for the rule's code; fixes read only the covered range.
const LintCode _code = LintCode('quick_fix_probe', 'Probe diagnostic.');

/// Virtual location inside `example/lib`, so fixtures inherit its packages.
final String _libDir = p.normalize(p.absolute(p.join('example', 'lib')));

final OverlayResourceProvider _overlay = OverlayResourceProvider(
  PhysicalResourceProvider.INSTANCE,
);

/// Built once: relinking the SDK per test is slow and memory hungry.
final AnalysisContextCollection _collection = AnalysisContextCollection(
  includedPaths: [_libDir],
  resourceProvider: _overlay,
);

int _counter = 0;

/// Puts [source] at a fresh virtual path and returns its resolved library.
Future<(String, ResolvedLibraryResult)> _resolve(String source) async {
  final path = p.join(_libDir, '__qf_batch1__', 'f${_counter++}.dart');
  _overlay.setOverlay(path, content: source, modificationStamp: _counter);
  final context = _collection.contextFor(path);
  context.changeFile(path);
  await context.applyPendingFileChanges();
  final result = await context.currentSession.getResolvedLibrary(path);
  if (result is! ResolvedLibraryResult) {
    throw StateError('Fixture failed to resolve: $result');
  }
  return (path, result);
}

/// Messages of the compile errors in [library].
List<String> _errors(ResolvedLibraryResult library) => [
  for (final d in library.units.single.diagnostics)
    if (d.diagnosticCode.severity == DiagnosticSeverity.ERROR)
      d.problemMessage.messageText(includeUrl: false),
];

/// Applies the fix of [createRule] to its first diagnostic in [source].
///
/// Returns [source] unchanged when the fix declines. Fails when the rule does
/// not report at all, so a "no fix" case can never pass vacuously.
Future<String> applyRuleFix(
  SaropaLintRule Function() createRule,
  String source,
) async {
  final diagnostics = await runRuleResolved(createRule(), source);
  expect(diagnostics, isNotEmpty, reason: 'rule must report the fixture');
  final target = diagnostics.first;

  final (path, library) = await _resolve(source);
  final session = _collection.contextFor(path).currentSession;
  final context = CorrectionProducerContext.createResolved(
    libraryResult: library,
    unitResult: library.units.single,
    diagnostic: Diagnostic.tmp(
      source: FileSource(session.resourceProvider.getFile(path)),
      offset: target.offset,
      length: target.length,
      diagnosticCode: _code,
    ),
  );
  final builder = ChangeBuilder(session: session);
  await createRule().fixGenerators.single(context: context).compute(builder);
  final changes = builder.sourceChange.edits;
  if (changes.isEmpty) return source;

  // Apply from the end so earlier offsets stay valid.
  final edits = changes.single.edits.toList()
    ..sort((a, b) => b.offset.compareTo(a.offset));
  final fixed = edits.fold<String>(source, (code, edit) => edit.apply(code));

  final before = _errors(library);
  final (_, after) = await _resolve(fixed);
  expect(
    _errors(after).where((m) => !before.contains(m)),
    isEmpty,
    reason: 'fix introduced a compile error:\n$fixed',
  );
  return fixed;
}
