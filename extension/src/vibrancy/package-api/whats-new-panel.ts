/**
 * Host for the What's New reading view (one panel per window).
 *
 * Re-renders on every service state change and forwards progress lines
 * without a re-render, so the progress bar moves smoothly while the list
 * stays put. Messages from the page map one-to-one onto the item actions
 * of plan 3.6: Mark reviewed, Done, Dismiss, Show where I use this, Write
 * report, plus Refresh and the Saropa Utils reveal/fix/scan buttons.
 */

import * as vscode from 'vscode';
import { l10n } from '../../i18n/runtime';
import { buildWhatsNewHtml } from './whats-new-html';
import type { PackageApiService } from './package-api-service';
import { PACKAGE_API_ENABLED_SETTING } from './package-api-service';
import { showUsageLocations, writeWhatsNewReport } from './whats-new-actions';
import { SAROPA_UTILS_COMMANDS, ScannerApiConsumer } from './scanner-api-consumer';

/** Message shape the page posts (see whats-new-script.ts). */
interface PageMessage {
    readonly type?: string;
    readonly package?: string;
    readonly itemId?: string;
    readonly apiId?: string;
    readonly findingId?: string;
}

export class WhatsNewPanel {
    private static current: WhatsNewPanel | undefined;
    private readonly disposables: vscode.Disposable[] = [];

    /** Opens or reveals the panel, then reloads the list. */
    static createOrShow(service: PackageApiService, utils: ScannerApiConsumer): void {
        if (WhatsNewPanel.current) {
            WhatsNewPanel.current.panel.reveal();
        } else {
            const panel = vscode.window.createWebviewPanel(
                'saropaPackageWhatsNew',
                l10n('packageApi.view.documentTitle'),
                vscode.ViewColumn.One,
                { enableScripts: true, retainContextWhenHidden: true },
            );
            WhatsNewPanel.current = new WhatsNewPanel(panel, service, utils);
        }
        // Saropa Utils is activated only now that the package view needs it.
        void utils.connect();
        // Reload unless a refresh is already producing fresh results.
        if (!service.busy) { void service.loadWhatsNew(); }
    }

    private constructor(
        private readonly panel: vscode.WebviewPanel,
        private readonly service: PackageApiService,
        private readonly utils: ScannerApiConsumer,
    ) {
        this.render();
        this.disposables.push(
            service.onDidChangeState(() => this.render()),
            service.onProgress(p => { void this.panel.webview.postMessage({ type: 'progress', text: p.text, percent: p.percent }); }),
            panel.webview.onDidReceiveMessage(m => { void this.handle(m as PageMessage); }),
            panel.onDidDispose(() => this.dispose()),
        );
    }

    private render(): void {
        this.panel.webview.html = buildWhatsNewHtml(this.service.state);
    }

    /** Re-enables busy buttons when an action ended without a state change. */
    private finished(): void {
        void this.panel.webview.postMessage({ type: 'actionFinished' });
    }

    private async handle(m: PageMessage): Promise<void> {
        try {
            await this.dispatch(m);
        } finally {
            this.finished();
        }
    }

    private async dispatch(m: PageMessage): Promise<void> {
        const root = this.service.root;
        switch (m.type) {
            case 'refresh':
                await this.service.refresh();
                return;
            case 'review':
                if (m.package) { await this.review(m.package); }
                return;
            case 'dismiss':
                if (m.itemId) { await this.service.runItemCommand(['dismiss', m.itemId], l10n('packageApi.action.dismissed')); }
                return;
            case 'done':
                if (m.itemId) { await this.service.runItemCommand(['done', m.itemId], l10n('packageApi.action.done')); }
                return;
            case 'showUsage':
                if (root && m.package && m.apiId) { await showUsageLocations(root, m.package, m.apiId); }
                return;
            case 'writeReport':
            case 'writePackageReport':
            case 'writeItemReport':
                if (root) {
                    await writeWhatsNewReport(root, this.service.state.report, {
                        package: m.type === 'writeReport' ? undefined : m.package,
                        itemId: m.type === 'writeItemReport' ? m.itemId : undefined,
                    });
                }
                return;
            case 'openSettings':
                await vscode.commands.executeCommand('workbench.action.openSettings', PACKAGE_API_ENABLED_SETTING);
                return;
            case 'utilsReveal':
            case 'utilsFix':
                if (m.findingId) {
                    const command = m.type === 'utilsReveal' ? SAROPA_UTILS_COMMANDS.reveal : SAROPA_UTILS_COMMANDS.fix;
                    await vscode.commands.executeCommand(command, { id: m.findingId });
                }
                return;
            case 'utilsRunScan':
                // Explicit user click: the only place their scan is started.
                if (!(await this.utils.runScan())) {
                    void vscode.window.showWarningMessage(l10n('packageApi.utils.scanFailed'));
                }
                return;
            default:
                return;
        }
    }

    /** Mark reviewed: the CLI sets reviewedVersion to the installed version. */
    private async review(pkg: string): Promise<void> {
        const view = this.service.state.report?.packages.find(p => p.package === pkg);
        const version = view?.installedVersion ?? '';
        await this.service.runItemCommand(['review', pkg], l10n('packageApi.action.reviewed', { package: pkg, version }));
    }

    private dispose(): void {
        WhatsNewPanel.current = undefined;
        while (this.disposables.length) { this.disposables.pop()?.dispose(); }
    }
}
