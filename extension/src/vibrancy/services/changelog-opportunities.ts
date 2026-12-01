/**
 * Changelog opportunity miner.
 *
 * Turns the per-version changelog bullets already fetched by
 * `changelog-service` into ranked *adoption opportunities* — "here is a new
 * feature you could start using" — using only text heuristics, no AI.
 *
 * The classification has a deliberate ceiling: it can say WHAT is new and
 * whether the project already references the named API, but it cannot judge
 * whether a feature semantically fits a specific call site. The UI must frame
 * results as "review these" rather than "apply this for you".
 *
 * Pure module: takes `ChangelogEntry[]` plus caller-supplied project facts
 * (import file count, symbols seen in source) and returns plain data. No
 * `vscode` import so it is fully unit-testable.
 */

import { ChangelogEntry } from '../types';
import { extractApiNames } from './changelog-api-names';
import {
    classifyBullet,
    headingCategory,
    OpportunityCategory,
    splitLabel,
} from './changelog-classify';
import { joinWrappedBullets } from './changelog-markdown';

// Re-exported so existing importers keep one entry point for the miner.
export type { OpportunityCategory };
export { extractApiNames };

/** One classified changelog bullet. */
export interface ChangelogBullet {
    /** Cleaned bullet text (markdown list marker and code fences stripped). */
    readonly text: string;
    /** Version the bullet was published under. */
    readonly version: string;
    /** Heuristic category. */
    readonly category: OpportunityCategory;
    /**
     * Candidate API symbol names named in the bullet (backtick spans,
     * multi-hump PascalCase types, dotted member access, `call()` forms).
     * Empty when the bullet names no identifiable API.
     */
    readonly apiNames: readonly string[];
}

/** Result of mining one package's changelog delta. */
export interface PackageOpportunities {
    /** Bullets worth adopting (category `added` or `changed`), newest first. */
    readonly opportunities: readonly ChangelogBullet[];
    /** Every classified bullet, for a full "what changed" view. */
    readonly all: readonly ChangelogBullet[];
    /** Count of `opportunities`. */
    readonly opportunityCount: number;
    /** Deduped union of API names across the opportunity bullets. */
    readonly apiNames: readonly string[];
}

/**
 * Mine a package's changelog entries (already filtered to the
 * current→latest delta by `changelog-service`) into adoption opportunities.
 */
export function mineOpportunities(
    entries: readonly ChangelogEntry[],
): PackageOpportunities {
    const all: ChangelogBullet[] = [];

    for (const entry of entries) {
        all.push(...classifyEntryBullets(entry));
    }

    // `added` and `changed` are the only adoption-worthy categories. `changed`
    // is weaker (may be a behavioral tweak rather than a new capability) but
    // still something a consumer might act on, so it is included and the UI can
    // distinguish via `category`.
    const opportunities = all.filter(
        b => b.category === 'added' || b.category === 'changed',
    );

    const apiNames = dedupe(opportunities.flatMap(b => b.apiNames));

    return {
        opportunities,
        all,
        opportunityCount: opportunities.length,
        apiNames,
    };
}

/** Classify every bullet within a single version entry's markdown body. */
function classifyEntryBullets(entry: ChangelogEntry): ChangelogBullet[] {
    // Wrapped bullets are rejoined first so each item is one complete line.
    const lines = joinWrappedBullets(entry.body).split('\n');
    const bullets: ChangelogBullet[] = [];

    // Category implied by the most recent section header (`### Added` etc.).
    // `null` — no header, or one naming no category — leaves each bullet to be
    // judged by its own wording.
    let section: OpportunityCategory | null = null;
    let inFence = false;

    for (const rawLine of lines) {
        const line = rawLine.trim();
        // Lines inside code samples are code, not changes.
        if (/^(?:```|~~~)/.test(line)) { inFence = !inFence; continue; }
        if (inFence) { continue; }

        const heading = line.match(/^#{1,6}\s+(.+)$/);
        if (heading) {
            section = headingCategory(heading[1]);
            continue;
        }

        // Bulleted and numbered items; prose and quotes are ignored.
        const item = line.match(/^(?:[-*+]|\d{1,3}[.)])\s+(.+)$/);
        if (!item) { continue; }

        const bullet = splitLabel(item[1].trim());
        bullets.push({
            text: bullet.text,
            version: entry.version,
            category: classifyBullet(bullet, section),
            apiNames: extractApiNames(bullet.text),
        });
    }

    return bullets;
}

/**
 * Ranking inputs the caller gathers from the project: how many source files
 * import the package, and which candidate symbols already appear in project
 * source.
 */
export interface ProjectUsageFacts {
    /** Number of project source files that import/export the package. */
    readonly importFileCount: number;
    /**
     * Symbols already referenced anywhere in project source. An opportunity
     * whose API names are all in this set is "already adopted" and ranks
     * lower; one with a symbol absent from it is a genuinely new capability.
     */
    readonly usedSymbols: ReadonlySet<string>;
}

/** Ranked view of one package's opportunities against project usage. */
export interface OpportunityRanking {
    /** Opportunities naming at least one symbol the project does not yet use. */
    readonly adoptableCount: number;
    /** API names from opportunities that are absent from project source. */
    readonly unusedApiNames: readonly string[];
    /**
     * Relevance score (0–100). Higher = more worth surfacing: scales with how
     * many genuinely-new capabilities exist and how heavily the project already
     * leans on the package. A package the project barely imports is demoted
     * even when its changelog is rich.
     */
    readonly score: number;
}

/**
 * Rank a package's opportunities against project usage facts.
 *
 * Score model (documented so the weights are tunable, not magic):
 *  - `adoptableCount` (new features you don't already use) is the base driver,
 *    10 points each, because unused-but-available is the whole point.
 *  - An informational floor of 2 points per remaining opportunity keeps
 *    "already adopted / no-symbol" changes visible but low.
 *  - A usage multiplier reflects investment: a package imported in many files
 *    is one whose new features are likelier to matter. 0 imports halves the
 *    score (dev-only/transitive); heavy use boosts up to 1.5×.
 */
export function rankOpportunities(
    opp: PackageOpportunities,
    facts: ProjectUsageFacts,
): OpportunityRanking {
    const unused = new Set<string>();
    let adoptableCount = 0;

    for (const bullet of opp.opportunities) {
        const newSymbols = bullet.apiNames.filter(
            n => !facts.usedSymbols.has(n),
        );
        if (bullet.apiNames.length > 0 && newSymbols.length > 0) {
            adoptableCount++;
            for (const s of newSymbols) { unused.add(s); }
        }
    }

    const informational = opp.opportunityCount - adoptableCount;
    const base = adoptableCount * 10 + informational * 2;
    const multiplier = usageMultiplier(facts.importFileCount);
    const score = Math.min(100, Math.round(base * multiplier));

    return {
        adoptableCount,
        unusedApiNames: [...unused],
        score,
    };
}

/** Usage multiplier: demote unused packages, boost heavily-used ones. */
function usageMultiplier(importFileCount: number): number {
    if (importFileCount === 0) { return 0.5; }
    if (importFileCount <= 3) { return 1; }
    return 1.5;
}

/** Stable dedupe preserving first-seen order. */
function dedupe(values: readonly string[]): string[] {
    const seen = new Set<string>();
    const out: string[] = [];
    for (const v of values) {
        if (!seen.has(v)) {
            seen.add(v);
            out.push(v);
        }
    }
    return out;
}
