/**
 * Tests **changelog-opportunities**: heuristic mining of changelog bullets into
 * adoption opportunities, API-name extraction, and project-usage ranking.
 *
 * Fixtures mirror two real changelog shapes:
 *  - plain bullet lists with no section headers (reel_text style), where
 *    category is inferred from each bullet's leading verb;
 *  - Keep-a-Changelog with `### Added` / `### Fixed` headers (firebase style),
 *    where the section governs the bullets beneath it.
 */
// import-scanner imports vscode, so the mock must be registered first.
import '../register-vscode-mock';
import * as assert from 'assert';
import {
    mineOpportunities,
    extractApiNames,
    rankOpportunities,
} from '../../../vibrancy/services/changelog-opportunities';
import {
    collectSymbolOccurrences,
    collectSymbolUsage,
} from '../../../vibrancy/services/import-scanner';
import { joinWrappedBullets } from '../../../vibrancy/services/changelog-markdown';
import { ChangelogEntry } from '../../../vibrancy/types';

// reel_text-style: plain bullets, no Keep-a-Changelog headers.
const REEL_TEXT_ENTRIES: ChangelogEntry[] = [
    {
        version: '0.4.0',
        body: [
            '- Reworked plain rolling text slots to paint through cached render objects.',
            '- Added a full-screen performance stress screen to the example app.',
            '- Fixed RTL rolling slot alignment while animated slot widths change.',
            '- Added intrinsic/dry layout support for painted rolling slots.',
            '- No public API changes.',
        ].join('\n'),
    },
    {
        version: '0.3.0',
        body: [
            '- Added WidgetSpan support to `ReelText.rich`: inline widgets stay in the row.',
            '- Reworked the internal roll planner around a shared measured token pipeline.',
        ].join('\n'),
    },
];

// Keep-a-Changelog style: section headers govern the bullets beneath them.
const KEEP_A_CHANGELOG: ChangelogEntry[] = [
    {
        version: '2.1.0',
        date: '2026-01-10',
        body: [
            '### Added',
            '- `FirebaseAuth.signInWithProvider` for federated sign-in.',
            '- New `AppCheck` token auto-refresh option.',
            '',
            '### Fixed',
            '- Null crash when `currentUser` is reused after sign-out.',
            '',
            '### Deprecated',
            '- `signInWithPopup` — use `signInWithProvider`.',
        ].join('\n'),
    },
];

