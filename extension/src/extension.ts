/**
 * Saropa Lints extension entry point.
 * `saropaLints.enabled` defaults on: upgrade checks and integration state.
 * Sidebar overview, triage, and rule-pack dashboards stay available for Dart workspaces;
 * TODOs workspace scan is opt-in via `todosAndHacks.workspaceScanEnabled`.
 *
 * Activation registers tree providers and command handlers in dependency order:
 * violations/overview trees read `reports/.saropa_lints/violations.json` written by
 * the analyzer plugin; drift advisor and vibrancy commands coordinate with workspace
 * memento keys documented on their providers. Prefer small focused modules under
 * `views/` and `commands/` over growing this file when adding features.
 */

import * as vscode from 'vscode';
import * as fs from 'node:fs';
import * as path from 'node:path';
import {
  TIER_ORDER,
  disablePluginsIntegration,
  ensureSaropaLintsInPubspec,
  getPluginsIntegrationState,
  getSharedOutputChannel,
  openConfig,
  restorePluginsIntegration,
  restartDartAnalysisServer,
  runAnalysis as runAnalysisCommand,
  runAnalysisForFiles as runAnalysisForFilesCommand,
  runCreateBaseline,
  runDisable,
  runEmitCompositePluginScaffold,
  runEnable,
  runInitializeConfig,
  runReenablePlugin,
  runRepairConfig,
  runSetLane,
  runSetTier,
  showOutputChannel,
} from './setup';
import { runMigrateConfig } from './config/migrateConfig';
import { runMigrateRuleNames } from './ruleMigration/migrateController';
import { registerAnalyzerPluginWatchers } from './analyzerPluginWatch';
import { surfacePluginDivergence } from './pluginDivergencePrompt';
import {
  getLintsSwitchState,
  setScanSuspendedProvider,
  type LintsSwitchState,
  initLintsSwitch,
  lintsSwitchLabel,
  syncVersionWithMessage,
  toggleLints,
} from './lintsSwitch';
import { shouldRunLsp } from './lspGate';
import { verifyPluginLiveness, surfaceLivenessResult } from './pluginLiveness';
import type { SaropaLintsApi } from './api';
import { buildDailySummary } from './dailySummary';
import { invalidateCodeLenses, registerCodeLensProvider } from './codeLensProvider';
import { IssuesTreeProvider, parseViolationsGroupBy, registerIssueCommands, type IssueTreeNode } from './views/issuesTree';
import {
  createSidebarSectionProviders,
  FlatSectionProvider,
  prepareRefreshCycle,
  SECTION_VIEW_IDS,
  updateSidebarSectionContext,
  type SectionNode,
} from './views/sectionedSidebar';
import { showHelpHubQuickPick } from './views/helpHub';
import { SummaryTreeProvider } from './views/summaryTree';
import { SuppressionsTreeProvider } from './views/suppressionsTree';
import { ConfigTreeProvider } from './views/configTree';
import { readTierFromAnalysisOptionsYaml } from './config/tierConfig';
import { affectsSeveritySettings } from './config/severityConfig';
import { readRulePacksEnabled, writeRulePacksEnabled } from './rulePacks/rulePackYaml';
import { SecurityPostureTreeProvider } from './views/securityPostureTree';
import { FileRiskTreeProvider } from './views/fileRiskTree';
import { TodosAndHacksTreeProvider } from './views/todosAndHacksTree';
import { showAboutPanel } from './views/aboutView';
import { WelcomePanel, SHOW_ON_ACTIVATION_KEY, recordActivationVersion } from './views/welcomePanel';
import { registerIssuesViewCommands } from './commands/issuesViewCommands';
import { showCommandCatalogPanel } from './views/commandCatalogView';
import { showRelatedRuleTelemetryPanel } from './views/relatedRuleTelemetryView';
import { openProjectVibrancyReport, refreshCodeHealthDashboardIfOpen } from './views/projectVibrancyReportView';
import { registerAuditCommand } from './audit/audit-command';
import { registerL10nDiagnostics } from './i18n/l10nDiagnostics';
import { registerL10nDeadKeys } from './i18n/l10nDeadKeys';
// Shared path-segment constants/helpers — keeps 'reports'/'.saropa_lints' in one place.
import { saropaLintsDataPath } from './reportsPaths';
import { registerProjectMapCommand } from './views/projectMapView';
import { registerHealthCodeLens } from './views/healthCodeLens';
import { discoverServer } from './driftAdvisor/discovery';
import { fetchIssues, DriftAuthError } from './driftAdvisor/client';
import { getDriftAuthToken } from './driftAdvisor/auth';
import { mapIssuesToLocations, disposeTableLocationWatcher } from './driftAdvisor/mapper';
import { DriftAdvisorTreeProvider } from './driftAdvisor/driftAdvisorTree';
import { maybeRecommendDriftAdvisor } from './driftAdvisor/driftAdvisorRecommendNudge';
import { registerSuiteCommands } from './suite/commands';
import { maybeNudgeCrashCoveredRule } from './suite/crashCoverageNudge';
import { exportLintsEnvelope } from './suite/exporter';
import { registerSiblingDeepLinks } from './suite/siblingDeepLinks';
import { maybeNudgeSuiteAwareness } from './suite/suiteAwarenessNudge';
import { RulePacksWebviewProvider } from './rulePacks/rulePacksWebviewProvider';
import { AnalysisOptimizerWebviewProvider } from './analysisOptimizer/analysisOptimizerWebviewProvider';
import { registerAnalyzerExcludeDiffProvider } from './analysisOptimizer/analyzerExcludeDiffProvider';
import { maybeShowStartupSuggestion } from './rulePacks/startupSuggestionNudge';
import { maybePromptForRating, MARKETPLACE_REVIEW_URL, OPEN_VSX_REVIEW_URL } from './ratePrompt';
import {
  openRuleExplainPanelForViolation,
  openRuleExplainPanel,
  setRuleExplainTelemetry,
} from './views/ruleExplainView';
import {
  readViolations,
  hasViolations,
  ViolationsData,
  getViolationsPath as getViolationsFilePath,
} from './violationsReader';
// Status-bar score reads LIVE diagnostics (same source as the Findings wide
// report and the Issues tree) so the grade never lags the Problems panel.
import { readLiveViolations, readVisibleLiveViolations, recordDiagnosticsChange } from './liveViolationsData';
import { initRuleCatalog } from './ruleCatalog';
import {
  SecurityHotspotReviewStateService,
} from './securityHotspotReviewState';
import {
  setConflictingRulesMetadata,
  setRelatedRulesMetadata,
  setRuleTagsMetadata,
  setSupersedesRulesMetadata,
} from './ruleMetadata';
import { hasSaropaLintsDep } from './pubspecReader';
import { createPubspecValidation, PubspecValidation, registerFallbackPubspecListeners } from './pubspec-validation';
import { PubspecCodeActionProvider } from './pubspec-code-actions';
import {
  appendSnapshot,
  loadHistory,
  findPreviousScore,
  detectThresholdCrossing,
  type RunSnapshot,
} from './runHistory';
import {
  computeHealthScore,
  formatScoreDelta,
  scoreColorBand,
  isReportTooPartial,
  IMPACT_WEIGHTS,
  DECAY_RATE,
} from './healthScore';
import { registerInlineAnnotations, updateAnnotationsForAllEditors, invalidateAnnotationCache } from './inlineAnnotations';
import {
  writeRuleOverrides,
  removeRuleOverrides,
  invalidateDisabledRulesCache,
  readDisabledRules,
  readRuleOverrides,
} from './configWriter';
import { logReport, logSection, flushReport, findLatestAnalysisReport } from './reportWriter';
import { generateOwaspReport } from './owaspExport';
import { getProjectRoot, invalidateProjectRoot } from './projectRoot';
import { ScanOnSaveController } from './scanOnSave/scanOnSaveController';
import { scanWithLatestEngine } from './externalEngine/externalEngineCommand';
import { showScanPerformancePicker } from './scanResources/scanResourcePicker';
import { maybeOfferSmallMachineTuning } from './scanResources/pluginMemoryUi';
import {
  runActivation as runVibrancyActivation,
  stopFreshnessWatcher,
  VibrancyStatusData,
  getLatestResults,
} from './vibrancy/extension-activation';
import { registerSidebarSectionVisibility, updateSidebarSectionVisibility } from './sidebarSectionVisibility';
import {
  onDriftAdvisorDisconnected,
  setDriftAdvisorServerConnected,
} from './driftAdvisor/driftAdvisorUiState';
import { SIDEBAR_SECTION_CONFIG_KEYS, defaultSidebarSectionVisible, sidebarSectionContextKey } from './sidebarSectionVisibilityKeys';
import { forceUpgradeCheck } from './upgrade-checker';
import { getRouteStatus, onRouteStatusChange, registerStartupDetection } from './compat/startupController';
import { getSkips, onGuardOutcome } from './vibrancy/services/pub-guard-record';
import { buildUnifiedStatusText, STATUS_BAR_TRUSTED_COMMANDS } from './statusBarLabel';
import {
  buildStatusBarModel,
  buildStatusBarQuickPickItems,
  buildMemoryModel,
  renderStatusBarTooltip,
  type MemoryModel,
  type StatusBarInput,
  type StatusBarModel,
} from './statusBarTooltip';
import { formatNumber } from './views/webview-format';
import { MemoryPressureWatcher, memoryPressureSuffix, memoryPressureTooltipLine, pressureBackgroundColorId, promptEnableShedRulesIfNeeded } from './systemHealth/memoryPressureWatcher';
import type { MemoryPressureState } from './systemHealth/memoryPressureWatcher';
import { ProcessMonitor, RssTrend, systemHealthStatusBarText } from './systemHealth/processMonitor';
import { formatBytes } from './systemHealth/processQuery';
import { registerCleanupCommand } from './systemHealth/cleanupCommand';
import { registerOrphanPreflight } from './systemHealth/orphanPreflight';
import { HealthPanel } from './systemHealth/healthPanel';
import { MachineDashboard } from './systemHealth/machineDashboard';
import { registerMachineDashboardCommands } from './systemHealth/machineDashboardCommands';
import { querySystemMemory } from './systemHealth/systemQuery';
import { auditWatcherExcludes } from './systemHealth/watcherExcludeAudit';
import { auditNestedPackageRoots } from './systemHealth/nestedRootsAudit';
import { auditHeapCap } from './systemHealth/heapCapAudit';
import { scanWorkspaceForHazards } from './systemHealth/workspaceHazardScan';
import { gatherReadiness, readinessStatusBarText, readinessTooltipLines, showWorkspaceReadiness, ReadinessLevel } from './systemHealth/workspaceReadiness';
import { HealthLevel } from './systemHealth/types';
import type { ExtensionHostMemory } from './systemHealth/types';
import type { DartProcessSnapshot, HealthAssessment } from './systemHealth/types';
import { HealthTrigger } from './systemHealth/types';
import { SaropaLspClient } from './debug/saropaLspClient';
// Fix All: bulk saropa_lints quick fixes through the Refactor Preview.
import { registerBulkFixCommands } from './bulkFix/bulkFixCommands';
import { SaropaBulkFixProvider } from './bulkFix/saropaBulkFixProvider';
import { setScanProgressProvider, waitForScanToSettle } from './analysisToastProgress';
import type { EngineStatus } from './systemHealth/engineCardsHtml';
import {
  ciWorkflowPathFromProject,
  disableCiWorkflow,
  enableCiWorkflow,
  getCiWorkflowPath,
  getCiWorkflowState,
  needsExplicitTier,
  readCiWorkflow,
} from './systemHealth/ciWorkflow';
import {
  buildCiPublishPlan,
  compareUrl,
  hasUncommittedChanges,
  isGitRepository,
  runCiPublish,
  type CiPublishDirection,
  type CiPublishPlan,
} from './systemHealth/ciPublish';
import { createPullRequest } from './systemHealth/ciPublishGithub';
import { createRelatedRuleTelemetry } from './relatedRuleTelemetry';
import { registerCrossFileCommands } from './cross-file-commands';
import { registerStaleIgnoreCommands } from './stale-ignore-commands';
import { registerAcceptedFindingsCommands } from './accepted-findings-commands';
import { registerConfigAudit } from './configAudit/configAuditController';
import { registerBaselineExplainCommand } from './baselineExplainCommand';
import { registerBugArchivalCheck } from './extensionChecks/bugArchivalCheck';
import { registerDocPlacementCheck } from './extensionChecks/docPlacementCheck';
import { registerAnalyzerExclusions } from './analyzerExclusions';
import { registerCopyAsJsonCommands } from './extensionCopyAsJsonCommands';
import { openViolationsWideReport, postDashboardAnalysisProgress, refreshFindingsDashboardIfOpen } from './views/violationsWideReportView';
import { pickWorkspaceFolder } from './workspaceFolderPicker';
import { setCurrentLocale, l10n } from './i18n/runtime';
import { buildUiLanguageQuickPickItems, type LanguagePickItem } from './i18n/languagePick';
import { VibrancyReportPanel } from './vibrancy/views/report-webview';
import { registerPackageApi } from './vibrancy/package-api/register';

function getConfig() {
  return vscode.workspace.getConfiguration('saropaLints');
}

/**
 * D8: Show regression nudge when score dipped below a threshold.
 *
 * Four-layer protection against repeat / false-positive toasts:
 *
 * 1. **User opt-out (`saropaLints.regressionNudge.enabled`):** when off,
 *    no regression toasts fire at all. Defaults to on.
 *
 * 2. **Per-threshold memory in workspaceState:** once we have nudged
 *    about crossing band T (e.g. 50), we record T in
 *    [NUDGE_NOTIFIED_THRESHOLDS_KEY] and silently suppress further
 *    crossings of the same T until the score recovers clearly above
 *    that band. This kills the previous failure mode where the
 *    visibility gate released the moment the user dismissed the toast,
 *    so a score oscillating around an edge (89 \u2194 91) produced a fresh
 *    "below 90" toast on every save. Re-arm lives in
 *    [rearmNotifiedThresholds] and runs from `runCelebrationIfNeeded`.
 *
 * 3. **Two-snapshot confirmation ([NUDGE_PENDING_ANCHOR_KEY]):** a
 *    downward crossing detected on one snapshot is *pended*, not fired,
 *    and only confirmed if the next snapshot still scores below the same
 *    band. This defends against the dashboard-vs-toast misalignment seen
 *    when the IDE writes an intermediate partial sweep that crosses
 *    `MIN_COVERAGE_FOR_SCORE` (15%) but skews the score downward \u2014 the
 *    dashboard later shows a healthy 93 while a stale toast for "below
 *    50" had already fired from a 1-file batch. The anchor stores the
 *    pre-regression score so the confirming snapshot re-runs the
 *    crossing detector against the true baseline, preserving the lowest
 *    threshold crossed.
 *
 * 4. **Debounce (3 s):** the analyzer writes violations.json in batches
 *    >300ms apart, each crossing a lower threshold (70 \u2192 60 \u2192 50).
 *    The debounce coalesces rapid crossings and keeps only the worst
 *    (lowest) threshold before firing a single notification.
 */
const NUDGE_NOTIFIED_THRESHOLDS_KEY = 'saropaLints.regressionNudge.notifiedThresholds';
const NUDGE_PENDING_ANCHOR_KEY = 'saropaLints.regressionNudge.pendingAnchor';
const NO_ERRORS_CELEBRATED_KEY = 'saropaLints.noErrorsCelebrated';
// Required recovery above a notified band before we will nudge again
// for that band. 5 points is a full grade step in the score formula, so
// the score must climb solidly out of the band \u2014 not just bounce one
// point above the edge \u2014 before we'll fire a second toast for it.
const NUDGE_REARM_MARGIN = 5;

let regressionNudgeTimer: ReturnType<typeof setTimeout> | undefined;
let pendingNudgeCrossing: { threshold: number } | undefined;
let pendingNudgeSnapshot: RunSnapshot | undefined;

// Deferred tier-change notification: when the user changes tier, we store the
// metadata here and wait for the first debouncedRefresh (live diagnostics
// settling) before showing the toast. This prevents the toast from reading
// stale violations.json counts while the dashboard shows 0 from live
// diagnostics that haven't arrived yet.
let pendingTierChangeInfo: {
  tierLabel: string;
  previousTier: string;
  isUpgrade: boolean;
  preTierTotal: number;
} | undefined;
// Fallback timer handle so a rapid second setTier cancels the first timer
// and the dispose path can clean it up.
let tierChangeFallbackTimer: ReturnType<typeof setTimeout> | undefined;

function readNotifiedThresholds(state: vscode.Memento): number[] {
  const raw = state.get<unknown>(NUDGE_NOTIFIED_THRESHOLDS_KEY);
  if (!Array.isArray(raw)) return [];
  return raw.filter((n): n is number => typeof n === 'number' && Number.isFinite(n));
}

function writeNotifiedThresholds(state: vscode.Memento, thresholds: number[]): void {
  void state.update(NUDGE_NOTIFIED_THRESHOLDS_KEY, thresholds);
}

/**
 * Re-arm regression nudges for any band the score has clearly climbed
 * out of. Called from `runCelebrationIfNeeded` on every recorded snapshot
 * so a band that was previously notified can fire again after a real
 * recovery, but small oscillations around the edge do not.
 */
function rearmNotifiedThresholds(state: vscode.Memento, currentScore: number): void {
  const notified = readNotifiedThresholds(state);
  if (notified.length === 0) return;
  const remaining = notified.filter((t) => currentScore < t + NUDGE_REARM_MARGIN);
  if (remaining.length !== notified.length) writeNotifiedThresholds(state, remaining);
}

/**
 * Read the pending-anchor (pre-regression score) from workspaceState.
 * Returns undefined when nothing is pending or the stored value is malformed
 * (defensive — workspaceState is opaque storage and a stale extension build
 * could have written a different shape).
 */
function readPendingAnchor(state: vscode.Memento): number | undefined {
  const raw = state.get<unknown>(NUDGE_PENDING_ANCHOR_KEY);
  return typeof raw === 'number' && Number.isFinite(raw) ? raw : undefined;
}

function writePendingAnchor(state: vscode.Memento, anchor: number | undefined): void {
  void state.update(NUDGE_PENDING_ANCHOR_KEY, anchor);
}

function showRegressionNudge(
  state: vscode.Memento,
  crossing: { threshold: number },
  curr: RunSnapshot,
): void {
  // Layer 1: setting opt-out. User can silence regression toasts entirely.
  if (getConfig().get<boolean>('regressionNudge.enabled', true) !== true) return;

  // Layer 2: memory gate. We have already nudged about this band and
  // the score has not recovered above (threshold + REARM_MARGIN), so a
  // fresh crossing in the same direction is the same news \u2014 stay quiet.
  if (readNotifiedThresholds(state).includes(crossing.threshold)) return;

  // Layer 3: keep whichever threshold is worse (lower) within the
  // coalesce window. During a multi-step slide (score drops through 70,
  // then 60, then 50) this ensures we show only the final "below 50"
  // toast, not all three.
  if (!pendingNudgeCrossing || crossing.threshold < pendingNudgeCrossing.threshold) {
    pendingNudgeCrossing = crossing;
  }
  pendingNudgeSnapshot = curr;

  if (regressionNudgeTimer) clearTimeout(regressionNudgeTimer);
  // 3 s: long enough that slow-lint batches coalesce, short enough
  // that the user still sees the nudge promptly after linting settles.
  regressionNudgeTimer = setTimeout(() => {
    regressionNudgeTimer = undefined;
    const c = pendingNudgeCrossing!;
    const s = pendingNudgeSnapshot!;
    pendingNudgeCrossing = undefined;
    pendingNudgeSnapshot = undefined;

    // Re-check the memory gate at fire time: a re-arm or a parallel
    // crossing for the same band could have updated state during the
    // 3 s coalesce window.
    const notifiedNow = readNotifiedThresholds(state);
    if (notifiedNow.includes(c.threshold)) return;
    writeNotifiedThresholds(state, [...notifiedNow, c.threshold]);

    const errorSuffix = s.error === 1 ? '' : 's';
    const msg =
      s.error > 0
        ? l10n('notify.main.regressionErrors', { count: String(s.error), suffix: errorSuffix })
        : l10n('notify.main.regressionScoreDipped', { threshold: String(c.threshold) });
    const viewLabel = l10n('notify.main.actionViewViolations');
    vscode.window.showInformationMessage(l10n('notify.main.brandPrefix', { message: msg }), viewLabel).then((choice) => {
      if (choice === viewLabel) {
        vscode.commands.executeCommand('saropaLints.focusIssues');
      }
    });
  }, 3000);
}

