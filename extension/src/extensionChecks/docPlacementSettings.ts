/**
 * The `saropaLints.docPlacement.*` settings: names, defaults and the readers
 * that tolerate hand-edited `settings.json` values. Every setting is
 * folder-scoped, so each read names the document it applies to.
 */
import * as vscode from 'vscode';
import { DEFAULT_ARCHIVE_GLOB, OPEN_ISSUES_DIR } from './docConventions';
import { ACTION_HEADING_NAMES } from './docPlacementTrackedSections';

/** Configuration section of the check. */
export const CONFIG_SECTION = 'saropaLints.docPlacement';

/** Setting keys relative to `CONFIG_SECTION`. */
export const SETTING = {
  enabled: 'enabled',
  archiveGlob: 'archiveGlob',
  openIssuesDir: 'openIssuesDir',
  openSignals: 'openSignals',
  closedSignals: 'closedSignals',
  excludeFolders: 'excludeFolders',
} as const;

/** Default directory suggested in the diagnostic message. */
export const DEFAULT_OPEN_ISSUES_DIR = `${OPEN_ISSUES_DIR}/`;

/**
 * Default "still open" signal patterns. Each is matched with the `m` flag
 * against the whole document text. Kept anchored to structural positions
 * (a field line, a table cell, or a heading) rather than bare substrings,
 * so prose mentioning "critical" or "open" in passing never fires — see
 * Edge Case 2 in the proposal doc. The extra `\*{0,2}` after the field's
 * colon AND before its value absorbs every bold style this repo's own docs
 * use — `**Status: Fixed**` (bold wraps the whole field), `**Status:**
 * Fixed` (bold wraps only the label), and `Severity: **Critical**` (bold
 * wraps only the value).
 */
export const DEFAULT_OPEN_SIGNALS = [
  String.raw`^\*{0,2}Status:\*{0,2}\s*\*{0,2}Open\*{0,2}\s*$`,
  String.raw`^\*{0,2}Severity:\*{0,2}\s*\*{0,2}(Critical|High|Major)\*{0,2}\s*$`,
  String.raw`\|\s*(Critical|High|Major)\s*\|`,
  // Built from the shared name list so the finish-report allowance covers exactly these headings.
  String.raw`^#{1,6}\s*(` + ACTION_HEADING_NAMES + String.raw`)\s*$`,
];

/**
 * Default "closed" signals that override the open signals above — teams
 * often update just the status line in place rather than rewriting an
 * entire findings section (Edge Case 3 in the proposal doc). The status word
 * must end the line, so no trailing wording is ever interpreted.
 */
export const DEFAULT_CLOSED_SIGNALS = [
  String.raw`^\*{0,2}Status:\*{0,2}\s*\*{0,2}(Fixed|Closed|Done)\*{0,2}\s*$`,
];

/**
 * The single reader for raw list values. A string, object or mixed array
 * must degrade to "fewer entries" rather than throw inside an event handler.
 */
export function sanitizeEntries(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value.filter((entry): entry is string => typeof entry === 'string' && entry.trim() !== '');
}

/** Reads one setting as it applies to this document. */
export function getSetting(uri: vscode.Uri, key: string): unknown {
  return vscode.workspace.getConfiguration(CONFIG_SECTION, uri).get<unknown>(key);
}

/** A text setting; a non-string falls back instead of throwing later. */
export function getText(uri: vscode.Uri, key: string, fallback: string): string {
  const value = getSetting(uri, key);
  return typeof value === 'string' ? value : fallback;
}

/** A pattern list; a bare string would otherwise be compiled one character at a time. */
export function getPatterns(uri: vscode.Uri, key: string, fallback: string[]): string[] {
  const value = getSetting(uri, key);
  return Array.isArray(value) ? sanitizeEntries(value) : fallback;
}

/** The archive glob in effect for this document. */
export function getArchiveGlob(uri: vscode.Uri): string {
  return getText(uri, SETTING.archiveGlob, DEFAULT_ARCHIVE_GLOB);
}
