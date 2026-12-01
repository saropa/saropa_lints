/**
 * Package API version 1.0.0: the What's New model, sidebar summary, report
 * Markdown, "Show where I use this" lookup, and the reading view's HTML and
 * client script (evaluated in jsdom, not string-matched).
 */

import '../register-vscode-mock';
import * as assert from 'assert';
import { JSDOM } from 'jsdom';
import { buildPackageViews, groupItems, hasPartialUsage, unreviewedCount } from '../../../vibrancy/package-api/whats-new-model';
import { sidebarSummary } from '../../../vibrancy/package-api/whats-new-state';
import { buildWhatsNewMarkdown } from '../../../vibrancy/package-api/whats-new-report';
import { candidateIds, findUsageLocations } from '../../../vibrancy/package-api/usage-locations';
import { buildWhatsNewHtml } from '../../../vibrancy/package-api/whats-new-html';
import type { WhatsNewState } from '../../../vibrancy/package-api/whats-new-state';
import { item, pkgAdvice, range, usageFile, whatsNew } from './fixtures';

const LIB = 'package:material_ui/material_ui.dart';

/** A report with one package covering every tier and state. */
function sampleReport() {
    return whatsNew([
        pkgAdvice('material_ui', [
            range({
                items: [
                    item({ itemId: 'i1', tier: 'check', apiId: `${LIB}#Tooltip.message`, changeKind: 'deprecated', references: 2, text: 'Tooltip.message is deprecated' }),
                    item({ itemId: 'i2', tier: 'newOnUsed', group: 'Tooltip', apiId: `${LIB}#Tooltip.new(showOnFocus:)`, changeKind: 'parameterAdded', since: { version: '1.12.0', after: '1.11.1', exact: true } }),
                    item({ itemId: 'i3', tier: 'replacement', group: 'Tooltip', apiId: `${LIB}#Tooltip.richMessage`, changeKind: 'added' }),
                    item({ itemId: 'i4', tier: 'newOnUsed', state: 'dismissed', apiId: `${LIB}#X.y` }),
                    item({ itemId: 'i5', tier: 'check', state: 'done', apiId: `${LIB}#Z` }),
                ],
                moreCount: 3,
                alsoNew: [item({ itemId: 'a1', tier: 'alsoNew', apiId: `${LIB}#Brand<new>`, text: 'Brand<new> & co' })],
                fixes: [item({ itemId: 'f1', tier: 'other', text: 'Fixes tooltip flicker' })],
            }),
            range({ range: 'available', from: '1.12.0', to: '1.13.0', items: [item({ itemId: 'i6', tier: 'check', breaking: true, changeKind: 'removed', apiId: `${LIB}#Old` })] }),
        ], { latestVersion: '1.13.0' }),
        pkgAdvice('quiet_pkg', [range({ items: [item({ itemId: 'q1', state: 'done' })] })]),
    ]);
}

describe('package-api What\'s New model', () => {
    it('counts open tier 1-3 items only (not dismissed, done, also-new or fixes)', () => {
        assert.strictEqual(unreviewedCount(sampleReport()), 4);
        assert.strictEqual(unreviewedCount(undefined), 0);
    });

    it('groups by class keeping order, merges tiers 2 and 3, and hides packages with nothing to show', () => {
        const views = buildPackageViews(sampleReport());
        assert.deepStrictEqual(views.map(v => v.name), ['material_ui']);
        const [justInstalled, available] = views[0].ranges;
        assert.deepStrictEqual(justInstalled.check.map(g => g.items.map(i => i.itemId)), [['i1']]);
        assert.deepStrictEqual(justInstalled.newOnUsed.map(g => [g.group, g.items.map(i => i.itemId)]), [['Tooltip', ['i2', 'i3']]]);
        assert.strictEqual(justInstalled.moreCount, 3);
        assert.strictEqual(available.openCount, 1);
        assert.deepStrictEqual(groupItems([item({ itemId: 'x' })]).map(g => g.group), [undefined]);
    });

    it('flags partial usage', () => {
        assert.strictEqual(hasPartialUsage(sampleReport()), false);
        assert.strictEqual(hasPartialUsage(whatsNew([pkgAdvice('p', [], { usageComplete: false })])), true);
    });

    it('sidebar: count wins while scanning; disabled and unsupported override it', () => {
        const report = sampleReport();
        assert.deepStrictEqual(sidebarSummary({ phase: 'scanning', report }), { descriptionKey: 'packageApi.sidebar.descriptionCount', count: 4 });
        assert.strictEqual(sidebarSummary({ phase: 'disabled', report }).descriptionKey, 'packageApi.sidebar.descriptionDisabled');
        assert.strictEqual(sidebarSummary({ phase: 'unsupported' }).descriptionKey, 'packageApi.sidebar.descriptionUnsupported');
        assert.strictEqual(sidebarSummary({ phase: 'notScanned' }).descriptionKey, 'packageApi.sidebar.descriptionNotScanned');
        assert.strictEqual(sidebarSummary({ phase: 'ready', report: whatsNew([]) }).descriptionKey, 'packageApi.sidebar.descriptionNone');
        assert.strictEqual(sidebarSummary({ phase: 'error' }).descriptionKey, 'packageApi.sidebar.descriptionError');
    });
});