/** Show celebration/milestone UI when a new snapshot was appended and history has at least 2 entries. */
function runCelebrationIfNeeded(
  state: vscode.Memento,
  root: string,
  history: RunSnapshot[],
  appended: boolean,
): void {
  if (!appended || history.length < 2) return;
  const prev = history.at(-2)!;
  const curr = history.at(-1)!;
  const delta = prev.total - curr.total;
  const scoreDelta =
    prev.score !== undefined && curr.score !== undefined
      ? formatScoreDelta(curr.score, prev.score)
      : '';
  if (delta > 0) {
    const scoreMsg = scoreDelta ? ` (Score: ${curr.score} ${scoreDelta})` : '';
    vscode.window.setStatusBarMessage(
      `You fixed ${delta} issue${delta === 1 ? '' : 's'}!${scoreMsg}`,
      5000,
    );
  }

  // Re-arm regression-nudge memory when the score has climbed clearly
  // above a previously-notified band. Runs every appended snapshot so a
  // genuine recovery → regression cycle still produces one toast per cycle.
  if (curr.score !== undefined) rearmNotifiedThresholds(state, curr.score);

  // Celebrate clearing all ERROR-severity diagnostics (must-fix), but at
  // most once per zero-streak. Without the persisted flag, an error count
  // that flickers 0 ↔ 1 across saves (intermediate analyzer batches that
  // briefly drop and re-add an error) re-fires the toast every time.
  // The flag re-arms the next time errors return so a real cleanup that
  // happens after a regression still earns a fresh "No errors!".
  if (curr.error > 0) {
    if (state.get<boolean>(NO_ERRORS_CELEBRATED_KEY) === true) {
      void state.update(NO_ERRORS_CELEBRATED_KEY, false);
    }
  } else if (prev.error > 0 && curr.error === 0) {
    if (state.get<boolean>(NO_ERRORS_CELEBRATED_KEY) !== true) {
      void state.update(NO_ERRORS_CELEBRATED_KEY, true);
      vscode.window.showInformationMessage(l10n('notify.main.noErrors'));
    }
  }

  if (curr.score === undefined) return;

  // Two-snapshot confirmation gate. A downward crossing detected last
  // snapshot was pended (not fired); this snapshot decides. Re-running
  // detectThresholdCrossing against the stored anchor (the pre-regression
  // score) returns the *current* lowest crossed band — important for a
  // genuine multi-step slide where the score has dropped further between
  // the pending and confirming snapshots.
  const pendingAnchor = readPendingAnchor(state);
  if (pendingAnchor !== undefined) {
    writePendingAnchor(state, undefined);
    const confirmed = detectThresholdCrossing(curr.score, pendingAnchor);
    if (confirmed?.direction === 'down') {
      showRegressionNudge(state, confirmed, curr);
      return;
    }
    // Anchor cleared without firing: the next-snapshot bounce-back is
    // evidence the prior dip was transient (partial sweep). Fall through
    // and let this snapshot independently start a new pending if it
    // crosses its own band.
  }

  const crossing = detectThresholdCrossing(curr.score, findPreviousScore(history));
  if (crossing?.direction === 'up') {
    logSection('Milestone');
    logReport(`- Score reached ${crossing.threshold} (current: ${curr.score})`);
    flushReport(root);
    // Status bar only: upward score bands fire during steady cleanup; notification
    // toasts stacked annoyingly (milestones at 50/60/70/80/90).
    vscode.window.setStatusBarMessage(
      `Saropa Lints: Health score reached ${crossing.threshold}`,
      5000,
    );
    return;
  }
  if (crossing?.direction === 'down') {
    // Pend, don't fire. The next snapshot either confirms (score is
    // still below the band — fire then) or clears (score recovered —
    // the dip was a transient partial sweep, stay quiet). The anchor
    // stores the pre-regression score so the confirming snapshot can
    // re-derive the lowest band crossed.
    const previousScore = findPreviousScore(history);
    if (previousScore !== undefined) writePendingAnchor(state, previousScore);
  }
}

function updateContext(enabled: boolean, hasViolations: boolean) {
  void vscode.commands.executeCommand('setContext', 'saropaLints.enabled', enabled);
  void vscode.commands.executeCommand('setContext', 'saropaLints.hasViolations', hasViolations);
}

/**
 * Dashboard-consistent view of violations:
 * apply disabled-rule filtering to the current report before computing scores.
 */
// Live source: the status bar and the views that call this now grade against
// the analyzer's current diagnostics, not the stale violations.json export.
// Always returns data (live is never "no report") — an empty result means the
// project is clean, which the status bar renders as a 100% score rather than a
// blank. Disabled rules are filtered so a muted rule never drags the grade.
function readVisibleViolations(root: string): ViolationsData {
  return readVisibleLiveViolations(root);
}

/**
 * Findings indicator merged into the unified Saropa status-bar item.
 *
 * Headlines the error count (must-fix) when there are errors, else the total
 * finding count. Returns null when the project is clean so the badge vanishes.
 * Was previously a SEPARATE status-bar item, which put a "98%" score right next
 * to a "⚠ 96" count — visually contradictory and cluttered. Folded into the one
 * item so there is a single Saropa entry. Error-headlining was keyed on
 * LintImpact.critical before the 5-bucket taxonomy retired 2026-05-03.
 */
function findingsBadge(
  data: ViolationsData | null,
): { suffix: string; total: number; errors: number } | null {
  const total = data?.summary?.totalViolations ?? data?.violations?.length ?? 0;
  if (total <= 0) return null;
  const errors = data?.summary?.byImpact?.error ?? 0;
  return { suffix: ` · $(warning) ${formatNumber(errors > 0 ? errors : total)}`, total, errors };
}

function syncRuleMetadataFromViolations(data: ViolationsData | null): void {
  setRelatedRulesMetadata(data?.config?.relatedRulesByRule);
  setConflictingRulesMetadata(data?.config?.conflictingRulesByRule);
  setSupersedesRulesMetadata(data?.config?.supersedesRulesByRule);
  setRuleTagsMetadata(data?.config?.ruleMetadataByRule);
}

/**
 * Count direct dependencies with an available upgrade from the in-memory
 * Package Vibrancy scan. Returns undefined when no scan has run this session
 * (never triggers one — the daily-summary API must not do network work), so
 * the count is omitted rather than reported as a misleading zero.
 */
function countOutdatedPackages(): number | undefined {
  const results = getLatestResults();
  if (results.length === 0) return undefined;
  return results.filter((r) => {
    // Direct deps only — the packages the developer controls in pubspec.yaml.
    // Transitive/dev entries the scan also carries are not directly actionable
    // and would inflate the daily "outdated" count with things the user can't
    // bump on their own.
    if (!r.package.isDirect) return false;
    const status = r.updateInfo?.updateStatus;
    return status === 'patch' || status === 'minor' || status === 'major';
  }).length;
}

