import { escapeHtml } from '../vibrancy/views/html-utils';
import { l10n } from '../i18n/runtime';
import { formatBytes } from './processQuery';

/**
 * Runtime snapshot of a single diagnostic engine (analyzer, scan daemon, LSP).
 * Moved here (from the former standalone Debug Panel sidebar webview) when
 * the engine cards merged into the Health Panel editor-tab dashboard.
 */
export interface EngineStatus {
  /** Stable machine key for toggle messages and data-attributes.
   *  Must match the message union: 'master' | 'analyzer' | 'scanDaemon' | 'lspServer' | 'ci'. */
  key: 'master' | 'analyzer' | 'scanDaemon' | 'lspServer' | 'ci';
  /** Display name shown in the panel header row — must come from l10n(). */
  name: string;
  /** Whether the user has toggled this engine on. */
  enabled: boolean;
  /** Freeform lifecycle label: "active", "idle", "running", "stopped", "starting", etc. */
  status: string;
  /** OS process ID when the engine is running. */
  pid?: number;
  /** Number of lint rules loaded by this engine. */
  ruleCount?: number;
  /** Resident set size in bytes. */
  rssBytes?: number;
  /** Explanatory note when RSS cannot be measured (e.g. in-process engines). */
  rssNote?: string;
  /**
   * WP4 (`plans/PLAN_ext_ui_dart_deferred.md`): live workspace-scan progress
   * for the LSP server, read from its `saropa/scanProgress` custom
   * notification (see `SaropaLspClient.lastScanProgress`). Undefined for
   * engines that don't run a workspace scan, or once none has started yet.
   */
  scanProgress?: { filesScanned: number; totalFiles: number };
}

/** Callback signatures the host supplies so the panel can read engine state. */
export interface EngineStatusDeps {
  /** Master switch (`saropaLints.enabled`) — gates all engines. */
  getMasterSwitchStatus: () => EngineStatus;
  getAnalyzerPluginStatus: () => EngineStatus;
  getScanDaemonStatus: () => EngineStatus;
  getLspServerStatus: () => EngineStatus;
  /**
   * WP3: the CI card is derived from `.github/workflows/saropa-lints.yml`
   * on disk, not a live process — see extension.ts's `getCiStatus` and
   * `src/systemHealth/ciWorkflow.ts` for the on-disk state machine.
   */
  getCiStatus: () => EngineStatus;
}

// ────────────────────────────────────────────────────────────────
// Engine conflict (Live Analysis + LSP Server)
// ────────────────────────────────────────────────────────────────

/**
 * True when `key` is one half of an active Live Analysis / LSP Server
 * conflict. Both publish their own live diagnostics for the same files, with
 * no cross-filtering, so running both shows findings twice and analyzes the
 * project twice. Shared by the engine cards and the sidebar Engines row so
 * the two surfaces cannot disagree.
 *
 * Reads `enabled`, which is effective state rather than configuration: the
 * live `plugins:` block on disk for the analyzer, and a running language
 * client for the LSP. A server that is configured on but failed to start
 * publishes nothing, so it must not be flagged.
 */
export function isInEngineConflict(key: EngineStatus['key'], engines: readonly EngineStatus[]): boolean {
  // Other engines (scan on save, CI, master) are never part of this conflict.
  if (key !== 'analyzer' && key !== 'lspServer') return false;
  const isOn = (wanted: EngineStatus['key']) => engines.some((e) => e.key === wanted && e.enabled);
  return isOn('analyzer') && isOn('lspServer');
}

/**
 * Warning triangle for a conflicting card. Inline SVG because the panel's CSP
 * (`default-src 'none'`) blocks the codicon font; the color comes from the
 * theme's warning token through `currentColor`. The reason is on both
 * `title` (hover) and `aria-label` (screen readers).
 */
function buildConflictIcon(): string {
  const reason = escapeHtml(l10n('debug.engine.conflictWarning'));
  return `<span class="engine-conflict" role="img" aria-label="${reason}" title="${reason}">`
    + '<svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true" focusable="false">'
    + '<path fill="none" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round" d="M8 1.8 15 14H1z"/>'
    + '<path fill="none" stroke="currentColor" stroke-width="1.4" d="M8 6v4M8 11.2v1.4"/>'
    + '</svg></span>';
}

// ────────────────────────────────────────────────────────────────
// Section builders
// ────────────────────────────────────────────────────────────────

/**
 * Render the "Diagnostic Engines" heading, the master switch (if supplied),
 * and one card per engine. When the master switch is off, ONLY the Scan
 * Daemon card is dimmed and disabled: that is the sole engine gated by
 * `saropaLints.enabled`. The analyzer plugin (YAML block) and LSP server
 * (own setting) keep working independently, so their toggles stay live.
 */
