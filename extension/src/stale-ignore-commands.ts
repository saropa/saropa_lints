/**
 * VS Code commands for detecting and fixing stale `// ignore:` comments.
 *
 * Wraps `dart run saropa_lints:scan --find-stale-ignores` (detection) and
 * `--fix-stale-ignores` (auto-removal) behind command palette entries and
 * sidebar actions, publishing results as Problems-panel diagnostics so stale
 * ignores appear as squiggly lines on the offending comment lines. Stale
 * `// ignore_for_file:` entries are included, and ids that name no current
 * rule (aliases, unknown `saropa_lints/` ids) appear as Information
 * diagnostics without a fix. A CodeActionProvider offers a per-id quick fix
 * (`--only-stale-ignore`) plus a per-file one, scoped via the CLI's
 * `--files` flag so the removal logic stays in one place (the Dart fixer)
 * instead of being re-implemented in TypeScript.
 */
import * as crypto from 'node:crypto';
import * as fs from 'node:fs';
import * as path from 'node:path';
import * as vscode from 'vscode';
import { runProjectToolAsync, showToolRefusal, getSharedOutputChannel } from './setup';
import { getProjectRoot } from './projectRoot';
import { hasSaropaLintsDep } from './pubspecReader';
import { l10n } from './i18n/runtime';
// Shared path-segment helper — keeps 'reports'/'.saropa_lints' in one place.
import { saropaLintsDataPath } from './reportsPaths';
// Reusable concurrency guard — prevents concurrent CLI invocations.
import { createBusyGuard } from './commandGuards';

// ── Types matching the scan CLI's `--find-stale-ignores --format json` output ─

/** A single stale ignore entry from the scan CLI JSON output. */
interface StaleIgnoreEntry {
  filePath: string;
  commentLine: number;
  targetLine: number;
  ruleName: string;
  commentText: string;
  /**
   * `file` for a `// ignore_for_file:` entry (its rule fires nowhere in the
   * file), `line` for `// ignore:`. Optional: CLIs older than this field
   * omit it, and every entry they emit is line-level.
   */
  scope?: 'line' | 'file';
}

/**
 * An ignore id that names no current saropa_lints rule (a config alias, or
 * an unknown `saropa_lints/` id). Reported only: it suppresses nothing, and
 * an unprefixed one may belong to another analyzer, so it is never removed.
 */
interface UnknownIgnoreEntry {
  filePath: string;
  commentLine: number;
  scope: 'line' | 'file';
  id: string;
  kind: 'alias' | 'unknown';
  prefixed: boolean;
  /** Current rule id, when the id is a known alias (exact mapping). */
  replacement?: string;
  /** Closest current rule name for an unknown id (a hint, not exact). */
  suggestion?: string;
}

/** Top-level JSON envelope from `--find-stale-ignores --format json`. */
interface StaleIgnoreResult {
  version: number;
  staleIgnores: StaleIgnoreEntry[];
  /** Absent from CLIs older than the unknown-id audit. */
  unknownIgnores?: UnknownIgnoreEntry[];
  summary: {
    totalCount: number;
    byFile: Record<string, number>;
    byRule: Record<string, number>;
  };
}

/** One stale entry picked by the per-id quick fix (1-based comment line). */
interface StaleIgnoreTarget {
  line: number;
  rule: string;
}

/** Diagnostic source string — also the CodeActionProvider's filter key. */
const DIAGNOSTIC_SOURCE = 'Saropa Lints';

/**
 * Concurrency guard — all four stale-ignore commands share one guard so
 * two CLI processes never run against the same project root simultaneously.
 * The lazy l10n call ensures the message is resolved at display time (after
 * the extension's locale has loaded), not at import time.
 */
const withBusyGuard = createBusyGuard(
  () => l10n('staleIgnores.info.alreadyRunning'),
);

// Shared diagnostic collection so results persist until the next run or
// the extension deactivates. One collection for both find and fix — a fix
// run clears any prior find diagnostics as part of its success path.
let _diagnosticCollection: vscode.DiagnosticCollection | undefined;

