/**
 * Pure logic of the "Fix All" flow: batching, the cross-batch overlap guard,
 * per-rule grouping and the outcome tally. No `vscode` import, so every
 * decision about what is offered and what is skipped is unit-testable.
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
 * take minutes. Purely informational; the run is never capped, because a
 * silently truncated "Fix All" would leave findings the user believes fixed.
 */
export const BULK_FIX_LARGE_SET = 2000;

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
  if (isInsertion(a) || isInsertion(b)) {
    return comparePos(a.range.start, b.range.end) <= 0 && comparePos(b.range.start, a.range.end) <= 0;
  }
  return comparePos(a.range.start, b.range.end) < 0 && comparePos(b.range.start, a.range.end) < 0;
}

/** True when [a] and [b] make exactly the same change. */
function sameEdit(a: WireEdit, b: WireEdit): boolean {
  return (
    uriKey(a.uri) === uriKey(b.uri) &&
    comparePos(a.range.start, b.range.start) === 0 &&
    comparePos(a.range.end, b.range.end) === 0 &&
    a.newText === b.newText
  );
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
  /** Accepted edits per canonical file key. */
  private readonly _edits = new Map<string, WireEdit[]>();

  /** Adds one batch's candidates and skips. */
  add(candidates: readonly BulkFixCandidate[], skipped: readonly BulkFixSkip[]): void {
    this._skipped.push(...skipped);
    for (const c of candidates) this._addCandidate(c);
  }

  /** Accepts [c] (minus duplicate edits) or records it as an overlap skip. */
  private _addCandidate(c: BulkFixCandidate): void {
    const kept: WireEdit[] = [];
    for (const edit of c.edits) {
      const taken = this._edits.get(uriKey(edit.uri)) ?? [];
      if (taken.some((t) => sameEdit(t, edit))) continue;
      if (taken.some((t) => wireEditsConflict(t, edit))) {
        this._skipped.push({ rule: c.rule, uri: c.uri, line: c.line, reason: 'overlap' });
        return;
      }
      kept.push(edit);
    }
    for (const edit of kept) {
      const key = uriKey(edit.uri);
      this._edits.set(key, [...(this._edits.get(key) ?? []), edit]);
    }
    this._accepted.push({ ...c, edits: kept });
  }

  get accepted(): readonly BulkFixCandidate[] {
    return this._accepted;
  }

  get skipped(): readonly BulkFixSkip[] {
    return this._skipped;
  }
}

/** Accepted candidates of one rule, for the preview and the report. */
export interface RuleGroup {
  readonly rule: string;
  readonly source: string;
  readonly candidates: readonly BulkFixCandidate[];
  /** Largest alternative count seen; above 1 means "first fix used". */
  readonly alternatives: number;
}

/** Groups [candidates] by source and rule, sorted by rule name. */
export function groupByRule(candidates: readonly BulkFixCandidate[]): RuleGroup[] {
  const groups = new Map<string, BulkFixCandidate[]>();
  for (const c of candidates) {
    // Source in the key so a future native fix of a same-named rule stays apart.
    const key = `${c.source}\u0000${c.rule}`;
    groups.set(key, [...(groups.get(key) ?? []), c]);
  }
  return [...groups.values()]
    .map((list) => ({
      rule: list[0].rule,
      source: list[0].source,
      candidates: list,
      alternatives: Math.max(...list.map((c) => c.alternatives)),
    }))
    .sort((a, b) => a.rule.localeCompare(b.rule));
}

/** Count of distinct files the accepted candidates edit. */
export function editedFileCount(candidates: readonly BulkFixCandidate[]): number {
  return new Set(candidates.flatMap((c) => c.edits.map((e) => uriKey(e.uri)))).size;
}

/** Skip counts per reason, for the result notification and report. */
export function skipCounts(skipped: readonly BulkFixSkip[]): Record<BulkFixSkip['reason'], number> {
  const counts = { overlap: 0, fixFailed: 0, unsavedBuffer: 0, unresolved: 0 };
  for (const s of skipped) counts[s.reason]++;
  return counts;
}

/** Number of rules in a summary's `byRule` map (0 when absent). */
export function ruleCount(byRule: Readonly<Record<string, number>> | undefined): number {
  return byRule ? Object.keys(byRule).length : 0;
}

/**
 * Rule name from a command argument: a plain string, or a Problems-panel
 * marker (`{ marker: { code, source } }`) when the finding is saropa_lints'.
 * Anything else falls back to the pick list.
 */
export function ruleFromArg(arg: unknown): string | undefined {
  if (typeof arg === 'string' && arg.length > 0) return arg;
  const marker = (arg as { marker?: { code?: unknown; source?: unknown } } | undefined)?.marker;
  if (!marker || marker.source !== 'saropa_lints') return undefined;
  const code = marker.code;
  if (typeof code === 'string') return code;
  const value = (code as { value?: unknown } | undefined)?.value;
  return typeof value === 'string' ? value : undefined;
}
