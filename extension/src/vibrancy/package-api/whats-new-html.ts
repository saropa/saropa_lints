/**
 * Pure HTML for the What's New reading view (plan 3.7: a reading list
 * grouped by package, not a table).
 *
 * Every dynamic value goes through `escapeHtml`; every visible string goes
 * through `l10n`. Collapsible parts (Also new, Fixes) use native
 * `<details>`, so they work by keyboard with no script.
 */

import { l10n } from '../../i18n/runtime';
import { getDashboardTokens } from '../../views/dashboardChromeStyles';
import { buildWebviewCsp, createWebviewCspNonce, escapeHtml } from '../views/html-utils';
import type { AdviceItem } from './contract-types';
import { apiDisplayName, changeKindLabel, formatTimestamp, itemTitle, rangeLabel, sinceLabel, versionsLabel } from './advice-labels';
import { buildPackageViews, hasPartialUsage, ItemGroup, PackageView, RangeView } from './whats-new-model';
import type { UtilsSection, WhatsNewState } from './whats-new-state';
import { getWhatsNewScript } from './whats-new-script';
import { getWhatsNewStyles } from './whats-new-styles';

/** Most Saropa Utils findings listed inline; the rest are a count. */
const MAX_UTILS_FINDINGS = 20;

/** A button that posts `action` with optional data. */
function button(label: string, action: string, data: Record<string, string | undefined> = {}, primary = false): string {
    const attrs = Object.entries(data)
        .filter(([, v]) => v !== undefined && v !== '')
        .map(([k, v]) => ` data-${k}="${escapeHtml(v as string)}"`)
        .join('');
    return `<button type="button"${primary ? ' class="primary"' : ''} data-action="${action}"${attrs}>${escapeHtml(label)}</button>`;
}

function itemHtml(item: AdviceItem, pkg: string): string {
    const pills = [`<span class="pill">${escapeHtml(changeKindLabel(item.changeKind))}</span>`];
    if (item.breaking) { pills.push(`<span class="pill breaking">${escapeHtml(l10n('packageApi.item.breaking'))}</span>`); }
    const since = sinceLabel(item.since);
    if (since) { pills.push(`<span class="pill">${escapeHtml(since)}</span>`); }
    if (item.references > 0) {
        pills.push(`<span class="pill">${escapeHtml(l10n('packageApi.item.references', { count: String(item.references) }))}</span>`);
    }
    const title = itemTitle(item);
    const api = apiDisplayName(item.apiId);
    const quotes = item.changelog.map(b => `<blockquote>${escapeHtml(b)}</blockquote>`).join('');
    const data = { package: pkg, item: item.itemId, api: item.apiId };
    return `<article class="item">
  <div class="item-title">${escapeHtml(title)}</div>
  ${api && api !== title ? `<div class="item-api">${escapeHtml(api)}</div>` : ''}
  <div class="pills">${pills.join('')}</div>
  ${quotes}
  <div class="actions">
    ${button(l10n('packageApi.item.done'), 'done', data)}
    ${button(l10n('packageApi.item.dismiss'), 'dismiss', data)}
    ${item.apiId ? button(l10n('packageApi.item.showUsage'), 'showUsage', data) : ''}
    ${button(l10n('packageApi.item.writeReport'), 'writeItemReport', data)}
  </div>
</article>`;
}

function groupsHtml(groups: readonly ItemGroup[], pkg: string): string {
    return groups.map(g => {
        const items = g.items.map(i => itemHtml(i, pkg)).join('');
        return g.group ? `<div class="group"><div class="group-label">${escapeHtml(g.group)}</div>${items}</div>` : items;
    }).join('');
}

function listDetails(summary: string, items: readonly AdviceItem[]): string {
    if (items.length === 0) { return ''; }
    const rows = items.map(i => `<li>${escapeHtml(itemTitle(i))}</li>`).join('');
    return `<details><summary>${escapeHtml(summary)}</summary><ul>${rows}</ul></details>`;
}

