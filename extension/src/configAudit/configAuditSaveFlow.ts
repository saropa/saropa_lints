/**
 * The "save audited files before a manual run" decision, kept free of
 * `vscode` so every branch is unit-tested under plain mocha. The controller
 * supplies the live dirty-document list and the consent prompt.
 *
 * The CLI reads files from disk, so a run over unsaved edits (typically the
 * one a quick fix just made) would report stale positions.
 */

/** A document "Save and Run" may save (`vscode.TextDocument` fits). */
export interface SavableDocument {
  save(): PromiseLike<boolean>;
}

/** Live inputs of the flow. */
export interface SaveFlowDeps<D extends SavableDocument> {
  /** Unsaved audited documents as of this call; called again after the prompt. */
  readonly dirty: () => readonly D[];
  /** Asks to save [count] files; true when the user chose "Save and Run". */
  readonly confirm: (count: number) => PromiseLike<boolean>;
}

/**
 * How the flow ended:
 *  - `run`: go ahead; [failed] of [total] saves did not happen (0 when all
 *    did, or nothing needed saving) and must be reported;
 *  - `declined`: the user did not choose "Save and Run";
 *  - `allFailed`: nothing could be saved, so a run would only repeat the
 *    previous result.
 */
export type SaveFlowResult =
  | { readonly kind: 'run'; readonly failed: number; readonly total: number }
  | { readonly kind: 'declined' }
  | { readonly kind: 'allFailed'; readonly failed: number };

/**
 * Saves the unsaved audited files with consent; see {@link SaveFlowResult}.
 *
 * Bug fix: the dirty list was captured before the open-ended prompt and
 * saved as-is after it, so a file saved, closed or newly edited while the
 * prompt was open was handled wrongly. The list is read again after the
 * answer. Bug fix: one failed save cancelled the whole run, although the
 * files that did save had changed on disk and needed re-auditing; a partial
 * failure now runs and reports the failures.
 */
export async function saveBeforeRun<D extends SavableDocument>(deps: SaveFlowDeps<D>): Promise<SaveFlowResult> {
  const asked = deps.dirty();
  if (asked.length === 0) return { kind: 'run', failed: 0, total: 0 };
  if (!(await deps.confirm(asked.length))) return { kind: 'declined' };
  const current = deps.dirty();
  const failed = await countFailedSaves(current);
  // An empty list (all saved elsewhere while the prompt was open) runs;
  // only "something to save and none of it saved" stops the run.
  if (current.length > 0 && failed === current.length) return { kind: 'allFailed', failed };
  return { kind: 'run', failed, total: current.length };
}

/**
 * Saves [docs] in parallel; the number that did not save. A save that
 * resolves false, rejects, or throws synchronously all count as failed.
 *
 * Bug fix: a rejecting save rejected `Promise.all`, so the caller neither
 * reported the failure nor cleaned up after the saves that did succeed.
 */
export async function countFailedSaves(docs: readonly SavableDocument[]): Promise<number> {
  // `then` wrapping turns a synchronous throw into a rejection.
  const results = await Promise.allSettled(docs.map((d) => Promise.resolve().then(() => d.save())));
  return results.filter((r) => r.status === 'rejected' || r.value !== true).length;
}
