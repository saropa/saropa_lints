/**
 * Candidate API names mentioned by a changelog bullet.
 *
 * Pure module with no `vscode` import so it is unit-testable.
 */

/**
 * File extensions changelog prose commonly references (`README.md`,
 * `CHANGELOG.md`, `pubspec.yaml`, `LICENSE.txt`, `MyWidget.dart`) that are
 * files, not adoptable API surface. The dotted-member-access and backtick
 * extraction signals below match any `word.word` span by shape alone, so
 * "see README.md for details" is indistinguishable from `ReelText.rich`
 * without checking the extension — this is what let README.md surface as an
 * adoptable "opportunity".
 *
 * Deliberately EXCLUDES `log`, `lock`, and `doc` despite being common
 * document/lockfile extensions (`pubspec.lock`, `CHANGELOG.log`): those three
 * collide with real Dart API member names (`Logger.log`, `Mutex.lock`,
 * `Lock.lock`), so including them would silently drop genuine opportunities
 * whenever a changelog bullet named one. `docx` stays — no such collision —
 * as does `yaml`/`yml`/`json`, which only match via the case-insensitive
 * backtick path since the dotted-access regex requires an uppercase owner.
 */
const NON_CODE_EXTENSIONS = new Set([
    'md', 'markdown', 'txt', 'json', 'yaml', 'yml', 'html', 'htm', 'css',
    'xml', 'csv', 'pdf', 'toml', 'ini', 'rst', 'adoc', 'docx', 'zip',
    'png', 'jpg', 'jpeg', 'svg', 'gif',
    // Source-file extensions: a changelog mentioning `MyWidget.dart` or
    // `index.ts` names a file location, not a callable API — same shape
    // ambiguity as the document extensions above, no real-API collision risk.
    'dart', 'js', 'ts', 'jsx', 'tsx', 'py', 'rb', 'java', 'kt', 'swift',
    'go', 'rs', 'c', 'cpp', 'h', 'sh', 'gradle', 'podspec', 'plist',
]);

/** True when `name` is shaped like a filename (`README.md`) rather than a
 * dotted API reference (`ReelText.rich`) — only the extension tells them
 * apart, since both are `Word.word` by shape. */
function looksLikeFilename(name: string): boolean {
    const dot = name.lastIndexOf('.');
    if (dot === -1) { return false; }
    return NON_CODE_EXTENSIONS.has(name.slice(dot + 1).toLowerCase());
}

/** One or more code spans joined by commas / "and" / "or". */
const SPAN_LIST = '`[^`]+`(?:(?:\\s*,\\s*(?:and\\s+|or\\s+)?|\\s+(?:and|or)\\s+)`[^`]+`)*';

/**
 * "`a` and `b` parameters of `Owner`" — group 1 the "Adds" verb (optional),
 * 2 member spans, 3 the noun (optional), 4 owner spans.
 */
const MEMBERS_OF = new RegExp(
    '(\\bAdd(?:s|ed)?\\s+)?(?:\\b(?:the|a|an|new)\\s+)*(' + SPAN_LIST + ')'
    + '(\\s+(?:named\\s+)?(?:parameters?|arguments?|propert(?:y|ies)|callbacks?|flags?))?'
    + '\\s+(?:to|of|on|in|from)\\s+(?:the\\s+)?(' + SPAN_LIST + ')',
    'gi',
);

/** `owner(name: value)` call form naming one argument. */
const CALL_WITH_NAMED_ARG =
    /\b([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)?)\(\s*([a-z_]\w*)\s*:/g;

/** The text inside each code span of a matched span list. */
function spanContents(list: string): string[] {
    return (list.match(/`[^`]+`/g) ?? []).map(s => s.slice(1, -1).trim());
}

/**
 * Named parameters the bullet ties to an owner, as `Owner.parameter`. A bare
 * parameter name is useless for usage matching: `hoverDuration` anywhere in the
 * project would mark `TableRowInkWell`'s new parameter as already adopted.
 * `replaced` lists the bare names the qualified ones supersede.
 */
function namedParameters(text: string): { names: string[]; replaced: Set<string> } {
    const names: string[] = [];
    const replaced = new Set<string>();

    for (const m of text.matchAll(MEMBERS_OF)) {
        // Without "Adds" or a noun like "parameter", "`x` of `Y`" is just prose.
        if (!m[1] && !m[3]) { continue; }
        const params = spanContents(m[2]);
        const owners = spanContents(m[4]).filter(o => /^[A-Za-z_]\w*(?:\.\w+)?$/.test(o));
        if (owners.length === 0 || !params.every(p => /^[a-z_]\w*$/.test(p))) { continue; }
        for (const param of params) {
            replaced.add(param);
            names.push(...owners.map(owner => `${owner}.${param}`));
        }
    }

    for (const m of text.matchAll(CALL_WITH_NAMED_ARG)) {
        names.push(`${m[1]}.${m[2]}`);
    }
    return { names, replaced };
}

/**
 * Extract candidate API symbol names from a bullet.
 *
 * Signals, in priority order:
 *  1. Backtick code spans — the author explicitly marked these as code.
 *  2. Dotted member access off a PascalCase owner (`ReelText.rich`).
 *  3. Multi-hump PascalCase (`ReelText`, `WidgetSpan`) — a type name. Requires
 *     two capital humps so ordinary capitalized words ("Added", "Fixed") are
 *     not captured.
 *  4. Named parameters tied to an owner (`TableRowInkWell.hoverDuration`).
 *
 * A final pass drops anything shaped like a filename (`looksLikeFilename`) —
 * documents named in changelog prose are never adoptable API surface, even
 * when they happen to match one of the signals above.
 *
 * Results are deduped preserving first-seen order.
 */
export function extractApiNames(text: string): string[] {
    const names: string[] = [];

    // Backtick spans. Keep only identifier-shaped contents; strip a trailing
    // "()" so `runWhile()` and `runWhile` dedupe together.
    for (const m of text.matchAll(/`([^`]+)`/g)) {
        const inner = m[1].trim().replace(/\(\)$/, '');
        if (/^[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*$/.test(inner)) {
            names.push(inner);
        }
    }
    // Dotted before bare PascalCase so dotted owners win.
    names.push(...(text.match(/\b[A-Z][A-Za-z0-9]*\.[A-Za-z_]\w*/g) ?? []));
    names.push(...(text.match(/\b[A-Z][a-z0-9]+(?:[A-Z][a-z0-9]+)+\b/g) ?? []));

    const params = namedParameters(text);
    const all = [...names.filter(n => !params.replaced.has(n)), ...params.names];
    return [...new Set(all)].filter(n => !looksLikeFilename(n));
}
