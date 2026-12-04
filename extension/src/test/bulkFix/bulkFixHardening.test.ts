/**
 * Regression tests for the Fix All hardening: line-ending-insensitive change
 * detection, the preview cap, telling the apply's own edits apart from
 * someone else's while the Refactor Preview is open, and runs with
 * thousands of edits. Pure logic only (no VS Code host needed).
 */

import * as assert from 'assert';
import { capPreview, partitionSharedEdits } from '../../bulkFix/bulkFixApplyPlan';
import { isForeignChange, isOwnChange } from '../../bulkFix/bulkFixOwnChange';
import { changedKeys, normalizeEol } from '../../bulkFix/bulkFixTextCompare';
import { groupByRule } from '../../bulkFix/bulkFixGrouping';
import { BulkFixAccumulator, BULK_FIX_PREVIEW_CAP, skipCounts } from '../../bulkFix/bulkFixModel';
import type { BulkFixCandidate, WireEdit, WireRange } from '../../bulkFix/bulkFixTypes';

/** Range on [line] from column [s] to column [e]. */
function range(line: number, s: number, e: number): WireRange {
  return { start: { line, character: s }, end: { line, character: e } };
}

/** Edit on [uri] replacing (line, s..e) with [newText]. */
function edit(uri: string, line: number, s: number, e: number, newText = 'x'): WireEdit {
  return { uri, range: range(line, s, e), newText };
}

/** Candidate of [rule] whose finding is in the first edit's file. */
function cand(rule: string, edits: WireEdit[]): BulkFixCandidate {
  return { source: 'saropa_lints', rule, uri: edits[0].uri, line: 1, column: 1, title: `Fix ${rule}`, alternatives: 1, edits };
}

describe('bulkFix hardening: line endings', () => {
  it('a mixed-line-ending file read back unified is not "changed"', () => {
    // Regression: the editor unifies line breaks when it opens a file, so a
    // disk snapshot with mixed breaks never matched and every fix in such a
    // file was skipped as changedDuringRun.
    const snapshot = new Map([['k', 'a\r\nb\nc\r\nd']]);
    // Unified either way (to CRLF or to LF): same lines, same columns.
    assert.strictEqual(changedKeys(snapshot, new Map([['k', 'a\r\nb\r\nc\r\nd']])).size, 0);
    assert.strictEqual(changedKeys(snapshot, new Map([['k', 'a\nb\nc\nd']])).size, 0);
  });

  it('a lone CR rewritten by the editor still counts as changed', () => {
    // The server breaks lines on \n only, the editor also on a lone \r, so
    // their line numbers differ in such a file: skipping is the safe call.
    const snapshot = new Map([['k', 'a\rb']]);
    assert.deepStrictEqual([...changedKeys(snapshot, new Map([['k', 'a\nb']]))], ['k']);
  });

  it('a real edit in a mixed-line-ending file is still detected', () => {
    const snapshot = new Map([['k', 'a\r\nb\nc']]);
    // Same breaks, different character: positions would still line up, but
    // the text the fix was computed on is gone.
    assert.deepStrictEqual([...changedKeys(snapshot, new Map([['k', 'a\r\nB\nc']]))], ['k']);
    // An added blank line moves every later line: must count as changed.
    assert.deepStrictEqual([...changedKeys(snapshot, new Map([['k', 'a\r\n\r\nb\nc']]))], ['k']);
  });

  it('normalizeEol rewrites CRLF only, keeping line count and columns', () => {
    const before = 'ab\r\ncd\ref\ngh';
    const after = normalizeEol(before);
    assert.strictEqual(after, 'ab\ncd\ref\ngh');
    assert.strictEqual(after.split('\n').length, before.split(/\r?\n/).length);
  });
});

describe('bulkFix hardening: preview cap', () => {
  const a = 'file:///a.dart';
  const b = 'file:///b.dart';
  const c = 'file:///c.dart';

  it('keeps everything at or under the cap', () => {
    const list = [cand('r', [edit(a, 0, 0, 1)]), cand('r', [edit(b, 0, 0, 1)])];
    const result = capPreview(list, 2);
    assert.strictEqual(result.kept.length, 2);
    assert.strictEqual(result.held.length, 0);
  });

  it('holds back whole files beyond the cap and reports every one', () => {
    const list = [
      cand('r', [edit(a, 0, 0, 1)]),
      cand('r', [edit(a, 1, 0, 1)]),
      cand('r', [edit(b, 0, 0, 1)]),
      cand('r', [edit(b, 1, 0, 1)]),
      cand('r', [edit(c, 0, 0, 1)]),
    ];
    const result = capPreview(list, 3);
    // b does not fit after a (2 + 2 > 3), so b and c are held back whole.
    assert.deepStrictEqual(result.kept.map((k) => k.uri), [a, a]);
    assert.strictEqual(result.held.length, 3);
    assert.strictEqual(result.heldFiles, 2);
    // Never silent: every candidate is either previewed or listed.
    assert.strictEqual(result.kept.length + result.held.length, list.length);
    assert.strictEqual(skipCounts(result.held).previewLimit, 3);
  });

  it('splits a first file that alone exceeds the cap instead of stalling', () => {
    const list = Array.from({ length: 5 }, (_, i) => cand('r', [edit(a, i, 0, 1)]));
    const result = capPreview(list, 2);
    assert.strictEqual(result.kept.length, 2);
    assert.strictEqual(result.held.length, 3);
    assert.strictEqual(result.heldFiles, 1);
  });
});

