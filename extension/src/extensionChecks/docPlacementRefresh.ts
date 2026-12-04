/**
 * Keeps doc-placement findings current when files change on disk: a verdict
 * depends on the document itself and on every tracker path it consulted,
 * whether or not that path existed. A change to one of them, or to a folder
 * above it, triggers a recheck. This covers edits, creations, deletions and
 * moves, inside or outside the editor.
 */
import * as vscode from 'vscode';

/** Coalesces bursts such as a branch switch into one pass. */
export const REFRESH_DELAY_MS = 200;

export interface RefreshHooks {
  /** Documents that are open or flagged, and the paths their verdicts consulted. */
  watched(): vscode.Uri[];
  /** Rechecks those documents; findings of files that are gone are dropped. */
  revalidate(): void;
}

/** Forward slashes and, on Windows, one case, so two spellings of a path compare equal. */
function comparablePath(uri: vscode.Uri): string {
  const normalized = uri.fsPath.replaceAll('\\', '/').replace(/\/+$/, '');
  return process.platform === 'win32' ? normalized.toLowerCase() : normalized;
}

/** True when `candidate` is `ancestor` or lies inside it. */
function isAtOrUnder(candidate: vscode.Uri, ancestor: vscode.Uri): boolean {
  if (candidate.scheme !== ancestor.scheme) return false;
  const base = comparablePath(ancestor);
  const target = comparablePath(candidate);
  return target === base || target.startsWith(`${base}/`);
}

/** Subscribes to file events across the workspace. Folders report only themselves, hence the containment test. */
export function registerTrackerRefresh(context: vscode.ExtensionContext, hooks: RefreshHooks): void {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const changed = (uri: vscode.Uri): void => {
    if (!hooks.watched().some((known) => isAtOrUnder(known, uri))) return;
    clearTimeout(timer);
    timer = setTimeout(() => hooks.revalidate(), REFRESH_DELAY_MS);
  };
  const watcher = vscode.workspace.createFileSystemWatcher('**/*');
  context.subscriptions.push(
    watcher,
    watcher.onDidCreate(changed),
    watcher.onDidChange(changed),
    watcher.onDidDelete(changed),
    { dispose: () => clearTimeout(timer) },
  );
}