export function buildEnginesSection(
  engines: EngineStatus[],
  masterEnabled?: boolean,
): string {
  // Derive the flag from the master entry when the caller omits it, so the
  // card state and the dimming can never disagree.
  const gateOpen = masterEnabled ?? engines.find((e) => e.key === 'master')?.enabled;
  const heading = escapeHtml(l10n('debug.section.engines'));
  const summary = escapeHtml(l10n('debug.section.enginesRecommendation'));

  // Separate the master pseudo-engine from the real engine cards.
  const masterEngine = engines.find((e) => e.key === 'master');
  const realEngines = engines.filter((e) => e.key !== 'master');

  const masterCard = masterEngine ? buildMasterSwitchCard(masterEngine) : '';
  // The conflict flag needs the whole engine list, so it is decided here and
  // handed to each card.
  const cards = realEngines
    .map((e) => buildEngineCard(e, gateOpen === false && e.key === 'scanDaemon', isInEngineConflict(e.key, engines)))
    .join('');

  return `<section class="engines-section">
  <h2 class="section-heading">${heading}</h2>
  <div class="engine-recommendation">${summary}</div>
  ${masterCard}
  ${cards}
</section>`;
}

/**
 * Render the master switch card — visually distinct from per-engine cards
 * (placed above them with a divider) since it gates all engines, not a peer.
 */
function buildMasterSwitchCard(engine: EngineStatus): string {
  const onLabel = escapeHtml(l10n('debug.toggle.on'));
  const offLabel = escapeHtml(l10n('debug.toggle.off'));
  const onClass = engine.enabled ? 'toggle-btn toggle-on active' : 'toggle-btn toggle-on';
  const offClass = engine.enabled ? 'toggle-btn toggle-off' : 'toggle-btn toggle-off active';
  const description = escapeHtml(l10n('debug.engine.description.master'));

  // Status pill uses 'active'/'stopped' — same keys the per-engine cards use.
  const statusLabel = escapeHtml(l10n('debug.engine.statusLabel'));
  const statusKey = engine.enabled ? 'active' : 'stopped';
  const statusClass = statusColorClass(statusKey);
  const statusText = escapeHtml(l10n(`debug.engine.statusValue.${statusKey}`));

  // rssNote doubles as the master card's override warning (no RSS applies).
  const note = engine.rssNote
    ? `
  <div class="engine-detail">${escapeHtml(engine.rssNote)}</div>`
    : '';

  return `<div class="engine-card master-switch-card" data-engine="master">
  <div class="engine-header">
    <span class="engine-name">${escapeHtml(engine.name)}</span>
    <span class="engine-controls">
      <button class="${onClass}" data-action="toggleOn">${onLabel}</button>
      <button class="${offClass}" data-action="toggleOff">${offLabel}</button>
    </span>
  </div>
  <div class="engine-description">${description}</div>
  <div class="engine-detail">
    <span class="engine-status"><span class="status-label">${statusLabel}</span> <span class="status-value ${statusClass}">${statusText}</span></span>
  </div>${note}
</div>`;
}

/**
 * Render a single engine status card.
 *
 * Layout per card:
 *   Name           [ON] [OFF]    PID: 12345
 *   Status: active
 *   Rules: 203 . RSS: 1.02 GB
 *
 * @param disabled When true, the engine is gated off by the master switch —
 *   toggles are dimmed and non-interactive so the user can't flip a moot switch.
 * @param conflict When true, a warning icon follows the engine name (see
 *   `isInEngineConflict`).
 */