describe('package-api usage lookup', () => {
    it('falls back from parameter to callable to owner', () => {
        assert.deepStrictEqual(candidateIds(`${LIB}#Tooltip.new(showOnFocus:)`), [
            `${LIB}#Tooltip.new(showOnFocus:)`, `${LIB}#Tooltip.new`, `${LIB}#Tooltip`,
        ]);
        assert.deepStrictEqual(candidateIds('noHash'), ['noHash']);
    });

    it('returns sorted locations and says when it fell back', () => {
        const match = findUsageLocations(usageFile(), 'material_ui', `${LIB}#Tooltip.new(showOnFocus:)`);
        assert.ok(match);
        assert.strictEqual(match.isFallback, true);
        assert.strictEqual(match.matchedId, `${LIB}#Tooltip.new`);
        assert.deepStrictEqual(match.locations.map(l => `${l.path}:${l.line}`), ['lib/a.dart:12', 'lib/b.dart:40']);
    });

    it('matches by qualified name when the library part differs', () => {
        const match = findUsageLocations(usageFile(), 'material_ui', 'package:material_ui/src/theme.dart#TooltipThemeData');
        assert.strictEqual(match?.locations.length, 1);
        assert.strictEqual(match?.isFallback, false);
    });

    it('is empty for an unused API and undefined for an unknown package', () => {
        assert.strictEqual(findUsageLocations(usageFile(), 'material_ui', `${LIB}#Nothing`)?.locations.length, 0);
        assert.strictEqual(findUsageLocations(usageFile(), 'other', `${LIB}#Tooltip`), undefined);
    });
});

describe('package-api report Markdown', () => {
    const at = new Date('2026-12-01T12:00:00Z');

    it('lists open items by package, range and tier, with usage sites and counts', () => {
        const md = buildWhatsNewMarkdown(sampleReport(), usageFile(), {}, at)!;
        assert.ok(md.startsWith("# What's New in Packages"));
        assert.ok(md.includes('## material_ui'));
        assert.ok(md.includes('### Just installed: 1.11.0 → 1.12.0'));
        assert.ok(md.includes('### Available: 1.12.0 → 1.13.0'));
        assert.ok(md.includes('**Tooltip.message is deprecated**'));
        assert.ok(md.includes('`lib/a.dart:12`'), 'parameter item lists its callable\'s usage');
        assert.ok(md.includes('3 more not shown'));
        assert.ok(md.includes('Also new (1)'));
        assert.ok(md.includes('Fixes (1)'));
        assert.ok(!md.includes('quiet_pkg'));
        assert.ok(!md.includes('X.y'), 'dismissed item left out');
    });

    it('narrows to one item, and is undefined when there is nothing to report', () => {
        const md = buildWhatsNewMarkdown(sampleReport(), undefined, { package: 'material_ui', itemId: 'i2' }, at)!;
        assert.ok(md.includes('showOnFocus'));
        assert.ok(!md.includes('Tooltip.message'));
        assert.ok(!md.includes('more not shown'));
        assert.strictEqual(buildWhatsNewMarkdown(whatsNew([]), undefined, {}, at), undefined);
        assert.strictEqual(buildWhatsNewMarkdown(undefined, undefined, {}, at), undefined);
    });
});

