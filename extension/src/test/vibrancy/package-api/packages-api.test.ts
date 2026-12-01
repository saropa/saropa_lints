/**
 * Package API version 1.0.0: the exported `SaropaLintsApi.packages` object
 * and the service state it reads, with a stand-in CLI runner (no `dart`).
 */

import '../register-vscode-mock';
import * as assert from 'assert';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import { clearTestConfig, setTestConfig } from '../vscode-mock';
import { PackageApiService } from '../../../vibrancy/package-api/package-api-service';
import { createPackagesApi } from '../../../vibrancy/package-api/packages-api';
import type { RunOptions, RunResult } from '../../../vibrancy/package-api/cli-runner';
import { getWhatsNewSidebarSummary } from '../../../vibrancy/package-api/whats-new-sidebar';
import { usageFile, whatsNew, pkgAdvice, range, item } from './fixtures';

describe('SaropaLintsApi.packages', () => {
    let root: string;
    let runs: string[][];
    let reply: (o: RunOptions) => RunResult;
    let sidebarRefreshes: number;

    const service = (): PackageApiService => new PackageApiService({
        getRoot: () => root,
        log: () => undefined,
        refreshSidebar: () => { sidebarRefreshes++; },
        runner: async o => { runs.push([...o.args]); return reply(o); },
    });

    beforeEach(() => {
        root = fs.mkdtempSync(path.join(os.tmpdir(), 'pkg-api-'));
        runs = [];
        sidebarRefreshes = 0;
        reply = () => ({ outcome: 'ok', exitCode: 0, stdout: '', reason: '' });
        clearTestConfig();
    });
    afterEach(() => fs.rmSync(root, { recursive: true, force: true }));

    it('has apiVersion 1, cannot be modified, and get* read files without running the CLI', async () => {
        const api = createPackagesApi(service());
        assert.strictEqual(api.apiVersion, 1);
        assert.ok(Object.isFrozen(api));
        assert.strictEqual(await api.getUsage(), undefined);
        const dir = path.join(root, '.saropa', 'package_api');
        fs.mkdirSync(dir, { recursive: true });
        fs.writeFileSync(path.join(dir, 'usage.json'), JSON.stringify(usageFile()));
        assert.strictEqual((await api.getUsage({ package: 'material_ui' }))?.packages.length, 1);
        assert.strictEqual(await api.getSurface('material_ui', { version: '1.0.0' }), undefined);
        assert.strictEqual(await api.getDiff('material_ui', { from: '1.0.0', to: '1.1.0' }), undefined);
        assert.deepStrictEqual(runs, []);
    });

    it('refuses an unknown major (undefined) and records the reason once', async () => {
        const svc = service();
        const api = createPackagesApi(svc);
        const dir = path.join(root, '.saropa', 'package_api');
        fs.mkdirSync(dir, { recursive: true });
        fs.writeFileSync(path.join(dir, 'usage.json'), JSON.stringify({ ...usageFile(), schemaVersion: '2.0.0' }));
        assert.strictEqual(await api.getUsage(), undefined);
        assert.strictEqual(await api.getUsage(), undefined);
        assert.strictEqual(svc.state.refused?.length, 1);
    });

    it('getStatus maps the CLI status, and unsupported when the command does not exist', async () => {
        reply = () => ({
            outcome: 'ok', exitCode: 0, reason: '',
            stdout: JSON.stringify({ schema: 'saropa.package-api-status', schemaVersion: '1.0.0', generator: {}, state: 'stale', reason: 'lock changed', command: 'dart run saropa_lints package-api usage', files: [] }),
        });
        const api = createPackagesApi(service());
        assert.deepStrictEqual(await api.getStatus(), { state: 'stale', reason: 'lock changed', command: 'dart run saropa_lints package-api usage' });
        assert.deepStrictEqual(runs[0], ['status']);
        reply = () => ({ outcome: 'unsupported', exitCode: 0, stdout: 'Unknown command: package-api', reason: '' });
        assert.strictEqual((await api.getStatus()).state, 'unsupported');
        reply = () => ({ outcome: 'ok', exitCode: 0, reason: '', stdout: '{"schema":"saropa.package-api-status","schemaVersion":"1","state":"brandNew","files":[]}' });
        assert.strictEqual((await api.getStatus()).state, 'missing', 'unknown enum value reads as other');
    });

    it('refresh resolves false and runs nothing when the feature is turned off', async () => {
        setTestConfig('saropaLints', 'packageApi.enabled', false);
        const svc = service();
        assert.strictEqual(await createPackagesApi(svc).refresh(), false);
        assert.deepStrictEqual(runs, []);
        assert.strictEqual(svc.state.phase, 'disabled');
    });

    it('loading whats-new updates the state and the sidebar count', async () => {
        const report = whatsNew([pkgAdvice('material_ui', [range({ items: [item({ itemId: 'i1' }), item({ itemId: 'i2' })] })])]);
        reply = () => ({ outcome: 'ok', exitCode: 0, reason: '', stdout: JSON.stringify(report) });
        const svc = service();
        await svc.loadWhatsNew();
        assert.deepStrictEqual(runs[0], ['whats-new', '--json']);
        assert.strictEqual(svc.state.phase, 'ready');
        assert.deepStrictEqual(getWhatsNewSidebarSummary(), { descriptionKey: 'packageApi.sidebar.descriptionCount', count: 2 });
        assert.ok(sidebarRefreshes > 0);

        reply = () => ({ outcome: 'locked', exitCode: 75, stdout: '', reason: '' });
        await svc.loadWhatsNew();
        assert.strictEqual(svc.state.phase, 'locked');
        assert.deepStrictEqual(svc.state.report, report, 'the last good list is kept');
    });
});
