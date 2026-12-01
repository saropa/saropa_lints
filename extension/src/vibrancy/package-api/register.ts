/**
 * Activation wiring for package API version 1.0.0 in the extension: the
 * What's New commands and reading view, the post-upgrade notice, the data
 * watcher behind `packages.onDidChange`, the optional Saropa Utils consumer,
 * and the exported `packages` API object.
 *
 * Why one entry point: extension.ts is already very large; it calls this
 * once and gets back the API member to export, so the feature's lifecycle
 * stays in its own folder.
 */

import * as fs from 'node:fs';
import * as path from 'node:path';
import * as vscode from 'vscode';
import { getProjectRoot } from '../../projectRoot';
import { dataChangeFor } from './data-change';
import { registerLockChangeNotice } from './lock-change-notice';
import { packageApiDir } from './package-api-files';
import { PACKAGE_API_ENABLED_SETTING, PackageApiService } from './package-api-service';
import { createPackagesApi } from './packages-api';
import type { SaropaPackagesApi } from './packages-api-types';
import { ScannerApiConsumer } from './scanner-api-consumer';
import { WhatsNewPanel } from './whats-new-panel';
import { OPEN_WHATS_NEW_COMMAND, REFRESH_WHATS_NEW_COMMAND, setWhatsNewSidebarSummary } from './whats-new-sidebar';
import { sidebarSummary } from './whats-new-state';

/** Quiet period before reloading the list after files change on disk. */
const RELOAD_DEBOUNCE_MS = 1500;

/**
 * Registers everything and returns the API member. `refreshSidebar`
 * re-renders the sidebar sections (extension.ts owns them).
 */
export function registerPackageApi(context: vscode.ExtensionContext, refreshSidebar: () => void): SaropaPackagesApi {
    const output = vscode.window.createOutputChannel('Saropa Package API');
    const log = (line: string): void => output.appendLine(`[${new Date().toISOString()}] ${line}`);
    const service = new PackageApiService({ getRoot: getProjectRoot, log, refreshSidebar });

    // Saropa Utils findings beside the package list; never activated until
    // the reading view opens (ScannerApiConsumer.connect).
    const utils = new ScannerApiConsumer(vscode.extensions, log, () => {
        const s = utils.state;
        service.setUtils(s.kind === 'ready'
            ? { kind: 'ready', summary: utils.summary(), findings: utils.findings() }
            : s.kind === 'newer' ? { kind: 'newer', apiVersion: s.apiVersion } : undefined);
    });

    // Initial sidebar text reflects the disabled / no-project state at once.
    const blocked = service.blockedPhase();
    if (blocked) { service.setState({ phase: blocked }); }
    setWhatsNewSidebarSummary(sidebarSummary(service.state));

    context.subscriptions.push(
        output,
        service,
        utils,
        vscode.commands.registerCommand(OPEN_WHATS_NEW_COMMAND, () => WhatsNewPanel.createOrShow(service, utils)),
        vscode.commands.registerCommand(REFRESH_WHATS_NEW_COMMAND, async () => {
            // From the palette or sidebar: open the view too, so progress and
            // the result are visible where the user will read them.
            WhatsNewPanel.createOrShow(service, utils);
            return service.refresh();
        }),
        vscode.workspace.onDidChangeConfiguration(e => {
            if (!e.affectsConfiguration(PACKAGE_API_ENABLED_SETTING)) { return; }
            const now = service.blockedPhase();
            service.setState({ phase: now ?? (service.state.report ? 'ready' : 'notScanned') });
        }),
        vscode.workspace.onDidGrantWorkspaceTrust(() => {
            if (service.state.phase === 'untrusted') { service.setState({ phase: service.state.report ? 'ready' : 'notScanned' }); }
        }),
    );

    registerDataWatcher(context, service);
    registerLockChangeNotice(context, service);
    scheduleInitialLoad(context, service);
    return createPackagesApi(service);
}

/**
 * Fires `packages.onDidChange` for every usage, surface or diff write, from
 * any process, and reloads the list once writes settle (unless a refresh of
 * ours is running; it reloads at its end anyway).
 */
function registerDataWatcher(context: vscode.ExtensionContext, service: PackageApiService): void {
    const root = service.root;
    if (!root) { return; }
    const dir = packageApiDir(root);
    const watcher = vscode.workspace.createFileSystemWatcher(new vscode.RelativePattern(dir, '**/*.json'));
    let timer: ReturnType<typeof setTimeout> | undefined;
    const onFile = (uri: vscode.Uri): void => {
        const change = dataChangeFor(root, path.relative(dir, uri.fsPath));
        if (change) { service.fireDataChange(change); }
        // review.json changes too (dismiss/done from a terminal), so any write reloads.
        if (service.busy || service.blockedPhase()) { return; }
        if (timer) { clearTimeout(timer); }
        timer = setTimeout(() => {
            timer = undefined;
            // Our own run just reloaded (or is reloading); only writes from
            // another process (a terminal, Saropa Utils) need this reload.
            const ownRunJustEnded = Date.now() - service.lastRunEndedAt < RELOAD_DEBOUNCE_MS * 2;
            if (!service.busy && !ownRunJustEnded) { void service.loadWhatsNew(); }
        }, RELOAD_DEBOUNCE_MS);
    };
    watcher.onDidChange(onFile);
    watcher.onDidCreate(onFile);
    context.subscriptions.push(watcher, { dispose: () => { if (timer) { clearTimeout(timer); } } });
}

/** Delay before the first background `whats-new`, so startup work goes first. */
const INITIAL_LOAD_DELAY_MS = 10_000;

/**
 * Fills the sidebar count without the user opening the view, but only in
 * projects that already have package API data. A project that never used
 * the feature gets no `dart run` at startup.
 */
function scheduleInitialLoad(context: vscode.ExtensionContext, service: PackageApiService): void {
    const root = service.root;
    if (!root || service.blockedPhase() || !fs.existsSync(packageApiDir(root))) { return; }
    const timer = setTimeout(() => { if (!service.busy) { void service.loadWhatsNew(); } }, INITIAL_LOAD_DELAY_MS);
    context.subscriptions.push({ dispose: () => clearTimeout(timer) });
}
