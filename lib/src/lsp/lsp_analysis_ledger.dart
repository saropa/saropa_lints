/// Per-file analysis bookkeeping of the standalone language server: the
/// cached diagnostics, the disk mtime each was computed from, and the files
/// whose latest analysis failed.
///
/// Kept out of `bin/lsp_server.dart` so the rules below are unit-tested
/// without spawning the server:
///
/// * A failed analysis drops the earlier diagnostics (their offsets belong
///   to a file that changed) but records the file as failed. Dropping it
///   without that marker made a workspace Fix All omit the file silently:
///   the summary only walked cached files, so its fixes were never counted
///   or retried and nothing said so.
/// * A deleted file is forgotten completely, so it neither appears in a Fix
///   All summary nor keeps a retry marker.
///
/// Every key goes through [lspDocumentKey]: the workspace scan and the
/// client spell the same Windows file differently.
library;

import '../bulk_fix/analysis_stamp.dart';
import 'lsp_document_key.dart';

/// Diagnostics of type [D] per file, with freshness stamps and failures.
class LspAnalysisLedger<D> {
  final _diagnostics = <String, List<D>>{};
  final _stamps = <String, DateTime>{};

  /// Normalized key -> URI spelling to retry the analysis with.
  final _failed = <String, String>{};

  /// Cached diagnostics of [uri], or null when it has none.
  List<D>? diagnosticsFor(String uri) => _diagnostics[lspDocumentKey(uri)];

  /// True when [uri] has cached diagnostics (possibly an empty list).
  bool has(String uri) => _diagnostics.containsKey(lspDocumentKey(uri));

  /// Normalized keys of every file with cached diagnostics. Each key is a
  /// valid file URI, so it can be passed back into any method here.
  Iterable<String> get keys => _diagnostics.keys;

  /// How many files have cached diagnostics.
  int get length => _diagnostics.length;

  /// Stores a successful analysis. A null [stamp] (mtime unreadable) is
  /// stored as "no stamp", which the freshness check treats as stale.
  void recordSuccess(String uri, List<D> diagnostics, DateTime? stamp) {
    final key = lspDocumentKey(uri);
    _diagnostics[key] = diagnostics;
    if (stamp != null) {
      _stamps[key] = stamp;
    } else {
      _stamps.remove(key);
    }
    // A success clears the retry marker: the file is fully known again.
    _failed.remove(key);
  }

  /// Records a failed analysis: drops the stale diagnostics and stamp (fixes
  /// at their offsets would land on the wrong text) and keeps a retry marker
  /// so the file is retried and reported instead of vanishing from Fix All.
  void recordFailure(String uri) {
    final key = lspDocumentKey(uri);
    _diagnostics.remove(key);
    _stamps.remove(key);
    _failed[key] = uri;
  }

  /// Forgets [uri] entirely (deleted, renamed away, or outside the analysis
  /// roots): no diagnostics, no stamp, no retry marker.
  void forget(String uri) {
    final key = lspDocumentKey(uri);
    _diagnostics.remove(key);
    _stamps.remove(key);
    _failed.remove(key);
  }

  /// True when [uri] has cached diagnostics computed from the disk content
  /// whose mtime is [current]. A missing stamp is never current.
  bool isCurrent(String uri, DateTime current) {
    final key = lspDocumentKey(uri);
    return _diagnostics.containsKey(key) &&
        isAnalysisCurrent(stamp: _stamps[key], current: current);
  }

  /// True when the latest analysis of [uri] failed.
  bool isFailed(String uri) => _failed.containsKey(lspDocumentKey(uri));

  /// How many files currently carry a failure marker.
  int get failedCount => _failed.length;

  /// Every file a workspace-wide Fix All must look at: each cached file and
  /// each file whose analysis failed (so it is retried, not skipped).
  List<String> workspaceUris() => [..._diagnostics.keys, ..._failed.values];
}