function buildEngineCard(engine: EngineStatus, disabled = false, conflict = false): string {
  // Use the explicit key from EngineStatus — stable across locales,
  // unlike the display name which goes through l10n().
  const engineKey = engine.key;

  // "What does this engine do" subtitle — visible line, not hover-only.
  // Description keys use 'analyzerPlugin' (matching the debug.engine name
  // key "Live Analysis") rather than the terser 'analyzer' EngineStatus.key.
  const descriptionKey = engineKey === 'analyzer' ? 'analyzerPlugin' : engineKey;
  const description = escapeHtml(l10n(`debug.engine.description.${descriptionKey}`));

  const recommended = escapeHtml(l10n(`debug.engine.recommended.${descriptionKey}`));

  // Toggle button labels — ON is highlighted when enabled, OFF when disabled.
  // When the master switch is off, per-engine toggles are inert.
  const onLabel = escapeHtml(l10n('debug.toggle.on'));
  const offLabel = escapeHtml(l10n('debug.toggle.off'));
  const onClass = engine.enabled ? 'toggle-btn toggle-on active' : 'toggle-btn toggle-on';
  const offClass = engine.enabled ? 'toggle-btn toggle-off' : 'toggle-btn toggle-off active';
  const disabledAttr = disabled ? ' disabled' : '';
  const disabledTitle = disabled
    ? ` title="${escapeHtml(l10n('debug.engine.masterOffHint'))}"`
    : '';

  // PID display — omitted when the engine has no running process.
  const pidLabel = escapeHtml(l10n('debug.engine.pid'));
  const pidValue = engine.pid !== undefined
    ? `<span class="engine-pid">${pidLabel} ${engine.pid}</span>`
    : '';

  // Status pill — color class varies by lifecycle state.
  const statusLabel = escapeHtml(l10n('debug.engine.statusLabel'));
  const statusClass = statusColorClass(engine.status);
  const statusText = escapeHtml(l10n(`debug.engine.statusValue.${engine.status}`));

  const metricsLine = buildMetricsLine(engine);
  // Rendered next to the name so the warning is read as part of this engine.
  const conflictIcon = conflict ? buildConflictIcon() : '';

  return `<div class="engine-card${disabled ? ' engine-disabled' : ''}" data-engine="${escapeHtml(engineKey)}">
  <div class="engine-header">
    <span class="engine-name">${escapeHtml(engine.name)}</span>${conflictIcon}
    <span class="engine-controls"${disabledTitle}>
      <button class="${onClass}"${disabledAttr} data-action="toggleOn">${onLabel}</button>
      <button class="${offClass}"${disabledAttr} data-action="toggleOff">${offLabel}</button>
    </span>
    ${pidValue}
  </div>
  <div class="engine-description">${description}</div>
  <div class="engine-recommended">${recommended}</div>
  <div class="engine-detail">
    <span class="engine-status"><span class="status-label">${statusLabel}</span> <span class="status-value ${statusClass}">${statusText}</span></span>
  </div>
  ${metricsLine}
</div>`;
}

/**
 * Build the "Rules: N . RSS: X" metrics line for an engine card.
 * Omitted entirely when there are no metrics to show.
 */
function buildMetricsLine(engine: EngineStatus): string {
  const parts: string[] = [];

  // Rule count only applies to the analyzer engine — omitted for the scan
  // daemon and LSP server, which don't report a loaded-rule figure.
  if (engine.ruleCount !== undefined) {
    const rulesLabel = escapeHtml(l10n('debug.engine.rules'));
    parts.push(`${rulesLabel} ${engine.ruleCount}`);
  }

  // rssBytes and rssNote are mutually exclusive: an out-of-process engine
  // (scan daemon, LSP server) reports a real measured RSS, while an
  // in-process one (the analyzer plugin) can't be isolated from the host
  // extension's own memory, so it reports an explanatory note instead.
  if (engine.rssBytes !== undefined) {
    const rssLabel = escapeHtml(l10n('debug.engine.rss'));
    parts.push(`${rssLabel} ${escapeHtml(formatBytes(engine.rssBytes))}`);
  } else if (engine.rssNote) {
    const rssLabel = escapeHtml(l10n('debug.engine.rss'));
    parts.push(`${rssLabel} ${escapeHtml(engine.rssNote)}`);
  }

  // WP4: while a workspace scan is in flight (filesScanned < totalFiles),
  // show its live progress on the same metrics line — the whole reason for
  // reading the `saropa/scanProgress` notification instead of just logging
  // it. A finished/absent scan reports nothing here (no stale "100%" clutter
  // once the scan is done — the log section already recorded completion).
  if (engine.scanProgress && engine.scanProgress.filesScanned < engine.scanProgress.totalFiles) {
    const scanLabel = escapeHtml(l10n('debug.engine.scanProgress', {
      done: String(engine.scanProgress.filesScanned),
      total: String(engine.scanProgress.totalFiles),
    }));
    parts.push(scanLabel);
  }

  if (parts.length === 0) {
    return '';
  }

  return `<div class="engine-metrics">${parts.join(' <span class="metric-sep">·</span> ')}</div>`;
}

/**
 * Render the Kill All / Restart All action buttons plus a visible subtitle
 * for each — both buttons currently only affect the LSP Server (see
 * extension.ts `HealthPanel.onKillAll`/`onRestartAll`), so the subtitle
 * says that explicitly rather than letting the "All" in the label imply
 * more than the buttons actually do.
 */
