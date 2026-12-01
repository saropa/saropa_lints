/**
 * "Show where I use this" and "Write report" for the What's New view.
 *
 * Both read files only (usage.json) and never run the CLI, so they are
 * instant and work while a refresh is running.
 */

import * as vscode from 'vscode';
import { l10n } from '../../i18n/runtime';
import { reportsUri } from '../../reportsPaths';
import { formatTimestamp } from '../services/report-utils';
import { openAtLine } from '../views/opportunities-panel';
import { apiDisplayName } from './advice-labels';
import type { WhatsNewReport } from './contract-types';
import { readUsage } from './package-api-files';
import { findUsageLocations } from './usage-locations';
import { buildWhatsNewMarkdown, ReportScope } from './whats-new-report';

/**
 * Lists the usage sites of an item's API in a quick pick and opens the
 * chosen one. With one site it opens directly. Says so when there is no
 * usage data or no site, so the click never looks ignored.
 */
export async function showUsageLocations(root: string, pkg: string, apiId: string): Promise<void> {
    const usage = readUsage(root, pkg);
    if (usage.kind !== 'ok') {
        void vscode.window.showInformationMessage(l10n('packageApi.action.usageMissing'));
        return;
    }
    const api = apiDisplayName(apiId);
    const match = findUsageLocations(usage.data, pkg, apiId);
    if (!match || match.locations.length === 0) {
        void vscode.window.showInformationMessage(l10n('packageApi.action.noUsage', { api }));
        return;
    }
    if (match.isFallback) {
        // New parameters and members are not used yet; the owner's sites are
        // where they would go, and the toast says that is what is shown.
        void vscode.window.showInformationMessage(
            l10n('packageApi.action.usageFallback', { api, matched: apiDisplayName(match.matchedId) }),
        );
    }
    const rootUri = vscode.Uri.file(root);
    if (match.locations.length === 1) {
        await openAtLine(rootUri, match.locations[0].path, match.locations[0].line);
        return;
    }
    const picked = await vscode.window.showQuickPick(
        match.locations.map(l => ({
            label: `${l.path}:${l.line}`,
            description: l.namedArguments.length > 0 ? `${l.scope} · ${l.namedArguments.join(', ')}` : l.scope,
            location: l,
        })),
        { placeHolder: l10n('packageApi.action.pickUsage', { api }), matchOnDescription: true },
    );
    if (picked) { await openAtLine(rootUri, picked.location.path, picked.location.line); }
}

/** File-name-safe form of a package name or item id. */
function safePart(text: string): string {
    return text.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 60);
}

/**
 * Writes the Markdown report under `reports/`, copies its absolute path and
 * says where it went: the same convention as the opportunities report, so
 * users find both in one place.
 */
export async function writeWhatsNewReport(root: string, report: WhatsNewReport | undefined, scope: ReportScope): Promise<boolean> {
    const usage = readUsage(root);
    const now = new Date();
    const markdown = buildWhatsNewMarkdown(report, usage.kind === 'ok' ? usage.data : undefined, scope, now);
    if (!markdown) {
        void vscode.window.showInformationMessage(l10n('packageApi.action.nothingToReport'));
        return false;
    }
    try {
        const dir = reportsUri(vscode.Uri.file(root));
        await vscode.workspace.fs.createDirectory(dir);
        const suffix = scope.itemId ? `_${safePart(scope.itemId)}` : scope.package ? `_${safePart(scope.package)}` : '';
        const file = vscode.Uri.joinPath(dir, `${formatTimestamp(now)}_package_whats_new${suffix}.md`);
        await vscode.workspace.fs.writeFile(file, Buffer.from(markdown, 'utf8'));
        await vscode.env.clipboard.writeText(file.fsPath);
        void vscode.window.showInformationMessage(l10n('packageApi.action.reportWritten', { path: file.fsPath }));
        return true;
    } catch (e) {
        void vscode.window.showErrorMessage(l10n('packageApi.action.reportFailed', { error: e instanceof Error ? e.message : String(e) }));
        return false;
    }
}