export function activate(context: vscode.ExtensionContext): SaropaLintsApi {
  initLintsSwitch(context);
  const applyUiLocalePreference = (): string => {
    const cfg = vscode.workspace.getConfiguration('saropaLints');
    const preferred = cfg.get<string>('uiLanguage', 'auto') ?? 'auto';
    const requested = preferred === 'auto' ? vscode.env.language : preferred;
    return setCurrentLocale(requested);
  };
  applyUiLocalePreference();

  // Load the bundled rule-metadata catalog once so the live-diagnostics path can
  // attach per-rule type/status/security flags (a Diagnostic carries none). Cached
  // for the session; a missing asset degrades to an empty catalog, never throws.
  initRuleCatalog(context.extensionUri.fsPath);

  // Detect whether this workspace is a Dart/Flutter project so the UI can
  // show appropriate welcome content instead of a misleading "Enable" button.
  // getProjectRoot() searches workspace root then one-level-deep subdirectories.
  const root = getProjectRoot();
  const isDartProject = root !== undefined;
  void vscode.commands.executeCommand('setContext', 'saropaLints.isDartProject', isDartProject);
  updateSidebarSectionVisibility();
  registerSidebarSectionVisibility(context);

  const cfg = getConfig();
  const relatedRuleTelemetry = createRelatedRuleTelemetry(context.workspaceState);
  setRuleExplainTelemetry((event, props = {}) => {
    if (event === 'open') {
      relatedRuleTelemetry.track('ruleExplain.open', props);
      return;
    }
    if (event === 'relatedClick') {
      relatedRuleTelemetry.track('ruleExplain.relatedClick', props);
      return;
    }
    relatedRuleTelemetry.track('ruleExplain.docClick', props);
  });

  let enabled = cfg.get<boolean>('enabled', true) ?? true;

  // Auto-enable when saropa_lints is already in pubspec.yaml but the user
  // has not explicitly set `saropaLints.enabled`, so existing adopters are not
  // left with integration inactive — no files are touched; we flip the workspace flag.
  if (!enabled && isDartProject) {
    const inspection = cfg.inspect<boolean>('enabled');
    const explicitlySet = inspection?.workspaceValue !== undefined
      || inspection?.workspaceFolderValue !== undefined;
    if (!explicitlySet && root && hasSaropaLintsDep(root)) {
      enabled = true;
      // Fire-and-forget: persist so subsequent activations skip this check.
      void cfg.update('enabled', true, vscode.ConfigurationTarget.Workspace);
    }
  }

  // Match disk-backed violation report so `saropaLints.hasViolations` is correct on first tick.
  updateContext(enabled, root ? hasViolations(root) : false);

  // ── Hoisted setup variables ───────────────────────────────────────────
  // Declared above the try/catch guard so the command registration block
  // at the end of activate() always executes — even if an error aborts
  // setup partway. When setup fails, providers stay undefined and the
  // specific command that touches them throws a meaningful runtime error
  // instead of the opaque "command not found" from a skipped registration.
  let todosAndHacksProvider!: TodosAndHacksTreeProvider;
  let driftAdvisorProvider!: DriftAdvisorTreeProvider;
  let scanOnSaveController!: ScanOnSaveController;
  let issuesProvider!: IssuesTreeProvider;
  let hotspotReviewState!: SecurityHotspotReviewStateService;
  let summaryProvider!: SummaryTreeProvider;
  let suppressionsProvider!: SuppressionsTreeProvider;
  let configProvider!: ConfigTreeProvider;
  let securityProvider!: SecurityPostureTreeProvider;
  let fileRiskProvider!: FileRiskTreeProvider;
  let rulePacksWebviewProvider!: RulePacksWebviewProvider;
  let analysisOptimizerProvider!: AnalysisOptimizerWebviewProvider;
  let pubspecValidator!: PubspecValidation;
  // Functions get stub defaults so commands degrade with a log warning when setup fails.
  const _setupStub = (name: string) => () => {
    console.warn(`[Saropa Lints] ${name}() called but activation setup did not complete.`);
  };
  let refreshAllSections = _setupStub('refreshAllSections');
  let reloadOpenDashboardsForLocale = _setupStub('reloadOpenDashboardsForLocale');
  let updateIssuesViewMessage = _setupStub('updateIssuesViewMessage');
  let refreshAll = _setupStub('refreshAll');
  let updateAllStatusBars: (preloadedData?: ViolationsData) => void = _setupStub('updateAllStatusBars');
  let extVersion = '0.0.0';
  let driftAdvisorRefreshInProgress = false;
  let vibrancyData: VibrancyStatusData | null = null;
  // Latest model behind the hover; the click menu shows the same rows.
  let statusBarModel: StatusBarModel | undefined;

  try {

  todosAndHacksProvider = new TodosAndHacksTreeProvider();
  const driftAdvisorDiagCollection = vscode.languages.createDiagnosticCollection('Saropa Drift Advisor');
  context.subscriptions.push(driftAdvisorDiagCollection);
  driftAdvisorProvider = new DriftAdvisorTreeProvider(driftAdvisorDiagCollection);

  // Scan-on-save (plans/PLAN_scan_only_diagnostics.md, Lane 2): the default
  // delivery path for `saropaLints.enabled` — no separate toggle. Findings
  // are published as diagnostics on this collection, not by the in-process
  // analyzer plugin (which Lane 2 makes opt-in).
  const scanOnSaveDiagCollection = vscode.languages.createDiagnosticCollection('saropa_lints');
  context.subscriptions.push(scanOnSaveDiagCollection);
  scanOnSaveController = new ScanOnSaveController(
    scanOnSaveDiagCollection,
    getProjectRoot,
    getSharedOutputChannel(),
    context.globalState,
  );
  context.subscriptions.push(scanOnSaveController);
  // Small machine, no live-analysis limits configured yet: offer them once.
  void maybeOfferSmallMachineTuning(context.globalState, getProjectRoot());
  setScanSuspendedProvider(() => scanOnSaveController.isDaemonSuspended);

  // Pubspec validation: inline diagnostics for dependency ordering,
  // version syntax, and constraint issues on pubspec.yaml.
  // Listeners are registered centrally in extension-activation.ts to
  // share a single pubspec.yaml watcher with SDK diagnostics.
  pubspecValidator = createPubspecValidation(context);

  // Quick-fix code actions for pubspec validation diagnostics
  // (caret/pin syntax, publish_to, blank lines, resolution workspace)
  context.subscriptions.push(
    vscode.languages.registerCodeActionsProvider(
      { language: 'yaml', pattern: '**/pubspec.yaml' },
      new PubspecCodeActionProvider(),
      { providedCodeActionKinds: [vscode.CodeActionKind.QuickFix] },
    ),
  );

  // Deliberate: issuesProvider, summaryProvider, securityProvider, and
  // fileRiskProvider are constructed but NEVER registered as VS Code tree
  // views (only the sectioned-sidebar providers below get
  // registerTreeDataProvider). They exist as in-memory data sources for the
  // Findings Dashboard and the palette-only `saropaLints.*.copyAsJson`
  // export commands. Do not "fix" this by registering them or deleting them
  // as dead code — product decision, flagged in the (now archived)
  // plans/history sidebar_view_inventory audit.
  issuesProvider = new IssuesTreeProvider(context.workspaceState);
  // Wire up dispose so the severity config watcher is cleaned up on deactivation.
  context.subscriptions.push(issuesProvider);
  hotspotReviewState = new SecurityHotspotReviewStateService(context.workspaceState);
  summaryProvider = new SummaryTreeProvider(context.workspaceState);
  suppressionsProvider = new SuppressionsTreeProvider();
  configProvider = new ConfigTreeProvider();
  // Sectioned sidebar: each VS Code view (Banner / Editor dashboards / Actions /
  // Status / Settings / Triage / Help) is its own collapsible panel. Items
  // inside each panel are flat leaves only — the panel title bar is the
  // only collapse handle, no chevrons appear next to rows.
  const sectionProviders = createSidebarSectionProviders(context.workspaceState, configProvider);
  // Live sidebar badges (Phase 1, PHASE1_BADGES_AND_EMPTY_STATES): VS Code's
  // TreeView API only exposes a badge on the `TreeView` handle returned by
  // `createTreeView` (`treeView.badge = {value, tooltip}`), not on a
  // `registerTreeDataProvider` registration or on individual `TreeItem`s. All
  // sections below were switched from `registerTreeDataProvider` to
  // `createTreeView` (previously only the Dashboards view used it, to set a
  // version-stamped title) so every section CAN carry a badge; sections
  // without a badge builder (see `FlatSectionProvider.getBadge`) simply get
  // `undefined`, which clears/omits the badge instead of showing a stale one.
  // Keyed by viewId so refreshAllSections can look up the right handle for
  // each provider without threading extra state through FlatSectionProvider.
  const sectionTreeViews = new Map<string, vscode.TreeView<SectionNode>>();
  refreshAllSections = (): void => {
    // Compute the sidebar data snapshot ONCE for this cycle. Every provider's
    // getChildren / getBadge then reads a cache hit — no per-provider
    // invalidate-and-rebuild churn.
    prepareRefreshCycle(context.workspaceState);
    for (const p of sectionProviders) {
      p.refresh();
      const treeView = sectionTreeViews.get(p.viewId);
      if (treeView) treeView.badge = p.getBadge();
    }
    updateSidebarSectionContext(context.workspaceState);
  };
  for (const provider of sectionProviders) {
    const treeView = vscode.window.createTreeView(provider.viewId, {
      treeDataProvider: provider,
    });
    // The Dashboards panel (which now also hosts Help via its "..." overflow
    // menu) surfaces the installed version in its title. The version must NOT
    // be baked into the localized view name: that would freeze the string per
    // release, force a manual bump every version, and become a perpetual
    // missing translation in all 24 locales. Inject it at runtime via
    // `treeView.title` so it tracks package.json automatically while the view
    // name stays localized through package.nls.
    if (provider.viewId === SECTION_VIEW_IDS.editorDashboards) {
      const extVersion = (context.extension.packageJSON as { version: string }).version;
      treeView.title = `${l10n('sidebarShell.dashboardsViewTitle')} (v${extVersion})`;
    }
    // Set the initial badge — refreshAllSections keeps it current afterward.
    treeView.badge = provider.getBadge();
    sectionTreeViews.set(provider.viewId, treeView);
    context.subscriptions.push(treeView);
  }
  updateSidebarSectionContext(context.workspaceState);

  securityProvider = new SecurityPostureTreeProvider();
  fileRiskProvider = new FileRiskTreeProvider(context.workspaceState);

  // The dedicated "Suggestions" sidebar view was removed: its long
  // "Enable the X rule pack" list was noise. Proactive pack discovery now flows
  // through the single startup toast (maybeShowStartupSuggestion) whose action
  // opens the Manage Rule Packs webview — the one surface that lists every
  // applicable pack with a toggle and an "Enable all recommended packs" button.

  context.subscriptions.push(
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (
        SIDEBAR_SECTION_CONFIG_KEYS.some((rel) =>
          e.affectsConfiguration(sidebarSectionContextKey(rel)),
        )
      ) {
        refreshAllSections();
      }
      if (e.affectsConfiguration('saropaLints.enabled') || e.affectsConfiguration('saropaLints.tier')) {
        refreshAllSections();
      }
    }),
  );

  context.subscriptions.push(
    todosAndHacksProvider.onDidChangeTreeData(() => {
      refreshAllSections();
    }),
    driftAdvisorProvider.onDidChangeTreeData(() => {
      refreshAllSections();
    }),
  );

  rulePacksWebviewProvider = new RulePacksWebviewProvider(context.extensionUri, context.workspaceState);
  registerAnalyzerExcludeDiffProvider(context);
  analysisOptimizerProvider = new AnalysisOptimizerWebviewProvider(context.extensionUri);
  // Phase 4 (PLAN_extension_ui_redesign.md): the Rules & Tiers dashboard's Config file tab embeds
  // the optimizer's live body and forwards its button clicks — wire the reference once both
  // providers exist rather than at either constructor (avoids an activation ordering dependency).
  rulePacksWebviewProvider.setAnalysisOptimizerProvider(analysisOptimizerProvider);
  reloadOpenDashboardsForLocale = (): void => {
    refreshFindingsDashboardIfOpen(context);
    rulePacksWebviewProvider.refresh();
    analysisOptimizerProvider.refresh();
    if (VibrancyReportPanel.currentPanel) {
      void vscode.commands.executeCommand('saropaLints.packageVibrancy.showReport');
    }
    refreshCodeHealthDashboardIfOpen();
  };

  registerCrossFileCommands(context);
  // Stale ignore commands — detect and auto-remove dead // ignore: comments.
  // Returns a DiagnosticCollection added to subscriptions for cleanup.
  context.subscriptions.push(registerStaleIgnoreCommands(context));
  // Accepted-findings list (saropa_accepted.yaml): "Check Accepted Findings"
  // command plus the "Accept <rule> in this file…" lightbulb on findings.
  context.subscriptions.push(registerAcceptedFindingsCommands(context));
  // Config audit: "Check Config Files" over .vscode settings/launch and ARB
  // files (dart run saropa_lints:config_audit), with quick fixes and
  // run-on-save once it has run.
  registerConfigAudit(context);
  // "Which baseline settings hide findings in this file?" (editor/explorer menus).
  context.subscriptions.push(registerBaselineExplainCommand());
  registerAuditCommand(context);
  // Live l10n key validation — squiggles on missing keys / param mismatches.
  registerL10nDiagnostics(context);
  // Dead-key detection — hints on en.json keys never referenced in source.
  registerL10nDeadKeys(context);
  // Extension-native check (non-Dart): flags a closed bugs/*.md report still
  // sitting in bugs/ instead of plans/history/ — see ISSUE_REPORT_GUIDE.md.
  registerBugArchivalCheck(context);
  // Mirror image of the above: flags a still-open report filed under the
  // configured archive/history glob instead of the open-issues directory.
  registerDocPlacementCheck(context);
  // Suggests excluding no-analysis folders via dart.analysisExcludedFolders
  // (setting saropaLints.analyzerExclusions.enabled, default on).
  registerAnalyzerExclusions(context);
  registerProjectMapCommand(context);
  registerHealthCodeLens(context);

  let todosAndHacksSaveDebounce: ReturnType<typeof setTimeout> | undefined;
  context.subscriptions.push(
    vscode.workspace.onDidSaveTextDocument((doc) => {
      const base = doc.uri.fsPath.replaceAll('\\', '/');
      if (base.endsWith('/analysis_options.yaml') || base.endsWith('/analysis_options_custom.yaml')) {
        // Invalidate the disabled-rules cache so tree views pick up
        // rule enable/disable changes on the next refresh.
        invalidateDisabledRulesCache();
        // Refresh on EITHER file now (Phase 4 fix): the Rules & Tiers dashboard's Config file tab
        // reads and writes 8 top-level keys that live ONLY in analysis_options_custom.yaml
        // (max_issues, output, platforms, severities, banned_usage, saropa_tier, runtime_tier,
        // diagnostic_statistics — see customConfigYaml.ts). Before Phase 4, this branch only fired
        // for analysis_options.yaml, so an external edit to the custom file (another editor, git
        // pull, another VS Code window) never re-rendered the open dashboard — it silently went
        // stale until the user manually clicked Refresh. The optimizer panel only reads
        // analysis_options.yaml's `analyzer.exclude`, so it does not need the custom-file trigger,
        // but refreshing it unconditionally here is harmless (it no-ops without an open panel).
        rulePacksWebviewProvider.refresh();
        analysisOptimizerProvider.refresh();
        // The plugins block feeds the On / Off / Partly off switch.
        refreshAll();
        updateAllStatusBars();
      }
      const cfg = vscode.workspace.getConfiguration('saropaLints.todosAndHacks');
      if (!cfg.get<boolean>('workspaceScanEnabled', false)) return;
      if (!cfg.get<boolean>('autoRefresh', true)) return;
      const folder = vscode.workspace.getWorkspaceFolder(doc.uri);
      if (!folder) return;
      if (todosAndHacksSaveDebounce) clearTimeout(todosAndHacksSaveDebounce);
      todosAndHacksSaveDebounce = setTimeout(() => {
        todosAndHacksSaveDebounce = undefined;
        todosAndHacksProvider.refresh();
      }, 600);
    }),
  );

  // Sync Issues view context keys for menu enablement (filter, suppression, focus badges).
  updateIssuesViewMessage = (): void => {
    const state = issuesProvider.getFilterState();
    const focused = issuesProvider.getFocusedFile();
    void vscode.commands.executeCommand('setContext', 'saropaLints.hasIssuesFilter', state.hasActiveFilters);
    void vscode.commands.executeCommand('setContext', 'saropaLints.hasSuppressions', state.hasSuppressions);
    void vscode.commands.executeCommand('setContext', 'saropaLints.hasFocusedFile', focused !== undefined);
  };
  updateIssuesViewMessage();

  context.subscriptions.push(
    issuesProvider.onDidChangeTreeData(() => {
      refreshFindingsDashboardIfOpen(context);
      updateIssuesViewMessage();
    }),
  );

  registerIssueCommands(issuesProvider, context);
  registerCodeLensProvider(context);
  registerInlineAnnotations(context);

  context.subscriptions.push({
    dispose: () => {
      if (todosAndHacksSaveDebounce) clearTimeout(todosAndHacksSaveDebounce);
    },
  });

  refreshAll = () => {
    const root = getProjectRoot();
    syncRuleMetadataFromViolations(root ? readViolations(root) : null);
    issuesProvider.refresh();
    refreshAllSections();
    summaryProvider.refresh();
    suppressionsProvider.refresh();
    configProvider.refresh();
    securityProvider.refresh();
    fileRiskProvider.refresh();
    rulePacksWebviewProvider.refresh();
    invalidateCodeLenses();
    updateIssuesViewMessage();
    // D3: Invalidate cache then refresh inline annotations for new data.
    invalidateAnnotationCache();
    updateAnnotationsForAllEditors();
  };

  void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.connected', false);
  // Sync integration toggle button state on startup so toolbar shows correct icon immediately.
  void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.integration', vscode.workspace.getConfiguration('saropaLints.driftAdvisor').get<boolean>('integration', false));

  let driftAdvisorPollTimer: ReturnType<typeof setInterval> | undefined;
  function scheduleDriftAdvisorPoll(): void {
    if (driftAdvisorPollTimer) {
      clearInterval(driftAdvisorPollTimer);
      driftAdvisorPollTimer = undefined;
    }
    const cfg = vscode.workspace.getConfiguration('saropaLints.driftAdvisor');
    if (!cfg.get<boolean>('integration', false)) return;
    const ms = cfg.get<number>('pollIntervalMs', 30000);
    if (ms <= 0) return;
    driftAdvisorPollTimer = setInterval(() => {
      void vscode.commands.executeCommand('saropaLints.driftAdvisor.refresh');
    }, ms);
  }
  scheduleDriftAdvisorPoll();
  if (vscode.workspace.getConfiguration('saropaLints.driftAdvisor').get<boolean>('integration', false)) {
    void vscode.commands.executeCommand('saropaLints.driftAdvisor.refresh');
  }
  // Poll dispose + workspace listeners registered together (one subscription batch).
  context.subscriptions.push(
    {
      dispose: () => {
        if (driftAdvisorPollTimer) clearInterval(driftAdvisorPollTimer);
      },
    },
    // The standalone Saropa Drift Advisor extension being enabled/disabled mid-session
    // flips our duplicate-suppression decision. Re-evaluate the Problems publish from
    // the cached issue set (no network re-fetch) so the second copy disappears the
    // moment the standalone extension activates, and returns if it is disabled.
    vscode.extensions.onDidChange(() => {
      driftAdvisorProvider.reevaluateDiagnostics();
    }),
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (!e.affectsConfiguration('saropaLints')) return;
      if (e.affectsConfiguration('saropaLints.uiLanguage')) {
        applyUiLocalePreference();
        refreshAllSections();
        reloadOpenDashboardsForLocale();
      }
      if (e.affectsConfiguration('saropaLints.violationsGroupBy')) {
        issuesProvider.setGroupBy(parseViolationsGroupBy(vscode.workspace.getConfiguration('saropaLints')));
      }
      const c = getConfig();
      const en = c.get<boolean>('enabled', true) ?? true;
      updateContext(en, issuesProvider.hasViolations());
      refreshAll();
      if (e.affectsConfiguration('saropaLints.todosAndHacks')) {
        todosAndHacksProvider.refresh();
      }
      // Status bars must update when config changes (e.g. tier changed via Settings UI).
      updateAllStatusBars();
      if (e.affectsConfiguration('saropaLints.driftAdvisor')) {
        // Keep toolbar toggle icon in sync when setting changes via Settings UI.
        void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.integration', vscode.workspace.getConfiguration('saropaLints.driftAdvisor').get<boolean>('integration', false));
        void vscode.commands.executeCommand('saropaLints.driftAdvisor.refresh');
        scheduleDriftAdvisorPoll();
      }
    }),
    vscode.workspace.onDidChangeWorkspaceFolders(() => {
      invalidateProjectRoot();
      refreshAll();
    }),
    // A pubspec.yaml created after activation (clone finishing, mount settling,
    // `dart create`) means the cached "no project" verdict is stale. Invalidate
    // so the next getProjectRoot() call re-discovers it and the status bar /
    // scan-on-save pipeline recover without a window reload.
    ...(() => {
      const watcher = vscode.workspace.createFileSystemWatcher('**/pubspec.yaml', false, true, true);
      watcher.onDidCreate(() => {
        invalidateProjectRoot();
        refreshAll();
      });
      return [watcher];
    })(),
  );

  const violationsPath = (): string | null => {
    const root = getProjectRoot();
    return root ? path.join(saropaLintsDataPath(root), 'violations.json') : null;
  };
  // Debounce refresh when violations.json changes to avoid rapid successive updates.
  let refreshDebounceTimer: ReturnType<typeof setTimeout> | undefined;
  const debouncedRefresh = () => {
    if (refreshDebounceTimer) clearTimeout(refreshDebounceTimer);
    refreshDebounceTimer = setTimeout(() => {
      refreshDebounceTimer = undefined;
      // W5/W6/H1: Record snapshot BEFORE refreshing views so tree providers
      // see the updated history (avoids stale findPreviousScore reads).
      const root = getProjectRoot();
      if (root) {
        const data = readVisibleViolations(root);
        if (data) {
          syncRuleMetadataFromViolations(readViolations(root));
          const { history, appended } = appendSnapshot(context.workspaceState, data);
          refreshAll();
          updateAllStatusBars(data);
          updateContext(getConfig().get<boolean>('enabled', true) ?? true, issuesProvider.hasViolations());
          runCelebrationIfNeeded(context.workspaceState, root, history, appended);
          // After a successful scan, ask for a store rating (once ever), so the
          // user has seen results before being asked.
          void maybePromptForRating(context);

          // Fire the deferred tier-change toast now that live diagnostics
          // have settled — the dashboard and this toast read the same source.
          if (pendingTierChangeInfo) {
            // Cancel the safety fallback — live data arrived in time.
            if (tierChangeFallbackTimer) {
              clearTimeout(tierChangeFallbackTimer);
              tierChangeFallbackTimer = undefined;
            }
            const info = pendingTierChangeInfo;
            pendingTierChangeInfo = undefined;
            const postTotal = data.summary?.totalViolations ?? data.violations.length;

            // Count critical+high in one pass for the auto-filter decision.
            let critHigh = 0;
            for (const v of data.violations) {
              if (v.impact === 'critical' || v.impact === 'high') critHigh++;
            }

            // Auto-filter on upgrade when there are many violations and some are critical/high.
            if (info.isUpgrade && postTotal > 50 && critHigh > 0) {
              issuesProvider.setImpactFilter(new Set(['critical', 'high']));
              issuesProvider.setSeverityFilter(new Set(['error', 'warning', 'info']));
              updateIssuesViewMessage();
            }

            // Clear the dashboard's "Re-analyzing..." indicator now that
            // live diagnostics have settled and the rebuild is shipping.
            postDashboardAnalysisProgress('completed');

            void showTierChangeNotification({
              tierLabel: info.tierLabel,
              isUpgrade: info.isUpgrade,
              postTotal,
              criticalPlusHigh: critHigh,
              delta: postTotal - info.preTierTotal,
            });
          }
          return;
        }
      }
      // Fallback: no root or no data — still refresh views.
      syncRuleMetadataFromViolations(null);
      refreshAll();
    }, 300);
  };
  context.subscriptions.push({
    dispose: () => {
      if (refreshDebounceTimer) clearTimeout(refreshDebounceTimer);
      if (regressionNudgeTimer) clearTimeout(regressionNudgeTimer);
      if (tierChangeFallbackTimer) clearTimeout(tierChangeFallbackTimer);
    },
  });
  // The watched path derives from the project root, which is undefined in a
  // window opened with no folder — and was captured ONCE at activation, so such
  // a window never watched violations.json for the rest of the session even
  // after a folder was added (the common "VS Code restored my session" flow).
  // Re-run on folder changes, disposing the previous watcher so repeated
  // changes cannot stack duplicates that each fire debouncedRefresh.
  let violationsWatcher: vscode.FileSystemWatcher | undefined;
  // `null` (no root yet) is a distinct starting value from `undefined` so the
  // first call still registers when violationsPath() legitimately returns null.
  let watchedViolationsPath: string | null | undefined;
  const watchViolations = () => {
    const p = violationsPath();
    if (p === watchedViolationsPath) return;
    violationsWatcher?.dispose();
    violationsWatcher = undefined;
    watchedViolationsPath = p;
    if (!p) return;
    violationsWatcher = vscode.workspace.createFileSystemWatcher(p);
    violationsWatcher.onDidChange(debouncedRefresh);
    violationsWatcher.onDidCreate(debouncedRefresh);
  };
  watchViolations();
  context.subscriptions.push(
    vscode.workspace.onDidChangeWorkspaceFolders(watchViolations),
    { dispose: () => violationsWatcher?.dispose() },
  );

  // ── Keep the analyzer-plugin row honest ─────────────────────────────────
  // Watches every workspace root's analysis_options.yaml, reconciles a stale
  // disable-ownership claim, and re-registers when folders change. See
  // analyzerPluginWatch.ts for why each of those three parts is needed.
  // The open Health Panel is redrawn too: its Live Analysis card (and the
  // LSP conflict warning) read the same plugins: block this watcher tracks.
  const refreshAfterOptionsChange = (): void => {
    refreshAll();
    HealthPanel.refreshIfOpen();
  };
  registerAnalyzerPluginWatchers(context, refreshAfterOptionsChange, (message) =>
    getSharedOutputChannel().appendLine(message),
  );

  // ── Offer to reconcile a divergence the user probably did not intend ─────
  // Fire-and-forget so a modal-ish notification never delays activation, and
  // only for the primary root: the sidebar renders one root, so prompting per
  // folder in a multi-root window would stack notifications about rows the user
  // cannot even see. Silent unless the two switches disagree in one of the two
  // states that is not a legitimate default — see pluginDivergencePrompt.ts.
  {
    const divergenceRoot = getProjectRoot();
    if (divergenceRoot) void surfacePluginDivergence(context, divergenceRoot);
  }

  // ── Auto-analyze on dependency changes ──────────────────────────────────
  // When pubspec.lock changes (after `pub get` / `pub upgrade` / extension
  // update that resolves new packages), stale violations.json no longer
  // reflects the current dependency tree.  This watcher debounces rapid
  // lock-file rewrites (burst `pub get` calls) and cancel-restarts: each
  // new change resets the timer so only one trailing analysis runs.
  {
    let depChangeTimer: ReturnType<typeof setTimeout> | undefined;
    // Guard against overlapping analysis runs — if a run is already in
    // flight (from the manual "Analyze" button or a prior timer fire),
    // skip the auto-trigger to avoid double progress toasts and contention.
    let analysisInFlight = false;

    const triggerAnalysisAfterDependencyChange = () => {
      // Cancel-restart: clear any pending timer so the most recent
      // pubspec.lock write wins and only one analysis runs.
      if (depChangeTimer) clearTimeout(depChangeTimer);

      // 10 s debounce — long enough for `pub get` to settle in a
      // multi-package workspace, short enough to feel responsive.
      // Vibrancy uses 30 s because its scan is much heavier; analysis
      // is lighter and the user expects near-immediate feedback.
      depChangeTimer = setTimeout(async () => {
        depChangeTimer = undefined;
        const cfg = getConfig();
        if (!(cfg.get<boolean>('runAnalysisAfterDependencyChange', true) ?? true)) return;
        if (analysisInFlight) return;
        analysisInFlight = true;
        try {
          const ok = await runAnalysisCommand(context);
          if (ok) {
            refreshAll();
            updateAllStatusBars();
            updateContext(
              cfg.get<boolean>('enabled', true) ?? true,
              issuesProvider.hasViolations(),
            );
          }
        } finally {
          analysisInFlight = false;
        }
      }, 10_000);
    };

    const depWatcher = vscode.workspace.createFileSystemWatcher('**/pubspec.lock');
    depWatcher.onDidChange(triggerAnalysisAfterDependencyChange);
    depWatcher.onDidCreate(triggerAnalysisAfterDependencyChange);
    // A resolved-version change (after `pub upgrade`) may bring the project into
    // range of a semver-gated migration pack; surface it through the single
    // coalesced suggestion toast rather than a competing per-pack notification.
    depWatcher.onDidChange(() => void maybeShowStartupSuggestion(context));
    depWatcher.onDidCreate(() => void maybeShowStartupSuggestion(context));
    context.subscriptions.push(depWatcher, {
      dispose: () => { if (depChangeTimer) clearTimeout(depChangeTimer); },
    });
  }

  // Surface applicable rule-pack suggestions in one coalesced toast on activation
  // (deferred so it never blocks startup); subsequent offers fire from the
  // pubspec.lock watcher above. The in-flight guard in the nudge collapses any
  // overlap between this timer and the watcher to a single notification.
  setTimeout(() => void maybeShowStartupSuggestion(context), 4_000);

  // R7: once-per-workspace nudge — a project that dev-depends on Drift Advisor but
  // lacks the Log Capture extension is missing the third suite lens. Deferred and
  // self-gated so it never blocks startup and never re-nags.
  setTimeout(() => void maybeNudgeSuiteAwareness(context), 5_000);

  syncRuleMetadataFromViolations(root ? readViolations(root) : null);

  extVersion = (context.extension.packageJSON as { version: string }).version;

  const statusBarItem = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 100);
  context.subscriptions.push(statusBarItem);

  // One status bar item: switch state + score in the text; route, memory,
  // workspace issues and details go in the tooltip. Every render sets
  // `command` to showStatusBarMenu (the toggle is one row in it, not the click action).

  // Memory / system-health / workspace-readiness state, computed by
  // updateMemoryStatusBar and rendered into the single item (tooltip lines,
  // plus a warning background when it is a problem). Undefined = nothing to report.
  let memoryStatus: { text: string; hints: string[]; memory: MemoryModel | undefined; background: vscode.ThemeColor | undefined } | undefined;

  // System health snapshot pushed from the process monitor.
  let systemHealthSnapshot: DartProcessSnapshot | null = null;
  // Saropa RSS trend and history from the process monitor's ring buffer.
  let saropaTrend: RssTrend = RssTrend.Unknown;
  let saropaRssHistory: readonly number[] = [];
  // Extension host memory and trend — the Node.js process running this extension.
  let hostMemory: ExtensionHostMemory | undefined;
  let hostTrend: RssTrend = RssTrend.Unknown;
  // Full assessment (level plus what tripped it), not just the level: the
  // status bar has to name the trigger, and re-deriving it here would let
  // this file and the monitor disagree the next time thresholds change.
  let systemHealthAssessment: HealthAssessment = {
    level: HealthLevel.Healthy,
    trigger: HealthTrigger.None,
    orphanCount: 0,
  };
  // Plugin-level memory pressure state — fed by the MemoryPressureWatcher
  // watching memory_state.json. Takes priority over process-level health.
  let memoryPressureState: MemoryPressureState | null = null;
  // Cached workspace readiness — refreshed once at activation and whenever
  // the readiness command is invoked. Avoids running the filesystem-heavy
  // hazard scan on every status bar poll tick.
  let cachedReadinessText: string | undefined;
  // Issue names for the status bar tooltip's Problems section.
  let cachedReadinessLines: string[] = [];

  /**
   * Pick the background for the memory status bar item.
   *
   * Red is deliberately rationed. Previously any non-empty pressure suffix
   * forced `statusBarItem.errorBackground`, so an informational level-1 shed
   * (a few expensive rules stood down, analysis otherwise intact) looked
   * exactly as alarming as "all rules paused" — and a red badge that fires
   * for non-problems stops meaning anything. Error red is now reserved for
   * bands the user must act on; softer bands get warning yellow, and purely
   * informational ones get the default background (undefined) so they read
   * as a note rather than an alarm. Theme colors only, never raw hex, so the
   * item follows the user's light/dark theme.
   *
   * @param pressureActive whether a plugin memory-pressure band is showing;
   *   when false the process-level health level decides the color.
   */
  const memoryStatusBarBackground = (
    pressureActive: boolean,
  ): vscode.ThemeColor | undefined => {
    if (pressureActive) {
      // The id (or "no background") is decided by the band table itself so
      // the color can be unit-tested without a VS Code host.
      const colorId = pressureBackgroundColorId(memoryPressureState);
      return colorId ? new vscode.ThemeColor(colorId) : undefined;
    }
    // Process-level health: only Critical earns red; Warning stays yellow.
    return systemHealthAssessment.level === HealthLevel.Critical
      ? new vscode.ThemeColor('statusBarItem.errorBackground')
      : new vscode.ThemeColor('statusBarItem.warningBackground');
  };

  /** Arrow suffix after a size when its RSS trend is known (" ↑", " ↓", " →"). */
  const trendArrow = (t: RssTrend): string =>
    t === RssTrend.Rising ? ' ↑' : t === RssTrend.Falling ? ' ↓' : t === RssTrend.Stable ? ' →' : '';

  /**
   * Compute the memory/system-health state for the single status bar item
   * (stored in `memoryStatus`; undefined when there is nothing to report).
   * Plugin-level memory pressure takes priority over aggregate process RSS.
   * `hints` are the summary sentences shown bold above the Memory table;
   * `memory` is the per-process detail (see buildMemoryModel).
   */
  const updateMemoryStatusBar = () => {
    const memPressureSuffix = memoryPressureSuffix(memoryPressureState);
    let text: string | undefined;
    const hints: string[] = [];

    if (memPressureSuffix) {
      text = memPressureSuffix;
      const line = memoryPressureTooltipLine(memoryPressureState);
      if (line) hints.push(line);
    } else if (systemHealthSnapshot) {
      // Delegate the wording to the health module so the text always names
      // whatever actually tripped the level.
      text = systemHealthStatusBarText(systemHealthSnapshot, systemHealthAssessment);
      if (text) hints.push(text);
    }

    // Machine-wide RAM: shown in the Memory table always (when available),
    // and promoted to the status bar text when free RAM is below the
    // configured threshold and no saropa-specific or memory-pressure issue
    // is already displayed.
    const systemMem = processMonitor.getLastSystemMemory();
    if (systemMem && !text) {
      const config = vscode.workspace.getConfiguration('saropaLints.systemHealth');
      const threshold = config.get<number>('systemMemoryWarningPercent', 15);
      if (systemMem.freeFraction * 100 < threshold) {
        text = l10n('systemHealth.statusBar.systemLow', {
          free: formatBytes(systemMem.freeBytes),
          total: formatBytes(systemMem.totalBytes),
        });
        hints.push(text);
      }
    }

    // Extension host RSS warning — surface when no higher-priority issue is
    // showing and the host process itself is consuming too much memory.
    // This was the blind spot in the 2026-09-05 crash: Dart processes
    // were fine, but the Electron/Node host exhausted memory.
    if (!text && hostMemory) {
      const hostConfig = vscode.workspace.getConfiguration('saropaLints.systemHealth');
      const hostWarningGB = hostConfig.get<number>('extensionHostWarningGB', 1);
      if (hostMemory.rssBytes / 1_073_741_824 >= hostWarningGB) {
        text = l10n('systemHealth.statusBar.extensionHostWarning', {
          size: formatBytes(hostMemory.rssBytes),
        });
        hints.push(text);
      }
    }

    // Workspace readiness — lowest priority for the status bar text. Its
    // issues are listed by name under Problems, not repeated here.
    if (!text && cachedReadinessText) text = cachedReadinessText;

    // Per-process breakdown + machine RAM as the Memory table.
    const memory = systemHealthSnapshot || systemMem
      ? buildMemoryModel({
          snap: systemHealthSnapshot ?? undefined,
          assessment: systemHealthAssessment,
          saropaTrendArrow: trendArrow(saropaTrend),
          saropaRising: saropaTrend === RssTrend.Rising,
          rssHistory: saropaRssHistory,
          extHost: hostMemory,
          extHostTrendArrow: trendArrow(hostTrend),
          systemRam: systemMem ?? undefined,
        })
      : undefined;

    memoryStatus = text
      ? { text, hints, memory, background: memoryStatusBarBackground(memPressureSuffix !== undefined) }
      : undefined;
  };

  // Renders the one status bar item. Text = switch state + score; everything
  // else (route, memory, workspace issues, details) is tooltip. Warning
  // background when the switch is not On or memory/workspace needs attention.
  // Click opens the status menu (never toggles); the toggle is one menu row.
  function renderStatusBar(
    state: LintsSwitchState,
    scoreParts: Array<string | undefined>,
    badgeSuffix: string,
    details?: StatusBarInput['details'],
  ): void {
    const icon = state.kind === 'on' ? '$(checklist)' : '$(warning)';
    statusBarItem.text = `${icon} ${buildUnifiedStatusText(lintsSwitchLabel(state), scoreParts)}${badgeSuffix}`;
    const route = getRouteStatus();
    statusBarModel = buildStatusBarModel({
      kind: state.kind,
      partialOff: state.kind === 'partial' ? state.off : undefined,
      label: lintsSwitchLabel(state),
      extVersion,
      details,
      route: route ? { state: route.state, text: route.text, tip: route.tip } : undefined,
      readinessIssues: cachedReadinessLines,
      // Skipped Vibrancy pub queries show as a Problems row in this one item.
      pubSkips: getSkips().map((d) => (d.reasonKey ? l10n(d.reasonKey, d.reasonParams) : '')),
      memoryHints: memoryStatus?.hints ?? [],
      memory: memoryStatus?.memory,
    });
    const md = new vscode.MarkdownString(renderStatusBarTooltip(statusBarModel), true);
    md.supportHtml = true;
    md.isTrusted = { enabledCommands: [...STATUS_BAR_TRUSTED_COMMANDS] };
    statusBarItem.tooltip = md;
    statusBarItem.backgroundColor = state.kind === 'on'
      ? memoryStatus?.background
      : new vscode.ThemeColor('statusBarItem.warningBackground');
    statusBarItem.command = 'saropaLints.showStatusBarMenu';
    statusBarItem.show();
  }

  // Score parts and detail lines for the enabled state (extracted to keep
  // each function under the 50-line limit).
  function updateEnabledStatusBar(
    state: LintsSwitchState,
    preloadedData: ViolationsData | undefined,
    root: string | undefined,
    tier: string,
    showVibrancy: boolean,
    vibrancyLabel: string | null,
  ): void {
    // Live + disabled-filtered: the score matches the Problems panel and never
    // counts a muted rule. (Was the raw, file-based readViolations.)
    const data = preloadedData ?? (root ? readVisibleViolations(root) : null);
    const health = data ? computeHealthScore(data) : null;
    // Finding count folded into this single item (was a separate ⚠ entry).
    const badge = findingsBadge(data);

    updateMemoryStatusBar();

    let healthPart: string | undefined;
    if (health) {
      const prevScore = findPreviousScore(loadHistory(context.workspaceState));
      const delta = prevScore === undefined ? '' : ` ${formatScoreDelta(health.score, prevScore)}`;
      healthPart = `${health.score}%${delta}`;
    }
    // "Score pending": we have a report but it covers too little of the
    // project to score (partial IDE sweep) — surface a hint, not a blank.
    const scorePending = health === null && data !== null && isReportTooPartial(data);
    renderStatusBar(
      state,
      [healthPart, showVibrancy ? `V${vibrancyLabel}` : undefined],
      badge?.suffix ?? '',
      {
        tier,
        scorePercent: health?.score,
        scorePending,
        vibrancy: showVibrancy && vibrancyData !== null
          ? {
              label: vibrancyLabel ?? '',
              packageCount: vibrancyData.packageCount,
              suppressedCount: vibrancyData.suppressedCount,
              updateCount: vibrancyData.updateCount,
              actionCount: vibrancyData.actionCount,
            }
          : undefined,
        findings: badge ? { total: badge.total, errors: badge.errors } : undefined,
      },
    );
  }

  // Inner implementation of updateAllStatusBars, extracted so the outer
  // function can wrap it in a single try/catch without exceeding the
  // 50-line function limit.
  function updateAllStatusBarsInner(preloadedData?: ViolationsData): void {
    if (!isDartProject) {
      // Surface the version even outside a Dart workspace so users can verify
      // that a fresh build has loaded.
      statusBarItem.text = `$(checklist) Saropa Lints v${extVersion}`;
      statusBarItem.tooltip = `Saropa Lints v${extVersion} — open a folder containing pubspec.yaml to enable analysis.`;
      statusBarItem.backgroundColor = undefined;
      statusBarItem.command = 'saropaLints.showStatusBarMenu';
      statusBarItem.show();
      return;
    }
    const en = getConfig().get<boolean>('enabled', true) ?? true;
    // analysis_options.yaml is the tier source of truth (see tierConfig.ts) —
    // fall back to the saropaLints.tier setting only when no yaml tier is
    // configured, so the status bar can't show a tier that disagrees with
    // what actually gets scanned.
    const statusBarRoot = getProjectRoot();
    const state: LintsSwitchState = statusBarRoot
      ? getLintsSwitchState(statusBarRoot)
      : { kind: en ? 'on' : 'off' };
    const tier = (statusBarRoot && readTierFromAnalysisOptionsYaml(statusBarRoot))
      || (getConfig().get<string>('tier', 'recommended') ?? 'recommended');
    const showVibrancy =
      vscode.workspace.getConfiguration('saropaLints.packageVibrancy').get<boolean>('showInStatusBar', true) &&
      vibrancyData !== null;
    const vibrancyLabel = showVibrancy ? `${Math.round(vibrancyData!.averageScore / 10)}/10` : null;

    if (en) {
      updateEnabledStatusBar(state, preloadedData, statusBarRoot, tier, showVibrancy, vibrancyLabel);
    } else {
      memoryStatus = undefined;
      renderStatusBar(state, [], '', undefined);
    }
  }

  // Single unified status bar item showing lint score, tier, and vibrancy.
  // Accepts optional pre-loaded data to avoid re-reading violations.json from disk
  // when the caller already has it (e.g. debouncedRefresh).
  //
  // Top-level try/catch: if anything throws (corrupted workspaceState after
  // a VS Code hard crash, a malformed violations.json, an unexpected null)
  // the status bar MUST still render. Without this, statusBarItem.show()
  // never executes and the bar silently disappears — the user sees nothing
  // and has no idea the extension is broken. The catch block shows a visible
  // error state so the user can at least click through to About/diagnostics.
  updateAllStatusBars = (preloadedData?: ViolationsData) => {
    try {
      updateAllStatusBarsInner(preloadedData);
    } catch (err) {
      // Log to the shared output channel so the error is discoverable in
      // "Saropa Lints" output panel — console.error alone is invisible
      // to most users.
      const message = err instanceof Error ? err.message : String(err);
      console.error('[Saropa Lints] updateAllStatusBars failed:', err);
      getSharedOutputChannel().appendLine(
        `[ERROR] Status bar update failed: ${message}`,
      );

      // Render a visible error state — the bar must ALWAYS show so the user
      // knows the extension is loaded but degraded.
      statusBarItem.text = `$(error) ${l10n('statusBar.error.label')}`;
      statusBarItem.tooltip = l10n('statusBar.error.tooltip');
      statusBarItem.backgroundColor = new vscode.ThemeColor(
        'statusBarItem.errorBackground',
      );
      // Click always opens the menu; with no model it falls back to About.
      statusBarItem.command = 'saropaLints.showStatusBarMenu';
      statusBarItem.show();
    }
  };
  updateAllStatusBars();
  // A pub guard skip (or its clearing) changes the Problems rows, so re-render
  // the single status item; there is no separate footer item for it.
  context.subscriptions.push({ dispose: onGuardOutcome(() => updateAllStatusBars()) });

  // System health monitor: polls Dart/Flutter process memory and orphan count.
  const processMonitor = new ProcessMonitor();
  context.subscriptions.push(processMonitor);
  processMonitor.onSnapshot((snapshot, assessment) => {
    systemHealthSnapshot = snapshot;
    // Keep the trigger, not just the level — the status bar text depends on it.
    systemHealthAssessment = assessment;
    // Update trend and history after the monitor records the new RSS sample.
    saropaTrend = processMonitor.getSaropaTrend();
    saropaRssHistory = processMonitor.getRssHistory();
    // Extension host memory — sampled on each poll alongside Dart processes.
    hostMemory = processMonitor.getLastHostMemory();
    hostTrend = processMonitor.getHostTrend();
    updateAllStatusBars();
  });
  processMonitor.start();

  // One-shot session-start memory check, deferred 5s past activation (not
  // run inline here) so it never delays activation itself — activation-time
  // latency is user-visible as "VS Code feels slow to open", whereas a
  // notification arriving 5s later is unnoticed. Separate from
  // ProcessMonitor's own recurring low-memory check (10-minute throttle,
  // starts from whatever the machine looked like when the first poll ran)
  // because this one specifically answers "should I have started work at
  // all?" before any work has happened yet.
  setTimeout(() => {
    void (async () => {
      const config = vscode.workspace.getConfiguration('saropaLints.systemHealth');
      if (!config.get<boolean>('showNotifications', true)) return;
      const system = await querySystemMemory();
      if (!system) return;
      // Honor the user's configured threshold — a user who lowered it to 10%
      // did so to silence exactly this kind of nag on machines that idle near 15%.
      const warningPercent = config.get<number>('systemMemoryWarningPercent', 15);
      if (system.freeFraction * 100 >= warningPercent) return;
      void vscode.window.showInformationMessage(
        l10n('systemHealth.notification.sessionStartLow', {
          free: formatBytes(system.freeBytes),
          total: formatBytes(system.totalBytes),
        }),
      );
    })();
  }, 5_000);

  // Memory pressure watcher: reads memory_state.json written by the analyzer
  // plugin on shed-level transitions. Surfaces graduated rule shedding in the
  // status bar without polling — uses fs.watch on the reports directory.
  const memoryWatcher = new MemoryPressureWatcher();
  context.subscriptions.push(memoryWatcher);
  memoryWatcher.onStateChange((state) => {
    memoryPressureState = state;
    updateAllStatusBars();
    // Push shedding state to the Config Dashboard so it can mark shed rules
    // and render the shed-rules section without re-reading the JSON file.
    rulePacksWebviewProvider.setMemoryPressureState(state);
    // Prompt the user to enable rule shedding if pressure is detected but
    // shed_rules is not set. Shows once per session — see the function doc.
    promptEnableShedRulesIfNeeded(state);
    // Suspend the scan daemon when heavy shedding makes it pointless —
    // its warm AnalysisContextCollection costs ~1 GB+ and the few
    // remaining rules don't justify it. Resumes when pressure drops.
    scanOnSaveController.onMemoryPressureChange(state?.shedLevel ?? 0);
  });
  const memWatchRoot = getProjectRoot();
  if (memWatchRoot) {
    memoryWatcher.start(memWatchRoot);
  }

  registerCleanupCommand(context);
  // One-shot orphaned model-host preflight (llama-server/ollama left behind by
  // an earlier session). Registers its command immediately but defers the
  // process-table scan well past activation — see orphanPreflight.ts.
  registerOrphanPreflight(context);
  // One-shot audit of files.watcherExclude — recommends patterns that keep
  // VS Code's file watcher from tracking multi-GB heap dumps, build output,
  // and tooling caches that can exhaust memory and crash the host. Fires
  // first (10 s) so its patterns are in place before the hazard scan runs.
  setTimeout(() => void auditWatcherExcludes(context), 10_000);
  setTimeout(() => void auditNestedPackageRoots(context), 12_000);
  // One-shot scan for dangerously large files (heap dumps, oversized logs)
  // that the file watcher would try to track. Runs after the audit (15 s)
  // so files the user just auto-excluded don't trigger a redundant warning.
  setTimeout(() => void scanWorkspaceForHazards(), 15_000);
  // Compute initial workspace readiness after the hazard scan has had time
  // to run (20 s). The cached result feeds the status bar without re-running
  // the filesystem walk on every poll tick.
  setTimeout(() => {
    void gatherReadiness(processMonitor.getLastHostMemory()).then((r) => {
      cachedReadinessText = readinessStatusBarText(r);
      cachedReadinessLines = readinessTooltipLines(r, processMonitor.getLastHostMemory());
      updateAllStatusBars();
    });
  }, 20_000);
  // One-shot audit of the Dart analysis server's VM heap cap — warns when
  // there's no ceiling at all, or when a stale/copied cap now exceeds half
  // this machine's RAM (see heapCapAudit.ts). Dart-only and deferred past
  // every other startup check (25 s) since it's informational, not urgent.
  if (isDartProject) {
    setTimeout(() => void auditHeapCap(context), 25_000);
  }
  // Heap-cap and Ollama-unload actions the Machine Health dashboard's
  // Recommendations panel dispatches by command name (see machineDashboard.ts's
  // handleMessage) — registered independently of the panel so they also work
  // from the command palette without ever opening the dashboard.
  registerMachineDashboardCommands(context);
  context.subscriptions.push(
    vscode.commands.registerCommand('saropaLints.showProcessHealth', () => {
      HealthPanel.createOrShow(context);
    }),
    // Version compatibility card: facts, recommendation, Preview diff / Apply.
    vscode.commands.registerCommand('saropaLints.configureCompatibility', () => {
      void HealthPanel.openCompat(context);
    }),
    vscode.commands.registerCommand('saropaLints.showMachineDashboard', () => {
      MachineDashboard.createOrShow(context);
    }),
    // Workspace readiness — combines hazard scan, watcher audit, and host
    // memory into a single actionable quick-pick.
    vscode.commands.registerCommand('saropaLints.showWorkspaceReadiness', () => {
      void showWorkspaceReadiness(processMonitor.getLastHostMemory());
    }),
  );

  // Restart monitor only when polling-relevant settings change.
  const pollingSettings = ['enabled', 'pollIntervalSeconds'].map(
    (k) => `saropaLints.systemHealth.${k}`,
  );
  context.subscriptions.push(
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (pollingSettings.some((k) => e.affectsConfiguration(k))) {
        processMonitor.start();
      }
    }),
  );

  // ── Standalone LSP Server (Phase 0) ──
  // Controlled by saropaLints.lspServer.enabled setting (default: true).
  // When ON, the analyzer plugin is automatically disabled to save ~10GB RAM.
  // When turned OFF, the analyzer plugin is re-enabled so the user keeps
  // diagnostics. Users can also toggle via the Health Panel engine cards.
  let lspClient: SaropaLspClient | undefined;
  // Feed the LSP scan-progress tick to the analysis toast so it shows a
  // percentage instead of stacking partial counts during a build. Reads the
  // variable lazily because lspClient is re-created on restart.
  setScanProgressProvider(() => lspClient?.lastScanProgress);
  const lspRoot = getProjectRoot();
  // The master switch `saropaLints.enabled` wins over `lspServer.enabled`.
  // English-only for now: new catalog keys need the owner's translation pipeline.
  const LSP_BLOCKED_MSG =
    'LSP Server not started: the saropaLints.enabled master switch is off. Turn it on to use the language server.';
  const lspAllowed = (): boolean =>
    shouldRunLsp(
      vscode.workspace.getConfiguration('saropaLints').get<boolean>('enabled', true) ?? true,
      vscode.workspace.getConfiguration('saropaLints.lspServer').get<boolean>('enabled') ?? false,
    );

  // Start LSP server on activation if the setting is already enabled.
  // When LSP is on, the analyzer plugin is redundant (and costs ~10GB RAM),
  // so disable it by commenting out the plugins: block in analysis_options.yaml.
  // IMPORTANT: we call disablePluginsIntegration directly — NOT runDisable,
  // which would also set saropaLints.enabled=false and kill the entire
  // extension UI (sidebar views, status bar, scan-on-save).
  if (lspRoot && lspAllowed()) {
    lspClient = new SaropaLspClient(context, lspRoot);
    void lspClient.start();
    disablePluginsIntegration(lspRoot);
  }

  // Idempotent start/stop shared by the setting-change listener AND the Health
  // Panel toggle. The toggle must not rely on the listener alone: the setting
  // defaults to true, so clicking ON when the server is stopped (start failed,
  // or Kill All) writes the same value, fires no change event, and nothing
  // happened. Calling these directly makes ON always attempt a start.
  const startLsp = async (): Promise<void> => {
    if (!lspRoot) {
      void vscode.window.showErrorMessage(l10n('notify.lsp.noWorkspaceFolder'));
      return;
    }
    if (lspClient?.isRunning) { return; }
    if (!lspAllowed()) {
      HealthPanel.addLogEntry(LSP_BLOCKED_MSG);
      return;
    }
    lspClient ??= new SaropaLspClient(context, lspRoot);
    await lspClient.start();
    if (lspClient.isRunning) {
      // LSP replaces the analyzer plugin — comment out the plugins: block to
      // free the ~10GB the in-process plugin uses. Does NOT touch
      // saropaLints.enabled (that would kill the whole extension UI).
      disablePluginsIntegration(lspRoot);
      HealthPanel.addLogEntry(l10n('debug.log.lspStarted'));
    } else {
      // start() already shows the specific reason; log it for the panel too.
      HealthPanel.addLogEntry(l10n('debug.log.lspStartFailed'));
    }
    HealthPanel.refreshIfOpen();
  };
  const stopLsp = async (restorePlugin = true): Promise<void> => {
    const client = lspClient;
    if (!client) { return; }
    lspClient = undefined;
    // Await stop before dispose to avoid a double-stop race.
    await client.stop();
    client.dispose();
    // Re-enable the analyzer plugin so the user keeps diagnostics.
    // Skipped when the master switch is off: the user turned everything off.
    if (lspRoot && restorePlugin) { restorePluginsIntegration(lspRoot); }
    HealthPanel.addLogEntry(l10n('debug.log.lspStopped'));
    HealthPanel.refreshIfOpen();
  };

  // The sidebar Engines row shows running state (and the Live Analysis / LSP
  // conflict warning), which can change with no setting or file edit.
  context.subscriptions.push(HealthPanel.onEngineStateChanged(() => refreshAllSections()));

  // React to setting changes (Settings UI / settings.json) without reload.
  context.subscriptions.push(
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration('saropaLints.lspServer.enabled')) {
        const enabled = vscode.workspace.getConfiguration('saropaLints.lspServer').get<boolean>('enabled');
        void (enabled ? startLsp() : stopLsp());
      }
      // Master switch: off stops the server (plugin block stays off); back on
      // restarts it when lspServer.enabled is still true.
      if (e.affectsConfiguration('saropaLints.enabled')) {
        void (lspAllowed() ? startLsp() : stopLsp(false));
      }
    }),
  );

  // Commands for manual LSP server lifecycle control.
  context.subscriptions.push(
    vscode.commands.registerCommand('saropaLints.lspServer.start', async () => {
      if (!lspRoot) { return; }
      if (!vscode.workspace.getConfiguration('saropaLints.lspServer').get<boolean>('enabled')) {
        const enable = l10n('debug.log.lspEnableButton');
        const choice = await vscode.window.showInformationMessage(
          l10n('debug.log.lspDisabledPrompt'),
          enable,
        );
        if (choice === enable) {
          // The onDidChangeConfiguration listener above creates and starts
          // the client — starting here too would double-start it.
          await vscode.workspace
            .getConfiguration('saropaLints.lspServer')
            .update('enabled', true, vscode.ConfigurationTarget.Workspace);
        }
        return;
      }
      if (!lspAllowed()) {
        void vscode.window.showInformationMessage(LSP_BLOCKED_MSG);
        return;
      }
      if (!lspClient) {
        lspClient = new SaropaLspClient(context, lspRoot);
      }
      await lspClient.start();
    }),
    vscode.commands.registerCommand('saropaLints.lspServer.stop', async () => {
      if (lspClient) { await lspClient.stop(); }
    }),
    vscode.commands.registerCommand('saropaLints.lspServer.restart', async () => {
      if (lspClient) { await lspClient.restart(); }
    }),
  );

  // ── Fix All (bulk quick fixes) ──
  // Fixes come from the LSP server, so the provider reads `lspClient` lazily:
  // the variable is replaced on every start/stop, and a stopped server must
  // produce the "start the server" message rather than a stale client call.
  registerBulkFixCommands(context, new SaropaBulkFixProvider(() => lspClient));

  // ── Diagnostic engine status (Health Panel "Engines" section) ──────────
  // Shows status + toggle controls for the three diagnostic engines. Used
  // to be its own standalone sidebar webview (Debug Panel); it now renders
  // inside the Health Panel editor-tab dashboard (see systemHealth/healthPanel.ts)
  // so engine controls and the raw process table live in one place instead
  // of two. Only shown when saropaLints.debug.enabled is true.
  HealthPanel.configureEngines({
    // Master switch — reads `saropaLints.enabled`, the single setting that
    // gates scan-on-save and factors into analyzer/scan-daemon status. Shown
    // as a header-level card above the per-engine cards so users can find
    // and flip the extension-wide kill switch from the Engines screen.
    getMasterSwitchStatus: (): EngineStatus => {
      const enabled = vscode.workspace
        .getConfiguration('saropaLints')
        .get<boolean>('enabled', true) ?? true;
      // A folder-level value beats the Workspace-scope write the card makes,
      // so the click would appear to do nothing. Surface that on the card.
      const folderOverride = vscode.workspace
        .getConfiguration('saropaLints')
        .inspect<boolean>('enabled')?.workspaceFolderValue !== undefined;
      return {
        key: 'master',
        name: l10n('debug.engine.master'),
        enabled,
        status: enabled ? 'active' : 'stopped',
        rssNote: folderOverride ? l10n('debug.master.overridden') : undefined,
      };
    },
    // Analyzer Plugin status — in-process, no PID or RSS available.
    // status is a machine key matching debug.engine.statusValue.* in en.json —
    // translated at display time in engineCardsHtml.ts, NOT here, so
    // statusColorClass() can still match against the English key.
    // Reads the real on-disk state (live plugins: block vs. commented-out
    // sentinel) rather than assuming "always on" — the toggle must reflect
    // what runDisable/runReenablePlugin actually did.
    getAnalyzerPluginStatus: (): EngineStatus => {
      const analyzerRoot = getProjectRoot();
      const state = analyzerRoot ? getPluginsIntegrationState(analyzerRoot) : 'absent';
      return {
        key: 'analyzer',
        name: l10n('debug.engine.analyzerPlugin'),
        enabled: state === 'live',
        status: state === 'live' ? 'active' : 'stopped',
        rssNote: l10n('debug.engine.rssNote.inProcess'),
      };
    },
    // Scan Daemon status — read from the scan-on-save controller.
    //
    // BUGFIX (PLAN_ext_ui_sidebar_reset.md P3, "Two truths on one screen"):
    // this used to report `enabled` from `isDaemonSuspended` alone, which
    // only tracks memory-pressure shedding — it never goes true when the
    // user flips the `saropaLints.enabled` master switch off. That made the
    // Engines row lie: with `enabled=false` the daemon never runs (see
    // scanOnSaveController.ts `_isEnabled()` / `_showInitialState()`), yet
    // this card still said "idle" as if scan-on-save were live. Read the
    // same master-toggle config the controller itself gates on so the
    // sidebar Engines row and the Health Panel card can't disagree with the
    // actual on/off state.
    getScanDaemonStatus: (): EngineStatus => {
      const scanOnSaveEnabled = vscode.workspace
        .getConfiguration('saropaLints')
        .get<boolean>('enabled', true) ?? true;
      const suspended = scanOnSaveController.isDaemonSuspended;
      return {
        key: 'scanDaemon',
        name: l10n('debug.engine.scanDaemon'),
        enabled: scanOnSaveEnabled && !suspended,
        // Master switch off wins over the shed-suspended state — "stopped"
        // (not "suspended") is the honest word for "will never run".
        status: !scanOnSaveEnabled ? 'stopped' : suspended ? 'suspended' : 'idle',
        rssBytes: systemHealthSnapshot?.saropaRssBytes,
        pid: undefined, // TODO: expose daemon PID from ScanDaemonManager
      };
    },
    // LSP Server status — read from the client wrapper. WP4: while the
    // server's startup workspace scan is in flight (filesScanned <
    // totalFiles), report 'scanning' instead of 'running' so the status
    // pill itself signals "still warming up" — the metrics line then adds
    // the live file count (buildMetricsLine in engineCardsHtml.ts).
    getLspServerStatus: (): EngineStatus => {
      const progress = lspClient?.lastScanProgress;
      // Use the server's explicit `done` flag when present; fall back to the
      // filesScanned/totalFiles ratio for older servers that don't send it.
      // Without `done`, a canceled scan (filesScanned < totalFiles) would
      // leave this card stuck on "scanning" indefinitely.
      const scanning = progress !== undefined
        && (progress.done === true ? false : progress.filesScanned < progress.totalFiles);
      return {
        key: 'lspServer',
        name: l10n('debug.engine.lspServer'),
        enabled: lspClient?.isRunning ?? false,
        status: lspClient?.isRunning ? (scanning ? 'scanning' : 'running') : 'stopped',
        rssNote: lspClient?.isRunning ? undefined : l10n('debug.engine.rssNote.notRunning'),
        scanProgress: progress
          ? { filesScanned: progress.filesScanned, totalFiles: progress.totalFiles }
          : undefined,
      };
    },
    // CI status — derived entirely from `.github/workflows/saropa-lints.yml`
    // on disk, never from a live GitHub Actions run (the token in
    // saropaLints.packageVibrancy.githubToken is optional and usually
    // empty, so there is no reliable run result to show). "enabled" tracks
    // whether the file is present and not suspended — never a stand-in for
    // "the last CI run passed".
    getCiStatus: (): EngineStatus => {
      const ciRoot = getProjectRoot();
      const state = ciRoot ? getCiWorkflowState(ciRoot) : 'absent';
      return {
        key: 'ci',
        name: l10n('debug.engine.ci'),
        enabled: state === 'active',
        status: state === 'absent' ? 'notConfigured' : state,
        rssNote: l10n('debug.engine.rssNote.remote'),
      };
    },
  });
  // The sidebar Status section's Engines row (sectionedSidebar.ts) reads
  // HealthPanel.getEngineStatuses(), but the section providers were created
  // earlier in activate() (several `await`s before this point) and may have
  // already rendered with engineDeps still unset — that first render would
  // silently omit the row. Refresh once now that deps exist so the row
  // appears without waiting for an unrelated refresh trigger.
  refreshAllSections();

  // Wire Kill All / Restart All to the LSP server lifecycle. Analyzer
  // Plugin and Scan Daemon aren't independently killable yet, so these
  // only affect LSP for now — but emit visible feedback either way.
  HealthPanel.onKillAll(async () => {
    if (lspClient) {
      await lspClient.stop();
    }
    HealthPanel.addLogEntry(l10n('debug.log.killAll'));
  });
  HealthPanel.onRestartAll(async () => {
    if (lspClient) {
      await lspClient.restart();
    } else if (lspRoot && lspAllowed()) {
      lspClient = new SaropaLspClient(context, lspRoot);
      await lspClient.start();
    }
    HealthPanel.addLogEntry(l10n('debug.log.restartAll'));
  });

  // Wire engine toggle events to actual engine start/stop actions.
  HealthPanel.onToggle(async ({ engine, enabled }) => {
    if (engine === 'master') {
      // Master switch — writes `saropaLints.enabled` only. It does not touch
      // the analysis_options.yaml plugins block or the LSP setting; the scan
      // daemon reacts to the setting change by itself (scanOnSaveController's
      // onDidChangeConfiguration restarts it and clears its diagnostics).
      HealthPanel.addLogEntry(
        enabled ? l10n('debug.log.masterToggleOn') : l10n('debug.log.masterToggleOff'),
      );
      try {
        await cfg.update('enabled', enabled, vscode.ConfigurationTarget.Workspace);
      } catch (err) {
        // Rejects when no workspace folder is open — without this the click
        // would do nothing and say nothing.
        vscode.window.showErrorMessage(
          l10n('debug.master.updateFailed', { error: String(err) }),
        );
        // The setting is unchanged, so skip the context/status-bar updates
        // below; they would show a state that was never applied. Re-render so
        // the panel still reflects the real value.
        HealthPanel.refreshIfOpen();
        return;
      }
      // A folder-level value (multi-root) outranks the Workspace write: warn
      // instead of leaving a click that silently changes nothing. Fresh
      // getConfiguration — `cfg` is a snapshot taken before the write.
      if (getConfig().get<boolean>('enabled', true) !== enabled) {
        vscode.window.showWarningMessage(l10n('debug.master.overridden'));
      }
      updateContext(enabled, enabled ? issuesProvider.hasViolations() : false);
      refreshAll();
      updateAllStatusBars();
      // The log entry above re-rendered the panel BEFORE the setting was
      // written, so the master card would still show the old state. Re-render
      // now that the new value is readable.
      HealthPanel.refreshIfOpen();
    } else if (engine === 'lspServer') {
      // Write the setting — the onDidChangeConfiguration listener starts/stops
      // the client and logs the result.
      HealthPanel.addLogEntry(
        enabled ? l10n('debug.log.lspToggleOn') : l10n('debug.log.lspToggleOff'),
      );
      try {
        await vscode.workspace
          .getConfiguration('saropaLints.lspServer')
          .update('enabled', enabled, vscode.ConfigurationTarget.Workspace);
      } catch (err) {
        void vscode.window.showErrorMessage(
          l10n('notify.lsp.settingWriteFailed', { reason: err instanceof Error ? err.message : String(err) }),
        );
      }
      // Act directly (idempotent) — the change listener may not fire when
      // the setting already holds this value.
      await (enabled ? startLsp() : stopLsp());
    } else if (engine === 'analyzer') {
      // Reuses the exact mechanism behind the "Lint integration" sidebar
      // toggle (saropaLints.disable / .reenablePlugin) so this isn't a
      // second, subtly different way to flip the same YAML block.
      // This toggle also writes `saropaLints.enabled`: runDisable() clears it
      // itself (setup.ts), so the matching ON branch must restore it or the
      // plugin block would be live while the extension stays disabled. The
      // master switch card is therefore a second writer of the same key, not
      // the sole one.
      HealthPanel.addLogEntry(
        enabled ? l10n('debug.log.analyzerToggleOn') : l10n('debug.log.analyzerToggleOff'),
      );
      if (enabled) {
        await runReenablePlugin(context);
        await cfg.update('enabled', true, vscode.ConfigurationTarget.Workspace);
        updateContext(true, issuesProvider.hasViolations());
      } else {
        await runDisable(context);
        updateContext(false, false);
      }
      refreshAll();
      updateAllStatusBars();
    } else if (engine === 'scanDaemon') {
      // Suspend/resume the scan daemon — kills the process on suspend,
      // lifts the flag on resume so the next save respawns it.
      HealthPanel.addLogEntry(
        enabled ? l10n('debug.log.daemonToggleOn') : l10n('debug.log.daemonToggleOff'),
      );
      if (enabled) {
        scanOnSaveController.resumeDaemon();
      } else {
        scanOnSaveController.suspendDaemon();
      }
      // Suspension feeds the On / Off / Partly off switch.
      refreshAll();
      updateAllStatusBars();
    } else if (engine === 'ci') {
      // Edits .github/workflows/saropa-lints.yml in the workspace's working
      // tree only — never runs git. ON writes the workflow if it's missing,
      // or re-enables it if it was suspended; OFF sets `if: false` on the
      // job rather than deleting the file, so the change is a one-line,
      // reversible diff and any customisation the team made survives. The
      // user still reviews and commits this themselves, same as any other
      // edit to a file that governs the whole team's PRs.
      HealthPanel.addLogEntry(
        enabled ? l10n('debug.log.ciToggleOn') : l10n('debug.log.ciToggleOff'),
      );
      const ciRoot = getProjectRoot();
      if (!ciRoot) {
        vscode.window.showErrorMessage(l10n('notify.setup.noWorkspaceFolder'));
        return;
      }
      if (enabled) {
        // Turning CI on is more than writing a file. A workflow that calls
        // saropa_lints against a project that does not depend on it, or that
        // runs `scan` where no rule config exists, is a workflow that fails on
        // its first run. Resolve both here rather than leaving the user to
        // discover them from a red PR.
        // Asked before the edit below: were there already edits of the
        // user's in pubspec.yaml? A commit takes whole files, so publishing
        // the dependency would push those too — the plan is then blocked.
        const pubspecHadEdits =
          isGitRepository(ciRoot) && hasUncommittedChanges(ciRoot, 'pubspec.yaml');
        const before = readCiWorkflow(ciRoot);
        const added = await ensureSaropaLintsInPubspec(ciRoot);
        if (!added.ok) return; // ensureSaropaLintsInPubspec already explained why

        // `gate` runs the scan command, which honors THIS project's own
        // analysis_options.yaml. That is the whole point: annotate runs
        // audit, which bypasses the configured tier and reports every rule, so a
        // project on `essential` would get its pull requests papered with
        // findings from rules it never enabled.
        //
        // The generated step carries continue-on-error, so it reports without
        // failing the pull request. Enforcing is a decision a project makes
        // once it is clean enough, by deleting that line — not a default
        // imposed on it the first time CI runs.
        //
        // A tier is written only when the project has no rule config at all,
        // which is the one case where scan cannot run. When the project IS
        // configured, no tier is written and its own choices apply untouched.
        //
        // No prompt, and `--emit-ci` generates the identical file: a card that
        // quietly differed from the CLI would be its own bug.
        const tier = needsExplicitTier(ciRoot) ? 'recommended' : undefined;
        enableCiWorkflow(ciRoot, { mode: 'gate', tier });

        // When the dependency was just added, that edit has to travel with the
        // workflow. A pull request carrying the workflow alone would fail its
        // very first run with "saropa_lints is not a resolved dependency".
        //
        // Nothing to publish when neither file changed (CI was already on):
        // a plan then would cut a branch and fail with nothing to commit.
        if (added.changed || readCiWorkflow(ciRoot) !== before) {
          presentCiPublishStep(
            ciRoot,
            'enable',
            added.changed ? ['pubspec.yaml'] : [],
            added.changed && pubspecHadEdits
              ? l10n('debug.ci.publish.pubspecHasOtherEdits')
              : undefined,
          );
        }
      } else {
        const beforeOff = readCiWorkflow(ciRoot);
        if (!disableCiWorkflow(ciRoot)) {
          // The off switch failed: the file is missing, or its shape is one we
          // will not edit blind. Never let that look like success — CI is still
          // running and the user believes they stopped it. Say so, and open the
          // file so they can stop it by hand right now.
          const openLabel = l10n('debug.ci.openWorkflow');
          const choice = await vscode.window.showErrorMessage(
            l10n('debug.ci.disableFailed', { path: ciWorkflowPathFromProject(ciRoot) }),
            openLabel,
          );
          if (choice === openLabel) {
            const uri = vscode.Uri.file(getCiWorkflowPath(ciRoot));
            try {
              await vscode.window.showTextDocument(await vscode.workspace.openTextDocument(uri));
            } catch {
              void vscode.window.showErrorMessage(
                l10n('debug.ci.openWorkflowFailed', { path: ciWorkflowPathFromProject(ciRoot) }),
              );
            }
          }
        } else if (readCiWorkflow(ciRoot) !== beforeOff) {
          // Only when OFF changed the file: already off means nothing to publish.
          presentCiPublishStep(ciRoot, 'disable');
        }
      }
      HealthPanel.refreshIfOpen();
    }
  });

  // Turning the card on or off only edits the working tree. Publishing that
  // edit is a separate, explicit act — see ciPublishHtml.ts for why it is a
  // button in the panel rather than something the toggle does on its own.
  context.subscriptions.push(HealthPanel.onCiPublish((plan) => void publishCiChange(plan)));

  /**
   * Shows the publish step for a change just written to the working tree.
   *
   * A folder that is not a git repository has nothing to publish to, so it
   * gets the plain "the file is written, it is yours now" message instead of
   * a panel section offering commands that could not run.
   */
  function presentCiPublishStep(
    root: string,
    direction: CiPublishDirection,
    extraPaths: readonly string[] = [],
    blockedReason?: string,
  ): void {
    if (!isGitRepository(root)) {
      void vscode.window.showInformationMessage(
        l10n('debug.ci.publish.notARepository', { path: ciWorkflowPathFromProject(root) }),
      );
      return;
    }
    // Opening the panel is the point: the step is only meaningful if the user
    // can see it, and the toggle may have come from the sidebar row.
    HealthPanel.createOrShow(context);
    HealthPanel.setPendingCiPublish(buildCiPublishPlan(root, direction, extraPaths, blockedReason));
  }

  /**
   * Runs an accepted publish plan: branch, commit, push, then open the pull
   * request.
   *
   * Failure is reported at the step that failed and nothing is retried. A push
   * rejected by a protection rule, a commit blocked by a hook, a branch name
   * that raced with another clone — each is something only the user can
   * resolve, and each leaves the commands in the panel still valid for them to
   * finish by hand.
   */
  async function publishCiChange(plan: CiPublishPlan): Promise<void> {
    const root = getProjectRoot();
    if (!root) return;

    const result = await vscode.window.withProgress(
      { location: vscode.ProgressLocation.Notification, title: l10n('debug.ci.publish.running') },
      async () => runCiPublish(root, plan),
    );

    if (!result.ok) {
      // The pending plan is deliberately left on screen: its commands are how
      // the user finishes the job themselves, so clearing it would take away
      // the remedy at the moment they need it.
      void vscode.window.showErrorMessage(
        l10n('debug.ci.publish.failed', {
          command: result.failedCommand ?? '',
          details: result.stderr ?? '',
        }),
      );
      HealthPanel.refreshIfOpen();
      return;
    }

    // Pushed. From here the change exists on the remote whatever happens next,
    // so the panel section has done its job and comes down.
    HealthPanel.setPendingCiPublish(undefined);

    const prUrl = await createPullRequest(plan);
    if (prUrl) {
      const open = l10n('debug.ci.publish.openPr');
      const choice = await vscode.window.showInformationMessage(
        l10n('debug.ci.publish.created', { branch: plan.branch }),
        open,
      );
      if (choice === open) void vscode.env.openExternal(vscode.Uri.parse(prUrl));
      return;
    }

    // No pull request — not signed in, not a GitHub remote, or the API refused.
    // The branch is pushed either way, so hand over the compare page rather
    // than treating this as an error.
    const compare = compareUrl(plan);
    const openCompare = l10n('debug.ci.publish.openCompare');
    const choice = await vscode.window.showInformationMessage(
      l10n('debug.ci.publish.pushedNoPr', { branch: plan.branch }),
      ...(compare ? [openCompare] : []),
    );
    if (choice === openCompare && compare) {
      void vscode.env.openExternal(vscode.Uri.parse(compare));
    }
  }

  // Kept as a command-palette/history-compatible alias now that the
  // formerly separate Debug Panel sidebar webview merged into the Health
  // Panel — opens the same panel as "Saropa Lints: Show Process Health".
  context.subscriptions.push(
    vscode.commands.registerCommand('saropaLints.toggleDebugPanel', () => {
      HealthPanel.createOrShow(context);
    }),
  );

  // The status-bar score and Issues tree now read live diagnostics, so they must
  // refresh when the analyzer updates them — otherwise they would only move on an
  // explicit command and re-introduce the very staleness this migration removes.
  // Debounced to coalesce the per-file burst VS Code emits during one analysis
  // pass into a single refresh (same 400ms the consolidated dashboard uses).
  let diagnosticsRefreshTimer: NodeJS.Timeout | undefined;
  context.subscriptions.push(
    vscode.languages.onDidChangeDiagnostics((e) => {
      // Only stamp freshness when at least one changed URI is a .dart file —
      // otherwise unrelated diagnostics (JSON schema, YAML, etc.) would claim
      // Dart-analysis freshness the sidebar displays as "updated Ns ago".
      if (e.uris.some((u) => u.fsPath.endsWith('.dart'))) {
        recordDiagnosticsChange();
      }
      if (diagnosticsRefreshTimer) clearTimeout(diagnosticsRefreshTimer);
      diagnosticsRefreshTimer = setTimeout(() => {
        diagnosticsRefreshTimer = undefined;
        updateAllStatusBars();
        issuesProvider.refresh();
        // Sidebar Status/Settings sections now read live diagnostics too (see
        // sectionedSidebar.ts's loadFilteredViolations) — without this they'd
        // only refresh on an explicit action (scan-on-save, a severity toggle),
        // reintroducing the same staleness this migration removes elsewhere.
        refreshAllSections();
        // Code lenses and inline annotations also read live diagnostics now, so
        // refresh them on the same debounced tick rather than only when
        // violations.json is rewritten.
        invalidateCodeLenses();
        invalidateAnnotationCache();
        updateAnnotationsForAllEditors();
        updateContext(
          getConfig().get<boolean>('enabled', true) ?? true,
          issuesProvider.hasViolations(),
        );
        // Config Dashboard's Baseline card diffs the baseline file against this SAME live
        // diagnostics source (see baselineReader.ts's computeBaselineDiff) — without this
        // refresh the diff table would only update when the user manually re-opens the
        // panel, reintroducing the staleness this migration removes elsewhere. `refresh()`
        // is a no-op cost when the panel isn't open (it checks `this._panel` first).
        rulePacksWebviewProvider.refresh();
        // R1: refresh the offline envelope mirror the sibling suite tools read
        // (.saropa/diagnostics/lints.json). Same settled live-diagnostics source
        // the surfaces above use, so the mirror never disagrees with the UI. A
        // write failure (read-only tree, race) must never disrupt linting.
        const envelopeRoot = getProjectRoot();
        if (envelopeRoot) {
          try {
            exportLintsEnvelope(envelopeRoot, extVersion);
          } catch (err) {
            console.error('saropa_lints: could not write diagnostics envelope:', err);
          }
        }
      }, 400);
    }),
    { dispose: () => diagnosticsRefreshTimer && clearTimeout(diagnosticsRefreshTimer) },
  );

  // R4: contribute the suite's deep-link command ids (enableRule, openFinding) as
  // Lints' public integration surface for sibling envelope `fix.command`s.
  registerSuiteCommands(context, getProjectRoot);

  // R5: reciprocal deep-links out of a Drift finding into the sibling tools'
  // live surfaces, shown in the editor lightbulb only when the sibling is
  // installed (the provider self-gates on extension presence).
  registerSiblingDeepLinks(context);

  // R3: crash-to-rule attribution. When Log Capture records a runtime crash whose
  // preventing Lints rule is disabled, offer a once-only "enable rule X" toast.
  // Fire on activation and whenever Log Capture rewrites its crash mirror; the
  // nudge gates per-rule in globalState so a re-written mirror never re-nags.
  {
    const nudgeCrashCoverage = () => {
      const root = getProjectRoot();
      if (root) void maybeNudgeCrashCoveredRule(context, root);
    };
    nudgeCrashCoverage();
    const crashMirrorWatcher = vscode.workspace.createFileSystemWatcher(
      '**/.saropa/diagnostics/log-capture.json',
    );
    crashMirrorWatcher.onDidChange(nudgeCrashCoverage);
    crashMirrorWatcher.onDidCreate(nudgeCrashCoverage);
    context.subscriptions.push(crashMirrorWatcher);
  }

  } catch (setupErr) {
    // Log and continue — commands below register with degraded providers.
    // A specific command invocation will throw a meaningful error (e.g.
    // "cannot read property of undefined") rather than the opaque
    // "command not found" that a skipped registration causes.
    console.error('[Saropa Lints] Activation setup failed — commands will register with degraded functionality:', setupErr);

    // Register minimal sidebar providers so the user sees a warning banner
    // instead of empty panels. The banner view is the most visible; the
    // others show nothing (no data providers) which VS Code renders as
    // "No children found" — acceptable in a degraded state.
    const warningItem = new vscode.TreeItem(
      l10n('sidebar.degraded.bannerLabel'),
      vscode.TreeItemCollapsibleState.None,
    );
    warningItem.description = l10n('sidebar.degraded.bannerDescription');
    warningItem.iconPath = new vscode.ThemeIcon('warning', new vscode.ThemeColor('list.warningForeground'));
    // Open the Extension Host log when the user clicks the warning row.
    warningItem.command = {
      command: 'workbench.action.toggleDevTools',
      title: l10n('sidebar.degraded.bannerLabel'),
    };
    const degradedBanner = new FlatSectionProvider(
      SECTION_VIEW_IDS.banner,
      () => [warningItem],
    );
    context.subscriptions.push(
      vscode.window.createTreeView(SECTION_VIEW_IDS.banner, {
        treeDataProvider: degradedBanner,
      }),
    );
  }

  context.subscriptions.push(
    vscode.commands.registerCommand('saropaLints.enable', async () => {
      const success = await runEnable(context);
      if (!success) return;

      await cfg.update('enabled', true, vscode.ConfigurationTarget.Workspace);
      updateContext(true, issuesProvider.hasViolations());

      // I5: Record snapshot before refreshing views so Overview sees fresh history.
      const root = getProjectRoot();
      const data = root ? readVisibleViolations(root) : null;
      if (data) {
        appendSnapshot(context.workspaceState, data);
      }

      refreshAll();
      updateAllStatusBars(data ?? undefined);

      // I5: Auto-focus Findings after enabling (PLAN_ext_ui_sidebar_reset.md
      // P3) — used to reveal the Dashboards sidebar SECTION only, which just
      // scrolls the tree into view with no numbers on screen yet. Opening
      // the Findings editor tab directly shows the health score / violation
      // count the notification below is about to reference, in one action
      // instead of "look at the sidebar, then click a row".
      await vscode.commands.executeCommand('saropaLints.openViolationsWideReport');

      // I5: Show score-aware notification with actionable buttons.
      const health = data ? computeHealthScore(data) : null;
      const totalViolations = data?.summary?.totalViolations ?? data?.violations?.length ?? 0;

      // Report: log enable result with score.
      if (root) {
        logSection('Enable Result');
        if (health) {
          logReport(`- Score: ${health.score}%`);
        }
        logReport(`- Violations: ${totalViolations}`);
        flushReport(root);
      }

      // Plugin liveness probe: detect the "analyzer launched the plugin but
      // zero diagnostics flow" failure mode. Before the fix for the
      // `Directory.current` bug (config_loader reading config relative to
      // the wrong cwd), this was the default experience for any consumer
      // who opened VS Code via the file picker rather than `code .` from
      // the project folder — the plugin registered no rules and silently
      // produced no warnings. The probe reads violations.json (written by
      // the plugin itself) and surfaces a specific, actionable warning if
      // the plugin wrote no report, loaded zero rules, or analyzed zero
      // files. Skipped silently when the plugin is alive.
      if (root) {
        const liveness = verifyPluginLiveness(root);
        logReport(`- Liveness: ${liveness.status}`);
        logReport(`- Enabled rules: ${liveness.enabledRuleCount}`);
        logReport(`- Files analyzed: ${liveness.filesAnalyzed}`);
        flushReport(root);
        await surfaceLivenessResult(liveness, getSharedOutputChannel());
      }

      await showFirstRunNotification(health, totalViolations);
    }),
    vscode.commands.registerCommand('saropaLints.disable', async () => {
      await runDisable(context);
      await cfg.update('enabled', false, vscode.ConfigurationTarget.Workspace);
      updateContext(false, false);
      refreshAll();
      updateAllStatusBars();
    }),
    // Counterpart to `saropaLints.disable`: restores the plugins: block that
    // disable commented out, then restarts the analysis server so the
    // in-process plugin actually reloads. Distinct from `saropaLints.enable`,
    // which only turns on scan-on-save delivery and never touches this block.
    // The one on/off switch (status bar, sidebar, dashboard): On turns setting
    // and plugin off together; Off / Partly off (the Fix) turns both on.
    vscode.commands.registerCommand('saropaLints.toggleLints', async () => {
      await toggleLints(context);
      updateContext(getConfig().get<boolean>('enabled', true) ?? true, issuesProvider.hasViolations());
      refreshAll();
      updateAllStatusBars();
    }),
    // Status bar click: the same status, problems and action rows as the hover
    // in a QuickPick. Clicking the item never flips the switch; the toggle is a row.
    vscode.commands.registerCommand('saropaLints.showStatusBarMenu', async () => {
      if (!statusBarModel) {
        await vscode.commands.executeCommand('saropaLints.showAbout');
        return;
      }
      const rows = buildStatusBarQuickPickItems(statusBarModel);
      const picked = await vscode.window.showQuickPick<StatusBarPickItem>(
        rows.map((r): StatusBarPickItem => ({
          label: r.label,
          description: r.description,
          detail: r.detail,
          kind: r.separator ? vscode.QuickPickItemKind.Separator : vscode.QuickPickItemKind.Default,
          commandId: r.commandId,
        })),
        { title: l10n('statusBar.quickPick.title'), placeHolder: l10n('statusBar.quickPick.placeholder') },
      );
      if (picked?.commandId) await vscode.commands.executeCommand(picked.commandId);
    }),
    vscode.commands.registerCommand('saropaLints.syncPluginVersion', async () => {
      const syncRoot = getProjectRoot();
      if (syncRoot) await syncVersionWithMessage(syncRoot);
      refreshAll();
    }),
    vscode.commands.registerCommand('saropaLints.reenablePlugin', async () => {
      await runReenablePlugin(context);
      updateContext(true, issuesProvider.hasViolations());
      refreshAll();
      updateAllStatusBars();
    }),
    // Standalone liveness check. Users hit this from the command palette when
    // they suspect saropa_lints is silent (Problems pane empty even though
    // the plugin is declared in analysis_options.yaml). The probe returns
    // an explicit status — `alive`, `no-report`, `config-not-loaded`, or
    // `no-files-analyzed` — and surfaces a warning with the recovery step
    // when the plugin is mis-wired. When alive, the command shows a brief
    // confirmation (because the user explicitly asked) with the enabled
    // rule count, so they can see the plugin is doing its job.
    vscode.commands.registerCommand('saropaLints.verifyPlugin', async () => {
      const root = getProjectRoot();
      if (!root) {
        await vscode.window.showErrorMessage(
          l10n('notify.main.noWorkspaceOpenWorkspace'),
        );
        return;
      }
      const liveness = verifyPluginLiveness(root);
      if (liveness.status === 'alive') {
        await vscode.window.showInformationMessage(
          l10n('notify.main.pluginAlive', {
            rules: String(liveness.enabledRuleCount),
            files: String(liveness.filesAnalyzed),
          }),
        );
        return;
      }
      await surfaceLivenessResult(liveness, getSharedOutputChannel());
    }),
    vscode.commands.registerCommand('saropaLints.runAnalysis', async () => {
      if (!(getConfig().get<boolean>('enabled', true) ?? true)) {
        void vscode.window.showInformationMessage(l10n('notify.main.lintIntegrationOffCannotAnalyze'));
        return;
      }
      // runAnalysisCommand returns true ONLY when the run was clean (zero
      // violations) and false for both "violations found" and early-outs
      // (no root, no open files). The old `if (ok)` gate therefore skipped the
      // refresh, dashboard focus and completion message in exactly the case
      // users run this command for — when there ARE findings — which read as
      // "zero feedback, nothing changed". Always refresh and always signal
      // completion; early-outs already showed their own message and refreshing
      // on them is harmless.
      // Progress notification so the click has an immediate, visible reaction
      // even though the live-diagnostics read itself is near-instant.
      await vscode.window.withProgress(
        {
          location: vscode.ProgressLocation.Notification,
          title: 'Saropa Lints',
          cancellable: true,
        },
        async (progress, token) => {
          // "Re-run analyzer" must actually re-analyze: reading the live
          // diagnostics alone just re-copies what the server already
          // produced, so the Problems panel never changed. Restart the Dart
          // analysis server (reloads plugins and re-lints every file), wait
          // for its post-restart scan to finish, THEN snapshot the results.
          progress.report({ message: 'Restarting analysis server…' });
          await restartDartAnalysisServer();
          await waitForScanToSettle(
            () => token.isCancellationRequested,
            (snap) => progress.report({
              message: `Analyzing… ${snap.filesScanned.toLocaleString()} / ${snap.totalFiles.toLocaleString()} files`,
            }),
          );
          // Cancel skips the snapshot: the scan is incomplete, so a count
          // taken now would be misleading.
          if (token.isCancellationRequested) return;
          progress.report({ message: 'Collecting results…' });
          await runAnalysisCommand(context);
        },
      );
      refreshAll();
      updateAllStatusBars();
      updateContext(getConfig().get<boolean>('enabled', true) ?? true, issuesProvider.hasViolations());
      // C7: Focus Overview after analysis to show Health Score delta.
      await vscode.commands.executeCommand('saropaLints.editorDashboards.focus');
      // C7: Include score in completion message when available.
      const root = getProjectRoot();
      const postData = root ? readViolations(root) : null;
      const health = postData ? computeHealthScore(postData) : null;
      const scoreMsg = health ? ` Score: ${health.score}` : '';
      const countMsg = postData ? ` ${postData.violations.length} issues.` : '';
      vscode.window.setStatusBarMessage(`Saropa Lints: Analysis complete.${countMsg}${scoreMsg}`, 6000);
    }),
    // Re-run the pub.dev upgrade check on demand, bypassing the anti-thrash and
    // dismiss-memory throttles so the "Update available" notification can be
    // re-surfaced (the passive background check never re-prompts for a dismissed
    // version). Backs the "Scanned X ago" pill on the Package Dashboard and gives
    // a deterministic test path for the upgrade flow.
    vscode.commands.registerCommand('saropaLints.checkForUpdatesNow', async () => {
      const root = getProjectRoot();
      if (!root) {
        void vscode.window.showErrorMessage(l10n('notify.setup.noWorkspaceFolder'));
        return;
      }
      await forceUpgradeCheck(context, root);
    }),
    // Lane 3 (plans/PLAN_scan_only_diagnostics.md) — on-demand whole-project
    // scan, deliberately NOT run on activation (measured ~25 min on a
    // 4,478-file project). Populates the Problems panel for files the user
    // hasn't saved this session, which save-triggered scan-on-save alone
    // never reaches.
    // Runs the newest engine under a newer Dart SDK for projects pinned below 3.11.
    vscode.commands.registerCommand('saropaLints.scanWithLatestEngine', async () => {
      await scanWithLatestEngine(context);
    }),
    vscode.commands.registerCommand('saropaLints.scanOnSave.runBaselineScan', async () => {
      await scanOnSaveController.runBaselineScanCommand();
    }),
    // Shows this machine's capacity, what each performance profile would do on
    // it, and which one is recommended — then applies the choice.
    vscode.commands.registerCommand('saropaLints.scan.configurePerformance', async () => {
      const files = await vscode.workspace.findFiles(
        '**/*.dart',
        '**/{.dart_tool,build,node_modules,.git}/**',
        20000,
      );
      await showScanPerformancePicker(files.length, getProjectRoot());
    }),
    // Create a baseline (saropa_baseline.json) that suppresses existing
    // violations so only new code is flagged. Backs the "Create baseline"
    // suggestion in the Suggestions view, which previously dead-ended at the
    // config editor. Refresh afterward so the suggestion drops off (the
    // baseline file now exists) and suppression counts repopulate.
    vscode.commands.registerCommand('saropaLints.createBaseline', async () => {
      const created = await runCreateBaseline();
      if (created) {
        refreshAll();
        updateAllStatusBars();
      }
    }),
    vscode.commands.registerCommand('saropaLints.initializeConfig', async () => {
      const success = await runInitializeConfig(context);
      if (success) {
        // C6: Auto-run analysis after config change if setting is on.
        const runAfter = getConfig().get<boolean>('runAnalysisAfterConfigChange', true) ?? true;
        if (runAfter) {
          await runAnalysisCommand(context);
        }
        refreshAll();
        updateAllStatusBars();
        updateContext(getConfig().get<boolean>('enabled', true) ?? true, issuesProvider.hasViolations());
      }
    }),
    // Migrate legacy config keys from the plugin block to the custom file.
    // Surfaced in the sidebar (Config > Migrate config keys) and command palette.
    vscode.commands.registerCommand('saropaLints.migrateConfig', async () => {
      const root = getProjectRoot();
      await runMigrateConfig(root);
      refreshAll();
    }),
    // Rewrite renamed rule names (ignore comments, analysis options, baselines) with diff preview.
    vscode.commands.registerCommand('saropaLints.migrateRuleNames', async () => {
      await runMigrateRuleNames();
      refreshAll();
    }),
    // One-click enable of a rule pack (used by the startup toast follow-through
    // and programmatic callers). Writes the pack into analysis_options.yaml,
    // refreshes the Manage Rule Packs webview, and confirms with a toast naming
    // the pack — so the user sees the exact thing that changed.
    vscode.commands.registerCommand('saropaLints.enableRulePack', async (packId?: unknown) => {
      const id = typeof packId === 'string' ? packId : '';
      const root = getProjectRoot();
      if (!id || !root) return;
      const enabled = readRulePacksEnabled(root);
      if (enabled.includes(id)) {
        rulePacksWebviewProvider.refresh();
        return;
      }
      const ok = writeRulePacksEnabled(root, [...enabled, id].sort());
      if (!ok) {
        void vscode.window.showErrorMessage(
          l10n('configSuggestions.enableFailed', { pack: id }),
        );
        return;
      }
      rulePacksWebviewProvider.refresh();
      void vscode.window.showInformationMessage(
        l10n('configSuggestions.enabledToast', { pack: id }),
      );
      // Re-analyze so the newly-enabled pack's rules surface immediately, matching
      // the post-config-change behavior of the init command.
      const runAfter = getConfig().get<boolean>('runAnalysisAfterConfigChange', true) ?? true;
      if (runAfter) {
        await runAnalysisCommand(context);
        refreshAll();
      }
    }),
    vscode.commands.registerCommand('saropaLints.emitCompositePluginScaffold', async () => {
      await runEmitCompositePluginScaffold();
    }),
    vscode.commands.registerCommand('saropaLints.openConfig', openConfig),
    // Open pubspec.yaml — paired with the sidebar "Detected" row so a click on
    // that row takes the user to the file whose contents it summarizes.
    // Same multi-root guard as openConfig: never default to workspaceFolders[0].
    vscode.commands.registerCommand('saropaLints.openPubspec', async () => {
      const folder = await pickWorkspaceFolder({
        placeHolder: 'Choose the project whose pubspec.yaml to open',
      });
      if (!folder) return;
      const uri = vscode.Uri.file(path.join(folder.uri.fsPath, 'pubspec.yaml'));
      try {
        const doc = await vscode.workspace.openTextDocument(uri);
        await vscode.window.showTextDocument(doc);
      } catch (e) {
        const msg = e instanceof Error ? e.message : String(e);
        void vscode.window.showErrorMessage(l10n('notify.main.openPubspecFailed', { message: msg }));
      }
    }),
    // One-click toggle for the "Run analysis after config change" sidebar row.
    // Writing the boolean directly avoids dragging the user into the Settings
    // UI just to flip a checkbox; the row label updates on the next refresh.
    vscode.commands.registerCommand('saropaLints.toggleRunAnalysisAfterConfigChange', async () => {
      const cfg = vscode.workspace.getConfiguration('saropaLints');
      const cur = cfg.get<boolean>('runAnalysisAfterConfigChange', true) ?? true;
      const target = vscode.workspace.workspaceFolders?.length
        ? vscode.ConfigurationTarget.Workspace
        : vscode.ConfigurationTarget.Global;
      await cfg.update('runAnalysisAfterConfigChange', !cur, target);
      refreshAllSections();
    }),
    // One-click toggle for "Run analysis after dependency change" sidebar row.
    vscode.commands.registerCommand('saropaLints.toggleRunAnalysisAfterDependencyChange', async () => {
      const cfg = vscode.workspace.getConfiguration('saropaLints');
      const cur = cfg.get<boolean>('runAnalysisAfterDependencyChange', true) ?? true;
      const target = vscode.workspace.workspaceFolders?.length
        ? vscode.ConfigurationTarget.Workspace
        : vscode.ConfigurationTarget.Global;
      await cfg.update('runAnalysisAfterDependencyChange', !cur, target);
      refreshAllSections();
    }),
    // One-click severity toggles for the sidebar "Severity Filters" rows.
    // Each flips its boolean setting and refreshes all sidebar sections so
    // the row label updates from "On" to "Off" (or vice versa) immediately.
    ...registerSeverityToggle('saropaLints.toggleSeverityError', 'severity.error', refreshAllSections),
    ...registerSeverityToggle('saropaLints.toggleSeverityWarning', 'severity.warning', refreshAllSections),
    ...registerSeverityToggle('saropaLints.toggleSeverityInfo', 'severity.info', refreshAllSections),
    ...registerSeverityToggle('saropaLints.toggleSeverityHint', 'severity.hint', refreshAllSections),
    vscode.commands.registerCommand(
      'saropaLints.toggleTodosAndHacksScanner',
      async () => {
        // Note: writes to the EXISTING setting key
        // `saropaLints.todosAndHacks.workspaceScanEnabled` — no migration.
        // This command exists so the scanner toggle is invokable from the
        // palette and the dashboard pill without duplicating the setting.
        const cfg = vscode.workspace.getConfiguration('saropaLints.todosAndHacks');
        const cur = cfg.get<boolean>('workspaceScanEnabled', false);
        const target = vscode.workspace.workspaceFolders?.length
          ? vscode.ConfigurationTarget.Workspace
          : vscode.ConfigurationTarget.Global;
        await cfg.update('workspaceScanEnabled', !cur, target);
        refreshAllSections();
        refreshFindingsDashboardIfOpen(context);
      },
    ),
    vscode.commands.registerCommand('saropaLints.pickUiLanguage', async () => {
      const cfg = vscode.workspace.getConfiguration('saropaLints');
      const current = cfg.get<string>('uiLanguage', 'auto') ?? 'auto';
      const picked = await vscode.window.showQuickPick<LanguagePickItem>(
        buildUiLanguageQuickPickItems(),
        {
          title: l10n('uiLanguage.pick.title'),
          placeHolder: l10n('uiLanguage.pick.placeholder'),
        },
      );
      if (!picked || picked.value === current) return;
      // User settings: workspace-level writes can fail on some hosts (e.g. policy
      // or manifest edge cases) with "not a registered configuration"; UI
      // language is a personal preference and should match other global UX.
      await cfg.update('uiLanguage', picked.value, vscode.ConfigurationTarget.Global);
      const locale = applyUiLocalePreference();
      refreshAllSections();
      reloadOpenDashboardsForLocale();
      // Manifest NLS labels (activity bar, command titles, settings) are baked
      // at activation by VS Code and cannot be hot-swapped. A window reload is
      // required for those strings to pick up the new locale. Dashboards and
      // webviews refresh immediately via reloadOpenDashboardsForLocale above.
      const reloadChoice = await vscode.window.showInformationMessage(
        l10n('uiLanguage.reloadPrompt', { locale }),
        l10n('uiLanguage.reloadNow'),
        l10n('uiLanguage.reloadLater'),
      );
      if (reloadChoice === l10n('uiLanguage.reloadNow')) {
        await vscode.commands.executeCommand('workbench.action.reloadWindow');
      }
    }),
    vscode.commands.registerCommand('saropaLints.toggleSidebarSection', async (key: unknown) => {
      if (typeof key !== 'string') {
        // Command was invoked without a valid section key (e.g. from the
        // command palette where no argument is passed).  Nothing to toggle.
        return;
      }
      try {
        const cfg = vscode.workspace.getConfiguration('saropaLints');
        const def = defaultSidebarSectionVisible(key);
        const cur = cfg.get<boolean>(key, def) ?? def;
        const next = !cur;
        const target = vscode.workspace.workspaceFolders?.length
          ? vscode.ConfigurationTarget.Workspace
          : vscode.ConfigurationTarget.Global;
        await cfg.update(key, next, target);
        updateSidebarSectionVisibility();
        refreshAllSections();
      } catch (err) {
        // Surface config-update failures so the user sees feedback.
        const msg = err instanceof Error ? err.message : String(err);
        console.error(`toggleSidebarSection error for "${key}": ${msg}`);
        void vscode.window.showErrorMessage(
          l10n('notify.main.toggleSidebarSectionFailed', { message: msg }),
        );
      }
    }),
    vscode.commands.registerCommand('saropaLints.openRulePacks', () => {
      rulePacksWebviewProvider.openEditorPanel();
    }),
    vscode.commands.registerCommand('saropaLints.openConfigDashboard', () => {
      rulePacksWebviewProvider.openEditorPanel();
    }),
    vscode.commands.registerCommand('saropaLints.openAnalysisOptimizer', () => {
      analysisOptimizerProvider.openEditorPanel();
    }),
    vscode.commands.registerCommand('saropaLints.openPackageVibrancy', async () => {
      await vscode.commands.executeCommand('saropaLints.packageVibrancy.showReport');
      if (getLatestResults().length === 0) {
        await vscode.commands.executeCommand('saropaLints.packageVibrancy.scan');
      }
    }),
    vscode.commands.registerCommand('saropaLints.openViolationsWideReport', async () => {
      await openViolationsWideReport(context);
    }),
    vscode.commands.registerCommand('saropaLints.revealFindingsDashboard', async () => {
      await openViolationsWideReport(context);
    }),
    vscode.commands.registerCommand('saropaLints.openProjectVibrancyReport', async () => {
      await openProjectVibrancyReport();
    }),
    vscode.commands.registerCommand('saropaLints.openProjectVibrancySettings', async () => {
      await vscode.commands.executeCommand('workbench.action.openSettings', 'saropaLints.projectVibrancy');
    }),
    vscode.commands.registerCommand('saropaLints.openWalkthrough', () => {
      void vscode.commands.executeCommand(
        'workbench.action.openWalkthrough',
        'saropa.saropa-lints#saropaLints.gettingStarted',
        false,
      );
    }),
    vscode.commands.registerCommand('saropaLints.openHelpHub', () => {
      void showHelpHubQuickPick();
    }),
    vscode.commands.registerCommand('saropaLints.showAbout', () => {
      void showAboutPanel(context.extensionUri, extVersion);
    }),
    vscode.commands.registerCommand('saropaLints.showWelcome', () => {
      WelcomePanel.createOrShow(context);
    }),
    vscode.commands.registerCommand('saropaLints.showCommandCatalog', () => {
      showCommandCatalogPanel(context);
    }),
    vscode.commands.registerCommand('saropaLints.openPubDevSaropaLints', () => {
      void vscode.env.openExternal(vscode.Uri.parse('https://pub.dev/packages/saropa_lints'));
    }),
    // Store rating commands — opened from the Help Hub, Command Catalog, and
    // the "Rate Us" CTA on the Welcome panel.
    vscode.commands.registerCommand('saropaLints.rateOnMarketplace', () => {
      void vscode.env.openExternal(vscode.Uri.parse(MARKETPLACE_REVIEW_URL));
    }),
    vscode.commands.registerCommand('saropaLints.rateOnOpenVsx', () => {
      void vscode.env.openExternal(vscode.Uri.parse(OPEN_VSX_REVIEW_URL));
    }),
    // Creates .cursor/rules/saropa_lints_instructions.mdc from bundled template for AI agent guidelines.
    vscode.commands.registerCommand('saropaLints.createSaropaInstructions', async () => {
      // Multi-root bug: previously hard-coded `workspaceFolders?.[0]`, which
      // wrote into whichever folder happened to be first in the workspace
      // (e.g. saropa_drift_advisor) rather than the project the user was
      // actually working on. Pick the active editor's folder when available;
      // otherwise prompt so the user controls the destination explicitly.
      const folder = await pickWorkspaceFolder({
        placeHolder: 'Choose the project that should receive the Saropa Lints AI agent instructions',
      });
      if (!folder) {
        void vscode.window.showErrorMessage(l10n('notify.main.openWorkspaceFirst'));
        return;
      }
      const rulesDir = path.join(folder.uri.fsPath, '.cursor', 'rules');
      const destPath = path.join(rulesDir, 'saropa_lints_instructions.mdc');
      const templatePath = path.join(context.extensionUri.fsPath, 'media', 'saropa_lints_instructions.mdc');
      try {
        await vscode.window.withProgress(
          {
            location: vscode.ProgressLocation.Notification,
            title: 'Creating Saropa Lints instructions…',
            cancellable: false,
          },
          async () => {
            await fs.promises.mkdir(rulesDir, { recursive: true });
            await fs.promises.copyFile(templatePath, destPath);
          },
        );
        void vscode.window.showInformationMessage(
          l10n('notify.main.createInstructionsDone'),
        );
        const doc = await vscode.workspace.openTextDocument(destPath);
        void vscode.window.showTextDocument(doc);
      } catch (e) {
        const msg = e instanceof Error ? e.message : String(e);
        void vscode.window.showErrorMessage(l10n('notify.main.createInstructionsFailed', { message: msg }));
      }
    }),
    vscode.commands.registerCommand('saropaLints.focusView', async () => {
      // After consolidating Dashboards + Overview into a single flat view,
      // `focusView` is a backwards-compat alias for revealing the unified sidebar.
      await vscode.commands.executeCommand('saropaLints.editorDashboards.focus');
    }),
    vscode.commands.registerCommand('saropaLints.focusPackageVibrancyPackages', async () => {
      await vscode.commands.executeCommand('saropaLints.packageVibrancy.showReport');
    }),
    // Show all findings: clear filters and focus Violations view (e.g. from Summary "Total violations").
    vscode.commands.registerCommand('saropaLints.focusIssues', () => {
      issuesProvider.clearFilters();
      updateIssuesViewMessage();
      issuesProvider.expandAll();
      void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    }),
    // Focus Violations view filtered to a single file (Code Lens, Problems view "Show in Saropa Lints").
    vscode.commands.registerCommand('saropaLints.focusIssuesForFile', (filePath: string) => {
      const normalized = typeof filePath === 'string' ? filePath.replaceAll('\\', '/') : '';
      if (!normalized) return;
      issuesProvider.setTextFilter(normalized);
      updateIssuesViewMessage();
      issuesProvider.expandAll();
      void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    }),
    // Open file in editor AND filter Violations view (File Risk tree click).
    vscode.commands.registerCommand('saropaLints.openFileAndFocusIssues', (filePath: string) => {
      const normalized = typeof filePath === 'string' ? filePath.replaceAll('\\', '/') : '';
      if (!normalized) return;
      // Open the file in the editor so the user can see the source.
      const root = getProjectRoot();
      if (root) {
        const absPath = path.resolve(root, normalized);
        void vscode.window.showTextDocument(vscode.Uri.file(absPath), { preview: true });
      }
      // Also filter the Violations view to this file.
      issuesProvider.setTextFilter(normalized);
      updateIssuesViewMessage();
      issuesProvider.expandAll();
    }),
    // Focus Violations view filtered to the active editor's file (e.g. from Problems view context menu).
    vscode.commands.registerCommand('saropaLints.focusIssuesForActiveFile', () => {
      const root = getProjectRoot();
      const editor = vscode.window.activeTextEditor;
      if (!root || !editor?.document?.uri) {
        void vscode.window.showInformationMessage(l10n('notify.main.openFileForIssues'));
        return;
      }
      const relative = path.relative(root, editor.document.uri.fsPath).replaceAll('\\', '/');
      // Reuse text filter path matching instead of adding a second "file-only"
      // code path inside IssuesTreeProvider.
      issuesProvider.setTextFilter(relative);
      updateIssuesViewMessage();
      issuesProvider.expandAll();
      void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    }),
    vscode.commands.registerCommand('saropaLints.focusIssuesWithImpactFilter', (impact: string) => {
      if (impact && typeof impact === 'string') {
        issuesProvider.setImpactFilter(new Set([impact]));
        issuesProvider.setSeverityFilter(new Set(['error', 'warning', 'info']));
        updateIssuesViewMessage();
        issuesProvider.expandAll();
        void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
      }
    }),
    vscode.commands.registerCommand('saropaLints.focusIssuesWithSeverityFilter', (severity: string) => {
      if (severity && typeof severity === 'string') {
        issuesProvider.setSeverityFilter(new Set([severity]));
        issuesProvider.setImpactFilter(new Set(['critical', 'high', 'medium', 'low', 'opinionated']));
        updateIssuesViewMessage();
        issuesProvider.expandAll();
        void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
      }
    }),
    vscode.commands.registerCommand('saropaLints.refresh', () => {
      refreshAll();
      updateAllStatusBars();
      updateContext(getConfig().get<boolean>('enabled', true) ?? true, issuesProvider.hasViolations());
    }),
    vscode.commands.registerCommand('saropaLints.todosAndHacks.refresh', () => {
      const tcfg = vscode.workspace.getConfiguration('saropaLints.todosAndHacks');
      if (tcfg.get<boolean>('workspaceScanEnabled', false)) {
        void vscode.window.setStatusBarMessage('Saropa TODOs & Hacks: scanning…', 4000);
      }
      todosAndHacksProvider.refresh();
      void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    }),
    vscode.commands.registerCommand('saropaLints.todosAndHacks.toggleGroupByTag', async () => {
      const cfg = vscode.workspace.getConfiguration('saropaLints.todosAndHacks');
      const scanOn = cfg.get<boolean>('workspaceScanEnabled', false);
      const current = cfg.get<boolean>('groupByTag', false);
      await cfg.update('groupByTag', !current, vscode.ConfigurationTarget.Workspace);
      if (scanOn) {
        void vscode.window.setStatusBarMessage('Saropa TODOs & Hacks: scanning…', 4000);
      }
      todosAndHacksProvider.refresh();
      void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    }),
    vscode.commands.registerCommand('saropaLints.todosAndHacks.enableWorkspaceScan', async () => {
      const tcfg = vscode.workspace.getConfiguration('saropaLints.todosAndHacks');
      await tcfg.update('workspaceScanEnabled', true, vscode.ConfigurationTarget.Workspace);
      todosAndHacksProvider.refresh();
      void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    }),
    vscode.commands.registerCommand('saropaLints.driftAdvisor.refresh', async () => {
      const cfg = vscode.workspace.getConfiguration('saropaLints.driftAdvisor');
      if (!cfg.get<boolean>('integration', false)) {
        driftAdvisorProvider.setState(null, []);
        await onDriftAdvisorDisconnected(context.workspaceState);
        void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.connected', false);
        refreshAllSections();
        return;
      }
      if (driftAdvisorRefreshInProgress) return;
      driftAdvisorRefreshInProgress = true;
      void vscode.window.setStatusBarMessage('Saropa Drift Advisor: discovering server…', 4000);
      driftAdvisorProvider.setLoading(true);
      const portRange = cfg.get<number[]>('portRange', [8642, 8649]);
      const portMin = Array.isArray(portRange) && portRange.length >= 1 ? Math.max(1, portRange[0]) : 8642;
      const portMax = Array.isArray(portRange) && portRange.length >= 2 ? Math.min(65535, portRange[1]) : 8649;
      // Hosts default to localhost; users running the Drift server off-box (e.g. a
      // phone over Wi-Fi debugging, or several devices) list each IP here. An entry
      // may pin an exact port as "host:port"; bare hosts are scanned across the
      // port range. Blank/whitespace entries are dropped, falling back to localhost.
      const hostsCfg = cfg.get<string[]>('hosts', ['127.0.0.1']);
      const hosts = (Array.isArray(hostsCfg) ? hostsCfg : [])
        .map((h) => (h ?? '').trim())
        .filter(Boolean);
      // Hoisted so the catch block can report an auth failure against the same
      // server without re-running discovery.
      let server: Awaited<ReturnType<typeof discoverServer>> = null;
      try {
        server = await discoverServer(
          portMin,
          portMax,
          undefined,
          hosts.length > 0 ? hosts : ['127.0.0.1'],
        );
        if (!server) {
          driftAdvisorProvider.setState(null, []);
          await onDriftAdvisorDisconnected(context.workspaceState);
          void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.connected', false);
          void vscode.window.setStatusBarMessage('Saropa Drift Advisor: no server found', 5000);
          return;
        }
        // Read the auth token from settings so authenticated servers can be queried.
        const authToken = getDriftAuthToken();
        const issues = await fetchIssues(server, authToken);
        const mapped = await mapIssuesToLocations(issues);
        driftAdvisorProvider.setState(server, mapped);
        setDriftAdvisorServerConnected(true);
        void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.connected', true);
        void vscode.window.setStatusBarMessage('Saropa Drift Advisor: connected', 3000);
        // A server is connected through the Lints integration. If the standalone
        // Drift Advisor extension (which owns the richer Problems-panel experience)
        // is not installed, surface a once-per-workspace recommendation to install it.
        void maybeRecommendDriftAdvisor(context, true);
      } catch (err) {
        if (err instanceof DriftAuthError) {
          // Server is reachable but rejected the token — distinct from "no server"
          // so the tree can show an actionable auth error instead of going dark.
          if (server) driftAdvisorProvider.setAuthFailed(server);
          void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.connected', false);
          void vscode.window.setStatusBarMessage('Saropa Drift Advisor: authentication failed', 5000);
        } else {
          driftAdvisorProvider.setState(null, []);
          await onDriftAdvisorDisconnected(context.workspaceState);
          void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.connected', false);
          void vscode.window.setStatusBarMessage('Saropa Drift Advisor: error fetching issues', 5000);
        }
      } finally {
        driftAdvisorRefreshInProgress = false;
        refreshAllSections();
      }
    }),
    vscode.commands.registerCommand('saropaLints.driftAdvisor.openInBrowser', () => {
      const server = driftAdvisorProvider.getServer();
      if (server?.baseUrl) {
        void vscode.env.openExternal(vscode.Uri.parse(server.baseUrl));
      } else {
        void vscode.window.showInformationMessage(l10n('notify.main.driftAdvisorNotConnected'));
      }
    }),
    vscode.commands.registerCommand('saropaLints.driftAdvisor.enableIntegration', async () => {
      await vscode.workspace.getConfiguration('saropaLints.driftAdvisor').update('integration', true, vscode.ConfigurationTarget.Global);
      // Update context immediately so the toolbar icon flips without waiting for the config-change event.
      void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.integration', true);
    }),
    vscode.commands.registerCommand('saropaLints.driftAdvisor.disableIntegration', async () => {
      await vscode.workspace.getConfiguration('saropaLints.driftAdvisor').update('integration', false, vscode.ConfigurationTarget.Global);
      // Update context immediately so the toolbar icon flips without waiting for the config-change event.
      void vscode.commands.executeCommand('setContext', 'saropaLints.driftAdvisor.integration', false);
    }),
    vscode.commands.registerCommand('saropaLints.repairConfig', async () => {
      const success = await runRepairConfig(context);
      if (success) refreshAll();
    }),
    vscode.commands.registerCommand('saropaLints.setTier', async () => {
      // Capture pre-tier violation count from live diagnostics (not the stale
      // violations.json file) so the delta in the toast matches what the
      // dashboard will show once analysis settles.
      const root = getProjectRoot();
      const preLiveData = root ? readVisibleViolations(root) : null;
      const preTierTotal = preLiveData?.summary?.totalViolations ?? preLiveData?.violations?.length ?? 0;

      const result = await runSetTier(context);
      if (result) {
        // C6: setup.ts already runs analysis inside runSetTier when
        // runAnalysisAfterConfigChange is on; no duplicate call here.
        refreshAll();
        updateAllStatusBars();
        updateContext(getConfig().get<boolean>('enabled', true) ?? true, issuesProvider.hasViolations());

        // Defer the tier-change toast until debouncedRefresh fires with
        // settled live diagnostics. Showing the toast now would read stale
        // data (violations.json or a mid-analysis getDiagnostics snapshot)
        // while the dashboard reads fresh live diagnostics — producing the
        // "toast says N, dashboard shows 0" mismatch.
        // Cancel any prior fallback timer if the user changes tier again
        // before the first one resolved (rapid double-change).
        if (tierChangeFallbackTimer) clearTimeout(tierChangeFallbackTimer);

        // Signal the dashboard to show "Re-analyzing..." so the user sees
        // why the findings table is empty during the analysis gap.
        postDashboardAnalysisProgress('started');

        const isUpgrade = TIER_ORDER.indexOf(result.tier) > TIER_ORDER.indexOf(result.previousTier);
        pendingTierChangeInfo = {
          tierLabel: result.tierLabel,
          previousTier: result.previousTier,
          isUpgrade,
          preTierTotal,
        };

        // Safety fallback: if debouncedRefresh never fires (plugin not loaded,
        // violations.json never written), show a simple confirmation after 15 s
        // so the tier change doesn't silently vanish.
        tierChangeFallbackTimer = setTimeout(() => {
          tierChangeFallbackTimer = undefined;
          if (!pendingTierChangeInfo) return;
          const stale = pendingTierChangeInfo;
          pendingTierChangeInfo = undefined;
          // Clear "Re-analyzing..." since we're giving up waiting.
          postDashboardAnalysisProgress('completed');
          void showTierChangeNotification({
            tierLabel: stale.tierLabel,
            isUpgrade: stale.isUpgrade,
            postTotal: 0,
            criticalPlusHigh: 0,
            delta: 0,
          });
        }, 15_000);
      }
    }),
    // Switch between the `light` (default, ~200 error/warning rules in-process)
    // and `full` (every enabled rule in-process) analysis lanes. See
    // `lib/src/config/rule_lane.dart` and `plans/PLAN_two_lane_daemon_architecture.md`.
    // No refreshAll()/status-bar update afterward: a lane change does not alter
    // which rules are enabled or violations.json, only where they execute — the
    // command's own notification (via runSetLane) is the complete feedback loop.
    vscode.commands.registerCommand('saropaLints.setLane', async () => {
      await runSetLane();
    }),
    // D1/I1: Focus Violations view filtered to a set of rule names.
    // Shared helper — hides all rules EXCEPT the given set and resets orthogonal filters.
    ...['saropaLints.focusIssuesForOwasp', 'saropaLints.focusIssuesForRules'].map((cmdId) =>
      vscode.commands.registerCommand(cmdId, (arg: unknown) => {
        // Resolve rules: direct string[] (TreeItem click) or node (context menu).
        let rules: string[] | undefined;
        if (Array.isArray(arg)) {
          rules = arg;
        } else if (arg && typeof arg === 'object' && 'kind' in arg) {
          const node = arg as { kind: string; rules?: string[]; ruleName?: string };
          if (node.kind === 'triageGroup' && Array.isArray(node.rules)) {
            rules = node.rules;
          } else if (node.kind === 'triageRule' && typeof node.ruleName === 'string') {
            rules = [node.ruleName];
          }
        }
        if (!rules || rules.length === 0) return;
        const allRules = issuesProvider.getRuleNamesFromData();
        const keep = new Set(rules);
        const toHide = new Set(allRules.filter((r) => !keep.has(r)));
        issuesProvider.setTextFilter('');
        issuesProvider.setSeverityFilter(new Set(['error', 'warning', 'info']));
        issuesProvider.setImpactFilter(new Set(['critical', 'high', 'medium', 'low', 'opinionated']));
        issuesProvider.setRulesToHide(toHide);
        updateIssuesViewMessage();
        issuesProvider.expandAll();
        void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
      }),
    ),
    // Summary metadata drill-down: filter Issues view by rules whose metadata
    // field matches the selected value (e.g. ruleType=vulnerability).
    vscode.commands.registerCommand(
      'saropaLints.focusIssuesByRuleMetadata',
      (field: 'ruleType' | 'ruleStatus', expectedValue: string) => {
        if (!field || !expectedValue) return;
        const root = getProjectRoot();
        if (!root) return;
        const data = readViolations(root);
        if (!data) return;

        const matchingRules = new Set<string>();
        const byRule = data.config?.ruleMetadataByRule ?? {};
        for (const [ruleName, metadata] of Object.entries(byRule)) {
          if (!metadata || typeof metadata !== 'object') continue;
          const candidate =
            field === 'ruleType' ? metadata.ruleType : metadata.ruleStatus;
          if (candidate === expectedValue) matchingRules.add(ruleName);
        }
        // Backfill from per-violation metadata for backward compatibility.
        for (const violation of data.violations) {
          const candidate =
            field === 'ruleType'
              ? violation.metadata?.ruleType
              : violation.metadata?.ruleStatus;
          if (candidate === expectedValue) matchingRules.add(violation.rule);
        }

        if (matchingRules.size === 0) return;
        const allRules = issuesProvider.getRuleNamesFromData();
        const toHide = new Set(allRules.filter((r) => !matchingRules.has(r)));
        issuesProvider.setTextFilter('');
        issuesProvider.setSeverityFilter(new Set(['error', 'warning', 'info']));
        issuesProvider.setImpactFilter(
          new Set(['critical', 'high', 'medium', 'low', 'opinionated']),
        );
        issuesProvider.setRulesToHide(toHide);
        updateIssuesViewMessage();
        issuesProvider.expandAll();
        void vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
      },
    ),
    vscode.commands.registerCommand('saropaLints.explainRule', (arg: unknown) => {
      if (typeof arg === 'string' && arg.trim().length > 0) {
        // Bug fix: this branch used to open the panel with only the bare rule name, leaving
        // message/correction/severity/impact/OWASP all undefined even when the rule HAS fired
        // in this workspace and violations.json already has that detail — e.g. when the config
        // dashboard's rule-finder search posts an 'explainRule' message for a matched code. Look
        // up a matching violation first (same enrichment the no-arg/quickpick fallback path
        // below already does) so the panel shows full detail whenever it's available; only fall
        // back to the bare name when no workspace/violations data exists or nothing matches.
        const ruleName = arg.trim();
        const root = getProjectRoot();
        const violation = root ? readViolations(root)?.violations.find((v) => v.rule === ruleName) : undefined;
        if (violation) {
          openRuleExplainPanelForViolation(violation);
        } else {
          openRuleExplainPanel({ ruleName });
        }
        return;
      }
      // Accept the documented `{ ruleId }` object form a sibling envelope's
      // `fix.command` passes (plan §3); the suite contract keys on `ruleId`.
      if (arg && typeof arg === 'object' && 'ruleId' in arg) {
        const ruleId = (arg as { ruleId: unknown }).ruleId;
        if (typeof ruleId === 'string' && ruleId.trim().length > 0) {
          openRuleExplainPanel({ ruleName: ruleId.trim() });
          return;
        }
      }
      const node = arg as IssueTreeNode | undefined;
      if (node?.kind === 'violation' && 'violation' in node) {
        openRuleExplainPanelForViolation(node.violation);
        return;
      }
      const root = getProjectRoot();
      if (!root) {
        void vscode.window.showInformationMessage(l10n('notify.main.openWorkspaceFirst'));
        return;
      }
      const data = readViolations(root);
      const violations = data?.violations ?? [];
      if (violations.length === 0) {
        void vscode.window.showInformationMessage(l10n('notify.main.noViolationsRunAnalysis'));
        return;
      }
      const ruleNames = [...new Set(violations.map((v) => v.rule))].sort((a, b) => a.localeCompare(b));
      void vscode.window.showQuickPick(ruleNames, {
        title: 'Explain rule',
        placeHolder: 'Select a rule to view details',
        matchOnDescription: true,
      }).then((selected) => {
        if (!selected) return;
        const first = violations.find((v) => v.rule === selected);
        if (first) openRuleExplainPanelForViolation(first);
        else openRuleExplainPanel({ ruleName: selected });
      });
    }),
    vscode.commands.registerCommand(
      'saropaLints.explainRuleFromSuggestion',
      (ruleName: unknown, sourceRule: unknown) => {
        if (typeof ruleName !== 'string' || ruleName.trim().length === 0) return;
        const normalizedRule = ruleName.trim();
        const source = typeof sourceRule === 'string' ? sourceRule.trim() : '';
        relatedRuleTelemetry.track('suggestions.relatedRuleOpen', {
          ruleName: normalizedRule,
          sourceRule: source,
        });
        openRuleExplainPanel({ ruleName: normalizedRule });
      },
    ),
    vscode.commands.registerCommand('saropaLints.showOutput', showOutputChannel),
    // Diagnose: dumps full scan-on-save pipeline state to the output channel.
    // Wired to the status bar item click — one-click triage for users seeing
    // zero diagnostics. Not registered in package.json contributes.commands
    // because it's only reachable via the status bar (UI surface, not palette).
    vscode.commands.registerCommand('saropaLints.scanOnSave.diagnose', () => {
      scanOnSaveController.diagnose();
    }),
    // Clear stale scan-on-save diagnostics and rescan open editors. Called
    // internally after operations that restart the analysis server, so
    // the scan-on-save channel (independent of the server) stays in sync.
    vscode.commands.registerCommand('saropaLints.scanOnSave.clearAndRescan', () => {
      scanOnSaveController.clearAndRescan();
    }),
    vscode.commands.registerCommand('saropaLints.showRelatedRuleTelemetry', () => {
      showRelatedRuleTelemetryPanel(relatedRuleTelemetry);
    }),
    vscode.commands.registerCommand('saropaLints.resetRelatedRuleTelemetry', () => {
      relatedRuleTelemetry.reset();
      void vscode.window.showInformationMessage(
        l10n('notify.main.telemetryReset'),
      );
    }),
    // "Copy Latest Report" — grabs the newest `*_saropa_lint_report.log`
    // (the Dart plugin's consolidated analysis report with top rules,
    // concentration, and triage sections) and puts its full contents on
    // the clipboard. Lets users paste directly into a chat / issue /
    // email without navigating date folders. Chosen over exporting a
    // curated subset: the whole report is small enough (< 1 MB on the
    // real contacts project even with 14k issues), and users who pipe
    // into an LLM always want the full header + every section.
    vscode.commands.registerCommand('saropaLints.copyLatestReport', async () => {
      const root = getProjectRoot();
      if (!root) {
        vscode.window.showErrorMessage(l10n('notify.main.noWorkspaceOpen'));
        return;
      }
      const reportPath = findLatestAnalysisReport(root);
      if (!reportPath) {
        vscode.window.showWarningMessage(
          l10n('notify.main.noAnalysisReport'),
        );
        return;
      }
      try {
        const content = fs.readFileSync(reportPath, 'utf-8');
        await vscode.env.clipboard.writeText(content);
        // Show the resolved filename so users who have multiple runs in
        // flight can confirm which one landed on their clipboard.
        const name = path.basename(reportPath);
        void vscode.window.showInformationMessage(l10n('notify.main.copiedReport', { name }));
      } catch (err) {
        const message = err instanceof Error ? err.message : String(err);
        void vscode.window.showErrorMessage(
          l10n('notify.main.readReportFailed', { message }),
        );
      }
    }),
    // "Open Latest Report" — opens the newest `*_saropa_lint_report.log`
    // in an editor tab. Preview mode is off (preserveFocus: false, preview:
    // false) because users who explicitly asked to open the report want
    // a persistent tab, not a fleeting peek that gets replaced by the
    // next file they click.
    vscode.commands.registerCommand('saropaLints.openLatestReport', async () => {
      const root = getProjectRoot();
      if (!root) {
        vscode.window.showErrorMessage(l10n('notify.main.noWorkspaceOpen'));
        return;
      }
      const reportPath = findLatestAnalysisReport(root);
      if (!reportPath) {
        vscode.window.showWarningMessage(
          l10n('notify.main.noAnalysisReport'),
        );
        return;
      }
      try {
        const uri = vscode.Uri.file(reportPath);
        const doc = await vscode.workspace.openTextDocument(uri);
        await vscode.window.showTextDocument(doc, { preview: false });
      } catch (err) {
        const message = err instanceof Error ? err.message : String(err);
        void vscode.window.showErrorMessage(
          l10n('notify.main.openReportFailed', { message }),
        );
      }
    }),
    // D2: Export OWASP Compliance Report as markdown.
    vscode.commands.registerCommand('saropaLints.exportOwaspReport', async () => {
      const root = getProjectRoot();
      if (!root) {
        vscode.window.showErrorMessage(l10n('notify.main.noWorkspaceOpen'));
        return;
      }
      const data = readViolations(root);
      if (!data) {
        vscode.window.showErrorMessage(l10n('notify.main.noAnalysisData'));
        return;
      }
      const report = generateOwaspReport(data, root);
      const folder = saropaLintsDataPath(root);
      try { fs.mkdirSync(folder, { recursive: true }); } catch { /* exists */ }
      const filePath = path.join(folder, 'owasp_compliance_report.md');
      fs.writeFileSync(filePath, report, 'utf-8');
      const doc = await vscode.workspace.openTextDocument(vscode.Uri.file(filePath));
      await vscode.window.showTextDocument(doc);
      // Report: log export action.
      logSection('OWASP Export');
      logReport(`- Exported to ${filePath}`);
      flushReport(root);
    }),
    ...registerIssuesViewCommands({
      issuesProvider,
      updateIssuesViewMessage,
      getProjectRoot,
      // Live source enriched with the bundled rule catalog: the metadata filters
      // and hotspot review read per-rule type/status from the catalog now, so
      // they stay in sync with the Problems panel instead of a stale export.
      readViolations: readLiveViolations,
      hotspotReviewState,
    }),
    // I2: Triage actions — disable/enable rules via analysis_options_custom.yaml overrides.
    // Shared helper extracts rule names from string[] (TreeItem click) or node (context menu).
    ...['saropaLints.disableRules', 'saropaLints.enableRules'].map((cmdId) =>
      vscode.commands.registerCommand(cmdId, async (arg: unknown) => {
        const isDisable = cmdId === 'saropaLints.disableRules';
        const rules = resolveRulesFromArg(arg);
        if (!rules || rules.length === 0) return;
        const root = getProjectRoot();
        if (!root) return;
        // Confirm for large groups (>5 rules).
        if (rules.length > 5) {
          const verb = isDisable
            ? l10n('notify.main.actionDisable')
            : l10n('notify.main.actionEnable');
          const ok = await vscode.window.showWarningMessage(
            l10n('notify.main.bulkRuleToggleConfirm', { verb, count: String(rules.length) }),
            { modal: true },
            verb,
          );
          if (ok !== verb) return;
        }
        // I2: Write overrides then re-init + re-analyze.
        if (isDisable) {
          writeRuleOverrides(root, rules.map((r) => ({ rule: r, enabled: false })));
        } else {
          // Enable: remove false overrides so tier default applies.
          removeRuleOverrides(root, rules);
        }
        const initOk = await runInitializeConfig(context, `${isDisable ? 'Disabling' : 'Enabling'} ${rules.length} rule${rules.length === 1 ? '' : 's'}`);
        if (!initOk) return;
        const runAfter = getConfig().get<boolean>('runAnalysisAfterConfigChange', true) ?? true;
        if (runAfter) await runAnalysisCommand(context);
        refreshAll();
        updateAllStatusBars();
        updateContext(getConfig().get<boolean>('enabled', true) ?? true, issuesProvider.hasViolations());
        await vscode.commands.executeCommand('saropaLints.editorDashboards.focus');
      }),
    ),
    /* Re-enable disabled rules — multi-select quick-pick over the rules
       currently disabled in analysis_options_custom.yaml. Surfaced from
       the Findings dashboard More menu because users who disabled a rule
       from that dashboard previously had no in-dashboard path back to
       enable it.
       Why filter to readRuleOverrides() instead of readDisabledRules():
       saropaLints.enableRules delegates to removeRuleOverrides, which
       only edits analysis_options_custom.yaml. Rules disabled at the
       analysis_options.yaml diagnostics level (also returned by
       readDisabledRules) cannot be re-enabled by that path — listing
       them here would be a quiet no-op for the user. */
    vscode.commands.registerCommand('saropaLints.reEnableDisabledRules', async () => {
      const root = getProjectRoot();
      if (!root) return;
      const overrides = readRuleOverrides(root);
      const disabled: string[] = [];
      for (const [rule, enabled] of overrides) {
        if (!enabled) disabled.push(rule);
      }
      disabled.sort();
      if (disabled.length === 0) {
        await vscode.window.showInformationMessage(
          l10n('findingsDash.menuPalette.reEnableNoneMessage'),
        );
        return;
      }
      const picks = await vscode.window.showQuickPick(
        disabled.map((r) => ({ label: r, picked: false })),
        {
          canPickMany: true,
          title: l10n('findingsDash.menuPalette.reEnableQuickPickTitle'),
          placeHolder: l10n('findingsDash.menuPalette.reEnableQuickPickPlaceholder'),
          matchOnDescription: true,
        },
      );
      if (!picks || picks.length === 0) return;
      const ruleNames = picks.map((p) => p.label);
      await vscode.commands.executeCommand('saropaLints.enableRules', ruleNames);
    }),
  );

  // ── Copy as JSON commands ───────────────────────────────────────────────
  // Each view gets its own command so context menus target the right view.
  // Guarded: providers may be undefined if activation setup failed above.
  try {
    registerCopyAsJsonCommands(context, {
      issuesProvider,
      summaryProvider,
      securityProvider,
      fileRiskProvider,
    });
  } catch (err) {
    console.error('[Saropa Lints] Copy-as-JSON command registration failed:', err);
  }

  // Package Vibrancy subsystem — registers its own views, commands, and providers
  // under the shared saropaLints sidebar container.
  // Wrapped in try/catch so a vibrancy failure doesn't kill the entire extension.
  try {
    runVibrancyActivation(context, (data) => {
      vibrancyData = data;
      updateAllStatusBars();
      refreshAllSections();
    }, pubspecValidator);
  } catch (err) {
    console.error('[Saropa Lints] Package Vibrancy activation failed:', err);
    // Fallback: if vibrancy fails, register standalone pubspec listeners
    // so pubspec validation still works without vibrancy/SDK diagnostics.
    // Guard: pubspecValidator may be undefined if the main setup try/catch
    // failed before its assignment.
    if (pubspecValidator) {
      registerFallbackPubspecListeners(context, pubspecValidator);
    }
  }

  // ── Command registration self-test ──────────────────────────────────
  // Deferred so it never delays activation. Compares registered commands
  // against package.json declarations; logs mismatches to Extension Host
  // output so a broken registration is visible without user interaction.
  setTimeout(() => {
    try {
      const manifest = context.extension.packageJSON as {
        contributes?: { commands?: Array<{ command: string }> };
      };
      const declared = (manifest.contributes?.commands ?? []).map((c) => c.command);
      if (declared.length === 0) return;
      // getCommands(true) includes internal commands; filter to our prefix.
      void vscode.commands.getCommands(true).then((registered) => {
        const registeredSet = new Set(registered);
        const missing = declared.filter((id) => !registeredSet.has(id));
        if (missing.length > 0) {
          console.warn(
            `[Saropa Lints] ${missing.length} declared command(s) not registered:`,
            missing.join(', '),
          );
        }
      });
    } catch {
      // Self-test is best-effort — never surface this to the user.
    }
  }, 3_000);

  // Background upgrade check — runs asynchronously, fails silently.
  // Runs even when Lint integration is Off (saropaLints.enabled=false): that is
  // exactly when an outdated dependency goes unnoticed. Besides reading files, it shows a
  // status bar item and an upgrade prompt; that is intended when integration is Off.
  // Start-up detection supersedes the old lock-only toast: it covers pubspec,
  // plugin-only and both routes with one prompt (compat/startupController.ts).
  if (isDartProject && root) {
    onRouteStatusChange(() => updateAllStatusBars());
    registerStartupDetection(context, (m) => console.log(m));
  }

  // Prompt setup when this is a Dart project but saropa_lints is not in
  // pubspec.yaml. The notification is the most discoverable entry point for
  // new users who don't yet know to look in the sidebar.
  if (isDartProject && root && !hasSaropaLintsDep(root)) {
    const setUpLabel = l10n('notify.main.actionSetUpProject');
    void vscode.window.showInformationMessage(
      l10n('notify.main.setupPrompt'),
      setUpLabel,
      l10n('notify.main.actionNotNow'),
    ).then((choice) => {
      if (choice === setUpLabel) {
        void vscode.commands.executeCommand('saropaLints.enable');
      }
    });
  }

  // Show the "What's New" welcome panel on every activation until the user explicitly
  // opts out (the panel only lets them do that after scrolling through it once — see
  // welcomePanel.ts). This is deliberately stickier than a one-time "seen it" flag:
  // v16 changed the default diagnostic engine, and a single dismissible toast is not
  // enough weight for a change to what actually produces the user's diagnostics.
  // Capture upgrade history first: decides whether the panel's red engine-change card
  // renders (only for confirmed upgrades from before v16), then stores this version.
  recordActivationVersion(context);
  if (context.globalState.get<boolean>(SHOW_ON_ACTIVATION_KEY, true)) {
    // Delayed so the sidebar and status bar finish their first render before
    // an editor tab steals focus.
    setTimeout(() => WelcomePanel.createOrShow(context), 3000);
  }

  // Package API version 1.0.0: What's New sidebar row and reading view, the
  // post-upgrade notice, the optional Saropa Utils consumer, and the
  // exported `packages` member below. The closure reads refreshAllSections
  // at call time, so it reaches the real sidebar refresh once setup is done.
  const packagesApi = registerPackageApi(context, () => refreshAllSections());
  // Sync the What's New row with the state registration just computed.
  refreshAllSections();

  // Public API for other extensions (e.g. Saropa Log Capture). See api.ts and extension README.
  const api: SaropaLintsApi = {
    apiVersion: 1,
    async getDailySummary(date: string) {
      const r = getProjectRoot();
      const data = r ? readViolations(r) : null;
      // Undefined (not an empty summary) before any analysis exists, so the
      // Suite omits this tool's section entirely.
      if (!data) return undefined;
      return buildDailySummary({
        date,
        data,
        history: loadHistory(context.workspaceState),
        outdatedPackages: countOutdatedPackages(),
      });
    },
    getViolationsData(): ViolationsData | null {
      const r = getProjectRoot();
      return r ? readViolations(r) : null;
    },
    getViolationsPath(): string | null {
      const r = getProjectRoot();
      return r ? getViolationsFilePath(r) : null;
    },
    getHealthScoreParams() {
      return {
        impactWeights: { ...IMPACT_WEIGHTS },
        decayRate: DECAY_RATE,
      };
    },
    runAnalysis(): Promise<boolean> {
      return runAnalysisCommand(context);
    },
    async runAnalysisForFiles(files: string[]): Promise<boolean> {
      // Public API preserves the boolean contract — internal callers use the
      // richer { ok, cancelled } result directly.
      const result = await runAnalysisForFilesCommand(context, files, { showProgress: false });
      return result.ok;
    },
    getVersion(): string {
      return extVersion || '0.0.0';
    },
    packages: packagesApi,
  };
  return api;
}

