# Lint clutter: unused code and style nitpicks in the extension

**Status: Open**

Severity: Low (cleanup)

Lint output as reported by the tool. None of these is a confirmed defect.

Lint command:

```bash
cd D:/src/saropa_lints/extension
npm run lint
```

Paths are relative to the repo root.

## 1. Unused variables and imports (55)

Remove them in code. Greying them out in the editor is not enough.

- [ ] `extension/src/analysisOptimizer/scanner.ts:306` `rootUri`
- [ ] `extension/src/compat/compatController.ts:15` `sameRecommendation`
- [ ] `extension/src/config/migrateConfig.ts:16` `parseLaneFromPluginBlock`
- [ ] `extension/src/extension.ts:71` `affectsSeveritySettings`
- [ ] `extension/src/extension.ts:152` `readDisabledRules`
- [ ] `extension/src/extension.ts:202` `ReadinessLevel`
- [ ] `extension/src/i18n/l10nDiagnostics.ts:18` `OpaqueParams`
- [ ] `extension/src/rulePacks/customConfigYaml.ts:258` `key`
- [ ] `extension/src/rulePacks/rulePacksWebviewProvider.ts:74` `CUSTOM_YAML_TOP_LEVEL_KEYS`
- [ ] `extension/src/rulePacks/rulePacksWebviewProvider.ts:80` `BaselineDiff`
- [ ] `extension/src/rulePacks/rulePacksWebviewProvider.ts:159` `TierName`
- [ ] `extension/src/scanOnSave/scanDaemonClient.ts:268` `exitCode`
- [ ] `extension/src/setup.ts:1645` `context`
- [ ] `extension/src/setup.ts:1754` `options`
- [ ] `extension/src/test/audit/deferredPayload.test.ts:23` `messageMock`
- [ ] `extension/src/test/extensionChecks/docPlacementCheck.test.ts:12` `globToRegExp`
- [ ] `extension/src/test/pubspec-code-actions.test.ts:9` `MockDiagnosticCollection`
- [ ] `extension/src/test/pubspec-code-actions.test.ts:10` `Diagnostic`
- [ ] `extension/src/test/vibrancy/scoring/version-increment.test.ts:5` `IncrementFilter`
- [ ] `extension/src/test/vibrancy/scoring/version-increment.test.ts:5` `VersionIncrement`
- [ ] `extension/src/test/vibrancy/services/bulk-updater.test.ts:3` `messageMock`
- [ ] `extension/src/test/vibrancy/services/bulk-updater.test.ts:3` `setTestConfig`
- [ ] `extension/src/test/vibrancy/services/bulk-updater.test.ts:4` `UpdateEntry`
- [ ] `extension/src/test/vibrancy/services/bulk-updater.test.ts:188` `skipped`
- [ ] `extension/src/test/vibrancy/services/ci-generator.test.ts:7` `CiPlatform`
- [ ] `extension/src/vibrancy/extension-activation.ts:30` `DependencySection`
- [ ] `extension/src/vibrancy/extension-activation.ts:30` `VibrancyCategory`
- [ ] `extension/src/vibrancy/extension-activation.ts:79` `buildReverseDeps`
- [ ] `extension/src/vibrancy/extension-activation.ts:137` `ProblemSeverity`
- [ ] `extension/src/vibrancy/extension-activation.ts:137` `ProblemType`
- [ ] `extension/src/vibrancy/providers/tree-item-classes.ts:60` `problemCount`
- [ ] `extension/src/vibrancy/services/sdk-toolchain.ts:22` `parsePubspecYaml`
- [ ] `extension/src/vibrancy/views/package-detail-html.ts:17` `classifyLicense`
- [ ] `extension/src/vibrancy/views/package-detail-html.ts:17` `licenseEmoji`
- [ ] `extension/src/vibrancy/views/package-detail-html.ts:18` `severityLabel`
- [ ] `extension/src/vibrancy/views/package-detail-html.ts:18` `worstSeverity`
- [ ] `extension/src/vibrancy/views/report-html.ts:67` `VibrancySettingGroup`
- [ ] `extension/src/views/issuesTree.ts:8` `fs`
- [ ] `extension/src/views/issuesTree.ts:22` `computeHealthScore`
- [ ] `extension/src/views/issuesTree.ts:22` `estimateScoreWithoutViolation`
- [ ] `extension/src/views/issuesTree.ts:23` `flushReport`
- [ ] `extension/src/views/issuesTree.ts:23` `logReport`
- [ ] `extension/src/views/issuesTree.ts:23` `logSection`
- [ ] `extension/src/views/issuesTree.ts:41` `l10n`
- [ ] `extension/src/views/issuesTree.ts:52` `FolderItem`
- [ ] `extension/src/views/issuesTree.ts:54` `ViolationItem`
- [ ] `extension/src/views/issuesTree.ts:55` `OverflowItem`
- [ ] `extension/src/views/issuesTree.ts:56` `PlaceholderItem`
- [ ] `extension/src/views/issuesTree.ts:751` `element`
- [ ] `extension/src/views/projectVibrancyReportView.ts:416` `hslForScore`
- [ ] `extension/src/views/relatedRuleTelemetryView.ts:72` `lastEventAt`
- [ ] `extension/src/views/ruleExplainView.ts:167` `rule`
- [ ] `extension/src/views/sectionedSidebar.ts:258` `loadFilteredViolations`
- [ ] `extension/src/views/sectionedSidebar.ts:1269` `workspaceState`
- [ ] `extension/src/views/suggestionsTree.ts:9` `ViolationsData`

