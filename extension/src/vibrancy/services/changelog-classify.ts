/**
 * Text heuristics that decide what kind of change a changelog heading, inline
 * label, or bullet describes. Split from the opportunity miner so the wording
 * rules live in one place.
 *
 * Pure module with no `vscode` import so it is unit-testable.
 */

/** Category a single changelog bullet falls into. */
export type OpportunityCategory =
    | 'breaking'
    | 'added'
    | 'changed'
    | 'behavior'
    | 'fixed'
    | 'deprecated'
    | 'removed'
    | 'security'
    | 'documentation'
    | 'other';

type Rule = readonly [RegExp, OpportunityCategory];

/** "Breaking" as a word, but not "Non-breaking". */
const BREAKING_WORD = /(?<!non[-\s])\bbreaking/i;

/**
 * Section-header keyword → category. Order matters: first hit wins, and
 * `breaking` and `behavior` precede `chang` because "Breaking changes" and
 * "Behavior changes" would otherwise read as adoptable changes.
 */
const SECTION_KEYWORDS: readonly Rule[] = [
    [BREAKING_WORD, 'breaking'],
    [/\bsecurit/i, 'security'],
    [/\bdeprecat/i, 'deprecated'],
    [/\bremov|\bdrop/i, 'removed'],
    [/\bfix|\bbug/i, 'fixed'],
    [/\bbehaviou?r/i, 'behavior'],
    [/\bdocs?\b|\bdocumentation/i, 'documentation'],
    [/\bchang|\bimprov|\bupdat/i, 'changed'],
    [/\badd|\bnew|\bfeatur/i, 'added'],
];

/** Wording that marks one bullet as breaking, wherever it sits. */
const BREAKING_TEXT: readonly RegExp[] = [
    /^\[breaking[^\]]*\]/i,
    /^breaking(?:[\s-]+change[sd]?)?\s*[:!–—-]/i,
    /^breaking[\s-]+change/i,
    // Shouted form without punctuation; case-sensitive so prose is not caught.
    /^BREAKING\b/,
    // Conventional-commit "!" marker, e.g. "feat!:" or "refactor(api)!:".
    /^[a-z]+(?:\([^)]*\))?!:/,
    /\(breaking(?: change)?\)|\bthis is a breaking change\b/i,
];

/**
 * Leading-text inference for changelogs with no section headers. First hit
 * wins; `added` precedes `behavior` so "Now supports X" stays an addition.
 */
const BULLET_KEYWORDS: readonly Rule[] = [
    [/^(security\b|cve-)/i, 'security'],
    [/^(deprecat)/i, 'deprecated'],
    [/^(remov|drop|delet)/i, 'removed'],
    [/^(fix|bug|resolv|correct)/i, 'fixed'],
    // Conventional-commit feature prefix, e.g. "feat:" or "feat(scope):".
    [/^feat(\([^)]*\))?\s*:/i, 'added'],
    [/^(add|added|new\b|introduc|support\b|now supports?\b|you can now\b)/i, 'added'],
    // Verbs that announce different runtime behavior rather than new API.
    [/^(uses?|exposes?|extends?|makes?|keeps?|accounts? for|no longer|now)\b/i, 'behavior'],
    [/^(chang|updat|improv|rework|enhance|switch|rename|move|split)/i, 'changed'],
];

/** Inline labels ("**Added:**") that name a category rather than a subject. */
const CATEGORY_LABEL =
    /^(?:added|adds?|new(?: features?)?|features?|changed?|changes|fix(?:ed|es)?|bug ?fix(?:es)?|deprecated|deprecations?|removed|security|docs?|documentation|behaviou?r(?: changes?)?|improved|improvements?|updated?)$/i;

/** Verbs whose object may turn out to be documentation rather than code. */
const DOC_VERB =
    /^(?:adds?|added|updates?|updated|fix(?:es|ed)?|corrects?|corrected|improves?|improved|moves?|moved|rewrites?|rewrote|expands?|expanded)\b/i;

/**
 * A documentation noun reached from the verb without crossing a word that
 * starts a second clause or object ("Fixes X and updates docs" is a fix).
 */
