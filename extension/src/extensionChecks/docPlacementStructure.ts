/**
 * Heading structure of a document, read from its prose (see
 * `docPlacementMask.ts`), and the places where a document states its own
 * status. Pure string logic (no `vscode`).
 */
import { maskNonProse } from './docPlacementMask';

export interface Heading {
  level: number;
  title: string;
}

const ANY_HEADING = /^(#{1,6})\s+(.*?)\s*$/;

/** Sections whose own text states the status of the document. */
const STATUS_SECTION_TITLE = /^(Status|Finish Report)\b/i;

/** The heading on each line of already-masked text, or `null`. */
export function parseHeadings(prose: string[]): Array<Heading | null> {
  return prose.map((line) => {
    const heading = ANY_HEADING.exec(line);
    return heading ? { level: heading[1].length, title: heading[2] } : null;
  });
}

/** Index of the next heading at the same or a higher rank, i.e. where the section stops. */
export function sectionEnd(headings: Array<Heading | null>, start: number): number {
  const level = headings[start]?.level ?? 0;
  for (let i = start + 1; i < headings.length; i++) {
    const next = headings[i];
    if (next && next.level <= level) return i;
  }
  return headings.length;
}

/** True when the heading at `first` names the document rather than one of its sections. */
function isTitle(prose: string[], headings: Array<Heading | null>, first: number): boolean {
  const level = headings[first]?.level ?? 0;
  if (level === 1) return true;
  // A lower-rank heading qualifies only when it opens the file and nothing later is its peer.
  const opensFile = prose.slice(0, first).every((line) => !line.trim());
  return opensFile && sectionEnd(headings, first) === headings.length;
}

/** Line where the header area stops: the first heading after the title. */
function headerEnd(prose: string[], headings: Array<Heading | null>): number {
  const first = headings.findIndex((h) => h !== null);
  if (first < 0) return prose.length;
  if (!isTitle(prose, headings, first)) return first;
  const next = headings.findIndex((h, i) => i > first && h !== null);
  return next < 0 ? prose.length : next;
}

/**
 * The prose in which a closing status is honored: the header area, and the
 * text directly under a `## Status` or `## Finish Report` heading. A "Status:
 * Fixed" under one finding among many describes that finding, not the file.
 */
export function statusAreaText(text: string): string {
  const prose = maskNonProse(text.split(/\r?\n/));
  const headings = parseHeadings(prose);
  const end = headerEnd(prose, headings);
  let inStatusSection = false;
  const kept = prose.map((line, i) => {
    const heading = headings[i];
    if (heading) inStatusSection = heading.level === 2 && STATUS_SECTION_TITLE.test(heading.title);
    return i < end || inStatusSection ? line : '';
  });
  return kept.join('\n');
}
