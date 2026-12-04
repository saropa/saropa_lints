/**
 * Narrows the doc-placement heuristic for finish reports. A completed report
 * filed in the archive often ends with an "Open items" list that only points
 * at the plan or bug file already tracking each item. Nothing in such a
 * section is owned by the report, so its heading must not count as a
 * "still open" signal. A report is either a whole document (its first heading
 * is an H1 naming a finish report) or a `## Finish Report` section appended
 * to a plan or bug file. Pure string logic (no `vscode`) for direct testing;
 * whether a reference is a real tracker is answered by the injected lookup.
 */
import { maskNonProse } from './docPlacementMask';
import { parseHeadings, sectionEnd, type Heading } from './docPlacementStructure';
import { markdownReferences, type TrackerLookup } from './docPlacementTrackers';

/** Heading names that introduce action items; also the source of the default open signal. */
export const ACTION_HEADING_NAMES = [
  'Recommended [Nn]ext [Ss]teps',
  'Work [Ss]till to [Dd]o',
  'TODO',
  'Open [Ii]tems',
].join('|');

/** Matches the text of an action-item heading (the `#` markers already removed). */
const ACTION_TITLE = new RegExp(`^(?:${ACTION_HEADING_NAMES})$`);

/** An H1 such as "Finish Report (date): topic" or "Topic - Finish Report". */
const REPORT_DOCUMENT_TITLE = /\bFinish Report\b/i;

/** An appended report section heading, which starts with the phrase. */
const REPORT_SECTION_TITLE = /^Finish Report\b/i;

const LIST_ITEM = /^\s*(?:[-*+]|\d+[.)])\s+(.*)$/;
const UNCHECKED_BOX = /^\[\s\]/;
/** `---`, `***` or `___`: a divider between sections, not content. */
const THEMATIC_BREAK = /^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$/;
/** An HTML comment occupying whole lines. One followed by text is left in place, so the text still counts. */
const COMMENT_LINES = /^[ \t]*<!--(?:(?!-->)[\s\S])*-->[ \t]*$/gm;
const INLINE_COMMENT = /<!--[\s\S]*?-->/g;

/**
 * Splits a section body into list items (indented lines continue the item
 * above). Returns `null` when the body holds anything else — loose prose, a
 * table, a sub-heading — because that content may be untracked work.
 */
function collectItems(body: string[]): string[] | null {
  const items: string[] = [];
  for (const line of body.join('\n').replace(COMMENT_LINES, '').split('\n')) {
    // Checked before list items: '- - -' is a divider, not an item.
    if (line.trim() === '' || THEMATIC_BREAK.test(line)) continue;
    const item = LIST_ITEM.exec(line);
    if (item) items.push(item[1]);
    else if (/^\s/.test(line) && items.length > 0) items[items.length - 1] += ` ${line.trim()}`;
    else return null;
  }
  return items;
}

/** True when every item is tracked elsewhere. An empty section stays flagged. */
function isPointerOnly(body: string[], isTracker: TrackerLookup): boolean {
  const items = collectItems(body);
  if (!items || items.length === 0) return false;
  return items.every((item) => {
    // A path hidden in a comment is not a pointer a reader can follow.
    const visible = item.replace(INLINE_COMMENT, ' ');
    return !UNCHECKED_BOX.test(visible) && markdownReferences(visible).some(isTracker);
  });
}

/** Marks every line that belongs to a finish report. */
function reportLines(headings: Array<Heading | null>): boolean[] {
  const first = headings.find((h) => h !== null);
  const wholeDocument = first?.level === 1 && REPORT_DOCUMENT_TITLE.test(first.title);
  const inReport = headings.map(() => wholeDocument);
  headings.forEach((heading, i) => {
    if (heading && heading.level > 1 && REPORT_SECTION_TITLE.test(heading.title)) {
      // Starts after the report heading: only sections nested inside it qualify.
      inReport.fill(true, i + 1, sectionEnd(headings, i));
    }
  });
  return inReport;
}

/**
 * Marks the lines of pointer-only action-item sections that sit inside a
 * finish report; open signals are not evaluated there. Headings inside code
 * blocks or comments neither create nor end a section.
 */
export function trackedSectionLines(lines: string[], isTracker: TrackerLookup): boolean[] {
  const headings = parseHeadings(maskNonProse(lines));
  const inReport = reportLines(headings);
  const tracked = lines.map(() => false);
  for (let i = 0; i < lines.length; i++) {
    const heading = headings[i];
    if (!heading || !inReport[i] || !ACTION_TITLE.test(heading.title)) continue;
    const end = sectionEnd(headings, i);
    if (!isPointerOnly(lines.slice(i + 1, end), isTracker)) continue;
    tracked.fill(true, i, end);
    // Jump past the whole section; the loop increment lands on `end`.
    i = end - 1;
  }
  return tracked;
}
