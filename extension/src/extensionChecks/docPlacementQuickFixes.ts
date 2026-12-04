/**
 * Quick fixes for the doc-placement finding: move the file to the open-issues
 * directory, or exclude its folder from the check.
 */
import * as path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { DIAGNOSTIC_CODE } from './docPlacementDiagnostic';
import { EXCLUDE_FOLDER_COMMAND, createExcludeFolderAction, excludeFolderCommand } from './docPlacementExclusions';
import { DEFAULT_OPEN_ISSUES_DIR, SETTING, getText } from './docPlacementSettings';

const execFileAsync = promisify(execFile);

/** Command id for the "move to open-issues directory" quick fix. */
const MOVE_COMMAND = 'saropaLints.docPlacement.moveToOpenIssues';

/**
 * Quick fixes offered on this check's own diagnostics (scoped via `code`,
 * not `source` — `source: 'Saropa Lints'` is shared by every check in this
 * extension, so filtering on it alone would also surface these fixes for
 * unrelated diagnostics). The move delegates to `MOVE_COMMAND` rather than
 * editing text, since moving a file is a workspace-fs operation.
 */
export class DocPlacementCodeActionProvider implements vscode.CodeActionProvider {
  provideCodeActions(
    document: vscode.TextDocument,
    _range: vscode.Range,
    context: vscode.CodeActionContext,
  ): vscode.CodeAction[] {
    const diags = context.diagnostics.filter((d) => d.code === DIAGNOSTIC_CODE);
    if (diags.length === 0) return [];

    const openIssuesDir = getText(document.uri, SETTING.openIssuesDir, DEFAULT_OPEN_ISSUES_DIR);
    const title = l10n('docPlacement.quickFix.title', { openIssuesDir });
    const action = new vscode.CodeAction(title, vscode.CodeActionKind.QuickFix);
    action.diagnostics = diags;
    action.isPreferred = true;
    action.command = { command: MOVE_COMMAND, title, arguments: [document.uri, openIssuesDir] };
    // Second choice for files that belong where they are; never the preferred fix.
    const exclude = createExcludeFolderAction(document.uri, diags);
    return exclude ? [action, exclude] : [action];
  }
}

/**
 * Moves the given document to `openIssuesDir` (relative to its workspace
 * folder), preferring `git mv` so the rename is tracked in history; falls
 * back to a plain filesystem rename when `git mv` fails (not a git repo,
 * file not yet tracked, git not on PATH). Refuses to overwrite an existing
 * file at the destination.
 */
async function moveToOpenIssuesCommand(uri: vscode.Uri, openIssuesDir: string): Promise<void> {
  const folder = vscode.workspace.getWorkspaceFolder(uri);
  if (!folder) {
    void vscode.window.showErrorMessage(l10n('docPlacement.error.noWorkspaceFolder'));
    return;
  }

  const targetPath = path.join(folder.uri.fsPath, openIssuesDir, path.basename(uri.fsPath));
  const targetUri = vscode.Uri.file(targetPath);
  try {
    await vscode.workspace.fs.stat(targetUri);
    void vscode.window.showErrorMessage(l10n('docPlacement.error.targetExists', { targetPath }));
    return;
  } catch {
    // stat throwing means nothing exists at the destination yet — proceed.
  }

  try {
    await execFileAsync('git', ['mv', uri.fsPath, targetPath], { cwd: folder.uri.fsPath });
  } catch {
    // Not a git repo, file untracked, or git unavailable — fall back to a plain rename.
    await vscode.workspace.fs.rename(uri, targetUri);
  }

  await vscode.window.showTextDocument(targetUri);
}

/** Registers the code-action provider and the commands behind both quick fixes. */
export function registerDocPlacementQuickFixes(context: vscode.ExtensionContext): void {
  context.subscriptions.push(
    vscode.languages.registerCodeActionsProvider(
      { language: 'markdown' },
      new DocPlacementCodeActionProvider(),
      { providedCodeActionKinds: [vscode.CodeActionKind.QuickFix] },
    ),
    vscode.commands.registerCommand(MOVE_COMMAND, moveToOpenIssuesCommand),
    vscode.commands.registerCommand(EXCLUDE_FOLDER_COMMAND, excludeFolderCommand),
  );
}
