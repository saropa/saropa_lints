# Codebase Index

Quick reference for navigating the saropa_lints codebase. File locations, key classes, and structural overview — followed by the **Semantic Capability Index** (what the code does, for search-before-creating). This file consolidates the former `CODE_INDEX.md`.

## Project Structure

```
packages/
└── saropa_lints_api/              # Thin re-exports for composite analyzer plugins (Phase 7)
lib/
├── main.dart                      # Native plugin entry point (Plugin.register)
├── saropa_lints.dart              # Main export, tier configurations, allSaropaRules
├── src/
│   ├── saropa_lint_rule.dart      # Base rule class (SaropaLintRule)
│   ├── rule_metadata.dart         # RuleType, RuleStatus, AccuracyTarget
│   ├── project_context.dart       # Project-wide context & caching (library + part files)
│   ├── tiers.dart                 # Tier system (Essential → Pedantic)
│   ├── ignore_fixes.dart          # Docs: native framework provides ignore fixes
│   ├── rules/
│   │   ├── all_rules.dart         # ⚠️ Rule registration (export all rules here)
│   │   ├── architecture/          # Architecture, structure, DI, disposal, lifecycle
│   │   ├── code_quality/          # Code quality, complexity, unnecessary_code
│   │   ├── codegen/               # Freezed and code-gen rules
│   │   ├── commerce/              # IAP, monetization
│   │   ├── config/                # Config, platform, migration, dart_sdk_3_removal_rules.dart
│   │   ├── core/                  # Async, context, naming, state, docs, performance
│   │   ├── data/                  # Collection, types, equality, json_datetime, money, etc.
│   │   ├── flow/                  # Control flow, return, exception, error_handling
│   │   ├── hardware/              # Bluetooth, device hardware
│   │   ├── media/                 # Image, media
│   │   ├── network/               # API, connectivity
│   │   ├── packages/              # Package-specific rules (bloc, riverpod, etc.)
│   │   ├── platforms/             # Platform-specific rules (android, ios, web, etc.)
│   │   ├── resources/             # File handling, memory, db_yield, resource management
│   │   ├── security/              # Security, crypto, permission
│   │   ├── stylistic/             # Stylistic, formatting
│   │   ├── testing/               # Test, debug, testing_best_practices
│   │   ├── ui/                    # Accessibility, animation, i18n, navigation, notification
│   │   └── widget/                # Widget, UI, forms, theming, scroll
│   ├── native/                    # Native analyzer plugin bridge
│   │   ├── saropa_context.dart    # SaropaContext: callback registry + per-file filtering
│   │   ├── saropa_fix.dart        # SaropaFixProducer: quick fix base class
│   │   └── compat_visitor.dart    # CompatVisitor: AST callback dispatch
│   ├── fixes/                     # Quick fix implementations (108 rules covered)
│   │   ├── common/                # Reusable fix base classes
│   │   │   ├── insert_text_fix.dart     # Generic text insertion
│   │   │   ├── replace_node_fix.dart    # Generic node replacement
│   │   │   └── delete_node_fix.dart     # Generic node deletion
│   │   ├── <category>/            # 108 individual fix files by category (all implemented)
│   │   ├── comment_out_debug_print_fix.dart
│   │   └── remove_empty_set_state_fix.dart
│   ├── owasp/                     # OWASP compliance mapping
│   │   ├── owasp.dart             # OwaspMapping base
│   │   ├── owasp_category.dart    # OwaspMobile, OwaspWeb enums
│   │   └── owasp_mapping.dart     # Mapping utilities
│   ├── baseline/                  # Baseline/suppression system
│   │   ├── baseline_manager.dart  # BaselineManager
│   │   ├── baseline_config.dart   # BaselineConfig
│   │   ├── baseline_file.dart     # Baseline file I/O
│   │   ├── baseline_date.dart     # Date tracking
│   │   └── baseline_paths.dart    # Path utilities
│   └── [utilities]                # Helper files (see Utilities section)

example/
├── lib/                           # Test fixtures for rules
│   ├── <category>/*_fixture.dart  # Fixtures showing violations & compliant code
│   └── *_fixture.dart             # Cross-category fixtures

test/
├── *_test.dart                    # Unit tests
└── rules/                         # Rule-specific tests

scripts/
├── publish.py                     # Publish to pub.dev + GitHub release (entry point)
├── modules/                       # All logic (publish uses these; run with python -m if needed)
│   ├── _improve_dx_messages.py  # DX message quality (run_dx_analysis, apply_dx_result)
│   ├── _retrigger_ci.py         # Re-run failed CI (offer_retrigger_ci, get_failed_runs_safe)
│   ├── _publish_workflow.py      # Pipeline orchestration (wires steps + timing)
│   ├── _publish_steps.py         # Workflow step functions (steps 2-11)
│   ├── _version_changelog.py     # Version/changelog, prompting, and sync
│   ├── _git_ops.py                # Git operations (steps 12-15: commit, tag, release)
│   ├── _extension_publish.py     # Extension package, publish, store verification
│   ├── _pubdev_lint.py           # Pub.dev lint issue detection/fixes
│   ├── _rule_metrics.py          # Rule counts and badge sync
│   ├── _audit.py                 # Full audit runner
│   ├── _audit_checks.py          # Individual audit checks
│   ├── _audit_dx.py              # DX quality audit
│   ├── _tier_integrity.py        # Tier integrity validation
│   ├── _rule_version_history.py  # Rule versioning (used by historical/version_rules.py)
│   └── _utils.py                 # Shared utilities (colors, commands)
└── historical/                    # Research/versioning tools (not part of build; see each file docstring)
    ├── version_rules.py          # Assign {vN} and provenance to rules
    ├── download_flutter_release_notes.py
    ├── extract_lint_candidates.py
    ├── _generate_migration_reports.py
    └── dart_fix_pairs.txt         # Data for extract_lint_candidates
```

