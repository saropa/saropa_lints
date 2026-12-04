/// Chooses which bulk-fix candidates can be applied together.
///
/// Every candidate's edits are computed against the same disk content, so
/// two candidates whose ranges overlap cannot both be applied: the second
/// would rewrite text the first already changed. The planner keeps the
/// first candidate (in a stable file/offset order) and reports the rest as
/// [BulkFixSkipReason.overlap] so the user is told, not left guessing why a
/// finding survived the run. A re-run after applying picks them up against
/// the updated file.
library;

import 'bulk_fix_models.dart';

/// Splits [candidates] into a non-conflicting accepted set and overlap
/// skips. [seed] holds edits already accepted elsewhere (an earlier batch)
/// that new candidates must not collide with.
BulkFixPlan planBulkFixes(
  List<BulkFixCandidate> candidates, {
  List<BulkFixEdit> seed = const [],
}) {
  // Stable order: by file, then by first-edit offset. Without it, which of
  // two overlapping fixes wins would depend on diagnostic order and change
  // between runs.
  final ordered = [...candidates]..sort(_compareCandidates);
  // Accepted edits per file, so the overlap check only scans one file.
  final taken = <String, List<BulkFixEdit>>{};
  for (final edit in seed) {
    (taken[edit.filePath] ??= []).add(edit);
  }
  final accepted = <BulkFixCandidate>[];
  final skipped = <BulkFixSkip>[];
  for (final candidate in ordered) {
    final kept = _nonDuplicateEdits(candidate, taken);
    // Null = at least one edit conflicts with an accepted edit.
    if (kept == null) {
      skipped.add(_overlapSkip(candidate));
      continue;
    }
    for (final edit in kept) {
      (taken[edit.filePath] ??= []).add(edit);
    }
    // The candidate keeps its FULL edit list, shared edits included. Earlier
    // the shared edit (typically an added import) was stripped from every
    // candidate but the first, so in the VS Code preview unchecking that
    // first fix also removed the import the other fixes depend on. Shared
    // edits are now deduplicated where they are applied (applyBulkFixEdits,
    // and the extension's preview), so every dependent stays self-contained.
    accepted.add(candidate);
  }
  return BulkFixPlan(accepted: accepted, skipped: skipped);
}

/// The candidate's edits minus exact duplicates of accepted edits (only these
/// need registering as newly taken), or null when any edit conflicts with an
/// accepted one.
List<BulkFixEdit>? _nonDuplicateEdits(
  BulkFixCandidate candidate,
  Map<String, List<BulkFixEdit>> taken,
) {
  final kept = <BulkFixEdit>[];
  for (final edit in candidate.edits) {
    final existing = taken[edit.filePath] ?? const <BulkFixEdit>[];
    // Identical change already scheduled: drop it rather than apply twice.
    if (existing.any(edit.sameChangeAs)) continue;
    if (existing.any((e) => editsConflict(e, edit))) return null;
    kept.add(edit);
  }
  return kept;
}

/// True when [a] and [b] cannot both be applied to the same content.
///
/// Two non-empty ranges conflict when they share any character. Insertions
/// (zero length) are stricter: an insertion at the start, end, or inside
/// another edit's range also conflicts, because the final text order would
/// depend on which edit the editor applies first.
bool editsConflict(BulkFixEdit a, BulkFixEdit b) {
  if (a.filePath != b.filePath) return false;
  final anyInsertion = a.length == 0 || b.length == 0;
  if (anyInsertion) return a.offset <= b.end && b.offset <= a.end;
  return a.offset < b.end && b.offset < a.end;
}

/// Orders candidates by file then by their earliest edit offset.
int _compareCandidates(BulkFixCandidate a, BulkFixCandidate b) {
  final byFile = a.filePath.compareTo(b.filePath);
  if (byFile != 0) return byFile;
  return _firstOffset(a).compareTo(_firstOffset(b));
}

/// Earliest edit offset of [c]; candidates without edits sort first.
int _firstOffset(BulkFixCandidate c) {
  if (c.edits.isEmpty) return -1;
  return c.edits.map((e) => e.offset).reduce((x, y) => x < y ? x : y);
}

/// Overlap skip record for [c].
BulkFixSkip _overlapSkip(BulkFixCandidate c) => BulkFixSkip(
  ruleName: c.ruleName,
  filePath: c.filePath,
  line: c.line,
  reason: BulkFixSkipReason.overlap,
);

/// Applies [edits] (all for one file, non-conflicting) to [content].
///
/// Applied from the highest offset down so earlier offsets stay valid
/// while later text is rewritten — the same order the analyzer uses for a
/// SourceFileEdit. Exact duplicates are applied once: accepted candidates
/// each carry their shared edits (two fixes adding the same import), so the
/// combined list holds that edit once per candidate.
String applyBulkFixEdits(String content, List<BulkFixEdit> edits) {
  // Keyed by the same fields as [BulkFixEdit.sameChangeAs] (a record has
  // value equality and hashing). The earlier pairwise `unique.any` scan was
  // quadratic, so a file with thousands of fixes stalled the CLI write.
  final seen = <(String, int, int, String)>{};
  final unique = <BulkFixEdit>[];
  for (final edit in edits) {
    // Same change already queued: applying it again would insert it twice.
    final key = (edit.filePath, edit.offset, edit.length, edit.replacement);
    if (!seen.add(key)) continue;
    unique.add(edit);
  }
  final sorted = unique..sort((a, b) => b.offset.compareTo(a.offset));
  var result = content;
  for (final edit in sorted) {
    // Clamp defensively: a fix computed against a since-changed file must
    // not throw a RangeError halfway through writing a project.
    final start = edit.offset.clamp(0, result.length);
    final end = edit.end.clamp(start, result.length);
    result = result.replaceRange(start, end, edit.replacement);
  }
  return result;
}