describe('changelog-opportunities', () => {
    describe('mineOpportunities (plain bullets, keyword inference)', () => {
        const result = mineOpportunities(REEL_TEXT_ENTRIES);

        it('counts only added/changed bullets as opportunities', () => {
            // 0.4.0: 1 reworked (changed) + 2 added + 1 fixed + 1 "No public API" (other)
            // 0.3.0: 1 added + 1 reworked (changed)
            // opportunities = 2 added + 1 changed (0.4.0) + 1 added + 1 changed (0.3.0) = 5
            assert.strictEqual(result.opportunityCount, 5);
        });

        it('excludes Fixed bullets from opportunities', () => {
            const texts = result.opportunities.map(o => o.text).join(' | ');
            assert.ok(!texts.includes('Fixed RTL'), 'fixed bullet leaked in');
        });

        it('tags an "Added ..." bullet as added', () => {
            const widgetSpan = result.opportunities.find(
                o => o.text.includes('WidgetSpan'),
            );
            assert.ok(widgetSpan, 'WidgetSpan opportunity missing');
            assert.strictEqual(widgetSpan!.category, 'added');
        });

        it('tags a "Reworked ..." bullet as changed', () => {
            const reworked = result.opportunities.find(
                o => o.text.startsWith('Reworked plain'),
            );
            assert.ok(reworked, 'reworked opportunity missing');
            assert.strictEqual(reworked!.category, 'changed');
        });

        it('surfaces the API name from the WidgetSpan bullet', () => {
            assert.ok(
                result.apiNames.includes('ReelText.rich'),
                `expected ReelText.rich in ${JSON.stringify(result.apiNames)}`,
            );
        });
    });

    describe('mineOpportunities (Keep-a-Changelog headers)', () => {
        const result = mineOpportunities(KEEP_A_CHANGELOG);

        it('treats bullets under ### Added as opportunities', () => {
            assert.strictEqual(result.opportunityCount, 2);
        });

        it('excludes ### Fixed and ### Deprecated bullets', () => {
            const cats = result.all.map(b => b.category);
            assert.ok(cats.includes('fixed'), 'fixed section not classified');
            assert.ok(cats.includes('deprecated'), 'deprecated not classified');
            for (const o of result.opportunities) {
                assert.strictEqual(o.category, 'added');
            }
        });

        it('extracts dotted API names from backtick spans', () => {
            assert.ok(result.apiNames.includes('FirebaseAuth.signInWithProvider'));
        });
    });

    describe('extractApiNames', () => {
        it('captures backtick spans and strips trailing ()', () => {
            assert.deepStrictEqual(
                extractApiNames('Use `runWhile()` for async labels.'),
                ['runWhile'],
            );
        });

        it('captures multi-hump PascalCase but not plain capitalized words', () => {
            const names = extractApiNames('Added WidgetSpan support. Fixed alignment.');
            assert.ok(names.includes('WidgetSpan'));
            assert.ok(!names.includes('Added'));
            assert.ok(!names.includes('Fixed'));
        });

        it('captures dotted member access off a PascalCase owner', () => {
            const names = extractApiNames('Now ReelText.rich accepts inline widgets.');
            assert.ok(names.includes('ReelText.rich'));
        });

        it('ignores all-caps acronyms like RTL', () => {
            assert.deepStrictEqual(extractApiNames('Fixed RTL alignment.'), []);
        });

        it('ignores README.md referenced via dotted member access shape', () => {
            const names = extractApiNames('See README.md for migration notes.');
            assert.ok(!names.includes('README.md'), `README.md leaked in: ${JSON.stringify(names)}`);
        });

        it('ignores documentation filenames inside backtick spans', () => {
            const names = extractApiNames('Updated `CHANGELOG.md` and `pubspec.yaml`.');
            assert.ok(!names.includes('CHANGELOG.md'), `CHANGELOG.md leaked in: ${JSON.stringify(names)}`);
            assert.ok(!names.includes('pubspec.yaml'), `pubspec.yaml leaked in: ${JSON.stringify(names)}`);
        });

        it('still captures a real dotted API name alongside a filename reference', () => {
            const names = extractApiNames('ReelText.rich now supports this; see README.md.');
            assert.ok(names.includes('ReelText.rich'));
            assert.ok(!names.includes('README.md'));
        });

        it('does not drop Logger.log — "log" collides with the .log document extension', () => {
            const names = extractApiNames('Added a severity level to `Logger.log`.');
            assert.ok(names.includes('Logger.log'), `Logger.log dropped: ${JSON.stringify(names)}`);
        });

        it('does not drop Mutex.lock — "lock" collides with the .lock lockfile extension', () => {
            const names = extractApiNames('Mutex.lock now accepts a timeout.');
            assert.ok(names.includes('Mutex.lock'), `Mutex.lock dropped: ${JSON.stringify(names)}`);
        });

        it('ignores a source-file reference like MyWidget.dart', () => {
            const names = extractApiNames('See MyWidget.dart for a full migration example.');
            assert.ok(!names.includes('MyWidget.dart'), `MyWidget.dart leaked in: ${JSON.stringify(names)}`);
        });
    });

    describe('rankOpportunities', () => {
        const opp = mineOpportunities(REEL_TEXT_ENTRIES);

        it('counts an unused API name as adoptable', () => {
            const ranking = rankOpportunities(opp, {
                importFileCount: 2,
                usedSymbols: new Set<string>(),
            });
            assert.ok(ranking.adoptableCount >= 1);
            assert.ok(ranking.unusedApiNames.includes('ReelText.rich'));
        });

        it('drops an opportunity from adoptable once its symbol is used', () => {
            const ranking = rankOpportunities(opp, {
                importFileCount: 2,
                usedSymbols: new Set<string>(['ReelText.rich']),
            });
            assert.ok(!ranking.unusedApiNames.includes('ReelText.rich'));
        });

        it('halves the score for packages with zero imports', () => {
            const used = rankOpportunities(opp, {
                importFileCount: 10,
                usedSymbols: new Set<string>(),
            });
            const unused = rankOpportunities(opp, {
                importFileCount: 0,
                usedSymbols: new Set<string>(),
            });
            assert.ok(used.score > unused.score);
        });

        it('clamps the score to 100', () => {
            const ranking = rankOpportunities(opp, {
                importFileCount: 50,
                usedSymbols: new Set<string>(),
            });
            assert.ok(ranking.score <= 100);
        });
    });
});

