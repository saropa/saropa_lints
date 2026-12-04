/**
 * Decisions behind config-audit runs, kept free of `vscode` so they are unit
 * tested under plain mocha: which project folder a run audits (multi-root),
 * whether a save starts a run, and how an unattended (save-triggered) run spawns the CLI.
 *
 * The controller and runner gather VS Code facts (workspace folder of a URI,
 * settings, the `autoProjectToolSpawn` result) and pass them in; nothing here
 * reads global state.
 */
import * as path from 'node:path';
import { isConfigAuditTarget } from './configAuditContract';
import { deepestContaining, isRootOpen, pathKey, projectOf } from './configAuditPaths';
import type { AuditedRoot } from './configAuditSnapshot';
import type { ConfigAuditTrigger } from './configAuditScheduler';

/** Workspace lookups the root choice needs, injected by the controller. */
export interface AuditRootLookup {
  /** Every workspace folder path, in workspace order. */
  readonly folders: () => readonly string[];
  /** True when [dir] is a project root: it has pubspec.yaml, or it owns the results shown now. */
  readonly isProject: (dir: string) => boolean;
  /** Dart project root at or one level inside [folder], if it has one. */
  readonly projectRootIn: (folder: string) => string | undefined;
}

/**
 * Where a manual run goes: one project root, a choice the user must make
 * between several, or nowhere (no folder holds a Dart project). A pick
 * carries [outside] when it is asked because that file is in no project.
 */
export type AuditRootChoice =
  | { readonly kind: 'root'; readonly root: string }
  | { readonly kind: 'pick'; readonly roots: readonly string[]; readonly outside?: string }
  | { readonly kind: 'none' };

/**
 * Project root for a run about the file at [fsPath] (the clicked file, else
 * the active editor's): the project containing it ({@link projectOf}).
 * Without one, the projects of the open folders are the candidates: one is
 * used directly, several are a pick. An audited file type (settings.json,
 * launch.json, ARB) in an open folder but in no project is always a pick
 * that says so, because no candidate's run checks that file.
 *
 * Bug fixes: every run used the first workspace folder; then the file's
 * folder's project was used even when it did not contain the file (a
 * `.vscode/settings.json` next to a project one level down audited the
 * project and never the file), and a nested folder without a pubspec.yaml
 * fell back to an unrelated folder instead of the project around it.
 */
export function chooseAuditRoot(fsPath: string | undefined, lookup: AuditRootLookup): AuditRootChoice {
  const folders = lookup.folders();
  const own = fsPath === undefined ? undefined : projectOf(fsPath, folders, lookup.isProject);
  if (own !== undefined) return { kind: 'root', root: own };
  const roots = uniqueRoots(folders.map((f) => lookup.projectRootIn(f)));
  if (roots.length === 0) return { kind: 'none' };
  // An unrelated active editor (README, a file outside the workspace)
  // says nothing about the target, so only audited file types are flagged.
  if (fsPath !== undefined && isRootOpen(fsPath, folders) && isAuditedFileType(fsPath)) {
    return { kind: 'pick', roots, outside: fsPath };
  }
  return roots.length === 1 ? { kind: 'root', root: roots[0] } : { kind: 'pick', roots };
}

/** True for the file types the audit reads, judged by name and parent directory only. */
function isAuditedFileType(fsPath: string): boolean {
  // Relative to the grandparent, `.vscode/settings.json` keeps its `.vscode/`.
  return isConfigAuditTarget(path.relative(path.dirname(path.dirname(fsPath)), fsPath), []);
}

/** What a finished run's result is used for. */
export type RunDisposition = 'show' | 'disabled' | 'removed';

/**
 * What happens to a finished run: shown (and published when ok), or
 * discarded because the feature was turned off or no open folder contains
 * the root any more ([rootOpen], {@link isRootOpen}).
 *
 * Bug fix: a run finishing after the feature was turned off published
 * nothing but still showed its findings toast; it now gets its own
 * "discarded, turned off" note.
 */
export function runDisposition(enabled: boolean, rootOpen: boolean): RunDisposition {
  if (!enabled) return 'disabled';
  return rootOpen ? 'show' : 'removed';
}

