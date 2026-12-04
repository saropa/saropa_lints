/**
 * Serializes config-audit runs (a large project takes ~10 s; overlapping
 * runs double the CPU cost and can publish an older result after a newer
 * one): never two at once, saves debounced, every request carrying its root
 * (a shared "target root" once redirected queued runs to the wrong folder).
 * State: `debounced` saves, `pending` runs (manual outranks save, so its
 * toast is kept), one timer, the active run. Nothing is refused; a root
 * waiting twice runs once, keyed by `pathKey`. Pure (timers injected).
 */
import { pathKey } from './configAuditPaths';
import type { ConfigAuditSchedulerDeps, ConfigAuditTrigger, PendingRun, ScheduledRun } from './configAuditSchedulerTypes';

// Importers keep using this module for the scheduler's types.
export type { ConfigAuditSchedulerDeps, ConfigAuditTrigger, ScheduledRun } from './configAuditSchedulerTypes';

/** Coordinates manual and save-triggered runs across workspace roots. */
export class ConfigAuditScheduler {
  private running = false;
  /** Waiting runs by root key, oldest first (Map keeps insertion order). */
  private readonly pending = new Map<string, PendingRun>();
  /** Saved roots waiting for the quiet period: root key to root. */
  private readonly debounced = new Map<string, string>();
  private debounceHandle: unknown;
  /** The run in flight and the switch that aborts it. */
  private active: { readonly run: PendingRun; readonly stop: AbortController } | undefined;
  private readonly setTimer: (fn: () => void, ms: number) => unknown;
  private readonly clearTimer: (handle: unknown) => void;

  constructor(private readonly deps: ConfigAuditSchedulerDeps) {
    this.setTimer = deps.setTimer ?? ((fn, ms) => setTimeout(fn, ms));
    this.clearTimer = deps.clearTimer ?? ((h) => clearTimeout(h as ReturnType<typeof setTimeout>));
  }

  /** True while a run is in flight. */
  get isRunning(): boolean {
    return this.running;
  }

  /**
   * User-initiated run of [root] ([trigger] `batch` for one project of
   * "Re-check all folders"). Runs now when idle, else after the active run.
   * Resolves when the queue drains, or at once when it only joined a queue
   * another call is draining. Never rejects: a throw goes to `onError`.
   */
  async requestManual(root: string, trigger: 'manual' | 'batch' = 'manual'): Promise<void> {
    const key = pathKey(root);
    const waiting = this.pending.get(key);
    // A save of this root (debounced or queued) is covered by this run, which
    // reads the saved text from disk; remembered so a cancel can give it back.
    const absorbedSave = this.debounced.delete(key) || waiting?.trigger === 'save' || waiting?.absorbedSave === true;
    if (this.debounced.size === 0) this.stopTimer();
    // A batch never downgrades a waiting click: that run keeps its toast and
    // still answers the batch (waiters settle by root).
    const run = trigger === 'manual' || waiting?.trigger !== 'manual' ? { root, trigger } : waiting;
    this.pending.set(key, { ...run, absorbedSave });
    if (this.running) {
      // The batch shows its own "N of M" progress; a note per project is noise.
      if (trigger === 'manual') this.deps.onQueued();
      return;
    }
    await this.drain();
  }

  /** Save-initiated run of [root], after the quiet period (restarted per save). */
  requestOnSave(root: string): void {
    this.debounced.set(pathKey(root), root);
    this.stopTimer();
    this.debounceHandle = this.setTimer(() => this.flushDebounced(), this.deps.debounceMs);
  }

  /** Drops every waiting request (feature off, deactivation); returns the roots of dropped manual runs. */
  cancelAll(): string[] {
    return this.cancelWhere(() => true);
  }

