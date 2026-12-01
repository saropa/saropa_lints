/**
 * Pure: which package-api commands a refresh runs, in which order.
 *
 * Why the extension plans this instead of one "do everything" CLI command:
 * the version 1.0.0 CLI has one command per file (plan 3.7), and `status`
 * already names the fixing command for every missing or stale file. The
 * extension runs those hints, plus the one thing `status` cannot know about
 * without the network: the installed-to-latest diff of each hosted direct
 * dependency (`whats-new` only shows the Available range from that file).
 */

import { argsFromFixingCommand } from './cli-protocol';
import type { PackageStatusReport } from './contract-types';
import type { LockedPackage } from './lock-versions';
import { isDirectDependency } from './lock-versions';

/** One planned CLI run. */
export interface PlannedStep {
    readonly args: readonly string[];
    /** Package the step is about, for progress text; undefined for `usage`. */
    readonly package?: string;
}

/** Inputs to {@link planRefresh}. */
export interface RefreshInputs {
    readonly status: PackageStatusReport | undefined;
    readonly locked: ReadonlyMap<string, LockedPackage>;
    /** Restrict to these packages (a partial refresh); undefined means all. */
    readonly packages?: readonly string[];
}

// Surfaces first (diffs and usage ids read them), then diffs, then usage,
// which also reads installed surfaces to fill `apisAvailable`.
const ORDER: Record<string, number> = { surface: 0, diff: 1, usage: 2 };

/**
 * Builds the ordered, de-duplicated step list.
 *
 * Partial refresh (decision 9, after a lockfile change): only steps about the
 * named packages, and `usage --package` for those still direct, so the
 * usage pass does not recount the whole project.
 */
export function planRefresh(inputs: RefreshInputs): PlannedStep[] {
    const only = inputs.packages ? new Set(inputs.packages) : undefined;
    const steps = new Map<string, PlannedStep>();
    const add = (args: readonly string[], pkg?: string): void => {
        const key = args.join(' ');
        if (!steps.has(key)) { steps.set(key, { args, package: pkg }); }
    };

    for (const file of inputs.status?.files ?? []) {
        if (file.state === 'ready') { continue; }
        const args = argsFromFixingCommand(file.command);
        if (!args) { continue; }
        // A full `usage` hint is replaced by the partial form below when the
        // refresh is limited to some packages.
        if (args[0] === 'usage') {
            if (!only) { add(['usage']); }
            continue;
        }
        if (only && (!file.package || !only.has(file.package))) { continue; }
        add(args, file.package);
    }

    for (const p of inputs.locked.values()) {
        if (!isDirectDependency(p) || p.source !== 'hosted') { continue; }
        if (only && !only.has(p.name)) { continue; }
        // Installed to latest: the CLI defaults --from to installed and --to
        // to the latest release, writing an empty diff when already latest.
        add(['diff', p.name], p.name);
    }

    if (only) {
        const present = [...only].filter(n => {
            const p = inputs.locked.get(n);
            return p !== undefined && isDirectDependency(p);
        }).sort();
        // The CLI exits 2 for a package that is no longer direct, so removed
        // packages are left out; any partial run drops them from usage.json.
        if (present.length > 0) {
            add(['usage', ...present.flatMap(n => ['--package', n])]);
        }
    } else if (![...steps.values()].some(s => s.args[0] === 'usage') && inputs.status === undefined) {
        // No status at all (first run): count usage once anyway.
        add(['usage']);
    }

    return [...steps.values()].sort((a, b) => (ORDER[a.args[0]] ?? 9) - (ORDER[b.args[0]] ?? 9));
}
