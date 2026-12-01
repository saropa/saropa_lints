/**
 * Package API version 1.0.0: the contract rules the extension applies to the
 * CLI's output: schema majors, progress events, exit codes, fixing-command
 * hints, and the run queue.
 */

import '../register-vscode-mock';
import * as assert from 'assert';
import { checkSchema, parseContractJson, schemaMajorOf } from '../../../vibrancy/package-api/contract-types';
import {
    argsFromFixingCommand, buildPackageApiArgs, classifyExit, firstErrorLine, formatElapsed, overallPercent, parseProgressLine,
} from '../../../vibrancy/package-api/cli-protocol';
import { isPackageApiBusy, isPackageApiWriting, runPackageApiQueued, RunResult } from '../../../vibrancy/package-api/cli-runner';

describe('package-api contract: schema check', () => {
    const header = (schemaVersion: unknown, schema = 'saropa.package-usage') => ({ schema, schemaVersion, generator: {} });

    it('accepts "1", "1.0" and "1.0.0" (major decides)', () => {
        for (const v of ['1', '1.0', '1.0.0', '1.7.3']) {
            assert.strictEqual(checkSchema(header(v), 'saropa.package-usage').ok, true, v);
        }
    });

    it('refuses an unknown major and says why', () => {
        const r = checkSchema(header('2.0.0'), 'saropa.package-usage');
        assert.strictEqual(r.ok, false);
        assert.ok(!r.ok && r.reason.includes('2.0.0'));
    });

    it('refuses the wrong schema, a missing version and non-objects', () => {
        assert.strictEqual(checkSchema(header('1.0.0', 'saropa.package-api-diff'), 'saropa.package-usage').ok, false);
        assert.strictEqual(checkSchema(header(undefined), 'saropa.package-usage').ok, false);
        assert.strictEqual(checkSchema([], 'saropa.package-usage').ok, false);
        assert.strictEqual(checkSchema(null, 'saropa.package-usage').ok, false);
    });

    it('treats malformed JSON as a refusal, not a throw', () => {
        assert.strictEqual(parseContractJson('{nope', 'saropa.package-usage').ok, false);
    });

    it('parses majors and rejects non-numeric heads', () => {
        assert.strictEqual(schemaMajorOf('1.0.0'), 1);
        assert.strictEqual(schemaMajorOf('12'), 12);
        assert.strictEqual(schemaMajorOf(''), undefined);
        assert.strictEqual(schemaMajorOf('x.1'), undefined);
        assert.strictEqual(schemaMajorOf(1), undefined);
    });
});

