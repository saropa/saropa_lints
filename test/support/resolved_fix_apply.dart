// ignore_for_file: depend_on_referenced_packages, implementation_imports
//
// Applies a rule's quick fix against a temp project with stub packages, for
// tests that must also assert that no edit is offered.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/source/file_source.dart';
import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/saropa_lint_rule.dart';
import 'package:test/test.dart';

import 'resolved_rule_harness.dart';

/// Applies [rule]'s registered fix to its first diagnostic in [source].
/// Returns the rewritten source, or null when no edit is offered.
///
/// [fixIndex] picks one of several registered fixes; when omitted the rule
/// must register exactly one, so a second fix added later fails loudly.
Future<String?> applyResolvedFix(
  SaropaLintRule rule,
  String source, {
  required Directory projectRoot,
  int? fixIndex,
}) async {
  final List<HarnessDiagnostic> diagnostics = await runRuleResolved(
    rule,
    source,
    projectRoot: projectRoot,
  );
  expect(diagnostics, isNotEmpty, reason: 'rule did not report');
  final String root = p.normalize(projectRoot.resolveSymbolicLinksSync());
  final String path = p.join(root, 'lib', 'fix.dart');
  File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(source);
  final AnalysisContextCollection collection = AnalysisContextCollection(
    includedPaths: <String>[root],
  );
  try {
    final context = collection.contextFor(path);
    final library = await context.currentSession.getResolvedLibrary(path);
    library as ResolvedLibraryResult;
    final producerContext = CorrectionProducerContext.createResolved(
      libraryResult: library,
      unitResult: library.units.single,
      diagnostic: Diagnostic.tmp(
        source: FileSource(
          context.currentSession.resourceProvider.getFile(path),
        ),
        offset: diagnostics.first.offset,
        length: diagnostics.first.length,
        diagnosticCode: rule.code,
      ),
      selectionOffset: diagnostics.first.offset,
      selectionLength: diagnostics.first.length,
    );
    final ChangeBuilder builder = ChangeBuilder(
      session: context.currentSession,
    );
    final generator = fixIndex == null
        ? rule.fixGenerators.single
        : rule.fixGenerators[fixIndex];
    await generator(context: producerContext).compute(builder);
    final fileEdits = builder.sourceChange.edits;
    if (fileEdits.isEmpty) return null;
    // Apply from the end so earlier offsets stay valid.
    final edits = fileEdits.single.edits.toList()
      ..sort((a, b) => b.offset.compareTo(a.offset));
    return edits.fold<String>(source, (String code, e) => e.apply(code));
  } finally {
    await collection.dispose();
  }
}
