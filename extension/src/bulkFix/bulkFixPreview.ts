/**
 * Turns accepted bulk-fix candidates into a Refactor Preview edit, and
 * writes the plain-text report behind the "Show Details" button.
 *
 * Why the Refactor Preview: every entry carries
 * `WorkspaceEditEntryMetadata.needsConfirmation: true`, which makes
 * `workspace.applyEdit` open VS Code's own "Refactor Preview" tab in the
 * bottom panel instead of applying at once. That tab already is the
 * checkable tree the user asked for (per-file and per-category checkboxes,
 * diff on click, Apply / Discard), so no custom webview is needed.
 *
 * Grouping: the preview's "Group Changes By Type" view groups entries by the
 * metadata `label`, so the label is the rule name — a per-line label would
 * make every fix its own group. File and line therefore appear as the file
 * node and the edited source line in the tree, and as `path:line` in the
 * details report.
 */

import * as path from 'node:path';
import * as vscode from 'vscode';
import { l10n } from '../i18n/runtime';
import { groupByRule, type RuleGroup } from './bulkFixModel';
import type { BulkFixCandidate, BulkFixSkip, WireRange } from './bulkFixTypes';

/** Wire URI -> vscode Uri via fsPath, so both drive-letter spellings land on one document. */
export function toVsUri(uri: string): vscode.Uri {
  return vscode.Uri.file(vscode.Uri.parse(uri).fsPath);
}

/** Wire range -> vscode Range. */
function toVsRange(r: WireRange): vscode.Range {
  return new vscode.Range(r.start.line, r.start.character, r.end.line, r.end.character);
}

/**
 * Builds the WorkspaceEdit for [candidates]. Every entry needs confirmation,
 * which is what routes `applyEdit` through the Refactor Preview.
 */
export function buildPreviewEdit(candidates: readonly BulkFixCandidate[]): vscode.WorkspaceEdit {
  const edit = new vscode.WorkspaceEdit();
  const icon = new vscode.ThemeIcon('lightbulb-autofix');
  for (const group of groupByRule(candidates)) {
    for (const c of group.candidates) {
      // label = category (rule); description = the fix title for that group.
      const metadata: vscode.WorkspaceEditEntryMetadata = {
        needsConfirmation: true,
        label: group.rule,
        description: c.title,
        iconPath: icon,
      };
      for (const e of c.edits) {
        edit.replace(toVsUri(e.uri), toVsRange(e.range), e.newText, metadata);
      }
    }
  }
  return edit;
}

/** `relative/path.dart:12` for a finding, relative to the workspace when possible. */
export function locationText(uri: string, line: number): string {
  const fsPath = vscode.Uri.parse(uri).fsPath;
  const rel = vscode.workspace.asRelativePath(fsPath, false);
  return `${rel.split(path.sep).join('/')}:${line}`;
}

/** Plain-language text for a skip reason. */
export function reasonText(reason: BulkFixSkip['reason']): string {
  return l10n(`bulkFix.reason.${reason}`);
}

/**
 * Writes the full run report to [channel]: every fix offered (grouped by
 * rule, with `path:line` and title) and every skip with its reason. This is
 * where "skipped and why" is visible per finding; the notification only
 * carries totals.
 */
export function writeReport(
  channel: vscode.OutputChannel,
  scopeTitle: string,
  accepted: readonly BulkFixCandidate[],
  skipped: readonly BulkFixSkip[],
): void {
  channel.clear();
  channel.appendLine(scopeTitle);
  channel.appendLine('');
  channel.appendLine(l10n('bulkFix.details.offeredHeader', { count: String(accepted.length) }));
  for (const group of groupByRule(accepted)) writeGroup(channel, group);
  if (skipped.length === 0) return;
  channel.appendLine('');
  channel.appendLine(l10n('bulkFix.details.skippedHeader', { count: String(skipped.length) }));
  for (const s of skipped) {
    channel.appendLine(
      l10n('bulkFix.details.skipLine', {
        location: locationText(s.uri, s.line),
        rule: s.rule,
        reason: reasonText(s.reason),
      }),
    );
  }
}

/** One rule's block in the report. */
function writeGroup(channel: vscode.OutputChannel, group: RuleGroup): void {
  const count = String(group.candidates.length);
  // Rules with several fixes say which one a bulk run used.
  const header =
    group.alternatives > 1
      ? l10n('bulkFix.details.ruleLineAlternatives', {
          rule: group.rule,
          count,
          alternatives: String(group.alternatives),
        })
      : l10n('bulkFix.details.ruleLine', { rule: group.rule, count });
  channel.appendLine(header);
  for (const c of group.candidates) {
    channel.appendLine(l10n('bulkFix.details.fixLine', { location: locationText(c.uri, c.line), title: c.title }));
  }
}