/** Returns (or lazily creates) the shared diagnostic collection. */
function getDiagnosticCollection(): vscode.DiagnosticCollection {
  if (!_diagnosticCollection) {
    _diagnosticCollection = vscode.languages.createDiagnosticCollection('saropaStaleIgnores');
  }
  return _diagnosticCollection;
}

/**
 * Registers the stale-ignore commands and code action provider, and returns
 * the diagnostic collection so the caller can add it to
 * `context.subscriptions` for cleanup.
 */
export function registerStaleIgnoreCommands(
  context: vscode.ExtensionContext,
): vscode.DiagnosticCollection {
  const diags = getDiagnosticCollection();

  // Find stale ignores — detect and publish diagnostics for the whole project.
  context.subscriptions.push(
    vscode.commands.registerCommand('saropaLints.findStaleIgnores', () =>
      runFindStaleIgnores(),
    ),
  );

  // Fix stale ignores — confirm, auto-remove across the whole project.
  context.subscriptions.push(
    vscode.commands.registerCommand('saropaLints.fixStaleIgnores', () =>
      runFixStaleIgnores(),
    ),
  );

  // Sidebar-only merged action: finds first (so the confirm dialog can show
  // a real count), then fixes — replaces what used to be two separate
  // sidebar rows (Find, then Fix). The palette keeps the two commands above
  // separate since a palette user typing "find" or "fix" wants exactly one
  // of them, not a combined flow.
  context.subscriptions.push(
    vscode.commands.registerCommand('saropaLints.findAndFixStaleIgnores', () =>
      runFindAndFixStaleIgnores(),
    ),
  );

  // Fix stale ignores in a single file — no confirmation dialog, since this
  // is invoked from a lightbulb quick fix on one diagnostic rather than a
  // bulk sidebar/palette action. Lower blast radius (one file, already
  // visible to the user in the editor) justifies skipping the modal.
  context.subscriptions.push(
    vscode.commands.registerCommand(
      'saropaLints.fixStaleIgnoresInFile',
      (uri: vscode.Uri) => runFixStaleIgnoresInFile(uri),
    ),
  );

  // Per-id quick fix: removes only the one id the diagnostic names from the
  // one comment it sits on, leaving every other stale entry in the file for
  // the user to review. Same no-confirmation rationale as the per-file fix.
  context.subscriptions.push(
    vscode.commands.registerCommand(
      'saropaLints.fixStaleIgnoreEntry',
      (uri: vscode.Uri, line: number, rule: string) =>
        runFixStaleIgnoresInFile(uri, { line, rule }),
    ),
  );

  // Quick fix: offers "Fix stale ignores in this file" on each stale-ignore
  // diagnostic. Scoped to Dart files only, matching where these diagnostics
  // can appear.
  context.subscriptions.push(
    vscode.languages.registerCodeActionsProvider(
      { language: 'dart' },
      new StaleIgnoreCodeActionProvider(),
      { providedCodeActionKinds: [vscode.CodeActionKind.QuickFix] },
    ),
  );

  return diags;
}

// ── Find stale ignores (whole project) ──────────────────────────────────────

/**
 * Runs the scan CLI with `--find-stale-ignores --format json`, parses the
 * output, and publishes diagnostics on the stale ignore comment lines.
 * Wrapped in a progress notification so the user sees activity during the
 * (potentially long) scan.
 */
async function runFindStaleIgnores(): Promise<void> {
  await withBusyGuard(async () => {
    const root = getWorkspaceRootOrError();
    if (!root) return;
    if (!ensureSaropaDependency(root)) return;

    const jsonPath = path.join(saropaLintsDataPath(root), 'stale_ignores.json');
    const scan = await runFindScan(root, jsonPath, l10n('staleIgnores.progress.finding'));
    if (scan === null) return; // Cancelled or a genuine error already reported.

    publishDiagnostics(scan);

    const count = scan.summary.totalCount;
    const fileCount = Object.keys(scan.summary.byFile).length;
    if (count === 0) {
      void vscode.window.showInformationMessage(
        l10n('staleIgnores.info.noneFound'),
      );
    } else {
      void vscode.window.showWarningMessage(
        l10n('staleIgnores.info.found', {
          count: String(count),
          fileCount: String(fileCount),
        }),
      );
    }
  });
}

