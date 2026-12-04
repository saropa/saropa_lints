/// The server state the extracted code-action and Fix All handlers read.
///
/// `bin/lsp_server.dart` keeps its globals (the analyzer collection is
/// rebuilt and swapped at runtime); the handlers get them through this one
/// object instead of through long parameter lists, and read the collection
/// through a getter so they always see the current one.
library;

import 'package:analyzer/dart/analysis/analysis_context_collection.dart'
    show AnalysisContextCollection;

import '../scan/scan_diagnostic.dart';
import 'lsp_analysis_ledger.dart';
import 'lsp_file_freshness.dart';
import 'lsp_unsaved_buffers.dart';

/// Shared state and logging for the LSP request handlers.
class LspHandlerContext {
  /// Bundles the server state the handlers need.
  const LspHandlerContext({
    required this.collection,
    required this.collectionBuilding,
    required this.ledger,
    required this.freshness,
    required this.buffers,
    required this.log,
    required this.trace,
    required this.inWorkspaceScope,
  });

  /// Current analyzer collection; null while warming up or after a failure.
  final AnalysisContextCollection? Function() collection;

  /// True while the collection is being built.
  final bool Function() collectionBuilding;

  /// Cached diagnostics, stamps and failure markers.
  final LspAnalysisLedger<ScanDiagnostic> ledger;

  /// Staleness checks over [ledger].
  final LspFileFreshness<ScanDiagnostic> freshness;

  /// Unsaved editor buffers (edits are positioned against disk text).
  final LspUnsavedBuffers buffers;

  /// Always-on log line (stderr, shown in the Output channel).
  final void Function(String message) log;

  /// Verbose log line, shown only with tracing on.
  final void Function(String message) trace;

  /// True when the file URI is one the workspace scan covers (see
  /// lsp_workspace_scope.dart). A workspace-wide Fix All is limited to these
  /// so a generated or out-of-scope file that was only opened is not edited.
  final bool Function(String uri) inWorkspaceScope;
}

/// File path of [uri] (percent-decoded, platform separators). Throws for a
/// URI that is not a file URI, as the server's own conversion does.
String lspUriToPath(String uri) => Uri.parse(uri).toFilePath();
