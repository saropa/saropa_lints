/**
 * Pure pubspec.lock reading for the package API feature.
 *
 * Why not reuse `parsePubspecLock` from pubspec-parser.ts: that parser needs
 * the pubspec.yaml direct-dependency lists to tell direct from transitive.
 * The lock already records it (`dependency: "direct main"`), and the package
 * API only cares about direct and dev dependencies (decision 6: transitive
 * packages are not counted), so reading that one field keeps this module
 * independent of pubspec.yaml parsing.
 */

/** One locked package. */
export interface LockedPackage {
    readonly name: string;
    readonly version: string;
    /** Raw `dependency:` value: "direct main", "direct dev", "transitive", ... */
    readonly dependency: string;
    /** Raw `source:` value: hosted, git, path, sdk. */
    readonly source: string;
}

// Host-side TypeScript (not a webview template literal), so regexes are safe.
const PACKAGE_LINE = /^ {2}([A-Za-z_][\w-]*):\s*$/;
const FIELD_LINE = /^ {4}(dependency|version|source):\s*"?([^"\s#]+(?: [^"\s#]+)?)"?/;

/** Parses the `packages:` section of a pubspec.lock. Unknown lines are skipped. */
export function parseLockPackages(lock: string): Map<string, LockedPackage> {
    const out = new Map<string, LockedPackage>();
    let inPackages = false;
    let current: { name: string; version: string; dependency: string; source: string } | null = null;
    const flush = (): void => {
        if (current) { out.set(current.name, { ...current }); }
        current = null;
    };
    for (const raw of lock.split(/\r?\n/)) {
        // Top-level keys (no indent) open or close the packages section; the
        // `sdks:` section that follows has the same two-space shape and must
        // not be read as packages.
        if (/^\S/.test(raw)) {
            flush();
            inPackages = raw.startsWith('packages:');
            continue;
        }
        if (!inPackages) { continue; }
        const pkg = PACKAGE_LINE.exec(raw);
        if (pkg) {
            flush();
            current = { name: pkg[1], version: '', dependency: '', source: '' };
            continue;
        }
        const field = FIELD_LINE.exec(raw);
        if (field && current) { current[field[1] as 'dependency' | 'version' | 'source'] = field[2]; }
    }
    flush();
    return out;
}

/** True for direct main, dev and overridden dependencies (the counted set). */
export function isDirectDependency(p: LockedPackage): boolean {
    return p.dependency.startsWith('direct');
}

/** Name to version for the direct dependencies only; stored as the snapshot. */
export function directVersions(lock: string): Record<string, string> {
    const out: Record<string, string> = {};
    for (const p of parseLockPackages(lock).values()) {
        if (isDirectDependency(p)) { out[p.name] = p.version; }
    }
    return out;
}

/**
 * Direct dependencies whose version changed, were added, or were removed
 * between two snapshots, sorted by name.
 *
 * Removed packages are reported too, because removing a dependency is still
 * a lockfile change worth a notice. Callers that run `usage --package` must
 * pass only names still present in `after`: the CLI exits 2 for a package
 * that is no longer a direct dependency, and any partial run already drops
 * removed packages from usage.json.
 */
export function changedDirectPackages(
    before: Readonly<Record<string, string>>,
    after: Readonly<Record<string, string>>,
): string[] {
    const names = new Set([...Object.keys(before), ...Object.keys(after)]);
    return [...names].filter(n => before[n] !== after[n]).sort();
}
