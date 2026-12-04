/**
 * Regression tests for Fix All change detection: snapshots rejected when
 * they are not the text the language server positioned its edits on, open documents matched by `file` scheme only, and a
 * merged change (VS Code collapses 1,000+ edits to one document into one
 * change) recognized as the apply's own. Pure logic only.
 */

import * as assert from 'assert';
import { isForeignChange, isOwnChange } from '../../bulkFix/bulkFixOwnChange';
import { isSameFileDocument, snapshotMatchesServerText, textsByKey } from '../../bulkFix/bulkFixTextCompare';
import type { WireEdit } from '../../bulkFix/bulkFixTypes';

/** Edit on file a.dart replacing (line, s)..(line, e) with [newText]. */
function edit(line: number, s: number, e: number, newText: string): WireEdit {
  return { uri: 'file:///a.dart', range: { start: { line, character: s }, end: { line, character: e } }, newText };
}

describe('bulkFix change detection: server text', () => {
  const serverText = 'void f() {\n  print(1);\n}\n';

  it('rejects a snapshot taken after a change during collection', () => {
    // Regression: the snapshot was read after the batch returned, so a save
    // landing mid-collection was in it and the stale edits were applied.
    assert.strictEqual(snapshotMatchesServerText(serverText, serverText), true);
    assert.strictEqual(snapshotMatchesServerText('// saved meanwhile\n' + serverText, serverText), false);
    // An older server sends no text: the snapshot is kept as before.
    assert.strictEqual(snapshotMatchesServerText('anything', undefined), true);
  });

  it('ignores CRLF vs LF and a leading BOM, but not a lone CR', () => {
    // The editor unifies mixed breaks and never holds a BOM; neither moves
    // an edit's (line, character) position.
    assert.strictEqual(snapshotMatchesServerText(serverText.replace(/\n/g, '\r\n'), serverText), true);
    assert.strictEqual(snapshotMatchesServerText(serverText, '\uFEFF' + serverText), true);
    // A lone CR breaks a line for the editor but not for the server.
    assert.strictEqual(snapshotMatchesServerText(serverText.replace(/\n/g, '\r'), serverText), false);
  });

  it('catches a change a 32-bit hash could miss', () => {
    // Exact comparison: a same-length edit is a change, whatever any hash
    // of the two texts would say.
    assert.strictEqual(snapshotMatchesServerText(serverText.replace('1', '2'), serverText), false);
  });

  it('re-keys server texts by canonical file key', () => {
    const byKey = textsByKey({ 'file:///D:/p/a.dart': 'x' });
    assert.strictEqual(byKey.size, 1);
    assert.strictEqual(byKey.get([...byKey.keys()][0]), 'x');
    assert.strictEqual(textsByKey(undefined).size, 0);
  });
});

describe('bulkFix change detection: open documents', () => {
  it('only a file-scheme document is the file', () => {
    // Regression: a git diff side or untitled buffer with the same fsPath
    // stood in for the file, so the wrong text was snapshotted.
    assert.strictEqual(isSameFileDocument({ scheme: 'file', fsPath: 'd:\\p\\a.dart' }, 'd:\\p\\a.dart'), true);
    assert.strictEqual(isSameFileDocument({ scheme: 'git', fsPath: 'd:\\p\\a.dart' }, 'd:\\p\\a.dart'), false);
    assert.strictEqual(isSameFileDocument({ scheme: 'untitled', fsPath: 'd:\\p\\a.dart' }, 'd:\\p\\a.dart'), false);
    assert.strictEqual(isSameFileDocument({ scheme: 'file', fsPath: 'd:\\p\\b.dart' }, 'd:\\p\\a.dart'), false);
  });
});

describe('bulkFix change detection: merged apply of 1,000+ edits', () => {
  const lines = 1200;
  const imp = "import 'l.dart';\n";
  // A header line so the import insertion does not touch line 1's edit.
  const original = '//h\n' + 'abc;\n'.repeat(lines);
  // One shared import per fix (as the server sends it) plus one rewrite per line.
  const edits = Array.from({ length: lines }, (_, i) => [edit(0, 0, 0, imp), edit(i + 1, 0, 3, 'xyz')]).flat();
  // The single change VS Code reports: first edit start to last edit end.
  const range = { start: { line: 0, character: 0 }, end: { line: lines, character: 3 } };
  const merged = imp + '//h\n' + 'xyz;\n'.repeat(lines - 1) + 'xyz';

  it('is the apply, not a foreign edit', () => {
    // Regression: the merged change matched no single edit, so every large
    // apply raised the "changed by someone else" warning.
    const planned = { edits, original };
    assert.strictEqual(isOwnChange({ range, text: merged }, planned), true);
    assert.strictEqual(isForeignChange([{ range, text: merged }], planned, false), false);
  });

  it('accepts entries unchecked in the preview and CRLF documents', () => {
    const planned = { edits, original };
    // Line 2's fix unchecked: its original text stays in the merged change.
    const partial = merged.replace('//h\nxyz;\nxyz;', '//h\nxyz;\nabc;');
    assert.strictEqual(isOwnChange({ range, text: partial }, planned), true);
    // A CRLF document reports its breaks as \r\n.
    const crlf = { edits, original: original.replace(/\n/g, '\r\n') };
    assert.strictEqual(isOwnChange({ range, text: merged.replace(/\n/g, '\r\n') }, crlf), true);
  });

  it('flags a merged change holding any foreign text', () => {
    const planned = { edits, original };
    const typed = merged.replace('xyz;\nxyz;', 'xyz;\nxyzQ;');
    assert.strictEqual(isOwnChange({ range, text: typed }, planned), false);
    // No collected text to rebuild from: errs toward warning.
    assert.strictEqual(isOwnChange({ range, text: merged }, { edits }), false);
  });
});
