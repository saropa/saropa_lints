/**
 * Optional consumer of Saropa Utils' `ScannerApi` (plan 4.7, "Consumed").
 *
 * Why there is no hard dependency: Saropa Utils is a separate extension the
 * user may never install. The manifest has no `extensionDependencies`, the
 * types below are copied structurally from their
 * `extension/src/api/api-types.ts`, and every row of the negotiation table
 * degrades to "section hidden" rather than an error:
 *
 * | Case                               | Behavior                                  |
 * |------------------------------------|-------------------------------------------|
 * | Not installed or disabled          | `absent`; no notification                 |
 * | Activation throws, or no exports   | `absent`; one output-channel line         |
 * | Exports without the expected shape | `absent`                                  |
 * | Optional member missing            | `typeof` check before calling; omitted    |
 * | `apiVersion` higher than known     | `newer`; not called; said once            |
 * | Installed or enabled later         | re-checked on `extensions.onDidChange`    |
 *
 * The host is injected so tests drive every row with stand-in extensions.
 */

/** Extension id of Saropa Utils. */
export const SAROPA_UTILS_EXTENSION_ID = 'saropa.saropa-utils';

/** Highest ScannerApi version this build understands. */
export const KNOWN_SCANNER_API_VERSION = 1;

/** Their reveal and fix commands; both take `{ id }`. */
export const SAROPA_UTILS_COMMANDS = {
    reveal: 'saropaUtils.revealFinding',
    fix: 'saropaUtils.fixFinding',
} as const;

/** Structural copy of their `ScannerFinding` (optional fields as of b317d62). */
export interface ScannerFinding {
    readonly id: string;
    readonly kind: string;
    readonly ruleId: string;
    readonly file: string;
    readonly line: number;
    readonly column: number;
    readonly endLine: number;
    readonly endColumn: number;
    readonly severity: 'info' | 'warning' | string;
    readonly message: string;
    readonly confidence?: number;
    readonly fixable: boolean;
    readonly fixSafety?: string;
    readonly clusterId?: string;
    readonly needsUpgrade?: { readonly minVersion: string };
    readonly root?: string;
}

/** Structural copy of their `ScannerSummary`. */
export interface ScannerSummary {
    readonly total: number;
    readonly files: number;
    readonly fixable: number;
    readonly warnings: number;
    readonly infos: number;
    readonly clusters: number;
    readonly running: boolean;
}

/** Disposable-returning event, the shape of `vscode.Event<void>`. */
export type VoidEvent = (listener: () => void) => { dispose(): void };

/** Structural copy of their `ScannerApi` (apiVersion 1). */
export interface ScannerApi {
    readonly apiVersion: number;
    getVersion(): string;
    getFindings(filter?: { file?: string; ruleId?: string; kind?: string; fixableOnly?: boolean }): readonly ScannerFinding[];
    getSummary(): ScannerSummary;
    runScan(options?: { file?: string }): Promise<boolean>;
    readonly onDidChange: VoidEvent;
    /** Optional addition; checked with typeof before use. */
    getUtilsVersionInfo?: () => unknown;
}

/** The parts of `vscode.extensions` this consumer needs. */
export interface ExtensionsHost {
    getExtension(id: string): { readonly isActive: boolean; readonly exports: unknown; activate(): Thenable<unknown> } | undefined;
    readonly onDidChange: (listener: () => void) => { dispose(): void };
}

/** Negotiated connection state. */
export type ScannerConnection =
    | { readonly kind: 'absent' }
    | { readonly kind: 'newer'; readonly apiVersion: number }
    | { readonly kind: 'ready'; readonly api: ScannerApi };

/** True when `value` has every required ScannerApi member. */
export function isScannerApi(value: unknown): value is ScannerApi {
    if (typeof value !== 'object' || value === null) { return false; }
    const v = value as Record<string, unknown>;
    return typeof v['apiVersion'] === 'number'
        && typeof v['getVersion'] === 'function'
        && typeof v['getFindings'] === 'function'
        && typeof v['getSummary'] === 'function'
        && typeof v['runScan'] === 'function'
        && typeof v['onDidChange'] === 'function';
}

/**
 * Applies the version rule to exports. A higher `apiVersion` is reported as
 * `newer` before the shape check, because a newer API may legitimately have
 * removed a member this build expects; it must not be called either way.
 */
export function negotiate(exportsValue: unknown): ScannerConnection {
    if (typeof exportsValue === 'object' && exportsValue !== null) {
        const version = (exportsValue as Record<string, unknown>)['apiVersion'];
        if (typeof version === 'number' && version > KNOWN_SCANNER_API_VERSION) {
            return { kind: 'newer', apiVersion: version };
        }
    }
    return isScannerApi(exportsValue) ? { kind: 'ready', api: exportsValue } : { kind: 'absent' };
}

