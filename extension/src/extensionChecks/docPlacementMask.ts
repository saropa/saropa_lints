/**
 * Separates a markdown document's prose from the parts a reader does not take
 * as the document speaking: fenced code blocks and HTML comments. Masked text
 * is replaced by blanks, so line numbers and columns stay those of the
 * original. Pure string logic (no `vscode`).
 */
import { fenceEnd } from './docPlacementFences';

const COMMENT_OPEN = '<!--';
const COMMENT_CLOSE = '-->';
const CODE_SPAN = /(`+)[^`]*?\1/g;
/** Indentation that makes a line an indented code block. */
const INDENTED = /^(?: {4}|\t)/;
/** Only quote or list markers and up to three spaces before it: the comment is a block of its own. */
const BLOCK_START = /^(?: {0,3}>[ \t]?)* {0,3}(?:(?:[-*+]|\d+[.)])[ \t]+)?$/;

/** A position in the line array. */
interface Point {
  line: number;
  column: number;
}

/** First comment opener at or after `column`; one quoted in an inline code span is only text. */
function openerColumn(line: string, column: number): number {
  return withoutCode(line).indexOf(COMMENT_OPEN, column);
}

/** A line with inline code spans overwritten, so markers quoted in them are not found. Length is kept. */
function withoutCode(line: string): string {
  return line.replace(CODE_SPAN, (span) => 'x'.repeat(span.length));
}

/**
 * Whether the `-->` at `column` can close a comment opened on an earlier line.
 * A comment that is its own block closes at any `-->`. One opened mid-line is
 * accepted only when the closer ends its line: a stray `<!--` in a sentence
 * must not pair with an arrow such as `A --> B` further down.
 */
function closes(line: string, column: number, ownBlock: boolean): boolean {
  return ownBlock || !line.slice(column + COMMENT_CLOSE.length).trim();
}

/**
 * The position just past the `-->` that closes a comment opened at `from`, or
 * `null` if none does. Fenced blocks are skipped (an arrow in a diagram closes
 * nothing), and an opener in an indented code block never spans lines.
 */
function commentEnd(lines: string[], from: Point): Point | null {
  const sameLine = lines[from.line].indexOf(COMMENT_CLOSE, from.column + COMMENT_OPEN.length);
  if (sameLine >= 0) return { line: from.line, column: sameLine + COMMENT_CLOSE.length };
  const lead = lines[from.line].slice(0, from.column);
  const ownBlock = BLOCK_START.test(lead);
  if (!ownBlock && INDENTED.test(lead)) return null;
  for (let i = from.line + 1; i < lines.length; i++) {
    const fence = fenceEnd(lines, i);
    if (fence >= 0) {
      i = fence;
      continue;
    }
    const visible = ownBlock ? lines[i] : withoutCode(lines[i]);
    // A second opener first means the earlier one was never a comment: they do not nest.
    const next = visible.indexOf(COMMENT_OPEN);
    const column = visible.indexOf(COMMENT_CLOSE);
    if (!ownBlock && next >= 0 && (column < 0 || next < column)) return null;
    if (column >= 0 && closes(lines[i], column, ownBlock)) return { line: i, column: column + COMMENT_CLOSE.length };
  }
  return null;
}

/** Overwrites the text between two positions with spaces. */
function blankRange(lines: string[], from: Point, to: Point): void {
  for (let i = from.line; i <= to.line; i++) {
    const start = i === from.line ? from.column : 0;
    const end = i === to.line ? to.column : lines[i].length;
    lines[i] = lines[i].slice(0, start) + ' '.repeat(end - start) + lines[i].slice(end);
  }
}

/**
 * Blanks every comment that starts on `line`, following it across lines.
 * Returns the last line consumed. A comment that is never closed stays as
 * text, so one stray opener cannot hide the rest of the document.
 */
function maskComments(lines: string[], line: number): number {
  let at: Point = { line, column: 0 };
  for (;;) {
    const column = openerColumn(lines[at.line], at.column);
    if (column < 0) return at.line;
    const from = { line: at.line, column };
    const end = commentEnd(lines, from);
    if (!end) {
      // This opener is text; a later one on the same line may still be a complete comment.
      at = { line: at.line, column: column + COMMENT_OPEN.length };
      continue;
    }
    blankRange(lines, from, end);
    at = end;
  }
}

/** A copy of `lines` with fenced blocks emptied and HTML comments blanked. */
export function maskNonProse(lines: string[]): string[] {
  const masked = [...lines];
  for (let i = 0; i < masked.length; i++) {
    const end = fenceEnd(lines, i);
    if (end >= 0) {
      masked.fill('', i, end + 1);
      i = end;
    } else {
      i = maskComments(masked, i);
    }
  }
  return masked;
}
