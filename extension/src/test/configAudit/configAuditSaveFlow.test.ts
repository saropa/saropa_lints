/**
 * "Save and Run" before a manual config audit: the dirty list is read again
 * after the prompt, failed saves (false, rejected or thrown) are counted,
 * and a partial failure still runs.
 */
import * as assert from 'node:assert';
import { countFailedSaves, saveBeforeRun, type SavableDocument } from '../../configAudit/configAuditSaveFlow';

/** A document whose save resolves [result], rejects, or throws. */
function doc(result: boolean | 'reject' | 'throw', saves: string[] = [], name = 'd'): SavableDocument {
  return {
    save: (): PromiseLike<boolean> => {
      saves.push(name);
      if (result === 'throw') throw new Error('sync failure');
      return result === 'reject' ? Promise.reject(new Error('disk full')) : Promise.resolve(result);
    },
  };
}

describe('config audit save flow', () => {
  it('runs without asking when nothing is unsaved', async () => {
    let asked = false;
    const result = await saveBeforeRun({ dirty: () => [], confirm: async () => { asked = true; return true; } });
    assert.deepStrictEqual(result, { kind: 'run', failed: 0, total: 0 });
    assert.strictEqual(asked, false);
  });

  it('does not save or run when the user declines', async () => {
    const saves: string[] = [];
    const result = await saveBeforeRun({ dirty: () => [doc(true, saves)], confirm: async () => false });
    assert.deepStrictEqual(result, { kind: 'declined' });
    assert.deepStrictEqual(saves, []);
  });

  // Regression: the list captured before the open-ended prompt was saved
  // as-is, including files saved or closed while the prompt was open.
  it('reads the dirty list again after the answer', async () => {
    const saves: string[] = [];
    let open = [doc(true, saves, 'a'), doc(true, saves, 'b')];
    const result = await saveBeforeRun({
      dirty: () => open,
      // While the prompt is open, `a` is saved elsewhere and `c` is edited.
      confirm: async () => { open = [doc(true, saves, 'b'), doc(true, saves, 'c')]; return true; },
    });
    assert.deepStrictEqual(saves, ['b', 'c']);
    assert.deepStrictEqual(result, { kind: 'run', failed: 0, total: 2 });
  });

  it('runs when every file was saved elsewhere during the prompt', async () => {
    let open: SavableDocument[] = [doc(true)];
    const result = await saveBeforeRun({ dirty: () => open, confirm: async () => { open = []; return true; } });
    assert.deepStrictEqual(result, { kind: 'run', failed: 0, total: 0 });
  });

  // Regression: one failed save cancelled the run although the other
  // files had been saved and needed re-auditing.
  it('still runs after a partial failure and reports the count', async () => {
    const result = await saveBeforeRun({ dirty: () => [doc(true), doc('reject'), doc(false)], confirm: async () => true });
    assert.deepStrictEqual(result, { kind: 'run', failed: 2, total: 3 });
  });

  // Regression: a rejecting save rejected the whole flow, so no
  // "could not be saved" message was shown.
  it('stops with a failure when nothing could be saved', async () => {
    const result = await saveBeforeRun({ dirty: () => [doc('reject'), doc('throw')], confirm: async () => true });
    assert.deepStrictEqual(result, { kind: 'allFailed', failed: 2 });
  });

  it('counts false, rejected and thrown saves as failed', async () => {
    assert.strictEqual(await countFailedSaves([doc(true), doc(false), doc('reject'), doc('throw')]), 3);
    assert.strictEqual(await countFailedSaves([]), 0);
  });
});
