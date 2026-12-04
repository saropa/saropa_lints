/**
 * Config audit run scheduling: one run at a time, every request carrying
 * its own root, nothing refused, a waiting root run once, and "turned off"
 * dropping everything that waits, a run that throws never stopping the
 * queue, and dropped manual runs reported back. Timers are fired by the test.
 */
import * as assert from 'node:assert';
import { harness, summary } from './configAuditSchedulerHarness';

describe('config audit scheduler', () => {
  // Regression: a manual request during a run was refused, so "Save and
  // Run" during an active audit saved the files and never re-audited them.
  it('queues a manual request made during a run and runs it afterwards', async () => {
    const h = harness();
    void h.scheduler.requestManual('/a');
    // Save and Run's own save events arrive, then its manual request.
    h.scheduler.requestOnSave('/a');
    void h.scheduler.requestManual('/a');
    assert.strictEqual(h.queuedNotes(), 1);
    h.fire();
    await h.finish();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:manual', '/a:manual']);
  });

  it('runs once when Save and Run saves while idle', async () => {
    const h = harness();
    // Save events land while save() is awaited, before the manual request.
    h.scheduler.requestOnSave('/a');
    void h.scheduler.requestManual('/a');
    h.fire();
    await h.finish();
    h.fire();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:manual']);
  });

  // Regression: one shared target root was overwritten by every request,
  // including refused ones, so a queued run audited the wrong folder.
  it('carries each request root; a waiting request never redirects a run', async () => {
    const h = harness();
    void h.scheduler.requestManual('/a');
    void h.scheduler.requestManual('/b');
    h.scheduler.requestOnSave('/a');
    h.fire();
    assert.deepStrictEqual(summary(h.runs), ['/a:manual']);
    await h.finish();
    await h.finish();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:manual', '/b:manual', '/a:save']);
  });

  it('runs a root waiting twice once, keeping the manual outcome UI', async () => {
    const h = harness();
    void h.scheduler.requestManual('/a');
    h.scheduler.requestOnSave('/b');
    h.fire();
    void h.scheduler.requestManual('/b');
    h.scheduler.requestOnSave('/b');
    h.fire();
    await h.finish();
    await h.finish();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:manual', '/b:manual']);
  });

  it('debounces saves per root into one run each', async () => {
    const h = harness();
    h.scheduler.requestOnSave('/a');
    h.scheduler.requestOnSave('/b');
    h.scheduler.requestOnSave('/a');
    assert.deepStrictEqual(h.runs, []);
    h.fire();
    await h.finish();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:save', '/b:save']);
  });

  // Regression: turning the feature off cleared only the debounce timer,
  // so a follow-up queued behind the active run still started.
  it('cancelAll drops queued and debounced runs; the active run finishes', async () => {
    const h = harness();
    void h.scheduler.requestManual('/a');
    void h.scheduler.requestManual('/b');
    h.scheduler.requestOnSave('/c');
    h.scheduler.cancelAll();
    h.fire();
    await h.finish();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:manual']);
    assert.strictEqual(h.scheduler.isRunning, false);
  });

  // Removing a workspace folder drops only that folder's waiting runs.
  it('cancelWhere drops only the matching roots, queued and debounced', async () => {
    const h = harness();
    void h.scheduler.requestManual('/a');
    void h.scheduler.requestManual('/b');
    void h.scheduler.requestManual('/c');
    h.scheduler.requestOnSave('/b');
    h.scheduler.requestOnSave('/d');
    h.scheduler.cancelWhere((root) => root === '/b');
    h.fire();
    for (let i = 0; i < 4; i++) await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:manual', '/c:manual', '/d:save']);
  });

  // Regression: dropped manual runs vanished without a word; the caller now
  // gets their roots to explain. Save runs need no answer.
  it('cancelWhere and cancelAll return the roots of dropped manual runs only', async () => {
    const h = harness();
    void h.scheduler.requestManual('/a');
    void h.scheduler.requestManual('/b');
    h.scheduler.requestOnSave('/c');
    h.fire();
    assert.deepStrictEqual(h.scheduler.cancelWhere((root) => root !== '/a'), ['/b']);
    void h.scheduler.requestManual('/d');
    assert.deepStrictEqual(h.scheduler.cancelAll(), ['/d']);
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:manual']);
  });

  // Regression: a run that threw ended the queue, stranding the roots
  // behind it, and surfaced as an unhandled rejection.
  it('reports a run that throws and goes on with the next root', async () => {
    const h = harness('/a');
    const first = h.scheduler.requestManual('/a');
    void h.scheduler.requestManual('/b');
    await h.finish();
    await h.finish();
    await first;
    assert.deepStrictEqual(summary(h.runs), ['/a:manual', '/b:manual']);
    assert.deepStrictEqual(h.errors, ['/a:boom']);
    assert.strictEqual(h.scheduler.isRunning, false);
  });

  it('a save-triggered run that throws does not reject or stop the queue', async () => {
    const h = harness('/a');
    h.scheduler.requestOnSave('/a');
    h.scheduler.requestOnSave('/b');
    h.fire();
    await h.finish();
    await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/a:save', '/b:save']);
    assert.deepStrictEqual(h.errors, ['/a:boom']);
  });

  it('waits and runs once for two spellings of one root', async () => {
    const h = harness();
    void h.scheduler.requestManual('/ws/x');
    void h.scheduler.requestManual('/ws/a');
    void h.scheduler.requestManual('/ws/b/../a');
    for (let i = 0; i < 3; i++) await h.finish();
    assert.deepStrictEqual(summary(h.runs), ['/ws/x:manual', '/ws/b/../a:manual']);
  });

  it('cancelWhere stops the debounce when no save is left waiting', async () => {
    const h = harness();
    h.scheduler.requestOnSave('/b');
    h.scheduler.cancelWhere(() => true);
    h.fire();
    await h.finish();
    assert.deepStrictEqual(h.runs, []);
    assert.strictEqual(h.scheduler.isRunning, false);
  });
});
