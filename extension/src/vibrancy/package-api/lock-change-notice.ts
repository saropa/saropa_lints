/**
 * The post-upgrade notice (plan 3.7): after pubspec.lock changes, one
 * notification with an Open button, and (decision 9) a usage and diff pass
 * for the changed packages only.
 *
 * Why a stored snapshot instead of comparing with the previous file read:
 * the change that matters is "since the user last saw What's New in this
 * workspace", which survives reloads. The first snapshot is taken silently,
 * so installing the extension never produces a notice about old upgrades.
 *
 * Bursts (`pub get` rewriting the lock several times) are collapsed by a
 * debounce, so one upgrade session gives one notice.
 */

import * as fs from 'node:fs';
import * as path from 'node:path';
import * as vscode from 'vscode';
import { l10n } from '../../i18n/runtime';
import { changedDirectPackages, directVersions } from './lock-versions';
import type { PackageApiService } from './package-api-service';
import { OPEN_WHATS_NEW_COMMAND } from './whats-new-sidebar';

/** workspaceState key of the last direct-dependency snapshot. */
const SNAPSHOT_KEY = 'saropaLints.packageApi.lockSnapshot';

/** Setting: run the partial refresh automatically after a lockfile change. */
export const REFRESH_AFTER_LOCK_CHANGE_SETTING = 'saropaLints.packageApi.refreshAfterLockChange';

/** Quiet period after the last lock write before acting. */
const DEBOUNCE_MS = 3000;

/** Pure: the notice text for a set of changes. */
export function lockNoticeText(changed: readonly string[], before: Readonly<Record<string, string>>, after: Readonly<Record<string, string>>): string {
    if (changed.length === 1) {
        const pkg = changed[0];
        // A removed or added package has one side missing; a dash keeps the arrow readable.
        return l10n('packageApi.notice.lockChangedOne', { package: pkg, from: before[pkg] ?? '-', to: after[pkg] ?? '-' });
    }
    return l10n('packageApi.notice.lockChangedMany', { count: String(changed.length) });
}

/** Watches the project's pubspec.lock. */
export function registerLockChangeNotice(context: vscode.ExtensionContext, service: PackageApiService): void {
    let timer: ReturnType<typeof setTimeout> | undefined;

    const check = async (): Promise<void> => {
        const root = service.root;
        if (!root) { return; }
        let lock: string;
        try {
            lock = fs.readFileSync(path.join(root, 'pubspec.lock'), 'utf8');
        } catch {
            return;
        }
        const after = directVersions(lock);
        const before = context.workspaceState.get<Record<string, string>>(SNAPSHOT_KEY);
        await context.workspaceState.update(SNAPSHOT_KEY, after);
        // First sighting: record silently.
        if (!before) { return; }
        const changed = changedDirectPackages(before, after);
        if (changed.length === 0 || !service.isEnabled()) { return; }

        const autoRefresh = vscode.workspace.getConfiguration().get<boolean>(REFRESH_AFTER_LOCK_CHANGE_SETTING, true);
        if (autoRefresh && !service.blockedPhase()) {
            // Background: progress in the status area and the view, no second toast.
            void service.refresh({ root, packages: changed, background: true });
        }
        const open = l10n('packageApi.notice.open');
        const choice = await vscode.window.showInformationMessage(lockNoticeText(changed, before, after), open);
        if (choice === open) { await vscode.commands.executeCommand(OPEN_WHATS_NEW_COMMAND); }
    };

    const schedule = (): void => {
        if (timer) { clearTimeout(timer); }
        timer = setTimeout(() => { timer = undefined; void check(); }, DEBOUNCE_MS);
    };

    const root = service.root;
    if (!root) { return; }
    const watcher = vscode.workspace.createFileSystemWatcher(new vscode.RelativePattern(root, 'pubspec.lock'));
    watcher.onDidChange(schedule);
    watcher.onDidCreate(schedule);
    context.subscriptions.push(watcher, { dispose: () => { if (timer) { clearTimeout(timer); } } });
    // Take the first snapshot now, so the first real change is detected.
    schedule();
}