## 2. Style nitpicks (76)

### no-useless-escape (18)

- [ ] `extension/src/baselineExplainCommand.ts:72`
- [ ] `extension/src/rulePacks/configDashboardScript.ts:1251`
- [ ] `extension/src/vibrancy/services/ci-generator.ts:108` (x3)
- [ ] `extension/src/vibrancy/services/ci-generator.ts:114` (x2)
- [ ] `extension/src/vibrancy/services/ci-generator.ts:116`
- [ ] `extension/src/vibrancy/services/ci-generator.ts:121`
- [ ] `extension/src/vibrancy/services/ci-generator.ts:130`
- [ ] `extension/src/vibrancy/services/ci-generator.ts:133`
- [ ] `extension/src/vibrancy/services/ci-generator.ts:143` (x3)
- [ ] `extension/src/vibrancy/services/pub-guard-record.ts:234`
- [ ] `extension/src/vibrancy/services/sdk-toolchain.ts:106`
- [ ] `extension/src/views/violations-dashboard-script.ts:678` (x2)

### no-control-regex (2)

- [ ] `extension/src/baselineExplainCommand.ts:65`
- [ ] `extension/src/systemHealth/watcherExcludeHelpers.ts:28`

### no-useless-spread (9)

- [ ] `extension/src/bulkFix/bulkFixForeignTracker.ts:40`
- [ ] `extension/src/bulkFix/bulkFixPreviewGuard.ts:86`
- [ ] `extension/src/configAudit/configAuditBatchCore.ts:115`
- [ ] `extension/src/configAudit/configAuditScheduler.ts:84`
- [ ] `extension/src/configAudit/configAuditScheduler.ts:93`
- [ ] `extension/src/i18n/l10nDeadKeys.ts:77`
- [ ] `extension/src/test/systemHealth/statusBarSeverity.test.ts:376`
- [ ] `extension/src/test/systemHealth/statusBarSeverity.test.ts:406`
- [ ] `extension/src/test/views/overviewTreeFlat.test.ts:168`

### no-redundant-type-constituents (22)

- [ ] `extension/src/vibrancy/package-api/contract-types.ts:47` (x3)
- [ ] `extension/src/vibrancy/package-api/contract-types.ts:162` (x5)
- [ ] `extension/src/vibrancy/package-api/contract-types.ts:164` (x3)
- [ ] `extension/src/vibrancy/package-api/contract-types.ts:172`
- [ ] `extension/src/vibrancy/package-api/contract-types.ts:186`
- [ ] `extension/src/vibrancy/package-api/contract-types.ts:187` (x3)
- [ ] `extension/src/vibrancy/package-api/contract-types.ts:201` (x2)
- [ ] `extension/src/vibrancy/package-api/scanner-api-consumer.ts:44` (x2)
- [ ] `extension/src/vibrancy/services/startup-gate.ts:75`
- [ ] `extension/src/vibrancy/views/known-issues-script.ts:27`

### restrict-template-expressions (12)

- [ ] `extension/src/test/audit/killAuditProcessTree.test.ts:54`
- [ ] `extension/src/test/suiteCrashToRule.test.ts:96`
- [ ] `extension/src/test/vibrancy/providers/tree-data-provider.test.ts:248`
- [ ] `extension/src/test/vibrancy/providers/tree-data-provider.test.ts:301`
- [ ] `extension/src/test/vibrancy/providers/tree-data-provider.test.ts:308`
- [ ] `extension/src/test/vibrancy/providers/tree-data-provider.test.ts:314`
- [ ] `extension/src/test/vibrancy/providers/tree-data-provider.test.ts:324`
- [ ] `extension/src/test/vibrancy/providers/tree-data-provider.test.ts:334`
- [ ] `extension/src/vibrancy/services/github-advisory-api.ts:147`
- [ ] `extension/src/vibrancy/services/osv-api.ts:161`
- [ ] `extension/src/vibrancy/services/override-runner.ts:54`
- [ ] `extension/src/views/commandCatalogWebviewHtml.ts:110`

### unbound-method (8)

- [ ] `extension/src/extensionChecks/docPlacementCheck.ts:50`
- [ ] `extension/src/test/compat/applyCompat.test.ts:89`
- [ ] `extension/src/test/compat/applyCompat.test.ts:124`
- [ ] `extension/src/test/compat/applyCompat.test.ts:149`
- [ ] `extension/src/test/vibrancy/services/import-scanner.test.ts:32`
- [ ] `extension/src/test/vibrancy/services/package-code-analyzer.test.ts:236`
- [ ] `extension/src/test/vibrancy/services/package-code-analyzer.test.ts:307`
- [ ] `extension/src/test/vibrancy/services/package-code-analyzer.test.ts:308`

### no-new-array (1)

- [ ] `extension/src/vibrancy/scan-helpers.ts:49`

### prefer-string-starts-ends-with (4)

- [ ] `extension/src/acceptedFindingsModel.ts:288`
- [ ] `extension/src/compat/configEdits.ts:38` (x2)
- [ ] `extension/src/test/views/overviewTreeFlat.test.ts:430`
