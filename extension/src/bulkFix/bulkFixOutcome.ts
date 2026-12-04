/**
 * The second half of a Fix All run: from collected candidates to the
 * Refactor Preview, the apply, and the message that closes the run. Split
 * from bulkFixCommands.ts (which keeps the scopes, prompts and collection)
 * to keep each file within the 200-line limit.
 */

import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { capPreview, dropChangedCandidates, editedUris } from './bulkFixApplyPlan';
import { BULK_FIX_PREVIEW_CAP, type BulkFixAccumulator, uriKey } from './bulkFixModel';
import { buildPreviewEdit, writeReport } from './bulkFixPreview';
import { PreviewEditGuard } from './bulkFixPreviewGuard';
import { scopeTitle } from './bulkFixPrompts';
import { reportApplied, reportChangedWhileOpen, warnWithDetails } from './bulkFixResultMessages';
import { readCurrent } from './bulkFixSnapshots';
import { changedKeys } from './bulkFixTextCompare';
import type { BulkFixCandidate, BulkFixScope, BulkFixSkip } from './bulkFixTypes';

/** Collected candidates plus the text each edited file had when collected. */
export interface Collected {
  readonly acc: BulkFixAccumulator;
  /** Canonical file key -> collected text (only texts matching the server's stamp). */
  readonly snapshot: Map<string, string>;
}

/** Fixes that go into the preview plus every skip. */
interface PreviewPlan {
  readonly kept: BulkFixCandidate[];
  readonly skipped: BulkFixSkip[];
}

/** How the preview ended; undefined plan = the capped preview was declined. */
interface PreviewRun {
  readonly plan: PreviewPlan | undefined;
  readonly applied: boolean;
  /** Previewed files someone else changed while the preview was open. */
  readonly foreign: readonly string[];
}

/** What {@link reportOutcome} needs besides the run itself. */
interface OutcomeContext {
  readonly scope: BulkFixScope;
  readonly snapshot: ReadonlyMap<string, string>;
  readonly getChannel: () => vscode.OutputChannel;
}

/** Opens the Refactor Preview, then reports the outcome. */
export async function previewAndApply(
  scope: BulkFixScope,
  collected: Collected,
  getChannel: () => vscode.OutputChannel,
): Promise<void> {
  const { acc, snapshot } = collected;
  // Started BEFORE the pre-apply check and kept until the preview closes:
  // the check alone missed edits made while the preview waited for Apply.
  const guard = new PreviewEditGuard(
    acc.accepted.flatMap((c) => c.edits),
    snapshot,
  );
  let plan: PreviewPlan | undefined;
  let applied = false;
  let foreign: string[] = [];
  try {
    plan = await planPreview(acc, snapshot);
    // No early return here: reportOutcome below must still run for the
    // declined and nothing-produced cases.
    if (plan && plan.kept.length > 0) {
      guard.restrictTo(new Set(editedUris(plan.kept).map(uriKey)));
      writeReport(getChannel(), scopeTitle(scope), plan.kept, plan.skipped);
      // needsConfirmation on every entry: this resolves only after the user
      // applies or discards in the Refactor Preview tab.
      applied = await vscode.workspace.applyEdit(buildPreviewEdit(plan.kept));
      // Wire URIs, not the decoded keys, so the report's relative paths are
      // built from a well-formed URI.
      foreign = editedUris(plan.kept).filter((u) => guard.foreign.has(uriKey(u)));
    }
  } finally {
    // Disposed as soon as the preview closes: edits the user makes after
    // the apply are legitimate and must not raise the conflict warning.
    guard.dispose();
  }
  await reportOutcome({ plan, applied, foreign }, { scope, snapshot, getChannel });
}

/**
 * The message that closes a run, chosen by how the preview ended. Takes the
 * run as one object (it had four positional parameters, over the limit of
 * three, and two of them were easy to swap).
 */
async function reportOutcome(run: PreviewRun, ctx: OutcomeContext): Promise<void> {
  // Declined capped preview: planPreview already said so.
  if (!run.plan) return;
  const { kept, skipped } = run.plan;
  if (kept.length === 0) {
    // Fixable findings existed but none produced an edit: say why, per finding.
    writeReport(ctx.getChannel(), scopeTitle(ctx.scope), kept, skipped);
    await warnWithDetails(l10n('bulkFix.nothingProduced', { count: String(skipped.length) }), ctx.getChannel);
    return;
  }
  if (!run.applied) {
    void vscode.window.showInformationMessage(l10n('bulkFix.preview.discarded'));
    return;
  }
  if (run.foreign.length > 0) {
    await reportChangedWhileOpen(run.foreign, ctx.getChannel);
    return;
  }
  // Files whose text now differs from the snapshot are the ones the apply
  // really changed; entries unchecked in the preview leave theirs untouched.
  const after = await readCurrent(editedUris(kept));
  await reportApplied(
    { offered: kept.length, filesChanged: changedKeys(ctx.snapshot, after).size, skipped: skipped.length },
    ctx.getChannel,
  );
}

/**
 * Fixes that go into the preview plus every skip: drops fixes in files
 * edited since collection, then applies the preview cap (asking first).
 * Undefined when the user declines the capped preview.
 */
async function planPreview(
  acc: BulkFixAccumulator,
  snapshot: ReadonlyMap<string, string>,
): Promise<PreviewPlan | undefined> {
  // Files edited since collection (typing, save, checkout) would receive
  // edits at stale positions: drop their fixes and report each one. Before,
  // the edits were applied regardless and could land on the wrong text.
  const current = await readCurrent(editedUris(acc.accepted));
  const fresh = dropChangedCandidates(acc.accepted, changedKeys(snapshot, current));
  const capped = capPreview(fresh.kept, BULK_FIX_PREVIEW_CAP);
  if (capped.held.length > 0 && !(await confirmCapped(fresh.kept.length, capped.held.length, capped.heldFiles))) {
    vscode.window.setStatusBarMessage(l10n('bulkFix.canceled'), 4000);
    return undefined;
  }
  return { kept: capped.kept, skipped: [...acc.skipped, ...fresh.skipped, ...capped.held] };
}

/**
 * Modal notice before a capped preview opens: how many fixes the run made,
 * the limit, and how many are held back. Shown before the preview so the
 * user never mistakes a capped preview for the whole run.
 */
async function confirmCapped(total: number, held: number, files: number): Promise<boolean> {
  const open = l10n('bulkFix.previewCap.open');
  const pick = await vscode.window.showWarningMessage(
    l10n('bulkFix.previewCap.message', {
      total: String(total),
      cap: String(BULK_FIX_PREVIEW_CAP),
      held: String(held),
      files: String(files),
    }),
    { modal: true },
    open,
  );
  return pick === open;
}
