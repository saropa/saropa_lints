/// Computes bulk-fix candidates for one file's findings.
///
/// Shared by the language server's `saropa/bulkFixCollect` request and the
/// `fix` CLI so both pick the same fix per finding and skip the same
/// findings for the same reasons.
library;

import 'package:analyzer/dart/analysis/analysis_context_collection.dart'
    show AnalysisContextCollection;
import 'package:analyzer/dart/analysis/results.dart'
    show FileResult, ResolvedLibraryResult, ResolvedUnitResult;
import 'package:path/path.dart' as p;

import '../scan/scan_diagnostic.dart';
import 'bulk_fix_models.dart';
import 'fix_generator_runner.dart';

/// Candidates and skips for one file.
class BulkFixFileResult {
  /// Creates a result from its parts.
  const BulkFixFileResult({
    required this.candidates,
    required this.skipped,
    this.texts = const {},
  });

  /// One candidate per fixable finding whose fix produced edits.
  final List<BulkFixCandidate> candidates;

  /// Fixable findings that yielded no candidate, with the reason.
  final List<BulkFixSkip> skipped;

  /// Normalized path -> the analyzer's text of each file the [candidates]
  /// edit, read from the same session the fixes were computed in. Edit
  /// offsets belong to THIS text; a fresh disk read can differ (a save
  /// between analysis and collection) and would mislabel where they land.
  /// A file missing here has no known base text.
  final Map<String, String> texts;
}

/// Keeps only [diagnostics] whose rule has a quick fix and, when
/// [ruleFilter] is set, that belong to that rule. Findings without a fix
/// are not "skipped" — they were never candidates — so callers count them
/// separately.
List<ScanDiagnostic> fixableDiagnostics(
  Iterable<ScanDiagnostic> diagnostics, {
  String? ruleFilter,
}) {
  return diagnostics
      .where((d) => ruleFilter == null || d.ruleName == ruleFilter)
      .where((d) => ruleHasFix(d.ruleName))
      .toList();
}

/// Resolves [filePath] in [collection] and computes the first working fix
/// for each of [diagnostics] (all assumed fixable and in that file).
///
/// A file that cannot be resolved yields an [BulkFixSkipReason.unresolved]
/// skip per finding instead of an exception, so one bad file does not stop
/// a workspace run.
Future<BulkFixFileResult> collectFileFixes({
  required AnalysisContextCollection collection,
  required String filePath,
  required List<ScanDiagnostic> diagnostics,
  void Function(String message)? onError,
}) async {
  final absPath = p.normalize(p.absolute(filePath));
  final resolved = await _resolve(collection, absPath, onError);
  if (resolved == null) {
    return BulkFixFileResult(
      candidates: const [],
      skipped: _skipAll(diagnostics, BulkFixSkipReason.unresolved),
    );
  }
  final candidates = <BulkFixCandidate>[];
  final skipped = <BulkFixSkip>[];
  for (final diag in diagnostics) {
    final candidate = await firstFixCandidate(
      diag,
      resolved.$1,
      resolved.$2,
      onError: onError,
    );
    if (candidate != null) {
      candidates.add(candidate);
    } else {
      skipped.add(_skip(diag, BulkFixSkipReason.fixFailed));
    }
  }
  return BulkFixFileResult(
    candidates: candidates,
    skipped: skipped,
    texts: _editedTexts(resolved.$1, candidates, onError),
  );
}

/// The analyzer's text of every file [candidates] edit: the resolved unit's
/// own content, and for cross-file targets the content the same session
/// holds (what the change builder positioned those edits on).
///
/// A target the session cannot return (session invalidated by a concurrent
/// re-analysis, file gone) is left out, so its edits have no base text and
/// the caller skips them rather than position them on a guess.
Map<String, String> _editedTexts(
  ResolvedUnitResult unit,
  List<BulkFixCandidate> candidates,
  void Function(String message)? onError,
) {
  final texts = <String, String>{p.normalize(unit.path): unit.content};
  for (final c in candidates) {
    for (final e in c.edits) {
      if (texts.containsKey(e.filePath)) continue;
      try {
        final file = unit.session.getFile(e.filePath);
        if (file is FileResult) texts[e.filePath] = file.content;
      } on Object catch (err) {
        // InconsistentAnalysisException when the session went stale: the
        // edits were computed on content that can no longer be confirmed.
        onError?.call('no analyzer text for ${e.filePath}: $err');
      }
    }
  }
  return texts;
}

/// Resolved unit and library for [absPath], or null when the analyzer
/// cannot resolve it (outside the analysis roots, excluded, or broken).
Future<(ResolvedUnitResult, ResolvedLibraryResult)?> _resolve(
  AnalysisContextCollection collection,
  String absPath,
  void Function(String message)? onError,
) async {
  try {
    final session = collection.contextFor(absPath).currentSession;
    final unit = await session.getResolvedUnit(absPath);
    if (unit is! ResolvedUnitResult) return null;
    final library = await session.getResolvedLibrary(absPath);
    if (library is! ResolvedLibraryResult) return null;
    return (unit, library);
  } on Object catch (e) {
    // StateError = outside analysis roots; anything else = analyzer failure.
    onError?.call('cannot resolve $absPath: $e');
    return null;
  }
}

/// A skip of [reason] for every finding in [diagnostics].
List<BulkFixSkip> _skipAll(
  List<ScanDiagnostic> diagnostics,
  BulkFixSkipReason reason,
) => [for (final d in diagnostics) _skip(d, reason)];

/// Skip record for one finding.
BulkFixSkip _skip(ScanDiagnostic d, BulkFixSkipReason reason) => BulkFixSkip(
  ruleName: d.ruleName,
  filePath: p.normalize(d.filePath),
  line: d.line,
  reason: reason,
);

/// Skip records marking every finding of [diagnostics] as [reason]; public
/// so the language server can report unsaved files without resolving them.
List<BulkFixSkip> skipAllFindings(
  List<ScanDiagnostic> diagnostics,
  BulkFixSkipReason reason,
) => _skipAll(diagnostics, reason);
