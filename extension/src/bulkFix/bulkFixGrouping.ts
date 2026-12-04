/**
 * Per-rule grouping of Fix All candidates and the rule-name helpers of the
 * rule scope. Split from bulkFixModel.ts to keep each file within the
 * 200-line limit. No `vscode` import, so all of it is unit-tested.
 */

import type { BulkFixCandidate } from './bulkFixTypes';

/** Accepted candidates of one rule, for the preview and the report. */
export interface RuleGroup {
  readonly rule: string;
  readonly source: string;
  readonly candidates: readonly BulkFixCandidate[];
  /** Largest alternative count seen; above 1 means "first fix used". */
  readonly alternatives: number;
}

/** Groups [candidates] by source and rule, sorted by rule name. */
export function groupByRule(candidates: readonly BulkFixCandidate[]): RuleGroup[] {
  const groups = new Map<string, BulkFixCandidate[]>();
  for (const c of candidates) {
    // Source in the key so a future native fix of a same-named rule stays apart.
    const key = `${c.source}\u0000${c.rule}`;
    // Push in place: the earlier spread copied the group per candidate,
    // quadratic for one rule with thousands of findings.
    let list = groups.get(key);
    if (!list) groups.set(key, (list = []));
    list.push(c);
  }
  return [...groups.values()]
    .map((list) => ({
      rule: list[0].rule,
      source: list[0].source,
      candidates: list,
      // reduce, not Math.max(...spread): spreading a very large group into
      // arguments can exceed the engine's argument limit and throw.
      alternatives: list.reduce((max, c) => Math.max(max, c.alternatives), 0),
    }))
    .sort((a, b) => a.rule.localeCompare(b.rule));
}

/** Number of rules in a summary's `byRule` map (0 when absent). */
export function ruleCount(byRule: Readonly<Record<string, number>> | undefined): number {
  return byRule ? Object.keys(byRule).length : 0;
}

/**
 * Rule name from a command argument: a plain string, or a Problems-panel
 * marker (`{ marker: { code, source } }`) when the finding is saropa_lints'.
 * Anything else falls back to the pick list.
 */
export function ruleFromArg(arg: unknown): string | undefined {
  if (typeof arg === 'string' && arg.length > 0) return arg;
  const marker = (arg as { marker?: { code?: unknown; source?: unknown } } | undefined)?.marker;
  if (!marker || marker.source !== 'saropa_lints') return undefined;
  const code = marker.code;
  if (typeof code === 'string') return code;
  const value = (code as { value?: unknown } | undefined)?.value;
  return typeof value === 'string' ? value : undefined;
}
