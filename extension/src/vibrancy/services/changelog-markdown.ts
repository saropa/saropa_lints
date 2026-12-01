/**
 * Line-level markdown repair for changelog bodies.
 *
 * Every consumer of a changelog body (the opportunity miner, the tree preview,
 * the detail pane) reads it line by line, but authors hard-wrap long bullets.
 * Rejoining the wrapped lines in one place keeps those consumers from each
 * silently dropping everything after the first line.
 *
 * Pure module with no `vscode` import so it is unit-testable.
 */

/** A bulleted or numbered list item, at any indent. */
const LIST_ITEM = /^\s*(?:[-*+]|\d{1,3}[.)])\s+/;

/** Opening or closing line of a fenced code block. */
const FENCE = /^\s*(?:```|~~~)/;

/**
 * Lines that always start a new block, so they can never continue a bullet:
 * headings, tables, quotes, rules, and un-indented bold lines (used by some
 * changelogs as pseudo-headings).
 */
const BLOCK_START = /^(?:\s*(?:#{1,6}\s|\||>|(?:-{3,}|={3,}|\*{3,}|_{3,})\s*$)|\*\*)/;

/** Whether a non-item line belongs to the list item above it. */
function isContinuation(line: string, afterBlank: boolean): boolean {
    if (BLOCK_START.test(line)) { return false; }
    // After a blank line only an indented paragraph still belongs to the item;
    // without a blank line markdown allows an un-indented ("lazy") wrap.
    return !afterBlank || /^(?: {2,}|\t)/.test(line);
}

/**
 * Return `body` with every wrapped list-item line appended to its item.
 * Fenced code is passed through untouched so code lines that start with `-`
 * or are indented are never merged into prose.
 */
export function joinWrappedBullets(body: string): string {
    const out: string[] = [];
    // Index in `out` of the item still accepting continuations, or -1.
    let open = -1;
    let afterBlank = false;
    let inFence = false;

    for (const line of body.split('\n')) {
        if (FENCE.test(line)) {
            inFence = !inFence;
            open = -1;
            out.push(line);
        } else if (inFence) {
            out.push(line);
        } else if (line.trim().length === 0) {
            afterBlank = true;
            out.push(line);
        } else if (LIST_ITEM.test(line)) {
            open = out.push(line.trimEnd()) - 1;
            afterBlank = false;
        } else if (open >= 0 && isContinuation(line, afterBlank)) {
            out[open] += ` ${line.trim()}`;
            afterBlank = false;
        } else {
            open = -1;
            out.push(line);
        }
    }
    return out.join('\n');
}
