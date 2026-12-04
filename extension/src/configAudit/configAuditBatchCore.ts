/**
 * Rules behind "Re-check all folders" (one config audit per Dart project of
 * a multi-root workspace), kept free of `vscode` so they are unit-tested
 * under plain mocha: which projects the batch audits, how the batch waits
 * for each project's run, and how the per-project results add up.
 *
 * The batch does not run anything itself: every project goes through the
 * shared {@link ConfigAuditScheduler}, so a batch never overlaps another run
 * and a project already waiting is run once.
 */
import { uniqueRoots } from './configAuditDecisions';
import { deepestContaining, isRootOpen, pathKey } from './configAuditPaths';

/**
 * Public command (package.json, command catalog, Actions sidebar row). Kept
 * in this `vscode`-free module so the sidebar imports it without the runner.
 */
export const RUN_ALL_COMMAND = 'saropaLints.runConfigAuditAllFolders';

/**
 * Context key (package.json `enablement` and the banner button): true while
 * any open folder holds a Dart project, unlike `saropaLints.isDartProject`,
 * which looks at the first folder only.
 */
export const HAS_PROJECT_CONTEXT = 'saropaLints.configAudit.hasProject';

/** Why a project of the batch was not audited. */
export type NotRunReason = 'cancelled' | 'disabled' | 'removed';

/**
 * How one project of the batch ended; what the batch summary reports.
 * `findingFiles` holds each finding's absolute file path (one entry per
 * finding), so {@link ownFindingsOnly} can attribute nested projects' files.
 */
export type RootSettlement =
  | { readonly kind: 'checked'; readonly findings: number; readonly skipped: number; readonly findingFiles: readonly string[] }
  | { readonly kind: 'failed'; readonly message: string }
  | { readonly kind: 'notRun'; readonly reason: NotRunReason };

/** Projects a batch audits, and the folders that hold none. */
export interface BatchRoots {
  /** Each project once, in workspace-folder order. */
  readonly roots: readonly string[];
  /** Open folders with no project of their own and inside no project found. */
  readonly noProject: readonly string[];
}

/**
 * Projects of [folders], by the same one-level rule ([projectRootIn]) the
 * manual run's folder pick uses, so both offer the same projects. Two
 * folders resolving to one project audit it once. A folder with no project
 * is reported, unless it is nested inside a project found (that project's
 * run already covers its files, so calling it "no project" would mislead).
 */
export function discoverBatchRoots(
  folders: readonly string[],
  projectRootIn: (folder: string) => string | undefined,
): BatchRoots {
  // One lookup per folder: it touches the disk, and the sidebar calls this on every rebuild.
  const found = folders.map((f) => projectRootIn(f));
  const roots = uniqueRoots(found);
  const noProject = folders.filter((f, i) => found[i] === undefined && !isRootOpen(f, roots));
  return { roots, noProject };
}

/**
 * Promises a batch awaits, one per project, settled by the next clicked
 * (manual or batch) run of that project, or by whatever dropped it.
 *
 * Settling by root, not by request, keeps the batch correct when someone
 * else's request takes over its place in the queue: a "Check Config Files"
 * click on a waiting project replaces the batch request, and its run still
 * answers the batch. Several waiters on one root (two batches) all settle.
 */
export class BatchWaiters {
  private readonly waiting = new Map<string, Array<(s: RootSettlement) => void>>();
  private batchActive = false;

  /**
   * Claims the one batch slot; false while another batch holds it. Bug fix:
   * two batches shared queue entries, so cancelling one dropped and reported
   * the other's waiting projects as canceled. One batch at a time.
   */
  begin(): boolean {
    if (this.batchActive) return false;
    this.batchActive = true;
    return true;
  }

  /** Frees the batch slot; called once the batch that claimed it has ended. */
  end(): void {
    this.batchActive = false;
  }

  /** Resolves when [root] settles; register before requesting its run. */
  wait(root: string): Promise<RootSettlement> {
    return new Promise((resolve) => {
      const key = pathKey(root);
      this.waiting.set(key, [...(this.waiting.get(key) ?? []), resolve]);
    });
  }

  /** Settles every waiter of [root]; a root nobody waits for is ignored. */
  settle(root: string, settlement: RootSettlement): void {
    const key = pathKey(root);
    const resolvers = this.waiting.get(key);
    // Deleted first: a resolver that re-enters (a new wait) gets a fresh slot.
    this.waiting.delete(key);
    resolvers?.forEach((resolve) => resolve(settlement));
  }

  /** Settles every waiting root [match] accepts (folder removed, feature off). */
  settleWhere(match: (root: string) => boolean, settlement: RootSettlement): void {
    // Keys are path keys, which are absolute paths themselves.
    for (const key of [...this.waiting.keys()]) {
      if (match(key)) this.settle(key, settlement);
    }
  }
}

/** One project's line in the batch summary. */
export interface BatchEntry {
  readonly root: string;
  readonly label: string;
  readonly settlement: RootSettlement;
}

/**
 * [entries] with each checked project counting only the findings in files
 * it owns: the deepest root containing the file among [resultRoots] (roots
 * with results) and the checked roots. Same rule that decides which root's
 * findings a file shows in Problems.
 *
 * Bug fix: an outer project's audit also reads a nested project's files, so
 * the nested files' findings were counted for both projects in the summary.
 */
export function ownFindingsOnly(entries: readonly BatchEntry[], resultRoots: readonly string[]): BatchEntry[] {
  const owners = [...resultRoots, ...entries.filter((e) => e.settlement.kind === 'checked').map((e) => e.root)];
  return entries.map((entry) => {
    const s = entry.settlement;
    if (s.kind !== 'checked') return entry;
    const key = pathKey(entry.root);
    const owned = s.findingFiles.filter((f) => pathKey(deepestContaining(f, owners, (r) => r) ?? f) === key);
    return { ...entry, settlement: { ...s, findings: owned.length, findingFiles: owned } };
  });
}

/** What the summary toast says, counted from the entries. */
export interface BatchTally {
  readonly total: number;
  readonly checked: number;
  readonly findings: number;
  readonly failed: readonly BatchEntry[];
  readonly notRun: readonly BatchEntry[];
}

/** Adds up [entries] for the summary toast. */
export function tallyBatch(entries: readonly BatchEntry[]): BatchTally {
  let findings = 0;
  for (const e of entries) {
    if (e.settlement.kind === 'checked') findings += e.settlement.findings;
  }
  return {
    total: entries.length,
    checked: entries.filter((e) => e.settlement.kind === 'checked').length,
    findings,
    failed: entries.filter((e) => e.settlement.kind === 'failed'),
    notRun: entries.filter((e) => e.settlement.kind === 'notRun'),
  };
}
