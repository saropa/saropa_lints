/**
 * Reads a run's reported files back from disk to build the per-file entries
 * the quick-fix stale guard needs. Free of `vscode` (only `node:fs`) so the
 * snapshot rules are unit tested under plain mocha; the store renders them.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';
import type { ConfigAuditReport } from './configAuditContract';
import { groupDiagnosticSpecs, type DiagnosticSpec } from './configAuditMapping';
import { cliTextFingerprint, findingsMatchText, fingerprintText, stripBom } from './configAuditText';

/** Per-file state kept for the code-action stale guard. */
export interface ConfigAuditFileEntry {
  /** Project root of the run that produced this entry; dependencies resolve against it. */
  readonly root: string;
  /** Absolute path of the file. */
  readonly fsPath: string;
  readonly specs: DiagnosticSpec[];
  /** Fingerprint of the BOM-stripped disk text read right after the run; '' when unreadable. */
  readonly fingerprint: string;
  /** Whether every finding's offset agreed with its line/column in that text. */
  readonly positionsMatch: boolean;
}

/** A root with results, as the save hook needs it. */
export interface AuditedRoot {
  readonly root: string;
  readonly filesScanned: readonly string[];
}

/**
 * Reads the file as the CLI did (UTF-8, BOM stripped) and records whether
 * the findings' positions agree with it. Unreadable files keep their
 * diagnostics but never get a fix.
 *
 * [cliPrint] is the CLI's fingerprint of the text it read, when it sent one
 * (editor config files). A disk text that differs from it changed between
 * the CLI's read and this one, so its offsets are not trusted: positions are
 * marked as not matching, which turns every fix of the file off. Without
 * this, an edit that kept each finding's line/column intact passed the
 * position cross-check and the snapshot became the "scanned" text.
 */
function snapshotFile(absPath: string, specs: DiagnosticSpec[], cliPrint: string | undefined): FileSnapshot {
  try {
    const text = stripBom(fs.readFileSync(absPath, 'utf8'));
    const findings = specs.map((s) => s.finding);
    const sameAsCli = cliPrint === undefined || cliTextFingerprint(text) === cliPrint;
    return { fingerprint: fingerprintText(text), positionsMatch: sameAsCli && findingsMatchText(text, findings) };
  } catch {
    // Deleted or locked since the run: show findings, offer no edits.
    return { fingerprint: '', positionsMatch: false };
  }
}

/** The disk-derived half of an entry. */
type FileSnapshot = Pick<ConfigAuditFileEntry, 'fingerprint' | 'positionsMatch'>;

/** [record]'s own value for [key]; never an inherited `Object.prototype` member. */
export function ownValue(record: Readonly<Record<string, string>>, key: string): string | undefined {
  return Object.prototype.hasOwnProperty.call(record, key) ? record[key] : undefined;
}

/** Absolute path of the root-relative, `/`-separated [relPath] under [root]. */
export function absolutePath(root: string, relPath: string): string {
  return path.join(root, ...relPath.split('/'));
}

/** Entries for every file [report] has findings in, read from disk now. */
export function buildEntries(root: string, report: ConfigAuditReport): ConfigAuditFileEntry[] {
  return [...groupDiagnosticSpecs(report)].map(([file, specs]) => {
    const fsPath = absolutePath(root, file);
    return { root, fsPath, specs, ...snapshotFile(fsPath, specs, ownValue(report.fileFingerprints, file)) };
  });
}
