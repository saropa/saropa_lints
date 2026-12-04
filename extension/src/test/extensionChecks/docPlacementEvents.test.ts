/**
 * Tests for which file events make the doc-placement check recheck.
 */
import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';

import { registerDocPlacementCheck } from '../../extensionChecks/docPlacementCheck';
import { REFRESH_DELAY_MS, registerTrackerRefresh } from '../../extensionChecks/docPlacementRefresh';
import { languages, workspace } from '../vibrancy/vscode-mock';

const uri = (fsPath: string): any => ({ scheme: 'file', fsPath, toString: () => fsPath });

/** Captured watcher callbacks and the context that owns the subscriptions. */
const handlers: Record<string, (arg: any) => void> = {};
const context = { subscriptions: [] as Array<{ dispose?(): void }> };
const originalWatcher = workspace.createFileSystemWatcher;

/** Replaces the mock watcher with one whose events the test can fire. */
function captureWatcher(): void {
  const capture = (name: string) => (handler: (arg: any) => void) => {
    handlers[name] = handler;
    return { dispose: () => undefined };
  };
  workspace.createFileSystemWatcher = () => ({
    onDidCreate: capture('create'),
    onDidChange: capture('change'),
    onDidDelete: capture('delete'),
    dispose: () => undefined,
  });
}

/** Fires events and waits out the debounce. */
async function settle(fire: () => void): Promise<void> {
  fire();
  await new Promise((resolve) => setTimeout(resolve, REFRESH_DELAY_MS * 2));
}

afterEach(() => {
  context.subscriptions.splice(0).forEach((subscription) => subscription?.dispose?.());
  workspace.createFileSystemWatcher = originalWatcher;
});

describe('docPlacement relevant file events', () => {
  let passes = 0;

  beforeEach(() => {
    passes = 0;
    captureWatcher();
    registerTrackerRefresh(context as any, {
      watched: () => [uri('/repo/plans/history/open.md'), uri('/repo/packages/app.core/bugs/a.md')],
      revalidate: () => passes++,
    });
  });

  it('ignores unrelated files and folders', async () => {
    await settle(() => {
      handlers.create(uri('/repo/README.md'));
      handlers.change(uri('/repo/bugs/unreferenced.md'));
      handlers.delete(uri('/repo/lib/a.dart'));
      handlers.delete(uri('/repo/packages/app'));
    });
    assert.strictEqual(passes, 0);
  });

  const relevant: Array<[string, () => void]> = [
    ['a tracker edit', () => handlers.change(uri('/repo/packages/app.core/bugs/a.md'))],
    ['a watched document', () => handlers.delete(uri('/repo/plans/history/open.md'))],
    ['a deleted folder above a tracker', () => handlers.delete(uri('/repo/packages/app.core'))],
    ['a restored folder above a tracker', () => handlers.create(uri('/repo/packages'))],
  ];
  for (const [name, fire] of relevant) {
    it(`rechecks once after ${name}`, async () => {
      await settle(() => {
        fire();
        fire();
      });
      assert.strictEqual(passes, 1);
    });
  }
});

describe('docPlacement consulted trackers', () => {
  const originalCollection = languages.createDiagnosticCollection;
  const originalFolder = workspace.getWorkspaceFolder;
  const originalDocuments = workspace.textDocuments;
  afterEach(() => {
    languages.createDiagnosticCollection = originalCollection;
    workspace.getWorkspaceFolder = originalFolder;
    workspace.textDocuments = originalDocuments;
  });

  it('rechecks when a folder above a referenced, missing tracker appears', async () => {
    captureWatcher();
    const root = path.resolve('/saropa-none');
    let checks = 0;
    languages.createDiagnosticCollection = () =>
      ({ set: () => checks++, get: () => undefined, delete: () => undefined, clear: () => undefined, forEach: () => undefined, dispose: () => undefined }) as any;
    workspace.getWorkspaceFolder = () => ({ uri: uri(root) });
    // Scheme "untitled" keeps the missing document itself from being treated as deleted.
    const docUri = { ...uri(path.join(root, 'plans', 'history', 'r.md')), scheme: 'untitled' };
    const text = '# Finish Report\n\n## Open items\n\n- `bugs/later.md` remains.\n';
    workspace.textDocuments = [{ uri: docUri, languageId: 'markdown', getText: () => text }];
    registerDocPlacementCheck(context as any);
    const before = checks;
    const mockUri = require('../vibrancy/vscode-mock').Uri.file(path.join(root, 'bugs'));
    await settle(() => handlers.create(mockUri));
    assert.strictEqual(checks, before + 1);
  });
});

describe('docPlacement document lifecycle', () => {
  const originalCollection = languages.createDiagnosticCollection;
  const originalDocuments = workspace.textDocuments;
  afterEach(() => {
    languages.createDiagnosticCollection = originalCollection;
    workspace.textDocuments = originalDocuments;
  });

  /** Registers the check over a map-backed collection and returns that map. */
  function register(): Map<string, unknown[]> {
    const entries = new Map<string, unknown[]>();
    const uris = new Map<string, any>();
    captureWatcher();
    languages.createDiagnosticCollection = () =>
      ({
        set: (target: any, found: unknown[]) => {
          uris.set(target.fsPath, target);
          entries.set(target.fsPath, found);
        },
        get: (target: any) => entries.get(target.fsPath),
        delete: (target: any) => entries.delete(target.fsPath),
        clear: () => entries.clear(),
        forEach: (visit: (u: any, d: unknown[]) => void) => entries.forEach((d, key) => visit(uris.get(key), d)),
        dispose: () => undefined,
      }) as any;
    registerDocPlacementCheck(context as any);
    return entries;
  }

  const markdown = (target: any): any => ({ uri: target, languageId: 'markdown', getText: () => '## TODO\n' });

  it('checks only the user\'s own documents', () => {
    const file = uri(__filename.replace(/[^\\/]+$/, 'plans/history/a.md'));
    const copies = ['git', 'gitfs', 'pr', 'output'].map((scheme) => ({ ...uri(`/r/plans/history/${scheme}.md`), scheme }));
    const draft = { ...uri('/r/plans/history/draft.md'), scheme: 'untitled' };
    workspace.textDocuments = [...copies, draft, file].map(markdown);
    const entries = register();
    assert.deepStrictEqual([...entries.keys()], [draft.fsPath]);
  });

  it('rechecks a closed flagged file that is deleted and later recreated', async () => {
    const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'saropa-back-'));
    const file = path.join(folder, 'plans', 'history', 'a.md');
    const write = (): void => {
      fs.mkdirSync(path.dirname(file), { recursive: true });
      fs.writeFileSync(file, '## TODO\n');
    };
    try {
      write();
      workspace.textDocuments = [markdown(uri(file))];
      const entries = register();
      workspace.textDocuments = [];
      // The shared mock builds the same kind of Uri the watcher would deliver.
      const event = require('../vibrancy/vscode-mock').Uri.file(file);
      fs.rmSync(path.join(folder, 'plans'), { recursive: true });
      await settle(() => handlers.delete(event));
      assert.strictEqual(entries.has(file), false);
      write();
      await settle(() => handlers.create(event));
      assert.strictEqual(entries.get(file)?.length, 1);
    } finally {
      fs.rmSync(folder, { recursive: true, force: true });
    }
  });
});
