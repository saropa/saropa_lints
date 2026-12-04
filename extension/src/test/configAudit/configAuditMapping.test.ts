/**
 * Config audit: CLI payload parsing, position mapping, localization and
 * summary. Positive cases matter as much as rejections here: a parser that
 * silently returns nothing would look like a clean project.
 */
import * as assert from 'node:assert';
import {
  buildConfigAuditArgs,
  isConfigAuditTarget,
  parseConfigAuditOutput,
  type ConfigAuditFinding,
} from '../../configAudit/configAuditContract';
import { findingMessage, fixTitle, localizeAuditText } from '../../configAudit/configAuditMessages';
import { groupDiagnosticSpecs, shiftSpecsAfterEdits, summarizeReport, toZeroBasedRange } from '../../configAudit/configAuditMapping';

/** A schema-1.x finding (unchanged by 1.1.0) with overridable fields. */
function finding(over: Partial<Record<string, unknown>> = {}): Record<string, unknown> {
  return {
    checkId: 'duplicate_json_keys', severity: 'warning', file: '.vscode/settings.json',
    line: 3, column: 3, endLine: 3, endColumn: 8, offset: 20, length: 5,
    messageKey: 'configAudit.duplicateJsonKeys.shadowedDifferent',
    message: "Duplicate key 'a.b' is overridden by the copy on line 9, which has a different value.",
    args: { key: 'a.b', winnerLine: '9', valuesDiffer: 'true' },
    fix: { descriptionKey: 'configAudit.duplicateJsonKeys.fixRemove', description: "Remove the overridden copy of 'a.b'",
      edits: [{ offset: 18, length: 12, newText: '' }] },
    ...over,
  };
}

/** Full payload as the CLI prints it (schema 1.1.0). */
function payload(findings: unknown[], extra: Record<string, unknown> = {}): string {
  return JSON.stringify({
    schemaVersion: '1.1.0', tool: 'config_audit', root: '/p', checks: {},
    filesScanned: ['.vscode/settings.json', 'lib/l10n/app_en.arb'],
    fileFingerprints: { '.vscode/settings.json': 'utf16-fnv1a32:8:d492a4df' },
    skippedFiles: [], summary: {}, findings, ...extra,
  }, null, 2);
}

describe('config audit contract', () => {
  it('builds JSON argv with the project path and no rating prompt', () => {
    assert.deepStrictEqual(buildConfigAuditArgs('/p'),
      ['run', 'saropa_lints:config_audit', '--path', '/p', '--output', 'json', '--no-rate-prompt']);
  });

  it('parses findings, fixes and files, ignoring a dart run build banner', () => {
    const report = parseConfigAuditOutput(`Building package executable...\nBuilt saropa_lints:config_audit.\n${payload([finding()])}\n`);
    assert.ok(report);
    assert.strictEqual(report.findings.length, 1);
    assert.strictEqual(report.findings[0].fix?.edits[0].length, 12);
    assert.deepStrictEqual(report.filesScanned, ['.vscode/settings.json', 'lib/l10n/app_en.arb']);
  });

  it('reads the CLI file fingerprints; absent or malformed ones read as none', () => {
    assert.deepStrictEqual(parseConfigAuditOutput(payload([]))?.fileFingerprints,
      { '.vscode/settings.json': 'utf16-fnv1a32:8:d492a4df' });
    // A 1.0.0 payload predates the field: nothing is verifiable, so the
    // dependent fixes refuse instead of trusting an unverified file.
    const old = parseConfigAuditOutput(payload([], { schemaVersion: '1.0.0', fileFingerprints: undefined }));
    assert.deepStrictEqual(old?.fileFingerprints, {});
    const bad = parseConfigAuditOutput(payload([], { fileFingerprints: { a: 1, b: 'x' } }));
    assert.deepStrictEqual(bad?.fileFingerprints, { b: 'x' });
  });

  it('drops a malformed finding but keeps the rest', () => {
    const report = parseConfigAuditOutput(payload([finding(), finding({ line: -1 }), finding({ severity: 'fatal' })]));
    assert.strictEqual(report?.findings.length, 1);
  });

  it('drops a whole fix when any edit is malformed', () => {
    const bad = finding({ fix: { descriptionKey: 'k', description: 'd', edits: [{ offset: 1, length: 1, newText: '' }, { offset: 'x' }] } });
    assert.strictEqual(parseConfigAuditOutput(payload([bad]))?.findings[0].fix, undefined);
  });

  it('rejects non-reports and other schema majors', () => {
    assert.strictEqual(parseConfigAuditOutput('Error: path does not exist'), undefined);
    assert.strictEqual(parseConfigAuditOutput('{"tool":"config_audit","schemaVersion":"2.0.0"}'), undefined);
    assert.strictEqual(parseConfigAuditOutput('{"tool":"scan","schemaVersion":"1.0.0"}'), undefined);
    assert.strictEqual(parseConfigAuditOutput('{"tool":"config_audit",'), undefined);
  });

  it('matches audited files, including new ARB files, and nothing outside the root', () => {
    assert.ok(isConfigAuditTarget('.vscode\\launch.json', []));
    assert.ok(isConfigAuditTarget('lib/l10n/app_de.arb', []));
    assert.ok(isConfigAuditTarget('custom/strings.json', ['custom/strings.json']));
    assert.ok(!isConfigAuditTarget('lib/main.dart', []));
    assert.ok(!isConfigAuditTarget('../other/.vscode/settings.json', []));
  });

  // Regression: path.relative across Windows drives (or to a UNC share)
  // returns an absolute path, which passed the `../` test as "inside".
  it('rejects absolute relative paths (other drive, UNC, POSIX root)', () => {
    assert.ok(!isConfigAuditTarget(String.raw`D:\other\.vscode\settings.json`, []));
    assert.ok(!isConfigAuditTarget('d:/x/app_en.arb', []));
    assert.ok(!isConfigAuditTarget(String.raw`\\server\share\.vscode\launch.json`, []));
    assert.ok(!isConfigAuditTarget('/abs/.vscode/settings.json', []));
  });
});

