/**
 * Package API version 1.0.0: the JSON documents written or printed by
 * `dart run saropa_lints package-api`, as plain TypeScript data.
 *
 * Why this file exists: the extension never computes package API results
 * itself (plan section 3.7); it runs the CLI and renders its files. These
 * types mirror the Dart models in `lib/src/package_api/contract/` field for
 * field, so the extension, and any other extension reading
 * `SaropaLintsApi.packages`, sees the same shape the files carry on disk.
 *
 * Rules carried over from the contract (plan section 4.4):
 * - Readers decide on the `schemaVersion` major alone and accept "1",
 *   "1.0" and "1.0.0". An unknown major is refused, never half-read.
 * - Unknown fields are ignored and unknown enum values are treated as
 *   `other`, which is why every enum type below is widened with `string`.
 */

/** Version 1.0.0 of the contract; the only major this build reads. */
export const PACKAGE_API_SCHEMA_MAJOR = 1;

/** Schema names, one per document. Must match `PackageApiSchemas` in Dart. */
export const PACKAGE_API_SCHEMAS = {
    usage: 'saropa.package-usage',
    surface: 'saropa.package-api-surface',
    diff: 'saropa.package-api-diff',
    review: 'saropa.package-api-review',
    status: 'saropa.package-api-status',
    whatsNew: 'saropa.package-api-whats-new',
    index: 'saropa.package-api-index',
} as const;

/** Header every document shares. */
export interface ContractHeader {
    readonly schema: string;
    readonly schemaVersion: string;
    readonly generator: { readonly name: string; readonly version: string; readonly extractionVersion?: number };
    readonly generatedAt?: string | null;
}

// ── usage.json ─────────────────────────────────────────────────────────────

/** One reference site of a package API in the project. */
export interface UsageLocation {
    readonly path: string;
    readonly line: number;
    readonly column: number;
    readonly scope: 'app' | 'test' | 'generated' | string;
    readonly namedArguments: readonly string[];
}

/** One used API of a package, with every location (decision 8: no cap). */
export interface ApiUsage {
    readonly id: string;
    readonly kind: string;
    readonly declaringPackage?: string;
    readonly references: Readonly<Record<string, number>>;
    readonly namedArguments: Readonly<Record<string, number>>;
    readonly locations: readonly UsageLocation[];
}

/** Usage of one dependency. `complete: false` means some files did not resolve. */
export interface PackageUsage {
    readonly name: string;
    readonly version: string;
    readonly dependency: string;
    readonly complete: boolean;
    readonly unresolvedFiles?: number;
    readonly importingFiles: number;
    readonly apisAvailable: number;
    readonly apisUsed: number;
    readonly references: number;
    readonly apis: readonly ApiUsage[];
}

/** `.saropa/package_api/usage.json`. */
export interface PackageUsageFile extends ContractHeader {
    readonly inputs: { readonly pubspecLockSha256: string; readonly sourceDigestSha256: string; readonly roots: readonly string[] };
    readonly packages: readonly PackageUsage[];
}

// ── surface/<package>@<version>.json ───────────────────────────────────────

/** A type reference as the surface records it (`extensionOn.type`). */
export interface TypeRef {
    readonly display: string;
    readonly element: string | null;
    readonly nullable: boolean;
    readonly typeArguments: readonly TypeRef[];
}

/** One public declaration of one package version. */
export interface SurfaceDeclaration {
    readonly id: string;
    readonly kind: string;
    readonly qualifiedName: string;
    readonly libraries: readonly string[];
    readonly declaredIn: string;
    readonly static?: boolean;
    readonly type: string | null;
    readonly typeParameters: ReadonlyArray<{ readonly name: string; readonly bound: string | null }>;
    readonly parameters: ReadonlyArray<{
        readonly name: string; readonly type: string; readonly required: boolean;
        readonly named: boolean; readonly defaultValue: string | null;
    }>;
    readonly supertypes: readonly string[];
    readonly extensionOn?: { readonly typeParameters: ReadonlyArray<{ readonly name: string; readonly bound: string | null }>; readonly type: TypeRef };
    readonly deprecation: { readonly message: string | null } | null;
    readonly doc: string | null;
}

/** A surface file. */
export interface PackageSurfaceFile extends ContractHeader {
    readonly package: string;
    readonly version: string;
    readonly warnings: readonly string[];
    readonly declarations: readonly SurfaceDeclaration[];
}

// ── diff/<package>@<from>..<to>.json ───────────────────────────────────────

/** First release a change appeared in; `exact: false` means a bounded range. */
export interface SinceInfo {
    readonly version: string;
    readonly after: string | null;
    readonly exact: boolean;
}

/** One API change between two versions. */
export interface ApiChange {
    readonly id: string;
    readonly kind: string;
    readonly declarationKind: string;
    readonly libraries: readonly string[];
    readonly breaking: boolean;
    readonly since?: SinceInfo;
    readonly deprecatedSince?: SinceInfo;
    readonly deprecation?: { readonly message: string | null };
    readonly before?: string;
    readonly after?: string;
    readonly changelog: readonly string[];
}