/** Extract rule names from command arg: string[] (TreeItem click) or triage node (context menu). */
function resolveRulesFromArg(arg: unknown): string[] | undefined {
  if (Array.isArray(arg)) return arg;
  if (arg && typeof arg === 'object' && 'kind' in arg) {
    const node = arg as { kind: string; rules?: string[]; ruleName?: string; violation?: { rule?: string } };
    if (node.kind === 'triageGroup' && Array.isArray(node.rules)) return node.rules;
    if (node.kind === 'triageRule' && typeof node.ruleName === 'string') return [node.ruleName];
    // Support invoking disableRules from a violation node in the issues tree.
    if (node.kind === 'violation' && typeof node.violation?.rule === 'string') return [node.violation.rule];
  }
  return undefined;
}

/** A status bar menu row: a QuickPick item that carries the command it runs. */
interface StatusBarPickItem extends vscode.QuickPickItem {
  commandId?: string;
}

/** Pre-computed counts passed from the tier-change handler to the notification. */
interface TierChangeNotification {
  tierLabel: string;
  isUpgrade: boolean;
  postTotal: number;
  criticalPlusHigh: number;
  delta: number;
}

/**
 * Show a smart notification after a tier change.
 *
 * On upgrade with many violations, tells the user the Violations view has been
 * auto-filtered to critical+high so they aren't overwhelmed by thousands of
 * new violations at once. Provides a "Show All" escape hatch.
 *
 * On downgrade or small upgrade (≤50 total), shows a simple delta message
 * without auto-filtering.
 */
