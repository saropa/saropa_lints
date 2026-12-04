/// `saropa/bulkFixSummary`: counts of fixable findings for the Fix All
/// confirmation prompt.
///
/// Extracted from `bin/lsp_server.dart`. Change over the inline version: the
/// freshness pass reads mtimes in parallel batches and stops when the
/// request is canceled (see `LspFileFreshness.refreshAll`).
library;

import '../bulk_fix/bulk_fix_collector.dart' show fixableDiagnostics;
import '../scan/scan_diagnostic.dart';
import 'lsp_document_key.dart';
import 'lsp_handler_context.dart';

/// Counts fixable findings for the Fix All confirmation prompt, or null when
/// [isCanceled] stopped it (the caller answers with a cancel error).
///
/// Params: `uris` (optional list; absent = every file with cached
/// diagnostics or a failure marker) and `rule` (optional filter). Every file
/// in scope is brought up to date first, so a file changed or deleted on
/// disk is not counted from its old findings and failed files are retried.
///
/// Response: `ready`, `fixes`, `files`, `byRule`, `withoutFix`,
/// `analyzedFiles` and `failedFiles` (see `BulkFixSummary` in the extension).
Future<Map<String, Object?>?> lspBulkFixSummary(
  LspHandlerContext ctx,
  Map<String, dynamic> params,
  bool Function() isCanceled,
) async {
  if (ctx.collection() == null) {
    return {'ready': false, 'warmingUp': ctx.collectionBuilding()};
  }
  // Workspace scope = the workspace scan's files only. The ledger also holds
  // files the user opened outside it (generated code, other folders); those
  // stay fixable through the file scope, which passes `uris` explicitly.
  final scope =
      lspParamUris(params) ??
      ctx.ledger.workspaceUris().where(ctx.inWorkspaceScope).toList();
  final sw = Stopwatch()..start();
  final finished = await ctx.freshness.refreshAll(
    scope,
    isCanceled: isCanceled,
  );
  if (!finished) {
    ctx.log('bulkFixSummary: canceled after ${sw.elapsedMilliseconds} ms');
    return null;
  }
  ctx.trace(
    'bulkFixSummary: ${scope.length} file(s) checked in '
    '${sw.elapsedMilliseconds} ms',
  );
  return _summaryCounts(ctx, scope, params['rule'] as String?);
}

/// Summary response for the (already refreshed) [scope].
Map<String, Object?> _summaryCounts(
  LspHandlerContext ctx,
  List<String> scope,
  String? rule,
) {
  final keys = scope.map(lspDocumentKey).toSet();
  final files = <String>[];
  final byRule = <String, int>{};
  var fixes = 0;
  var withoutFix = 0;
  for (final key in keys) {
    final inScope = (ctx.ledger.diagnosticsFor(key) ?? const <ScanDiagnostic>[])
        .where((d) => rule == null || d.ruleName == rule)
        .toList();
    final fixable = fixableDiagnostics(inScope);
    withoutFix += inScope.length - fixable.length;
    if (fixable.isEmpty) continue;
    files.add(key);
    fixes += fixable.length;
    for (final d in fixable) {
      byRule[d.ruleName] = (byRule[d.ruleName] ?? 0) + 1;
    }
  }
  return {
    'ready': true,
    'fixes': fixes,
    'files': files,
    'byRule': byRule,
    'withoutFix': withoutFix,
    'analyzedFiles': ctx.ledger.length,
    // Files in scope whose analysis failed even after the retry above: their
    // fixes are unknown, and the client says so instead of omitting them.
    'failedFiles': keys.where(ctx.ledger.isFailed).length,
  };
}

/// The `uris` string list from bulk-fix params, or null when absent (the
/// whole-workspace scope). Non-string entries are dropped.
List<String>? lspParamUris(Map<String, dynamic> params) {
  final raw = params['uris'];
  if (raw is! List) return null;
  return raw.whereType<String>().toList();
}
