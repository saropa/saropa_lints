/**
 * The multi-step package-api refresh, with visible progress.
 *
 * Steps: `status` (what is missing or stale) → the planned writing commands
 * (`refresh-plan.ts`) one at a time → `whats-new --json`. Progress shows step
 * N of M, overall percent, the CLI's own phase counter and elapsed time, in a
 * cancellable notification (or the window status area for the automatic
 * post-upgrade run) and in the reading view.
 *
 * Why a failing step does not stop the rest: one package's diff can fail
 * (offline, a private host) while every other package is fine. Each failure
 * is collected and shown, and the list is still reloaded. Exit 75 (another
 * package-api run holds the project lock) and an unsupported CLI do stop the
 * run, because every later step would fail the same way.
 */

import * as fs from 'node:fs';
import * as path from 'node:path';
import * as vscode from 'vscode';
import { l10n } from '../../i18n/runtime';
import { formatElapsed, overallPercent, ProgressEvent } from './cli-protocol';
import type { PackageApiService } from './package-api-service';
import { parseLockPackages } from './lock-versions';
import { planRefresh, PlannedStep } from './refresh-plan';

/** Options for one refresh. */
export interface RefreshOptions {
    /** Workspace folder; defaults to the active project. */
    readonly root?: string;
    /** Limit to these packages (decision 9 after a lockfile change). */
    readonly packages?: readonly string[];
    /** Automatic run: progress in the status area instead of a notification. */
    readonly background?: boolean;
}

/** Localized label for one step. */
export function stepLabel(step: PlannedStep): string {
    const command = step.args[0];
    if (command === 'usage') { return l10n('packageApi.step.usage'); }
    if (command === 'surface') { return l10n('packageApi.step.surface', { package: step.package ?? '' }); }
    if (command === 'diff') { return l10n('packageApi.step.diff', { package: step.package ?? '' }); }
    return l10n('packageApi.step.other', { command: step.args.join(' ') });
}

function readLock(root: string): ReturnType<typeof parseLockPackages> {
    try {
        return parseLockPackages(fs.readFileSync(path.join(root, 'pubspec.lock'), 'utf8'));
    } catch {
        return new Map();
    }
}

/** Runs the refresh. Resolves true only when every step succeeded. */
export async function runRefresh(service: PackageApiService, options: RefreshOptions): Promise<boolean> {
    const root = options.root ?? service.root;
    const blocked = service.blockedPhase();
    if (!root || blocked) {
        if (blocked) { service.setState({ phase: blocked }); }
        return false;
    }
    if (service.state.phase === 'scanning') { return false; }
    const started = Date.now();
    service.setState({ phase: 'scanning', error: undefined, progressText: l10n('packageApi.progress.status'), progressPercent: 0 });

    const location = options.background ? vscode.ProgressLocation.Window : vscode.ProgressLocation.Notification;
    return vscode.window.withProgress(
        { location, title: l10n('packageApi.progress.title'), cancellable: !options.background },
        async (progress, token) => {
            let reported = 0;
            const report = (text: string, percent: number): void => {
                // withProgress takes increments; the view takes absolute values.
                progress.report({ message: text, increment: Math.max(0, percent - reported) });
                reported = Math.max(reported, percent);
                service.setState({ progressText: text, progressPercent: percent });
                service.fireProgress({ text, percent });
            };
            const elapsed = (): string => formatElapsed((Date.now() - started) / 1000);

            const status = await service.readStatus(root);
            if (status.result.outcome === 'unsupported') { service.setState({ phase: 'unsupported' }); return false; }
            if (status.result.outcome === 'locked') { service.setState({ phase: 'locked' }); return false; }
            if (status.result.outcome === 'canceled' || token.isCancellationRequested) { return finishCanceled(service); }

            const steps = planRefresh({ status: status.report, locked: readLock(root), packages: options.packages });
            const failures: string[] = [];
            for (let i = 0; i < steps.length; i++) {
                if (token.isCancellationRequested) { return finishCanceled(service); }
                const step = steps[i];
                const label = stepLabel(step);
                // Compute the percent once, outside the l10n params object: the CI key checker
                // read the nested call's `0` argument as an extra interpolation parameter.
                const startPercent = overallPercent(i, steps.length, 0, null);
                report(l10n('packageApi.progress.step', {
                    step: String(i + 1), steps: String(steps.length), percent: String(startPercent), label, elapsed: elapsed(),
                }), startPercent);
                const onEvent = (e: ProgressEvent): void => {
                    if (e.event === 'warning') { service.log(`package-api ${e.command}: ${e.message}`); return; }
                    const pct = overallPercent(i, steps.length, e.done, e.total);
                    report(l10n('packageApi.progress.phase', {
                        step: String(i + 1), steps: String(steps.length), percent: String(pct), label, phase: e.phase,
                        done: String(e.done), total: e.total === null ? '?' : String(e.total), elapsed: elapsed(),
                    }), pct);
                };
                const result = await service.run(step.args, false, onEvent, token, root);
                if (result.outcome === 'canceled') { return finishCanceled(service); }
                if (result.outcome === 'locked') { service.setState({ phase: 'locked' }); return false; }
                if (result.outcome === 'unsupported') { service.setState({ phase: 'unsupported' }); return false; }
                if (result.outcome !== 'ok') {
                    failures.push(`${step.args.join(' ')}: ${result.reason || result.outcome}`);
                    service.log(`package-api ${step.args.join(' ')} failed: ${result.reason}`);
                    continue;
                }
                // No data-change event here: the file watcher in register.ts
                // fires it for every write, whoever ran the command, so firing
                // here too would announce each file twice.
            }

            report(l10n('packageApi.progress.readingResults'), 100);
            const whatsNew = await service.run(['whats-new', '--json'], false, undefined, undefined, root);
            service.applyWhatsNew(whatsNew);
            service.setState({ progressText: undefined, progressPercent: undefined });
            if (failures.length > 0 && service.state.phase === 'ready') {
                // Keep the list, and say what failed in the banner.
                service.setState({ phase: 'error', error: failures.join('; ') });
            }
            if (!options.background) {
                void vscode.window.showInformationMessage(l10n('packageApi.progress.done', { elapsed: elapsed() }));
            }
            return failures.length === 0 && whatsNew.outcome === 'ok';
        },
    );
}

function finishCanceled(service: PackageApiService): boolean {
    service.setState({ phase: service.state.report ? 'ready' : 'notScanned', progressText: undefined, progressPercent: undefined });
    void vscode.window.showInformationMessage(l10n('packageApi.progress.canceled'));
    return false;
}
