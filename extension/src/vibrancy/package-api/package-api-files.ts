/**
 * Reads package API files from `<root>/.saropa/package_api/`.
 *
 * Why read files directly instead of asking the CLI: the API's `get*`
 * members "only read files" (plan 4.7), so a consumer never pays a
 * `dart run` for data already on disk. Every file is optional; a missing
 * file is `missing`, an unreadable or unknown-major file is `refused` with
 * a reason, and nothing here throws.
 */

import * as fs from 'node:fs';
import * as path from 'node:path';
import {
    PACKAGE_API_SCHEMAS, PackageDiffFile, PackageSurfaceFile, PackageUsageFile, parseContractJson,
} from './contract-types';
import { parseLockPackages } from './lock-versions';

/** Outcome of reading one file. */
export type FileRead<T> =
    | { readonly kind: 'ok'; readonly data: T; readonly path: string }
    | { readonly kind: 'missing' }
    | { readonly kind: 'refused'; readonly reason: string; readonly path: string };

/** Directory of the package API files under a project root. */
export function packageApiDir(root: string): string {
    return path.join(root, '.saropa', 'package_api');
}

/** Reads and schema-checks one file. */
export function readContractFile<T>(filePath: string, schema: string): FileRead<T> {
    let text: string;
    try {
        text = fs.readFileSync(filePath, 'utf8');
    } catch {
        return { kind: 'missing' };
    }
    const checked = parseContractJson<T>(text, schema);
    return checked.ok
        ? { kind: 'ok', data: checked.data, path: filePath }
        : { kind: 'refused', reason: `${path.basename(filePath)}: ${checked.reason}`, path: filePath };
}

/**
 * Package names are Dart identifiers and versions are semver text. Names and
 * versions from an API caller become path segments, so anything else (a
 * slash, `..`) is refused before it can reach outside the directory.
 */
export function isSafePackageName(name: string): boolean {
    return /^[A-Za-z_]\w*$/.test(name);
}

/** See {@link isSafePackageName}; a version may hold dots but never `..` or a separator. */
export function isSafeVersion(version: string): boolean {
    return /^[\w.+-]+$/.test(version) && !version.includes('..');
}

/** Installed version of a package from the project's pubspec.lock, if locked. */
export function installedVersion(root: string, pkg: string): string | undefined {
    try {
        return parseLockPackages(fs.readFileSync(path.join(root, 'pubspec.lock'), 'utf8')).get(pkg)?.version || undefined;
    } catch {
        return undefined;
    }
}

/** `usage.json`, optionally narrowed to one package (the rest dropped, header kept). */
export function readUsage(root: string, pkg?: string): FileRead<PackageUsageFile> {
    const read = readContractFile<PackageUsageFile>(path.join(packageApiDir(root), 'usage.json'), PACKAGE_API_SCHEMAS.usage);
    if (read.kind !== 'ok' || !pkg) { return read; }
    return { ...read, data: { ...read.data, packages: read.data.packages.filter(p => p.name === pkg) } };
}

/**
 * A surface file. `surface/` holds installed versions of direct
 * dependencies; any other version is under `cache/surfaces/` (plan 4.3).
 * Both are tried, installed location first. `version` defaults to installed.
 */
export function readSurface(root: string, pkg: string, version?: string): FileRead<PackageSurfaceFile> {
    if (!isSafePackageName(pkg)) { return { kind: 'missing' }; }
    const v = version ?? installedVersion(root, pkg);
    if (!v || !isSafeVersion(v)) { return { kind: 'missing' }; }
    const name = `${pkg}@${v}.json`;
    const dir = packageApiDir(root);
    const first = readContractFile<PackageSurfaceFile>(path.join(dir, 'surface', name), PACKAGE_API_SCHEMAS.surface);
    if (first.kind !== 'missing') { return first; }
    return readContractFile<PackageSurfaceFile>(path.join(dir, 'cache', 'surfaces', name), PACKAGE_API_SCHEMAS.surface);
}