/**
 * Shared find-and-parse logic used by both the whole-project find command
 * and the per-file diagnostic refresh after a scoped fix. Runs the CLI,
 * checks exit-code semantics, reads and parses the JSON output file.
 *
 * Returns `null` when cancelled or on a genuine failure (both cases already
 * show the appropriate message to the user before returning). Optionally
 * scoped to a single file via [filePath] — when set, only that file's ignore
 * comments are checked against diagnostics from the same scoped scan.
 */
async function runFindScan(
  root: string,
  jsonPath: string,
  progressTitle: string,
  filePath?: string,
): Promise<StaleIgnoreResult | null> {
  // Ensure the JSON output directory exists — projects that have never run
  // a scan won't have reports/.saropa_lints/ yet, and the CLI's JSON write
  // would ENOENT. Centralized here so every caller is covered.
  fs.mkdirSync(path.dirname(jsonPath), { recursive: true });

  const result = await vscode.window.withProgress(
    {
      location: vscode.ProgressLocation.Notification,
      title: progressTitle,
      cancellable: true,
    },
    async (_progress, token) => {
      const args = [
        'run',
        'saropa_lints:scan',
        root,
        ...(filePath ? ['--files', filePath] : []),
        '--find-stale-ignores',
        '--format',
        'json',
        '--json-file-path',
        jsonPath,
        '-q', // Suppress text output; JSON goes to the file.
      ];
      // shell: false — spawns dart.exe directly instead of via cmd.exe, so the
      // child process tree is flat and cannot interfere with the Flutter daemon
      // (see plans/history/2026.09/2026.09.07/bug_prune_ignores_crashes_flutter_daemon.md). Suppress
      // analytics to further reduce SDK side-effects during the scan.
      // Project SDK: PATH `dart run` re-resolved FVM-pinned projects.
      return runProjectToolAsync(root, 'dart', args, {
        logToOutput: true,
        token,
        shell: false,
        env: { DART_SUPPRESS_ANALYTICS: 'true' },
      });
    },
  );

  if (result.cancelled) return null;
  // Pinned SDK not installed: show the reason itself, not "find failed".
  if (result.refused) {
    showToolRefusal(result.stderr);
    return null;
  }

  // The CLI exits 0 when no stale ignores found, 1 when some exist — both
  // are success from our perspective. A genuine error produces stderr output
  // AND a non-zero exit that isn't just "findings present". We check for
  // meaningful stderr rather than exit code alone.
  if (!result.ok && !isExpectedNonZeroExit(result.stderr)) {
    const message = summarizeError(result.stderr);
    void vscode.window.showErrorMessage(
      l10n('staleIgnores.error.findFailed', { message }),
    );
    getSharedOutputChannel().show(true);
    return null;
  }

  // Read the JSON output file. The CLI's `--format json` path (bin/scan.dart)
  // ALWAYS calls _writeJson before exiting, even when zero stale ignores were
  // found — so on a normal completion this file is guaranteed to exist and be
  // well-formed. A read/parse failure here means something genuinely broke
  // (corrupted write, permissions, disk full) — NOT "clean, no findings" —
  // so it surfaces as an error rather than silently reporting success.
  try {
    const raw = fs.readFileSync(jsonPath, 'utf-8');
    return JSON.parse(raw) as StaleIgnoreResult;
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    void vscode.window.showErrorMessage(
      l10n('staleIgnores.error.findFailed', { message }),
    );
    getSharedOutputChannel().show(true);
    return null;
  }
}

// ── Fix stale ignores (whole project) ───────────────────────────────────────

/**
 * Runs the scan CLI with `--fix-stale-ignores` to auto-remove stale ignore
 * comments across the whole project. Confirms with the user before
 * modifying files, then clears the diagnostic collection on success.
 */
