/**
 * "Re-check all folders" through the shared scheduler: batch requests queue
 * quietly behind a busy run, never downgrade a waiting click, are dropped by
 * trigger on cancel, and are answered (via waiters wired as the controller
 * wires them) by any clicked run of their root, including one that throws.
 */
import * as assert from 'node:assert';
import { BatchWaiters, type RootSettlement } from '../../configAudit/configAuditBatchCore';
import { ConfigAuditScheduler, type ScheduledRun } from '../../configAudit/configAuditScheduler';
import { harness, summary } from './configAuditSchedulerHarness';

/** Scheduler + waiters wired like the controller; runs end when the test says. */
function wired(throwsFor?: string): {
  scheduler: ConfigAuditScheduler;
  waiters: BatchWaiters;
  runs: ScheduledRun[];
  finish: () => Promise<void>;
  fire: () => void;
} {
  const runs: ScheduledRun[] = [];
  const waiters = new BatchWaiters();
  let release: () => void = () => undefined;
  // The debounce timer, fired by the test.
  let timer: () => void = () => undefined;
  const settleFor = (run: ScheduledRun, s: RootSettlement): void => {
    if (run.trigger !== 'save') waiters.settle(run.root, s);
  };
  const scheduler = new ConfigAuditScheduler({
    execute: async (run) => {
      runs.push(run);
      await new Promise<void>((resolve, reject) => {
        release = run.root === throwsFor ? () => reject(new Error('boom')) : resolve;
      });
      settleFor(run, { kind: 'checked', findings: 1, skipped: 0, findingFiles: [] });
    },
    onQueued: () => undefined,
    onError: (run, error) => settleFor(run, { kind: 'failed', message: (error as Error).message }),
    debounceMs: 1,
    setTimer: (fn) => { timer = fn; return 1; },
    clearTimer: () => undefined,
  });
  const finish = async (): Promise<void> => {
    release();
    await new Promise((r) => setImmediate(r));
  };
  return { scheduler, waiters, runs, finish, fire: () => timer() };
}

describe('config audit scheduler: batch requests', () => {
  it('queues batch requests behind a busy run without a queued note each', async () => {
    const h = harness();
    void h.scheduler.requestManual('/x');
    void h.scheduler.requestManual('/a', 'batch');
    void h.scheduler.requestManual('/b', 'batch');
    assert.strictEqual(h.queuedNotes(), 0);
    for (let i = 0; i < 3; i++) await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/x:manual', '/a:batch', '/b:batch']);
  });

  it('never downgrades a waiting click; a click upgrades a waiting batch request', async () => {
    const h = harness();
    void h.scheduler.requestManual('/x');
    void h.scheduler.requestManual('/a');
    void h.scheduler.requestManual('/a', 'batch');
    void h.scheduler.requestManual('/b', 'batch');
    void h.scheduler.requestManual('/b');
    for (let i = 0; i < 3; i++) await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/x:manual', '/a:manual', '/b:manual']);
  });

  // Cancel drops only the batch's own waiting requests, never a click or save.
  it('cancelWhere by trigger drops batch requests only and reports no manual root', async () => {
    const h = harness();
    void h.scheduler.requestManual('/x', 'batch');
    void h.scheduler.requestManual('/a', 'batch');
    void h.scheduler.requestManual('/b');
    h.scheduler.requestOnSave('/c');
    assert.deepStrictEqual(h.scheduler.cancelWhere((_root, trigger) => trigger === 'batch'), []);
    h.fire();
    for (let i = 0; i < 3; i++) await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/x:batch', '/b:manual', '/c:save']);
  });

  // Regression: the batch request absorbed the save, and cancel dropped both.
  it('cancel gives back a debounced or queued save a batch request absorbed', async () => {
    const h = harness();
    void h.scheduler.requestManual('/x');
    h.scheduler.requestOnSave('/a');
    void h.scheduler.requestManual('/a', 'batch');
    h.scheduler.requestOnSave('/b');
    h.fire();
    void h.scheduler.requestManual('/b', 'batch');
    void h.scheduler.requestManual('/c', 'batch');
    h.scheduler.cancelWhere((_root, trigger) => trigger === 'batch');
    for (let i = 0; i < 3; i++) await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/x:manual', '/a:save', '/b:save']);
  });

  it('cancelAll drops an absorbed save too', async () => {
    const h = harness();
    void h.scheduler.requestManual('/x');
    h.scheduler.requestOnSave('/a');
    void h.scheduler.requestManual('/a', 'batch');
    h.scheduler.cancelAll();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/x:manual']);
  });

  // Regression: a hung batch run could not be stopped.
  it('stopActive aborts only a matching active run and gives back its absorbed save', async () => {
    const h = harness();
    h.scheduler.requestOnSave('/a');
    void h.scheduler.requestManual('/a', 'batch');
    assert.strictEqual(h.scheduler.stopActive((run) => run.trigger === 'manual'), false);
    assert.strictEqual(h.stops[0].aborted, false);
    assert.strictEqual(h.scheduler.stopActive((run) => run.trigger === 'batch'), true);
    assert.strictEqual(h.stops[0].aborted, true);
    // Already stopped: a second cancel is a no-op.
    assert.strictEqual(h.scheduler.stopActive(() => true), false);
    await h.finish();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:batch', '/a:save']);
    assert.strictEqual(h.scheduler.stopActive(() => true), false, 'nothing active after the queue drained');
  });

  it('cancelAll drops batch requests without listing them as dropped manual runs', () => {
    const h = harness();
    void h.scheduler.requestManual('/x');
    void h.scheduler.requestManual('/a', 'batch');
    assert.deepStrictEqual(h.scheduler.cancelAll(), []);
  });
});

describe('config audit batch: waiters answered by runs', () => {
  it('settles each project, a throwing one as failed, without stopping the others', async () => {
    const w = wired('/b');
    const settled = ['/a', '/b', '/c'].map((root) => w.waiters.wait(root));
    ['/a', '/b', '/c'].forEach((root) => void w.scheduler.requestManual(root, 'batch'));
    for (let i = 0; i < 3; i++) await w.finish();
    assert.deepStrictEqual((await Promise.all(settled)).map((s) => s.kind), ['checked', 'failed', 'checked']);
  });

  // A click on a waiting project replaces the batch request; its run answers the batch.
  it('a manual run that took the batch request place answers the batch', async () => {
    const w = wired();
    void w.scheduler.requestManual('/x');
    const a = w.waiters.wait('/a');
    void w.scheduler.requestManual('/a', 'batch');
    void w.scheduler.requestManual('/a');
    await w.finish();
    await w.finish();
    assert.strictEqual((await a).kind, 'checked');
    assert.deepStrictEqual(summary(w.runs), ['/x:manual', '/a:manual']);
  });

  it('a save run of a waiting project does not answer the batch', async () => {
    const w = wired();
    const a = w.waiters.wait('/a');
    let answered = false;
    void a.then(() => { answered = true; });
    w.scheduler.requestOnSave('/a');
    w.fire();
    await w.finish();
    assert.strictEqual(answered, false);
  });
});