/** `<package>@<from>..<to>.json` parts, or undefined for any other file name. */
export function parseDiffFileName(fileName: string): { package: string; from: string; to: string } | undefined {
    if (!fileName.endsWith('.json')) { return undefined; }
    const stem = fileName.slice(0, -'.json'.length);
    const at = stem.indexOf('@');
    const dots = stem.indexOf('..', at + 1);
    if (at <= 0 || dots < 0) { return undefined; }
    const from = stem.slice(at + 1, dots);
    const to = stem.slice(dots + 2);
    if (!from || !to) { return undefined; }
    return { package: stem.slice(0, at), from, to };
}

/** Compares dotted numeric versions; pre-release tags sort before the release. */
export function compareVersions(a: string, b: string): number {
    const split = (v: string): [number[], string] => {
        const dash = v.indexOf('-');
        const core = (dash < 0 ? v : v.slice(0, dash)).split('+')[0];
        return [core.split('.').map(n => Number(n) || 0), dash < 0 ? '' : v.slice(dash + 1)];
    };
    const [ac, ap] = split(a);
    const [bc, bp] = split(b);
    for (let i = 0; i < Math.max(ac.length, bc.length); i++) {
        const d = (ac[i] ?? 0) - (bc[i] ?? 0);
        if (d !== 0) { return d; }
    }
    if (ap === bp) { return 0; }
    if (ap === '') { return 1; }
    if (bp === '') { return -1; }
    return comparePreRelease(ap, bp);
}

/**
 * Semantic-version pre-release order: dot-separated identifiers compared
 * left to right, numeric ones numerically and below alphanumeric ones, and
 * a shorter list first when all shared identifiers are equal. Bug fixed:
 * a plain string compare put 1.0.0-beta.10 before 1.0.0-beta.2, so the
 * default "latest `to`" in readDiff could pick the older diff file.
 */
function comparePreRelease(a: string, b: string): number {
    const as = a.split('.');
    const bs = b.split('.');
    for (let i = 0; i < Math.min(as.length, bs.length); i++) {
        const x = as[i];
        const y = bs[i];
        if (x === y) { continue; }
        const xNum = /^\d+$/.test(x);
        const yNum = /^\d+$/.test(y);
        if (xNum && yNum) { return Number(x) - Number(y); }
        // Numeric identifiers have lower precedence than alphanumeric ones.
        if (xNum) { return -1; }
        if (yNum) { return 1; }
        // ASCII order, as semver specifies (not locale order).
        return x < y ? -1 : 1;
    }
    return as.length - bs.length;
}

/**
 * A diff file. Defaults (plan 4.7): `from` is the installed version and
 * `to` is latest, where latest is the highest `to` among diff files that
 * start at `from` (the same rule `whats-new` uses; no network).
 */
export function readDiff(root: string, pkg: string, from?: string, to?: string): FileRead<PackageDiffFile> {
    if (!isSafePackageName(pkg)) { return { kind: 'missing' }; }
    const f = from ?? installedVersion(root, pkg);
    if (!f || !isSafeVersion(f) || (to !== undefined && !isSafeVersion(to))) { return { kind: 'missing' }; }
    const dir = path.join(packageApiDir(root), 'diff');
    let t = to;
    if (!t) {
        let names: string[];
        try {
            names = fs.readdirSync(dir);
        } catch {
            return { kind: 'missing' };
        }
        const targets = names
            .map(parseDiffFileName)
            .filter((d): d is NonNullable<typeof d> => d !== undefined && d.package === pkg && d.from === f)
            .map(d => d.to)
            .sort(compareVersions);
        t = targets[targets.length - 1];
        if (!t) { return { kind: 'missing' }; }
    }
    return readContractFile<PackageDiffFile>(path.join(dir, `${pkg}@${f}..${t}.json`), PACKAGE_API_SCHEMAS.diff);
}
