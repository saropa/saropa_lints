/**
 * Bookkeeping of the files someone else changed while a Fix All preview is
 * open, and of the one warning a run shows about them. No `vscode` import,
 * so the warn-once rule is unit-tested; the preview guard does the I/O.
 */

/** Flagged file keys plus which of them the run's warning was about. */
export class ForeignTracker {
  private readonly _foreign = new Set<string>();
  /** Key the shown warning named; undefined when none is shown. */
  private _warnedKey: string | undefined;

  /** File keys changed by someone else and still in the preview. */
  get foreign(): ReadonlySet<string> {
    return this._foreign;
  }

  /**
   * Records [key] as changed by someone else. True when a warning should be
   * shown now: one per run, so a burst of keystrokes does not stack toasts.
   */
  flag(key: string): boolean {
    this._foreign.add(key);
    if (this._warnedKey !== undefined) return false;
    this._warnedKey = key;
    return true;
  }

  /**
   * Keeps only the flagged keys in [keys] (the files the preview really
   * edits). Returns a key to warn about now, or undefined.
   *
   * Why: the run's single warning could have been spent on a file that is
   * then dropped from the preview (changed before the pre-apply check, or
   * held back by the cap). A file that stays in the preview and was flagged
   * after it got no warning at all, so the user applied fixes onto it
   * unwarned. The warning is freed and, when such a file exists, given to it.
   */
  restrictTo(keys: ReadonlySet<string>): string | undefined {
    for (const key of [...this._foreign]) {
      if (!keys.has(key)) this._foreign.delete(key);
    }
    if (this._warnedKey === undefined || keys.has(this._warnedKey)) return undefined;
    this._warnedKey = undefined;
    const next = this._foreign.values().next();
    if (next.done) return undefined;
    this._warnedKey = next.value;
    return next.value;
  }
}