## Key Entry Points

| File | Purpose | Key Classes/Functions |
|------|---------|----------------------|
| [lib/main.dart](lib/main.dart) | Plugin entry | `SaropaLintsPlugin` (native `Plugin`) |
| [lib/saropa_lints.dart](lib/saropa_lints.dart) | Main export | `allSaropaRules`, tier configuration |
| [lib/src/rules/all_rules.dart](lib/src/rules/all_rules.dart) | ⚠️ Rule registration | Export all rule classes here |
| [lib/src/tiers.dart](lib/src/tiers.dart) | Tier assignments | `essentialRules`, `recommendedRules`, etc. |
| [lib/src/native/saropa_context.dart](lib/src/native/saropa_context.dart) | Registry bridge | `SaropaContext` (callback + per-file filtering) |
| [lib/src/native/saropa_fix.dart](lib/src/native/saropa_fix.dart) | Fix base class | `SaropaFixProducer`, `SaropaFixGenerator` |
| [bin/package_api.dart](bin/package_api.dart) | Package API 1.0.0 CLI | `dart run saropa_lints:package_api` (same as `saropa_lints package-api`) |
| [bin/config_audit.dart](bin/config_audit.dart) | Config audit CLI (.vscode settings/launch, ARB files) | `dart run saropa_lints:config_audit`; code in `lib/src/cli/config_audit/` (JSONC reader `jsonc_parser.dart`, JSON schema doc in `audit_finding.dart`) |

## Package API 1.0.0 (lib/src/package_api/)

Plan: [plans/PLAN_package_api_diff_and_usage.md](plans/PLAN_package_api_diff_and_usage.md). Files land in `<project>/.saropa/package_api/`.

| Folder | Purpose | Key Classes/Functions |
|--------|---------|----------------------|
| `contract/` | JSON contract (schemaVersion 1.0.0), API id rule | `contract.dart` barrel, `apiIdFor`, `isSameDeclaration`, `SurfaceFile`, `DiffFile`, `UsageFile`, `ReviewFile` |
| `io/` | Paths, atomic writes, project lock, progress | `PackageApiPaths`, `writeJsonAtomic`, `ProjectLock`, `JsonlProgress`, `readInstalledPackages` |
| `cli/` | `package-api` dispatcher and command table | `runPackageApi`, `packageApiCommands` |
| `surface/` | Public API extraction from source (unresolved parse) | `SurfaceExtractor`, `SurfaceStore` |
| `diff/` | Surface diff, `since` walk, archive fetch (own tar reader), changelog attach | `ApiDiffer`, `SinceWalker`, `PackageArchiveFetcher`, `ChangelogAttacher` |
| `usage/` | Resolved per-API usage counts, hand-written SHA-256 | `UsageCounter`, `computeUsageInputs` |
| `review/` | Review state, advice tiers, status, whats-new | `ReviewStore`, `AdviceTierer`, `StatusChecker` |