  /**
   * Drops the waiting requests [drop] accepts (a removed folder's roots, or
   * a cancelled batch's own requests by trigger), keeping the rest. Returns
   * the roots whose waiting manual run was dropped, so the caller can say
   * why the clicked run never happened.
   */
  cancelWhere(drop: (root: string, trigger: ConfigAuditTrigger) => boolean): string[] {
    const droppedManual: string[] = [];
    for (const [key, run] of [...this.pending]) {
      if (!drop(run.root, run.trigger)) continue;
      this.pending.delete(key);
      // Bug fix: a batch request that had absorbed a save was dropped whole by
      // the batch's cancel, losing the re-audit the save asked for.
      if (!drop(run.root, 'save')) this.giveBackSave(run);
      // Save and batch runs are answered elsewhere; only a clicked run awaits a note.
      if (run.trigger === 'manual') droppedManual.push(run.root);
    }
    for (const [key, root] of [...this.debounced]) {
      if (drop(root, 'save')) this.debounced.delete(key);
    }
    // No save left to wait for: the timer would only flush an empty set.
    if (this.debounced.size === 0) this.stopTimer();
    return droppedManual;
  }

  /**
   * Aborts the active run when [match] accepts it; true when one was stopped.
   * Bug fix: a hung `dart run` in a batch could not be stopped (batch runs
   * have no cancel button of their own), so every later run waited forever.
   * A save the stopped run had absorbed is queued again, as in a cancel.
   */
  stopActive(match: (run: ScheduledRun) => boolean): boolean {
    const active = this.active;
    if (!active || active.stop.signal.aborted || !match(active.run)) return false;
    active.stop.abort();
    this.giveBackSave(active.run);
    return true;
  }

  /**
   * Queues [run]'s absorbed save again as a save run (behind the waiting
   * runs), unless the root already waits; a run that absorbed none is ignored.
   */
  private giveBackSave(run: PendingRun): void {
    const key = pathKey(run.root);
    if (run.absorbedSave && !this.pending.has(key)) this.pending.set(key, { root: run.root, trigger: 'save' });
  }

  /** Moves saves whose quiet period ended into the queue and starts it. */
  private flushDebounced(): void {
    this.debounceHandle = undefined;
    for (const [key, root] of this.debounced) {
      // Never downgrade a waiting manual run to the quiet save UI.
      if (!this.pending.has(key)) this.pending.set(key, { root, trigger: 'save' });
    }
    this.debounced.clear();
    if (!this.running) void this.drain();
  }

  /** Clears the debounce timer, if any. */
  private stopTimer(): void {
    if (this.debounceHandle !== undefined) this.clearTimer(this.debounceHandle);
    this.debounceHandle = undefined;
  }

  /** Runs waiting roots one at a time, oldest first, until none is left. */
  private async drain(): Promise<void> {
    this.running = true;
    try {
      for (let next = this.takeNext(); next; next = this.takeNext()) {
        await this.runOne(next);
      }
    } finally {
      this.running = false;
    }
  }

  /**
   * One run whose failure is contained to that run. Bug fix: a run that
   * threw ended the drain loop, stranding every root queued behind it, and
   * the save path's un-awaited drain became an unhandled rejection.
   */
  private async runOne(run: PendingRun): Promise<void> {
    const stop = new AbortController();
    this.active = { run, stop };
    try {
      await this.deps.execute(run, stop.signal);
    } catch (error) {
      this.reportError(run, error);
    } finally {
      this.active = undefined;
    }
  }

  /** Hands [error] to `onError`; a reporter that throws must not stop the queue either. */
  private reportError(run: ScheduledRun, error: unknown): void {
    try {
      this.deps.onError(run, error);
    } catch {
      // Nothing left to tell the user with; the next run still starts.
    }
  }

  /** Removes and returns the oldest waiting run. */
  private takeNext(): PendingRun | undefined {
    const first = this.pending.entries().next();
    if (first.done) return undefined;
    const [key, run] = first.value;
    this.pending.delete(key);
    return run;
  }
}
