/**
 * The collection step of a Fix All run: every file batch sent to the
 * provider under one cancellable progress notification, with the edited
 * files snapshotted batch by batch. Split from bulkFixCommands.ts to keep
 * each file within the 200-line limit.
 */

import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { editedUris } from './bulkFixApplyPlan';
import { BULK_FIX_BATCH_SIZE, BulkFixAccumulator, toBatches } from './bulkFixModel';
import type { Collected } from './bulkFixOutcome';
import { showFailure } from './bulkFixResultMessages';
import { SnapshotStore } from './bulkFixSnapshotStore';
import { addSnapshots } from './bulkFixSnapshots';
import { textsByKey } from './bulkFixTextCompare';
import type { BulkFixProvider, BulkFixScope } from './bulkFixTypes';

/** Collects all batches; undefined (after a message) when canceled or failed. */
export async function collectWithProgress(
  provider: BulkFixProvider,
  scope: BulkFixScope,
  files: readonly string[],
): Promise<Collected | undefined> {
  const acc = new BulkFixAccumulator();
  // One store for the whole run, so a file refused by one batch is never
  // accepted by a later one (see SnapshotStore).
  const store = new SnapshotStore();
  const batches = toBatches(files, BULK_FIX_BATCH_SIZE);
  let done = 0;
  try {
    const finished = await vscode.window.withProgress(
      { location: vscode.ProgressLocation.Notification, title: l10n('bulkFix.progress.collecting'), cancellable: true },
      async (progress, token) => {
        for (const batch of batches) {
          // Checked between batches: the server finishes a batch it started.
          if (token.isCancellationRequested) return false;
          const result = await provider.collect(batch, scope, token);
          acc.add(result.candidates, result.skipped);
          // Snapshot now so a later edit is detected before applying; the
          // server's texts reject a snapshot of a change that landed during
          // collection (not the text the edits were positioned on).
          await addSnapshots(store, editedUris(result.candidates), textsByKey(result.fileTexts));
          done += batch.length;
          progress.report({
            increment: (batch.length / files.length) * 100,
            message: l10n('bulkFix.progress.files', { done: String(done), total: String(files.length) }),
          });
        }
        return true;
      },
    );
    if (!finished) {
      void vscode.window.showInformationMessage(
        l10n('bulkFix.canceledDuringCollect', { done: String(done), total: String(files.length) }),
      );
      return undefined;
    }
    return { acc, snapshot: store.texts };
  } catch (err) {
    showFailure(err);
    return undefined;
  }
}
