/**
 * Text comparisons behind Fix All's change detection: line-break-insensitive
 * equality, which files changed since collection, whether a snapshot is the
 * text the server positioned its edits on, and which open documents count
 * as "the file".
 * No `vscode` import, so all of it is unit-tested.
 */

import { uriKey } from './bulkFixModel';

/**
 * [text] with every `\r\n` written as `\n`.
 *
 * Why comparisons go through this: VS Code's text model holds ONE line-break
 * style per document, so a file with mixed CRLF/LF line endings reads back
 * from an open editor with its breaks unified, while the same file read
 * from disk keeps them mixed. Comparing raw text made such a file look
 * "changed" the moment the Refactor Preview (or the user) opened it, and
 * every fix in it was skipped as `changedDuringRun`. Detection is not
 * weakened: edit positions are (line, character) pairs, and swapping CRLF
 * for LF keeps every line's number and every character's column before the
 * break, so the edits still land correctly; any change that moves text
 * still differs after normalization.
 *
 * A lone `\r` is deliberately NOT normalized: the server's offset-to-position
 * conversion breaks lines on `\n` only, while the editor also breaks on a
 * lone `\r`, so in such a file the two disagree on line numbers. Leaving it
 * unnormalized keeps that file detected as changed once the editor rewrites
 * its breaks, so its fixes are skipped rather than misplaced.
 */
export function normalizeEol(text: string): string {
  return text.replace(/\r\n/g, '\n');
}

/**
 * Keys of [current] whose text differs from the [snapshot] taken right after
 * collection, ignoring line-break style (see {@link normalizeEol}). A key
 * with no snapshot (dirty, unreadable, or not the text the server used) or
 * no current text (deleted or unreadable now) counts as changed: there is no
 * known-good text to position the edits on.
 */
export function changedKeys(
  snapshot: ReadonlyMap<string, string>,
  current: ReadonlyMap<string, string | undefined>,
): Set<string> {
  const changed = new Set<string>();
  for (const [key, text] of current) {
    const before = snapshot.get(key);
    if (before === undefined || text === undefined) {
      changed.add(key);
    } else if (text !== before && normalizeEol(text) !== normalizeEol(before)) {
      // Raw equality first: the common unchanged case skips both copies.
      changed.add(key);
    }
  }
  return changed;
}

/** [text] without a leading UTF-8 byte order mark (U+FEFF). */
function withoutBom(text: string): string {
  return text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
}

/** Server `fileTexts` (file URI -> text) re-keyed by canonical file key. */
export function textsByKey(fileTexts: Readonly<Record<string, string>> | undefined): Map<string, string> {
  const byKey = new Map<string, string>();
  for (const [uri, text] of Object.entries(fileTexts ?? {})) byKey.set(uriKey(uri), text);
  return byKey;
}

/**
 * True when [text] may serve as the snapshot of a file whose edits the
 * server positioned against [serverText].
 *
 * Why: the snapshot is read only after a collect batch returns, so a save
 * or checkout landing while the server was still collecting was already in
 * it and passed every later comparison; the edits, computed from the older
 * text, were then applied to the newer one. A mismatch leaves the file out
 * of the snapshot, so its fixes are skipped as changed.
 *
 * The server sends the text itself (not a hash): an exact comparison cannot
 * collide, and the extension keeps no second copy of a server-side hash
 * function that could drift. Line-break style is ignored (see
 * {@link normalizeEol}) and so is a leading BOM, which neither side's
 * positions count. No text (a server from before `fileTexts`, or a file
 * the server did not edit) keeps the snapshot, as before.
 */
export function snapshotMatchesServerText(text: string, serverText: string | undefined): boolean {
  if (serverText === undefined || text === serverText) return true;
  return normalizeEol(withoutBom(text)) === normalizeEol(withoutBom(serverText));
}

/** The parts of a `TextDocument` URI the file match needs. */
export interface DocumentUriLike {
  readonly scheme: string;
  readonly fsPath: string;
}

/**
 * True when an open document [doc] is the file at [fsPath] on disk.
 *
 * The scheme must be `file`: a git diff side (`git:`), an untitled buffer
 * or a virtual document can share the fsPath of the real file, and taking
 * its text (or its dirty flag) for the file's made the snapshot and the
 * pre-apply check compare the wrong content.
 */
export function isSameFileDocument(doc: DocumentUriLike, fsPath: string): boolean {
  return doc.scheme === 'file' && doc.fsPath === fsPath;
}
