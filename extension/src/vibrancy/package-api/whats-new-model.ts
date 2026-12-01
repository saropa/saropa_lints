/**
 * Pure view model for the What's New reading list (plan sections 3.6, 3.7).
 *
 * Why a separate model: the sidebar count, the reading view and the
 * "Write report" Markdown must agree on what counts as unreviewed. Deriving
 * all three from one function means they cannot drift.
 *
 * The CLI has already tiered and capped the items (component d): tier 1 is
 * uncapped, tiers 2 and 3 share a cap of 5 per package with an exact
 * `moreCount`, tier 4 is in `alsoNew`, fixes are separate. Dismissed and
 * done items are included by the CLI for state, so this model filters on
 * `state` for display and counting.
 */

import type { AdviceItem, PackageAdvice, RangeAdvice, WhatsNewReport } from './contract-types';

/** Items of one tier, grouped by owner class (plan 3.6: "grouped by class"). */
export interface ItemGroup {
    /** Owner class or other group label; undefined for ungrouped items. */
    readonly group?: string;
    readonly items: readonly AdviceItem[];
}

/** One release range ready to render. */
export interface RangeView {
    readonly range: RangeAdvice['range'];
    readonly from: string;
    readonly to: string;
    readonly check: readonly ItemGroup[];
    readonly newOnUsed: readonly ItemGroup[];
    readonly moreCount: number;
    /** Tier 4: shown as a count, expandable. */
    readonly alsoNew: readonly AdviceItem[];
    /** Collapsed under a count. */
    readonly fixes: readonly AdviceItem[];
    readonly openCount: number;
}

/** One package ready to render. */
export interface PackageView {
    readonly name: string;
    readonly reviewedVersion: string;
    readonly installedVersion: string;
    readonly latestVersion: string | null;
    readonly usageComplete: boolean;
    readonly ranges: readonly RangeView[];
    readonly openCount: number;
}

/** True for an item still waiting on the user. */
export function isOpen(item: AdviceItem): boolean {
    return item.state === 'open';
}

/** Groups items by `group`, keeping first-seen order (the CLI's ranking). */
export function groupItems(items: readonly AdviceItem[]): ItemGroup[] {
    const groups = new Map<string, AdviceItem[]>();
    const order: string[] = [];
    for (const item of items) {
        const key = item.group ?? '';
        if (!groups.has(key)) { groups.set(key, []); order.push(key); }
        groups.get(key)!.push(item);
    }
    return order.map(key => ({ group: key === '' ? undefined : key, items: groups.get(key)! }));
}

/**
 * Open items that count toward "unreviewed": tiers 1-3. Tier 4 is a count
 * the user expands on demand, and fixes are collapsed, so neither inflates
 * the sidebar number (plan 3.6: unused APIs are never listed as a set).
 */
function openActionable(range: RangeAdvice): number {
    return range.items.filter(isOpen).length;
}

/** Builds the view of one range. */
export function buildRangeView(range: RangeAdvice): RangeView {
    const open = range.items.filter(isOpen);
    return {
        range: range.range,
        from: range.from,
        to: range.to,
        check: groupItems(open.filter(i => i.tier === 'check')),
        // Tier 3 shares tier 2's cap, so they render as one list in the CLI's order.
        newOnUsed: groupItems(open.filter(i => i.tier === 'newOnUsed' || i.tier === 'replacement')),
        moreCount: range.moreCount,
        alsoNew: range.alsoNew.filter(isOpen),
        fixes: range.fixes.filter(isOpen),
        openCount: openActionable(range),
    };
}

/** Builds one package view. Ranges keep the CLI's order (just installed first). */
export function buildPackageView(p: PackageAdvice): PackageView {
    const ranges = p.ranges.map(buildRangeView);
    return {
        name: p.package,
        reviewedVersion: p.reviewedVersion,
        installedVersion: p.installedVersion,
        latestVersion: p.latestVersion,
        usageComplete: p.usageComplete,
        ranges,
        openCount: ranges.reduce((n, r) => n + r.openCount, 0),
    };
}

/**
 * Packages with anything to show, most open items first, then by name.
 * A package whose ranges hold only an Also-new count is kept, so tier 4
 * stays reachable, but it sorts last.
 */
export function buildPackageViews(report: WhatsNewReport | undefined): PackageView[] {
    if (!report) { return []; }
    return report.packages
        .map(buildPackageView)
        .filter(v => v.ranges.some(r => r.openCount > 0 || r.alsoNew.length > 0 || r.fixes.length > 0))
        .sort((a, b) => b.openCount - a.openCount || a.name.localeCompare(b.name));
}

/** The sidebar's unreviewed count: open tier 1-3 items across all packages. */
export function unreviewedCount(report: WhatsNewReport | undefined): number {
    if (!report) { return 0; }
    let n = 0;
    for (const p of report.packages) {
        for (const r of p.ranges) { n += openActionable(r); }
    }
    return n;
}

/** True when any package's usage pass was partial, for the partial-resolution banner. */
export function hasPartialUsage(report: WhatsNewReport | undefined): boolean {
    return !!report && report.packages.some(p => !p.usageComplete);
}
