/**
 * Command catalog entries: project setup, analysis, violations, rules, security posture, and reporting.
 *
 * Part of the command catalog registry, split out of commandCatalogRegistry.ts
 * so the large entry literal is not one 1300-line file. The registry composes
 * this array into `catalogEntries`. Each entry's `category` field (not its file
 * or array position) drives grouping in the catalog UI.
 */

import { CatalogEntry } from './commandCatalogTypes';

export const projectCatalogEntries: readonly CatalogEntry[] = [

  // ── Setup & Configuration ────────────────────────────────────────────────

  {
    command: 'saropaLints.enable',
    title: 'Set Up Project',
    description: 'Add saropa_lints to pubspec.yaml and create analysis_options.yaml.',
    category: 'Setup & Configuration',
    icon: 'package',
  },
  {
    command: 'saropaLints.disable',
    title: 'Disable Saropa Lints',
    description: 'Turn off both live analysis and scan on save for the current project.',
    category: 'Setup & Configuration',
    icon: 'circle-slash',
  },
  {
    command: 'saropaLints.toggleLints',
    title: 'Turn Saropa Lints On / Off',
    description: 'Flip the setting and the analyzer plugin together. From Partly off, turns both on.',
    category: 'Setup & Configuration',
    icon: 'power',
  },
  {
    command: 'saropaLints.showStatusBarMenu',
    title: 'Status Menu',
    description: 'Show the status bar menu: current status, problems, and shortcuts (the toggle, reports, About). Opened by clicking the status bar item.',
    category: 'Setup & Configuration',
    icon: 'list-selection',
  },
  {
    command: 'saropaLints.syncPluginVersion',
    title: 'Sync Plugin Version to pubspec.lock',
    description: 'Set the version line in analysis_options.yaml to the version pinned in pubspec.lock.',
    category: 'Setup & Configuration',
    icon: 'sync',
  },
  {
    command: 'saropaLints.reenablePlugin',
    title: 'Re-enable Live Analysis',
    description: 'Restore the plugins: block after Disable Saropa Lints and restart the analysis server.',
    category: 'Setup & Configuration',
    icon: 'debug-restart',
  },
  {
    command: 'saropaLints.initializeConfig',
    title: 'Initialize / Update Analysis Options',
    description: 'Create or refresh the analysis_options.yaml configuration file.',
    category: 'Setup & Configuration',
    icon: 'gear',
  },
  {
    command: 'saropaLints.enableRulePack',
    title: 'Enable Rule Pack',
    description: 'Enable a rule pack for a package in your pubspec, from a Suggestions item.',
    category: 'Setup & Configuration',
    icon: 'extensions',
    internal: true,
  },
  {
    command: 'saropaLints.openConfig',
    title: 'Open Analysis Options',
    description: 'Open the analysis_options.yaml file in the editor.',
    category: 'Setup & Configuration',
    icon: 'go-to-file',
  },
  {
    command: 'saropaLints.openPubspec',
    title: 'Open pubspec.yaml',
    description: 'Open the project root pubspec.yaml in the editor.',
    category: 'Setup & Configuration',
    icon: 'go-to-file',
  },
  {
    command: 'saropaLints.toggleRunAnalysisAfterConfigChange',
    title: 'Toggle Run Analysis After Config Change',
    description: 'Flip the saropaLints.runAnalysisAfterConfigChange setting in one click.',
    category: 'Setup & Configuration',
    icon: 'sync',
  },
  {
    command: 'saropaLints.toggleRunAnalysisAfterDependencyChange',
    title: 'Toggle Run Analysis After Dependency Change',
    description: 'Flip the saropaLints.runAnalysisAfterDependencyChange setting in one click. When on, pubspec.lock changes auto-trigger analysis after a 10-second debounce.',
    category: 'Setup & Configuration',
    icon: 'sync',
  },
  {
    command: 'saropaLints.toggleSeverityError',
    title: 'Toggle Error Diagnostics',
    description: 'Show or hide error-level diagnostics in the Problems panel and Findings tree.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.toggleSeverityWarning',
    title: 'Toggle Warning Diagnostics',
    description: 'Show or hide warning-level diagnostics in the Problems panel and Findings tree.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.toggleSeverityInfo',
    title: 'Toggle Info Diagnostics',
    description: 'Show or hide info-level diagnostics in the Problems panel and Findings tree.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.toggleSeverityHint',
    title: 'Toggle Hint Diagnostics',
    description: 'Show or hide hint-level diagnostics in the Problems panel and Findings tree.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.toggleTodosAndHacksScanner',
    title: 'Toggle TODO/HACK Workspace Scanner',
    description:
      'Enable or disable the saropa file-system TODO/HACK scanner (saropaLints.todosAndHacks.workspaceScanEnabled). When on, the Findings Dashboard and sidebar surface open TODO/HACK markers across the workspace.',
    category: 'Setup & Configuration',
    icon: 'list-tree',
  },
  {
    command: 'saropaLints.pickUiLanguage',
    title: 'Pick UI Language',
    description:
      'Choose the extension UI language from installed locale bundles or follow VS Code display language.',
    category: 'Setup & Configuration',
    icon: 'globe',
  },
  {
    command: 'saropaLints.openConfigDashboard',
    title: 'Open Lints Config',
    description: 'Open the Lints Config dashboard in an editor tab for tiers, packs, and config guidance.',
    category: 'Setup & Configuration',
    icon: 'dashboard',
  },
  {
    command: 'saropaLints.openViolationsWideReport',
    title: 'Open Findings Dashboard',
    description:
      'Open the Findings Dashboard in an editor tab (violations, TODOs, Drift Advisor snapshot).',
    category: 'Setup & Configuration',
    icon: 'warning',
  },
  {
    command: 'saropaLints.revealFindingsDashboard',
    title: 'Open Findings Dashboard (preserve filters)',
    description:
      'Same editor tab as Open Findings Dashboard; preserves current filters (does not clear first).',
    category: 'Setup & Configuration',
    icon: 'warning',
  },
  {
    command: 'saropaLints.openPackageVibrancy',
    title: 'Open Package Vibrancy',
    description:
      'Focus the Package Vibrancy activity-bar section and run a scan when no dependency results are loaded yet.',
    category: 'Setup & Configuration',
    icon: 'package',
  },
  {
    command: 'saropaLints.repairConfig',
    title: 'Repair Analysis Options',
    description: 'Detect and fix problems in the analysis_options.yaml file.',
    category: 'Setup & Configuration',
    icon: 'tools',
  },
  {
    command: 'saropaLints.setTier',
    title: 'Set Tier',
    description: 'Choose which rule tier to enforce (Essential through Pedantic).',
    category: 'Setup & Configuration',
    icon: 'layers',
  },
  {
    command: 'saropaLints.emitCompositePluginScaffold',
    title: 'Composite Analyzer Plugin (scaffold)',
    description:
      'Generate a minimal meta-plugin package (Saropa + your rules hook) under a workspace-relative folder.',
    category: 'Setup & Configuration',
    icon: 'new-folder',
  },
  {
    command: 'saropaLints.createSaropaInstructions',
    title: 'Create AI Agent Instructions',
    description: 'Generate a Saropa Lints instruction file for AI coding assistants.',
    category: 'Setup & Configuration',
    icon: 'book',
  },
  {
    // Baseline: snapshot existing violations so only new ones are reported.
    command: 'saropaLints.createBaseline',
    title: 'Create Baseline',
    description: 'Snapshot existing violations so only new ones appear in diagnostics.',
    category: 'Setup & Configuration',
    icon: 'bookmark',
  },
  {
    // Migrate deprecated config keys to current names.
    command: 'saropaLints.migrateConfig',
    title: 'Migrate Config Keys',
    description: 'Rename deprecated analysis_options keys to their current equivalents (fixes unsupported_option warnings).',
    category: 'Setup & Configuration',
    icon: 'replace-all',
  },
  {
    // Rewrite renamed rule names in ignore comments, analysis options and baselines.
    command: 'saropaLints.migrateRuleNames',
    title: 'Migrate Renamed Rules',
    description: 'Update renamed rule names in ignore comments, analysis_options files and baselines, with a diff preview.',
    category: 'Setup & Configuration',
    icon: 'replace-all',
  },
  {
    // Pick which analysis lane to run in (light or full).
    command: 'saropaLints.setLane',
    title: 'Set Analysis Lane',
    description: 'Choose which analysis lane (light or full) to use for the current workspace.',
    category: 'Setup & Configuration',
    icon: 'layers',
  },

  // ── Analysis ─────────────────────────────────────────────────────────────

  {
    command: 'saropaLints.runAnalysis',
    title: 'Run Analysis',
    description: 'Analyze the current project and refresh all violation data.',
    category: 'Analysis',
    icon: 'play',
  },
  {
    command: 'saropaLints.scanOnSave.runBaselineScan',
    title: 'Scan Whole Project for Issues',
    description: 'Run a cancelable whole-project scan to populate the Problems panel for files not yet saved this session — a one-off pass separate from save-triggered scanning.',
    category: 'Analysis',
    icon: 'search',
  },
  {
    command: 'saropaLints.scanWithLatestEngine',
    title: 'Scan with Latest Engine (Older Dart Projects)',
    description: 'For projects pinned to Dart below 3.11: run the newest Saropa Lints engine under a newer Dart SDK and show the results in the Problems panel. The project pubspec and SDK pin are not changed.',
    category: 'Analysis',
    icon: 'rocket',
  },
  {
    command: 'saropaLints.scan.configurePerformance',
    title: 'Scan Performance and Memory Settings',
    description: 'See how much of this computer scans may use, what each profile (gentle, balanced, fast) would do here, and pick one — scans always slow themselves down if memory runs low.',
    category: 'Analysis',
    icon: 'dashboard',
  },
  {
    command: 'saropaLints.crossFile.unusedFiles',
    title: 'Cross-File — Find Unused Files',
    description: 'Run project-wide analysis to find Dart files that are not imported by any other file.',
    category: 'Analysis',
    icon: 'search-remove',
  },
  {
    command: 'saropaLints.crossFile.circularDeps',
    title: 'Cross-File — Detect Circular Dependencies',
    description: 'Run project-wide analysis to detect circular import chains across files.',
    category: 'Analysis',
    icon: 'references',
  },
  {
    command: 'saropaLints.crossFile.importStats',
    title: 'Cross-File — Show Import Statistics',
    description: 'Show cross-file import graph totals like file count and import edges.',
    category: 'Analysis',
    icon: 'graph',
  },
  {
    command: 'saropaLints.crossFile.featureDeps',
    title: 'Cross-File — Show Feature Dependencies',
    description: 'Show feature-to-feature import relationships for projects using lib/features.',
    category: 'Analysis',
    icon: 'organization',
  },
  {
    command: 'saropaLints.crossFile.unusedSymbols',
    title: 'Cross-File — Find Unused Symbols',
    description: 'Report likely unused top-level symbols across project files.',
    category: 'Analysis',
    icon: 'symbol-method',
  },
  {
    command: 'saropaLints.crossFile.deadImports',
    title: 'Cross-File — Find Dead Imports',
    description: 'Report likely dead relative imports where no imported symbols are used.',
    category: 'Analysis',
    icon: 'symbol-namespace',
  },
  {
    command: 'saropaLints.crossFile.unusedL10n',
    title: 'Cross-File — Find Unused l10n Keys',
    description: 'Compare ARB keys to identifier usage in lib/ and test/ (heuristic; may miss dynamic keys).',
    category: 'Analysis',
    icon: 'symbol-string',
  },
  {
    command: 'saropaLints.crossFile.duplicates',
    title: 'Cross-File — Find Duplicate Line Blocks',
    description: 'Find repeated normalized multi-line blocks across Dart files (line-based, not AST).',
    category: 'Analysis',
    icon: 'copy',
  },
  {
    command: 'saropaLints.crossFile.snapshot',
    title: 'Cross-File — Write Project Snapshot (JSON)',
    description: 'Run full cross-file analysis and write cross_file_snapshot.json for ProjectContext consumers.',
    category: 'Analysis',
    icon: 'database',
  },
  {
    command: 'saropaLints.crossFile.graph',
    title: 'Cross-File — Export Import Graph (DOT)',
    description: 'Export the cross-file import graph as a Graphviz DOT file.',
    category: 'Analysis',
    icon: 'type-hierarchy',
  },
  {
    command: 'saropaLints.crossFile.report',
    title: 'Cross-File — Generate HTML Report',
    description: 'Generate an HTML cross-file analysis report under reports/.saropa_lints/cross_file.',
    category: 'Analysis',
    icon: 'output',
  },
  {
    command: 'saropaLints.verifyPlugin',
    title: 'Verify Plugin Is Running',
    description: 'Run the liveness check to confirm the analyzer plugin is connected and producing diagnostics.',
    category: 'Analysis',
    icon: 'pulse',
  },
  {
    command: 'saropaLints.refresh',
    title: 'Refresh',
    description: 'Re-read cached analysis results and update all tree views.',
    category: 'Analysis',
    icon: 'refresh',
  },
  {
    command: 'saropaLints.toggleInlineAnnotations',
    title: 'Toggle Inline Annotations',
    description: 'Show or hide inline violation annotations in the editor.',
    category: 'Analysis',
    icon: 'comment',
  },
  {
    command: 'saropaLints.showOutput',
    title: 'Show Output',
    description: 'Open the Saropa Lints output channel to see diagnostic logs.',
    category: 'Analysis',
    icon: 'output',
  },
  {
    command: 'saropaLints.showRelatedRuleTelemetry',
    title: 'Show Related Rule Telemetry',
    description:
      'Open a UI panel showing related-rule interaction counters and recent event metadata.',
    category: 'Analysis',
    icon: 'graph',
  },
  {
    command: 'saropaLints.resetRelatedRuleTelemetry',
    title: 'Reset Related Rule Telemetry',
    description: 'Clear related-rule interaction counters.',
    category: 'Analysis',
    icon: 'clear-all',
  },
  {
    command: 'saropaLints.copyLatestReport',
    title: 'Copy Latest Report',
    description:
      'Copy the most recent analysis report (reports/<date>/*_saropa_lint_report.log) to the clipboard.',
    category: 'Analysis',
    icon: 'clippy',
  },
  {
    command: 'saropaLints.openLatestReport',
    title: 'Open Latest Report',
    description:
      'Open the most recent analysis report (reports/<date>/*_saropa_lint_report.log) in an editor tab.',
    category: 'Analysis',
    icon: 'file-text',
  },
  {
    // Folder-scoped audit from the explorer context menu.
    command: 'saropaLints.auditFolder',
    title: 'Audit Folder',
    description: 'Run analysis scoped to a selected folder.',
    category: 'Analysis',
    icon: 'shield',
  },
  {
    // Find ignore comments whose target rule no longer fires.
    command: 'saropaLints.findStaleIgnores',
    title: 'Find Stale Ignore Comments',
    description: 'Locate // ignore: comments whose target rule no longer fires on that line.',
    category: 'Analysis',
    icon: 'search-remove',
  },
  {
    // Auto-remove stale ignore comments found by findStaleIgnores.
    command: 'saropaLints.fixStaleIgnores',
    title: 'Fix Stale Ignore Comments',
    description: 'Remove // ignore: comments that no longer suppress an active diagnostic.',
    category: 'Analysis',
    icon: 'trash',
  },
  {
    // Accepted-findings list (saropa_accepted.yaml): stale/invalid entry
    // report. Entries are added from the lightbulb on a finding
    // (saropaLints.acceptFindingInFile, registered in code only because it
    // needs the finding's file and rule as arguments).
    command: 'saropaLints.checkAcceptedFindings',
    title: 'Check Accepted Findings',
    description: 'Report saropa_accepted.yaml entries that are stale or invalid, as Problems on the list file.',
    category: 'Analysis',
    icon: 'checklist',
  },
  {
    // Config audit (dart run saropa_lints:config_audit): editor and ARB files
    // the Dart analyzer never reads. Also on the Actions sidebar and the
    // editor title bar of the audited files.
    command: 'saropaLints.runConfigAudit',
    title: 'Check Config Files',
    description: 'Audit .vscode/settings.json, .vscode/launch.json and ARB files; findings go to the Problems panel with safe quick fixes.',
    category: 'Analysis',
    icon: 'json',
  },
  {
    // Same audit for every Dart project of a multi-root workspace, one after
    // another through the same run queue, ending in one summary. Also on the
    // Actions sidebar when the workspace holds 2+ projects, and on the banner
    // view's title bar when the first folder holds none (enabled by the
    // all-folders `saropaLints.configAudit.hasProject` key, not the first-folder one).
    command: 'saropaLints.runConfigAuditAllFolders',
    title: 'Re-check Config Files in All Folders',
    description: 'Run the config audit for every Dart project in the workspace, with one save prompt, cancellable progress and one summary of findings per folder.',
    category: 'Analysis',
    icon: 'json',
  },
  {
    // Read-only CLI report for the active Dart file; menus pass the clicked file.
    command: 'saropaLints.explainBaseline',
    title: 'Explain Baseline for This File',
    description: 'Show which baseline settings hide findings in the active Dart file, in the Output channel.',
    category: 'Analysis',
    icon: 'question',
  },
  {
    // Analysis Optimizer dashboard — tuning and performance.
    command: 'saropaLints.openAnalysisOptimizer',
    title: 'Analysis Optimizer',
    description: 'Open the Analysis Optimizer panel showing rule timings and tuning recommendations.',
    category: 'Analysis',
    icon: 'zap',
  },
  {
    // Opens the same Health Panel as toggleDebugPanel.
    command: 'saropaLints.showProcessHealth',
    title: 'Process Health',
    description: 'Open the Health Panel showing engine status and background process diagnostics.',
    category: 'Analysis',
    icon: 'pulse',
  },
  {
    command: 'saropaLints.configureCompatibility',
    title: 'Configure Version Compatibility',
    description: 'Check which saropa_lints version suits this project and preview or apply the pubspec.yaml and analysis_options.yaml changes.',
    category: 'Analysis',
    icon: 'versions',
  },
  {
    command: 'saropaLints.showMachineDashboard',
    title: 'Machine Health',
    description: 'Open the machine health dashboard showing RAM, CPU, and heavy background processes.',
    category: 'Analysis',
    icon: 'dashboard',
  },
  {
    command: 'saropaLints.showWorkspaceReadiness',
    title: 'Workspace Readiness',
    description: 'Check whether this workspace is ready for analysis and list anything that needs attention.',
    category: 'Analysis',
    icon: 'checklist',
  },
  {
    command: 'saropaLints.setAnalysisServerHeapCap',
    title: 'Set Analysis Server Heap Cap',
    description: 'Set a memory cap for the Dart analysis server, sized to the available RAM.',
    category: 'Setup & Configuration',
    icon: 'gear',
  },
  {
    command: 'saropaLints.unloadOllamaModel',
    title: 'Unload Ollama Model',
    description: 'Unload the loaded Ollama model to free RAM held by the local model host.',
    category: 'Analysis',
    icon: 'circle-slash',
  },
  {
    // Startup preflight for model-host processes (llama-server/ollama) that
    // outlived the session that spawned them — see orphanPreflight.ts.
    command: 'saropaLints.checkOrphanedProcesses',
    title: 'Check for Orphaned Processes',
    description: 'Find model host processes left behind by earlier sessions and offer to reclaim their memory.',
    category: 'Analysis',
    icon: 'circuit-board',
  },
  {
    // Kill orphaned Flutter/Dart and scan daemon processes.
    command: 'saropaLints.killOrphanedDaemons',
    title: 'Kill Orphaned Flutter Daemons',
    description: 'Terminate orphaned Flutter, Dart, and scan daemon processes that outlived their session.',
    category: 'Analysis',
    icon: 'debug-disconnect',
  },
  {
    // Opens the Health Panel (engines + processes debug view).
    command: 'saropaLints.toggleDebugPanel',
    title: 'Show Health Panel',
    description: 'Open the Health Panel showing engine and process diagnostics.',
    category: 'Views & Navigation',
    icon: 'bug',
  },
  {
    // LSP server lifecycle: start.
    command: 'saropaLints.lspServer.start',
    title: 'Start LSP Server',
    description: 'Start the Saropa Lints LSP server for enhanced analysis features.',
    category: 'Analysis',
    icon: 'debug-start',
  },
  {
    // LSP server lifecycle: stop.
    command: 'saropaLints.lspServer.stop',
    title: 'Stop LSP Server',
    description: 'Stop the running Saropa Lints LSP server.',
    category: 'Analysis',
    icon: 'debug-stop',
  },
  {
    // LSP server lifecycle: restart.
    command: 'saropaLints.lspServer.restart',
    title: 'Restart LSP Server',
    description: 'Restart the Saropa Lints LSP server.',
    category: 'Analysis',
    icon: 'debug-restart',
  },

  // ── Violations & Filtering ───────────────────────────────────────────────

  {
    command: 'saropaLints.focusView',
    title: 'Focus Saropa Lints Sidebar',
    description: 'Reveal the unified Saropa Lints view in the activity bar (editor dashboards, actions, status, settings, triage, help).',
    category: 'Violations & Filtering',
    icon: 'list-tree',
  },
  {
    command: 'saropaLints.focusIssues',
    title: 'Show All Violations',
    description: 'Display every violation found in the project.',
    category: 'Violations & Filtering',
    icon: 'checklist',
  },
  {
    command: 'saropaLints.focusIssuesForFile',
    title: 'Show Violations for File',
    description: 'Filter the violations view to a specific file.',
    category: 'Violations & Filtering',
    icon: 'file',
  },
  {
    command: 'saropaLints.openFileAndFocusIssues',
    title: 'Open File and Show Violations',
    description: 'Open a file in the editor and filter the violations view to it.',
    category: 'Violations & Filtering',
    icon: 'go-to-file',
    internal: true,
  },
  {
    // Navigate to a specific finding from a tree-view click.
    command: 'saropaLints.openFinding',
    title: 'Open Finding',
    description: 'Navigate to a specific violation in the editor from a tree or dashboard click.',
    category: 'Violations & Filtering',
    icon: 'go-to-file',
    internal: true,
  },
  {
    command: 'saropaLints.fileRisk.showViolations',
    title: 'Show Violations for File (File Risk)',
    description: 'Filter the violations view to the selected file risk entry.',
    category: 'Violations & Filtering',
    icon: 'filter',
    internal: true,
  },
  {
    command: 'saropaLints.fileRisk.hideFile',
    title: 'Hide File (File Risk)',
    description: 'Suppress a file from the violations and file risk views.',
    category: 'Violations & Filtering',
    icon: 'eye-closed',
    internal: true,
  },
  {
    command: 'saropaLints.fileRisk.copyPath',
    title: 'Copy Path (File Risk)',
    description: 'Copy the relative file path from a file risk entry.',
    category: 'Violations & Filtering',
    icon: 'clippy',
    internal: true,
  },
  {
    command: 'saropaLints.focusIssuesForActiveFile',
    title: 'Show in Saropa Lints',
    description: 'Show violations for the currently open file in the sidebar.',
    category: 'Violations & Filtering',
    icon: 'file-code',
  },
  {
    command: 'saropaLints.focusIssuesWithImpactFilter',
    title: 'Show Violations by Impact',
    description: 'Filter violations by their impact level.',
    category: 'Violations & Filtering',
    icon: 'flame',
  },
  {
    command: 'saropaLints.focusIssuesWithSeverityFilter',
    title: 'Show Violations by Severity',
    description: 'Filter violations by severity (info, warning, error).',
    category: 'Violations & Filtering',
    icon: 'warning',
  },
  {
    command: 'saropaLints.focusIssuesForRules',
    title: 'Show Violations for Rules',
    description: 'Filter violations to show only specific lint rules.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.focusIssuesByRuleMetadata',
    title: 'Show Violations by Rule Metadata',
    description: 'Filter violations using a rule metadata query (type, tag, status, or CWE).',
    category: 'Violations & Filtering',
    icon: 'filter',
    internal: true,
  },
  {
    command: 'saropaLints.focusIssuesForOwasp',
    title: 'Focus Violations for OWASP Category',
    description: 'Filter violations by a specific OWASP security category.',
    category: 'Violations & Filtering',
    icon: 'shield',
    internal: true,
  },
  {
    command: 'saropaLints.setIssuesFilter',
    title: 'Filter by Text',
    description: 'Type a text query to filter the violations list.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.setIssuesFilterByType',
    title: 'Filter by Type',
    description: 'Filter violations by their diagnostic type.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.setIssuesFilterByRule',
    title: 'Filter by Rule',
    description: 'Pick a specific rule name to filter violations.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.setIssuesFilterByMetadata',
    title: 'Filter by Rule Metadata',
    description: 'Filter violations by rule type, tags, status, and CWE metadata.',
    category: 'Violations & Filtering',
    icon: 'filter',
  },
  {
    command: 'saropaLints.reviewHotspotState',
    title: 'Review Security Hotspot State',
    description: 'Set review workflow state for security hotspots (open/safe/fixed).',
    category: 'Violations & Filtering',
    icon: 'shield',
  },
  {
    command: 'saropaLints.clearIssuesFilters',
    title: 'Clear Filters',
    description: 'Remove all active violation filters.',
    category: 'Violations & Filtering',
    icon: 'clear-all',
  },
  {
    command: 'saropaLints.setGroupBy',
    title: 'Group By',
    description: 'Change how violations are grouped (by file, rule, severity, etc.).',
    category: 'Violations & Filtering',
    icon: 'list-tree',
  },
  {
    command: 'saropaLints.focusFile',
    title: 'Show Only This File',
    description: 'Temporarily restrict the violations view to a single file.',
    category: 'Violations & Filtering',
    icon: 'pinned',
    internal: true,
  },
  {
    command: 'saropaLints.clearFocusFile',
    title: 'Show All Files',
    description: 'Remove the single-file filter and show all violations again.',
    category: 'Violations & Filtering',
    icon: 'close-all',
  },
  {
    command: 'saropaLints.hideFolder',
    title: 'Hide Folder from View',
    description: 'Suppress violations from a specific folder.',
    category: 'Violations & Filtering',
    icon: 'folder',
    internal: true,
  },
  {
    command: 'saropaLints.hideFile',
    title: 'Hide File from View',
    description: 'Suppress violations from a specific file.',
    category: 'Violations & Filtering',
    icon: 'file',
    internal: true,
  },
  {
    command: 'saropaLints.hideRule',
    title: 'Hide Rule from View',
    description: 'Suppress a specific lint rule from the violations view.',
    category: 'Violations & Filtering',
    icon: 'eye-closed',
    internal: true,
  },
  {
    command: 'saropaLints.hideRuleInFile',
    title: 'Hide Rule in This File',
    description: 'Suppress a rule only in a specific file.',
    category: 'Violations & Filtering',
    icon: 'eye-closed',
    internal: true,
  },
  {
    command: 'saropaLints.hideSeverity',
    title: 'Hide This Severity',
    description: 'Suppress all violations of a given severity level.',
    category: 'Violations & Filtering',
    icon: 'eye-closed',
    internal: true,
  },
  {
    command: 'saropaLints.hideImpact',
    title: 'Hide This Impact',
    description: 'Suppress all violations of a given impact level.',
    category: 'Violations & Filtering',
    icon: 'eye-closed',
    internal: true,
  },
  {
    command: 'saropaLints.clearSuppressions',
    title: 'Clear Suppressions',
    description: 'Remove all view-level suppressions and show everything again.',
    category: 'Violations & Filtering',
    icon: 'eye',
  },
  {
    command: 'saropaLints.copyPath',
    title: 'Copy Path',
    description: 'Copy the file path of a violation to the clipboard.',
    category: 'Violations & Filtering',
    icon: 'clippy',
    internal: true,
  },
  {
    command: 'saropaLints.copyMessage',
    title: 'Copy Message',
    description: 'Copy a violation message to the clipboard.',
    category: 'Violations & Filtering',
    icon: 'clippy',
    internal: true,
  },

  // ── Rules & Fixes ────────────────────────────────────────────────────────

  {
    command: 'saropaLints.explainRule',
    title: 'Explain Rule',
    description: 'Open a detailed explanation panel for a lint rule.',
    category: 'Rules & Fixes',
    icon: 'book',
  },
  {
    command: 'saropaLints.explainRuleFromSuggestion',
    title: 'Explain Rule (Suggestion)',
    description: 'Open rule details from a related-rule suggestion action.',
    category: 'Rules & Fixes',
    icon: 'book',
    internal: true,
  },
  {
    command: 'saropaLints.applyFix',
    title: 'Apply Fix',
    description: 'Apply the suggested quick fix for a violation.',
    category: 'Rules & Fixes',
    icon: 'wrench',
    internal: true,
  },
  {
    command: 'saropaLints.fixAllInFile',
    title: 'Fix All in This File',
    description: 'Apply all available quick fixes for violations in a file.',
    category: 'Rules & Fixes',
    icon: 'wand',
    internal: true,
  },
  {
    command: 'saropaLints.disableRules',
    title: 'Disable Rule(s)',
    description: 'Turn off one or more lint rules in the project configuration.',
    category: 'Rules & Fixes',
    icon: 'circle-slash',
  },
  {
    command: 'saropaLints.enableRules',
    title: 'Enable Rule(s)',
    description: 'Turn on one or more lint rules in the project configuration.',
    category: 'Rules & Fixes',
    icon: 'check',
  },
  {
    // Single-rule enable from a tree-view context action.
    command: 'saropaLints.enableRule',
    title: 'Enable Rule',
    description: 'Enable a single lint rule from a tree-view or context action.',
    category: 'Rules & Fixes',
    icon: 'check',
    internal: true,
  },

  // ── Security Posture ─────────────────────────────────────────────────────

  {
    command: 'saropaLints.exportOwaspReport',
    title: 'Export OWASP Compliance Report',
    description: 'Generate and save an OWASP compliance report for the project.',
    category: 'Security Posture',
    icon: 'shield',
  },

  // ── Reporting & Export ───────────────────────────────────────────────────

  {
    command: 'saropaLints.issues.copyAsJson',
    title: 'Copy Violations as JSON',
    description: 'Copy the full violations tree data to the clipboard as JSON.',
    category: 'Reporting & Export',
    icon: 'clippy',
  },
  {
    command: 'saropaLints.summary.copyAsJson',
    title: 'Copy Summary as JSON',
    description: 'Copy the summary tree data to the clipboard as JSON.',
    category: 'Reporting & Export',
    icon: 'clippy',
  },
  {
    command: 'saropaLints.securityPosture.copyAsJson',
    title: 'Copy Security Posture as JSON',
    description: 'Copy the security posture tree data to the clipboard as JSON.',
    category: 'Reporting & Export',
    icon: 'clippy',
  },
  {
    command: 'saropaLints.fileRisk.copyAsJson',
    title: 'Copy File Risk as JSON',
    description: 'Copy the file risk tree data to the clipboard as JSON.',
    category: 'Reporting & Export',
    icon: 'clippy',
  },
];