describe('package-api What\'s New view', () => {
    /** Renders and runs the page script with a stub VS Code API. */
    function render(state: WhatsNewState): { doc: Document; posted: unknown[]; window: Window } {
        const posted: unknown[] = [];
        const dom = new JSDOM(buildWhatsNewHtml(state), {
            runScripts: 'dangerously',
            beforeParse(window) {
                (window as unknown as { acquireVsCodeApi: () => unknown }).acquireVsCodeApi = () => ({ postMessage: (m: unknown) => posted.push(m) });
            },
        });
        return { doc: dom.window.document, posted, window: dom.window as unknown as Window };
    }

    it('renders packages, tiers and escaped text, with a nonce CSP', () => {
        const html = buildWhatsNewHtml({ phase: 'ready', report: sampleReport() });
        assert.ok(/script-src 'nonce-[A-Za-z0-9]{32}'/.test(html));
        assert.ok(html.includes('Brand&lt;new&gt; &amp; co'));
        assert.ok(!html.includes('Brand<new>'));
        const { doc } = render({ phase: 'ready', report: sampleReport() });
        assert.strictEqual(doc.querySelectorAll('section.pkg').length, 1);
        assert.strictEqual(doc.querySelectorAll('article.item').length, 4);
        assert.ok(doc.querySelector('button[data-action="review"][data-package="material_ui"]'));
        assert.ok(doc.querySelector('button[data-action="showUsage"][data-item="i2"]'));
        assert.strictEqual(doc.querySelectorAll('details').length, 2, 'also-new and fixes collapse');
    });

    it('a click posts the action and disables the button at once', () => {
        const { doc, posted } = render({ phase: 'ready', report: sampleReport() });
        const btn = doc.querySelector('button[data-action="dismiss"][data-item="i1"]') as HTMLButtonElement;
        btn.click();
        // Round-trip through JSON: jsdom objects come from another realm.
        assert.deepStrictEqual(JSON.parse(JSON.stringify(posted)), [{ type: 'dismiss', package: 'material_ui', itemId: 'i1', apiId: `${LIB}#Tooltip.message` }]);
        assert.strictEqual(btn.disabled, true);
        assert.strictEqual(btn.textContent, 'Working…');
        btn.click();
        assert.strictEqual(posted.length, 1, 'a busy button does not post twice');
    });

    it('restores busy buttons on actionFinished and moves the progress bar on progress', async () => {
        const { doc, window } = render({ phase: 'scanning', report: sampleReport(), progressText: 'start', progressPercent: 0 });
        const btn = doc.querySelector('button[data-action="done"]') as HTMLButtonElement;
        const label = btn.textContent;
        btn.click();
        window.postMessage({ type: 'progress', text: '2 of 4 (50%)', percent: 50 }, '*');
        window.postMessage({ type: 'actionFinished' }, '*');
        await new Promise(r => setTimeout(r, 20));
        assert.strictEqual((doc.getElementById('wn-progress-fill') as HTMLElement).style.width, '50%');
        assert.strictEqual(doc.getElementById('wn-progress-text')?.textContent, '2 of 4 (50%)');
        assert.strictEqual(btn.disabled, false);
        assert.strictEqual(btn.textContent, label);
    });

    it('shows each state: not scanned, nothing new, partial, stale, disabled, unsupported, error, Saropa Utils newer', () => {
        const text = (s: WhatsNewState): string => render(s).doc.body.textContent ?? '';
        assert.ok(text({ phase: 'notScanned' }).includes('No package API data yet'));
        assert.ok(text({ phase: 'ready', report: whatsNew([]) }).includes('Nothing new'));
        assert.ok(text({ phase: 'ready', report: whatsNew([pkgAdvice('p', [], { usageComplete: false })]) }).includes('usage counts are partial'));
        assert.ok(text({ phase: 'ready', report: whatsNew([], { stale: true, staleReasons: ['pubspec.lock changed'] }) }).includes('pubspec.lock changed'));
        const disabled = render({ phase: 'disabled', report: sampleReport() }).doc;
        assert.ok((disabled.body.textContent ?? '').includes('turned off'));
        assert.strictEqual(disabled.querySelectorAll('section.pkg').length, 0, 'no stale list when disabled');
        assert.ok(disabled.querySelector('button[data-action="openSettings"]'));
        assert.ok(text({ phase: 'unsupported' }).includes('no package-api command'));
        assert.ok(text({ phase: 'error', error: 'boom', report: sampleReport() }).includes('boom'));
        assert.ok(text({ phase: 'ready', report: whatsNew([]), utils: { kind: 'newer', apiVersion: 2 } }).includes('API version 2'));
    });

    it('lists Saropa Utils findings with reveal and fix, capped with a count', () => {
        const findings = Array.from({ length: 22 }, (_, i) => ({
            id: `f${i}`, kind: 'k', ruleId: 'prefer_x', file: 'lib/a.dart', line: i + 1, column: 1, endLine: i + 1, endColumn: 2,
            severity: 'info', message: `Use X <${i}>`, fixable: i === 0, needsUpgrade: i === 0 ? { minVersion: '2.1.0' } : undefined,
        }));
        const { doc } = render({ phase: 'ready', report: whatsNew([]), utils: { kind: 'ready', summary: undefined, findings } });
        assert.strictEqual(doc.querySelectorAll('.utils .finding').length, 20);
        assert.strictEqual(doc.querySelectorAll('button[data-action="utilsFix"]').length, 1);
        assert.ok((doc.body.textContent ?? '').includes('2 more in Saropa Utils'));
        assert.ok((doc.body.textContent ?? '').includes('needs saropa_dart_utils 2.1.0'));
        assert.ok((doc.body.textContent ?? '').includes('Use X <0>'));
    });
});
