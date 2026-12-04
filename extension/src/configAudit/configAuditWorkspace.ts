/**
 * VS Code workspace adapter for the multi-root config audit: which project a
 * manual run audits (with a folder pick when nothing points at one), the
 * folder name shown in outcome messages, and dropping results when a
 * workspace folder is removed. The rules live in pure modules
 * ({@link chooseAuditRoot}, `configAuditPaths.ts`); this file only gathers
 * VS Code facts and shows the prompts.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { findProjectRootIn } from '../projectRoot';
import { discoverBatchRoots, HAS_PROJECT_CONTEXT, type BatchRoots } from './configAuditBatchCore';
import { chooseAuditRoot, type AuditRootLookup } from './configAuditDecisions';
import { folderLabel, isRootOpen, type NamedFolder } from './configAuditPaths';
import type { ConfigAuditScheduler } from './configAuditScheduler';
import type { ConfigAuditStore } from './configAuditStore';

/** How long the "no folder chosen" status-bar note stays visible. */
const NOTE_MS = 5000;

/** Open workspace folders as plain name/path pairs. */
export function namedFolders(): NamedFolder[] {
  return (vscode.workspace.workspaceFolders ?? []).map((f) => ({ name: f.name, fsPath: f.uri.fsPath }));
}

/** Open workspace folder paths, in workspace order. */
function folderPaths(): string[] {
  return namedFolders().map((f) => f.fsPath);
}

/**
 * Projects of the open folders for "Re-check all folders" (and whether the
 * sidebar offers it), by the shared {@link discoverBatchRoots} rule.
 */
export function workspaceProjects(): BatchRoots {
  return discoverBatchRoots(folderPaths(), findProjectRootIn);
}

/**
 * Sets {@link HAS_PROJECT_CONTEXT} from every open folder. Bug fix: "Re-check
 * all folders" was enabled by `saropaLints.isDartProject`, which looks at the
 * first folder only, so a workspace whose first folder held no Dart project
 * could not run it although later folders did.
 */
export function updateProjectsContext(): void {
  void vscode.commands.executeCommand('setContext', HAS_PROJECT_CONTEXT, workspaceProjects().roots.length > 0);
}

/** True while an open workspace folder contains [root] ({@link isRootOpen}). */
export function isOpenRoot(root: string): boolean {
  return isRootOpen(root, folderPaths());
}

/** The live workspace behind {@link chooseAuditRoot}; [store] supplies the roots with results. */
function lookupFor(store: ConfigAuditStore): AuditRootLookup {
  return {
    folders: folderPaths,
    // A root whose results are shown counts even if its pubspec.yaml was
    // renamed or deleted since, so its files still re-audit the same root.
    isProject: (dir) => fs.existsSync(path.join(dir, 'pubspec.yaml')) || store.hasResultsFor(dir),
    projectRootIn: findProjectRootIn,
  };
}

/**
 * Project root for a manual run about [resource] (the clicked file, else
 * the active editor's). When that does not settle it, the user picks the
 * folder; undefined (after a visible note) when there is no project or the
 * pick was dismissed.
 */
export async function resolveAuditRoot(resource: unknown, store: ConfigAuditStore): Promise<string | undefined> {
  // Menus and the re-run actions pass a URI; the palette and sidebar pass nothing.
  const uri = resource instanceof vscode.Uri ? resource : vscode.window.activeTextEditor?.document.uri;
  // Non-file URIs (untitled, virtual) have no project to resolve.
  const choice = chooseAuditRoot(uri?.scheme === 'file' ? uri.fsPath : undefined, lookupFor(store));
  if (choice.kind === 'root') return choice.root;
  if (choice.kind === 'none') {
    void vscode.window.showErrorMessage(l10n('configAudit.error.noWorkspace'));
    return undefined;
  }
  const root = await pickRoot(choice.roots, choice.outside);
  // Dismissing the pick is a choice too; say that nothing ran.
  if (!root) vscode.window.setStatusBarMessage(l10n('configAudit.notify.notRunNoFolder'), NOTE_MS);
  return root;
}

/**
 * Quick pick of [roots] by label, full path as the detail. When the pick is
 * asked because [outside] is in no project, the placeholder says so: none of
 * the offered runs checks that file.
 */
async function pickRoot(roots: readonly string[], outside: string | undefined): Promise<string | undefined> {
  const folders = namedFolders();
  const items = roots.map((root) => ({ label: folderLabel(root, folders), description: root, root }));
  const placeHolder = outside === undefined
    ? l10n('configAudit.pick.placeholder')
    : l10n('configAudit.pick.outsideProject', { file: path.basename(outside) });
  const picked = await vscode.window.showQuickPick(items, { placeHolder });
  return picked?.root;
}

/**
 * Folder name for [root]'s outcome messages; undefined in a single-folder
 * workspace, where naming the only folder adds nothing.
 */
export function messageFolderFor(root: string): string | undefined {
  const folders = namedFolders();
  return folders.length > 1 ? folderLabel(root, folders) : undefined;
}

/** What a folder removal left for the controller to tell or re-run. */
export interface FolderRemoval {
  /** Roots whose waiting manual run was dropped; each needs a visible note. */
  readonly droppedManual: readonly string[];
  /** Roots cleared only because a root inside them went, still in the workspace. */
  readonly requeue: readonly string[];
}

/**
 * Workspace folders were removed: drop the results and waiting runs of
 * every root no open folder contains any more. A root inside a folder that
 * is still open stays, whichever folder it was opened through.
 */
export function onFoldersRemoved(store: ConfigAuditStore, scheduler: ConfigAuditScheduler): FolderRemoval {
  const gone = (root: string): boolean => !isOpenRoot(root);
  const droppedManual = scheduler.cancelWhere(gone);
  const cleared = store.roots().filter(gone).flatMap((root) => store.clearRoot(root));
  // A folder containing a root contains every root nested in it, so a root
  // that goes takes only roots that go too; this stays empty unless that
  // rule changes, and then a cleared outer root is re-run, never left blank.
  return { droppedManual, requeue: cleared.filter(isOpenRoot) };
}
