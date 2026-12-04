/**
 * Unit tests for the pure "Fix All" logic and the LSP-backed provider:
 * batching, the cross-batch overlap guard, per-rule grouping, skip tallies,
 * Problems-panel argument parsing, provider availability and request params.
 * None of these need a VS Code host, so every offered/skipped decision the
 * extension makes on its own is covered here.
 */

import * as assert from 'assert';
import {
  BulkFixAccumulator,
  editedFileCount,
  skipCounts,
  toBatches,
  uriKey,
  wireEditsConflict,
} from '../../bulkFix/bulkFixModel';
import { groupByRule, ruleCount, ruleFromArg } from '../../bulkFix/bulkFixGrouping';
import { SaropaBulkFixProvider, scopeParams, type BulkFixLspClient } from '../../bulkFix/saropaBulkFixProvider';
import { dropChangedCandidates, editedUris, partitionSharedEdits } from '../../bulkFix/bulkFixApplyPlan';
import { changedKeys } from '../../bulkFix/bulkFixTextCompare';
import { l10n } from '../../i18n/runtime';
import type { BulkFixCandidate, WireEdit } from '../../bulkFix/bulkFixTypes';

/** Edit on [uri] from (line, s) to (line, e). */
function edit(uri: string, line: number, s: number, e: number, newText = 'x'): WireEdit {
  return { uri, range: { start: { line, character: s }, end: { line, character: e } }, newText };
}

/** Candidate of [rule] with [edits]. */
function cand(rule: string, edits: WireEdit[], alternatives = 1): BulkFixCandidate {
  return { source: 'saropa_lints', rule, uri: edits[0].uri, line: 1, column: 1, title: `Fix ${rule}`, alternatives, edits };
}

describe('bulkFixModel', () => {
  it('toBatches splits into fixed-size batches and survives size 0', () => {
    assert.deepStrictEqual(toBatches([1, 2, 3, 4, 5], 2), [[1, 2], [3, 4], [5]]);
    assert.deepStrictEqual(toBatches([1, 2], 0), [[1], [2]]);
  });

  it('uriKey treats both Windows URI spellings as one file', () => {
    assert.strictEqual(uriKey('file:///d%3A/src/a.dart'), uriKey('file:///D:/src/a.dart'));
  });

  it('wireEditsConflict mirrors the Dart planner rules', () => {
    const a = 'file:///a.dart';
    assert.strictEqual(wireEditsConflict(edit(a, 0, 0, 5), edit(a, 0, 5, 8)), false, 'touching replacements');
    assert.strictEqual(wireEditsConflict(edit(a, 0, 0, 6), edit(a, 0, 5, 8)), true, 'shared character');
    assert.strictEqual(wireEditsConflict(edit(a, 0, 5, 5), edit(a, 0, 5, 8)), true, 'insertion at boundary');
    assert.strictEqual(wireEditsConflict(edit(a, 0, 0, 6), edit('file:///b.dart', 0, 0, 6)), false, 'other file');
  });

  it('accumulator skips a cross-batch overlap and dedupes identical edits', () => {
    const acc = new BulkFixAccumulator();
    const shared = edit('file:///a.dart', 0, 0, 0, "import 'x.dart';\n");
    acc.add([cand('r1', [shared, edit('file:///a.dart', 3, 0, 4)])], []);
    // Second batch: same import (dedupe) and an edit overlapping r1's line-3 edit.
    acc.add([cand('r2', [shared, edit('file:///a.dart', 9, 0, 1)]), cand('r3', [edit('file:///a.dart', 3, 2, 6)])], [
      { rule: 'r9', uri: 'file:///b.dart', line: 4, reason: 'unsavedBuffer' },
    ]);
    assert.deepStrictEqual(acc.accepted.map((c) => c.rule), ['r1', 'r2']);
    // r2 keeps the shared import: unchecking r1 must not strip what r2 needs.
    assert.strictEqual(acc.accepted[1].edits.length, 2, 'shared import kept on r2');
    assert.deepStrictEqual(skipCounts(acc.skipped), {
      overlap: 1,
      fixFailed: 0,
      unsavedBuffer: 1,
      unresolved: 0,
      changedDuringRun: 0,
      previewLimit: 0,
    });
  });

  it('groupByRule sorts by rule and keeps the largest alternative count', () => {
    const groups = groupByRule([
      cand('zeta', [edit('file:///a.dart', 0, 0, 1)]),
      cand('alpha', [edit('file:///a.dart', 1, 0, 1)], 3),
      cand('alpha', [edit('file:///b.dart', 1, 0, 1)]),
    ]);
    assert.deepStrictEqual(groups.map((g) => g.rule), ['alpha', 'zeta']);
    assert.strictEqual(groups[0].candidates.length, 2);
    assert.strictEqual(groups[0].alternatives, 3);
  });

  it('editedFileCount counts distinct edited files', () => {
    const list = [cand('a', [edit('file:///a.dart', 0, 0, 1)]), cand('b', [edit('file:///D:/b.dart', 0, 0, 1), edit('file:///d%3A/b.dart', 2, 0, 1)])];
    assert.strictEqual(editedFileCount(list), 2);
  });

  it('ruleCount handles an absent map', () => {
    assert.strictEqual(ruleCount(undefined), 0);
    assert.strictEqual(ruleCount({ a: 1, b: 2 }), 2);
  });

  it('ruleFromArg reads strings and saropa_lints markers only', () => {
    assert.strictEqual(ruleFromArg('avoid_x'), 'avoid_x');
    assert.strictEqual(ruleFromArg({ marker: { source: 'saropa_lints', code: 'avoid_y' } }), 'avoid_y');
    assert.strictEqual(ruleFromArg({ marker: { source: 'saropa_lints', code: { value: 'avoid_z' } } }), 'avoid_z');
    assert.strictEqual(ruleFromArg({ marker: { source: 'dart', code: 'unused_import' } }), undefined);
    assert.strictEqual(ruleFromArg(undefined), undefined);
  });
});

