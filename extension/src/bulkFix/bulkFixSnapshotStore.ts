/**
 * The snapshots of one Fix All run, with a sticky record of the files that
 * were refused one. No `vscode` import, so the decisions are unit-tested.
 *
 * Why sticky: a file is snapshotted once per run, from the first batch whose
 * fixes edit it. A file refused in one batch (dirty buffer, unreadable, or
 * not the text the server positioned that batch's edits on) used to be
 * read again by a later batch whose fixes also edit it, and could be
 * accepted then. The first batch's fixes, positioned on the refused text,
 * then passed the pre-apply check and landed on the wrong text.
 */

import { snapshotMatchesServerText } from './bulkFixTextCompare';

/** Canonical file key -> snapshot text, plus the keys refused for the run. */
export class SnapshotStore {
  /** Accepted snapshots; a key absent here counts as changed when applying. */
  readonly texts = new Map<string, string>();
  /** Keys refused once; never accepted again within the run. */
  private readonly _rejected = new Set<string>();

  /** True when [key] was refused earlier in the run. */
  isRejected(key: string): boolean {
    return this._rejected.has(key);
  }

  /** Refuses [key] for the rest of the run and drops any snapshot it had. */
  reject(key: string): void {
    this._rejected.add(key);
    this.texts.delete(key);
  }

  /**
   * Accepts [text] as the snapshot of [key] when it is the text the server
   * positioned the edits on ([serverText]); refuses [key] otherwise, and
   * when [text] is undefined (unreadable now). A refused key stays refused.
   */
  admit(key: string, text: string | undefined, serverText: string | undefined): void {
    if (this._rejected.has(key)) return;
    if (text === undefined || !snapshotMatchesServerText(text, serverText)) {
      this.reject(key);
      return;
    }
    this.texts.set(key, text);
  }

  /**
   * Checks an already snapshotted [key] against a later batch's
   * [serverText]. Different text means that batch positioned its edits on
   * another version of the file than the earlier one, so not all of them
   * can be right: the file is refused and every fix in it is skipped.
   */
  recheck(key: string, serverText: string | undefined): void {
    const text = this.texts.get(key);
    if (text === undefined) return;
    if (!snapshotMatchesServerText(text, serverText)) this.reject(key);
  }
}
