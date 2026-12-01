/**
 * Runs `dart run saropa_lints package-api ...` for the extension.
 *
 * Why every run goes through one queue: two `dart run` processes against the
 * same package block on each other's build snapshot and pub lock (the
 * sequential-scan constraint in saropaDashboardsView.ts), and the CLI's own
 * per-project lock would turn the second into exit 75. Serializing inside
 * the extension means the user's own clicks never collide with each other;
 * exit 75 is then only ever another process (a terminal, Saropa Utils).
 */

import * as cp from 'node:child_process';
import { killProcessTree, resolveCliCwd } from '../../views/devCliRoot';
import { projectToolSpawn } from '../../compat/projectTool';
import {
    buildPackageApiArgs, classifyExit, firstErrorLine, parseProgressLine, ProgressEvent, RunOutcome,
} from './cli-protocol';

/** Minimal cancellation shape, so callers can pass a vscode token or a test stub. */
export interface CancelSignal {
    readonly isCancellationRequested: boolean;
    onCancellationRequested(listener: () => void): { dispose(): void };
}

/** Result of one CLI run. */
export interface RunResult {
    readonly outcome: RunOutcome;
    readonly exitCode: number | null;
    readonly stdout: string;
    /** Human-readable reason for a failure (first non-JSON stderr line, or spawn error). */
    readonly reason: string;
}

/** Options for one run. */
export interface RunOptions {
    readonly root: string;
    readonly args: readonly string[];
    /** Ask for JSON on stdout (`--format json`). */
    readonly json: boolean;
    readonly onEvent?: (event: ProgressEvent) => void;
    readonly cancel?: CancelSignal;
}

/** Signature of the process step; replaced in tests. */
export type PackageApiRunner = (options: RunOptions) => Promise<RunResult>;

let queue: Promise<unknown> = Promise.resolve();
let active = 0;
/** Queued or running commands that write files (everything but the read-only ones). */
let activeWriters = 0;

/**
 * Commands that only read contract files and never take the project lock.
 * Kept separate so a read (opening the view loads `whats-new`) is not
 * reported to API consumers as `running`.
 */
const READ_ONLY_COMMANDS: ReadonlySet<string> = new Set(['status', 'whats-new']);

/** True while any run is queued or in progress (avoids duplicate reloads). */
export function isPackageApiBusy(): boolean {
    return active > 0;
}

/**
 * True while a run that writes package API files is queued or in progress.
 * The API's `running` state uses this. Bug fixed: it used
 * [isPackageApiBusy], so a read-only `whats-new` load made consumers see
 * `running` although no writer was active.
 */
export function isPackageApiWriting(): boolean {
    return activeWriters > 0;
}

/**
 * Queues one run behind any earlier run. The queue continues after a
 * failure, because one failed command must not wedge every later click.
 */
export function runPackageApiQueued(options: RunOptions, runner: PackageApiRunner = spawnPackageApi): Promise<RunResult> {
    // An empty args list is not a real command; count it as a writer so the
    // guard errs toward "running" rather than hiding a write.
    const writer = !READ_ONLY_COMMANDS.has(options.args[0] ?? '');
    active++;
    if (writer) { activeWriters++; }
    const next = queue.then(() => runner(options));
    queue = next.catch(() => undefined);
    return next.finally(() => {
        active--;
        if (writer) { activeWriters--; }
    });
}

/** Spawns the CLI once and collects its output. Never rejects. */
export function spawnPackageApi(options: RunOptions): Promise<RunResult> {
    return new Promise(resolve => {
        if (options.cancel?.isCancellationRequested) {
            resolve({ outcome: 'canceled', exitCode: null, stdout: '', reason: '' });
            return;
        }
        const cwd = resolveCliCwd(options.root);
        // Project SDK (FVM pin / Dart-Code settings), same as the other CLI
        // runners: a bare PATH `dart run` can rewrite a pinned project's lock.
        const tool = projectToolSpawn(cwd, 'dart', true);
        if (!tool.ok) {
            resolve({ outcome: 'spawnFailed', exitCode: null, stdout: '', reason: tool.reason });
            return;
        }
        const child = cp.spawn(tool.spawn.command, buildPackageApiArgs(options.root, options.args, options.json), {
            cwd,
            shell: tool.spawn.shell,
        });
        let stdout = '';
        let stderr = '';
        let pending = '';
        // Set once the run is resolved, so a late 'close' after a kill or an
        // 'error' followed by 'close' cannot resolve a second time.
        let settled = false;
        const finish = (result: RunResult): void => {
            if (settled) { return; }
            settled = true;
            subscription?.dispose();
            resolve(result);
        };
        const subscription = options.cancel?.onCancellationRequested(() => {
            killProcessTree(child);
            finish({ outcome: 'canceled', exitCode: null, stdout, reason: '' });
        });
        child.stdout?.on('data', (d: Buffer) => { stdout += d.toString(); });
        child.stderr?.on('data', (d: Buffer) => {
            const text = d.toString();
            stderr += text;
            // Events arrive split across chunks; only complete lines are parsed.
            const lines = (pending + text).split('\n');
            pending = lines.pop() ?? '';
            for (const line of lines) {
                const event = parseProgressLine(line);
                if (event) { options.onEvent?.(event); }
            }
        });
        child.on('error', (e: Error) => finish({ outcome: 'spawnFailed', exitCode: null, stdout, reason: e.message }));
        child.on('close', (code: number | null) => {
            const outcome = classifyExit(code, stdout);
            finish({ outcome, exitCode: code, stdout, reason: outcome === 'ok' ? '' : firstErrorLine(stderr) });
        });
    });
}