/** Fake client recording requests. */
function fakeClient(overrides: Partial<BulkFixLspClient> = {}): BulkFixLspClient & { calls: Array<[string, object]> } {
  const calls: Array<[string, object]> = [];
  return {
    isRunning: true,
    bulkFixProtocolVersion: 1,
    calls,
    async sendRequest<R>(method: string, params: object): Promise<R> {
      calls.push([method, params]);
      return { ready: true, candidates: [], skipped: [] } as unknown as R;
    },
    ...overrides,
  };
}

describe('SaropaBulkFixProvider', () => {
  it('reports off, outdated and ready', () => {
    assert.strictEqual(new SaropaBulkFixProvider(() => undefined).availability(), 'off');
    assert.strictEqual(new SaropaBulkFixProvider(() => fakeClient({ isRunning: false })).availability(), 'off');
    assert.strictEqual(
      new SaropaBulkFixProvider(() => fakeClient({ bulkFixProtocolVersion: undefined })).availability(),
      'outdated',
    );
    assert.strictEqual(new SaropaBulkFixProvider(() => fakeClient()).availability(), 'ready');
  });

  it('scopeParams maps each scope to request params', () => {
    assert.deepStrictEqual(scopeParams({ kind: 'workspace' }), {});
    assert.deepStrictEqual(scopeParams({ kind: 'file', uri: 'file:///a.dart', fileName: 'a.dart' }), { uris: ['file:///a.dart'] });
    assert.deepStrictEqual(scopeParams({ kind: 'rule', rule: 'r' }), { rule: 'r' });
  });

  it('collect sends the batch URIs with the rule filter', async () => {
    const client = fakeClient();
    const provider = new SaropaBulkFixProvider(() => client);
    const result = await provider.collect(['file:///a.dart', 'file:///b.dart'], { kind: 'rule', rule: 'r' });
    assert.deepStrictEqual(client.calls, [['saropa/bulkFixCollect', { rule: 'r', uris: ['file:///a.dart', 'file:///b.dart'] }]]);
    assert.deepStrictEqual(result, { ready: true, candidates: [], skipped: [], fileTexts: {} });
  });

  it('collect defaults a malformed reply instead of throwing', async () => {
    const client = fakeClient({ sendRequest: async <R>() => null as unknown as R });
    const result = await new SaropaBulkFixProvider(() => client).collect([], { kind: 'workspace' });
    assert.deepStrictEqual(result, { ready: false, candidates: [], skipped: [], fileTexts: {} });
  });

  it('summarize forwards the cancellation token to the server request', async () => {
    // Regression: the summary could re-analyze many files with no way to
    // stop it; the token is what turns a cancel into `$/cancelRequest`.
    let seen: unknown;
    const client = fakeClient({
      sendRequest: async <R>(_m: string, _p: object, token?: unknown) => {
        seen = token;
        return { ready: true } as unknown as R;
      },
    });
    const token = { isCancellationRequested: false };
    await new SaropaBulkFixProvider(() => client).summarize({ kind: 'workspace' }, token);
    assert.strictEqual(seen, token);
  });

  it('a missing server fails with the localized message', async () => {
    // Regression: a hardcoded English string reached the user verbatim.
    await assert.rejects(
      new SaropaBulkFixProvider(() => undefined).summarize({ kind: 'workspace' }),
      (err: Error) => err.message === l10n('bulkFix.serverNotRunning') && !err.message.startsWith('bulkFix.'),
    );
  });
});