describe('package-api contract: CLI protocol', () => {
    it('builds args with --root and jsonl progress, and --format json only when asked', () => {
        assert.deepStrictEqual(
            buildPackageApiArgs('/p', ['status'], true),
            ['run', 'saropa_lints', 'package-api', 'status', '--root', '/p', '--progress', 'jsonl', '--format', 'json'],
        );
        assert.ok(!buildPackageApiArgs('/p', ['whats-new', '--json'], false).includes('--format'));
    });

    it('parses progress and warning events and ignores everything else', () => {
        assert.deepStrictEqual(
            parseProgressLine('{"event":"progress","command":"usage","phase":"resolve","done":3,"total":10,"detail":"lib/a.dart"}'),
            { event: 'progress', command: 'usage', phase: 'resolve', done: 3, total: 10, detail: 'lib/a.dart' },
        );
        assert.deepStrictEqual(
            parseProgressLine('{"event":"progress","command":"diff","phase":"walk","done":1,"total":null}'),
            { event: 'progress', command: 'diff', phase: 'walk', done: 1, total: null, detail: undefined },
        );
        assert.deepStrictEqual(parseProgressLine('{"event":"warning","command":"usage","message":"x"}'), { event: 'warning', command: 'usage', message: 'x' });
        assert.strictEqual(parseProgressLine('Resolving dependencies...'), undefined);
        assert.strictEqual(parseProgressLine('{"event":"progress"'), undefined);
        assert.strictEqual(parseProgressLine('{"event":"other"}'), undefined);
    });

    it('classifies exits 0, 2, 75 and the unsupported dispatcher fallback', () => {
        assert.strictEqual(classifyExit(0, '{}'), 'ok');
        assert.strictEqual(classifyExit(2, ''), 'error');
        assert.strictEqual(classifyExit(75, ''), 'locked');
        assert.strictEqual(classifyExit(1, ''), 'error');
        assert.strictEqual(classifyExit(null, ''), 'error');
        // Older saropa_lints: unknown subcommand prints usage and exits 0.
        assert.strictEqual(classifyExit(0, 'Unknown command: package-api\n\nsaropa_lints - CLI tools'), 'unsupported');
    });

    it('takes the first non-JSON stderr line as the reason', () => {
        assert.strictEqual(firstErrorLine('{"event":"progress"}\n\npackage-api usage: no pubspec.lock\nmore'), 'package-api usage: no pubspec.lock');
        assert.strictEqual(firstErrorLine(''), '');
    });

    it('turns status hints into args and refuses anything else', () => {
        assert.deepStrictEqual(argsFromFixingCommand('dart run saropa_lints package-api usage'), ['usage']);
        assert.deepStrictEqual(argsFromFixingCommand('dart run saropa_lints package-api surface foo --version 1.2.0+3'), ['surface', 'foo', '--version', '1.2.0+3']);
        assert.deepStrictEqual(argsFromFixingCommand('dart run saropa_lints package-api diff foo --from 1.0.0 --to 1.1.0'), ['diff', 'foo', '--from', '1.0.0', '--to', '1.1.0']);
        // Not a writing command, shell characters, other tools, nothing.
        assert.strictEqual(argsFromFixingCommand('dart run saropa_lints package-api review foo'), undefined);
        assert.strictEqual(argsFromFixingCommand('dart run saropa_lints package-api usage; rm -rf /'), undefined);
        assert.strictEqual(argsFromFixingCommand('dart run saropa_lints package-api diff "a b"'), undefined);
        assert.strictEqual(argsFromFixingCommand('rm -rf /'), undefined);
        assert.strictEqual(argsFromFixingCommand(undefined), undefined);
    });

    it('computes overall percent across steps and clamps over-reporting phases', () => {
        assert.strictEqual(overallPercent(0, 4, 0, null), 0);
        assert.strictEqual(overallPercent(1, 4, 5, 10), 38);
        assert.strictEqual(overallPercent(3, 4, 20, 10), 100);
        assert.strictEqual(overallPercent(0, 0, 0, null), 100);
    });

    it('formats elapsed time as m:ss', () => {
        assert.strictEqual(formatElapsed(0), '0:00');
        assert.strictEqual(formatElapsed(65.9), '1:05');
        assert.strictEqual(formatElapsed(-3), '0:00');
    });
});

describe('package-api run queue', () => {
    const ok = (stdout: string): RunResult => ({ outcome: 'ok', exitCode: 0, stdout, reason: '' });

    it('runs one at a time, in order, and keeps going after a failure', async () => {
        const order: string[] = [];
        let concurrent = 0;
        let maxConcurrent = 0;
        const runner = async (o: { args: readonly string[] }): Promise<RunResult> => {
            concurrent++;
            maxConcurrent = Math.max(maxConcurrent, concurrent);
            await new Promise(r => setTimeout(r, 5));
            order.push(o.args[0]);
            concurrent--;
            if (o.args[0] === 'boom') { throw new Error('boom'); }
            return ok(o.args[0]);
        };
        const a = runPackageApiQueued({ root: '/p', args: ['a'], json: false }, runner);
        const b = runPackageApiQueued({ root: '/p', args: ['boom'], json: false }, runner);
        const c = runPackageApiQueued({ root: '/p', args: ['c'], json: false }, runner);
        assert.strictEqual(isPackageApiBusy(), true);
        assert.strictEqual((await a).stdout, 'a');
        await assert.rejects(b);
        assert.strictEqual((await c).stdout, 'c');
        assert.deepStrictEqual(order, ['a', 'boom', 'c']);
        assert.strictEqual(maxConcurrent, 1);
        assert.strictEqual(isPackageApiBusy(), false);
    });

    it('a read-only run is busy but not writing; a writer is both', async () => {
        const runner = async (o: { args: readonly string[] }): Promise<RunResult> => ok(o.args[0]);
        const read = runPackageApiQueued({ root: '/p', args: ['whats-new', '--json'], json: false }, runner);
        assert.strictEqual(isPackageApiBusy(), true);
        assert.strictEqual(isPackageApiWriting(), false);
        await read;
        const write = runPackageApiQueued({ root: '/p', args: ['usage'], json: false }, runner);
        assert.strictEqual(isPackageApiWriting(), true);
        await write;
        assert.strictEqual(isPackageApiWriting(), false);
    });
});