const DOC_OBJECT =
    /^\w+\s+(?:(?!\b(?:to|and|when|for|so|with|which|that)\b)[^,.;]){0,80}?\b(?:documentation|docs|dartdocs?|doc comments?|readme|instructions|typos?)\b/i;

/** "Adds an example …" — but not "… to the example app", which ships code. */
const ADDS_EXAMPLE =
    /^(?:adds?|added|updates?|updated)\s+(?:(?:a|an|more|new)\s+)?(?:(?!(?:to|and|for|with)\b)[\w-]+\s+){0,5}?examples?\b(?=\s+(?:that|showing|demonstrating|of)\b|\.?$)/i;

/** True when a bullet changes documentation only, never what the code does. */
export function isDocumentationOnly(text: string): boolean {
    if (/^(?:\[docs?\]|docs?(?:\([^)]*\))?\s*:|documents?\b|documented\b|clarif)/i.test(text)) {
        return true;
    }
    // Collapse code spans (and lists of them) so an "and" between two symbol
    // names, or a dot inside one, does not end the object phrase early.
    const plain = text
        .replace(/`[^`]*\.md`/gi, 'README')
        .replace(/`[^`]*`(?:\s*(?:,\s*(?:and\s+|or\s+)?|and\s+|or\s+)`[^`]*`)*/g, 'CODE');
    if (ADDS_EXAMPLE.test(plain)) { return true; }
    return DOC_VERB.test(plain) && DOC_OBJECT.test(plain);
}

function firstMatch(rules: readonly Rule[], text: string): OpportunityCategory | null {
    return rules.find(([pattern]) => pattern.test(text))?.[1] ?? null;
}

/** Category named by a heading, or `null` when the heading names none. */
export function headingCategory(heading: string): OpportunityCategory | null {
    return firstMatch(SECTION_KEYWORDS, heading);
}

/** A bullet split into what is shown and what is classified. */
export interface LabeledBullet {
    /** Display text. */
    readonly text: string;
    /** Text after any leading bold label, for wording-based inference. */
    readonly body: string;
    /** Category stated by the label, or `null`. */
    readonly labelCategory: OpportunityCategory | null;
}

/**
 * Interpret a leading bold label. A category label is removed from the text but
 * remembered; a subject label ("**Tooltip**:") is kept, because dropping it
 * would lose the API name it carries.
 */
export function splitLabel(raw: string): LabeledBullet {
    const match = raw.match(/^(?:\*\*|__)\s*(.+?)\s*(?:\*\*|__)\s*[:–—-]?\s*(.*)$/);
    if (!match) { return { text: raw, body: raw, labelCategory: null }; }
    const label = match[1].replace(/^\[|\]$|[:!]+$/g, '').trim();
    const rest = match[2].trim();
    if (BREAKING_WORD.test(label)) {
        return { text: rest || label, body: rest, labelCategory: 'breaking' };
    }
    if (CATEGORY_LABEL.test(label)) {
        return { text: rest || label, body: rest, labelCategory: headingCategory(label) };
    }
    return {
        text: rest ? `${label}: ${rest}` : label,
        body: rest || label,
        labelCategory: null,
    };
}

/** Categories that a documentation-looking wording must never override. */
const RISK_CATEGORIES: ReadonlySet<OpportunityCategory> =
    new Set<OpportunityCategory>(['security', 'deprecated', 'removed']);

/**
 * Final category of one bullet. Precedence: breaking (any signal), then label,
 * section header, and wording — with documentation-only bullets pulled out of
 * the non-risk categories so they never read as something to adopt.
 */
export function classifyBullet(
    bullet: LabeledBullet,
    section: OpportunityCategory | null,
): OpportunityCategory {
    const breaking = bullet.labelCategory === 'breaking' || section === 'breaking'
        || BREAKING_TEXT.some(p => p.test(bullet.body));
    if (breaking) { return 'breaking'; }
    const stated = bullet.labelCategory ?? section
        ?? firstMatch(BULLET_KEYWORDS, bullet.body);
    if (stated !== null && RISK_CATEGORIES.has(stated)) { return stated; }
    if (isDocumentationOnly(bullet.body)) { return 'documentation'; }
    return stated ?? 'other';
}