function rangeHtml(r: RangeView, pkg: string): string {
    const parts: string[] = [];
    if (r.check.length > 0) {
        parts.push(`<div class="tier"><h4>${escapeHtml(l10n('packageApi.tier.check'))}</h4>`
            + `<p class="hint">${escapeHtml(l10n('packageApi.tier.checkHint'))}</p>${groupsHtml(r.check, pkg)}</div>`);
    }
    if (r.newOnUsed.length > 0 || r.moreCount > 0) {
        const more = r.moreCount > 0 ? `<p class="more">${escapeHtml(l10n('packageApi.tier.more', { count: String(r.moreCount) }))}</p>` : '';
        parts.push(`<div class="tier"><h4>${escapeHtml(l10n('packageApi.tier.newOnUsed'))}</h4>`
            + `<p class="hint">${escapeHtml(l10n('packageApi.tier.newOnUsedHint'))}</p>${groupsHtml(r.newOnUsed, pkg)}${more}</div>`);
    }
    parts.push(listDetails(l10n('packageApi.tier.alsoNew', { count: String(r.alsoNew.length) }), r.alsoNew));
    parts.push(listDetails(l10n('packageApi.tier.fixes', { count: String(r.fixes.length) }), r.fixes));
    const body = parts.filter(p => p.length > 0).join('');
    if (body.length === 0) { return ''; }
    return `<div class="range"><h3>${escapeHtml(rangeLabel(r.range, r.from, r.to))}</h3>${body}</div>`;
}

function packageHtml(view: PackageView): string {
    const versions = versionsLabel(view.reviewedVersion, view.installedVersion, view.latestVersion);
    const count = view.openCount > 0
        ? l10n('packageApi.package.openCount', { count: String(view.openCount) })
        : l10n('packageApi.package.nothingOpen');
    return `<section class="pkg" aria-label="${escapeHtml(view.name)}">
  <div class="pkg-head">
    <div><h2>${escapeHtml(view.name)}</h2><div class="pkg-meta">${escapeHtml(versions)} · ${escapeHtml(count)}</div></div>
    <div class="actions">
      ${button(l10n('packageApi.package.markReviewed'), 'review', { package: view.name }, true)}
      ${button(l10n('packageApi.item.writeReport'), 'writePackageReport', { package: view.name })}
    </div>
  </div>
  ${view.ranges.map(r => rangeHtml(r, view.name)).join('')}
</section>`;
}

function utilsHtml(utils: UtilsSection | undefined): string {
    if (!utils) { return ''; }
    const title = `<h2>${escapeHtml(l10n('packageApi.utils.title'))}</h2>`;
    if (utils.kind === 'newer') {
        return `<section class="pkg utils">${title}<p class="banner warn">${escapeHtml(l10n('packageApi.utils.newer', { version: String(utils.apiVersion) }))}</p></section>`;
    }
    const summary = utils.summary
        ? `<div class="pkg-meta">${escapeHtml(l10n('packageApi.utils.summary', { total: String(utils.summary.total), fixable: String(utils.summary.fixable) }))}</div>`
        : '';
    const shown = utils.findings.slice(0, MAX_UTILS_FINDINGS);
    const rows = shown.map(f => {
        const upgrade = f.needsUpgrade ? `<span class="pill">${escapeHtml(l10n('packageApi.utils.needsUpgrade', { version: f.needsUpgrade.minVersion }))}</span>` : '';
        return `<div class="finding"><div>${escapeHtml(f.message)}</div>
  <div class="loc">${escapeHtml(`${f.file}:${f.line}`)} · ${escapeHtml(f.ruleId)}</div>${upgrade ? `<div class="pills">${upgrade}</div>` : ''}
  <div class="actions">${button(l10n('packageApi.utils.reveal'), 'utilsReveal', { finding: f.id })}${f.fixable ? button(l10n('packageApi.utils.fix'), 'utilsFix', { finding: f.id }) : ''}</div></div>`;
    }).join('');
    const rest = utils.findings.length - shown.length;
    const more = rest > 0 ? `<p class="more">${escapeHtml(l10n('packageApi.utils.more', { count: String(rest) }))}</p>` : '';
    const none = utils.findings.length === 0 ? `<p class="more">${escapeHtml(l10n('packageApi.utils.none'))}</p>` : '';
    return `<section class="pkg utils"><div class="pkg-head"><div>${title}${summary}</div>
  <div class="actions">${button(l10n('packageApi.utils.runScan'), 'utilsRunScan')}</div></div>${none}${rows}${more}</section>`;
}

