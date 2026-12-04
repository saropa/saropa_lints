/// `textDocument/codeAction`: the rules' real fixes first, then "Ignore
/// `<rule>` for this line" / "Ignore `<rule>` for this file" for every finding
/// overlapping the requested range.
///
/// Extracted from `bin/lsp_server.dart`, behavior unchanged.
library;

import 'package:path/path.dart' as p;

import '../scan/scan_diagnostic.dart';
import 'ignore_code_actions.dart'
    show
        IgnoreEditPlanner,
        IgnoreInsertion,
        ignoreFileActionTitle,
        ignoreLineActionTitle;
import 'lsp_diagnostic_json.dart';
import 'lsp_fix_actions.dart';
import 'lsp_handler_context.dart';

/// Code actions for the `textDocument/codeAction` request [params].
///
/// Returns nothing while the buffer has unsaved edits: every edit here is
/// positioned against the file on disk, so on a modified buffer it could
/// land on the wrong lines.
Future<List<Map<String, dynamic>>> lspCodeActions(
  LspHandlerContext ctx,
  String fileUri,
  Map<String, dynamic> params,
) async {
  final filePath = lspUriToPath(fileUri);
  // The range the editor is asking about (cursor position or selection).
  final range = params['range'] as Map<String, dynamic>?;
  if (range == null) return [];

  // A file changed on disk without a didSave (git checkout, another tool)
  // has cached diagnostics at stale offsets; re-analyze first. Missing
  // entries are not analyzed here: codeAction fires on every cursor move,
  // and a file the server never analyzed has nothing to offer yet.
  await ctx.freshness.refreshIfStale(fileUri, analyzeMissing: false);

  // Normalized key: the cache may have been filled by the workspace scan
  // under another URI spelling.
  final cached = ctx.ledger.diagnosticsFor(fileUri);
  if (cached == null || cached.isEmpty) return [];
  if (ctx.collection() == null) return [];

  final overlapping = _overlappingDiagnostics(cached, range);
  if (overlapping.isEmpty) return [];

  // Disk content doubles as the unsaved-buffer check and the base text the
  // ignore edits are computed from. Null = unreadable or buffer unsaved.
  final diskContent = await ctx.buffers.readIfSaved(
    fileUri,
    filePath,
    ctx.trace,
  );
  if (diskContent == null) return [];

  // Real fixes first, ignore actions last: VS Code keeps the server's order
  // within one provider, so suppression never outranks an actual fix.
  final actions = [
    ...await lspFixActions(ctx, filePath, overlapping),
    ..._ignoreActions(fileUri, diskContent, overlapping),
  ];
  ctx.log(
    'codeAction: ${actions.length} action(s) for ${p.basename(filePath)}',
  );
  return actions;
}

/// Cached diagnostics whose lines overlap the LSP [range] (0-based lines).
List<ScanDiagnostic> _overlappingDiagnostics(
  List<ScanDiagnostic> cached,
  Map<String, dynamic> range,
) {
  final startLine = _rangeField(range, 'start', 'line');
  final endLine = _rangeField(range, 'end', 'line');
  // ScanDiagnostic uses 1-based lines; the LSP range is 0-based.
  return cached
      .where((d) => d.endLine - 1 >= startLine && d.line - 1 <= endLine)
      .toList();
}

/// Nested integer field of an LSP range, e.g. `range.start.line`; 0 when
/// the structure is unexpected.
int _rangeField(Map<String, dynamic> range, String pos, String field) {
  final position = range[pos] as Map<String, dynamic>?;
  return position?[field] as int? ?? 0;
}

/// "Ignore `<rule>` for this line" (one per rule and line) and "Ignore `<rule>`
/// for this file" (one per rule) for [overlapping]. Never `isPreferred`:
/// suppressing a finding is a deliberate choice, never the default fix.
List<Map<String, dynamic>> _ignoreActions(
  String fileUri,
  String content,
  List<ScanDiagnostic> overlapping,
) {
  final planner = IgnoreEditPlanner(content);
  final lineActions = <String, Map<String, dynamic>>{};
  final fileActions = <String, Map<String, dynamic>>{};
  for (final diag in overlapping) {
    final rule = diag.ruleName;
    // Keyed so two findings of one rule on one line yield one action.
    lineActions.putIfAbsent('$rule:${diag.line}', () {
      final edit = planner.lineIgnore(rule, diag.line - 1);
      return _ignoreAction(fileUri, (ignoreLineActionTitle(rule), diag), edit);
    });
    fileActions.putIfAbsent(rule, () {
      final edit = planner.fileIgnore(rule);
      return _ignoreAction(fileUri, (ignoreFileActionTitle(rule), diag), edit);
    });
  }
  // putIfAbsent stores the empty map for "no safe edit"; drop those.
  return [
    ...lineActions.values,
    ...fileActions.values,
  ].where((a) => a.isNotEmpty).toList();
}

/// One quickfix CodeAction titled [label].$1 for finding [label].$2 that
/// inserts [edit]; an empty map when [edit] is null (no safe placement,
/// e.g. the line starts inside a string literal).
Map<String, dynamic> _ignoreAction(
  String fileUri,
  (String, ScanDiagnostic) label,
  IgnoreInsertion? edit,
) {
  if (edit == null) return const {};
  final position = {'line': edit.line, 'character': edit.character};
  return {
    'title': label.$1,
    'kind': 'quickfix',
    'diagnostics': [scanDiagnosticToLsp(label.$2)],
    'edit': {
      'documentChanges': [
        {
          // The client's own URI, so the edit targets the open document.
          'textDocument': {'uri': fileUri, 'version': null},
          'edits': [
            {
              'range': {'start': position, 'end': position},
              'newText': edit.text,
            },
          ],
        },
      ],
    },
  };
}