// Bullets taken (some shortened) from the material_ui 1.10.0-1.12.0 changelog.
const MATERIAL_UI: ChangelogEntry[] = [
    {
        version: '1.12.0',
        body: [
            '- Exposes a `Drawer` shown by a `DrawerController`, such as `Scaffold.drawer`, with the dialog semantics role.',
            '- Adds the `hoverDuration` parameter to `TableRowInkWell`.',
            '- Uses `ColorScheme.scrim` as the default fallback for dialog, modal bottom sheet, and drawer barrier/scrim colors.',
            '- Moves the localization instructions to script/l10n/README.md and fixes outdated details in them.',
            '- Fixes several errors in the `ElevatedButton` and `FilledButton` documentation.',
            '- Adds `Tooltip.showOnFocus` and `TooltipThemeData.showOnFocus` to show tooltips on keyboard focus.',
        ].join('\n'),
    },
    {
        version: '1.11.1',
        body: [
            '- Clarifies how to programmatically clear or reset the selection in `DropdownMenu`.',
            '- Updates `MaterialBanner` documentation and examples to demonstrate safe dismissal across routes.',
        ].join('\n'),
    },
    {
        version: '1.11.0',
        body: [
            '- Makes the default Material 3 primary TabBar indicator at least 24dp wide.',
            '- Extends the `Material` of a `Scaffold` persistent bottom sheet behind the software keyboard.',
            '- Exposes `expanded` state semantics on `DrawerButton` and `EndDrawerButton`.',
            '- Documents why `RefreshIndicator` does not respond to a mouse on desktop and web.',
        ].join('\n'),
    },
    {
        version: '1.10.0',
        body: [
            '- Updates the `Typography` documentation to describe the 2021 (Material 3) geometry themes.',
            '- Deprecates the `black` and `white` parameters of `Typography.material2021`, and documents that their colors are replaced.',
            '- Adds `Checkbox.markInsets` and `CheckboxThemeData.markInsets`, which inset the',
            '  check mark (and the indeterminate dash) within the checkbox without changing the',
            '  size of the box itself. The mark and its stroke shrink proportionally.',
        ].join('\n'),
    },
];

