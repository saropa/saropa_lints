/**
 * Pure decisions made between collecting Fix All candidates and applying
 * them: which edits are shared by several fixes, which candidates must be
 * dropped because their file changed during the run, and which fixes exceed
 * one preview. Change detection lives in bulkFixTextCompare.ts and the
 * own-versus-foreign edit test in bulkFixOwnChange.ts, split out to keep
 * each file within the 200-line limit. No `vscode` import, so all of it is
 * unit-tested.
 */

import { editKey, uriKey } from './bulkFixModel';
import type { BulkFixCandidate, BulkFixSkip, WireEdit } from './bulkFixTypes';

/** Preview layout: each candidate's own edits plus edits shared by several. */
export interface PreviewPartition {
  /** Edits only this candidate makes, in candidate order. */
  readonly own: ReadonlyArray<{ readonly candidate: BulkFixCandidate; readonly edits: readonly WireEdit[] }>;
  /** Edits made by two or more candidates, once each, with their user count. */
  readonly shared: ReadonlyArray<{ readonly edit: WireEdit; readonly users: number }>;
}

/**
 * Splits [candidates]' edits into per-candidate edits and shared edits.
 *
 * A shared edit (the same import added by two fixes) must appear in the
 * Refactor Preview once: twice would insert it twice. Owned by one fix, it
 * would vanish when that fix is unchecked and break the others. So it gets
 * its own preview entry that every dependent relies on.
 */
export function partitionSharedEdits(candidates: readonly BulkFixCandidate[]): PreviewPartition {
  // Keyed by editKey: the earlier pairwise `find` was quadratic and froze
  // the extension host for seconds on runs with thousands of edits.
  const distinct = new Map<string, { edit: WireEdit; users: number }>();
  for (const c of candidates) {
    for (const edit of c.edits) {
      const key = editKey(edit);
      const hit = distinct.get(key);
      if (hit) hit.users++;
      else distinct.set(key, { edit, users: 1 });
    }
  }
  const shared = [...distinct.values()].filter((d) => d.users > 1);
  const isShared = (e: WireEdit): boolean => (distinct.get(editKey(e))?.users ?? 0) > 1;
  return {
    own: candidates.map((candidate) => ({ candidate, edits: candidate.edits.filter((e) => !isShared(e)) })),
    shared,
  };
}

/** Every URI [candidates] edit, one spelling per canonical file key. */
export function editedUris(candidates: readonly BulkFixCandidate[]): string[] {
  const byKey = new Map<string, string>();
  for (const c of candidates) {
    for (const e of c.edits) if (!byKey.has(uriKey(e.uri))) byKey.set(uriKey(e.uri), e.uri);
  }
  return [...byKey.values()];
}

/** Outcome of {@link capPreview}. */
export interface CappedPreview {
  /** Candidates that go into the Refactor Preview. */
  readonly kept: BulkFixCandidate[];
  /** Held-back candidates, reported as `previewLimit`. */
  readonly held: BulkFixSkip[];
  /** Distinct finding files among the held-back candidates. */
  readonly heldFiles: number;
}

/**
 * Keeps at most [cap] candidates for one Refactor Preview, by whole finding
 * file in collection order, and reports the rest as `previewLimit`.
 *
 * Whole files so a re-run after applying sees each file either fully fixed
 * or untouched by this run. Exception: when the very first file alone holds
 * more than [cap] fixes, its first [cap] are taken, because holding back
 * everything would make no progress at all; its edits do not conflict (the
 * overlap guard ran already), so a partial set is still correct.
 */
export function capPreview(candidates: readonly BulkFixCandidate[], cap: number): CappedPreview {
  const limit = Math.max(1, cap);
  if (candidates.length <= limit) return { kept: [...candidates], held: [], heldFiles: 0 };
  // Group by finding file, keeping first-appearance order.
  const byFile = new Map<string, BulkFixCandidate[]>();
  for (const c of candidates) {
    const key = uriKey(c.uri);
    let list = byFile.get(key);
    if (!list) byFile.set(key, (list = []));
    list.push(c);
  }
  const kept: BulkFixCandidate[] = [];
  const heldGroups: BulkFixCandidate[][] = [];
  for (const group of byFile.values()) {
    // Once one file does not fit, hold back every later file too, so the
    // preview covers a contiguous prefix of the run and the report reads
    // in the same order as collection.
    if (heldGroups.length > 0 || kept.length + group.length > limit) {
      if (kept.length === 0) {
        kept.push(...group.slice(0, limit));
        heldGroups.push(group.slice(limit));
      } else {
        heldGroups.push(group);
      }
      continue;
    }
    kept.push(...group);
  }
  const held = heldGroups.flat().map(
    (c): BulkFixSkip => ({ rule: c.rule, uri: c.uri, line: c.line, reason: 'previewLimit' }),
  );
  return { kept, held, heldFiles: new Set(held.map((h) => uriKey(h.uri))).size };
}

/**
 * Drops every candidate with an edit in a [changed] file and reports each as
 * `changedDuringRun`. Edits were positioned against the collected text, so on
 * changed text they would land in the wrong place; skipping and saying so is
 * the only safe outcome (a re-run collects against the new text).
 */
export function dropChangedCandidates(
  candidates: readonly BulkFixCandidate[],
  changed: ReadonlySet<string>,
): { kept: BulkFixCandidate[]; skipped: BulkFixSkip[] } {
  const kept: BulkFixCandidate[] = [];
  const skipped: BulkFixSkip[] = [];
  for (const c of candidates) {
    if (c.edits.some((e) => changed.has(uriKey(e.uri)))) {
      skipped.push({ rule: c.rule, uri: c.uri, line: c.line, reason: 'changedDuringRun' });
    } else {
      kept.push(c);
    }
  }
  return { kept, skipped };
}
