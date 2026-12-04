/**
 * Text-level rules that decide whether a config-audit fix may be applied.
 *
 * The CLI computed its offsets against the file text it read from disk. An
 * edit is only safe when the text it lands in is byte-for-byte that text, so
 * this module provides: a fingerprint of the scanned text, a cross-check that
 * the text read after the run is the text the CLI saw, and a pure edit
 * applier with bounds/overlap validation. Pure (no `vscode`) for unit tests.
 */
import * as crypto from 'node:crypto';
import type { ConfigAuditEdit, ConfigAuditFinding } from './configAuditContract';

/** U+FEFF; the CLI's offsets exclude it, as do VS Code `TextDocument` offsets. */
// Bug fix: this held a literal (invisible) U+FEFF while two earlier
// comments claimed it was escaped. Editors and tools may drop or decode a
// literal one, so the source spells it as an ASCII escape sequence.
const BOM = '\uFEFF';

/** Removes one leading byte-order mark, matching the CLI's decoding. */
export function stripBom(text: string): string {
  return text.startsWith(BOM) ? text.slice(1) : text;
}

/** Stable fingerprint of a file's text (SHA-256, hex). */
export function fingerprintText(text: string): string {
  return crypto.createHash('sha256').update(text, 'utf8').digest('hex');
}

/**
 * The CLI's `textFingerprint` (lib/src/cli/config_audit/source_text.dart):
 * `utf16-fnv1a32:<length>:<8 hex>`, FNV-1a 32-bit over UTF-16 code units of
 * the BOM-stripped text. Both implementations must stay in step; the shared
 * reference vectors are asserted in the Dart and TypeScript tests.
 *
 * Compared with the CLI's `fileFingerprints` value, it tells whether a file
 * still holds the exact text the CLI read, which a fingerprint taken by the
 * extension after the run cannot (the file may change in between).
 */
export function cliTextFingerprint(text: string): string {
  let hash = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    // Math.imul keeps the 32-bit wrap-around the Dart side gets by masking.
    hash = Math.imul(hash ^ text.charCodeAt(i), 0x01000193) >>> 0;
  }
  return `utf16-fnv1a32:${text.length}:${hash.toString(16).padStart(8, '0')}`;
}

/**
 * 1-based line and UTF-16 column of [offset], lines ending at LF (CRLF
 * included) — the same rule as the CLI's `LineIndex`, so the two agree on
 * any text they both read.
 */
export function lineColumnAt(text: string, offset: number): { line: number; column: number } {
  let line = 1;
  let lineStart = 0;
  for (let i = text.indexOf('\n'); i >= 0 && i < offset; i = text.indexOf('\n', i + 1)) {
    line++;
    lineStart = i + 1;
  }
  return { line, column: offset - lineStart + 1 };
}

/**
 * True when every finding's offset lands where its reported line/column
 * says, inside [text]. A mismatch means the file changed between the CLI's
 * read and ours, so its offsets cannot be trusted for edits (diagnostics,
 * which use line/column, are still shown).
 */
export function findingsMatchText(text: string, findings: readonly ConfigAuditFinding[]): boolean {
  for (const f of findings) {
    if (f.offset + f.length > text.length) return false;
    const at = lineColumnAt(text, f.offset);
    if (at.line !== f.line || at.column !== f.column) return false;
  }
  return true;
}

/**
 * Edits sorted by offset, or undefined when any edit is out of bounds or two
 * overlap. The CLI promises neither happens within one fix; checking anyway
 * means a CLI bug degrades to "no fix offered" instead of corrupted JSON.
 */
export function validateEdits(textLength: number, edits: readonly ConfigAuditEdit[]): ConfigAuditEdit[] | undefined {
  const sorted = [...edits].sort((a, b) => a.offset - b.offset);
  let previousEnd = 0;
  for (const e of sorted) {
    if (e.offset < previousEnd || e.offset + e.length > textLength) return undefined;
    previousEnd = e.offset + e.length;
  }
  return sorted;
}

/**
 * Applies [edits] to [text]; undefined when they fail validation. Applied
 * back to front so earlier offsets stay valid while later ones change.
 */
export function applyEditsToText(text: string, edits: readonly ConfigAuditEdit[]): string | undefined {
  const sorted = validateEdits(text.length, edits);
  if (!sorted) return undefined;
  let out = text;
  for (let i = sorted.length - 1; i >= 0; i--) {
    const e = sorted[i];
    out = out.slice(0, e.offset) + e.newText + out.slice(e.offset + e.length);
  }
  return out;
}

/**
 * First of [dependsOn] whose current text no longer matches the CLI's
 * fingerprint of the text it read ([recorded], a `cliTextFingerprint`
 * value), or undefined when all match.
 *
 * Bug fix: a launch.json removal fix is lossless only while settings.json
 * still holds the same value, but only launch.json was re-checked, so a
 * settings.json edit after the run let the fix delete the only copy.
 * Bug fix: the recorded fingerprint was taken by the extension after the
 * run, so an edit landing between the CLI's read and that snapshot was
 * accepted as the scanned text; the CLI's own fingerprint closes that gap.
 * [recorded] and [current] return undefined for an unknown or unreadable
 * file, which counts as changed (refusing is the safe answer).
 */
export function firstChangedDependency(
  dependsOn: readonly string[],
  recorded: (relPath: string) => string | undefined,
  current: (relPath: string) => string | undefined,
): string | undefined {
  for (const rel of dependsOn) {
    const before = recorded(rel);
    const now = current(rel);
    if (before === undefined || now === undefined || cliTextFingerprint(now) !== before) return rel;
  }
  return undefined;
}

/**
 * The finding among [current] (the file's findings in the latest result)
 * that is exactly [requested]: same check, position and fix edits.
 * Undefined when there is none, and the fix must then be refused.
 *
 * Bug fix: a lightbulb action built from an earlier run kept its finding,
 * and the stale guard only compared the document with the latest run's
 * text. When a re-run left the document text unchanged but no longer
 * reported that finding (a check disabled, a dependency edited), its old
 * edits were still applied and could corrupt the JSON. Compared by value,
 * because command arguments are not guaranteed to keep object identity.
 */
export function currentFinding(
  current: readonly ConfigAuditFinding[],
  requested: ConfigAuditFinding,
): ConfigAuditFinding | undefined {
  return current.find((f) => f.checkId === requested.checkId && f.file === requested.file
    && f.offset === requested.offset && f.length === requested.length
    && f.messageKey === requested.messageKey && sameFix(f, requested));
}

/** True when both findings carry the same edits and dependencies (or both none). */
function sameFix(a: ConfigAuditFinding, b: ConfigAuditFinding): boolean {
  if (!a.fix || !b.fix) return a.fix === b.fix;
  const ea = a.fix.edits;
  const eb = b.fix.edits;
  return ea.length === eb.length
    && ea.every((e, i) => e.offset === eb[i].offset && e.length === eb[i].length && e.newText === eb[i].newText)
    && a.fix.dependsOn.join('\n') === b.fix.dependsOn.join('\n');
}

/**
 * The single gate for applying a fix: the current text must be exactly the
 * text that was scanned (same fingerprint), the scan's positions must have
 * matched that text, and the edits must validate against it.
 */
export function canApplyFix(
  currentText: string,
  scanned: { fingerprint: string; positionsMatch: boolean },
  edits: readonly ConfigAuditEdit[],
): boolean {
  if (!scanned.positionsMatch) return false;
  if (fingerprintText(currentText) !== scanned.fingerprint) return false;
  return validateEdits(currentText.length, edits) !== undefined;
}