async function runFixStaleIgnores(): Promise<void> {
  await withBusyGuard(async () => {
    const root = getWorkspaceRootOrError();
    if (!root) return;
    if (!ensureSaropaDependency(root)) return;

    // Confirm before modifying source files — the fix is destructive (removes
    // comments from disk). The user can always undo via git, but still.
    const confirmLabel = l10n('staleIgnores.confirm.fixAction');
    const choice = await vscode.window.showWarningMessage(
      l10n('staleIgnores.confirm.fixMessage'),
      { modal: true },
      confirmLabel,
    );
    if (choice !== confirmLabel) return;

    const result = await runFixScan(root, l10n('staleIgnores.progress.fixing'));
    if (result === null) return; // Cancelled.

    if (!result.ok) {
      void showFixFailure(result);
      return;
    }

    // Fix succeeded — clear diagnostics since the stale ignores are gone.
    getDiagnosticCollection().clear();

    // Matches the cross-file command convention (cross-file-commands.ts): the
    // Output channel is only force-revealed on error. A successful run gets a
    // lighter-weight info message instead of yanking focus away from the
    // editor — the channel already has the full CLI output from the run
    // (logToOutput: true) for anyone who wants to check it.
    void vscode.window.showInformationMessage(
      l10n('staleIgnores.info.fixed'),
    );
  });
}

/**
 * Sidebar's merged "Fix stale ignores" row: runs the find scan first (same
 * as `runFindStaleIgnores`, publishing diagnostics either way), then either
 * reports "none found" or continues straight into the same confirm+fix flow
 * `runFixStaleIgnores` uses — but with the confirm dialog showing the real
 * count from the scan just run, instead of a generic "this will remove
 * stale ignores" with no number. One row instead of two: the old "Find"
 * row's only purpose was letting the user learn whether "Fix" was worth
 * clicking.
 */
async function runFindAndFixStaleIgnores(): Promise<void> {
  await withBusyGuard(async () => {
    const root = getWorkspaceRootOrError();
    if (!root) return;
    if (!ensureSaropaDependency(root)) return;

    const jsonPath = path.join(saropaLintsDataPath(root), 'stale_ignores.json');
    const scan = await runFindScan(root, jsonPath, l10n('staleIgnores.progress.finding'));
    if (scan === null) return; // Cancelled or a genuine error already reported.

    publishDiagnostics(scan);

    if (scan.summary.totalCount === 0) {
      void vscode.window.showInformationMessage(l10n('staleIgnores.info.noneFound'));
      return;
    }

    const confirmLabel = l10n('staleIgnores.confirm.fixAction');
    const choice = await vscode.window.showWarningMessage(
      l10n('staleIgnores.confirm.fixMessageWithCount', { count: String(scan.summary.totalCount) }),
      { modal: true },
      confirmLabel,
    );
    if (choice !== confirmLabel) return;

    const result = await runFixScan(root, l10n('staleIgnores.progress.fixing'));
    if (result === null) return; // Cancelled.

    if (!result.ok) {
      void showFixFailure(result);
      return;
    }

    getDiagnosticCollection().clear();
    void vscode.window.showInformationMessage(l10n('staleIgnores.info.fixed'));
  });
}

// ── Fix stale ignores (single file, from a quick fix) ───────────────────────

/**
 * Runs `--fix-stale-ignores --files <path>` scoped to one file, then
 * re-scans just that file to refresh its diagnostics without disturbing
 * diagnostics for any other file. No confirmation dialog — invoked from a
 * lightbulb quick fix on a single diagnostic, a much smaller blast radius
 * than the bulk sidebar/palette action.
 *
 * With [target] the CLI also gets `--only-stale-ignore <line>:<rule>`, so
 * only that one id is removed from that one comment (the per-id quick fix).
 */
async function runFixStaleIgnoresInFile(
  uri: vscode.Uri,
  target?: StaleIgnoreTarget,
): Promise<void> {
  await withBusyGuard(async () => {
    const root = getWorkspaceRootOrError();
    if (!root) return;
    if (!ensureSaropaDependency(root)) return;

    const filePath = uri.fsPath;
    const result = await runFixScan(
      root,
      l10n('staleIgnores.progress.fixing'),
      filePath,
      target,
    );
    if (result === null) return; // Cancelled.

    if (!result.ok) {
      void showFixFailure(result);
      return;
    }

    // Re-scan just this file to refresh its diagnostics. The JSON output path
    // is hashed from the file path (not a fixed shared filename) so two
    // per-file fixes on DIFFERENT files triggered close together — e.g. two
    // quick fixes clicked in quick succession — can't have one run's write
    // land between the other run's write and read and cross-contaminate each
    // other's diagnostics via updateDiagnosticsForUri.
    const jsonPath = perFileJsonPath(root, filePath);
    const scan = await runFindScan(root, jsonPath, l10n('staleIgnores.progress.finding'), filePath);
    if (scan !== null) {
      updateDiagnosticsForUri(uri, scan);
    }

    vscode.window.setStatusBarMessage(
      l10n('staleIgnores.info.fixedInFile'),
      5000,
    );
  });
}

