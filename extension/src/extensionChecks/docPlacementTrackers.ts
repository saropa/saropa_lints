/**
 * Decides whether a reference in a finish report points at a live tracker: an
 * existing markdown file inside the workspace, under the open-issues
 * directory or `plans/` of the workspace or of the document's own package,
 * not archived, not stated closed, and not the report itself. The existence check is injected so
 * the rules can be tested without a file system.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';
import { HISTORY_SEGMENT, PLANS_DIR } from './docConventions';
import { matchesArchiveGlob } from './docPlacementGlob';

/** Answers whether one referenced path is a live tracker. */
export type TrackerLookup = (reference: string) => boolean;

/** Used when references cannot be resolved: nothing counts, so sections stay flagged. */
export const NO_TRACKERS: TrackerLookup = () => false;

const URL_TEXT = /\b[a-z][a-z0-9+.-]*:\/\/[^\s)>\]`]*/gi;
/** A bare path. The lookbehind stops a match starting inside `my%20plan.md` or another longer token. */
const BARE_PATH = /(?<![%\w./-])[\w./-]+\.md(?![\w%-]|\.\w)/g;
/** A markdown link target (optionally `<…>`, with an optional title) or an inline code span. */
const QUOTED = /\]\(\s*(?:<([^>\n]*)>|([^)\n"]*?))(?:\s+"[^"\n]*")?\s*\)|`([^`\n]+)`/g;
const MARKDOWN_FILE = /^(.*?\.md)(?:#.*)?$/;

/** `%20` and friends decoded; a malformed escape leaves the text as written. */
function decoded(target: string): string {
  try {
    return decodeURIComponent(target);
  } catch {
    return target;
  }
}

/**
 * The paths one link target or code span names. It is read whole, so a path may
 * contain spaces. A span with spaces may also be a command line, so the paths
 * with a folder inside it count too; a lone trailing word of a file name does not.
 */
function quotedPaths(content: string, isLink: boolean): string[] {
  const text = (isLink ? decoded(content) : content).trim().replaceAll('\\', '/');
  const whole = MARKDOWN_FILE.exec(text)?.[1];
  if (!text.includes(' ')) return whole ? [whole] : (text.match(BARE_PATH) ?? []);
  const inner = isLink ? [] : (text.match(BARE_PATH) ?? []).filter((found) => found.includes('/'));
  return whole ? [whole, ...inner] : inner;
}

/** Markdown file paths written in `text`. URLs are removed first: a web address tracks nothing here. */
export function markdownReferences(text: string): string[] {
  const found: string[] = [];
  const rest = text.replace(URL_TEXT, ' ').replace(QUOTED, (_all, angled, target, span) => {
    found.push(...quotedPaths(angled ?? target ?? span, span === undefined));
    // The link label before a target stays in the text; the consumed part must not be read twice.
    return span === undefined ? '] ' : ' ';
  });
  return [...found, ...(rest.replaceAll('\\', '/').match(BARE_PATH) ?? [])];
}

/** Accepts the spellings a user may type: `./bugs/`, `bugs\\`, `/bugs`. */
function normalizeDir(dir: string): string {
  return dir.trim().replaceAll('\\', '/').replace(/^(\.?\/)+/, '').replace(/\/+$/, '');
}

/** Files whose presence marks the top of a package. */
const PACKAGE_MARKERS = ['pubspec.yaml', 'package.json'];

/** The file system as the tracker rules see it; injected so they can be tested without one. */
export interface TrackerFiles {
  isFile(fsPath: string): boolean;
  /** Contents of an existing file, or `undefined` when it cannot be read. */
  read(fsPath: string): string | undefined;
}

export const DISK: TrackerFiles = {
  isFile: (fsPath) => {
    try {
      return fs.statSync(fsPath).isFile();
    } catch {
      return false;
    }
  },
  read: (fsPath) => {
    try {
      return fs.readFileSync(fsPath, 'utf8').replace(/^\uFEFF/, '');
    } catch {
      return undefined;
    }
  },
};

export interface TrackerScope {
  docPath: string;
  /** Workspace folder of the document; without one nothing is "inside the workspace". */
  rootPath: string | undefined;
  openIssuesDir: string;
  /** Files matching this are closed work and cannot track anything. */
  archiveGlob: string;
  /** True when a tracker's text states that it is itself closed. */
  isClosed(text: string): boolean;
}

/** Forward-slash path of `target` below `base`; outside paths start with `..`. */
function below(base: string, target: string): string {
  return path.relative(base, target).replaceAll('\\', '/');
}

/** Nearest folder holding a package marker, from the document up to the workspace root. */
function packageRoot(docPath: string, rootPath: string, files: TrackerFiles): string {
  let folder = path.dirname(docPath);
  // A path on another drive never becomes relative, so reaching the file system root also ends the walk.
  while (below(rootPath, folder) && !below(rootPath, folder).startsWith('..') && path.dirname(folder) !== folder) {
    if (PACKAGE_MARKERS.some((marker) => files.isFile(path.join(folder, marker)))) return folder;
    folder = path.dirname(folder);
  }
  return rootPath;
}

/** Whether a resolved path may serve as a tracker for this document. */
function liveTrackerTest(scope: TrackerScope, bases: string[], files: TrackerFiles): (target: string) => boolean {
  const { docPath, rootPath = '', archiveGlob } = scope;
  // An empty or "." directory would make every path a tracker, so it is dropped.
  const dirs = [normalizeDir(scope.openIssuesDir), PLANS_DIR].filter((dir) => dir && dir !== '.');
  return (target) => {
    // A report naming itself would otherwise vouch for its own open items.
    if (path.relative(docPath, target) === '') return false;
    const inWorkspace = below(rootPath, target);
    if (inWorkspace.startsWith('..') || path.isAbsolute(inWorkspace)) return false;
    if (!bases.some((base) => dirs.some((dir) => below(base, target).startsWith(`${dir}/`)))) return false;
    const archived = inWorkspace.toLowerCase().split('/').includes(HISTORY_SEGMENT) || matchesArchiveGlob(target, archiveGlob);
    if (archived || !files.isFile(target)) return false;
    const text = files.read(target);
    return text !== undefined && !scope.isClosed(text);
  };
}

/**
 * Builds the lookup for one document. A reference is tried from the workspace
 * root, from the document's package root and, unless it starts with `/`, from
 * the document's folder.
 */
export function createTrackerLookup(scope: TrackerScope, files: TrackerFiles = DISK): TrackerLookup {
  const { docPath, rootPath } = scope;
  if (!rootPath) return NO_TRACKERS;
  const bases = [...new Set([rootPath, packageRoot(docPath, rootPath, files)])];
  const isLive = liveTrackerTest(scope, bases, files);
  return (reference) => {
    const fromBases = bases.some((base) => isLive(path.resolve(base, reference.replace(/^\/+/, ''))));
    return fromBases || (!reference.startsWith('/') && isLive(path.resolve(path.dirname(docPath), reference)));
  };
}