/**
 * Defined roots of [roots], each once (two folders can resolve to one
 * project). Shared with the all-folders batch so both dedupe alike.
 */
export function uniqueRoots(roots: readonly (string | undefined)[]): string[] {
  const out: string[] = [];
  for (const root of roots) {
    if (root !== undefined && !out.some((r) => pathKey(r) === pathKey(root))) out.push(root);
  }
  return out;
}

/** What the save hook knows about one saved file. */
export interface SavedFile {
  readonly scheme: string;
  readonly fsPath: string;
}

/** State the save hook consults, gathered by the controller. */
export interface SaveRunState {
  readonly enabled: boolean;
  readonly runOnSave: boolean;
  /** Roots that completed a run this session, with what each scanned. */
  readonly audited: readonly AuditedRoot[];
}

/**
 * Project root a save of [file] should re-audit, or undefined for no run:
 * the deepest root with results that contains the file, when the file can
 * change that root's result. Run-on-save only re-runs a root the user
 * already audited this session.
 *
 * The deepest root is the one whose findings the file shows (see
 * `ConfigAuditRootIndex`); an outer root also scanning a nested project's
 * ARB file would only produce findings that stay hidden, so it is not re-run
 * for that save.
 *
 * Saves made by "Save and Run" go through here like any other save. Bug
 * fix: they used to be swallowed by one-shot tokens, which leaked when a
 * save rejected or fired no event (eating the user's next real save) and,
 * when the manual run was refused, left nothing to re-audit the saved text.
 * They now request a debounced save run like any save; the manual request
 * that follows cancels that pending run for its root (see
 * `ConfigAuditScheduler.requestManual`), so one run still covers both.
 */
export function rootForSave(file: SavedFile, state: SaveRunState): string | undefined {
  if (file.scheme !== 'file' || !state.enabled || !state.runOnSave) return undefined;
  const owner = deepestContaining(file.fsPath, state.audited, (a) => a.root);
  if (!owner) return undefined;
  return isConfigAuditTarget(path.relative(owner.root, file.fsPath), owner.filesScanned) ? owner.root : undefined;
}

/**
 * True when [trigger] is a run nobody clicked, which must use the guarded
 * `autoProjectToolSpawn` path (FVM pin check before `dart run`).
 */
export function isUnattended(trigger: ConfigAuditTrigger): boolean {
  return trigger === 'save';
}

/** `autoProjectToolSpawn`'s answer, structurally (keeps this module SDK-free). */
export type UnattendedTool =
  | { readonly ok: true; readonly spawn: { readonly command: string; readonly shell: boolean } }
  | { readonly ok: false; readonly reason: string };

/** How an unattended run spawns, or the localized reason it is skipped. */
export type UnattendedPlan =
  | { readonly skipped: string }
  | {
    readonly command: string;
    readonly args: readonly string[];
    readonly shell: boolean;
    /** Quoted args for the helper's ENOENT shell retry; null forbids it. */
    readonly fallbackArgs: string[] | null;
  };

/** Shell quoting and the localized "unsafe path" reason, injected. */
export interface UnattendedPlanDeps {
  readonly quote: (args: readonly string[]) => string[] | null;
  readonly unsafePathReason: () => string;
}

/**
 * Plan for an unattended run of the CLI with [args]. A guard refusal (FVM
 * pin not installed or mismatched) becomes a skip carrying the guard's own
 * reason; a shell spawn uses quoted args, and a path no quoting makes safe
 * is skipped rather than run through a shell.
 */
export function planUnattendedSpawn(
  tool: UnattendedTool,
  args: readonly string[],
  deps: UnattendedPlanDeps,
): UnattendedPlan {
  if (!tool.ok) return { skipped: tool.reason };
  const fallbackArgs = deps.quote(args);
  const runArgs = tool.spawn.shell ? fallbackArgs : args;
  if (!runArgs) return { skipped: deps.unsafePathReason() };
  return { command: tool.spawn.command, args: runArgs, shell: tool.spawn.shell, fallbackArgs };
}
