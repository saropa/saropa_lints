/**
 * Text snapshots of the files a Fix All run will edit.
 *
 * The server positions every edit against the file text it read while
 * collecting. Collection takes seconds to minutes, and the Refactor Preview
 * waits for the user, so a file can change in between (typing in an open
 * editor, a save, git checkout). Comparing the text right before applying
 * with the snapshot catches that, and the same snapshot tells afterwards
 * which files the apply really changed. A snapshot is only kept when it
 * matches the text the server used (sent with each batch), so a change made
 * while the server was still collecting is caught too.
 */

import * as vscode from 'vscode';
import { uriKey } from './bulkFixModel';
import { toVsUri } from './bulkFixPreview';
import type { SnapshotStore } from './bulkFixSnapshotStore';
import { isSameFileDocument } from './bulkFixTextCompare';

/** The open editor document that IS the file at [vsUri] (file scheme only). */
function openFileDocument(vsUri: vscode.Uri): vscode.TextDocument | undefined {
  // Scheme-checked: a `git:` diff side or untitled buffer sharing the fsPath
  // is not the file, and its text or dirty flag must not stand in for it.
  return vscode.workspace.textDocuments.find((d) => isSameFileDocument(d.uri, vsUri.fsPath));
}

/**
 * Current text of [uri]: the open editor buffer when there is one (that is
 * what `applyEdit` edits), else the file on disk. Undefined when unreadable.
 * TextDecoder drops a UTF-8 BOM, matching the server, which reads through a
 * BOM-stripping decoder too.
 */
export async function currentText(uri: string): Promise<string | undefined> {
  const vsUri = toVsUri(uri);
  const open = openFileDocument(vsUri);
  if (open) return open.getText();
  try {
    return new TextDecoder('utf-8').decode(await vscode.workspace.fs.readFile(vsUri));
  } catch {
    return undefined;
  }
}

/**
 * Snapshots every URI in [uris] into [store]. [serverTexts] (canonical key
 * -> the text the server positioned the edits on) refuses any file whose
 * current text differs. A refused file stays refused for the whole run (see
 * {@link SnapshotStore}), so its fixes are skipped as changed, not misplaced.
 */
export async function addSnapshots(
  store: SnapshotStore,
  uris: Iterable<string>,
  serverTexts?: ReadonlyMap<string, string>,
): Promise<void> {
  for (const uri of uris) {
    const key = uriKey(uri);
    if (store.isRejected(key)) continue;
    // Already snapshotted by an earlier batch: only check that this batch's
    // edits were positioned on the same text.
    if (store.texts.has(key)) {
      store.recheck(key, serverTexts?.get(key));
      continue;
    }
    // A buffer already dirty is not the saved text the server used; refuse
    // it so it counts as changed and its fixes are skipped, not misplaced.
    if (openFileDocument(toVsUri(uri))?.isDirty) {
      store.reject(key);
      continue;
    }
    // Unreadable now (undefined), or changed between the server's read and
    // this one (a save or checkout during collection): refused by admit.
    store.admit(key, await currentText(uri), serverTexts?.get(key));
  }
}

/** Current text (canonical key -> text) of every URI in [uris], read the same way. */
export async function readCurrent(uris: Iterable<string>): Promise<Map<string, string | undefined>> {
  const current = new Map<string, string | undefined>();
  for (const uri of uris) {
    const key = uriKey(uri);
    if (!current.has(key)) current.set(key, await currentText(uri));
  }
  return current;
}
