/**
 * Maps a config-audit report onto editor-neutral diagnostic specs and a
 * summary.
 *
 * Kept free of `vscode` so the position conversion (CLI 1-based line/column
 * to VS Code 0-based) and grouping are unit-tested directly; the store turns
 * each spec into a `vscode.Diagnostic` with a one-line adapter.
 */
import type { ConfigAuditEdit, ConfigAuditFinding, ConfigAuditReport, ConfigAuditSeverity } from './configAuditContract';
import { findingMessage } from './configAuditMessages';
import { lineColumnAt } from './configAuditText';

/** Zero-based range, VS Code convention. */
export interface ZeroBasedRange {
  readonly startLine: number;
  readonly startCharacter: number;
  readonly endLine: number;
  readonly endCharacter: number;
}

/** Everything a diagnostic needs, plus the finding for code actions. */
export interface DiagnosticSpec {
  readonly range: ZeroBasedRange;
  readonly severity: ConfigAuditSeverity;
  readonly message: string;
  /** Shown as the diagnostic code; also lets users filter Problems by check. */
  readonly code: string;
  readonly finding: ConfigAuditFinding;
}

/** Counts for the outcome toast and the Output summary. */
export interface ConfigAuditSummary {
  readonly total: number;
  readonly files: number;
  readonly errors: number;
  readonly warnings: number;
  readonly infos: number;
  readonly fixable: number;
  /** checkId -> count, highest first, so the noisiest check is listed first. */
  readonly byCheck: ReadonlyArray<readonly [string, number]>;
}

/**
 * Converts CLI positions to a zero-based range. An end before the start (a
 * CLI defect) collapses to the start so VS Code never receives an inverted
 * range, which it would reject for the whole collection.
 */
export function toZeroBasedRange(f: ConfigAuditFinding): ZeroBasedRange {
  const startLine = Math.max(0, f.line - 1);
  const startCharacter = Math.max(0, f.column - 1);
  const endLine = Math.max(0, f.endLine - 1);
  const endCharacter = Math.max(0, f.endColumn - 1);
  const inverted = endLine < startLine || (endLine === startLine && endCharacter < startCharacter);
  return inverted
    ? { startLine, startCharacter, endLine: startLine, endCharacter: startCharacter }
    : { startLine, startCharacter, endLine, endCharacter };
}

/**
 * Groups findings by root-relative file, sorted by position so the Problems
 * panel and the lightbulb list read top to bottom even for ~550 findings.
 */
export function groupDiagnosticSpecs(report: ConfigAuditReport): Map<string, DiagnosticSpec[]> {
  const byFile = new Map<string, DiagnosticSpec[]>();
  for (const finding of report.findings) {
    const spec: DiagnosticSpec = {
      range: toZeroBasedRange(finding),
      severity: finding.severity,
      message: findingMessage(finding),
      code: finding.checkId,
      finding,
    };
    const list = byFile.get(finding.file) ?? [];
    list.push(spec);
    byFile.set(finding.file, list);
  }
  for (const list of byFile.values()) {
    list.sort((a, b) => a.range.startLine - b.range.startLine || a.range.startCharacter - b.range.startCharacter);
  }
  return byFile;
}

/**
 * A file's remaining specs re-positioned after [edits] (one applied fix)
 * turned the scanned text into [newText].
 *
 * Bug fix: after a quick fix the other diagnostics were republished at
 * their pre-edit ranges, so every squiggle below a deleted line pointed at
 * the wrong text. Each one is now moved by the edits before it; one whose
 * span starts or ends inside a replaced span no longer has a place in the
 * new text and is dropped. Shifted findings lose their fix: its edits were
 * computed against the old text and the next run supplies fresh ones.
 */
export function shiftSpecsAfterEdits(
  specs: readonly DiagnosticSpec[],
  edits: readonly ConfigAuditEdit[],
  newText: string,
): DiagnosticSpec[] {
  const out: DiagnosticSpec[] = [];
  for (const spec of specs) {
    const start = shiftOffset(spec.finding.offset, edits);
    const end = shiftOffset(spec.finding.offset + spec.finding.length, edits);
    if (start === undefined || end === undefined) continue;
    const from = lineColumnAt(newText, start);
    const to = lineColumnAt(newText, end);
    const finding: ConfigAuditFinding = {
      ...spec.finding,
      offset: start,
      length: end - start,
      line: from.line,
      column: from.column,
      endLine: to.line,
      endColumn: to.column,
      fix: undefined,
    };
    out.push({ ...spec, finding, range: toZeroBasedRange(finding) });
  }
  return out;
}

/**
 * [offset] moved by every edit that ends at or before it; undefined when it
 * lies strictly inside a replaced span (that text no longer exists).
 */
function shiftOffset(offset: number, edits: readonly ConfigAuditEdit[]): number | undefined {
  let delta = 0;
  for (const e of edits) {
    const end = e.offset + e.length;
    if (end <= offset) delta += e.newText.length - e.length;
    else if (e.offset < offset) return undefined;
  }
  return offset + delta;
}

/** Totals for the outcome message; computed from findings, never trusted from the CLI summary. */
export function summarizeReport(report: ConfigAuditReport): ConfigAuditSummary {
  const byCheck = new Map<string, number>();
  const files = new Set<string>();
  let errors = 0;
  let warnings = 0;
  let fixable = 0;
  for (const f of report.findings) {
    files.add(f.file);
    byCheck.set(f.checkId, (byCheck.get(f.checkId) ?? 0) + 1);
    if (f.severity === 'error') errors++;
    else if (f.severity === 'warning') warnings++;
    if (f.fix) fixable++;
  }
  const total = report.findings.length;
  return {
    total,
    files: files.size,
    errors,
    warnings,
    infos: total - errors - warnings,
    fixable,
    byCheck: [...byCheck.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])),
  };
}
