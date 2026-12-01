/**
 * Owns the What's New state for the active project and every CLI call the
 * feature makes: reading `whats-new --json`, `status --format json`, the
 * item commands (review, dismiss, done) and the multi-step refresh.
 *
 * Why one service: the sidebar row, the reading view, the post-upgrade
 * notice and the public `packages` API all need the same state and must
 * never run two `dart` processes at once. They all go through here, and
 * here every run goes through the queue in `cli-runner.ts`.
 */

import * as vscode from 'vscode';
import { l10n } from '../../i18n/runtime';
import { isPackageApiBusy, isPackageApiWriting, PackageApiRunner, runPackageApiQueued, spawnPackageApi, RunResult } from './cli-runner';
import type { ProgressEvent } from './cli-protocol';
import { PACKAGE_API_SCHEMAS, PackageStatusReport, parseContractJson, WhatsNewReport } from './contract-types';
import type { PackageDataChange, PackageDataStatus } from './packages-api-types';
import { runRefresh, RefreshOptions } from './refresh-runner';
import { setWhatsNewSidebarSummary } from './whats-new-sidebar';
import { sidebarSummary, UtilsSection, WhatsNewState } from './whats-new-state';

/** Setting that turns the whole feature off. */
export const PACKAGE_API_ENABLED_SETTING = 'saropaLints.packageApi.enabled';

/** Collaborators, injectable for tests. */
export interface PackageApiServiceDeps {
    readonly getRoot: () => string | undefined;
    readonly log: (line: string) => void;
    /** Re-renders the sidebar after the row summary changes. */
    readonly refreshSidebar: () => void;
    readonly runner?: PackageApiRunner;
}

/** Progress shown in the reading view while a refresh runs. */
export interface ProgressUpdate {
    readonly text: string;
    readonly percent: number;
}

export class PackageApiService implements vscode.Disposable {
    private _state: WhatsNewState = { phase: 'notScanned' };
    private readonly stateEmitter = new vscode.EventEmitter<WhatsNewState>();
    private readonly progressEmitter = new vscode.EventEmitter<ProgressUpdate>();
    private readonly dataEmitter = new vscode.EventEmitter<PackageDataChange>();
    /** Fires after the state changes (re-render). */
    readonly onDidChangeState = this.stateEmitter.event;
    /** Fires for each progress line while a refresh runs. */
    readonly onProgress = this.progressEmitter.event;
    /** Fires after package API files change, whoever wrote them. */
    readonly onDidChangeData = this.dataEmitter.event;
    /** Reasons already shown for refused files, so each is said once. */
    private readonly refusedSeen = new Set<string>();
    /**
     * When the last of our own CLI runs ended. The file watcher skips its
     * reload right after one: our run already reloaded the list, and the
     * files it wrote would otherwise trigger a second identical `whats-new`.
     */
    lastRunEndedAt = 0;

    constructor(private readonly deps: PackageApiServiceDeps) {}

    get state(): WhatsNewState {
        return this._state;
    }

    /** True while a refresh or any queued CLI run is in progress. */
    get busy(): boolean {
        return this._state.phase === 'scanning' || isPackageApiBusy();
    }

    get root(): string | undefined {
        return this.deps.getRoot();
    }

    /** Output-channel line (diagnostics, not user copy). */
    log(line: string): void {
        this.deps.log(line);
    }

    isEnabled(): boolean {
        return vscode.workspace.getConfiguration().get<boolean>(PACKAGE_API_ENABLED_SETTING, true);
    }

    /** Merges a state change, updates the sidebar summary, and notifies views. */
    setState(patch: Partial<WhatsNewState>): void {
        this._state = { ...this._state, ...patch };
        if (setWhatsNewSidebarSummary(sidebarSummary(this._state))) { this.deps.refreshSidebar(); }
        this.stateEmitter.fire(this._state);
    }

    /** Sets the Saropa Utils section without touching anything else. */
    setUtils(utils: UtilsSection | undefined): void {
        this.setState({ utils });
    }

    /** Records a refused file once (unknown schema major); the view lists them. */
    noteRefused(reason: string): void {
        if (this.refusedSeen.has(reason)) { return; }
        this.refusedSeen.add(reason);
        this.deps.log(`Refused package API file: ${reason}`);
        this.setState({ refused: [...(this._state.refused ?? []), reason] });
    }

    /** Phase to show when nothing can run, or undefined when the CLI may run. */
    blockedPhase(): WhatsNewState['phase'] | undefined {
        if (!this.root) { return 'noProject'; }
        if (!this.isEnabled()) { return 'disabled'; }
        // Explicit `false`: the property is always a boolean in VS Code, and
        // comparing to false keeps hosts without it (tests) from looking untrusted.
        if (vscode.workspace.isTrusted === false) { return 'untrusted'; }
        return undefined;
    }

    /** One queued CLI run against the active (or given) root. */
    run(args: readonly string[], json: boolean, onEvent?: (e: ProgressEvent) => void, cancel?: vscode.CancellationToken, root = this.root): Promise<RunResult> {
        return runPackageApiQueued({ root: root ?? '', args, json, onEvent, cancel }, this.deps.runner ?? spawnPackageApi)
            .finally(() => { this.lastRunEndedAt = Date.now(); });
    }

