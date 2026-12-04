/**
 * Quick fixes for config-audit findings.
 *
 * A fix is the CLI's own text edits, applied only while the document is
 * exactly the text the CLI scanned (fingerprint match), only while the
 * latest run still reports that exact finding, and only while every
 * file the fix declares in `dependsOn` is unchanged too. The check runs twice:
 * when the lightbulb is built, and again when the fix is chosen, because the
 * user can type between the two. A document that changed since the run gets
 * a "re-run the audit" action instead, never an edit at a guessed position.
 */
import * as fs from 'node:fs';
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import type { ConfigAuditFinding } from './configAuditContract';
import { fixTitle } from './configAuditMessages';
import { CONFIG_AUDIT_SOURCE, type ConfigAuditStore } from './configAuditStore';
import { canApplyFix, currentFinding, fingerprintText, firstChangedDependency, stripBom, validateEdits } from './configAuditText';

/** Internal command applying one finding's fix (code-registered only). */
export const APPLY_FIX_COMMAND = 'saropaLints.configAudit.applyFix';
/** Public command that runs the audit (contributed in package.json). */
export const RUN_COMMAND = 'saropaLints.runConfigAudit';

/** Offers per-finding fixes, or a re-run when the document moved on. */
export class ConfigAuditCodeActionProvider implements vscode.CodeActionProvider {
  /** Fingerprint per document version: lightbulb requests fire on every cursor move. */
  private readonly freshness = new Map<string, { version: number; fresh: boolean }>();

  constructor(private readonly store: ConfigAuditStore) {}

  provideCodeActions(
    document: vscode.TextDocument,
    _range: vscode.Range | vscode.Selection,
    context: vscode.CodeActionContext,
  ): vscode.CodeAction[] {
    const ours = context.diagnostics.filter((d) => d.source === CONFIG_AUDIT_SOURCE);
    if (ours.length === 0 || !this.store.entryFor(document.uri)) return [];
    if (!this.isFresh(document)) return [rerunAction(ours, document.uri)];
    const actions: vscode.CodeAction[] = [];
    for (const diagnostic of ours) {
      const finding = this.store.specFor(document.uri, diagnostic)?.finding;
      // Validated here too so a malformed fix never shows a dead lightbulb.
      if (!finding?.fix || !validateEdits(document.getText().length, finding.fix.edits)) continue;
      actions.push(fixAction(document.uri, finding, diagnostic));
    }
    return actions;
  }

  /** Whether [document] still matches the scanned text (cached per version). */
  private isFresh(document: vscode.TextDocument): boolean {
    const key = document.uri.toString();
    const cached = this.freshness.get(key);
    if (cached && cached.version === document.version) return cached.fresh;
    const entry = this.store.entryFor(document.uri);
    const fresh = !!entry && entry.positionsMatch && fingerprintText(document.getText()) === entry.fingerprint;
    this.freshness.set(key, { version: document.version, fresh });
    return fresh;
  }

  /** Forgets cached freshness after a run replaced the fingerprints. */
  reset(): void {
    this.freshness.clear();
  }
}

/** The quick fix for one finding. */
function fixAction(uri: vscode.Uri, finding: ConfigAuditFinding, diagnostic: vscode.Diagnostic): vscode.CodeAction {
  const action = new vscode.CodeAction(fixTitle(finding) ?? '', vscode.CodeActionKind.QuickFix);
  action.diagnostics = [diagnostic];
  action.isPreferred = true;
  action.command = { command: APPLY_FIX_COMMAND, title: action.title, arguments: [uri, finding] };
  return action;
}

/**
 * Offered instead of fixes when the document changed since the run. The
 * document's URI goes with the command so the re-run audits this file's
 * project, never the folder another editor or a folder pick would choose.
 */
function rerunAction(diagnostics: vscode.Diagnostic[], uri: vscode.Uri): vscode.CodeAction {
  const title = l10n('configAudit.quickFix.rerun');
  const action = new vscode.CodeAction(title, vscode.CodeActionKind.QuickFix);
  action.diagnostics = diagnostics;
  action.command = { command: RUN_COMMAND, title, arguments: [uri] };
  return action;
}

/**
 * Applies [requested]'s fix after re-checking the stale guard against the
 * document as it is now. Every branch ends in a visible message.
 */
export async function applyConfigAuditFix(
  store: ConfigAuditStore,
  uri: vscode.Uri,
  requested: ConfigAuditFinding,
): Promise<void> {
  const document = await vscode.workspace.openTextDocument(uri);
  // The entry of the root whose findings this file shows; with nested
  // roots, an outer root's hidden copy of the file is never used.
  const entry = store.entryFor(uri);
  // The fix must still be one the latest run reported for this file; the
  // store's own copy is used from here on, never the action's argument.
  const finding = entry ? currentFinding(entry.specs.map((s) => s.finding), requested) : undefined;
  const edits = finding?.fix?.edits ?? [];
  if (!entry || !finding || edits.length === 0 || !canApplyFix(document.getText(), entry, edits)) {
    await offerRerun(l10n('configAudit.notify.fixStale'), uri);
    return;
  }
  // The fix may also rest on another file (settings.json for a launch.json
  // removal); refuse when that file changed since the run, too. Its path is
  // relative to the root that reported the finding, and its fingerprint is
  // that root's: another folder's settings.json must never vouch for it.
  const changed = firstChangedDependency(
    finding.fix?.dependsOn ?? [],
    (rel) => store.dependencyFingerprint(entry.root, rel),
    (rel) => currentText(store.uriFor(entry.root, rel)),
  );
  if (changed !== undefined) {
    await offerRerun(l10n('configAudit.notify.fixDependencyStale', { file: changed }), uri);
    return;
  }
  const edit = new vscode.WorkspaceEdit();
  for (const e of edits) {
    edit.replace(uri, new vscode.Range(document.positionAt(e.offset), document.positionAt(e.offset + e.length)), e.newText);
  }
  if (!(await vscode.workspace.applyEdit(edit))) {
    void vscode.window.showErrorMessage(l10n('configAudit.notify.fixFailed'));
    return;
  }
  // The entry captured above: if a run of this root published while the
  // edit was applied, the store keeps the newer run's diagnostics as they are.
  store.removeFinding(entry, finding, document.getText());
  vscode.window.setStatusBarMessage(l10n('configAudit.notify.fixApplied'), 5000);
}

/**
 * Warning with a "Run Config Audit" button; used whenever a fix is refused
 * as stale. The re-run targets [uri]'s project (see {@link rerunAction}).
 */
async function offerRerun(message: string, uri: vscode.Uri): Promise<void> {
  const rerun = l10n('configAudit.action.rerun');
  if ((await vscode.window.showWarningMessage(message, rerun)) === rerun) {
    await vscode.commands.executeCommand(RUN_COMMAND, uri);
  }
}

/**
 * Text of [uri] as it will be saved: the open editor buffer when there is
 * one (unsaved edits included), else the disk text with the BOM stripped;
 * undefined when neither can be read.
 */
function currentText(uri: vscode.Uri): string | undefined {
  const open = vscode.workspace.textDocuments.find((d) => d.uri.toString() === uri.toString());
  if (open) return open.getText();
  try {
    return stripBom(fs.readFileSync(uri.fsPath, 'utf8'));
  } catch {
    // Deleted or locked: unknown, which the caller treats as changed.
    return undefined;
  }
}
