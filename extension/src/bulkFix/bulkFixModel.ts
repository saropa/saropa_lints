/**
 * Pure logic of the "Fix All" flow: batching, the cross-batch overlap guard
 * and the outcome tally (per-rule grouping lives in bulkFixGrouping.ts). No
 * `vscode` import, so every decision about what is offered and what is
 * skipped is unit-testable.
 */

import type { BulkFixCandidate, BulkFixSkip, WireEdit, WirePosition } from './bulkFixTypes';

/**
 * Files per `saropa/bulkFixCollect` request. Small enough that a batch
 * returns in a few seconds (progress moves, cancel is honored promptly, and
 * the server's single message queue is not blocked for long); large enough
 * that a thousand-file workspace is not a thousand round trips.
 */
export const BULK_FIX_BATCH_SIZE = 10;

/**
 * Fix count above which the confirmation prompt warns that collection can
 * take minutes. Purely informational; collection itself is never capped.
 */
export const BULK_FIX_LARGE_SET = 2000;

/**
 * Most fixes one Refactor Preview receives. The preview builds a tree node
 * and a diff model per entry, and tens of thousands of entries make it slow
 * to open and to scroll. Above this, whole files beyond the limit are held
 * back, the user is told how many before the preview opens, and every
 * held-back fix is listed in the details report as `previewLimit`; a re-run
 * after applying picks them up. Never a silent truncation: a "Fix All" that
 * quietly left findings behind would be believed complete.
 */
export const BULK_FIX_PREVIEW_CAP = 5000;

/** Splits [items] into consecutive batches of at most [size]. */
export function toBatches<T>(items: readonly T[], size: number): T[][] {
  const batches: T[][] = [];
  // A non-positive size would loop forever; treat it as one batch per item.
  const step = Math.max(1, size);
  for (let i = 0; i < items.length; i += step) {
    batches.push(items.slice(i, i + step));
  }
  return batches;
}

/**
 * Canonical key for a file URI. VS Code sends `file:///d%3A/a.dart` and the
 * Dart server writes `file:///D:/a.dart` for the same Windows file; without
 * one spelling the overlap guard would treat them as two files.
 */
export function uriKey(uri: string): string {
  let decoded = uri;
  try {
    decoded = decodeURIComponent(uri);
  } catch {
    // Malformed escape: compare the raw string rather than fail the run.
  }
  return decoded.replace(/^file:\/\/\/([A-Za-z]):/, (_m, d: string) => `file:///${d.toLowerCase()}:`);
}

/** Negative when a < b, zero when equal, positive when a > b. */
function comparePos(a: WirePosition, b: WirePosition): number {
  return a.line !== b.line ? a.line - b.line : a.character - b.character;
}

/** True when [e] replaces nothing (a pure insertion). */
function isInsertion(e: WireEdit): boolean {
  return comparePos(e.range.start, e.range.end) === 0;
}

/**
 * True when [a] and [b] cannot both be applied. Same rule as the Dart
 * planner's `editsConflict`: shared characters conflict, and an insertion
 * touching another edit's range conflicts too (text order would be
 * ambiguous).
 */
export function wireEditsConflict(a: WireEdit, b: WireEdit): boolean {
  if (uriKey(a.uri) !== uriKey(b.uri)) return false;
  return sameFileEditsConflict(a, b);
}

/**
 * {@link wireEditsConflict} for two edits already known to be in one file.
 * Split out so the accumulator's per-file scan does not re-derive both URI
 * keys (a decode and a regex) on every pair of a large file.
 */
function sameFileEditsConflict(a: WireEdit, b: WireEdit): boolean {
  if (isInsertion(a) || isInsertion(b)) {
    return comparePos(a.range.start, b.range.end) <= 0 && comparePos(b.range.start, a.range.end) <= 0;
  }
  return comparePos(a.range.start, b.range.end) < 0 && comparePos(b.range.start, a.range.end) < 0;
}

/**
 * One string per distinct change (file, range, text): two edits make exactly
 * the same change when their keys are equal, so duplicates are found with a
 * Map lookup. The pairwise `sameEdit` scans this replaced were quadratic, which a run with thousands of fixes in one file (a rule
 * firing on every line of a generated file) turned into seconds of a frozen
 * extension host before the preview opened.
 */
export function editKey(e: WireEdit): string {
  const { start, end } = e.range;
  return `${uriKey(e.uri)}\u0000${start.line}:${start.character}-${end.line}:${end.character}\u0000${e.newText}`;
}

/**
 * Accumulates candidates across collect batches. The server already resolves
 * overlaps inside one batch; this guard covers the rare fix whose edits reach
 * into a file handled by another batch, and drops exact duplicates (two
 * fixes adding the same import) so the preview never applies one twice.
 */
export class BulkFixAccumulator {
  private readonly _accepted: BulkFixCandidate[] = [];
  private readonly _skipped: BulkFixSkip[] = [];
  /** Accepted edits per canonical file key (for the conflict scan). */
  private readonly _edits = new Map<string, WireEdit[]>();
  /** {@link editKey} of every accepted edit, so duplicates cost one lookup. */
  private readonly _editKeys = new Set<string>();

  /** Adds one batch's candidates and skips. */
  add(candidates: readonly BulkFixCandidate[], skipped: readonly BulkFixSkip[]): void {
    this._skipped.push(...skipped);
    for (const c of candidates) this._addCandidate(c);
  }

  /**
   * Accepts [c] or records it as an overlap skip.
   *
   * The candidate keeps ALL its edits, duplicates included. Stripping a
   * duplicate (an import two fixes both add) from every candidate but the
   * first made the later fixes depend on the first one: unchecking it in the
   * preview removed the import they need. Duplicates are now merged when the
   * preview is built (see `partitionSharedEdits`), into a shared entry that
   * stays applied while any dependent fix is kept.
   */
  private _addCandidate(c: BulkFixCandidate): void {
    const fresh: WireEdit[] = [];
    for (const edit of c.edits) {
      // Same change already registered: not a conflict, nothing new to track.
      if (this._editKeys.has(editKey(edit))) continue;
      const taken = this._edits.get(uriKey(edit.uri)) ?? [];
      // Every edit in `taken` shares this edit's file key, so ranges suffice.
      if (taken.some((t) => sameFileEditsConflict(t, edit))) {
        this._skipped.push({ rule: c.rule, uri: c.uri, line: c.line, reason: 'overlap' });
        return;
      }
      fresh.push(edit);
    }
    for (const edit of fresh) {
      const key = uriKey(edit.uri);
      // Push in place: copying the list per edit (the earlier spread) was
      // quadratic in the number of edits per file.
      let list = this._edits.get(key);
      if (!list) this._edits.set(key, (list = []));
      list.push(edit);
      this._editKeys.add(editKey(edit));
    }
    this._accepted.push(c);
  }

  get accepted(): readonly BulkFixCandidate[] {
    return this._accepted;
  }

  get skipped(): readonly BulkFixSkip[] {
    return this._skipped;
  }
}

/** Count of distinct files the accepted candidates edit. */
export function editedFileCount(candidates: readonly BulkFixCandidate[]): number {
  return new Set(candidates.flatMap((c) => c.edits.map((e) => uriKey(e.uri)))).size;
}

/** Skip counts per reason, for the result notification and report. */
export function skipCounts(skipped: readonly BulkFixSkip[]): Record<BulkFixSkip['reason'], number> {
  const counts = { overlap: 0, fixFailed: 0, unsavedBuffer: 0, unresolved: 0, changedDuringRun: 0, previewLimit: 0 };
  for (const s of skipped) counts[s.reason]++;
  return counts;
}