    /**
     * Reads `whats-new --json` into the state. Read-only on the project, so
     * it runs on view open and after every change. Leaves the previous report
     * in place on failure, so a transient error does not blank the list.
     */
    async loadWhatsNew(): Promise<void> {
        const blocked = this.blockedPhase();
        if (blocked) { this.setState({ phase: blocked }); return; }
        const result = await this.run(['whats-new', '--json'], false);
        // A refresh may have started while this read was queued (opening the
        // view and clicking Refresh). Its scanning phase must survive this
        // earlier read; the refresh applies its own final read when done.
        if (this._state.phase === 'scanning') {
            this.applyWhatsNewReportOnly(result);
            return;
        }
        this.applyWhatsNew(result);
    }

    /** During a refresh: take a newer list if the read succeeded, leave the phase alone. */
    private applyWhatsNewReportOnly(result: RunResult): void {
        if (result.outcome !== 'ok') { return; }
        const parsed = parseContractJson<WhatsNewReport>(result.stdout, PACKAGE_API_SCHEMAS.whatsNew);
        if (parsed.ok) { this.setState({ report: parsed.data }); }
    }

    /** Maps one `whats-new` run onto the state (sets the phase). */
    applyWhatsNew(result: RunResult): void {
        if (result.outcome === 'unsupported') { this.setState({ phase: 'unsupported' }); return; }
        if (result.outcome === 'locked') { this.setState({ phase: 'locked' }); return; }
        if (result.outcome !== 'ok') {
            this.setState({ phase: 'error', error: result.reason || l10n('packageApi.sidebar.descriptionError') });
            return;
        }
        const parsed = parseContractJson<WhatsNewReport>(result.stdout, PACKAGE_API_SCHEMAS.whatsNew);
        if (!parsed.ok) {
            this.noteRefused(parsed.reason);
            this.setState({ phase: 'error', error: parsed.reason });
            return;
        }
        this.setState({ phase: 'ready', report: parsed.data, error: undefined });
    }

    /** Runs `status --format json`; undefined on any failure (the caller decides). */
    async readStatus(root = this.root): Promise<{ result: RunResult; report?: PackageStatusReport }> {
        const result = await this.run(['status'], true, undefined, undefined, root);
        if (result.outcome !== 'ok') { return { result }; }
        const parsed = parseContractJson<PackageStatusReport>(result.stdout, PACKAGE_API_SCHEMAS.status);
        if (!parsed.ok) { this.noteRefused(parsed.reason); return { result }; }
        return { result, report: parsed.data };
    }

    /** The API's `getStatus`: maps the CLI status onto the five public states. */
    async getStatus(root?: string): Promise<PackageDataStatus> {
        // Only a refresh or a writing command counts as running; a queued
        // read-only load (whats-new, status) does not change any file.
        if (this._state.phase === 'scanning' || isPackageApiWriting()) { return { state: 'running' }; }
        const { result, report } = await this.readStatus(root ?? this.root);
        if (result.outcome === 'unsupported') { return { state: 'unsupported', reason: l10n('packageApi.state.unsupported') }; }
        if (result.outcome === 'locked') { return { state: 'running', reason: l10n('packageApi.state.locked') }; }
        if (!report) { return { state: 'missing', reason: result.reason || undefined }; }
        const known = ['ready', 'stale', 'missing', 'running', 'unsupported'];
        // Unknown enum values are treated as other (plan 4.4); "missing" is the safe reading.
        const state = (known.includes(report.state) ? report.state : 'missing') as PackageDataStatus['state'];
        return { state, reason: report.reason, command: report.command };
    }

    /** Runs a refresh (see refresh-runner.ts). Resolves false on failure, lock or no trust. */
    refresh(options: RefreshOptions = {}): Promise<boolean> {
        return runRefresh(this, options);
    }

    /** Fires the public data-change event. */
    fireDataChange(change: PackageDataChange): void {
        this.dataEmitter.fire(change);
    }

    /** Posts progress to open views. */
    fireProgress(update: ProgressUpdate): void {
        this.progressEmitter.fire(update);
    }

    /**
     * review / dismiss / done. Shows a toast for the outcome and reloads the
     * list, so the click always ends in something the user sees.
     */
    async runItemCommand(args: readonly string[], successMessage: string): Promise<boolean> {
        const blocked = this.blockedPhase();
        if (blocked) {
            void vscode.window.showWarningMessage(l10n(blocked === 'untrusted' ? 'packageApi.action.untrusted' : 'packageApi.state.disabled'));
            return false;
        }
        const result = await this.run(args, false);
        if (result.outcome !== 'ok') {
            const reason = result.outcome === 'locked' ? l10n('packageApi.state.locked') : result.reason || result.outcome;
            void vscode.window.showErrorMessage(l10n('packageApi.action.failed', { reason }));
            return false;
        }
        void vscode.window.showInformationMessage(successMessage);
        await this.loadWhatsNew();
        return true;
    }

    dispose(): void {
        this.stateEmitter.dispose();
        this.progressEmitter.dispose();
        this.dataEmitter.dispose();
    }
}