async function showTierChangeNotification(info: TierChangeNotification): Promise<void> {
  const deltaText = info.delta > 0 ? `+${info.delta.toLocaleString()}` : info.delta.toLocaleString();

  if (info.isUpgrade && info.postTotal > 50 && info.criticalPlusHigh > 0) {
    // Auto-filter was applied by the handler — notify user and offer escape hatch.
    const msg = `${info.tierLabel} tier: ${info.postTotal.toLocaleString()} violations (${deltaText}). `
      + `Showing ${info.criticalPlusHigh} critical + high — fix these first.`;
    const choice = await vscode.window.showInformationMessage(msg, 'View Violations', 'Show All');
    if (choice === 'View Violations') {
      // Use revealFindingsDashboard (not focusIssues) to preserve the auto-filter that was
      // applied by the handler — focusIssues calls clearFilters() first.
      await vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    } else if (choice === 'Show All') {
      // User wants to see everything — clear the auto-filter via the existing command.
      await vscode.commands.executeCommand('saropaLints.clearIssuesFilters');
      await vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    }
  } else {
    // Downgrade, small upgrade, or zero critical+high — simple confirmation.
    const msg = info.delta === 0
      ? `Tier changed to ${info.tierLabel}.`
      : `Tier changed to ${info.tierLabel} (${deltaText} violations).`;
    const choice = await vscode.window.showInformationMessage(msg, 'View Violations');
    if (choice === 'View Violations') {
      await vscode.commands.executeCommand('saropaLints.revealFindingsDashboard');
    }
  }
}