describe('bulkFixApplyPlan', () => {
  const a = 'file:///a.dart';
  const shared = edit(a, 0, 0, 0, "import 'x.dart';\n");

  it('partitionSharedEdits lists a shared import once, owned by no fix', () => {
    const r1 = cand('r1', [shared, edit(a, 3, 0, 1)]);
    const r2 = cand('r2', [shared, edit(a, 5, 0, 1)]);
    const part = partitionSharedEdits([r1, r2]);
    assert.strictEqual(part.shared.length, 1);
    assert.strictEqual(part.shared[0].users, 2);
    assert.deepStrictEqual(part.own.map((o) => o.edits.length), [1, 1]);
  });

  it('partitionSharedEdits keeps a single-user edit with its fix', () => {
    // r2 alone (r1 dropped): the import is now r2's own edit, not shared.
    const part = partitionSharedEdits([cand('r2', [shared, edit(a, 5, 0, 1)])]);
    assert.strictEqual(part.shared.length, 0);
    assert.strictEqual(part.own[0].edits.length, 2);
  });

  it('changedKeys flags edited, unreadable and never-snapshotted files', () => {
    const snapshot = new Map([
      ['k1', 'same'],
      ['k2', 'old'],
      ['k3', 'gone'],
    ]);
    const current = new Map<string, string | undefined>([
      ['k1', 'same'],
      ['k2', 'new'],
      ['k3', undefined],
      ['k4', 'dirty at collection'],
    ]);
    assert.deepStrictEqual([...changedKeys(snapshot, current)].sort(), ['k2', 'k3', 'k4']);
  });

  it('dropChangedCandidates skips fixes touching a changed file and says why', () => {
    const b = 'file:///b.dart';
    const result = dropChangedCandidates(
      [cand('r1', [edit(a, 1, 0, 1)]), cand('r2', [edit(b, 1, 0, 1)])],
      new Set([uriKey(b)]),
    );
    assert.deepStrictEqual(result.kept.map((c) => c.rule), ['r1']);
    assert.deepStrictEqual(result.skipped.map((s) => [s.rule, s.reason]), [['r2', 'changedDuringRun']]);
  });

  it('editedUris returns one spelling per file', () => {
    const list = [cand('a', [edit('file:///D:/b.dart', 0, 0, 1), edit('file:///d%3A/b.dart', 2, 0, 1)])];
    assert.strictEqual(editedUris(list).length, 1);
  });
});