Extension side: `extension/src/vibrancy/package-api/` (What's New view, CLI runner, `SaropaLintsApi.packages`, Saropa Utils `ScannerApi` consumer).

## Core Classes

### Base Rule Class

**File:** [lib/src/saropa_lint_rule.dart](lib/src/saropa_lint_rule.dart)

```dart
/// Base class for all Saropa lint rules (native plugin system)
abstract class SaropaLintRule extends AnalysisRule {
  // OWASP mapping, impact/cost overrides, per-file filtering metadata
  OwaspMapping? get owasp => null;
  List<SaropaFixGenerator> get fixGenerators => const [];
}
```

**Usage:** Extend this for all custom rules. Quick fixes use `SaropaFixProducer`.

### Project Context

**File:** [lib/src/project_context.dart](lib/src/project_context.dart) (class in `project_context_project_file.dart`)

```dart
/// Provides cached project-wide information (static, keyed by file path)
class ProjectContext {
  static String? findProjectRoot(String? filePath);
  static String getPackageName(String? projectRoot);

  // Package detection
  static bool hasDependency(String? filePath, String? packageName);

  // Platform detection
  static bool hasWebSupport(String? filePath);
  static bool hasIosPlatform(String? filePath);
  static bool targetsPlatform(String? filePath, String platformId);

  // Full cached info (isFlutterProject, dependencies, ...)
  static ... getProjectInfo(String? filePath);
}
```

**Usage:** Access project-wide cached information in rules. The implementation is split into part files (`project_context_*.dart`) for maintainability.

### OWASP Mapping

**File:** [lib/src/owasp/owasp_category.dart](lib/src/owasp/owasp_category.dart) (exported by `owasp/owasp.dart`)

```dart
/// OWASP compliance mapping for security rules
class OwaspMapping {
  final Set<OwaspMobile> mobile;
  final Set<OwaspWeb> web;
}
```

**Categories:**
- `OwaspMobile`: M1-M10 (Mobile Top 10 2024)
- `OwaspWeb`: A01-A10 (Top 10 2021)

**Usage:** Add OWASP mapping to security rules for compliance reporting.

## Rule Categories (lib/src/rules/)

175 rule category files, organized by domain:

### Security & Privacy
- [security_network_input_rules.dart](lib/src/rules/security/security_network_input_rules.dart) - Network and input security
- [android_rules.dart](lib/src/rules/platforms/android_rules.dart) - Android security
- [ios_ui_security_rules.dart](lib/src/rules/platforms/ios_ui_security_rules.dart) - iOS UI and security
- [crypto_rules.dart](lib/src/rules/security/crypto_rules.dart) - Cryptography patterns
- [security_auth_storage_rules.dart](lib/src/rules/security/security_auth_storage_rules.dart) - Auth and data storage

### State Management
- [state_management_rules.dart](lib/src/rules/core/state_management_rules.dart) - General patterns
- [riverpod_rules.dart](lib/src/rules/packages/riverpod_rules.dart) - Riverpod-specific
- [bloc_rules.dart](lib/src/rules/packages/bloc_rules.dart) - Bloc-specific
- [getx_rules.dart](lib/src/rules/packages/getx_rules.dart) - GetX-specific
- [provider_rules.dart](lib/src/rules/packages/provider_rules.dart) - Provider-specific

### Performance
- [performance_rules.dart](lib/src/rules/core/performance_rules.dart) - General performance
- [collection_rules.dart](lib/src/rules/data/collection_rules.dart) - List/Map/Set optimization
- [async_rules.dart](lib/src/rules/core/async_rules.dart) - Future/Stream patterns
- [build_method_rules.dart](lib/src/rules/widget/build_method_rules.dart) - Widget build optimization

### Data Storage
- [hive_rules.dart](lib/src/rules/packages/hive_rules.dart) - Hive database
- [isar_rules.dart](lib/src/rules/packages/isar_rules.dart) - Isar database
- [firebase_rules.dart](lib/src/rules/packages/firebase_rules.dart) - Firebase patterns
- [drift_rules.dart](lib/src/rules/packages/drift_rules.dart) - Drift database

### Code Quality
- [structure_rules.dart](lib/src/rules/architecture/structure_rules.dart) - Code organization
- [compile_time_syntax_rules.dart](lib/src/rules/architecture/compile_time_syntax_rules.dart) - Compile-time constructor/enum/meta shape (plan 21–30 batch)
- [complexity_rules.dart](lib/src/rules/code_quality/complexity_rules.dart) - Complexity metrics
- [control_flow_rules.dart](lib/src/rules/flow/control_flow_rules.dart) - if/else/switch patterns
- [error_handling_rules.dart](lib/src/rules/flow/error_handling_rules.dart) - try/catch patterns

### Accessibility
- [accessibility_rules.dart](lib/src/rules/ui/accessibility_rules.dart) - A11y compliance

### UI & Widgets
- [animation_rules.dart](lib/src/rules/ui/animation_rules.dart) - Animation controllers, implicit animations
- [forms_rules.dart](lib/src/rules/widget/forms_rules.dart) - Form validation
- [navigation_rules.dart](lib/src/rules/ui/navigation_rules.dart) - Routing patterns
- [widget_patterns_require_rules.dart](lib/src/rules/widget/widget_patterns_require_rules.dart) - Widget patterns (also `widget_patterns_*`)

### And 150+ more categories...

See [lib/src/rules/](lib/src/rules/) for complete list.

## Utilities (lib/src/)

| File | Purpose | Key Functions |
|------|---------|--------------|
| [import_utils.dart](lib/src/import_utils.dart) | Import analysis | `fileImportsPackage`, `PackageImports` |
| [comment_utils.dart](lib/src/comment_utils.dart) | Comment parsing | Extract comments, annotations |
| [ignore_utils.dart](lib/src/ignore_utils.dart) | Ignore handling | Check `// ignore:` comments |
| [async_context_utils.dart](lib/src/async_context_utils.dart) | Async detection | Detect async patterns, Future/Stream |
| [mode_constants_utils.dart](lib/src/mode_constants_utils.dart) | Mode detection | Check kReleaseMode, kDebugMode usage |
| [info_plist_utils.dart](lib/src/info_plist_utils.dart) | iOS config | Parse Info.plist files |
| [implicit_animation_dispose_cast_ast.dart](lib/src/implicit_animation_dispose_cast_ast.dart) | Implicit animation lint | `.dispose()` on cast target AST helper (rule + fix) |
| [cli/project_health/](lib/src/cli/project_health/) | Project Map dashboard scan (CLI `bin/project_health.dart`) | `runSizeScan`, `HealthAggregator`, `countLines`, `buildHealthReport` — memory-flat size/LOC scan streaming to NDJSON |

## Tier System (lib/src/tiers.dart)

Rules organized into 5 tiers:

```dart
// Essential: Must-have rules (catches real bugs)
const Set<String> essentialRules = {...};

// Each higher tier adds to the one below (see getRulesForTier)
const Set<String> recommendedOnlyRules = {...};   // Best practices
const Set<String> professionalOnlyRules = {...};  // Stricter standards
const Set<String> comprehensiveOnlyRules = {...}; // Thorough coverage
const Set<String> pedanticOnlyRules = {...};      // Maximum strictness

// Opt-in, outside the tier ladder
const Set<String> stylisticRules = {...};
```

**Adding rules:** Add rule name string to appropriate set.

## Test Fixtures (example/lib/)

Test fixtures demonstrate rule violations and compliant code:

```dart
// example/lib/security/avoid_hardcoded_credentials_fixture.dart

void badExamples() {
  // LINT: Triggers rule
  final apiKey = 'sk_test_abc123';
}

void goodExamples() {
  // OK: Compliant code
  final apiKey = Platform.environment['API_KEY'];
}
```

**Convention:** Mark violations with `// LINT` comment.

## Documentation Files

| File | Purpose |
|------|---------|
| [ROADMAP.md](ROADMAP.md) | Planned rules with tier/severity/description |
| [CHANGELOG.md](CHANGELOG.md) | Version history |
| [README.md](README.md) | Package overview |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Contribution guidelines |
| [PERFORMANCE.md](plans/guides/PERFORMANCE.md) | Performance optimization notes |

## Build & Publishing

| File | Purpose |
|------|---------|
| [pubspec.yaml](pubspec.yaml) | Package metadata, dependencies |
| [analysis_options.yaml](analysis_options.yaml) | Linter configuration |
| [scripts/publish.py](scripts/publish.py) | Automated publishing (entry point) |
| [scripts/modules/tests/](scripts/modules/tests/) | `unittest` for publish helpers (e.g. `python -m unittest discover -s scripts/modules/tests -t . -v`; also run in CI `test` job) |
| [scripts/modules/_improve_dx_messages.py](scripts/modules/_improve_dx_messages.py) | DX message quality (run via publish or `python -m scripts.modules._improve_dx_messages`) |

### CI/CD Pipeline

Two GitHub Actions workflows gate releases:

| Workflow | Trigger | Steps |
|----------|---------|-------|
| [ci.yml](.github/workflows/ci.yml) | Push/PR to `main` | `dart analyze --fatal-infos`, `dart format`, `dart test` |
| [publish.yml](.github/workflows/publish.yml) | Exact version tag push (`v1.2.3`) | Same checks + `dart pub publish` |

**Key: `dart analyze --fatal-infos` treats ALL infos/warnings/errors as fatal.**

The local publish script (`scripts/publish.py`) mirrors CI exactly. If it passes locally, CI will pass.

### Analysis Scope

`dart analyze` scans **all directories** in the repo root unless excluded in `analysis_options.yaml`. Example fixture directories are excluded because they contain intentional violations and mock classes:

```yaml
# analysis_options.yaml → analyzer → exclude
- "example/**"
- "example_packages/**"
```

**When adding a new `example_*` directory, you MUST add it to this exclude list.** Otherwise CI will fail on the fixture's intentional violations.

## Common Patterns

### Adding a New Rule

1. ✏️ Implement in appropriate `lib/src/rules/*_rules.dart` file
2. 📝 Register in [lib/src/rules/all_rules.dart](lib/src/rules/all_rules.dart)
3. 🏷️ Add to tier in [lib/src/tiers.dart](lib/src/tiers.dart)
4. 📖 Document in [ROADMAP.md](ROADMAP.md)
5. 🧪 Create fixture in `example/lib/`
6. ✅ Add unit test in `test/`

### Using Project Context

```dart
@override
void runWithReporter(
  SaropaDiagnosticReporter reporter,
  SaropaContext context,
) {
  if (!ProjectContext.hasDependency(context.filePath, 'flutter_riverpod')) {
    return; // Skip if package not used
  }

  // Rule logic: register callbacks on context...
}
```

### Adding OWASP Mapping

```dart
/// Rule description.
///
/// **OWASP:** [M1, M9]
class MyRule extends SaropaLintRule {
  // ...

  @override
  OwaspMapping get owasp => const OwaspMapping(
    mobile: {OwaspMobile.m1, OwaspMobile.m9},
  );
}
```

## Performance Notes

- **Cache expensive lookups**: Use `ProjectContext` for project-level data
- **Fast registry methods**: Use specific `context.addXxx()` methods
- **Avoid full AST traversal**: Don't use `visitChildren` unless necessary
- **Early returns**: Check simple conditions before expensive ones
- **Type checking**: Use `node.staticType` checks, not string matching

See [PERFORMANCE.md](plans/guides/PERFORMANCE.md) for detailed optimization strategies.

## Key Statistics

- **2350+ lint rules** across 175 category files
- **119 quick fixes** for automated correction (all with real implementations)
- **5 tier system** for rule organization
- **OWASP mapped** security rules for compliance
- **Package-specific rules** for GetX, Riverpod, Bloc, Firebase, Isar, Hive

---

# Semantic Capability Index

Organized by **WHAT** code does (not WHERE it is). Use this to **search before creating** to avoid duplicate functionality.

## Purpose

This index prevents reinventing the wheel. Before writing any new function, search this file for similar capabilities. Prefer reusing existing code over creating duplicates.

## How to Use

**Before creating new code:**
1. Search this file for related capabilities
2. If found → Reuse existing function
3. If not found → Create new + update this index

**Example:**
```
Need: Check if using GetX package
Search: "getx", "package detection"
Found: ProjectContext.hasDependency (project_context_project_file.dart)
Action: Reuse existing method
```

---

## Project-Level Capabilities

### Package Detection

| Capability | Location | Notes |
|-----------|----------|-------|
| Check if any package is a dependency | `ProjectContext.hasDependency(filePath, name)` | project_context_project_file.dart |
| File imports a package | `fileImportsPackage`, `PackageImports` | import_utils.dart |

### Platform Detection

| Capability | Location | Notes |
|-----------|----------|-------|
| Check if Flutter project | `ProjectContext.getProjectInfo(path)?.isFlutterProject` | project_context_project_file.dart |
| Check iOS / web / pointer / non-web platform | `hasIosPlatform`, `hasWebSupport`, `hasPointerPlatform`, `hasNonWebPlatform` | static on `ProjectContext` |
| Check a specific target platform | `ProjectContext.targetsPlatform(path, id)` | project_context_project_file.dart |

### File Classification

| Capability | Location | Notes |
|-----------|----------|-------|
| Check if test path | `FileTypeDetector.isTestPath(String)` | project_context_project_file.dart |
| Skip generated files | `SaropaLintRule.skipGeneratedCode` (default true) | saropa_lint_rule.dart |
| Normalize file path | `normalizePath(String?)` | project_context_path_bloom_git.dart |

### Flutter test migration (lint helpers)

| Capability | Location | Notes |
|-----------|----------|-------|
| `package:flutter_test` URI check; SDK `TestWindow` / `TestWidgetsFlutterBinding.window` element predicates | `isFlutterTestPackageUri`, `isFlutterTestSdkTestWindowElement`, `isFlutterTestSdkTestWidgetsFlutterBindingWindowGetter` | lib/src/rules/config/flutter_test_window_deprecation_utils.dart |

### Rule packs (optional `rule_packs.enabled`)

| Capability | Location | Notes |
|-----------|----------|-------|
| Pack id → rule codes | `kRulePackRuleCodes`, `ruleCodesForPack` | lib/src/config/rule_packs.dart (spreads generated map) |
| Generated pack codes / pub markers | `kRulePackRuleCodesGenerated`, `kRulePackPubspecMarkersGenerated` | lib/src/config/rule_pack_codes_generated.dart |
| Regenerate Dart + extension rule pack metadata | `dart run tool/generate_rule_pack_registry.dart` | From `lib/src/rules/packages/`; updates `rulePackDefinitions.ts` |
| Audit packages dir vs registry | `dart run tool/rule_pack_audit.dart` | CI / maintainer check |
| Semver gate metadata | `kRulePackDependencyGates`, `packPassesDependencyGate` | rule_packs.dart |
| Parse `pubspec.lock` versions (mtime cache) | `readResolvedPackageVersions`, `parsePubspecLockPackageVersions` | lib/src/config/pubspec_lock_resolver.dart |
| Parse `rule_packs.enabled` from YAML text | `parseRulePacksEnabledList` | lib/src/config/analysis_options_rule_packs.dart |
| Init: list / merge pack ids | `printRulePacksInitSummary`, `mergeRulePackIdsForInit` | lib/src/init/rule_packs_init.dart |
| Merge packs respecting disables + lockfile | `mergeRulePacksIntoEnabled` | rule_packs.dart |
| Load from analysis_options.yaml | `_loadRulePacksConfig`, `loadRulePacksConfigFromProjectRoot` | lib/src/native/config_loader.dart |
| Composite meta-plugin (Saropa + org rules) | `registerSaropaLintRules`; re-export `loadNativePluginConfig`, `loadOutputConfigFromProjectRoot`, `loadRulePacksConfigFromProjectRoot` | lib/saropa_lints.dart (registrar); `doc/guides/composite_analyzer_plugin.md` |

### Flutter migration rule helpers

| Capability | Location | Notes |
|-----------|----------|-------|
| Material instance-creation guard (Flutter package / unresolved / same-unit type decl) | `isMaterialMigrationInstanceCreationTarget`, `compilationUnitDeclaresClassLikeName` | `lib/src/rules/config/migration_rule_source_utils.dart` |
| Delete a named argument + one adjacent comma (middle-arg safe) | `sourceRangeForDeletingNamedArgument` | same file; used by ThemeData-related fixes in `migration_rules.dart` |

## Import & Dependency Capabilities

### Import Detection

| Capability | Location | Notes |
|-----------|----------|-------|
| Check if file imports a package | `fileImportsPackage(AstNode, Set<String>)` | import_utils.dart |
| Common package import sets | `PackageImports` | import_utils.dart |
| Native-only conditional import target | `isNativeOnlyConditionalImportTarget(String?)` | conditional_import_utils.dart |

## Code Analysis Capabilities

### Project size / LOC scanning (Project Map dashboard)

| Capability | Location | Notes |
|-----------|----------|-------|
| Count code/comment/blank lines (string-aware, nested block comments) | `countLines(String)` | `lib/src/cli/project_health/line_metrics.dart`; `//` inside strings is not a comment |
| Memory-flat size scan (bytes + LOC), streams rows to NDJSON | `runSizeScan(SizeScanOptions)` | `lib/src/cli/project_health/size_scanner.dart` |
| Bounded folder rollups + top-N largest files | `HealthAggregator` | `lib/src/cli/project_health/health_aggregator.dart` |
| Build summary report JSON (meta + totals + folders + top-N) | `buildHealthReport(...)` | `lib/src/cli/project_health/health_export_json.dart` |

### Element resolution (analyzer API compatibility)

| Capability | Location | Notes |
|-----------|----------|-------|
| Resolve `Element` from identifier-like AST nodes (`.element` then `.staticElement`) | `elementFromAstIdentifier` | `lib/src/element_identifier_utils.dart`; optional `logFailures` for diagnostics |

### Flutter SDK element identification

| Capability | Location | Notes |
|-----------|----------|-------|
| Check if an element is a Flutter widget by name | `isFlutterWidgetNamed(Element?, String)` | `lib/src/flutter_widget_utils.dart`; unwraps `TypeAliasElement` |
| Check if an element is from `package:flutter/` | `isFlutterSdkInterface(Element?)` | `lib/src/flutter_widget_utils.dart`; unwraps `TypeAliasElement` |
| Unwrap `TypeAliasElement` to `InterfaceElement` | `unwrapToInterface(Element?)` | `lib/src/flutter_widget_utils.dart` |

### Type Annotation Utilities

| Capability | Location | Notes |
|-----------|----------|-------|
| Check outer type nullability | `isOuterTypeNullable(TypeAnnotation)` | type_annotation_utils.dart |

### Method-name heuristics (long-operation lint)

| Capability | Location | Notes |
|-----------|----------|-------|
| CamelCase-aligned substring match for `require_notification_for_long_tasks` patterns | `longOperationMethodNameMatchesPattern` | long_operation_method_name_match.dart |

### Comment & Annotation Handling

| Capability | Location | Notes |
|-----------|----------|-------|
| Detect commented-out code / prose / markers | `CommentPatterns` | comment_utils.dart |
| Check for ignore comments | `IgnoreUtils.hasIgnoreComment(AstNode, String)` | ignore_utils.dart |

### Async Pattern Detection

| Capability | Location | Notes |
|-----------|----------|-------|
| Detect async context | `isInAsyncContext(AstNode)` | async_context_utils.dart |
| Detect await expressions | `containsAwait(AstNode)`, `AwaitFinder` | async_context_utils.dart |

### Flutter Mode Detection

| Capability | Location | Notes |
|-----------|----------|-------|
| Check source for kReleaseMode / kDebugMode / kProfileMode | `usesFlutterModeConstants(String)` | mode_constants_utils.dart |

### Platform Path Trust

| Capability | Location | Notes |
|-----------|----------|-------|
| Check if an expression really references a parameter (not a same-named property or literal) | `expressionReferencesParameter(AstNode, FormalParameter)` | parameter_reference_utils.dart |
| Check if node scope uses platform path API | `isFromPlatformPathApi(AstNode)` | platform_path_utils.dart |
| Check if body source contains platform API | `bodyContainsPlatformPathApi(String)` | platform_path_utils.dart |
| Well-known platform path API names | `platformPathApis` (const Set) | platform_path_utils.dart |

## iOS-Specific Capabilities

### Info.plist Parsing

| Capability | Location | Notes |
|-----------|----------|-------|
| Load a project's Info.plist | `InfoPlistChecker.forFile(String)` | info_plist_utils.dart |
| Check plist keys | `hasKey`, `getMissingKeys` | info_plist_utils.dart |
| iOS permission key mappings | `IosPermissionMapping`, `IosPermissionHandlerMapping` | info_plist_utils.dart |

## OWASP Compliance Capabilities

### Security Mapping

| Capability | Location | Notes |
|-----------|----------|-------|
| Map rule to OWASP Mobile | `OwaspMapping.mobile` | owasp/owasp_category.dart |
| Map rule to OWASP Web | `OwaspMapping.web` | owasp/owasp_category.dart |
| Get OWASP category | `OwaspMobile` / `OwaspWeb` enums | owasp/owasp_category.dart |

## Baseline & Suppression Capabilities

### Baseline Management

| Capability | Location | Notes |
|-----------|----------|-------|
| Initialize baselines | `BaselineManager.initialize(config)` | baseline/baseline_manager.dart |
| Check if violation baselined | `BaselineManager.isBaselined(...)` | baseline/baseline_manager.dart |
| Load / save baseline file | `BaselineFile.load`, `BaselineFile.save` | baseline/baseline_file.dart |

## Rule Implementation Patterns

### Base Classes

| Pattern | Location | Purpose |
|---------|----------|---------|
| Extend for all rules | `SaropaLintRule` | saropa_lint_rule.dart |
| Rule semantics (type, status, accuracy) | `RuleType`, `RuleStatus`, `AccuracyTarget` | rule_metadata.dart |
| Implement quick fix | `SaropaFixProducer` | native/saropa_fix.dart |

### Common Rule Patterns

| Pattern | Example Location | Use Case |
|---------|-----------------|----------|
| Check class declaration | Various rules | Analyzing class structure |
| Check method invocation | Various rules | Detecting method calls |
| Check field declaration | Various rules | Analyzing fields/properties |
| Check constructor | Various rules | Analyzing constructors |
| Check import directive | Various rules | Detecting imports |

## Type Checking Capabilities

### AST Type Utilities

| Capability | Method | Notes |
|-----------|--------|-------|
| Check if String type | `node.staticType?.isDartCoreString` | Analyzer API |
| Check if List type | `node.staticType?.isDartCoreList` | Analyzer API |
| Check if Map type | `node.staticType?.isDartCoreMap` | Analyzer API |
| Check if Future type | `node.staticType?.isDartAsyncFuture` | Analyzer API |
| Check if Stream type | `node.staticType?.isDartAsyncStream` | Analyzer API |

**Note:** Always prefer proper type checking over string matching on names!

## Performance Optimization Capabilities

### Caching

| Capability | Location | Purpose |
|-----------|----------|---------|
| Project-level cache | `ProjectContext` | Avoid redundant file I/O |
| File metrics cache | `FileMetricsCache` | project_context_pattern_metrics.dart |
| Import graph cache | `ImportGraphCache` | project_context_import_location.dart |
| LRU cache implementation | `LruCache` | project_context_throttle_memory.dart |

## Target Matching Utilities

### Precise Detection (replaces `.contains()` on names)

| Capability | Location | Notes |
|-----------|----------|-------|
| Extract target name from Expression | `extractTargetName(Expression)` | target_matcher_utils.dart |
| Check target against exact set | `isExactTarget(Expression, Set)` | target_matcher_utils.dart |
| Detect field cleanup (dispose/close/cancel) | `isFieldCleanedUp(field, method, body)` | target_matcher_utils.dart |
| Detect chained method on Future | `hasChainedMethod(node, methodName)` | target_matcher_utils.dart |

**Always use these instead of `String.contains()` on identifier names!**

## Common Anti-Patterns to Avoid

### ❌ Don't Create These (Already Exist)

| Anti-Pattern | Correct Solution |
|-------------|-----------------|
| Manual package detection | Use `ProjectContext.hasDependency()` |
| String matching for type checks | Use `node.staticType?.isDartCoreXxx` |
| `.contains()` on target names | Use `isExactTarget()` from target_matcher_utils.dart |
| String interpolation in disposal checks | Use `isFieldCleanedUp()` from target_matcher_utils.dart |
| Checking only direct args for timeout | Use `hasChainedMethod()` from target_matcher_utils.dart |
| Custom path normalization | Use `normalizePath()` from project_context |
| Manual import checking | Use helpers from import_utils.dart |
| Custom comment parsing | Use helpers from comment_utils.dart |
| Reinventing mode detection | Use mode_constants_utils.dart |

## Quick Fix Patterns (Native v5)

### Reusable Fix Base Classes

| Base Class | Purpose | Location |
|------------|---------|----------|
| `InsertTextFix` | Generic text insertion at node offset | `fixes/common/insert_text_fix.dart` |
| `ReplaceNodeFix` | Generic node text replacement | `fixes/common/replace_node_fix.dart` |
| `DeleteNodeFix` | Delete the covering node entirely | `fixes/common/delete_node_fix.dart` |

### Fix Implementation Structure (v5 Native)

```dart
class MyFix extends SaropaFixProducer {
  MyFix({required super.context});

  @override
  FixKind get fixKind => FixKind(
    'saropa.fix.myFix', 50, 'Description of the fix',
  );

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = coveringNode;
    if (node == null) return;

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(
        SourceRange(node.offset, node.length),
        'replacement',
      );
    });
  }
}
```

### Wiring Fixes to Rules

```dart
// In rule class:
@override
List<SaropaFixGenerator> get fixGenerators => [
  ({required CorrectionProducerContext context}) =>
      MyFix(context: context),
];
```

## Registry Methods (AST Visitor Registration)

### Common Visitors

| Visitor | Purpose |
|---------|---------|
| `addMethodInvocation` | Detect method calls (e.g., `obj.method()`) |
| `addMethodDeclaration` | Detect method definitions |
| `addClassDeclaration` | Detect class declarations |
| `addFieldDeclaration` | Detect field/property declarations |
| `addConstructorDeclaration` | Detect constructor declarations |
| `addStringLiteral` | Detect string literals |
| `addSimpleIdentifier` | Detect identifiers (variables, etc.) |
| `addImportDirective` | Detect import statements |
| `addAnnotation` | Detect annotations (e.g., `@override`) |
| `addAssignmentExpression` | Detect assignments (e.g., `x = y`) |
| `addIfStatement` | Detect if statements |
| `addForStatement` | Detect for loops |
| `addWhileStatement` | Detect while loops |
| `addTryStatement` | Detect try/catch blocks |

## Reporting Patterns

### Error Reporting

```dart
// Report at node
reporter.atNode(node);

// Report at offset with length
reporter.atOffset(
  offset: node.offset,
  length: node.length,
);

// Report at a token
reporter.atToken(token);
```

## Testing Capabilities

### Test Fixture Conventions

| Convention | Example |
|-----------|---------|
| Mark violations | `// LINT` comment |
| Mark compliant code | `// OK` comment |
| Group by scenario | Functions like `badExamples()`, `goodExamples()` |

## Tier Assignment Patterns

### Adding Rules to Tiers

```dart
// In lib/src/tiers.dart

const Set<String> essentialRules = <String>{
  'avoid_hardcoded_credentials',
  'require_dispose',
  // ... add here for Essential tier
};

const Set<String> recommendedOnlyRules = <String>{
  'prefer_const_constructor',
  // ... add here for Recommended tier
};
```

## Documentation Patterns

### DartDoc Structure

```dart
/// Brief one-line description.
///
/// Longer explanation of what the rule detects and why.
///
/// **Bad:**
/// ```dart
/// // Code that violates rule
/// ```
///
/// **Good:**
/// ```dart
/// // Compliant code
/// ```
///
/// **OWASP:** [M1:Credential-Usage] (if security rule)
class MyRule extends SaropaLintRule {
  // ...
}
```

## Search Tips

**When looking for capabilities:**

1. **Package detection** → Search "ProjectContext", "hasDependency"
2. **Type checking** → Search "staticType", "isDartCore"
3. **File operations** → Search "normalizePath", "isTestPath"
4. **Imports** → Search "import_utils", "fileImportsPackage"
5. **Comments** → Search "comment_utils", "CommentPatterns"
6. **Async** → Search "async_context", "Future", "Stream"
7. **OWASP** → Search "owasp", "security mapping"
8. **iOS** → Search "info_plist", "iOS"
9. **Performance** → Search "cache", "ProjectContext"

## Updating This Index

**When to update:**
- After adding new utility functions
- After adding new capabilities to ProjectContext
- When refactoring duplicates into reusable code
- When creating new helper files

**How to update:**
- Add entry in appropriate capability section
- Include function/property name and location
- Add brief note about usage

---

_Last updated: 2026-05-20_

**Remember:** Search this index before writing new code. Reuse is better than reinvention!
