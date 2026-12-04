/**
 * Watches the files a Fix All run will edit while its Refactor Preview is
 * open, and flags any file someone else changes in that window.
 *
 * Why this exists: `workspace.applyEdit` with `needsConfirmation` resolves
 * only after the user selects Apply or Discard, which can be minutes later.
 * The pre-apply snapshot check runs before the preview opens, so an edit
 * typed (or a git checkout, or format-on-save) while the preview waits was
 * never seen, and Apply placed the fixes at positions computed for the
 * earlier text.
 *
 * What the public API allows, checked against the installed `@types/vscode`:
 * `WorkspaceEdit` has no versioned edit (no member takes a document
 * version), `WorkspaceEditMetadata` carries only `isRefactoring`, and no API
 * can disable the preview's Apply button or tell which entries stayed
 * checked. So this guard cannot PREVENT a misplaced apply. It detects the
 * conflicting change as it happens, warns at once with a way to discard the
 * preview, and after an apply names every affected file so it can be
 * reviewed or undone. VS Code's own handling of such conflicts inside the
 * preview is internal and not relied on here.
 */

import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { ForeignTracker } from './bulkFixForeignTracker';
import { isForeignChange } from './bulkFixOwnChange';
import { normalizeEol } from './bulkFixTextCompare';
import { uriKey } from './bulkFixModel';
import type { WireEdit } from './bulkFixTypes';

/**
 * Internal workbench command behind the preview's Discard button. Not part
 * of the public API, so a failure to run it falls back to telling the user
 * which button to select.
 */
const DISCARD_PREVIEW_COMMAND = 'refactorPreview.discard';

/** Detects edits by anyone but the apply on the files a preview will edit. */
export class PreviewEditGuard implements vscode.Disposable {
  /** Planned edits per canonical file key. */
  private readonly _edits = new Map<string, WireEdit[]>();
  /** Flagged file keys and the run's single warning (see ForeignTracker). */
  private readonly _tracker = new ForeignTracker();
  /** URI of each flagged key, to name the file in a warning given later. */
  private readonly _flaggedUris = new Map<string, vscode.Uri>();
  private readonly _subscriptions: vscode.Disposable[] = [];

  /**
   * Starts watching every file [edits] touch. [snapshot] is the text each
   * file had when collected, used to judge on-disk changes of files that
   * are not open in an editor (those raise no document change event).
   */
  constructor(edits: readonly WireEdit[], private readonly _snapshot: ReadonlyMap<string, string>) {
    for (const e of edits) {
      const key = uriKey(e.uri);
      let list = this._edits.get(key);
      if (!list) this._edits.set(key, (list = []));
      list.push(e);
    }
    this._subscriptions.push(vscode.workspace.onDidChangeTextDocument((event) => this._onDocumentChange(event)));
    // Disk changes of closed files (git checkout, another tool). Creation is
    // ignored: a target file that did not exist has no edits to misplace.
    const watcher = vscode.workspace.createFileSystemWatcher('**/*.dart', true, false, false);
    this._subscriptions.push(
      watcher,
      watcher.onDidChange((uri) => void this._onDiskChange(uri)),
      watcher.onDidDelete((uri) => this._flag(uriKey(uri.toString()), uri)),
    );
  }

  /** File keys changed by someone else since the guard started. */
  get foreign(): ReadonlySet<string> {
    return this._tracker.foreign;
  }

  /**
   * Narrows the guard to the files that actually go into the preview. The
   * guard starts before the pre-apply check (so no change slips between
   * that check and the preview), when the final set is not yet known;
   * files dropped by the check or held back by the preview cap stop
   * counting here, since no edit of theirs will be applied. A warning
   * already spent on a dropped file goes to a remaining flagged file, which
   * otherwise would never be named (one warning per run).
   */
  restrictTo(keys: ReadonlySet<string>): void {
    for (const key of [...this._edits.keys()]) {
      if (!keys.has(key)) this._edits.delete(key);
    }
    const again = this._tracker.restrictTo(keys);
    const uri = again === undefined ? undefined : this._flaggedUris.get(again);
    if (uri) void warnChangedWhileOpen(uri);
  }

  dispose(): void {
    for (const s of this._subscriptions) s.dispose();
    this._subscriptions.length = 0;
  }

  /** Buffer edits: foreign unless every content change matches a planned edit. */
  private _onDocumentChange(event: vscode.TextDocumentChangeEvent): void {
    const key = uriKey(event.document.uri.toString());
    const edits = this._edits.get(key);
    if (!edits) return;
    const undoOrRedo =
      event.reason === vscode.TextDocumentChangeReason.Undo || event.reason === vscode.TextDocumentChangeReason.Redo;
    // The collected text goes along so a merged change (VS Code collapses
    // 1,000+ edits to one document into one change) can be rebuilt and
    // recognized as the apply instead of flagged as someone else's edit.
    const planned = { edits, original: this._snapshot.get(key) };
    if (isForeignChange(event.contentChanges, planned, undoOrRedo)) this._flag(key, event.document.uri);
  }

  /**
   * Disk change: compares the file on disk with the collected text. A save
   * of unchanged text, or a save after the apply, matches (or the buffer
   * check already flagged it), so only a real content change is flagged.
   */
  private async _onDiskChange(uri: vscode.Uri): Promise<void> {
    const key = uriKey(uri.toString());
    if (!this._edits.has(key)) return;
    const before = this._snapshot.get(key);
    let text: string | undefined;
    try {
      text = new TextDecoder('utf-8').decode(await vscode.workspace.fs.readFile(uri));
    } catch {
      text = undefined;
    }
    // Unreadable now, or no known-good text: there is no safe base, flag it.
    if (text === undefined || before === undefined || normalizeEol(text) !== normalizeEol(before)) {
      this._flag(key, uri);
    }
  }

  /** Records [key] and, once per run, warns while the preview is still open. */
  private _flag(key: string, uri: vscode.Uri): void {
    if (!this._edits.has(key)) return;
    this._flaggedUris.set(key, uri);
    if (this._tracker.flag(key)) void warnChangedWhileOpen(uri);
  }
}

/**
 * Warning shown the moment a previewed file changes: the preview's fixes
 * were positioned on the earlier text. Offers to discard the preview.
 */
async function warnChangedWhileOpen(uri: vscode.Uri): Promise<void> {
  const discard = l10n('bulkFix.guard.discard');
  const pick = await vscode.window.showWarningMessage(
    l10n('bulkFix.guard.changedWhileOpen', { file: vscode.workspace.asRelativePath(uri, false) }),
    discard,
  );
  if (pick !== discard) return;
  try {
    await vscode.commands.executeCommand(DISCARD_PREVIEW_COMMAND);
  } catch {
    // Command missing in this VS Code build: say which button to select.
    void vscode.window.showInformationMessage(l10n('bulkFix.guard.discardManually'));
  }
}
