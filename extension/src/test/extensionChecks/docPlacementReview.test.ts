/**
 * Regression tests for doc-placement edge cases: findings on missing and closed files,
 * self and archive trackers, indented fences, section dividers, and custom
 * archive globs.
 */
import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';

import { registerDocPlacementCheck } from '../../extensionChecks/docPlacementCheck';
import { excludableFolder } from '../../extensionChecks/docPlacementExclusions';
import { maskNonProse } from '../../extensionChecks/docPlacementMask';
import { trackedSectionLines } from '../../extensionChecks/docPlacementTrackedSections';
import { createTrackerLookup } from '../../extensionChecks/docPlacementTrackers';
import { languages, workspace } from '../vibrancy/vscode-mock';

/** Minimal diagnostic collection; the shared mock has no `delete` or `forEach`. */
function fakeCollection(initial: any[] = []) {
  const entries = new Map<string, any>(initial.map((uri) => [uri.fsPath, uri]));
  return {
    entries,
    set: (uri: any) => entries.set(uri.fsPath, uri),
    get: (uri: any) => (entries.has(uri.fsPath) ? [{}] : undefined),
    delete: (uri: any) => entries.delete(uri.fsPath),
    clear: () => entries.clear(),
    // Every stored entry counts as flagged.
    forEach: (visit: (uri: any, diagnostics: unknown[]) => void) => entries.forEach((uri) => visit(uri, [{}])),
    dispose: () => undefined,
  };
}

const fileUri = (fsPath: string): any => ({ scheme: 'file', fsPath, toString: () => fsPath });

describe('docPlacement stale findings', () => {
  it('clears, rather than republishes, an open document whose file is gone', () => {
    const gone = fileUri(path.join(os.tmpdir(), 'saropa-missing', 'plans', 'history', 'gone.md'));
    const present = fileUri(__filename);
    const collection = fakeCollection([gone]);
    const saved = { create: languages.createDiagnosticCollection, documents: workspace.textDocuments };
    languages.createDiagnosticCollection = () => collection as any;
    workspace.textDocuments = [gone, present].map((uri) => ({ uri, languageId: 'markdown', getText: () => '## TODO' }));
    const context = { subscriptions: [] as Array<{ dispose(): void }> };
    try {
      registerDocPlacementCheck(context as any);
      assert.deepStrictEqual([...collection.entries.keys()], [present.fsPath]);
    } finally {
      context.subscriptions.forEach((subscription) => subscription?.dispose());
      languages.createDiagnosticCollection = saved.create;
      workspace.textDocuments = saved.documents;
    }
  });
});

describe('docPlacement findings on closed documents', () => {
  it('rechecks them from disk and drops the unreadable ones', () => {
    const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'saropa-closed-'));
    const archive = path.join(folder, 'plans', 'history');
    fs.mkdirSync(archive, { recursive: true });
    const [open, fixed] = ['open.md', 'fixed.md'].map((name) => path.join(archive, name));
    fs.writeFileSync(open, '\uFEFF## TODO\n');
    fs.writeFileSync(fixed, '**Status: Fixed**\n');
    const collection = fakeCollection([open, fixed, path.join(archive, 'missing.md')].map(fileUri));
    const published = new Map<string, number>();
    collection.set = (uri: any, diagnostics?: unknown[]) => {
      published.set(uri.fsPath, diagnostics?.length ?? 0);
      return collection.entries;
    };
    const saved = languages.createDiagnosticCollection;
    languages.createDiagnosticCollection = () => collection as any;
    const context = { subscriptions: [] as Array<{ dispose(): void }> };
    try {
      registerDocPlacementCheck(context as any);
      assert.deepStrictEqual([published.get(open), published.get(fixed)], [1, 0]);
      assert.ok(!collection.entries.has(path.join(archive, 'missing.md')));
    } finally {
      context.subscriptions.forEach((subscription) => subscription?.dispose());
      languages.createDiagnosticCollection = saved;
      fs.rmSync(folder, { recursive: true, force: true });
    }
  });
});

describe('docPlacement tracker rejection', () => {
  const root = path.resolve('/repo');
  const docPath = path.join(root, 'plans', 'PLAN_self.md');
  const lookup = createTrackerLookup(
    { docPath, rootPath: root, openIssuesDir: 'bugs/', archiveGlob: '**/plans/done/**/*.md', isClosed: () => false },
    // Only real locations exist, so a root-relative name has no document-relative twin.
    { isFile: (file) => path.dirname(file) !== path.join(root, 'plans', 'plans'), read: () => '' },
  );

  it('rejects the document itself and files matching the archive glob', () => {
    assert.strictEqual(lookup('plans/PLAN_self.md'), false);
    assert.strictEqual(lookup('PLAN_self.md'), false);
    assert.strictEqual(lookup('plans/done/old.md'), false);
    assert.strictEqual(lookup('plans/PLAN_other.md'), true);
  });
});

describe('docPlacement indented fences', () => {
  const hidden = (text: string): boolean => !maskNonProse(text.split('\n')).join('\n').includes('TODO');

  it('treats a deeply indented opener outside a list as plain text', () => {
    assert.strictEqual(hidden('Text.\n\n    ```\n## TODO\n    ```\n'), false);
  });

  it('still recognizes fences nested in list items or opened on the marker line', () => {
    assert.strictEqual(hidden('- item\n  - nested\n\n    ```\n    TODO\n    ```\n'), true);
    assert.strictEqual(hidden('- ```\n  TODO\n  ```\n'), true);
    assert.strictEqual(hidden('- ```\n  x\n  ```\n\n## TODO\n\n```\ny\n```\n'), false);
  });
});

describe('docPlacement section dividers and comments', () => {
  /** The report with its tracked sections removed. */
  const strip = (body: string): string => {
    const lines = `# Finish Report\n\n## Open items\n\n${body}\n`.split('\n');
    const tracked = trackedSectionLines(lines, () => true);
    return lines.filter((_, i) => !tracked[i]).join('\n');
  };

  it('skips thematic breaks and whole-line HTML comments', () => {
    const body = '<!-- template\nnote -->\n- `bugs/a.md` remains.\n\n---\n* * *\n- - -';
    assert.ok(!strip(body).includes('Open items'));
  });

  it('keeps text beside a comment, hidden pointers and comment-only sections', () => {
    for (const body of ['- `bugs/a.md`\n<!-- c --> Fix the race.', '- Fix it <!-- bugs/a.md -->', '<!-- empty -->']) {
      assert.ok(strip(body).includes('Open items'), body);
    }
  });
});

describe('docPlacement archive root guard', () => {
  const originalFolder = workspace.getWorkspaceFolder;
  const originalConfig = workspace.getConfiguration;
  const withGlob = (archiveGlob: unknown): void => {
    workspace.getConfiguration = () => ({ get: () => archiveGlob });
  };

  beforeEach(() => {
    workspace.getWorkspaceFolder = () => ({ uri: { fsPath: '/repo' } });
  });
  afterEach(() => {
    workspace.getWorkspaceFolder = originalFolder;
    workspace.getConfiguration = originalConfig;
  });

  it('works when the root segment contains a wildcard', () => {
    withGlob('**/history*/**/*.md');
    assert.strictEqual(excludableFolder(fileUri('/repo/plans/history2/a.md')), undefined);
    assert.strictEqual(excludableFolder(fileUri('/repo/plans/history2/2026/a.md')), 'plans/history2/2026');
  });

  it('falls back to the default glob for a non-string value', () => {
    withGlob(42);
    assert.strictEqual(excludableFolder(fileUri('/repo/plans/history/a.md')), undefined);
  });
});
