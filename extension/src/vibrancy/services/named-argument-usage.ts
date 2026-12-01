/**
 * Textual detection of named-argument use.
 *
 * A changelog names a parameter as `Tooltip.showOnFocus`, but project code
 * writes `Tooltip(showOnFocus: true)`, so a plain symbol search always reports
 * the parameter as unused. This finds the argument inside the owner's call.
 *
 * Same ceiling as the rest of the symbol scan: textual, not resolved.
 *
 * Pure module with no `vscode` import so it is unit-testable.
 */

/** One `name:` argument found for a candidate. */
export interface NamedArgumentHit {
    /** The candidate, `Owner.parameter`. */
    readonly name: string;
    /** Offset of the parameter name in the source text. */
    readonly offset: number;
}

/** Owner → parameter names. */
export type NamedCandidates = ReadonlyMap<string, ReadonlySet<string>>;

/** Split dotted candidates at the last dot into owner and parameter. */
export function groupNamedCandidates(candidates: ReadonlySet<string>): NamedCandidates {
    const grouped = new Map<string, Set<string>>();
    for (const candidate of candidates) {
        const dot = candidate.lastIndexOf('.');
        // Parameters are lower-case; `Foo.Bar` cannot name one.
        if (dot <= 0 || !/^[a-z_]/.test(candidate.slice(dot + 1))) { continue; }
        const owner = candidate.slice(0, dot);
        const params = grouped.get(owner) ?? new Set<string>();
        params.add(candidate.slice(dot + 1));
        grouped.set(owner, params);
    }
    return grouped;
}

/** A call head: identifier chain, optional type arguments, then `(`. */
const CALL_HEAD =
    /([A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*)\s*(?:<(?:[^()<>]|<[^()<>]*>)*>)?\s*\(/g;

/** Comments and string literals, skipped so their brackets do not count. */
const SKIP =
    /\/\/[^\n]*|\/\*[\s\S]*?\*\/|'''[\s\S]*?'''|"""[\s\S]*?"""|'(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*"/y;

/** `name:` at the current position. */
const LABEL = /([A-Za-z_$][\w$]*)\s*:/y;

/**
 * Report each argument label at the top level of the argument list that opens
 * at `open`. Nested calls and collections are ignored: their labels belong to
 * something else.
 */
function forEachLabel(
    text: string, open: number, visit: (label: string, offset: number) => void,
): void {
    let depth = 0;
    // True right after "(" or "," — the only places a label can start, which
    // also keeps the ":" of a ternary from reading as one.
    let atArgumentStart = false;
    for (let i = open; i < text.length; i++) {
        SKIP.lastIndex = i;
        if (SKIP.test(text)) {
            // A comment before a label must not clear the argument start.
            if (text[i] !== '/') { atArgumentStart = false; }
            i = SKIP.lastIndex - 1;
            continue;
        }
        const ch = text[i];
        if (/\s/.test(ch)) { continue; }
        if (atArgumentStart) {
            LABEL.lastIndex = i;
            const m = LABEL.exec(text);
            if (m) { visit(m[1], i); }
        }
        if (ch === '(' || ch === '[' || ch === '{') { depth++; }
        if (ch === ')' || ch === ']' || ch === '}') { depth--; }
        if (depth === 0) { return; }
        atArgumentStart = depth === 1 && (ch === '(' || ch === ',');
    }
}

/** Every use of a candidate parameter as a named argument of its owner. */
export function findNamedArgumentUses(
    text: string, candidates: NamedCandidates,
): NamedArgumentHit[] {
    const hits: NamedArgumentHit[] = [];
    if (candidates.size === 0) { return hits; }
    // matchAll clones the regex, so the shared pattern carries no state.
    for (const head of text.matchAll(CALL_HEAD)) {
        const open = head.index! + head[0].length - 1;
        // Try each dot suffix so an import prefix (`m.Tooltip(`) still matches.
        const segments = head[1].split('.');
        for (let i = 0; i < segments.length; i++) {
            const owner = segments.slice(i).join('.');
            const params = candidates.get(owner);
            if (!params) { continue; }
            forEachLabel(text, open, (label, offset) => {
                if (params.has(label)) { hits.push({ name: `${owner}.${label}`, offset }); }
            });
            break;
        }
    }
    return hits;
}