/**
 * Tracks the Saropa Utils connection. Activation happens lazily, only when
 * the package view asks (`connect`), so this extension never wakes Saropa
 * Utils at startup.
 */
export class ScannerApiConsumer {
    private connection: ScannerConnection = { kind: 'absent' };
    private changeSub: { dispose(): void } | undefined;
    private hostSub: { dispose(): void } | undefined;
    private saidNewer = false;
    private wanted = false;

    constructor(
        private readonly host: ExtensionsHost,
        /** Output-channel line writer; diagnostics only, never a toast. */
        private readonly log: (line: string) => void,
        /** Called when findings or the connection change, so the view re-renders. */
        private readonly onChanged: () => void,
    ) {}

    /** Current state without activating anything. */
    get state(): ScannerConnection {
        return this.connection;
    }

    /**
     * Activates and negotiates. Safe to call repeatedly; the result of an
     * earlier successful connect is reused.
     */
    async connect(): Promise<ScannerConnection> {
        this.wanted = true;
        // Installed or enabled later: re-check whenever the extension set changes.
        if (!this.hostSub) {
            this.hostSub = this.host.onDidChange(() => { void this.reconnect(); });
        }
        if (this.connection.kind === 'ready') { return this.connection; }
        return this.reconnect();
    }

    private async reconnect(): Promise<ScannerConnection> {
        if (!this.wanted) { return this.connection; }
        const ext = this.host.getExtension(SAROPA_UTILS_EXTENSION_ID);
        let exportsValue: unknown;
        if (ext) {
            try {
                exportsValue = ext.isActive ? ext.exports : await ext.activate();
            } catch (e) {
                this.log(`Saropa Utils activation failed; treating it as absent: ${e instanceof Error ? e.message : String(e)}`);
                exportsValue = undefined;
            }
            if (exportsValue === undefined || exportsValue === null) {
                this.log('Saropa Utils has no exports; treating it as absent.');
            }
        }
        this.setConnection(ext ? negotiate(exportsValue) : { kind: 'absent' });
        return this.connection;
    }

    private setConnection(next: ScannerConnection): void {
        this.changeSub?.dispose();
        this.changeSub = undefined;
        this.connection = next;
        if (next.kind === 'newer' && !this.saidNewer) {
            // Said once per session; the view shows the same fact inline.
            this.saidNewer = true;
            this.log(`Saropa Utils ScannerApi ${next.apiVersion} is newer than ${KNOWN_SCANNER_API_VERSION}; not calling it.`);
        }
        if (next.kind === 'ready') {
            try {
                this.changeSub = next.api.onDidChange(() => this.onChanged());
            } catch (e) {
                this.log(`Saropa Utils onDidChange failed: ${e instanceof Error ? e.message : String(e)}`);
            }
        }
        // Every negotiation can change what the section shows (appear, hide,
        // switch to the "newer" notice), so the view always re-renders.
        this.onChanged();
    }

    /** Findings, or empty when not connected or when the call throws. */
    findings(): readonly ScannerFinding[] {
        if (this.connection.kind !== 'ready') { return []; }
        try {
            return this.connection.api.getFindings();
        } catch (e) {
            this.log(`Saropa Utils getFindings failed: ${e instanceof Error ? e.message : String(e)}`);
            return [];
        }
    }

    /** Summary, or undefined when not connected or when the call throws. */
    summary(): ScannerSummary | undefined {
        if (this.connection.kind !== 'ready') { return undefined; }
        try {
            return this.connection.api.getSummary();
        } catch (e) {
            this.log(`Saropa Utils getSummary failed: ${e instanceof Error ? e.message : String(e)}`);
            return undefined;
        }
    }

    /** Optional version detail; undefined when the member is missing (older ScannerApi). */
    utilsVersionInfo(): unknown {
        if (this.connection.kind !== 'ready') { return undefined; }
        const fn = this.connection.api.getUtilsVersionInfo;
        if (typeof fn !== 'function') { return undefined; }
        try {
            return fn.call(this.connection.api);
        } catch {
            return undefined;
        }
    }

    /** Runs their scan; only ever called from an explicit user click. */
    async runScan(): Promise<boolean> {
        if (this.connection.kind !== 'ready') { return false; }
        try {
            return await this.connection.api.runScan();
        } catch (e) {
            this.log(`Saropa Utils runScan failed: ${e instanceof Error ? e.message : String(e)}`);
            return false;
        }
    }

    dispose(): void {
        this.changeSub?.dispose();
        this.hostSub?.dispose();
    }
}
