/// `saropa/bulkFixCollect`: the first real fix per finding for a batch of
/// files, plus the exact text each edited file was positioned on.
///
/// Extracted from `bin/lsp_server.dart`. Change over the inline version:
/// collect returns `fileTexts` (the text itself) instead of a 32-bit hash
/// of it, so the client compares exactly and keeps no copy of the hash.
library;

import 'package:path/path.dart' as p;

import '../bulk_fix/bulk_fix_collector.dart'
    show
        BulkFixFileResult,
        collectFileFixes,
        fixableDiagnostics,
        skipAllFindings;
import '../bulk_fix/bulk_fix_lsp_json.dart' show candidateToJson, skipToJson;
import '../bulk_fix/bulk_fix_models.dart'
    show BulkFixCandidate, BulkFixSkip, BulkFixSkipReason;
import '../bulk_fix/bulk_fix_planner.dart' show planBulkFixes;
import 'lsp_bulk_fix_summary.dart' show lspParamUris;
import 'lsp_handler_context.dart';

/// Base texts of a batch: normalized path -> the analyzer text its edits
/// were positioned on, plus the paths two files of the batch saw with
/// different texts (their edits cannot all be right, so none is offered).
typedef _BatchTexts = ({Map<String, String> texts, Set<String> conflicts});

/// The first working fix per fixable finding in `uris` (optionally only
/// `rule`), overlaps resolved within the batch. Ignore-comment actions are
/// never part of this path: only rule fix generators are run.
Future<Map<String, Object?>> lspBulkFixCollect(
  LspHandlerContext ctx,
  Map<String, dynamic> params,
) async {
  final collection = ctx.collection();
  if (collection == null) {
    return {'ready': false, 'candidates': const [], 'skipped': const []};
  }
  final rule = params['rule'] as String?;
  final candidates = <BulkFixCandidate>[];
  final skipped = <BulkFixSkip>[];
  final _BatchTexts batch = (texts: {}, conflicts: {});
  for (final uri in lspParamUris(params) ?? const <String>[]) {
    await ctx.freshness.refreshIfStale(uri);
    final cached = ctx.ledger.diagnosticsFor(uri);
    if (cached == null) {
      // No analysis backs this file now (it failed, the file was deleted,
      // or it is excluded from the analysis roots). It was silently left
      // out before, so the run read as complete; it is reported instead.
      final skip = _unanalyzedSkip(ctx, uri, rule);
      if (skip != null) skipped.add(skip);
      continue;
    }
    final diags = fixableDiagnostics(cached, ruleFilter: rule);
    if (diags.isEmpty) continue;
    final path = lspUriToPath(uri);
    // Unsaved-buffer check only: edits come from the analyzer's text, so
    // the disk text read here is not used as their base.
    if (await ctx.buffers.readIfSaved(uri, path, ctx.trace) == null) {
      // Unsaved buffer (or unreadable file): disk-based edits could land
      // on the wrong lines, so every finding here is reported, not fixed.
      skipped.addAll(skipAllFindings(diags, BulkFixSkipReason.unsavedBuffer));
      continue;
    }
    final result = await collectFileFixes(
      collection: collection,
      filePath: path,
      diagnostics: diags,
      onError: ctx.trace,
    );
    _mergeTexts(batch, result);
    candidates.addAll(result.candidates);
    skipped.addAll(result.skipped);
    // Yield between files so queued notifications are not starved.
    await Future<void>.delayed(Duration.zero);
  }
  return _collectResponse(ctx, (candidates, skipped), batch);
}

/// File-level skip for [uri], which has no analysis to collect from. Line 0
/// and the rule filter (or no rule) mark it as covering the whole file
/// rather than one finding. Null for a URI that is not a file URI.
BulkFixSkip? _unanalyzedSkip(LspHandlerContext ctx, String uri, String? rule) {
  final String path;
  try {
    path = p.normalize(lspUriToPath(uri));
  } on Object {
    // Not a file URI: nothing on disk could be fixed or named. Summary
    // scopes only hold file URIs, so this is a malformed request.
    ctx.trace('bulkFixCollect: not a file URI, ignored: $uri');
    return null;
  }
  return BulkFixSkip(
    ruleName: rule ?? '',
    filePath: path,
    line: 0,
    reason: BulkFixSkipReason.unresolved,
  );
}

/// Adds [result]'s base texts to [batch]. Two files whose fixes edit one
/// target can see it with different texts (a re-analysis between them);
/// that target is marked conflicting instead of keeping either text.
void _mergeTexts(_BatchTexts batch, BulkFixFileResult result) {
  for (final entry in result.texts.entries) {
    final known = batch.texts[entry.key];
    if (known != null && known != entry.value) {
      batch.conflicts.add(entry.key);
    }
    batch.texts.putIfAbsent(entry.key, () => entry.value);
  }
}

/// Plans the collected candidates (overlap -> skipped) and serializes them.
Map<String, Object?> _collectResponse(
  LspHandlerContext ctx,
  (List<BulkFixCandidate>, List<BulkFixSkip>) collected,
  _BatchTexts batch,
) {
  final plan = planBulkFixes(collected.$1);
  final all = [...collected.$2, ...plan.skipped];
  final out = <Map<String, Object?>>[];
  for (final c in plan.accepted) {
    final json = candidateToJson(c, (path) => _baseText(batch, path));
    if (json != null) {
      out.add(json);
    } else {
      // An edit into a file with no confirmed base text: not applicable.
      all.add(
        BulkFixSkip(
          ruleName: c.ruleName,
          filePath: c.filePath,
          line: c.line,
          reason: BulkFixSkipReason.unresolved,
        ),
      );
    }
  }
  ctx.log('bulkFixCollect: ${out.length} fix(es), ${all.length} skipped');
  return {
    'ready': true,
    'candidates': out,
    'skipped': all.map(skipToJson).toList(),
    'fileTexts': _fileTexts(batch.texts, out),
  };
}

/// File URI -> the exact text the edits into that file were positioned
/// against, for every file an accepted candidate edits.
///
/// Why the text and not a hash: the client snapshots files only after a
/// batch returns, so a save or checkout landing DURING collection was in its
/// snapshot and edits for the older text were applied. A 32-bit hash
/// computed by two hand-kept implementations (Dart and TypeScript) caught
/// that, but could collide and could drift apart; the text itself lets the
/// client compare exactly with no second implementation. Only edited files
/// are sent, which the client reads in full anyway.
///
/// The text is the analyzer's (see [BulkFixFileResult.texts]), not a fresh
/// disk read: a save between the analysis and this request made the disk
/// text match the client's snapshot while the edits still belonged to the
/// older analyzer text, so they were applied at shifted positions.
Map<String, String> _fileTexts(
  Map<String, String> texts,
  List<Map<String, Object?>> accepted,
) {
  // Matched by normalized path, the key the texts are stored under, so URI
  // spelling differences cannot drop an edited file (a file missing here
  // would be snapshotted unchecked by the client).
  final edited = <String>{
    for (final c in accepted)
      for (final e in c['edits']! as List)
        p.normalize(lspUriToPath((e as Map)['uri']! as String)),
  };
  return {
    for (final entry in texts.entries)
      if (edited.contains(entry.key))
        Uri.file(entry.key).toString(): entry.value,
  };
}

/// Base text of [path], or null when it is unknown or conflicting. No disk
/// fallback: a disk read is not what the analyzer positioned edits on.
String? _baseText(_BatchTexts batch, String path) {
  final key = p.normalize(path);
  if (batch.conflicts.contains(key)) return null;
  return batch.texts[key];
}