/**
 * Shared fix-CLI invocation for both the whole-project and single-file fix
 * commands. Returns `null` when cancelled.
 */
async function runFixScan(
  root: string,
  progressTitle: string,
  filePath?: string,
  target?: StaleIgnoreTarget,
): Promise<{ ok: boolean; stdout: string; stderr: string } | null> {
  const result = await vscode.window.withProgress(
    {
      location: vscode.ProgressLocation.Notification,
      title: progressTitle,
      cancellable: true,
    },
    async (_progress, token) => {
      const args = [
        'run',
        'saropa_lints:scan',
        root,
        ...(filePath ? ['--files', filePath] : []),
        '--fix-stale-ignores',
        // Per-id fix: the Dart fixer removes only this entry. The removal
        // logic stays in the CLI rather than being re-done in TypeScript.
        ...(target ? ['--only-stale-ignore', `${target.line}:${target.rule}`] : []),
      ];
      // shell: false — same rationale as runFindScan: avoid cmd.exe wrapper to
      // prevent Flutter daemon interference on Windows.
      // Project SDK: PATH `dart run` re-resolved FVM-pinned projects.
      return runProjectToolAsync(root, 'dart', args, {
        logToOutput: true,
        token,
        shell: false,
        env: { DART_SUPPRESS_ANALYTICS: 'true' },
      });
    },
  );

  if (result.cancelled) return null;
  // Pinned SDK not installed: show the reason itself; null = nothing to report.
  if (result.refused) {
    showToolRefusal(result.stderr);
    return null;
  }
  return result;
}

/**
 * Unlike --find-stale-ignores, --fix-stale-ignores exits 0 on EVERY success
 * path (nothing to fix, or fixed successfully) and 1 ONLY on a genuine
 * failure (stale ignores detected but no files could be modified, e.g.
 * deleted between detection and fix — bin/scan.dart:547-552). There is no
 * "expected" non-zero exit here, so any non-ok result is a real failure —
 * even with empty stderr, since that failure path prints only to stdout.
 */
async function showFixFailure(result: { stdout: string; stderr: string }): Promise<void> {
  const message = result.stderr.trim()
    ? summarizeError(result.stderr)
    : summarizeError(result.stdout);
  void vscode.window.showErrorMessage(
    l10n('staleIgnores.error.fixFailed', { message }),
  );
  getSharedOutputChannel().show(true);
}

// ── Diagnostic publishing ─────────────────────────────────────────────────────

/**
 * Converts stale ignore entries into VS Code diagnostics and republishes the
 * ENTIRE collection (clearing prior results first). Used for whole-project
 * find runs where every file's state is known fresh.
 */
function publishDiagnostics(scan: StaleIgnoreResult): void {
  const collection = getDiagnosticCollection();
  collection.clear();

  const byFile = groupDiagnosticsByFile(scan);
  for (const [uriStr, diags] of byFile) {
    collection.set(vscode.Uri.parse(uriStr), diags);
  }
}

/**
 * Replaces diagnostics for a SINGLE file without touching any other file's
 * entries in the collection. Used after a per-file scoped fix, where only
 * one file's state is known fresh and the rest of the collection (from a
 * possibly-earlier whole-project find) must be left alone.
 */
function updateDiagnosticsForUri(uri: vscode.Uri, scan: StaleIgnoreResult): void {
  const byFile = groupDiagnosticsByFile(scan);
  const diags = byFile.get(uri.toString()) ?? [];
  getDiagnosticCollection().set(uri, diags);
}

/**
 * Builds one `vscode.Diagnostic` per stale entry (Warning) and per unknown
 * id (Information), grouped by file URI. The severity split is what the
 * code-action provider keys on: only Warning entries get a removal fix,
 * because an unknown id is never deleted.
 */