export function buildActionsBar(): string {
  // Both buttons act on the LSP Server only; name it in the label.
  const target = { name: l10n('debug.engine.lspServer') };
  // l10n:passthrough — `target` is a params object ({ name }) held in a variable; the key checker cannot see through it.
  const killLabel = escapeHtml(l10n('debug.action.killAll', target)); // l10n:passthrough
  const restartLabel = escapeHtml(l10n('debug.action.restartAll', target)); // l10n:passthrough
  const killDescription = escapeHtml(l10n('debug.action.killAllDescription'));
  const restartDescription = escapeHtml(l10n('debug.action.restartAllDescription'));

  return `<div class="actions-bar">
  <div class="action-item">
    <button class="btn-danger" data-action="killAll" title="${killDescription}">${killLabel}</button>
    <div class="action-description">${killDescription}</div>
  </div>
  <div class="action-item">
    <button class="btn-secondary" data-action="restartAll" title="${restartDescription}">${restartLabel}</button>
    <div class="action-description">${restartDescription}</div>
  </div>
</div>`;
}

/**
 * Render the scrollable log section with timestamped entries.
 *
 * A native `<details>`/`<summary>` collapsed-by-default expander — no
 * script needed to toggle it, and it keeps the engine cards above the
 * fold instead of the log's scrollback dominating the panel.
 */
export function buildLogSection(logEntries: string[]): string {
  const heading = escapeHtml(l10n('debug.section.log'));

  if (logEntries.length === 0) {
    const emptyMsg = escapeHtml(l10n('debug.log.empty'));
    return `<details class="log-section">
  <summary class="section-heading">${heading}</summary>
  <div class="log-empty">${emptyMsg}</div>
</details>`;
  }

  // Newest at the bottom so the CSS-anchored scroll stays at the tail.
  const lines = logEntries
    .map((entry) => `<div class="log-line">${escapeHtml(entry)}</div>`)
    .join('');

  return `<details class="log-section">
  <summary class="section-heading">${heading}</summary>
  <div class="log-container">${lines}</div>
</details>`;
}

/**
 * Return a CSS class name that colors the status text according to
 * the engine's lifecycle state.
 */
function statusColorClass(status: string): string {
  switch (status.toLowerCase()) {
    case 'active':
    case 'running':
      return 'status-active';
    case 'starting':
    case 'scanning':
      return 'status-starting';
    case 'stopped':
    case 'error':
      return 'status-stopped';
    default:
      return 'status-default';
  }
}

// ────────────────────────────────────────────────────────────────
// Inline CSS — appended to healthPanel-styles.ts's stylesheet.
// ────────────────────────────────────────────────────────────────

/**
 * Styles for the engine cards, actions bar, and log section. Uses
 * `var(--vscode-*)` custom properties so colors adapt to the active
 * VS Code theme (light, dark, high-contrast).
 */
