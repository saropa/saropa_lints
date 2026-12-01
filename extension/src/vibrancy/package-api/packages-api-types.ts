/**
 * `SaropaLintsApi.packages`: the package API version 1.0.0 surface this
 * extension exports to other extensions (plan section 4.7, "Exposed").
 *
 * Why a separate file: `api.ts` re-exports these so consumers such as Saropa
 * Utils can copy the types structurally, and the implementation in
 * `packages-api.ts` can be unit tested without the rest of activation.
 *
 * Contract rules:
 * - `apiVersion` stays 1 for additive changes; removing a member or changing
 *   a meaning raises it.
 * - `get*` only read files and resolve `undefined` when there is none (or
 *   when the file has an unknown schema major, which is refused).
 * - `refresh` runs the CLI. Consumers call it only from an explicit user
 *   action. It resolves false on failure, a held lock, or an untrusted
 *   workspace.
 */

import type * as vscode from 'vscode';
import type { PackageDiffFile, PackageSurfaceFile, PackageUsageFile } from './contract-types';

export type { PackageDiffFile, PackageSurfaceFile, PackageUsageFile } from './contract-types';

/** Overall readiness of one project's package API data. */
export interface PackageDataStatus {
    state: 'ready' | 'stale' | 'missing' | 'running' | 'unsupported';
    /** Why, when not ready. */
    reason?: string;
    /** The CLI command that fixes it, when one exists. */
    command?: string;
}

/** Fired after package API files change, whoever ran the command. */
export interface PackageDataChange {
    /** Workspace folder path the files belong to. */
    root: string;
    kind: 'usage' | 'surface' | 'diff';
    package?: string;
}

/** The `packages` member of `SaropaLintsApi`. */
export interface SaropaPackagesApi {
    readonly apiVersion: 1;
    getStatus(root?: string): Promise<PackageDataStatus>;
    getUsage(options?: { root?: string; package?: string }): Promise<PackageUsageFile | undefined>;
    getSurface(pkg: string, options?: { root?: string; version?: string }): Promise<PackageSurfaceFile | undefined>;
    getDiff(pkg: string, options?: { root?: string; from?: string; to?: string }): Promise<PackageDiffFile | undefined>;
    refresh(options?: { root?: string; packages?: string[] }): Promise<boolean>;
    readonly onDidChange: vscode.Event<PackageDataChange>;
}