function groupDiagnosticsByFile(scan: StaleIgnoreResult): Map<string, vscode.Diagnostic[]> {
  const byFile = new Map<string, vscode.Diagnostic[]>();
  const add = (filePath: string, diag: vscode.Diagnostic): void => {
    const key = vscode.Uri.file(filePath).toString();
    const list = byFile.get(key) ?? [];
    list.push(diag);
    byFile.set(key, list);
  };

  for (const entry of scan.staleIgnores) {
    // A file-wide entry gets its own wording: "no longer fires on this
    // line" would be wrong for a comment that covers the whole file.
    const message = entry.scope === 'file'
      ? l10n('staleIgnores.diagnostic.fileMessage', { ruleName: entry.ruleName })
      : l10n('staleIgnores.diagnostic.message', { ruleName: entry.ruleName });
    const diag = new vscode.Diagnostic(
      commentLineRange(entry.commentLine),
      message,
      vscode.DiagnosticSeverity.Warning,
    );
    diag.source = DIAGNOSTIC_SOURCE;
    // Code links to the rule name so the user can search for it; the per-id
    // quick fix also reads it back as the rule to remove.
    diag.code = entry.ruleName;
    add(entry.filePath, diag);
  }

  // `?? []`: CLIs older than the unknown-id audit omit the section.
  for (const entry of scan.unknownIgnores ?? []) {
    const diag = new vscode.Diagnostic(
      commentLineRange(entry.commentLine),
      unknownIgnoreMessage(entry),
      vscode.DiagnosticSeverity.Information,
    );
    diag.source = DIAGNOSTIC_SOURCE;
    diag.code = entry.id;
    add(entry.filePath, diag);
  }

  return byFile;
}

/**
 * The whole comment line, 0-based. `commentText` is `line.trim()` on the
 * Dart side (leading whitespace stripped), so its length does NOT match the
 * real column offset for indented comments. MAX_SAFE_INTEGER as the end
 * column is clamped by VS Code to the actual end of the line.
 */
function commentLineRange(commentLine: number): vscode.Range {
  const lineIdx = commentLine - 1;
  return new vscode.Range(lineIdx, 0, lineIdx, Number.MAX_SAFE_INTEGER);
}

/**
 * Message for an unknown id. An unprefixed alias gets hedged wording,
 * because the same name may be another analyzer's live id.
 */
function unknownIgnoreMessage(entry: UnknownIgnoreEntry): string {
  if (entry.kind === 'alias') {
    const replacement = entry.replacement ?? '';
    return entry.prefixed
      ? l10n('staleIgnores.diagnostic.alias', { id: entry.id, replacement })
      : l10n('staleIgnores.diagnostic.aliasUnprefixed', { id: entry.id, replacement });
  }
  return entry.suggestion
    ? l10n('staleIgnores.diagnostic.unknownWithSuggestion', { id: entry.id, suggestion: entry.suggestion })
    : l10n('staleIgnores.diagnostic.unknown', { id: entry.id });
}

// ── Quick fix ────────────────────────────────────────────────────────────────

/**
 * Offers, on each stale-ignore diagnostic, a per-id quick fix ("Remove
 * stale ignore '<rule>'", preferred) and a second file-wide action ("Fix
 * stale ignores in this file"). Both delegate to the CLI's
 * `--fix-stale-ignores --files <path>` (the per-id one adds
 * `--only-stale-ignore <line>:<rule>`) rather than editing text directly —
 * the comment-removal logic (standalone vs inline, multi-rule pruning,
 * rationale kept) lives once in the Dart fixer
 * (`lib/src/scan/stale_ignore_detector.dart`), so this avoids re-implementing
 * and risking drift from that source of truth.
 *
 * Unknown-id diagnostics (Information severity) get no action: an unknown
 * id is reported only, never removed.
 */
