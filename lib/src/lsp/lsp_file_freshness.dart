/// Keeps the language server's cached diagnostics in step with the disk.
///
/// A file changed on disk without a didSave (git checkout, another tool)
/// has cached diagnostics at stale offsets, and fixes computed from them
/// land on the wrong text. Before codeAction or Fix All uses a cached entry,
/// its file's mtime is compared with the stamp the entry was computed from,
/// and a mismatch triggers a re-analysis.
///
/// Extracted from `bin/lsp_server.dart` (single-file behavior unchanged);
/// the whole-workspace form now reads mtimes in bounded parallel batches and
/// can be canceled (see [LspFileFreshness.refreshAll]).
library;

import '../bulk_fix/analysis_stamp.dart';
import 'lsp_analysis_ledger.dart';

/// What [LspFileFreshness] needs from the server, as callbacks so the
/// server's global state stays in `bin/lsp_server.dart`.
class LspFreshnessHooks {
  /// Bundles the server operations the freshness checks call.
  const LspFreshnessHooks({
    required this.isReady,
    required this.uriToPath,
    required this.analyze,
    required this.forgetIfDeleted,
  });

  /// False while the analyzer warms up: nothing can be re-analyzed then.
  final bool Function() isReady;

  /// File path of a URI; throws for a URI that is not a file URI.
  final String Function(String uri) uriToPath;

  /// Re-analyzes the file (replaces, fails or forgets its ledger entry).
  final Future<void> Function(String uri) analyze;

  /// Forgets the file and clears its squiggles when it no longer exists.
  final Future<void> Function(String uri) forgetIfDeleted;
}

/// Staleness checks over a [LspAnalysisLedger].
class LspFileFreshness<D> {
  /// Checks [ledger] entries through [hooks].
  LspFileFreshness(this._ledger, this._hooks);

  final LspAnalysisLedger<D> _ledger;
  final LspFreshnessHooks _hooks;

  /// Re-analyzes [uri] when its cached diagnostics are older than the file
  /// on disk (or missing, unless [analyzeMissing] is false).
  ///
  /// The old entry never survives a refresh: the analysis replaces it on
  /// success, swaps it for a failure marker on an analyzer error, and
  /// forgets it when the file is outside the roots. So diagnostics at
  /// offsets that no longer match the file are never used.
  Future<void> refreshIfStale(String uri, {bool analyzeMissing = true}) async {
    final path = _pathToCheck(uri, analyzeMissing: analyzeMissing);
    if (path == null) return;
    await _refreshWithStamp(uri, await readFileStamp(path));
  }

  /// [refreshIfStale] for every URI in [uris]; false when [isCanceled]
  /// stopped it early (entries already refreshed stay refreshed).
  ///
  /// Why batched: the whole-workspace Fix All summary checks every cached
  /// file, and reading 5,000 mtimes one at a time took 0.5-1.1 s on a warm
  /// Windows cache before any analysis began. The mtimes are read
  /// [fileStampBatchWidth] at a time first; re-analysis stays sequential
  /// (one shared analyzer). A file changed after its mtime was read is
  /// still caught: Fix All collect runs [refreshIfStale] again per file
  /// right before it computes fixes.
  Future<bool> refreshAll(
    List<String> uris, {
    bool Function()? isCanceled,
  }) async {
    final checks = <(String, String)>[];
    for (final uri in uris) {
      final path = _pathToCheck(uri);
      if (path != null) checks.add((uri, path));
    }
    final stamps = await readFileStamps([
      for (final c in checks) c.$2,
    ], isCanceled: isCanceled);
    if (stamps == null) return false;
    for (var i = 0; i < checks.length; i++) {
      // Checked per file: each re-analysis can take seconds.
      if (isCanceled?.call() ?? false) return false;
      await _refreshWithStamp(checks[i].$1, stamps[i]);
    }
    return true;
  }

  /// Path whose mtime decides [uri]'s freshness, or null when nothing is to
  /// be checked: analyzer not ready, a missing entry the caller does not
  /// want analyzed, or not a file URI (nothing on disk to compare).
  String? _pathToCheck(String uri, {bool analyzeMissing = true}) {
    // Warm-up: every caller already returns early without an analyzer, so
    // the entry is left as is.
    if (!_hooks.isReady()) return null;
    // Failed files count as missing: the marker exists so they are retried.
    if (!_ledger.has(uri) && !analyzeMissing) return null;
    try {
      return _hooks.uriToPath(uri);
    } on Object {
      return null;
    }
  }

  /// Applies the freshness rule to [uri] whose disk mtime is [current].
  Future<void> _refreshWithStamp(String uri, DateTime? current) async {
    // Re-checked: an earlier re-analysis in a batch may have taken seconds,
    // during which the analyzer can be rebuilt.
    if (!_hooks.isReady()) return;
    if (current == null) {
      // Deleted (or renamed away) without a didClose, e.g. by git or a
      // terminal: forget it so it leaves the summary and Problems panel.
      // Present but unreadable: left alone; the collector reports it.
      await _hooks.forgetIfDeleted(uri);
      return;
    }
    // A missing stamp is never current (see isAnalysisCurrent).
    if (_ledger.isCurrent(uri, current)) return;
    await _hooks.analyze(uri);
  }
}