describe('changelog reading defects (material_ui wording)', () => {
    const result = mineOpportunities(MATERIAL_UI);
    const category = (start: string) =>
        result.all.find(b => b.text.startsWith(start))?.category;

    it('keeps every line of a wrapped bullet', () => {
        const bullet = result.all.find(b => b.text.startsWith('Adds `Checkbox.markInsets`'));
        assert.ok(bullet!.text.endsWith('The mark and its stroke shrink proportionally.'));
    });

    it('classifies Uses, Exposes, Extends and Makes as behavior', () => {
        for (const start of ['Uses `ColorScheme', 'Exposes a `Drawer`', 'Exposes `expanded`',
            'Extends the', 'Makes the']) {
            assert.strictEqual(category(start), 'behavior', start);
        }
    });

    it('classifies documentation-only bullets as documentation', () => {
        for (const start of ['Moves the localization', 'Fixes several errors', 'Clarifies',
            'Updates `MaterialBanner`', 'Documents why', 'Updates the `Typography`']) {
            assert.strictEqual(category(start), 'documentation', start);
        }
        assert.strictEqual(category('Deprecates'), 'deprecated');
    });

    it('offers only the additions as opportunities', () => {
        assert.deepStrictEqual(
            result.opportunities.map(o => o.version),
            ['1.12.0', '1.12.0', '1.10.0']);
    });

    it('keeps a code change that also mentions documentation or an example app', () => {
        const mixed = mineOpportunities([{
            version: '1.0.0',
            body: [
                '- Adds `Foo.bar` and updates the documentation.',
                '- Added a stress screen to the example app.',
            ].join('\n'),
        }]);
        assert.deepStrictEqual(mixed.all.map(b => b.category), ['added', 'added']);
    });

    it('marks breaking headings, bold labels and prefixes as breaking', () => {
        const breaking = mineOpportunities([{
            version: '2.0.0',
            body: [
                '- **BREAKING**: Removes `Foo.old`.',
                '- **Breaking change:** `bar` is now required.',
                '- Breaking: Removed legacy API',
                '### Breaking changes',
                '1. Changes the default of `Baz.qux`.',
                '### Non-breaking changes',
                '2) Changes the padding.',
            ].join('\n'),
        }]);
        assert.deepStrictEqual(
            breaking.all.map(b => b.category),
            ['breaking', 'breaking', 'breaking', 'breaking', 'changed']);
        assert.strictEqual(breaking.opportunityCount, 1);
    });

    it('keeps a subject label so its API name is not lost', () => {
        const [bullet] = mineOpportunities([
            { version: '1.0.0', body: '- **`FooBar`**: Adds a mode.' },
        ]).all;
        assert.strictEqual(bullet.category, 'added');
        assert.ok(bullet.apiNames.includes('FooBar'));
    });

    it('does not join headings, code fences or later prose onto a bullet', () => {
        const body = '- one\n### Fixed\n- two\n```\n- code\n```\n\nProse.';
        assert.strictEqual(joinWrappedBullets(body), body);
    });

    describe('named parameters', () => {
        it('qualifies a parameter with its owner', () => {
            const names = extractApiNames(
                'Adds the `hoverDuration` parameter to `TableRowInkWell`.');
            assert.ok(names.includes('TableRowInkWell.hoverDuration'), names.join());
            assert.ok(!names.includes('hoverDuration'));
            assert.ok(extractApiNames('Adds `enableTapHandling` to `SearchAnchor`.')
                .includes('SearchAnchor.enableTapHandling'));
            assert.ok(extractApiNames('Fixes `showModalBottomSheet(useSafeArea: true)` padding.')
                .includes('showModalBottomSheet.useSafeArea'));
        });

        const candidates = new Set([
            'Tooltip.showOnFocus', 'TableRowInkWell.hoverDuration',
        ]);
        const source = {
            path: 'lib/a.dart',
            text: [
                "final a = Tooltip(",
                "  message: ') , hoverDuration: (',",
                "  showOnFocus: true,",
                ");",
                "final b = Other(hoverDuration: d);",
                "final c = TableRowInkWell(child: Other(hoverDuration: d));",
            ].join('\n'),
        };

        it('matches a named argument only inside its owner call', () => {
            const used = collectSymbolUsage([source], candidates);
            assert.deepStrictEqual([...used], ['Tooltip.showOnFocus']);
        });

        it('reports the line and column of the argument', () => {
            const found = collectSymbolOccurrences([source], candidates);
            const [hit] = found.get('Tooltip.showOnFocus')!;
            assert.deepStrictEqual([hit.line, hit.column], [3, 3]);
            assert.strictEqual(found.has('TableRowInkWell.hoverDuration'), false);
        });
    });
});
