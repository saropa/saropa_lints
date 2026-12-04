/**
 * Path rules of the multi-root config audit: containment, the folder label,
 * "is a root still in the workspace" ({@link isRootOpen}) and "which project
 * is a file in" ({@link projectOf}). Pure, so no VS Code is needed.
 */
import * as assert from 'node:assert';
import { folderLabel, isInside, isRootOpen, pathKey, projectOf } from '../../configAudit/configAuditPaths';

describe('config audit paths', () => {
  it('tests containment by path segment, not string prefix', () => {
    assert.strictEqual(isInside('/ws/app/x.arb', '/ws/app'), true);
    assert.strictEqual(isInside('/ws/app', '/ws/app'), true);
    assert.strictEqual(isInside('/ws/app2/x.arb', '/ws/app'), false);
    assert.strictEqual(isInside('/ws/x.arb', '/ws/app'), false);
  });

  it('labels a root by its folder name, plus the path below it', () => {
    const folders = [{ name: 'Mobile App', fsPath: '/ws/app' }, { name: 'Mono', fsPath: '/ws/mono' }];
    assert.strictEqual(folderLabel('/ws/app', folders), 'Mobile App');
    assert.strictEqual(folderLabel('/ws/mono/pkg', folders), 'Mono/pkg');
    assert.strictEqual(folderLabel('/ws/mono/packages/pkg', folders), 'Mono/packages/pkg');
  });

  // Regression: ClientA/app and ClientB/app were both labeled "app".
  it('never gives two projects named alike the same label', () => {
    const folders = [{ name: 'ClientA', fsPath: '/c/ClientA' }, { name: 'ClientB', fsPath: '/c/ClientB' }];
    assert.strictEqual(folderLabel('/c/ClientA/app', folders), 'ClientA/app');
    assert.strictEqual(folderLabel('/c/ClientB/app', folders), 'ClientB/app');
    // Two open folders sharing a display name: the full path decides.
    const twins = [{ name: 'app', fsPath: '/a/app' }, { name: 'app', fsPath: '/b/app' }];
    assert.strictEqual(folderLabel('/a/app', twins), '/a/app');
    // A root no open folder contains (it just left): its full path.
    assert.strictEqual(folderLabel('/gone/app', folders), '/gone/app');
  });
});

describe('config audit root in workspace', () => {
  // Regression: removing a nested folder dropped a project the outer open
  // folder still contained; adding a nested folder mid-run discarded the run.
  it('keeps a root while any open folder contains it', () => {
    assert.strictEqual(isRootOpen('/ws/mono/pkg', ['/ws/mono', '/ws/app']), true);
    assert.strictEqual(isRootOpen('/ws/mono/pkg', ['/ws/mono/pkg']), true);
    assert.strictEqual(isRootOpen('/ws/mono', ['/ws/mono/pkg', '/ws/app']), false);
    assert.strictEqual(isRootOpen('/ws/app/mobile', ['/ws/mono']), false);
    // Folders added (even nested ones) never make a contained root "gone".
    assert.strictEqual(isRootOpen('/ws/mono/pkg', ['/ws/mono', '/ws/mono/pkg', '/ws/other']), true);
  });

  // Invariant behind "no resurrection": while a root is kept, every root it
  // contains is kept too, for any set of open folders.
  it('never drops a nested root while keeping a root containing it', () => {
    const roots = ['/ws/mono', '/ws/mono/pkg', '/ws/mono/pkg/sub'];
    const layouts = [['/ws'], ['/ws/mono'], ['/ws/mono/pkg'], ['/ws/mono/pkg/sub'], ['/ws/mono', '/ws/mono/pkg'], []];
    for (const open of layouts) {
      for (const outer of roots) {
        for (const inner of roots.filter((r) => isInside(r, outer))) {
          if (isRootOpen(outer, open)) assert.strictEqual(isRootOpen(inner, open), true, `${inner} in ${open.join()}`);
        }
      }
    }
  });
});

describe('config audit project of a file', () => {
  const projects = ['/ws/mono', '/ws/mono/pkg', '/ws/game'];
  const isProject = (dir: string): boolean => projects.some((p) => pathKey(p) === pathKey(dir));

  it('walks up to the nearest project inside the open folders', () => {
    assert.strictEqual(projectOf('/ws/mono/pkg/l10n/a.arb', ['/ws/mono'], isProject), '/ws/mono/pkg');
    assert.strictEqual(projectOf('/ws/mono/l10n/a.arb', ['/ws/mono'], isProject), '/ws/mono');
  });

  // Regression: a nested folder without pubspec.yaml fell back to an
  // unrelated folder instead of the project around it.
  it('resolves a nested folder without a pubspec to the project around it', () => {
    const folders = ['/ws/mono', '/ws/mono/tools'];
    assert.strictEqual(projectOf('/ws/mono/tools/.vscode/settings.json', folders, isProject), '/ws/mono');
  });

  it('never leaves the open folders and finds nothing outside a project', () => {
    // /ws/mono has a pubspec but is not open: the walk stops at the folder.
    assert.strictEqual(projectOf('/ws/mono/tools/.vscode/settings.json', ['/ws/mono/tools'], isProject), undefined);
    assert.strictEqual(projectOf('/ws/.vscode/settings.json', ['/ws'], isProject), undefined);
    assert.strictEqual(projectOf('/elsewhere/x.arb', ['/ws'], isProject), undefined);
  });

  it('stops at the filesystem root when a folder is a drive root', () => {
    assert.strictEqual(projectOf('/x/y.arb', ['/'], () => false), undefined);
  });
});
