/**
 * Extension-native check: flags a markdown file whose path matches the
 * configured "archive/history" glob but whose own content still reads as
 * open, unresolved work (an open `Status:`/`Severity:` field, or an
 * unaddressed action-items heading) with no closing signal overriding it.
 *
 * Mirror image of `bugArchivalCheck.ts` (which flags a *closed* report left
 * in `bugs/` instead of being archived). See
 * `bugs/proposal_infra_doc_history_vs_bugs_placement.md` for the design and
 * `bugs/ISSUE_REPORT_GUIDE.md`'s "Rule Sources" section for why this lives
 * here rather than as a Dart AST rule: detecting it needs full markdown
 * content plus which directory the file landed in, neither of which the
 * Dart analyzer ever sees.
 *
 * This module wires the events. The verdict is in `docPlacementDiagnostic.ts`
 * and the other `docPlacement*` modules cover settings, exclusions, quick
 * fixes, globs, fences, finish-report trackers and file-event refresh.
 */
import * as fs from 'node:fs';
import * as vscode from 'vscode';
import { computeDocPlacementDiagnostic, statesClosed } from './docPlacementDiagnostic';
import { isDocumentExcluded } from './docPlacementExclusions';
import { matchesArchiveGlob } from './docPlacementGlob';
import { registerDocPlacementQuickFixes } from './docPlacementQuickFixes';
import { registerTrackerRefresh } from './docPlacementRefresh';
import {
  CONFIG_SECTION,
  DEFAULT_CLOSED_SIGNALS,
  DEFAULT_OPEN_ISSUES_DIR,
  DEFAULT_OPEN_SIGNALS,
  SETTING,
  getArchiveGlob,
  getPatterns,
  getSetting,
  getText,
} from './docPlacementSettings';
import { DISK, createTrackerLookup, type TrackerFiles } from './docPlacementTrackers';

let _collection: vscode.DiagnosticCollection | undefined;

/** Every path a verdict looked at since the last full recheck, found or not. */
const _consulted = new Set<string>();

/** The disk, remembering what was asked for so that later changes there are noticed. */
const RECORDING_DISK: TrackerFiles = {
  isFile: (fsPath) => {
    _consulted.add(fsPath);
    return DISK.isFile(fsPath);
  },
  read: DISK.read,
};

/** What the verdict needs from a document, whether it is open or only on disk. */
type DocumentSource = Pick<vscode.TextDocument, 'uri' | 'getText'>;

/** Gathers this document's settings and runs the verdict on its text. */
function diagnose(doc: DocumentSource, archiveGlob: string): vscode.Diagnostic | null {
  const openIssuesDir = getText(doc.uri, SETTING.openIssuesDir, DEFAULT_OPEN_ISSUES_DIR);
  const rootPath = vscode.workspace.getWorkspaceFolder(doc.uri)?.uri.fsPath;
  const closedSignals = getPatterns(doc.uri, SETTING.closedSignals, DEFAULT_CLOSED_SIGNALS);
  const scope = {
    docPath: doc.uri.fsPath,
    rootPath,
    openIssuesDir,
    archiveGlob,
    // A tracker is closed by the same signals, in the same places, as any other document.
    isClosed: (text: string) => statesClosed(text, closedSignals),
  };
  const isTracker = createTrackerLookup(scope, RECORDING_DISK);
  return computeDocPlacementDiagnostic(doc.getText(), {
    openSignals: getPatterns(doc.uri, SETTING.openSignals, DEFAULT_OPEN_SIGNALS),
    closedSignals,
    openIssuesDir,
    isTracker,
  });
}

/** Publishes or clears the finding of one markdown document. */
function publish(doc: DocumentSource): void {
  const archiveGlob = getArchiveGlob(doc.uri);
  // Disabled outright, excluded by folder, or simply not filed in the archive.
  const applies =
    getSetting(doc.uri, SETTING.enabled) !== false &&
    !isDocumentExcluded(doc.uri) &&
    matchesArchiveGlob(doc.uri.fsPath, archiveGlob);
  const diag = applies ? diagnose(doc, archiveGlob) : null;
  _collection?.set(doc.uri, diag ? [diag] : []);
}

