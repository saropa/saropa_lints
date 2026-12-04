/**
 * Test harness for the config audit scheduler: manual timers, runs that
 * finish (or throw) only when the test says so, and a compact run summary.
 * Shared by the scheduler suites; not a test file itself.
 */
import { ConfigAuditScheduler, type ScheduledRun } from '../../configAudit/configAuditScheduler';

/** Manual timers so the debounce is fired by the test. */
function timers(): { set: (fn: () => void) => number; clear: (h: unknown) => void; fire: () => void } {
  const queue = new Map<number, () => void>();
  let next = 0;
  return {
    set: (fn) => { queue.set(++next, fn); return next; },
    clear: (h) => { queue.delete(h as number); },
    fire: () => { const fns = [...queue.values()]; queue.clear(); fns.forEach((fn) => fn()); },
  };
}

/**
 * A scheduler whose runs finish only when the test calls `finish`; a run of
 * [throwsFor] rejects instead (an execute that throws).
 */
export function harness(throwsFor?: string): {
  scheduler: ConfigAuditScheduler;
  runs: ScheduledRun[];
  /** Each run's abort signal, in run order (for `stopActive` tests). */
  stops: AbortSignal[];
  errors: string[];
  queuedNotes: () => number;
  fire: () => void;
  finish: () => Promise<void>;
} {
  const runs: ScheduledRun[] = [];
  const stops: AbortSignal[] = [];
  const errors: string[] = [];
  const t = timers();
  let release: () => void = () => undefined;
  let notes = 0;
  const scheduler = new ConfigAuditScheduler({
    execute: (run, stop) => {
      runs.push(run);
      stops.push(stop);
      return new Promise<void>((resolve, reject) => {
        release = run.root === throwsFor ? () => reject(new Error('boom')) : resolve;
      });
    },
    onQueued: () => { notes++; },
    onError: (run, error) => { errors.push(`${run.root}:${(error as Error).message}`); },
    debounceMs: 1,
    setTimer: (fn) => t.set(fn),
    clearTimer: t.clear,
  });
  /** Ends the active run and lets the run loop start the next one. */
  const finish = async (): Promise<void> => {
    release();
    await new Promise((r) => setImmediate(r));
  };
  return { scheduler, runs, stops, errors, queuedNotes: () => notes, fire: t.fire, finish };
}

/** `root:trigger` per run, for compact assertions. */
export const summary = (runs: readonly ScheduledRun[]): string[] => runs.map((r) => `${r.root}:${r.trigger}`);
