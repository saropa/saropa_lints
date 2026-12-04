/**
 * Config-audit results kept per audited project root, with the rule that
 * decides which root's findings a file shows. Free of `vscode` so the
 * multi-root rules are unit tested under plain mocha; the store renders
 * what this index answers.
 *
 * Bug fix: the store held one root at a time, so auditing a second
 * workspace folder wiped the first folder's squiggles and quick fixes, and
 * two debounced saves in different folders left only the last folder's
 * results.
 *
 * Nested roots: an outer project's CLI run also discovers ARB files inside a
 * nested project, so both roots can report the same file. A file shows the
 * findings of the deepest root that has results (its own project), never
 * both; an outer run therefore cannot double-report or clear a nested
 * root's files. Removing a root removes every root containing it as well,
 * so an outer root's hidden (possibly stale) copies never resurface.
 */
import type { ConfigAuditReport } from './configAuditContract';
import { deepestContaining, isInside, pathKey } from './configAuditPaths';

/** What the index needs from a per-file entry: where the file is. */
export interface IndexedFileEntry {
  /** Absolute path of the file the entry describes. */
  readonly fsPath: string;
}

/** One root's latest completed run. */
export interface RootResults<E extends IndexedFileEntry> {
  /** The root as the run was given it (used to resolve relative paths). */
  readonly root: string;
  readonly report: ConfigAuditReport;
  /** Per-file entries keyed by {@link pathKey}. */
  readonly files: Map<string, E>;
}

/** Results of every audited root; each mutation returns the files to re-render. */
export class ConfigAuditRootIndex<E extends IndexedFileEntry> {
  private readonly byRoot = new Map<string, RootResults<E>>();

  /** [root]'s results, if it has completed a run. */
  get(root: string): RootResults<E> | undefined {
    return this.byRoot.get(pathKey(root));
  }

  /** Every root with results. */
  all(): RootResults<E>[] {
    return [...this.byRoot.values()];
  }

  /**
   * Replaces [root]'s results only; other roots keep theirs. Returns every
   * file whose shown findings may change: the files any root reported under
   * [root] before (stale ones must clear, outer roots' ones may now be
   * hidden) plus the new run's files.
   */
  replace(root: string, report: ConfigAuditReport, entries: readonly E[]): string[] {
    const affected = this.filesInside(root);
    const files = new Map(entries.map((e): [string, E] => [pathKey(e.fsPath), e]));
    this.byRoot.set(pathKey(root), { root, report, files });
    return unique([...affected, ...entries.map((e) => e.fsPath)]);
  }

  /**
   * Drops [root]'s results and those of every root containing it; returns
   * the files to re-render (see {@link replace}) and the roots dropped.
   *
   * Bug fix: dropping a nested root let an outer root's hidden entries for
   * its files show again, but saves inside the nested root re-ran only the
   * nested root, so those entries could be far older than the text (stale
   * squiggles). An outer root's hidden entries are never shown again; the
   * outer root goes too, and the caller re-runs it if it is still open.
   */
  remove(root: string): { files: string[]; roots: string[] } {
    const dropped = this.all().filter((r) => isInside(root, r.root));
    const files = unique(dropped.flatMap((r) => this.filesInside(r.root)));
    for (const r of dropped) this.byRoot.delete(pathKey(r.root));
    return { files, roots: dropped.map((r) => r.root) };
  }

  /** Drops everything; returns every file that showed findings. */
  clear(): string[] {
    const affected = unique(this.all().flatMap((r) => [...r.files.values()].map((e) => e.fsPath)));
    this.byRoot.clear();
    return affected;
  }

  /** The root whose findings [fsPath] shows: the deepest root with results containing it. */
  ownerOf(fsPath: string): RootResults<E> | undefined {
    return deepestContaining(fsPath, this.all(), (r) => r.root);
  }

  /** The shown entry for [fsPath]; a clean file of its owner has none, even if an outer root reported it. */
  entryFor(fsPath: string): E | undefined {
    return this.ownerOf(fsPath)?.files.get(pathKey(fsPath));
  }

  /**
   * Swaps [expected] for [next] only while [expected] is still the shown
   * entry of its file. False when a newer run replaced it in between (an
   * applied fix awaits the editor), so an old finding is never removed from,
   * nor old edits used to shift, the newer run's diagnostics.
   */
  updateEntry(expected: E, next: E): boolean {
    const owner = this.ownerOf(expected.fsPath);
    const key = pathKey(expected.fsPath);
    if (!owner || owner.files.get(key) !== expected) return false;
    owner.files.set(key, next);
    return true;
  }

  /** Files any root reported at or below [root]. */
  private filesInside(root: string): string[] {
    const out: string[] = [];
    for (const results of this.byRoot.values()) {
      for (const entry of results.files.values()) {
        if (isInside(entry.fsPath, root)) out.push(entry.fsPath);
      }
    }
    return out;
  }
}

/** [paths] without duplicates (by {@link pathKey}), first spelling kept. */
function unique(paths: readonly string[]): string[] {
  const seen = new Map<string, string>();
  for (const p of paths) {
    const key = pathKey(p);
    if (!seen.has(key)) seen.set(key, p);
  }
  return [...seen.values()];
}
