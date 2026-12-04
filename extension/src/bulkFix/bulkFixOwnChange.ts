/**
 * Tells the Fix All apply's own document changes apart from anyone else's
 * while the Refactor Preview is open. No `vscode` import, so all of it is
 * unit-tested.
 */

import { normalizeEol } from './bulkFixTextCompare';
import type { WireEdit, WirePosition, WireRange } from './bulkFixTypes';

/** The parts of a VS Code content change the preview guard needs. */
export interface ContentChangeLike {
  readonly range: WireRange;
  readonly text: string;
}

/** The planned edits of one file plus the text they were positioned on. */
export interface PlannedFile {
  readonly edits: readonly WireEdit[];
  /** Collected text of the file; undefined when there is no known-good copy. */
  readonly original?: string;
}

/** True when [inner] lies within [outer] (both in original coordinates). */
function rangeWithin(inner: WireRange, outer: WireRange): boolean {
  const before = (a: WirePosition, b: WirePosition): boolean =>
    a.line < b.line || (a.line === b.line && a.character <= b.character);
  return before(outer.start, inner.start) && before(inner.end, outer.end);
}

/** True when [a] and [b] cover exactly the same positions. */
function rangeEquals(a: WireRange, b: WireRange): boolean {
  return rangeWithin(a, b) && rangeWithin(b, a);
}

/**
 * True when [change] can be part of applying [planned]: either it is one
 * planned edit exactly (same range, same text), or it is several planned
 * edits merged into one change.
 *
 * Exact match for the single-edit case. Containment with a substring test
 * (the earlier rule, meant to accept an edit reported trimmed) also accepted
 * a deletion inside a planned range (the empty string is a substring of
 * everything) and any typed text that happened to be a piece of the fix's
 * text, so a real foreign edit went unwarned. Unsure means warn: a trimmed
 * report of our own edit now raises a needless warning, which is the safe
 * direction. The merged case exists because VS Code's text buffer
 * (`PieceTreeTextBuffer._reduceOperations`, verified in its source)
 * collapses 1,000 or more edits to one document into a single change
 * spanning first-edit start to last-edit end; that change matched no single
 * edit, so every large Fix All apply was flagged as someone else's.
 */
export function isOwnChange(change: ContentChangeLike, planned: PlannedFile): boolean {
  // Line breaks normalized: the editor rewrites inserted `\n` to the
  // document's own style (`\r\n` in a CRLF file), so the reported text of
  // our own edit would otherwise fail the comparison.
  const text = normalizeEol(change.text);
  const single = planned.edits.some((e) => rangeEquals(change.range, e.range) && normalizeEol(e.newText) === text);
  return single || matchesMergedApply(change, planned);
}

/**
 * True when a document change event on a file with pending Fix All edits
 * was made by something other than the apply: an undo or redo, or any
 * content change outside the planned edits (typing, a formatter, a reload
 * from disk). Events with no content change (save, dirty flag) are not
 * edits and never count.
 */
export function isForeignChange(
  changes: readonly ContentChangeLike[],
  planned: PlannedFile,
  undoOrRedo: boolean,
): boolean {
  if (changes.length === 0) return false;
  if (undoOrRedo) return true;
  return changes.some((c) => !isOwnChange(c, planned));
}

/** A planned edit as offsets into the normalized original text. */
interface OffsetEdit {
  readonly start: number;
  readonly end: number;
  readonly text: string;
}

/**
 * True when [change] equals the original text of its range with each
 * planned edit inside that range either applied or left out (entries can be
 * unchecked in the preview). Matching is exact: every character between
 * edits must be the original's, so a foreign edit merged in still fails.
 * Without a known original there is nothing to rebuild from: false, which
 * errs toward warning.
 */
export function matchesMergedApply(change: ContentChangeLike, planned: PlannedFile): boolean {
  if (planned.original === undefined) return false;
  const base = normalizeEol(planned.original);
  const offsetOf = lineOffsetResolver(base);
  const start = offsetOf(change.range.start);
  const end = offsetOf(change.range.end);
  if (start === undefined || end === undefined || end < start) return false;
  const inside = offsetEdits(
    planned.edits.filter((e) => rangeWithin(e.range, change.range)),
    offsetOf,
  );
  if (!inside || inside.length === 0) return false;
  return rebuildsTo(base, { start, end, edits: inside }, normalizeEol(change.text));
}

/**
 * Walks the edits left to right, tracking every position in [text] reachable
 * by applying or skipping each edit (usually one or two), and checks that
 * the original gaps match in between and the tail ends [text] exactly.
 */
function rebuildsTo(
  base: string,
  span: { readonly start: number; readonly end: number; readonly edits: readonly OffsetEdit[] },
  text: string,
): boolean {
  let positions = new Set<number>([0]);
  let cursor = span.start;
  for (const e of span.edits) {
    // Overlapping planned edits cannot come from one merged apply.
    if (e.start < cursor) return false;
    const gap = base.slice(cursor, e.start);
    const old = base.slice(e.start, e.end);
    const next = new Set<number>();
    for (const pos of positions) {
      if (!text.startsWith(gap, pos)) continue;
      const at = pos + gap.length;
      if (text.startsWith(e.text, at)) next.add(at + e.text.length);
      if (text.startsWith(old, at)) next.add(at + old.length);
    }
    if (next.size === 0) return false;
    positions = next;
    cursor = e.end;
  }
  const tail = base.slice(cursor, span.end);
  return [...positions].some((pos) => pos + tail.length === text.length && text.startsWith(tail, pos));
}

/** Position -> offset in [text] (lines split on `\n`); undefined when out of range. */
function lineOffsetResolver(text: string): (pos: WirePosition) => number | undefined {
  const starts = [0];
  for (let i = text.indexOf('\n'); i !== -1; i = text.indexOf('\n', i + 1)) starts.push(i + 1);
  return (pos) => {
    const lineStart = starts[pos.line];
    if (lineStart === undefined) return undefined;
    const lineEnd = pos.line + 1 < starts.length ? starts[pos.line + 1] - 1 : text.length;
    return pos.character <= lineEnd - lineStart ? lineStart + pos.character : undefined;
  };
}

/**
 * [edits] as offset edits, sorted by start, exact duplicates once (shared
 * edits such as an added import appear once per dependent fix but are
 * applied once). Undefined when any position is out of range.
 */
function offsetEdits(
  edits: readonly WireEdit[],
  offsetOf: (pos: WirePosition) => number | undefined,
): OffsetEdit[] | undefined {
  const byKey = new Map<string, OffsetEdit>();
  for (const e of edits) {
    const start = offsetOf(e.range.start);
    const end = offsetOf(e.range.end);
    if (start === undefined || end === undefined) return undefined;
    const text = normalizeEol(e.newText);
    byKey.set(`${start}:${end}:${text}`, { start, end, text });
  }
  return [...byKey.values()].sort((a, b) => a.start - b.start || a.end - b.end);
}
