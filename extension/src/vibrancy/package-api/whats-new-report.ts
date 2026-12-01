/**
 * Pure Markdown for the "Write report" action.
 *
 * Why Markdown: the report is something the user pastes into a ticket, a
 * review or an AI tool, the same as the existing opportunities report
 * (`opportunities-panel.ts`), and it is written beside it under `reports/`.
 * It lists exactly what the reading view shows: open items only, the same
 * tiers and groups, the same caps and counts.
 */

import { l10n } from '../../i18n/runtime';
import type { AdviceItem, PackageUsageFile, WhatsNewReport } from './contract-types';
import { apiDisplayName, changeKindLabel, itemTitle, rangeLabel, sinceLabel, versionsLabel } from './advice-labels';
import { findUsageLocations } from './usage-locations';
import { buildPackageViews, hasPartialUsage, ItemGroup, PackageView } from './whats-new-model';

/** What to include: every package, one package, or one item. */
export interface ReportScope {
    readonly package?: string;
    readonly itemId?: string;
}

/** Cap on locations listed per item, so one heavily used class cannot bury the report. */
const MAX_LOCATIONS_PER_ITEM = 10;

function itemLines(item: AdviceItem, pkg: string, usage: PackageUsageFile | undefined): string[] {
    const meta = [changeKindLabel(item.changeKind)];
    if (item.breaking) { meta.push(l10n('packageApi.item.breaking')); }
    const since = sinceLabel(item.since);
    if (since) { meta.push(since); }
    if (item.references > 0) { meta.push(l10n('packageApi.report.references', { count: String(item.references) })); }
    const lines = [`- **${itemTitle(item)}** (${meta.join(', ')})`];
    const api = apiDisplayName(item.apiId);
    if (api && api !== itemTitle(item)) { lines.push(`  - \`${api}\``); }
    for (const bullet of item.changelog) { lines.push(`  - > ${bullet}`); }
    if (item.apiId) {
        const match = findUsageLocations(usage, pkg, item.apiId);
        const locations = match?.locations ?? [];
        if (locations.length > 0) {
            const shown = locations.slice(0, MAX_LOCATIONS_PER_ITEM).map(l => `\`${l.path}:${l.line}\``);
            const rest = locations.length - shown.length;
            lines.push(`  - ${l10n('packageApi.report.usedAt')}: ${shown.join(', ')}${rest > 0 ? ` (+${rest})` : ''}`);
        }
    }
    return lines;
}

function groupLines(groups: readonly ItemGroup[], pkg: string, usage: PackageUsageFile | undefined, itemId?: string): string[] {
    const out: string[] = [];
    for (const g of groups) {
        const items = itemId ? g.items.filter(i => i.itemId === itemId) : g.items;
        if (items.length === 0) { continue; }
        if (g.group) { out.push(`- ${g.group}`); }
        for (const item of items) {
            // Grouped items are indented one level under their class.
            out.push(...itemLines(item, pkg, usage).map(l => (g.group ? `  ${l}` : l)));
        }
    }
    return out;
}

function packageLines(view: PackageView, usage: PackageUsageFile | undefined, itemId?: string): string[] {
    const out = [`## ${view.name}`, '', versionsLabel(view.reviewedVersion, view.installedVersion, view.latestVersion), ''];
    for (const r of view.ranges) {
        const check = groupLines(r.check, view.name, usage, itemId);
        const added = groupLines(r.newOnUsed, view.name, usage, itemId);
        // A single-item report skips the counts: they describe the whole list.
        const showCounts = !itemId;
        if (check.length === 0 && added.length === 0 && !(showCounts && (r.alsoNew.length > 0 || r.fixes.length > 0))) { continue; }
        out.push(`### ${rangeLabel(r.range, r.from, r.to)}`, '');
        if (check.length > 0) { out.push(`#### ${l10n('packageApi.tier.check')}`, '', ...check, ''); }
        if (added.length > 0) { out.push(`#### ${l10n('packageApi.tier.newOnUsed')}`, '', ...added, ''); }
        if (showCounts && r.moreCount > 0) { out.push(l10n('packageApi.report.moreNotShown', { count: String(r.moreCount) }), ''); }
        if (showCounts && r.alsoNew.length > 0) {
            out.push(`#### ${l10n('packageApi.report.alsoNew', { count: String(r.alsoNew.length) })}`, '');
            out.push(...r.alsoNew.map(i => `- ${itemTitle(i)}`), '');
        }
        if (showCounts && r.fixes.length > 0) {
            out.push(`#### ${l10n('packageApi.report.fixes', { count: String(r.fixes.length) })}`, '');
            out.push(...r.fixes.map(i => `- ${itemTitle(i)}`), '');
        }
    }
    return out;
}

/** Builds the report, or undefined when the scope has nothing in it. */
export function buildWhatsNewMarkdown(
    report: WhatsNewReport | undefined,
    usage: PackageUsageFile | undefined,
    scope: ReportScope,
    generatedAt: Date,
): string | undefined {
    const views = buildPackageViews(report).filter(v => !scope.package || v.name === scope.package);
    const sections = views.map(v => packageLines(v, usage, scope.itemId)).filter(lines => lines.length > 4);
    if (sections.length === 0) { return undefined; }
    const head = [`# ${l10n('packageApi.report.title')}`, '', l10n('packageApi.report.generated', { time: generatedAt.toISOString() }), ''];
    if (report?.stale) { head.push(`> ${l10n('packageApi.report.stale', { reasons: report.staleReasons.join('; ') })}`, ''); }
    if (hasPartialUsage(report)) { head.push(`> ${l10n('packageApi.report.partial')}`, ''); }
    return [...head, ...sections.flat()].join('\n').trimEnd() + '\n';
}