/**
 * I5: Show a score-aware notification after enable with action buttons.
 * Three cases:
 *   1. Score available → "Your project scores 72/100. Room to improve."
 *   2. Violations but no score → "Saropa Lints found N violations."
 *   3. No data (analysis didn't run) → "Saropa Lints is enabled."
 */
async function showFirstRunNotification(
  health: { score: number } | null,
  totalViolations: number,
): Promise<void> {
  let message: string;
  let primaryAction: string;

  if (health) {
    const band = scoreColorBand(health.score);
    // User-facing qualifier for the score band (avoids nested ternary for lint compliance).
    let qualifier: string;
    if (band === 'green') {
      qualifier = 'Great start!';
    } else if (band === 'yellow') {
      qualifier = 'Room to improve.';
    } else {
      qualifier = 'Needs attention.';
    }
    message = `Saropa Lints: Your project scores ${health.score}/100. ${qualifier}`;
    primaryAction = 'View Violations';
  } else if (totalViolations > 0) {
    message = `Saropa Lints found ${totalViolations} violation${totalViolations === 1 ? '' : 's'}.`;
    primaryAction = 'View Violations';
  } else {
    message = 'Saropa Lints is enabled. Run analysis to see your health score.';
    primaryAction = 'Run Analysis';
  }

  const choice = await vscode.window.showInformationMessage(
    message,
    primaryAction,
    'Configure Rules',
  );

  if (choice === 'View Violations') {
    await vscode.commands.executeCommand('saropaLints.focusIssues');
  } else if (choice === 'Run Analysis') {
    await vscode.commands.executeCommand('saropaLints.runAnalysis');
  } else if (choice === 'Configure Rules') {
    await vscode.commands.executeCommand('saropaLints.openConfigDashboard');
  }
}