describe('config audit mapping', () => {
  const report = parseConfigAuditOutput(payload([
    finding({ line: 7, column: 1, endLine: 7, endColumn: 4 }),
    finding(),
    finding({ file: 'lib/l10n/app_en.arb', severity: 'error', fix: undefined }),
  ]))!;

  it('converts 1-based CLI positions to a 0-based range', () => {
    assert.deepStrictEqual(toZeroBasedRange(report.findings[1]),
      { startLine: 2, startCharacter: 2, endLine: 2, endCharacter: 7 });
  });

  it('collapses an inverted range instead of passing it to VS Code', () => {
    const f = { ...report.findings[1], endLine: 1, endColumn: 1 };
    assert.deepStrictEqual(toZeroBasedRange(f), { startLine: 2, startCharacter: 2, endLine: 2, endCharacter: 2 });
  });

  it('groups by file and sorts by position', () => {
    const groups = groupDiagnosticSpecs(report);
    assert.deepStrictEqual([...groups.keys()].sort(), ['.vscode/settings.json', 'lib/l10n/app_en.arb']);
    assert.deepStrictEqual(groups.get('.vscode/settings.json')!.map((s) => s.range.startLine), [2, 6]);
    assert.strictEqual(groups.get('lib/l10n/app_en.arb')![0].code, 'duplicate_json_keys');
  });

  it('summarizes severities, files, fixes and noisiest check first', () => {
    const s = summarizeReport(report);
    assert.deepStrictEqual([s.total, s.files, s.errors, s.warnings, s.infos, s.fixable], [3, 2, 1, 2, 0, 2]);
    assert.deepStrictEqual(s.byCheck, [['duplicate_json_keys', 3]]);
  });

  // Regression: after a quick fix the file's other diagnostics were
  // republished at their pre-edit ranges.
  it('moves remaining diagnostics past an applied edit and drops overlapped ones', () => {
    const before = '{\n  "a": 1,\n  "a": 2,\n  "b": 3\n}\n';
    const at = (needle: string, length: number): ConfigAuditFinding => {
      const offset = before.indexOf(needle);
      const lines = before.slice(0, offset).split('\n');
      const line = lines.length;
      const column = lines[lines.length - 1].length + 1;
      return { ...report.findings[1], offset, length, line, column, endLine: line, endColumn: column + length };
    };
    const removed = { offset: before.indexOf('  "a": 1'), length: '  "a": 1,\n'.length, newText: '' };
    const after = before.slice(0, removed.offset) + before.slice(removed.offset + removed.length);
    const specs = groupDiagnosticSpecs({ ...report, findings: [at('"b"', 3), at('1,', 1)] }).get('.vscode/settings.json')!;
    const shifted = shiftSpecsAfterEdits(specs, [removed], after);
    assert.strictEqual(shifted.length, 1, 'the finding inside the deleted line is dropped');
    assert.deepStrictEqual(shifted[0].range, { startLine: 2, startCharacter: 2, endLine: 2, endCharacter: 5 });
    assert.strictEqual(after.substr(shifted[0].finding.offset, 3), '"b"');
    assert.strictEqual(shifted[0].finding.fix, undefined, 'stale fix edits are not kept');
  });

  it('reads a fix dependency list, defaulting to none', () => {
    const withDeps = finding({ fix: { descriptionKey: 'k', description: 'd', dependsOn: ['.vscode/settings.json'],
      edits: [{ offset: 1, length: 1, newText: '' }] } });
    const parsed = parseConfigAuditOutput(payload([withDeps, finding()]))!;
    assert.deepStrictEqual(parsed.findings[0].fix?.dependsOn, ['.vscode/settings.json']);
    assert.deepStrictEqual(parsed.findings[1].fix?.dependsOn, []);
  });
});

describe('config audit messages', () => {
  const f = parseConfigAuditOutput(payload([finding()]))!.findings[0];

  it('localizes the message and fix title from the catalog with args', () => {
    assert.strictEqual(findingMessage(f), "Duplicate key 'a.b' is overridden by the copy on line 9, which has a different value.");
    assert.strictEqual(fixTitle(f), "Remove the overridden copy of 'a.b'");
  });

  it('falls back to the CLI text for unknown keys, foreign namespaces and missing args', () => {
    assert.strictEqual(localizeAuditText('configAudit.arbHealth.brandNew', {}, 'cli'), 'cli');
    assert.strictEqual(localizeAuditText('configAudit.notify.cancelled', {}, 'cli'), 'cli');
    assert.strictEqual(localizeAuditText('configAudit.duplicateJsonKeys.shadowedSame', { key: 'k' }, 'cli'), 'cli');
    const noFix: ConfigAuditFinding = { ...f, fix: undefined };
    assert.strictEqual(fixTitle(noFix), undefined);
  });
});
