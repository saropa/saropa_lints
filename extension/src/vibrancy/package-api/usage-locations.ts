/**
 * Pure: finds where the project uses the API an advice item is about, for
 * the "Show where I use this" action.
 *
 * Why the fallback chain: many advice items are about something the project
 * cannot be using yet. A new parameter `Tooltip.new(showOnFocus:)` or a new
 * member `Tooltip.foo` has no usage of its own; what the user wants to see
 * is where they call `Tooltip.new` or use `Tooltip`, because that is where
 * the new API would go. So the lookup tries the exact id, then the callable
 * without its parameter suffix, then the owner declaration.
 */

import type { PackageUsageFile, UsageLocation } from './contract-types';

/** Locations found, and which id they were found under. */
export interface LocationMatch {
    /** The id the locations belong to (may be a fallback of the item's id). */
    readonly matchedId: string;
    /** True when matchedId is not the item's own id. */
    readonly isFallback: boolean;
    readonly locations: readonly UsageLocation[];
}

/**
 * Candidate ids, most specific first. Id shape (contract/api_id.dart):
 * `<library>#<qualifiedName>` with an optional `(<param>:)` suffix for
 * parameters, e.g. `package:m/m.dart#Tooltip.new(showOnFocus:)`.
 */
export function candidateIds(apiId: string): string[] {
    const out = [apiId];
    const hash = apiId.indexOf('#');
    if (hash < 0) { return out; }
    const library = apiId.slice(0, hash);
    let name = apiId.slice(hash + 1);
    // Parameter suffix: the callable itself.
    const paren = name.indexOf('(');
    if (paren >= 0) {
        name = name.slice(0, paren);
        out.push(`${library}#${name}`);
    }
    // Member: the owner. Operators such as `Owner.==` keep their owner too.
    const dot = name.indexOf('.');
    if (dot > 0) { out.push(`${library}#${name.slice(0, dot)}`); }
    return [...new Set(out)];
}

/**
 * The library part of an id can differ between the advice item (surface id
 * of the new version) and usage (installed surface id) when a declaration
 * moved between public libraries, so after an exact miss the qualified name
 * alone is compared within the package.
 */
function qualifiedNameOf(id: string): string {
    const hash = id.indexOf('#');
    return hash < 0 ? id : id.slice(hash + 1);
}

/** Finds locations for `apiId` in `pkg`'s usage, sorted by path then line. */
export function findUsageLocations(
    usage: PackageUsageFile | undefined,
    pkg: string,
    apiId: string,
): LocationMatch | undefined {
    const pkgUsage = usage?.packages.find(p => p.name === pkg);
    if (!pkgUsage) { return undefined; }
    for (const id of candidateIds(apiId)) {
        let apis = pkgUsage.apis.filter(a => a.id === id);
        if (apis.length === 0) {
            const qn = qualifiedNameOf(id);
            apis = pkgUsage.apis.filter(a => qualifiedNameOf(a.id) === qn);
        }
        const locations = apis.flatMap(a => a.locations);
        if (locations.length > 0) {
            const sorted = [...locations].sort((a, b) => a.path.localeCompare(b.path) || a.line - b.line || a.column - b.column);
            return { matchedId: id, isFallback: id !== apiId, locations: sorted };
        }
    }
    return { matchedId: apiId, isFallback: false, locations: [] };
}
