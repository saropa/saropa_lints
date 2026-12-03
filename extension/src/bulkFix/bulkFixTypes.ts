/**
 * Types for the "Fix All" (bulk quick fix) feature.
 *
 * The wire types mirror `lib/src/bulk_fix/bulk_fix_lsp_json.dart` (the
 * language server side); change both together. The provider interface is
 * engine-neutral on purpose: saropa_lints fixes come from the LSP server
 * today, and native `dart fix` fixes can be added later as a second
 * provider without touching the prompt, progress, preview or report code.
 */

import type { ScanProgressSnapshot } from '../scanProgressMath';

/** Zero-based LSP position. */
export interface WirePosition {
  readonly line: number;
  readonly character: number;
}

/** Zero-based LSP range. */
export interface WireRange {
  readonly start: WirePosition;
  readonly end: WirePosition;
}

/** One text edit of a fix; `uri` may differ from the finding's file. */
export interface WireEdit {
  readonly uri: string;
  readonly range: WireRange;
  readonly newText: string;
}

/** The one fix chosen for one finding (first working fix of the rule). */
export interface BulkFixCandidate {
  /** Producer tag: `saropa_lints` today; `dart` for native fixes later. */
  readonly source: string;
  readonly rule: string;
  /** File holding the finding. */
  readonly uri: string;
  /** 1-based line of the finding. */
  readonly line: number;
  readonly column: number;
  readonly title: string;
  /** How many fixes the rule offers; above 1 means the first was used. */
  readonly alternatives: number;
  readonly edits: readonly WireEdit[];
}

/** Why a fixable finding was not offered. */
export type BulkFixSkipReason = 'overlap' | 'fixFailed' | 'unsavedBuffer' | 'unresolved';

/** A fixable finding that was not offered, with the reason. */
export interface BulkFixSkip {
  readonly rule: string;
  readonly uri: string;
  readonly line: number;
  readonly reason: BulkFixSkipReason;
}

/** Response of `saropa/bulkFixSummary`. */
export interface BulkFixSummary {
  /** False while the analyzer warms up; counts are absent then. */
  readonly ready: boolean;
  readonly fixes?: number;
  /** URIs of files holding at least one fixable finding. */
  readonly files?: readonly string[];
  readonly byRule?: Readonly<Record<string, number>>;
  /** Findings in scope whose rule has no quick fix. */
  readonly withoutFix?: number;
  /** Files the server holds results for (coverage of a workspace run). */
  readonly analyzedFiles?: number;
}

/** Response of `saropa/bulkFixCollect`. */
export interface BulkFixCollectResult {
  readonly ready: boolean;
  readonly candidates: readonly BulkFixCandidate[];
  readonly skipped: readonly BulkFixSkip[];
}

/** What a run covers. `uri` is set for the file scope, `rule` for the rule scope. */
export type BulkFixScope =
  | { readonly kind: 'workspace' }
  | { readonly kind: 'file'; readonly uri: string; readonly fileName: string }
  | { readonly kind: 'rule'; readonly rule: string };

/**
 * Why a provider cannot run. `off` = engine not running; `outdated` = engine
 * running but too old for bulk fixes.
 */
export type BulkFixAvailability = 'ready' | 'off' | 'outdated';

/** Minimal cancellation shape, so providers stay testable without vscode. */
export interface CancellationLike {
  readonly isCancellationRequested: boolean;
}

/**
 * A source of bulk fixes. The orchestrator asks for a summary first (for
 * the confirmation prompt), then collects in file batches so it can show
 * progress and stop between batches when the user cancels.
 */
export interface BulkFixProvider {
  /** Producer tag matching {@link BulkFixCandidate.source}. */
  readonly source: string;
  availability(): BulkFixAvailability;
  /**
   * Progress of the provider's own background scan, when it has one. A run
   * started mid-scan covers only the files scanned so far, and the prompt
   * says so instead of presenting a partial count as complete.
   */
  scanProgress?(): ScanProgressSnapshot | undefined;
  summarize(scope: BulkFixScope): Promise<BulkFixSummary>;
  collect(
    uris: readonly string[],
    scope: BulkFixScope,
    token?: CancellationLike,
  ): Promise<BulkFixCollectResult>;
}
