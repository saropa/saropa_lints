/**
 * Regression tests for the per-run state of a Fix All: the sticky snapshot
 * refusals across collect batches, and the single "changed while the
 * preview was open" warning. Pure logic only (no VS Code host needed).
 */

import * as assert from 'assert';
import { ForeignTracker } from '../../bulkFix/bulkFixForeignTracker';
import { SnapshotStore } from '../../bulkFix/bulkFixSnapshotStore';

describe('bulkFix run state: snapshot refusals stay refused', () => {
  it('a file refused by one batch is not accepted by a later batch', () => {
    // Regression: batch 1 saw a server text that differed from the file, so
    // the file was left out; batch 2's server text matched the now-current
    // text and the file was snapshotted, letting batch 1's fixes (positioned
    // on the refused text) pass the pre-apply check.
    const store = new SnapshotStore();
    store.admit('k', 'new', 'old');
    assert.strictEqual(store.texts.has('k'), false);
    store.admit('k', 'new', 'new');
    assert.strictEqual(store.texts.has('k'), false);
    assert.strictEqual(store.isRejected('k'), true);
  });

  it('an unreadable or dirty file is refused for the run', () => {
    const store = new SnapshotStore();
    store.admit('gone', undefined, 'x');
    store.reject('dirty');
    store.admit('dirty', 'x', 'x');
    assert.strictEqual(store.texts.size, 0);
  });

  it('a later batch positioned on other text refuses an accepted file', () => {
    const store = new SnapshotStore();
    store.admit('k', 'v1', 'v1');
    store.recheck('k', 'v1');
    assert.strictEqual(store.texts.get('k'), 'v1');
    store.recheck('k', 'v2');
    assert.strictEqual(store.texts.has('k'), false);
    assert.strictEqual(store.isRejected('k'), true);
  });

  it('a matching file is kept, line breaks ignored', () => {
    const store = new SnapshotStore();
    store.admit('k', 'a\r\nb', 'a\nb');
    assert.strictEqual(store.texts.get('k'), 'a\r\nb');
  });
});

describe('bulkFix run state: one warning per preview', () => {
  it('warns once for a burst of flags', () => {
    const tracker = new ForeignTracker();
    assert.strictEqual(tracker.flag('a'), true);
    assert.strictEqual(tracker.flag('a'), false);
    assert.strictEqual(tracker.flag('b'), false);
    assert.deepStrictEqual([...tracker.foreign].sort(), ['a', 'b']);
  });

  it('a warning spent on a file dropped from the preview moves to a kept one', () => {
    // Regression: the warning named a file later restricted out of the
    // preview, and a kept file flagged after it was never warned about.
    const tracker = new ForeignTracker();
    tracker.flag('dropped');
    tracker.flag('kept');
    assert.strictEqual(tracker.restrictTo(new Set(['kept'])), 'kept');
    assert.deepStrictEqual([...tracker.foreign], ['kept']);
    // Already warned about the kept file: no second warning.
    assert.strictEqual(tracker.flag('kept'), false);
  });

  it('a freed warning is available again when no flagged file remains', () => {
    const tracker = new ForeignTracker();
    tracker.flag('dropped');
    assert.strictEqual(tracker.restrictTo(new Set(['other'])), undefined);
    assert.strictEqual(tracker.foreign.size, 0);
    assert.strictEqual(tracker.flag('other'), true);
  });

  it('a warning about a kept file is not repeated by the restriction', () => {
    const tracker = new ForeignTracker();
    tracker.flag('kept');
    assert.strictEqual(tracker.restrictTo(new Set(['kept'])), undefined);
  });
});
