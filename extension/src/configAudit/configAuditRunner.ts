/**
 * Spawns `dart run saropa_lints:config_audit --output json` and classifies
 * the outcome.
 *
 * Spawning follows the stale-ignore runner: the project's own SDK (FVM pin /
 * Dart-Code settings) through `runProjectToolAsync`, `shell: false` so the
 * Windows process tree stays flat (a cmd.exe wrapper would hide dart.exe from
 * cancellation), and the PATH `dart.bat` case is covered by that helper's
 * ENOENT retry through a shell, with shell-quoted args. The working directory is the in-development
 * repo when running from an F5 host, otherwise the project, whose own pinned
 * saropa_lints then runs; a project without that dependency gets a clear
 * "add saropa_lints" outcome instead of a cryptic `dart run` failure.
 *
 * A save-triggered run is one nobody clicked, so it goes through
 * `autoProjectToolSpawn` like scan-on-save and the background baseline: in an
 * FVM-pinned project it is skipped (with the reason) when `dart run`'s
 * implicit `pub get` could rewrite pubspec.lock.
 */
import * as vscode from 'vscode';
import { autoProjectToolSpawn } from '../compat/projectTool';
import { l10n } from '../i18n/runtime';
import { runInWorkspaceAsync, runProjectToolAsync, getSharedOutputChannel } from '../setup';
import { hasSaropaLintsDep } from '../pubspecReader';
import { resolveCliCwd } from '../views/devCliRoot';
import { summarizeError } from '../stale-ignore-commands';
import { quoteForShell } from '../baselineExplainCommand';
import { buildConfigAuditArgs, parseConfigAuditOutput, type ConfigAuditReport } from './configAuditContract';
import type { ConfigAuditTrigger, ScheduledRun } from './configAuditScheduler';
import { isUnattended, planUnattendedSpawn } from './configAuditDecisions';

/** Every way a run can end; the controller maps each to a visible outcome. */
export type ConfigAuditRunOutcome =
  | { readonly kind: 'ok'; readonly report: ConfigAuditReport }
  | { readonly kind: 'cancelled' }
  | { readonly kind: 'missingDep' }
  | { readonly kind: 'refused'; readonly message: string }
  | { readonly kind: 'skipped'; readonly reason: string }
  | { readonly kind: 'failed'; readonly message: string }
  | { readonly kind: 'badOutput' };

/** What the spawn helpers return: a finished process, or why it never started. */
type SpawnResult =
  | { readonly ok: boolean; readonly stderr: string; readonly stdout: string; readonly cancelled: boolean; readonly refused?: boolean }
  | { readonly skipped: string };

/** Runs the CLI for [root]; [trigger] picks the unattended guard for saves. Never throws. */
export async function runConfigAuditCli(
  root: string,
  token: vscode.CancellationToken,
  trigger: ConfigAuditTrigger,
): Promise<ConfigAuditRunOutcome> {
  // Stopped before the spawn (a cancelled batch): never start a process nobody waits for.
  if (token.isCancellationRequested) return { kind: 'cancelled' };
  const cwd = resolveCliCwd(root);
  // Only the project's own CLI needs the dependency; the in-dev repo has it.
  if (cwd === root && !hasSaropaLintsDep(root)) return { kind: 'missingDep' };
  const args = buildConfigAuditArgs(root);
  // Bug fix: save-triggered runs used the clicked-run spawn, so in a pinned
  // project an unattended save could let `dart run` rewrite pubspec.lock.
  const result = isUnattended(trigger) ? await spawnUnattended(cwd, args, token) : await spawnAttended(cwd, args, token);
  if ('skipped' in result) return { kind: 'skipped', reason: result.skipped };
  if (result.cancelled) return { kind: 'cancelled' };
  // Pinned SDK not installed: its own full message, not a truncated one.
  if (result.refused) return { kind: 'refused', message: result.stderr };
  // Exit 1 (findings) and 3 (files skipped) still carry a full payload, so a
  // parsable payload wins over the exit code; only an unparsable one fails.
  const report = parseConfigAuditOutput(result.stdout);
  if (report) return { kind: 'ok', report };
  logFailure(result.stdout, result.stderr);
  return result.ok ? { kind: 'badOutput' } : { kind: 'failed', message: summarizeError(result.stderr) };
}

