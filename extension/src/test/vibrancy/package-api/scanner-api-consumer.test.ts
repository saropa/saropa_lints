/**
 * Package API version 1.0.0 interop: one test per row of the negotiation
 * table (plan 4.7) for the optional Saropa Utils ScannerApi, with stand-in
 * extensions instead of the real one.
 */

import '../register-vscode-mock';
import * as assert from 'assert';
import {
    ExtensionsHost, negotiate, SAROPA_UTILS_EXTENSION_ID, ScannerApi, ScannerApiConsumer,
} from '../../../vibrancy/package-api/scanner-api-consumer';

/** A stand-in ScannerApi with a controllable change event. */
function fakeApi(overrides: Partial<Record<keyof ScannerApi, unknown>> = {}): ScannerApi & { fire(): void; scans: number } {
    const listeners: Array<() => void> = [];
    const api = {
        apiVersion: 1,
        scans: 0,
        getVersion: () => '1.0.0',
        getFindings: () => [{ id: 'f1', kind: 'k', ruleId: 'r', file: 'lib/a.dart', line: 1, column: 1, endLine: 1, endColumn: 2, severity: 'info', message: 'm', fixable: true }],
        getSummary: () => ({ total: 1, files: 1, fixable: 1, warnings: 0, infos: 1, clusters: 0, running: false }),
        async runScan() { api.scans++; return true; },
        onDidChange: (l: () => void) => { listeners.push(l); return { dispose: () => listeners.splice(listeners.indexOf(l), 1) }; },
        fire: () => listeners.forEach(l => l()),
        ...overrides,
    };
    return api as unknown as ScannerApi & { fire(): void; scans: number };
}

/** A stand-in `vscode.extensions` whose installed set the test controls. */
function fakeHost() {
    const changeListeners: Array<() => void> = [];
    const host = {
        installed: undefined as undefined | { isActive: boolean; exports: unknown; activate(): Thenable<unknown> },
        activations: 0,
        getExtension(id: string) {
            return id === SAROPA_UTILS_EXTENSION_ID ? host.installed : undefined;
        },
        onDidChange(l: () => void) { changeListeners.push(l); return { dispose: () => undefined }; },
        fireChange() { changeListeners.forEach(l => l()); },
    };
    return host;
}

function installed(exportsValue: unknown, opts: { active?: boolean; throws?: boolean } = {}) {
    return {
        isActive: opts.active ?? false,
        exports: opts.active ? exportsValue : undefined,
        activate: (): Thenable<unknown> => (opts.throws ? Promise.reject(new Error('boom')) : Promise.resolve(exportsValue)),
    };
}

describe('Saropa Utils ScannerApi negotiation', () => {
    let logs: string[];
    let changes: number;
    const consumer = (host: ExtensionsHost) => new ScannerApiConsumer(host, l => logs.push(l), () => { changes++; });

    beforeEach(() => { logs = []; changes = 0; });

    it('not installed or disabled: absent, nothing logged', async () => {
        const c = consumer(fakeHost());
        assert.strictEqual((await c.connect()).kind, 'absent');
        assert.deepStrictEqual(logs, []);
        assert.deepStrictEqual(c.findings(), []);
        assert.strictEqual(await c.runScan(), false);
    });

    it('activation throws: absent, one output line', async () => {
        const host = fakeHost();
        host.installed = installed(fakeApi(), { throws: true });
        const c = consumer(host);
        assert.strictEqual((await c.connect()).kind, 'absent');
        assert.ok(logs.some(l => l.includes('activation failed')));
    });

    it('no exports: absent, one output line', async () => {
        const host = fakeHost();
        host.installed = installed(undefined);
        assert.strictEqual((await consumer(host).connect()).kind, 'absent');
        assert.ok(logs.some(l => l.includes('no exports')));
    });

    it('exports without the expected members: absent', () => {
        assert.strictEqual(negotiate({ apiVersion: 1, getVersion: () => '1' }).kind, 'absent');
        assert.strictEqual(negotiate('nope').kind, 'absent');
    });

    it('optional member missing: checked with typeof, detail omitted', async () => {
        const host = fakeHost();
        host.installed = installed(fakeApi(), { active: true });
        const c = consumer(host);
        assert.strictEqual((await c.connect()).kind, 'ready');
        assert.strictEqual(c.utilsVersionInfo(), undefined);
        const withInfo = fakeHost();
        withInfo.installed = installed(fakeApi({ getUtilsVersionInfo: () => ({ installed: '2.0.1' }) }), { active: true });
        const c2 = consumer(withInfo);
        await c2.connect();
        assert.deepStrictEqual(c2.utilsVersionInfo(), { installed: '2.0.1' });
    });

    it('apiVersion higher than known: not called, said once', async () => {
        let called = false;
        const host = fakeHost();
        host.installed = installed({ apiVersion: 2, getFindings: () => { called = true; return []; } }, { active: true });
        const c = consumer(host);
        const state = await c.connect();
        assert.deepStrictEqual(state, { kind: 'newer', apiVersion: 2 });
        assert.deepStrictEqual(c.findings(), []);
        assert.strictEqual(called, false);
        host.fireChange();
        await new Promise(r => setTimeout(r, 0));
        assert.strictEqual(logs.filter(l => l.includes('newer')).length, 1);
    });

    it('installed or enabled later: picked up on extensions.onDidChange', async () => {
        const host = fakeHost();
        const c = consumer(host);
        assert.strictEqual((await c.connect()).kind, 'absent');
        host.installed = installed(fakeApi());
        host.fireChange();
        await new Promise(r => setTimeout(r, 0));
        assert.strictEqual(c.state.kind, 'ready');
        assert.strictEqual(c.findings().length, 1);
    });

    it('ready: refreshes on their onDidChange, runScan only when asked, and survives throwing calls', async () => {
        const api = fakeApi();
        const host = fakeHost();
        host.installed = installed(api, { active: true });
        const c = consumer(host);
        await c.connect();
        const before = changes;
        api.fire();
        assert.strictEqual(changes, before + 1);
        assert.strictEqual(api.scans, 0, 'connecting never starts a scan');
        assert.strictEqual(await c.runScan(), true);
        assert.strictEqual(api.scans, 1);

        const broken = fakeHost();
        broken.installed = installed(fakeApi({ getFindings: () => { throw new Error('x'); }, getSummary: () => { throw new Error('y'); } }), { active: true });
        const c2 = consumer(broken);
        await c2.connect();
        assert.deepStrictEqual(c2.findings(), []);
        assert.strictEqual(c2.summary(), undefined);
    });

    it('does not activate Saropa Utils until connect is called', () => {
        const host = fakeHost();
        let activated = false;
        host.installed = { isActive: false, exports: undefined, activate: () => { activated = true; return Promise.resolve(fakeApi()); } };
        const c = consumer(host);
        assert.strictEqual(c.state.kind, 'absent');
        assert.strictEqual(activated, false);
    });
});