describe('bulkFix hardening: edits while the preview is open', () => {
  const a = 'file:///a.dart';
  // No collected text: only the single-edit exact match can match.
  const planned = { edits: [edit(a, 0, 0, 0, "import 'x.dart';\n"), edit(a, 4, 2, 7, 'logger')] };

  it('the apply itself is not foreign, also with CRLF breaks', () => {
    assert.strictEqual(isOwnChange({ range: range(4, 2, 7), text: 'logger' }, planned), true);
    // A CRLF document gets the inserted line break as \r\n.
    assert.strictEqual(isOwnChange({ range: range(0, 0, 0), text: "import 'x.dart';\r\n" }, planned), true);
    assert.strictEqual(isForeignChange([{ range: range(4, 2, 7), text: 'logger' }], planned, false), false);
  });

  it('a deletion or partial text inside a planned range is foreign', () => {
    // Regression: containment plus a substring test counted these as the
    // apply (the empty text of a deletion is a substring of everything), so
    // a real edit made while the preview was open raised no warning.
    assert.strictEqual(isOwnChange({ range: range(4, 3, 6), text: '' }, planned), false);
    assert.strictEqual(isOwnChange({ range: range(4, 3, 7), text: 'ogger' }, planned), false);
    assert.strictEqual(isOwnChange({ range: range(4, 2, 7), text: 'log' }, planned), false);
    // Exact text on a different range is not the apply either.
    assert.strictEqual(isOwnChange({ range: range(4, 2, 6), text: 'logger' }, planned), false);
  });

  it('typing elsewhere, typing other text, and undo are foreign', () => {
    assert.strictEqual(isForeignChange([{ range: range(9, 0, 0), text: 'a' }], planned, false), true);
    assert.strictEqual(isForeignChange([{ range: range(4, 2, 7), text: 'zzz' }], planned, false), true);
    assert.strictEqual(isForeignChange([{ range: range(4, 2, 7), text: 'logger' }], planned, true), true);
  });

  it('an event with no content change (save, dirty flag) is ignored', () => {
    assert.strictEqual(isForeignChange([], planned, true), false);
  });
});

describe('bulkFix hardening: thousands of edits', () => {
  it('accumulates, groups, partitions and caps 25,000 fixes correctly and fast', function () {
    this.timeout(20000);
    const big = 'file:///big.dart';
    const shared = edit(big, 0, 0, 0, "import 'log.dart';\n");
    // 5,000 fixes in one file (all sharing one import) plus 20,000 single-fix
    // files: the shape of a rule firing on every line of a generated file.
    const inBig = Array.from({ length: 5000 }, (_, i) => cand('per_line', [shared, edit(big, i + 1, 0, 3, 'abc')]));
    const spread = Array.from({ length: 20000 }, (_, i) => cand(`rule_${i % 50}`, [edit(`file:///f${i}.dart`, 2, 0, 1)]));
    const started = Date.now();
    const acc = new BulkFixAccumulator();
    acc.add(inBig, []);
    acc.add(spread, []);
    const part = partitionSharedEdits(acc.accepted);
    const groups = groupByRule(acc.accepted);
    const capped = capPreview(acc.accepted, BULK_FIX_PREVIEW_CAP);
    const elapsed = Date.now() - started;
    assert.strictEqual(acc.accepted.length, 25000);
    assert.strictEqual(acc.skipped.length, 0);
    assert.strictEqual(part.shared.length, 1);
    assert.strictEqual(part.shared[0].users, 5000);
    assert.strictEqual(groups.length, 51);
    // The big file fills the preview exactly; the rest is listed, not lost.
    assert.strictEqual(capped.kept.length, BULK_FIX_PREVIEW_CAP);
    assert.strictEqual(capped.kept.length + capped.held.length, 25000);
    // The quadratic versions took many seconds here; the bound is generous
    // so a slow CI machine does not flake, yet far below quadratic time.
    assert.ok(elapsed < 5000, `took ${elapsed} ms`);
  });
});