export function deactivate(): void {
  // Wrapped in try/catch so a vibrancy teardown error doesn't prevent clean shutdown.
  try {
    stopFreshnessWatcher();
  } catch (err) {
    console.error('[Saropa Lints] Package Vibrancy deactivation failed:', err);
  }
  // The Drift table-location cache creates its `**/*.dart` file watcher lazily, on the first
  // poll that has to resolve a table, so it is owned by that module rather than by this file's
  // subscriptions list. Dispose it explicitly here — nothing else will. Separate try/catch so a
  // failure above cannot skip it, and vice versa.
  try {
    disposeTableLocationWatcher();
  } catch (err) {
    console.error('[Saropa Lints] Drift table cache teardown failed:', err);
  }
}

/**
 * Registers a one-click toggle command for a `saropaLints.severity.*`
 * boolean setting. Returns a single-element array so the caller can
 * spread it into the subscriptions list.
 */
function registerSeverityToggle(
  commandId: string,
  settingKey: string,
  refreshAllSections: () => void,
): vscode.Disposable[] {
  return [
    vscode.commands.registerCommand(commandId, async () => {
      const cfg = vscode.workspace.getConfiguration('saropaLints');
      const cur = cfg.get<boolean>(settingKey, true) !== false;
      const target = vscode.workspace.workspaceFolders?.length
        ? vscode.ConfigurationTarget.Workspace
        : vscode.ConfigurationTarget.Global;
      await cfg.update(settingKey, !cur, target);
      refreshAllSections();
    }),
  ];
}
