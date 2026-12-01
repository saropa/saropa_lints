/**
 * Pure: maps a changed file under `.saropa/package_api/` to the public
 * `PackageDataChange` it announces, or undefined for files that are not part
 * of the API's change kinds (index.json, review.json, the lock, caches).
 *
 * Why cached surfaces are excluded: `cache/surfaces/` holds versions that
 * are not installed (the `since` walk); a diff run writes dozens of them,
 * and consumers only ever ask for the diff it produces.
 */

import type { PackageDataChange } from './packages-api-types';
import { parseDiffFileName } from './package-api-files';

/** `relative` uses forward or back slashes, relative to `.saropa/package_api/`. */
export function dataChangeFor(root: string, relative: string): PackageDataChange | undefined {
    const parts = relative.split(/[\\/]/).filter(p => p.length > 0);
    if (parts.length === 1 && parts[0] === 'usage.json') { return { root, kind: 'usage' }; }
    if (parts.length !== 2) { return undefined; }
    const [dir, file] = parts;
    if (dir === 'surface' && file.endsWith('.json')) {
        const at = file.indexOf('@');
        return at > 0 ? { root, kind: 'surface', package: file.slice(0, at) } : undefined;
    }
    if (dir === 'diff') {
        const parsed = parseDiffFileName(file);
        return parsed ? { root, kind: 'diff', package: parsed.package } : undefined;
    }
    return undefined;
}
