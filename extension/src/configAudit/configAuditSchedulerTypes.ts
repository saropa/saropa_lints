/**
 * Types of the config audit scheduler, split from `configAuditScheduler.ts`
 * to keep that file under the 200-line limit. Re-exported from there, so
 * importers keep using the scheduler module.
 */

/**
 * Why a run was started; decides how loudly its outcome is shown. `batch`
 * is one project of "Re-check all folders": clicked, but answered by the
 * batch's single summary instead of a toast per project.
 */
export type ConfigAuditTrigger = 'manual' | 'save' | 'batch';

/** One run the scheduler starts. */
export interface ScheduledRun {
  readonly root: string;
  readonly trigger: ConfigAuditTrigger;
}

/** A waiting run; `absorbedSave` marks a save run it replaced (owed back if it is cancelled). */
export interface PendingRun extends ScheduledRun {
  readonly absorbedSave?: boolean;
}

/** Collaborators the scheduler drives. */
export interface ConfigAuditSchedulerDeps {
  /** Performs one complete run; [stop] aborts when the scheduler's `stopActive` stops it. */
  readonly execute: (run: ScheduledRun, stop: AbortSignal) => Promise<void>;
  /** Called when a manual request has to wait for the active run. */
  readonly onQueued: () => void;
  /** Called when [run]'s execute threw; the queue then goes on with the next root. */
  readonly onError: (run: ScheduledRun, error: unknown) => void;
  /** Quiet period after the last save before a run starts. */
  readonly debounceMs: number;
  readonly setTimer?: (fn: () => void, ms: number) => unknown;
  readonly clearTimer?: (handle: unknown) => void;
}
