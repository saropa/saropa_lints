/**
 * User-configured folder exclusions for the doc-placement check: the
 * `saropaLints.docPlacement.excludeFolders` setting, its matcher, and the
 * command behind the "exclude this folder" quick fix.
 */
import * as path from 'node:path';
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { globToRegExp } from './docPlacementGlob';
import { CONFIG_SECTION, SETTING, getArchiveGlob, sanitizeEntries } from './docPlacementSettings';

/** Command id for the "exclude this folder" quick fix. */
export const EXCLUDE_FOLDER_COMMAND = 'saropaLints.docPlacement.excludeFolder';

const EXCLUDE_KEY = SETTING.excludeFolders;

/** Forward slashes, no leading `./`, no trailing `/` or `/**` — all three spellings mean "this folder". */
function normalizeEntry(entry: string): string {
  return entry.trim().replaceAll('\\', '/').replace(/^\.\//, '').replace(/(\/\*\*)?\/*$/, '');
}

/** Every folder prefix of a forward-slash file path (`a/b/c.md` gives `a`, `a/b`). */
function ancestorFolders(filePath: string): string[] {
  const parts = filePath.split('/');
  return parts.slice(0, -1).map((_, i) => parts.slice(0, i + 1).join('/'));
}

/** Workspace-relative path with forward slashes, or `undefined` outside any workspace folder. */
function workspaceRelative(uri: vscode.Uri): string | undefined {
  const folder = vscode.workspace.getWorkspaceFolder(uri);
  if (!folder) return undefined;
  return path.relative(folder.uri.fsPath, uri.fsPath).replaceAll('\\', '/');
}

/** Leading `/` or drive letter; anything else is read as workspace-relative. */
const ABSOLUTE_ENTRY = /^(\/|[A-Za-z]:(\/|$))/;

/** The two spellings of one file's location. */
export interface DocLocation {
  fsPath: string;
  relativePath: string | undefined;
}

/**
 * True when the file sits anywhere under one of `entries`. An entry is a
 * folder path or a glob over folder paths. Relative entries are tested only
 * against folders inside the workspace, so `*` or `**\/src` cannot be
 * satisfied by a directory above it. Matching whole ancestor folders keeps
 * `plans/old` from also excluding `plans/older`.
 */
export function isInExcludedFolder(
  location: DocLocation,
  entries: readonly string[],
  ignoreCase: boolean = process.platform === 'win32',
): boolean {
  const absolute = ancestorFolders(location.fsPath.replaceAll('\\', '/'));
  const relative = location.relativePath === undefined ? [] : ancestorFolders(location.relativePath);
  return entries.map(normalizeEntry).some((entry) => {
    // An entry such as "/" normalizes to nothing and must not exclude anything.
    if (!entry) return false;
    // Windows paths differ only in case between VS Code (`c:`) and what users paste (`C:`).
    const pattern = new RegExp(globToRegExp(entry).source, ignoreCase ? 'i' : '');
    return (ABSOLUTE_ENTRY.test(entry) ? absolute : relative).some((folder) => pattern.test(folder));
  });
}

/**
 * Entries from every settings scope, combined. VS Code would otherwise let a
 * folder-level array replace the user and workspace arrays, so adding one
 * folder exclusion would silently drop the inherited ones.
 */
function readExclusions(uri: vscode.Uri): string[] {
  const found = vscode.workspace.getConfiguration(CONFIG_SECTION, uri).inspect<unknown>(EXCLUDE_KEY);
  return [found?.globalValue, found?.workspaceValue, found?.workspaceFolderValue].flatMap(sanitizeEntries);
}

/** Applies the setting to one document. */
export function isDocumentExcluded(uri: vscode.Uri): boolean {
  return isInExcludedFolder({ fsPath: uri.fsPath, relativePath: workspaceRelative(uri) }, readExclusions(uri));
}

/**
 * Folder pattern at the top of the archive glob: the segments before the first
 * bare `*` or `**` (`**\/plans/history/**\/*.md` gives `plans/history`,
 * `**\/history*\/**\/*.md` gives `history*`).
 */
function archiveRootPattern(glob: string): string {
  const segments = glob.replaceAll('\\', '/').replace(/^(\*\*\/)+/, '').split('/').slice(0, -1);
  const end = segments.findIndex((segment) => segment === '*' || segment.includes('**'));
  return segments.slice(0, end < 0 ? segments.length : end).join('/');
}

/** True when the file sits directly in an archive root, so excluding its parent would cover that whole archive. */
function isDirectlyInArchiveRoot(uri: vscode.Uri): boolean {
  const root = archiveRootPattern(getArchiveGlob(uri));
  if (!root) return false;
  const parent = path.posix.dirname(uri.fsPath.replaceAll('\\', '/'));
  const anchored = ABSOLUTE_ENTRY.test(root) ? root : `**/${root}`;
  return new RegExp(globToRegExp(anchored).source, 'i').test(parent);
}

/**
 * The folder the quick fix would exclude: the file's own parent, relative to
 * the workspace. `undefined` for files outside the workspace, in its root, or
 * in the archive root, where excluding the parent would switch the check off
 * for everything it exists to watch.
 */
export function excludableFolder(uri: vscode.Uri): string | undefined {
  const relative = workspaceRelative(uri);
  if (relative === undefined || isDirectlyInArchiveRoot(uri)) return undefined;
  const parent = path.posix.dirname(relative);
  return parent === '.' ? undefined : parent;
}

/** Builds the quick fix, or `undefined` when there is no safe folder to offer. */
export function createExcludeFolderAction(
  uri: vscode.Uri,
  diagnostics: vscode.Diagnostic[],
): vscode.CodeAction | undefined {
  const folder = excludableFolder(uri);
  if (!folder) return undefined;
  const title = l10n('docPlacement.quickFix.excludeFolder', { folder });
  const action = new vscode.CodeAction(title, vscode.CodeActionKind.QuickFix);
  action.diagnostics = diagnostics;
  action.command = { command: EXCLUDE_FOLDER_COMMAND, title, arguments: [uri] };
  return action;
}

/**
 * Where the quick fix writes, and the entries already stored there. In a
 * multi-root workspace that is the folder's own settings. In a single-folder
 * window `.vscode/settings.json` is reported as the *workspace* value, so
 * reading the folder value alone would overwrite the existing entries.
 * User settings are never copied into either.
 */
function writeTarget(config: vscode.WorkspaceConfiguration): { target: vscode.ConfigurationTarget; entries: string[] } {
  const found = config.inspect<unknown>(EXCLUDE_KEY);
  if (vscode.workspace.workspaceFile) {
    return { target: vscode.ConfigurationTarget.WorkspaceFolder, entries: sanitizeEntries(found?.workspaceFolderValue) };
  }
  return {
    target: vscode.ConfigurationTarget.Workspace,
    entries: sanitizeEntries(found?.workspaceValue ?? found?.workspaceFolderValue),
  };
}

/**
 * Appends the file's folder to the project-level setting. Diagnostics refresh
 * through the check's configuration listener, so nothing is cleared here.
 */
export async function excludeFolderCommand(uri: vscode.Uri): Promise<void> {
  const folder = excludableFolder(uri);
  if (!folder) {
    void vscode.window.showErrorMessage(l10n('docPlacement.error.noExcludableFolder'));
    return;
  }
  const config = vscode.workspace.getConfiguration(CONFIG_SECTION, uri);
  const { target, entries } = writeTarget(config);
  try {
    await config.update(EXCLUDE_KEY, [...new Set([...entries, folder])], target);
  } catch (err) {
    // Typically an unparsable or read-only settings.json — say so instead of failing silently.
    void vscode.window.showErrorMessage(l10n('docPlacement.error.excludeFailed', { error: String(err) }));
    return;
  }
  void vscode.window.showInformationMessage(l10n('docPlacement.info.folderExcluded', { folder }));
}