/** A diff file. */
export interface PackageDiffFile extends ContractHeader {
    readonly package: string;
    readonly from: string;
    readonly to: string;
    readonly walked: boolean;
    readonly releases: readonly string[];
    readonly changelogFound: boolean;
    readonly changes: readonly ApiChange[];
    readonly unmatchedChangelog: ReadonlyArray<{ readonly version: string; readonly category: string; readonly text: string }>;
}

// ── status --format json ───────────────────────────────────────────────────

/** Overall state of the package API data for one project. */
export type DataState = 'ready' | 'stale' | 'missing' | 'running' | 'unsupported';

/** One file's state, and the command that fixes it when not ready. */
export interface FileStatus {
    readonly kind: 'index' | 'usage' | 'surface' | 'diff' | 'review' | string;
    readonly path: string;
    readonly state: 'ready' | 'stale' | 'missing' | string;
    readonly package?: string;
    readonly reason?: string;
    readonly command?: string;
}

/** Printed by `package-api status --format json`; never stored. */
export interface PackageStatusReport extends ContractHeader {
    readonly state: DataState | string;
    readonly reason?: string;
    readonly command?: string;
    readonly files: readonly FileStatus[];
}

// ── whats-new --json ───────────────────────────────────────────────────────

/** Advice tier (plan section 3.6). `other` is used for fixes. */
export type AdviceTier = 'check' | 'newOnUsed' | 'replacement' | 'alsoNew' | 'other';

/** One advice item the user can mark done or dismiss. */
export interface AdviceItem {
    readonly itemId: string;
    readonly tier: AdviceTier | string;
    readonly state: 'open' | 'dismissed' | 'done' | string;
    readonly apiId?: string;
    readonly changeKind?: string;
    /** Owner class, so new members and parameters are grouped by class. */
    readonly group?: string;
    readonly references: number;
    readonly breaking: boolean;
    readonly text?: string;
    readonly changelog: readonly string[];
    readonly since?: SinceInfo;
}

/** One release range of one package: just installed, or available. */
export interface RangeAdvice {
    readonly range: 'justInstalled' | 'available' | string;
    readonly from: string;
    readonly to: string;
    readonly items: readonly AdviceItem[];
    /** Exact count of tier 2/3 items left out by the cap of 5. */
    readonly moreCount: number;
    readonly alsoNew: readonly AdviceItem[];
    readonly fixes: readonly AdviceItem[];
}

/** Advice for one direct dependency. */
export interface PackageAdvice {
    readonly package: string;
    readonly reviewedVersion: string;
    readonly installedVersion: string;
    readonly latestVersion: string | null;
    readonly usageComplete: boolean;
    readonly ranges: readonly RangeAdvice[];
}

/** Printed by `package-api whats-new --json`; never stored. */
export interface WhatsNewReport extends ContractHeader {
    readonly stale: boolean;
    readonly staleReasons: readonly string[];
    readonly packages: readonly PackageAdvice[];
}

// ── Schema check ───────────────────────────────────────────────────────────

/** Outcome of checking a decoded document's header. */
export type SchemaCheck<T> =
    | { readonly ok: true; readonly data: T }
    | { readonly ok: false; readonly reason: string };

/**
 * Major of a `schemaVersion` string, or undefined when it does not start with
 * a number. Accepts "1", "1.0" and "1.0.0" alike (plan 4.4).
 */
export function schemaMajorOf(version: unknown): number | undefined {
    if (typeof version !== 'string') { return undefined; }
    const head = version.split('.')[0].trim();
    // Number('') is 0, so an empty head must be rejected explicitly.
    if (head.length === 0) { return undefined; }
    const n = Number(head);
    return Number.isInteger(n) ? n : undefined;
}

/**
 * Checks that `decoded` is the expected document with a readable major.
 *
 * Returns a reason instead of throwing so callers can show it once and carry
 * on: per the negotiation table (plan 4.7) a refused payload reduces what is
 * shown, it never stops the extension.
 */
export function checkSchema<T>(decoded: unknown, expectedSchema: string): SchemaCheck<T> {
    if (typeof decoded !== 'object' || decoded === null || Array.isArray(decoded)) {
        return { ok: false, reason: `not a ${expectedSchema} document` };
    }
    const json = decoded as Record<string, unknown>;
    if (json['schema'] !== expectedSchema) {
        return { ok: false, reason: `expected schema ${expectedSchema}, found ${String(json['schema'] ?? 'none')}` };
    }
    const major = schemaMajorOf(json['schemaVersion']);
    if (major !== PACKAGE_API_SCHEMA_MAJOR) {
        return {
            ok: false,
            reason: `${expectedSchema} schemaVersion ${String(json['schemaVersion'] ?? 'missing')} is not supported; `
                + `this extension reads major ${PACKAGE_API_SCHEMA_MAJOR}`,
        };
    }
    return { ok: true, data: json as unknown as T };
}

/** Parses JSON text and checks its header; malformed text is a refusal, not a throw. */
export function parseContractJson<T>(text: string, expectedSchema: string): SchemaCheck<T> {
    let decoded: unknown;
    try {
        decoded = JSON.parse(text);
    } catch {
        return { ok: false, reason: `${expectedSchema} is not valid JSON` };
    }
    return checkSchema<T>(decoded, expectedSchema);
}