/**
 * [run] with progress: a cancellable notification for a single clicked run,
 * the quieter status-bar spinner for a save or one project of a batch (the
 * batch has its own "N of M" notification). Elapsed seconds tick in the
 * message so a slow run visibly makes progress. Moved here from the
 * controller, which had reached the file-size limit.
 *
 * [stop] (the scheduler's `stopActive`) cancels the run like the
 * notification's own cancel button: the shared spawn helper kills the
 * process tree. A batch project has no button of its own, so this is how a
 * cancelled batch stops a hung `dart run`.
 */
export async function runWithProgress({ root, trigger }: ScheduledRun, stop?: AbortSignal): Promise<ConfigAuditRunOutcome> {
  const location = trigger === 'manual' ? vscode.ProgressLocation.Notification : vscode.ProgressLocation.Window;
  return vscode.window.withProgress(
    { location, title: l10n('configAudit.progress.title'), cancellable: trigger === 'manual' },
    async (progress, token) => {
      const started = Date.now();
      const tick = setInterval(() => {
        const seconds = String(Math.round((Date.now() - started) / 1000));
        progress.report({ message: l10n('configAudit.progress.elapsed', { seconds }) });
      }, 1000);
      const linked = linkedSource(token, stop);
      try {
        return await runConfigAuditCli(root, linked.token, trigger);
      } finally {
        clearInterval(tick);
        linked.dispose();
      }
    },
  );
}

/** A token cancelled by either [token] (the progress button) or [stop] (the scheduler). */
function linkedSource(token: vscode.CancellationToken, stop: AbortSignal | undefined): vscode.CancellationTokenSource {
  const source = new vscode.CancellationTokenSource();
  token.onCancellationRequested(() => source.cancel());
  // Already stopped before the spawn started: cancel at once, never spawn a run nobody wants.
  if (stop?.aborted) source.cancel();
  stop?.addEventListener('abort', () => source.cancel(), { once: true });
  return source;
}

/** A run the user started: the project's SDK, refused only when its pin is not installed. */
function spawnAttended(cwd: string, args: string[], token: vscode.CancellationToken): Promise<SpawnResult> {
  return runProjectToolAsync(cwd, 'dart', args, {
    // The JSON payload can be hundreds of KB; the controller writes a
    // readable summary to Output instead of echoing it.
    logToOutput: false,
    token,
    shell: false,
    // Bug fix: without this the ENOENT retry (PATH `dart.bat`) re-sent the
    // raw argv through cmd.exe, so a project path with spaces was split and
    // one with `&` or `|` ran a second command. Quoted args are used instead;
    // null (a path no quoting makes safe) forbids the shell retry.
    shellFallbackArgs: shellQuotedArgs(args),
    env: { DART_SUPPRESS_ANALYTICS: 'true' },
  });
}

/**
 * A run nobody clicked: same spawn rules as scan-on-save. The skip reason is
 * already localized and also goes to the Output channel for later reference.
 */
async function spawnUnattended(cwd: string, args: string[], token: vscode.CancellationToken): Promise<SpawnResult> {
  // The skip/quote decision lives in planUnattendedSpawn (unit-tested).
  const plan = planUnattendedSpawn(await autoProjectToolSpawn(cwd, 'dart', false), args, {
    quote: shellQuotedArgs,
    unsafePathReason: () => l10n('configAudit.error.unsafePath'),
  });
  if ('skipped' in plan) {
    getSharedOutputChannel().appendLine(plan.skipped);
    return { skipped: plan.skipped };
  }
  return runInWorkspaceAsync(cwd, plan.command, [...plan.args], {
    logToOutput: false,
    token,
    shell: plan.shell,
    shellFallbackArgs: plan.fallbackArgs,
    env: { DART_SUPPRESS_ANALYTICS: 'true' },
  });
}

/**
 * [args] quoted for the platform shell, or null when any argument cannot be
 * quoted safely; same rule as the baseline-explain runner, so both CLIs treat
 * a hostile project path alike.
 */
function shellQuotedArgs(args: readonly string[]): string[] | null {
  const quoted = args.map((a) => quoteForShell(a, process.platform));
  return quoted.every((a): a is string => a !== null) ? quoted : null;
}

/** Puts the raw output in the shared channel so a failure is diagnosable. */
function logFailure(stdout: string, stderr: string): void {
  const channel = getSharedOutputChannel();
  if (stderr.trim()) channel.appendLine(stderr.trim());
  // Head only: a broken payload can be large and is rarely useful in full.
  if (stdout.trim()) channel.appendLine(stdout.trim().slice(0, 2000));
}
