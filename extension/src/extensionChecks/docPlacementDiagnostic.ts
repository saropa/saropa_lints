/**
 * The doc-placement verdict: from a document's text and the configured
 * signals to a diagnostic on the line that triggered it, or nothing. Separate
 * from the event wiring so it can be unit tested without a VS Code document.
 */
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { maskNonProse } from './docPlacementMask';
import { statusAreaText } from './docPlacementStructure';
import { trackedSectionLines } from './docPlacementTrackedSections';
import { NO_TRACKERS, type TrackerLookup } from './docPlacementTrackers';

/** Diagnostic `code` used to scope the quick fixes to this check's own diagnostics. */
export const DIAGNOSTIC_CODE = 'docPlacement';

/** Longest excerpt quoted in the message; a custom pattern may match a whole paragraph. */
const MAX_QUOTED = 80;

export interface DocPlacementOptions {
  openSignals: string[];
  closedSignals: string[];
  openIssuesDir: string;
  /** Resolves finish-report pointers; without it no pointer counts. */
  isTracker?: TrackerLookup;
}

/** Where an open signal fired, in the original document's coordinates. */
interface OpenMatch {
  line: number;
  start: number;
  end: number;
  text: string;
}

/**
 * Compiles a list of regex source strings, skipping ones a user mistyped
 * rather than breaking the whole check. A skip is logged via
 * `console.warn` (visible in the extension host's Output/Dev Tools) so a
 * bad pattern doesn't fail silently forever — there is no settings-schema
 * validation for regex strings in `package.json`.
 */
function compilePatterns(sources: string[]): RegExp[] {
  const compiled: RegExp[] = [];
  for (const source of sources) {
    try {
      compiled.push(new RegExp(source, 'm'));
    } catch (err) {
      console.warn(`[Saropa Lints] docPlacement: invalid regex "${source}" — ${String(err)}`);
    }
  }
  return compiled;
}

/** True when a closing signal appears where a document states its own status. */
export function statesClosed(text: string, closedSignals: string[]): boolean {
  const area = statusAreaText(text);
  return compilePatterns(closedSignals).some((pattern) => pattern.test(area));
}

/** The document's own work: prose only, without a finish report's tracked sections. Line numbers are preserved. */
function ownWorkText(text: string, isTracker: TrackerLookup): string {
  const lines = text.split(/\r?\n/);
  // Sections are judged on the original text, so a code block inside one still counts as content.
  const tracked = trackedSectionLines(lines, isTracker);
  return maskNonProse(lines)
    .map((line, i) => (tracked[i] ? '' : line))
    .join('\n');
}

/**
 * Converts a regex match to a single-line location. Default patterns may
 * absorb surrounding blank lines through `\s*`, so the range starts at the
 * first visible character and stops at the end of that line.
 */
function locate(text: string, match: RegExpExecArray): OpenMatch {
  const start = match.index + (match[0].length - match[0].trimStart().length);
  const before = text.slice(0, start).split('\n');
  const column = before[before.length - 1].length;
  const quoted = match[0].trim().split('\n')[0].trimEnd();
  // A pattern that matches nothing visible (a bare anchor) still needs a line to point at.
  const length = quoted.length || (text.slice(start).split('\n')[0].length);
  const excerpt = quoted.length > MAX_QUOTED ? `${quoted.slice(0, MAX_QUOTED)}…` : quoted;
  return { line: before.length - 1, start: column, end: column + length, text: excerpt };
}

/** The earliest place an open signal fires, or `null` when the document is closed or has none. */
function findOpenSignal(text: string, options: DocPlacementOptions): OpenMatch | null {
  if (statesClosed(text, options.closedSignals)) return null;
  const own = ownWorkText(text, options.isTracker ?? NO_TRACKERS);
  const matches = compilePatterns(options.openSignals)
    .map((pattern) => pattern.exec(own))
    .filter((match): match is RegExpExecArray => match !== null)
    .sort((a, b) => a.index - b.index);
  return matches.length > 0 ? locate(own, matches[0]) : null;
}

/** The diagnostic to publish for a document in the archive, or `null`. */
export function computeDocPlacementDiagnostic(
  text: string,
  options: DocPlacementOptions,
): vscode.Diagnostic | null {
  const found = findOpenSignal(text, options);
  if (!found) return null;
  const range = new vscode.Range(found.line, found.start, found.line, found.end);
  const diag = new vscode.Diagnostic(
    range,
    l10n('docPlacement.diagnostic.message', { match: found.text, openIssuesDir: options.openIssuesDir }),
    vscode.DiagnosticSeverity.Information,
  );
  diag.source = 'Saropa Lints';
  diag.code = DIAGNOSTIC_CODE;
  return diag;
}