/** Banner and empty-state markup for the current phase. */
function phaseHtml(state: WhatsNewState, views: readonly PackageView[]): string {
    const banner = (text: string, kind = ''): string => `<div class="banner ${kind}" role="status">${escapeHtml(text)}</div>`;
    const empty = (text: string, extra = ''): string => `<div class="empty"><p>${escapeHtml(text)}</p>${extra}</div>`;
    const refresh = button(l10n('packageApi.view.refresh'), 'refresh', {}, true);
    switch (state.phase) {
        case 'noProject': return empty(l10n('packageApi.state.noProject'));
        case 'disabled': return empty(l10n('packageApi.state.disabled'), button(l10n('packageApi.state.openSettings'), 'openSettings', {}, true));
        case 'unsupported': return empty(l10n('packageApi.state.unsupported'));
        case 'untrusted': return empty(l10n('packageApi.state.untrusted'));
        default: break;
    }
    const out: string[] = [];
    if (state.phase === 'locked') { out.push(banner(l10n('packageApi.state.locked'), 'warn')); }
    if (state.phase === 'error') { out.push(banner(l10n('packageApi.state.error', { reason: state.error ?? '' }), 'error')); }
    for (const reason of state.refused ?? []) { out.push(banner(l10n('packageApi.state.refused', { reason }), 'warn')); }
    if (state.report?.stale) {
        out.push(banner(l10n('packageApi.state.stale', { reasons: state.report.staleReasons.join('; ') }), 'warn'));
    }
    if (hasPartialUsage(state.report)) { out.push(banner(l10n('packageApi.state.partial'), 'warn')); }
    if (!state.report && state.phase !== 'scanning') { out.push(empty(l10n('packageApi.state.notScanned'), refresh)); }
    if (!state.report && state.phase === 'scanning') { out.push(empty(l10n('packageApi.state.scanning'))); }
    if (state.report && views.length === 0) { out.push(empty(l10n('packageApi.state.nothingNew'))); }
    return out.join('');
}

/** Full document for the webview. */
export function buildWhatsNewHtml(state: WhatsNewState): string {
    const nonce = createWebviewCspNonce();
    const scanning = state.phase === 'scanning';
    // In these phases nothing can run, so neither the toolbar nor an old
    // report is shown: the page is just the explanation.
    const showToolbar = !['noProject', 'disabled', 'unsupported', 'untrusted'].includes(state.phase);
    const views = showToolbar ? buildPackageViews(state.report) : [];
    const toolbar = showToolbar
        ? `<div class="wn-toolbar">${scanning
            ? `<button type="button" class="primary" disabled aria-busy="true">${escapeHtml(l10n('packageApi.view.refreshing'))}</button>`
            : button(l10n('packageApi.view.refresh'), 'refresh', {}, true)}${views.length > 0 ? button(l10n('packageApi.view.writeReport'), 'writeReport') : ''}</div>`
        : '';
    const percent = state.progressPercent ?? 0;
    const progress = `<div class="progress" id="wn-progress"${scanning ? '' : ' hidden'}>
  <div class="progress-bar" role="progressbar" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${percent}" aria-label="${escapeHtml(l10n('packageApi.progress.title'))}">
    <div class="progress-fill" id="wn-progress-fill" style="width:${percent}%"></div></div>
  <div class="progress-text" id="wn-progress-text" aria-live="polite">${escapeHtml(state.progressText ?? '')}</div></div>`;
    const generated = state.report?.generatedAt
        ? `<p>${escapeHtml(l10n('packageApi.view.generatedAt', { time: formatTimestamp(state.report.generatedAt) }))}</p>` : '';
    return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta http-equiv="Content-Security-Policy" content="${buildWebviewCsp(nonce)}">
<title>${escapeHtml(l10n('packageApi.view.documentTitle'))}</title>
<style nonce="${nonce}">${getDashboardTokens()}${getWhatsNewStyles()}</style>
</head>
<body data-busy-label="${escapeHtml(l10n('packageApi.view.working'))}">
<main class="wn">
  <header class="wn-hero">
    <div><h1>${escapeHtml(l10n('packageApi.view.title'))}</h1><p>${escapeHtml(l10n('packageApi.view.subtitle'))}</p>${generated}</div>
    ${toolbar}
  </header>
  ${progress}
  ${phaseHtml(state, views)}
  ${views.map(packageHtml).join('')}
  ${utilsHtml(state.utils)}
</main>
<script nonce="${nonce}">${getWhatsNewScript()}</script>
</body>
</html>`;
}
