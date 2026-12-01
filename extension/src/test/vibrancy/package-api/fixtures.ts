/**
 * Builders for package API test data, shaped like the CLI's real output
 * (`lib/src/package_api/contract/`), so each test states only what it is
 * about.
 */

import type {
    AdviceItem, PackageAdvice, PackageUsageFile, RangeAdvice, WhatsNewReport,
} from '../../../vibrancy/package-api/contract-types';

/** One advice item; open tier-1 by default. */
export function item(overrides: Partial<AdviceItem> & { itemId: string }): AdviceItem {
    return {
        tier: 'check',
        state: 'open',
        references: 0,
        breaking: false,
        changelog: [],
        ...overrides,
    };
}

/** One release range. */
export function range(overrides: Partial<RangeAdvice> = {}): RangeAdvice {
    return {
        range: 'justInstalled',
        from: '1.11.0',
        to: '1.12.0',
        items: [],
        moreCount: 0,
        alsoNew: [],
        fixes: [],
        ...overrides,
    };
}

/** One package's advice. */
export function pkgAdvice(name: string, ranges: RangeAdvice[], overrides: Partial<PackageAdvice> = {}): PackageAdvice {
    return {
        package: name,
        reviewedVersion: '1.11.0',
        installedVersion: '1.12.0',
        latestVersion: null,
        usageComplete: true,
        ranges,
        ...overrides,
    };
}

/** A whats-new report. */
export function whatsNew(packages: PackageAdvice[], overrides: Partial<WhatsNewReport> = {}): WhatsNewReport {
    return {
        schema: 'saropa.package-api-whats-new',
        schemaVersion: '1.0.0',
        generator: { name: 'saropa_lints', version: '0.0.0' },
        generatedAt: '2026-12-01T15:04:05Z',
        stale: false,
        staleReasons: [],
        packages,
        ...overrides,
    };
}

/** A usage file with one package using `Tooltip` and `Tooltip.new` from material_ui. */
export function usageFile(): PackageUsageFile {
    const lib = 'package:material_ui/material_ui.dart';
    return {
        schema: 'saropa.package-usage',
        schemaVersion: '1.0.0',
        generator: { name: 'saropa_lints', version: '0.0.0' },
        inputs: { pubspecLockSha256: 'a', sourceDigestSha256: 'b', roots: ['lib'] },
        packages: [{
            name: 'material_ui',
            version: '1.12.0',
            dependency: 'direct',
            complete: true,
            importingFiles: 2,
            apisAvailable: 10,
            apisUsed: 2,
            references: 3,
            apis: [
                {
                    id: `${lib}#Tooltip.new`, kind: 'constructor', references: { app: 2, test: 0 }, namedArguments: { message: 2 },
                    locations: [
                        { path: 'lib/b.dart', line: 40, column: 9, scope: 'app', namedArguments: ['message'] },
                        { path: 'lib/a.dart', line: 12, column: 5, scope: 'app', namedArguments: ['message'] },
                    ],
                },
                {
                    id: `${lib}#TooltipThemeData`, kind: 'class', references: { app: 1, test: 0 }, namedArguments: {},
                    locations: [{ path: 'lib/theme.dart', line: 3, column: 1, scope: 'app', namedArguments: [] }],
                },
            ],
        }],
    };
}