export function getEngineCardsStyles(): string {
  return `
/* ── Section headings ─────────────────────────────────────── */
.section-heading {
  font-size: 13px;
  font-weight: 600;
  text-transform: uppercase;
  letter-spacing: 0.05em;
  color: var(--vscode-foreground);
  padding: 10px 12px 6px;
  margin: 0;
  border-bottom: 1px solid var(--vscode-widget-border, #e5e7eb);
}

/* ── Engine cards ─────────────────────────────────────────── */
.engine-card {
  padding: 8px 12px;
  border-bottom: 1px solid var(--vscode-widget-border, #e5e7eb);
}
.engine-header {
  display: flex;
  align-items: center;
  gap: 6px;
  flex-wrap: wrap;
}
.engine-name {
  font-weight: 600;
  flex-shrink: 0;
}
/* Live Analysis + LSP conflict icon: theme warning color, never shrunk away
   at narrow widths. */
.engine-conflict {
  display: inline-flex;
  flex-shrink: 0;
  color: var(--vscode-editorWarning-foreground);
}
.engine-controls {
  display: inline-flex;
  gap: 2px;
  flex-shrink: 0;
}
.engine-pid {
  margin-left: auto;
  font-size: 12px;
  color: var(--vscode-descriptionForeground, #94a3b8);
  font-family: var(--vscode-editor-font-family, monospace);
}
.engine-description {
  margin-top: 2px;
  font-size: 12px;
  color: var(--vscode-descriptionForeground, #94a3b8);
}
.engine-recommended {
  margin-top: 2px;
  font-size: 12px;
  font-style: italic;
  color: var(--vscode-descriptionForeground, #94a3b8);
}
.engine-recommendation {
  padding: 6px 12px;
  font-size: 12px;
  color: var(--vscode-descriptionForeground, #94a3b8);
}
.engine-detail {
  margin-top: 4px;
  font-size: 12px;
}
.engine-metrics {
  margin-top: 2px;
  font-size: 12px;
  color: var(--vscode-descriptionForeground, #94a3b8);
}
.metric-sep {
  margin: 0 4px;
}

/* ── Master switch card — distinct from per-engine cards ──── */
.master-switch-card {
  border-bottom: 2px solid var(--vscode-widget-border, #e5e7eb);
}
.master-switch-card .engine-name {
  font-size: 14px;
}

/* ── Engine cards gated off by the master switch ─────────── */
.engine-disabled {
  opacity: 0.45;
  /* No pointer-events:none: the buttons carry the disabled attribute, and the
     hover tooltip (masterOffHint) must stay reachable to explain why. */
  cursor: not-allowed;
}

/* ── Status colors ────────────────────────────────────────── */
.status-label {
  color: var(--vscode-descriptionForeground, #94a3b8);
}
.status-active {
  color: var(--vscode-testing-iconPassed, #73c991);
}
.status-starting {
  color: var(--vscode-editorWarning-foreground, #cca700);
}
.status-stopped {
  color: var(--vscode-descriptionForeground, #94a3b8);
}
.status-default {
  color: var(--vscode-foreground);
}

/* ── Toggle buttons ───────────────────────────────────────── */
.toggle-btn {
  padding: 2px 8px;
  border: 1px solid var(--vscode-widget-border, #e5e7eb);
  border-radius: 3px;
  font-size: 11px;
  font-weight: 600;
  cursor: pointer;
  background: transparent;
  color: var(--vscode-foreground);
}
.toggle-btn:hover {
  opacity: 0.85;
}
.toggle-on.active {
  background: var(--vscode-testing-iconPassed, #73c991);
  color: #000;
  border-color: var(--vscode-testing-iconPassed, #73c991);
}
.toggle-off.active {
  background: var(--vscode-editorError-foreground, #f14c4c);
  color: #fff;
  border-color: var(--vscode-editorError-foreground, #f14c4c);
}

/* ── Actions bar ──────────────────────────────────────────── */
.actions-bar {
  display: flex;
  gap: 16px;
  padding: 10px 12px;
  border-bottom: 1px solid var(--vscode-widget-border, #e5e7eb);
}
.action-item {
  display: flex;
  flex-direction: column;
  gap: 4px;
  max-width: 220px;
}
.action-description {
  font-size: 11px;
  color: var(--vscode-descriptionForeground, #94a3b8);
  line-height: 1.35;
}
.btn-danger {
  padding: 4px 12px;
  border: none;
  border-radius: 4px;
  font-size: 12px;
  cursor: pointer;
  background: var(--vscode-editorError-foreground, #f14c4c);
  color: #fff;
}
.btn-danger:hover {
  opacity: 0.85;
}
.btn-secondary {
  padding: 4px 12px;
  border: 1px solid var(--vscode-widget-border, #e5e7eb);
  border-radius: 4px;
  font-size: 12px;
  cursor: pointer;
  background: var(--vscode-button-secondaryBackground, transparent);
  color: var(--vscode-foreground);
}
.btn-secondary:hover {
  background: var(--vscode-list-hoverBackground, rgba(90,93,110,.1));
}

/* ── Log section ──────────────────────────────────────────── */
/* .log-section is a <details> element — its .section-heading <summary>
   needs the pointer cursor a plain heading doesn't, and the default
   marker/list-item spacing suppressed so it still reads as a heading. */
.log-section > summary.section-heading {
  cursor: pointer;
  list-style: none;
  display: block;
}
.log-section > summary.section-heading::-webkit-details-marker {
  display: none;
}
.log-section > summary.section-heading::before {
  content: '▸';
  display: inline-block;
  margin-right: 6px;
  transition: transform 0.1s ease;
}
.log-section[open] > summary.section-heading::before {
  transform: rotate(90deg);
}
.log-container {
  max-height: 200px;
  overflow-y: auto;
  padding: 6px 12px;
  font-family: var(--vscode-editor-font-family, monospace);
  font-size: 12px;
}
.log-line {
  padding: 1px 0;
  white-space: pre-wrap;
  word-break: break-all;
  color: var(--vscode-foreground);
}
.log-line:nth-child(odd) {
  background: var(--vscode-list-hoverBackground, rgba(90,93,110,.04));
}
.log-empty {
  padding: 16px 12px;
  text-align: center;
  color: var(--vscode-descriptionForeground, #94a3b8);
  font-size: 12px;
}
`;
}
