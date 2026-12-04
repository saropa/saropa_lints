/// Data types shared by every bulk quick-fix producer and consumer.
///
/// One model serves three callers: the language server's
/// `saropa/bulkFixCollect` request (VS Code Refactor Preview), the
/// `dart run saropa_lints fix` CLI, and the unit tests of the overlap
/// planner. Keeping them engine-neutral (plain offsets, absolute paths, a
/// `source` tag) is what lets native `dart fix` candidates join the same
/// pipeline later without a second set of types.
library;

/// Tag for candidates produced by saropa_lints rule fix generators. The
/// field exists so a future native `dart fix` producer can mark its own
/// candidates (`dart`) and the preview can group the two apart.
const String bulkFixSourceSaropa = 'saropa_lints';

/// Why a fixable finding did not make it into the applied set. Each value
/// is reported back to the user, so a bulk run never drops a finding
/// silently.
enum BulkFixSkipReason {
  /// Its edits overlap an edit of a fix already accepted earlier in the
  /// run. Applying both would corrupt the file, so the later one waits for
  /// the next run (after the first is applied, the finding is re-analyzed).
  overlap,

  /// Every fix generator for the rule threw or produced no edit at this
  /// location (the fix declined the shape of code it found).
  fixFailed,

  /// The file has unsaved editor changes. Edits are computed from disk, so
  /// their positions would land on the wrong text.
  unsavedBuffer,

  /// The file could not be read or resolved by the analyzer.
  unresolved,
}

/// One text replacement: [length] characters at [offset] in [filePath]
/// become [replacement]. Offsets are UTF-16 code units, the unit the
/// analyzer's SourceEdit uses.
class BulkFixEdit {
  /// Creates an edit; [filePath] is absolute and normalized.
  const BulkFixEdit({
    required this.filePath,
    required this.offset,
    required this.length,
    required this.replacement,
  });

  /// Absolute path of the file the edit changes.
  final String filePath;

  /// Start offset in the file's current disk content.
  final int offset;

  /// Number of characters replaced; zero for a pure insertion.
  final int length;

  /// Text that replaces the range.
  final String replacement;

  /// Exclusive end offset of the replaced range.
  int get end => offset + length;

  /// True when [other] would make exactly the same change. Two fixes that
  /// both add the same import produce identical edits; applying it once is
  /// correct, so the planner does not report an overlap and the appliers
  /// write it once.
  bool sameChangeAs(BulkFixEdit other) =>
      filePath == other.filePath &&
      offset == other.offset &&
      length == other.length &&
      replacement == other.replacement;
}

/// The one fix chosen for one finding: the first fix generator of the rule
/// that produced edits. [alternativeCount] reports how many generators the
/// rule has, so the UI can say "first of N fixes was used".
class BulkFixCandidate {
  /// Creates a candidate for the finding of [ruleName] at [line]:[column].
  const BulkFixCandidate({
    required this.ruleName,
    required this.filePath,
    required this.line,
    required this.column,
    required this.title,
    required this.alternativeCount,
    required this.edits,
    this.source = bulkFixSourceSaropa,
  });

  /// Rule whose finding this fixes.
  final String ruleName;

  /// File holding the finding (edits may touch other files too).
  final String filePath;

  /// 1-based line of the finding.
  final int line;

  /// 1-based column of the finding.
  final int column;

  /// Human-readable fix title from the fix producer.
  final String title;

  /// Number of fix generators the rule offers; above 1 means only the first
  /// working one was used.
  final int alternativeCount;

  /// Edits that make up the fix.
  final List<BulkFixEdit> edits;

  /// Producer that made the candidate ([bulkFixSourceSaropa] today).
  final String source;

  /// Copy with [edits] replaced. The planner no longer strips shared edits
  /// (each candidate keeps its full list so dependents stay self-contained);
  /// kept for callers that narrow a candidate's edits.
  BulkFixCandidate withEdits(List<BulkFixEdit> newEdits) => BulkFixCandidate(
    ruleName: ruleName,
    filePath: filePath,
    line: line,
    column: column,
    title: title,
    alternativeCount: alternativeCount,
    edits: newEdits,
    source: source,
  );
}

/// A fixable finding that was not applied, and why.
class BulkFixSkip {
  /// Creates a skip record for the finding of [ruleName] at [line].
  const BulkFixSkip({
    required this.ruleName,
    required this.filePath,
    required this.line,
    required this.reason,
  });

  /// Rule whose finding was skipped; empty for a whole-file skip made
  /// without a rule filter.
  final String ruleName;

  /// File holding the finding.
  final String filePath;

  /// 1-based line of the finding; 0 when the skip covers the whole file (no
  /// analysis of it existed at collect time, so its findings are unknown).
  final int line;

  /// Why it was skipped.
  final BulkFixSkipReason reason;
}

/// Outcome of planning a set of candidates: what will be applied and what
/// was set aside.
class BulkFixPlan {
  /// Creates a plan from its two halves.
  const BulkFixPlan({required this.accepted, required this.skipped});

  /// Candidates whose edits do not conflict; safe to apply together.
  final List<BulkFixCandidate> accepted;

  /// Candidates set aside (overlap) plus any skips passed through.
  final List<BulkFixSkip> skipped;
}
