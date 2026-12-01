/**
 * Pure parts of talking to `dart run saropa_lints package-api`: argument
 * building, `--progress jsonl` parsing, and exit classification.
 *
 * Kept free of `vscode` and `child_process` so every rule here is unit
 * tested directly; `cli-runner.ts` only wires these to a real process.
 */

/** Exit codes of the package-api contract (plan 3.7). 1 is reserved and unused. */
export const PACKAGE_API_EXIT = { done: 0, error: 2, locked: 75 } as const;

/** Prefix the CLI prints in front of every fixing command (`status_checker.dart`). */
export const PACKAGE_API_CLI_PREFIX = 'dart run saropa_lints package-api';

/** Commands the extension may run on the user's behalf from a status hint. */
const WRITING_COMMANDS = new Set(['usage', 'surface', 'diff']);

/** One `--progress jsonl` event from stderr. */
export type ProgressEvent =
    | { readonly event: 'progress'; readonly command: string; readonly phase: string; readonly done: number; readonly total: number | null; readonly detail?: string }
    | { readonly event: 'warning'; readonly command: string; readonly message: string };

/** How a finished run ended, from the extension's point of view. */
export type RunOutcome = 'ok' | 'error' | 'locked' | 'unsupported' | 'canceled' | 'spawnFailed';

/**
 * Full argument list for one run. `--root` makes the CLI work on the project
 * even when the process runs from the in-dev saropa_lints checkout
 * (`resolveCliCwd`), and `--progress jsonl` gives the visible progress the
 * extension shows while it runs.
 */
export function buildPackageApiArgs(root: string, commandArgs: readonly string[], json: boolean): string[] {
    const args = ['run', 'saropa_lints', 'package-api', ...commandArgs, '--root', root, '--progress', 'jsonl'];
    // whats-new has its own --json flag; every other command uses --format json.
    if (json) { args.push('--format', 'json'); }
    return args;
}

/**
 * Parses one stderr line. Returns undefined for anything that is not a
 * well-formed event (plain error text, pub's own output, partial lines), so
 * a garbled line never breaks the run.
 */
export function parseProgressLine(line: string): ProgressEvent | undefined {
    const trimmed = line.trim();
    if (!trimmed.startsWith('{')) { return undefined; }
    let raw: unknown;
    try {
        raw = JSON.parse(trimmed);
    } catch {
        return undefined;
    }
    if (typeof raw !== 'object' || raw === null) { return undefined; }
    const e = raw as Record<string, unknown>;
    const command = typeof e['command'] === 'string' ? e['command'] : '';
    if (e['event'] === 'progress' && typeof e['phase'] === 'string' && typeof e['done'] === 'number') {
        return {
            event: 'progress',
            command,
            phase: e['phase'],
            done: e['done'],
            total: typeof e['total'] === 'number' ? e['total'] : null,
            detail: typeof e['detail'] === 'string' ? e['detail'] : undefined,
        };
    }
    if (e['event'] === 'warning' && typeof e['message'] === 'string') {
        return { event: 'warning', command, message: e['message'] };
    }
    return undefined;
}

/**
 * Classifies a finished run.
 *
 * `unsupported`: an older saropa_lints with no `package-api` command falls
 * into the dispatcher's default branch, prints "Unknown command" on stdout
 * and exits 0, so exit 0 alone does not prove the command ran. That case is
 * the API's `unsupported` state (plan 4.7).
 */
export function classifyExit(code: number | null, stdout: string): RunOutcome {
    if (stdout.includes('Unknown command: package-api')) { return 'unsupported'; }
    if (code === PACKAGE_API_EXIT.locked) { return 'locked'; }
    if (code === PACKAGE_API_EXIT.done) { return 'ok'; }
    return 'error';
}

/** First stderr line that is not a JSON event: the CLI's human-readable reason. */
export function firstErrorLine(stderr: string): string {
    for (const line of stderr.split(/\r?\n/)) {
        const t = line.trim();
        if (t.length > 0 && !t.startsWith('{')) { return t; }
    }
    return '';
}

/**
 * Turns a status hint such as `dart run saropa_lints package-api diff foo
 * --from 1.0.0 --to 1.1.0` into command arguments, or undefined when the
 * hint is not one the extension should run.
 *
 * Only writing commands with plain tokens are accepted: the hint comes from
 * the project's own saropa_lints, but it still becomes a process argument
 * list, so anything outside the expected shape (quotes, shell characters, an
 * unknown command) is refused rather than passed through.
 */
export function argsFromFixingCommand(command: string | undefined): string[] | undefined {
    if (!command || !command.startsWith(PACKAGE_API_CLI_PREFIX + ' ')) { return undefined; }
    const tokens = command.slice(PACKAGE_API_CLI_PREFIX.length).trim().split(/\s+/);
    if (tokens.length === 0 || !WRITING_COMMANDS.has(tokens[0])) { return undefined; }
    // Package names, versions and flags: letters, digits, . _ - + and leading --.
    if (!tokens.every(t => /^[\w.+-]+$/.test(t))) { return undefined; }
    return tokens;
}

/**
 * One line of progress text values: step N of M, overall percent, the
 * phase's own done/total, and elapsed time. Returned as parameters so the
 * caller renders them through one localized template.
 */
export interface ProgressSnapshot {
    readonly step: number;
    readonly steps: number;
    readonly percent: number;
    readonly label: string;
    readonly phase: string;
    readonly done: number;
    readonly total: number | null;
    readonly elapsedSeconds: number;
}

/**
 * Overall percent across a multi-command refresh: each finished command is
 * one equal share, and the running command contributes its phase fraction.
 * Clamped so a phase that over-reports never shows above 100.
 */
export function overallPercent(stepIndex: number, steps: number, done: number, total: number | null): number {
    if (steps <= 0) { return 100; }
    const fraction = total && total > 0 ? Math.min(1, Math.max(0, done / total)) : 0;
    return Math.min(100, Math.round(((stepIndex + fraction) / steps) * 100));
}

/** Elapsed time as m:ss, for progress text. */
export function formatElapsed(seconds: number): string {
    const s = Math.max(0, Math.floor(seconds));
    const m = Math.floor(s / 60);
    const rest = s % 60;
    return `${m}:${rest < 10 ? '0' : ''}${rest}`;
}
