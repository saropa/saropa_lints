/**
 * Implements `SaropaLintsApi.packages` (apiVersion 1) on top of the service
 * and the file readers.
 *
 * `get*` read files only and resolve undefined when there is none; a file
 * with an unknown schema major is refused (undefined) and the reason is
 * recorded once. `refresh` runs the CLI and resolves false on failure, a
 * held lock or an untrusted workspace.
 */

import type { PackageApiService } from './package-api-service';
import { FileRead, readDiff, readSurface, readUsage } from './package-api-files';
import type { SaropaPackagesApi } from './packages-api-types';

/** Builds the exported object. Frozen so a consumer cannot replace members. */
export function createPackagesApi(service: PackageApiService): SaropaPackagesApi {
    const rootOf = (root?: string): string | undefined => root ?? service.root;
    const unwrap = <T>(read: FileRead<T>): T | undefined => {
        if (read.kind === 'refused') { service.noteRefused(read.reason); }
        return read.kind === 'ok' ? read.data : undefined;
    };
    return Object.freeze({
        apiVersion: 1 as const,
        async getStatus(root?: string) {
            if (!rootOf(root)) { return { state: 'missing' as const }; }
            return service.getStatus(rootOf(root));
        },
        async getUsage(options?: { root?: string; package?: string }) {
            const r = rootOf(options?.root);
            return r ? unwrap(readUsage(r, options?.package)) : undefined;
        },
        async getSurface(pkg: string, options?: { root?: string; version?: string }) {
            const r = rootOf(options?.root);
            return r ? unwrap(readSurface(r, pkg, options?.version)) : undefined;
        },
        async getDiff(pkg: string, options?: { root?: string; from?: string; to?: string }) {
            const r = rootOf(options?.root);
            return r ? unwrap(readDiff(r, pkg, options?.from, options?.to)) : undefined;
        },
        refresh(options?: { root?: string; packages?: string[] }) {
            return service.refresh({ root: options?.root, packages: options?.packages });
        },
        onDidChange: service.onDidChangeData,
    });
}