/** Schemes of the user's own documents. Others (diff sides, previews, review panes) are copies. */
const OWN_SCHEMES = ['file', 'untitled'];

/** Flagged files that vanished, kept so that their reappearance is noticed and rechecked. */
const _dropped = new Map<string, vscode.Uri>();

/** Markdown the user is working on. */
function isCheckable(doc: vscode.TextDocument): boolean {
  return doc.languageId === 'markdown' && OWN_SCHEMES.includes(doc.uri.scheme);
}

/** Removes the finding of a file that cannot be read now, remembering it if it had one. */
function drop(uri: vscode.Uri): void {
  if (_collection?.get(uri)?.length) _dropped.set(uri.toString(), uri);
  _collection?.delete(uri);
}

/** Event entry point for an open document. */
function validateDocument(doc: vscode.TextDocument): void {
  if (isCheckable(doc)) publish(doc);
}

/** Rechecks a flagged or dropped document that is not open, from disk; one that cannot be read loses its finding. */
function revalidateClosed(uri: vscode.Uri): void {
  let text: string;
  try {
    if (uri.scheme !== 'file') throw new Error('not on disk');
    text = fs.readFileSync(uri.fsPath, 'utf8').replace(/^\uFEFF/, '');
  } catch {
    // A finding that cannot be re-derived must not outlive the state that produced it.
    drop(uri);
    return;
  }
  _dropped.delete(uri.toString());
  publish({ uri, getText: () => text });
}

/** Every document that currently carries a finding. */
function flaggedUris(): vscode.Uri[] {
  const uris: vscode.Uri[] = [];
  _collection?.forEach((uri, diagnostics) => {
    if (diagnostics.length > 0) uris.push(uri);
  });
  return uris;
}

/**
 * Rechecks every open document and every flagged one that has been closed. VS
 * Code can keep a moved or deleted file in `textDocuments`; rechecking its
 * buffer would republish a finding on a path that no longer exists, so those
 * are cleared instead.
 */
function revalidateDocuments(): void {
  const open = new Set<string>();
  // Taken first: rechecking the open documents changes what is flagged.
  const flagged = [...flaggedUris(), ..._dropped.values()];
  // Rebuilt by the verdicts below, so paths no document mentions any more are dropped.
  _consulted.clear();
  for (const doc of vscode.workspace.textDocuments) {
    if (!isCheckable(doc)) continue;
    open.add(doc.uri.toString());
    if (doc.uri.scheme === 'file' && !fs.existsSync(doc.uri.fsPath)) drop(doc.uri);
    else {
      _dropped.delete(doc.uri.toString());
      publish(doc);
    }
  }
  flagged.filter((uri) => !open.has(uri.toString())).forEach(revalidateClosed);
}

/** Open markdown documents, flagged and dropped documents, and consulted paths: changes to these matter. */
function watchedUris(): vscode.Uri[] {
  const open = vscode.workspace.textDocuments.filter(isCheckable);
  return [...open.map((doc) => doc.uri), ...flaggedUris(), ..._dropped.values(), ...[..._consulted].map((file) => vscode.Uri.file(file))];
}

/** Registers the doc-placement check. Call once at extension activation. */
export function registerDocPlacementCheck(context: vscode.ExtensionContext): void {
  _collection = vscode.languages.createDiagnosticCollection('saropa-doc-placement');
  // A fresh collection starts with no history of its own.
  _dropped.clear();
  context.subscriptions.push(
    _collection,
    vscode.workspace.onDidSaveTextDocument(validateDocument),
    vscode.workspace.onDidOpenTextDocument(validateDocument),
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (!e.affectsConfiguration(CONFIG_SECTION)) return;
      // Also rechecks closed documents, so exclusions and signal changes reach their findings.
      revalidateDocuments();
    }),
  );
  registerDocPlacementQuickFixes(context);
  registerTrackerRefresh(context, {
    watched: watchedUris,
    revalidate: revalidateDocuments,
  });

  revalidateDocuments();
}
