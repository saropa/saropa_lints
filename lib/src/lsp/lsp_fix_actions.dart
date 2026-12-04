/// Real quick fixes (rule fix generators) as LSP CodeActions.
///
/// Extracted from `bin/lsp_server.dart`, behavior unchanged. The fix itself
/// is computed by the shared runner, so this single-finding path and the
/// bulk "Fix All" path can never compute a fix differently.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart'
    show AnalysisContextCollection;
import 'package:analyzer/dart/analysis/results.dart'
    show ResolvedLibraryResult, ResolvedUnitResult;
import 'package:analyzer_plugin/protocol/protocol_common.dart'
    show SourceChange;
import 'package:path/path.dart' as p;

import '../bulk_fix/bulk_fix_lsp_json.dart' show offsetToLspPosition;
import '../bulk_fix/fix_generator_runner.dart'
    show fixGeneratorsFor, runFixGenerator;
import '../scan/scan_diagnostic.dart';
import 'lsp_diagnostic_json.dart';
import 'lsp_handler_context.dart';

/// Real quick fixes from each overlapping rule's fix generators. The file
/// is resolved once and every fix shares the resolved unit. Empty when
/// resolution fails or the analyzer is not ready.
Future<List<Map<String, dynamic>>> lspFixActions(
  LspHandlerContext ctx,
  String filePath,
  List<ScanDiagnostic> overlapping,
) async {
  final collection = ctx.collection();
  if (collection == null) return const [];
  final resolved = await _resolve(ctx, collection, filePath);
  if (resolved == null) return const [];
  final actions = <Map<String, dynamic>>[];
  for (final diag in overlapping) {
    actions.addAll(await _fixActionsFor(ctx, diag, resolved));
  }
  return actions;
}

/// Resolved unit and library of [filePath]; null (after a log line) when
/// the analyzer cannot resolve it.
Future<(ResolvedUnitResult, ResolvedLibraryResult)?> _resolve(
  LspHandlerContext ctx,
  AnalysisContextCollection collection,
  String filePath,
) async {
  // Normalized so the analyzer recognizes the path (drive letter casing).
  final absPath = p.normalize(p.absolute(filePath));
  try {
    final session = collection.contextFor(absPath).currentSession;
    final unit = await session.getResolvedUnit(absPath);
    if (unit is! ResolvedUnitResult) return null;
    final library = await session.getResolvedLibrary(absPath);
    if (library is! ResolvedLibraryResult) return null;
    return (unit, library);
  } on Object catch (e) {
    ctx.log('codeAction resolve failed: $e');
    return null;
  }
}

/// Runs every fix generator of [diag]'s rule and converts each non-empty
/// result to a CodeAction.
Future<List<Map<String, dynamic>>> _fixActionsFor(
  LspHandlerContext ctx,
  ScanDiagnostic diag,
  (ResolvedUnitResult, ResolvedLibraryResult) resolved,
) async {
  final generators = fixGeneratorsFor(diag.ruleName);
  if (generators.isEmpty) return const [];
  final actions = <Map<String, dynamic>>[];
  for (final generator in generators) {
    try {
      final fix = await runFixGenerator(
        generator,
        diag,
        resolved.$1,
        resolved.$2,
      );
      // Null = the fix declined this code shape; offer the others.
      if (fix == null) continue;
      actions.add({
        'title': fix.title,
        'kind': 'quickfix',
        'diagnostics': [scanDiagnosticToLsp(diag)],
        'edit': await _sourceChangeToWorkspaceEdit(fix.change),
      });
    } on Object catch (e) {
      // Non-fatal: skip this fix, offer the others.
      ctx.trace('fix failed for ${diag.ruleName}: $e');
    }
  }
  return actions;
}

/// Converts an analyzer SourceChange to an LSP WorkspaceEdit map. Each
/// SourceFileEdit becomes a documentChanges entry; a file that cannot be
/// read is left out (its offsets cannot be converted to positions).
Future<Map<String, dynamic>> _sourceChangeToWorkspaceEdit(
  SourceChange sourceChange,
) async {
  final documentChanges = <Map<String, dynamic>>[];
  for (final fileEdit in sourceChange.edits) {
    final String content;
    try {
      // Async read: sync reads hold an OS thread and contributed to
      // thread-pool exhaustion under load.
      content = await File(fileEdit.file).readAsString();
    } on Object {
      continue;
    }
    documentChanges.add({
      'textDocument': {
        'uri': Uri.file(fileEdit.file).toString(),
        'version': null,
      },
      'edits': [
        for (final edit in fileEdit.edits)
          {
            'range': {
              'start': offsetToLspPosition(content, edit.offset),
              'end': offsetToLspPosition(content, edit.offset + edit.length),
            },
            'newText': edit.replacement,
          },
      ],
    });
  }
  return {'documentChanges': documentChanges};
}
