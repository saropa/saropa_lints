/**
 * Tests for the doc-placement folder exclusions and the exclude-folder quick fix.
 */
import '../vibrancy/register-vscode-mock';

import * as assert from 'node:assert';

import { matchesArchiveGlob } from '../../extensionChecks/docPlacementGlob';
import {
  createExcludeFolderAction,
  excludeFolderCommand,
  isDocumentExcluded,
  isInExcludedFolder,
} from '../../extensionChecks/docPlacementExclusions';
import { DEFAULT_CLOSED_SIGNALS, DEFAULT_OPEN_SIGNALS, sanitizeEntries } from '../../extensionChecks/docPlacementSettings';
import { ConfigurationTarget, workspace } from '../vibrancy/vscode-mock';

describe('docPlacement folder exclusions', () => {
  const location = { fsPath: 'c:\\work\\repo\\plans\\history\\2026.12\\report.md', relativePath: 'plans/history/2026.12/report.md' };
  const excluded = (entry: string, ignoreCase = true): boolean => isInExcludedFolder(location, [entry], ignoreCase);

  it('matches relative, absolute and wildcard entries including subfolders', () => {
    for (const entry of ['plans/history', './plans/history/', 'plans\\history\\**', 'c:/work/repo/plans', '**/2026.12', 'plans/*', '*']) {
      assert.strictEqual(excluded(entry), true, entry);
    }
  });

  it('ignores drive-letter and path case only when the platform does', () => {
    assert.strictEqual(excluded('C:\\Work\\Repo\\plans'), true);
    assert.strictEqual(excluded('C:/work/repo/plans', false), false);
    const upper = { fsPath: 'C:\\repo\\a\\x.md', relativePath: 'a/x.md' };
    assert.strictEqual(isInExcludedFolder(upper, ['c:/repo/a'], true), true);
  });

  it('never matches folders above the workspace with relative or wildcard entries', () => {
    for (const entry of ['work', '**/work', '**/repo', 'c:*/nothing']) {
      assert.strictEqual(excluded(entry), false, entry);
    }
    const outside = { fsPath: '/work/src/x.md', relativePath: undefined };
    assert.strictEqual(isInExcludedFolder(outside, ['*', '**/src'], false), false);
    assert.strictEqual(isInExcludedFolder(outside, ['/work/src'], false), true);
  });

  it('does not match partial segment names, files, or entries that normalize to nothing', () => {
    for (const entry of ['plans/hist', '**/story', 'history', location.relativePath, '', '/']) {
      assert.strictEqual(excluded(entry), false, entry);
    }
    assert.strictEqual(matchesArchiveGlob('/repo/oldplans/history/a.md', '**/plans/history/**/*.md'), false);
  });

  it('keeps every docPlacement setting folder-scoped, matching how it is read', () => {
    const manifest = require('../../../package.json');
    const sections: any[] = [manifest.contributes.configuration].flat();
    const settings = sections
      .flatMap((section) => Object.entries<any>(section.properties))
      .filter(([key]) => key.startsWith('saropaLints.docPlacement.'));
    assert.strictEqual(settings.length, 6);
    assert.deepStrictEqual(settings.filter(([, property]) => property.scope !== 'resource'), []);
    const defaults = Object.fromEntries(settings.map(([key, property]) => [key.split('.').pop(), property.default]));
    assert.deepStrictEqual(defaults.openSignals, DEFAULT_OPEN_SIGNALS);
    assert.deepStrictEqual(defaults.closedSignals, DEFAULT_CLOSED_SIGNALS);
  });

  it('sanitizes malformed setting values', () => {
    for (const value of ['plans', 5, null, undefined, { a: 1 }]) {
      assert.deepStrictEqual(sanitizeEntries(value), []);
    }
    assert.deepStrictEqual(sanitizeEntries(['a', 3, null, ' ', 'b']), ['a', 'b']);
  });

  describe('setting and quick-fix command', () => {
    const originalGetFolder = workspace.getWorkspaceFolder;
    const originalGetConfig = workspace.getConfiguration;
    const uri = { fsPath: '/repo/plans/history/2026.12/report.md' } as any;
    let writes: Array<{ value: unknown; target: unknown }> = [];

    /** Config fake with real per-scope values, which the shared mock does not model. */
    function scoped(values: Record<string, unknown>): void {
      workspace.getConfiguration = () => ({
        get: <T>(_key: string, fallback?: T) => fallback,
        inspect: () => values,
        update: async (_key: string, value: unknown, target: unknown) => {
          writes.push({ value, target });
        },
      });
    }

    beforeEach(() => {
      writes = [];
      workspace.getWorkspaceFolder = () => ({ uri: { fsPath: '/repo' } });
    });
    afterEach(() => {
      workspace.getWorkspaceFolder = originalGetFolder;
      workspace.getConfiguration = originalGetConfig;
      delete workspace.workspaceFile;
    });

    it('excludes nothing by default and survives a non-array value', () => {
      scoped({});
      assert.strictEqual(isDocumentExcluded(uri), false);
      scoped({ workspaceValue: 'plans' });
      assert.strictEqual(isDocumentExcluded(uri), false);
    });

    it('combines entries from every scope', () => {
      scoped({ globalValue: ['plans/history'], workspaceFolderValue: ['docs'] });
      assert.strictEqual(isDocumentExcluded(uri), true);
    });

    it('appends to the single-folder settings without copying user entries', async () => {
      scoped({ globalValue: ['personal'], workspaceValue: ['docs', 7] });
      await excludeFolderCommand(uri);
      assert.deepStrictEqual(writes, [{ value: ['docs', 'plans/history/2026.12'], target: ConfigurationTarget.Workspace }]);
    });

    it('appends only to the folder value in a multi-root workspace', async () => {
      workspace.workspaceFile = { fsPath: '/all.code-workspace' };
      scoped({ globalValue: ['personal'], workspaceValue: ['shared'], workspaceFolderValue: ['docs'] });
      await excludeFolderCommand(uri);
      assert.deepStrictEqual(writes, [{ value: ['docs', 'plans/history/2026.12'], target: ConfigurationTarget.WorkspaceFolder }]);
    });

    it('offers nothing for the workspace root or the archive root', async () => {
      scoped({});
      for (const fsPath of ['/repo/report.md', '/repo/plans/history/report.md']) {
        assert.strictEqual(createExcludeFolderAction({ fsPath } as any, []), undefined, fsPath);
        await excludeFolderCommand({ fsPath } as any);
      }
      assert.strictEqual(writes.length, 0);
      assert.ok(createExcludeFolderAction(uri, []));
    });
  });
});