export class StaleIgnoreCodeActionProvider implements vscode.CodeActionProvider {
  provideCodeActions(
    document: vscode.TextDocument,
    _range: vscode.Range,
    context: vscode.CodeActionContext,
  ): vscode.CodeAction[] {
    const staleDiags = context.diagnostics.filter(
      (d) => d.source === DIAGNOSTIC_SOURCE && d.severity === vscode.DiagnosticSeverity.Warning,
    );
    if (staleDiags.length === 0) return [];

    const actions = staleDiags
      .map((d) => perIdAction(document.uri, d))
      .filter((a): a is vscode.CodeAction => a !== undefined);
    // Only the first per-id action is preferred, so "apply preferred fix"
    // removes exactly the id under the cursor and nothing else.
    if (actions.length > 0) actions[0].isPreferred = true;

    const fileAction = new vscode.CodeAction(
      l10n('staleIgnores.quickFix.title'),
      vscode.CodeActionKind.QuickFix,
    );
    fileAction.diagnostics = staleDiags;
    fileAction.command = {
      command: 'saropaLints.fixStaleIgnoresInFile',
      title: l10n('staleIgnores.quickFix.title'),
      arguments: [document.uri],
    };
    actions.push(fileAction);
    return actions;
  }
}

/**
 * The per-id action for one stale diagnostic, or undefined when the
 * diagnostic carries no rule code (then only the file-wide action applies).
 * The comment line is the diagnostic's own line, 1-based for the CLI.
 */
function perIdAction(uri: vscode.Uri, diag: vscode.Diagnostic): vscode.CodeAction | undefined {
  const rule = typeof diag.code === 'string' ? diag.code : undefined;
  if (!rule) return undefined;
  const title = l10n('staleIgnores.quickFix.titleOne', { ruleName: rule });
  const action = new vscode.CodeAction(title, vscode.CodeActionKind.QuickFix);
  action.diagnostics = [diag];
  action.command = {
    command: 'saropaLints.fixStaleIgnoreEntry',
    title,
    arguments: [uri, diag.range.start.line + 1, rule],
  };
  return action;
}

// ── Helpers ───────────────────────────────────────────────────────────────────

/**
 * Derives a per-file JSON output path for the scoped find-refresh in
 * `runFixStaleIgnoresInFile`. Hashing the target file path (rather than a
 * single fixed filename) means two per-file fixes on DIFFERENT files
 * triggered close together get independent output files and cannot
 * cross-contaminate each other's diagnostics — see the race condition this
 * guards against in `runFixStaleIgnoresInFile`'s comment.
 */
export function perFileJsonPath(root: string, filePath: string): string {
  const hash = crypto.createHash('md5').update(filePath).digest('hex').slice(0, 12);
  return path.join(saropaLintsDataPath(root), `stale_ignores_file_${hash}.json`);
}

/** Returns the workspace root or shows an error and returns null. */
function getWorkspaceRootOrError(): string | null {
  const root = getProjectRoot();
  if (!root) {
    void vscode.window.showErrorMessage(
      l10n('staleIgnores.error.noWorkspace'),
    );
    return null;
  }
  return root;
}

/** Checks that saropa_lints is a dependency; shows an error if not. */
function ensureSaropaDependency(workspaceRoot: string): boolean {
  if (hasSaropaLintsDep(workspaceRoot)) return true;
  void vscode.window.showErrorMessage(
    l10n('staleIgnores.error.missingDep'),
  );
  return false;
}

/**
 * The scan CLI exits 1 when stale ignores are found — that's "success with
 * findings", not a failure. A genuine error has meaningful stderr content
 * beyond the Dart VM's boilerplate. This heuristic distinguishes the two.
 * Exported for the accepted-findings check, whose CLI uses the same
 * "exit 1 = findings" convention.
 */
export function isExpectedNonZeroExit(stderr: string): boolean {
  const trimmed = stderr.trim();
  // Empty stderr or only Dart observatory/VM-service lines = expected exit.
  if (!trimmed) return true;
  // Dart VM prints an observatory URI to stderr on startup; ignore it.
  return trimmed.split(/\r?\n/).every(
    (line) => line.includes('Observatory listening') || line.includes('VM service'),
  );
}

/** Extracts a short error message from stderr for user-facing notifications. */
export function summarizeError(stderr: string): string {
  const trimmed = stderr.trim();
  if (!trimmed) return 'See Output for details.';
  const firstLine = trimmed.split(/\r?\n/)[0] ?? 'See Output for details.';
  return firstLine.length > 180 ? `${firstLine.slice(0, 177)}...` : firstLine;
}
