/**
 * Fenced code block detection for the doc-placement check, including fences
 * inside blockquotes. Text in a ``` or ~~~ block is an example, so it must
 * neither raise nor silence a finding. Pure string logic (no `vscode`).
 */

/** Indentation, an optional list marker on the same line, the fence run, and the rest. */
const FENCE = /^([ \t]*)((?:(?:[-*+]|\d+[.)])[ \t]+)?)(`{3,}|~{3,})(.*)$/;
/** One or more blockquote markers at the start of a line. */
const QUOTE_MARKER = /^ {0,3}>[ \t]?/;
const LIST_MARKER = /^[ \t]*(?:[-*+]|\d+[.)])[ \t]+/;
/** Indentation from which markdown reads a line as an indented code block. */
const CODE_INDENT = 4;

interface Fence {
  /** Width of the leading whitespace. */
  indent: number;
  /** Column of the fence run itself, past any list marker. */
  column: number;
  marker: string;
  rest: string;
}

/** Width with tabs counted as four columns. */
function width(text: string): number {
  return text.replaceAll('\t', ' '.repeat(CODE_INDENT)).length;
}

/** Splits a fence line into its parts, or `null` for any other line. */
function parseFence(line: string): Fence | null {
  const match = FENCE.exec(line);
  if (!match) return null;
  return { indent: width(match[1]), column: width(match[1] + match[2]), marker: match[3], rest: match[4] };
}

/** Removes up to `limit` blockquote markers, reporting how many were there. */
function unquote(line: string, limit = Number.MAX_SAFE_INTEGER): { depth: number; body: string } {
  let body = line;
  let depth = 0;
  while (depth < limit && QUOTE_MARKER.test(body)) {
    body = body.replace(QUOTE_MARKER, '');
    depth++;
  }
  return { depth, body };
}

/** True when a line indented by `indent` still belongs to a list item above it, not to a code block. */
function insideListItem(lines: string[], index: number, depth: number): boolean {
  const indent = parseFence(unquote(lines[index], depth).body)?.indent ?? 0;
  for (let i = index - 1; i >= 0; i--) {
    const line = unquote(lines[i], depth).body;
    const item = LIST_MARKER.exec(line);
    if (item && width(item[0]) <= indent) return indent - width(item[0]) < CODE_INDENT;
    // Any other unindented text ends the list.
    if (!item && /^\S/.test(line)) return false;
  }
  return false;
}

/** The fence that opens on this line and the blockquote depth it sits at, or `null`. */
function openingFence(lines: string[], index: number): (Fence & { depth: number }) | null {
  const { depth, body } = unquote(lines[index]);
  const fence = parseFence(body);
  if (!fence) return null;
  // A backtick run followed by more backticks is inline code, not an opener.
  if (fence.marker.startsWith('`') && fence.rest.includes('`')) return null;
  // Deeply indented backticks are literal text of an indented block, unless a list explains the depth.
  if (fence.indent >= CODE_INDENT && !insideListItem(lines, index, depth)) return null;
  return { ...fence, depth };
}

/**
 * Last line of the fenced block opening at `index`, or -1 when no block opens
 * there. The closer is a bare fence of the same character, at least as long, at
 * the same quote depth; leaving the blockquote ends the search. A fence that is
 * never closed is ignored: treating it as running to the end of the file would
 * let one stray line hide all the open work below it.
 */
export function fenceEnd(lines: string[], index: number): number {
  const opener = openingFence(lines, index);
  if (!opener) return -1;
  for (let i = index + 1; i < lines.length; i++) {
    const { depth, body } = unquote(lines[i], opener.depth);
    if (depth < opener.depth) return -1;
    const fence = parseFence(body);
    const bare = fence && fence.column === fence.indent && !fence.rest.trim();
    if (bare && fence.marker.startsWith(opener.marker) && fence.indent < opener.column + CODE_INDENT) return i;
  }
  return -1;
}
