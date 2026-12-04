/**
 * Path rules for multi-root config-audit results, kept free of `vscode` so
 * they are unit tested under plain mocha.
 *
 * Results are kept per audited project root. Workspace folders can nest (a
 * package folder opened next to its monorepo), so two roots can both claim a
 * file; "which root shows a file" is answered by the deepest containing
 * root, "which project is a file in" by {@link projectOf}, and "is a root
 * still in the workspace" by {@link isRootOpen}.
 */
import * as path from 'node:path';

/**
 * Comparison key of [p]: absolute, and case-folded on Windows, where
 * `D:\App` and `d:\app` are the same folder. VS Code, `findProjectRootIn`
 * and `path.join` do not agree on drive-letter case, so raw string equality
 * would split one root into two entries.
 */
export function pathKey(p: string): string {
  const resolved = path.resolve(p);
  return process.platform === 'win32' ? resolved.toLowerCase() : resolved;
}

/** True when [child] is [parent] or lies below it. */
export function isInside(child: string, parent: string): boolean {
  const rel = path.relative(pathKey(parent), pathKey(child));
  // `..` alone or `../x` leaves the parent; an absolute result means another
  // drive. A sibling named `..foo` is still inside, hence the separator test.
  if (rel === '..' || rel.startsWith(`..${path.sep}`)) return false;
  return !path.isAbsolute(rel);
}

/**
 * The item of [items] whose path (via [pathOf]) contains [p] most
 * specifically; undefined when none contains it.
 */
export function deepestContaining<T>(p: string, items: readonly T[], pathOf: (item: T) => string): T | undefined {
  let best: T | undefined;
  let bestLength = -1;
  for (const item of items) {
    const key = pathKey(pathOf(item));
    // Longer key among containing paths = deeper folder (they share a prefix).
    if (key.length > bestLength && isInside(p, key)) {
      best = item;
      bestLength = key.length;
    }
  }
  return best;
}

/**
 * True while some open workspace folder ([folders]) contains [p]. The one
 * test for "is this root still part of the workspace": a run's result is
 * published, a root's results are kept after a folder removal, and a manual
 * run goes ahead only while it holds.
 *
 * Bug fixes: the previous rule compared the deepest owning folder before and
 * after, so adding a nested folder mid-run (a new, deeper owner) discarded
 * the run as if its folder had left, and removing a nested folder dropped a
 * project the outer folder still contained. Containment is all that matters.
 *
 * It also keeps nested roots consistent: a folder containing a root contains
 * every root nested in it, so a nested root is never dropped while a root
 * containing it is kept.
 */
export function isRootOpen(p: string, folders: readonly string[]): boolean {
  return folders.some((f) => isInside(p, f));
}

/**
 * The Dart project that owns [fsPath]: the nearest directory at or above
 * the file's own directory that [isProject] accepts, searched only while the
 * directory is inside an open folder ([folders]). Walking up passes through
 * every containing workspace folder from the deepest to the outermost, so a
 * nested folder without a pubspec.yaml resolves to the project around it.
 *
 * The single "which project is this file in" rule: the project found always
 * contains the file, so a run for it audits the file (see
 * `chooseAuditRoot`, which says so when no project contains the file).
 */
export function projectOf(fsPath: string, folders: readonly string[], isProject: (dir: string) => boolean): string | undefined {
  let dir = path.dirname(fsPath);
  while (isRootOpen(dir, folders)) {
    if (isProject(dir)) return dir;
    const parent = path.dirname(dir);
    // Filesystem root reached (a folder opened at a drive root): stop.
    if (parent === dir) return undefined;
    dir = parent;
  }
  return undefined;
}

/** A workspace folder as the label needs it (`vscode.WorkspaceFolder` shape). */
export interface NamedFolder {
  readonly name: string;
  readonly fsPath: string;
}

/**
 * Short name of [root] for messages and the folder pick: its workspace
 * folder's display name when the root is that folder, else that name plus
 * the path below it (`ClientA/app`).
 *
 * Bug fix: a project inside its folder was labeled by its directory name
 * alone, so `ClientA/app` and `ClientB/app` both read "app" and a message
 * could not say which project it was about.
 */
export function folderLabel(root: string, folders: readonly NamedFolder[]): string {
  const owner = deepestContaining(root, folders, (f) => f.fsPath);
  // Outside every open folder (it just left the workspace): only the full
  // path names it. Two open folders can also share a display name; the
  // full path is then the only label that tells them apart.
  if (!owner || folders.filter((f) => f.name === owner.name).length > 1) return root;
  // The root is the folder itself: its display name says it all.
  if (pathKey(owner.fsPath) === pathKey(root)) return owner.name;
  // `/` joins path segments, not words, so no translation is involved.
  return [owner.name, ...path.relative(owner.fsPath, root).split(path.sep)].join('/');
}
