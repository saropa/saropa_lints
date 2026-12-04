/**
 * Config audit: the stale-document guard, the stale-action guard and edit
 * application. Run scheduling is in configAuditScheduler.test.ts.
 */
import * as assert from 'node:assert';
import type { ConfigAuditFinding } from '../../configAudit/configAuditContract';
import {
  applyEditsToText,
  canApplyFix,
  cliTextFingerprint,
  currentFinding,
  findingsMatchText,
  fingerprintText,
  firstChangedDependency,
  lineColumnAt,
  stripBom,
  validateEdits,
} from '../../configAudit/configAuditText';

/** Minimal finding at [offset] with the given reported line/column. */
function at(offset: number, line: number, column: number): ConfigAuditFinding {
  return {
    checkId: 'c', severity: 'info', file: 'f', line, column, endLine: line, endColumn: column,
    offset, length: 1, messageKey: '', message: '', args: {},
  };
}

describe('config audit text', () => {
  const text = '{\r\n  "a": 1,\r\n  "a": 2\r\n}\r\n';

  it('strips one BOM only, matching CLI offsets', () => {
    assert.strictEqual(stripBom('\uFEFF{}'), '{}');
    assert.strictEqual(stripBom('{}'), '{}');
  });

  it('computes CLI line/column with CRLF counted inside the line', () => {
    assert.deepStrictEqual(lineColumnAt(text, 0), { line: 1, column: 1 });
    assert.deepStrictEqual(lineColumnAt(text, text.indexOf('"a": 2')), { line: 3, column: 3 });
  });

  it('accepts findings whose offsets agree with their positions, rejects shifted ones', () => {
    const offset = text.indexOf('"a": 2');
    assert.ok(findingsMatchText(text, [at(offset, 3, 3)]));
    assert.ok(!findingsMatchText(text, [at(offset, 2, 3)]));
    assert.ok(!findingsMatchText('{}', [at(5, 1, 6)]));
  });

  it('applies edits back to front', () => {
    const out = applyEditsToText('abcdef', [{ offset: 0, length: 1, newText: 'X' }, { offset: 4, length: 2, newText: '' }]);
    assert.strictEqual(out, 'Xbcd');
  });

  it('rejects overlapping and out-of-bounds edits', () => {
    assert.strictEqual(validateEdits(6, [{ offset: 0, length: 3, newText: '' }, { offset: 2, length: 1, newText: '' }]), undefined);
    assert.strictEqual(validateEdits(6, [{ offset: 5, length: 2, newText: '' }]), undefined);
    assert.strictEqual(applyEditsToText('ab', [{ offset: 3, length: 0, newText: 'x' }]), undefined);
  });

  it('allows a fix only on the exact scanned text with matching positions', () => {
    const edits = [{ offset: 1, length: 1, newText: '' }];
    const scanned = { fingerprint: fingerprintText(text), positionsMatch: true };
    assert.ok(canApplyFix(text, scanned, edits));
    assert.ok(!canApplyFix(`${text} `, scanned, edits), 'edited document');
    assert.ok(!canApplyFix(text, { ...scanned, positionsMatch: false }, edits), 'file changed during run');
    assert.ok(!canApplyFix(text, scanned, [{ offset: 999, length: 1, newText: '' }]), 'bad edit');
  });

  // Same reference vectors as test/cli/config_audit/config_audit_runner_test
  // (Dart textFingerprint); a drift on either side breaks both tests.
  it('computes the CLI fingerprint exactly as the Dart side does', () => {
    assert.strictEqual(cliTextFingerprint(''), 'utf16-fnv1a32:0:811c9dc5');
    assert.strictEqual(cliTextFingerprint('{"a": 1}'), 'utf16-fnv1a32:8:d492a4df');
    assert.strictEqual(cliTextFingerprint('café \u{1F600}\r\n'), 'utf16-fnv1a32:9:01597cba');
  });

  // Regression: a launch.json removal fix only re-checked launch.json, so
  // editing settings.json after the run let it delete the only copy. The
  // recorded value is now the CLI's fingerprint of the text it read.
  it('reports the first dependency that changed, unknown or unreadable', () => {
    const recorded = new Map([['.vscode/settings.json', 'utf16-fnv1a32:8:d492a4df']]);
    const read = (now: Record<string, string>) => (rel: string): string | undefined => now[rel];
    const deps = ['.vscode/settings.json'];
    assert.strictEqual(firstChangedDependency(deps, (r) => recorded.get(r), read({ '.vscode/settings.json': '{"a": 1}' })), undefined);
    assert.strictEqual(firstChangedDependency(deps, (r) => recorded.get(r), read({ '.vscode/settings.json': '{"a": 2}' })), deps[0]);
    assert.strictEqual(firstChangedDependency(deps, (r) => recorded.get(r), read({})), deps[0], 'unreadable now');
    assert.strictEqual(firstChangedDependency(['other.json'], (r) => recorded.get(r), read({ 'other.json': '' })), 'other.json');
    assert.strictEqual(firstChangedDependency([], () => undefined, () => undefined), undefined);
    // A post-run snapshot (SHA-256) is not the CLI's fingerprint and never
    // verifies, so a stale recorder cannot silently pass.
    const snapshot = (): string => fingerprintText('{"a": 1}');
    assert.strictEqual(firstChangedDependency(deps, snapshot, read({ '.vscode/settings.json': '{"a": 1}' })), deps[0]);
  });

  // Regression: a lightbulb action from an earlier run kept its finding, and
  // its edits were applied although the latest run no longer reported it.
  it('finds a requested fix only when the latest result has that exact finding', () => {
    const fix = { descriptionKey: 'k', description: 'd', edits: [{ offset: 1, length: 2, newText: '' }], dependsOn: [] };
    const latest: ConfigAuditFinding = { ...at(1, 1, 2), fix };
    // Equal by value (command arguments may be copies), not by identity.
    const copy: ConfigAuditFinding = JSON.parse(JSON.stringify(latest));
    assert.strictEqual(currentFinding([latest], copy), latest);
    assert.strictEqual(currentFinding([], copy), undefined, 'finding gone');
    assert.strictEqual(currentFinding([{ ...latest, offset: 2 }], copy), undefined, 'moved');
    const otherEdits = { ...fix, edits: [{ offset: 1, length: 3, newText: '' }] };
    assert.strictEqual(currentFinding([{ ...latest, fix: otherEdits }], copy), undefined, 'different edits');
    const otherDeps = { ...fix, dependsOn: ['.vscode/settings.json'] };
    assert.strictEqual(currentFinding([{ ...latest, fix: otherDeps }], copy), undefined, 'different dependencies');
    assert.strictEqual(currentFinding([{ ...latest, fix: undefined }], copy), undefined, 'fix withdrawn');
  });
});
