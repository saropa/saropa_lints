# Saropa Lints Handover: IDE, Launch, JSON, Transport & Localization Audit

**Status: Closed** (2026-12-04, see Closing note at the end)

## 1. Executive Summary & Handover Goal

This document is a comprehensive technical handover for **`saropa_lints`** (and adjacent `saropa-capture` / localization workflows). It synthesizes everything observed across your debugging session, log file, `launch.json`, `launch_2.json`, and `settings.json` for a Flutter application running on a **Motorola Edge 2022 (`ZY22G6BMXR`)** in VS Code on Windows with `scrcpy` and `saropa-capture`.

Your goal is to build automated lint/audit rules and checks in `saropa_lints` that scan workspace and configuration files for:
* Schema mismatches and misplaced debugger properties (`launch.json` vs. `settings.json`)
* Duplicate keys, conflicting setting namespaces, and sorting/ordering hazards
* Performance bottlenecks (redundant file/search exclusions, analyzer VM heap sizing, ADB contention, and `scrcpy` stream load)
* Debugging traps (unconditional `debugger()` halts during error/startup cascades, deadlocked adapters/transports)
* Localization (`l10n` / `.arb`) ICU plural syntax warnings, encoding corruption (``), and translation gaps
* New developer-experience and diagnostics features

---

## 2. Reference Documentation & Official Sources

Use these primary references when writing rule documentation, quick-fix messages, and test fixtures for `saropa_lints`:

* **Dart-Code Extension Settings Reference (`_docs/settings.md`):**
  https://github.com/Dart-Code/Website/blob/master/_docs/settings.md
* **Dart-Code Extension on VS Code Marketplace:**
  https://marketplace.visualstudio.com/items?itemName=Dart-Code.dart-code
* **Dart Debug Adapter Protocol (DAP) Specification (`dart-lang/sdk`):**
  https://github.com/dart-lang/sdk/blob/main/third_party/pkg/dap/tool/README.md
* **`DartLaunchRequestArguments` API Reference (`dds` / `dap` on `pub.dev`):**
  https://pub.dev/documentation/dds/latest/dap/DartLaunchRequestArguments-class.html
* **Dart-Code Release Notes & `analysis_options.yaml` vs. `dart.analysisExcludedFolders` Parity (`v3.72` / Issue #4676):**
  https://dartcode.org/releases/v3-72/ and https://github.com/Dart-Code/Dart-Code/issues/4676
* **`scrcpy` Repository & Video/Device Documentation (`Genymobile/scrcpy`):**
  https://github.com/genymobile/scrcpy , https://github.com/Genymobile/scrcpy/blob/master/doc/video.md , and https://github.com/Genymobile/scrcpy/blob/master/doc/device.md
* **Flutter `gen-l10n` & ICU MessageFormat Error/Warning Guides:**
  https://stringlane.app/docs/flutter-gen-l10n-errors and https://flutterlocalisation.com/blog/flutter-gen-l10n-nested-plural-select-workarounds
* **Dart VM `--old_gen_heap_size` & Memory/GC Discussions:**
  https://github.com/dart-lang/sdk/issues/54281 and https://github.com/flutter/flutter/issues/63631

---

## 3. Root-Cause Analysis: Why `F5`, Continue, Stop, and `scrcpy` Stalled

### 3.1 Why `F5` / Continue Did Not Advance
1. **Unconditional `debugger()` halt loop (`SAROPA_HALT_ON_ERROR=true`):**
   Your `launch.json` (`contacts (debug mode)`) passes `--dart-define=SAROPA_HALT_ON_ERROR=true`. When `debugException` runs in `debug_exception.dart` and hits `debugger();` (around line 119), execution pauses. When an error such as `[core/no-app] No Firebase App '[DEFAULT]' has been created` occurs during startup or across async/widget initialization paths, pressing `F5` or clicking Continue can immediately hit another `debugger();` halt—making the session appear frozen at the break site.
2. **Focus and UI panel context:**
   Focus sitting inside a panel/webview (such as the bottom Logs pane) or rapid re-pausing can make keyboard shortcuts (`F5`) or brief toolbar transitions easy to miss.
3. **Device and ADB pressure:**
   Simultaneous `flutter` debug sessions, `saropa-capture` logcat/adapters, and `scrcpy` screen mirroring compete for USB/ADB bandwidth while Android's `ActivityManager` is freezing and killing processes (`oom_cached`, `Slow operation` warnings).

### 3.2 Why the Stop Button Also Failed & `scrcpy` Crashed
* When clicking **Stop** also does not advance/terminate, the issue goes beyond a breakpoint loop: the Dart Debug Adapter or VS Code Extension Host is waiting on a stalled ADB or VM Service connection.
* A simultaneous `scrcpy` crash points directly to instability across the shared USB/ADB transport or heavy device memory/encoder load. When ADB or the device's USB/ADB path drops or wedges, `scrcpy` exits while forwarded debug sockets can stay half-open.
* **Non-destructive transport recovery:** Before force-killing VS Code or editing files, checking the physical device and briefly unplugging/replugging the USB cable (ideally on a direct rear motherboard USB port rather than a hub) clears wedged USB handles and tears down dead forwarded sockets cleanly.

---

## 4. Audit of `.vscode/launch.json` & `launch_2.json`

### 4.1 Disallowed Properties in `launch.json` Configurations
* **Observed issue:** Properties including `sendLogsToClient`, `debugExternalPackageLibraries`, `evaluateGettersInDebugViews`, and `evaluateToStringInDebugViews` placed inside a `configurations[*]` entry in `launch.json` / `launch_2.json` trigger VS Code JSON schema errors (`severity: 4`, `"Property ... is not allowed"`).
* **Why it happens:** VS Code validates `.vscode/launch.json` against the launch configuration schema for `"type": "dart"`. In the Dart Debug Adapter Protocol (`DartLaunchRequestArguments`), flags like `evaluateGettersInDebugViews`, `evaluateToStringInDebugViews`, `debugExternalPackageLibraries`, and `sendLogsToClient` are protocol/extension options—not schema-allowed `launch.json` object keys—and Dart-Code maps `dart.*` workspace settings into the launch request at runtime.
* **What it costs:** Red/yellow schema diagnostics in `launch.json` and confusion about whether edits in `launch.json` are being honored or rejected.
* **What it costs to fix:** Moving `dart.debugExternalPackageLibraries`, `dart.evaluateGettersInDebugViews`, and `dart.evaluateToStringInDebugViews` into `.vscode/settings.json` (and removing disallowed/internal keys like `sendLogsToClient` from `launch.json`) resolves the schema errors cleanly. Note that `sendLogsToClient` is internal to debug logging/capture orchestration (and in capture sessions can be overridden/managed by the capture extension rather than set as a user `launch.json` property).

### 4.2 `SAROPA_HALT_ON_ERROR=true` Hardcoded in Debug Args
* **Observed issue:** `"--dart-define=SAROPA_HALT_ON_ERROR=true"` is always passed in `contacts (debug mode)`.
* **Why it happens:** It forces `debugger();` on handled `debugException` calls in debug builds.
* **What it costs:** Great when actively hunting a specific caught exception, but painful during early startup or multi-error states (such as `[core/no-app]` before Firebase is initialized) where every caught error pauses execution.
* **Debugging trade-off:** Setting `--dart-define=SAROPA_HALT_ON_ERROR=false` (or gating halt behavior) prevents pause-loop lockups on startup, at the cost of not automatically breaking on every caught exception unless you set breakpoints or re-enable the define.

### 4.3 Duplicated `--dart-define` Flags Across Modes
* **Observed issue:** `"--dart-define=flutter.flutter_map.unblockOSM=Our tile servers are not."` appears in `debug`, `profile`, and `release` configurations.
* **Why it happens:** Defining shared compile-time flags per configuration instead of in one place or via shared tooling/tasks.
* **What it costs:** High risk of drift across `debug`, `profile`, and `release` builds if one block is updated and another is missed.

### 4.4 JSONC Comments & Stale Version Notes
* **Observed issue:** `launch.json` and `launch_2.json` contain extensive `//` comments (including notes about specific package versions like Drift 2.32 and `sendLogsToClient`).
* **Why it happens:** VS Code supports comments in JSONC files, encouraging long inline explanations.
* **What it costs:** Standard JSON parsers fail on comments unless stripped, and comments can become outdated as packages or extensions evolve.

---

## 5. Audit of `.vscode/settings.json` — Issues, Sorting Conflicts & Opportunities

### 5.1 Duplicate Keys in `settings.json` (Last-Write-Wins Bug)
* **Observed issue:** `settings.json` contains duplicate top-level keys, including:
  * `"saropaLogCapture.integrations.adapters"` (appears more than once)
  * `"saropaLogCapture.integrations.screenshots.onWarning"` (appears more than once)
  * `"saropaLogCapture.integrations.screenshots.onNavigation"` (appears more than once)
* **Why it happens:** Appending settings blocks over time without deduplicating keys.
* **What it costs:** In JSON objects, duplicate keys result in the later entry overriding the earlier one. Even when values match today, duplicate keys cause confusing diffs and risk silent divergence if one copy is edited.

### 5.2 Conflicting / Co-Existing Prefixes (`saropaLogCapture.*` vs. `saropaCapture.*`)
* **Observed issue:** `settings.json` contains settings under both `saropaLogCapture.*` (`saropaLogCapture.enabled`, `saropaLogCapture.ai.enabled`, `saropaLogCapture.integrations.adapters`, `saropaLogCapture.integrations.screenshots.onWarning`, `saropaLogCapture.integrations.screenshots.onNavigation`) and `saropaCapture.*` (`saropaCapture.enabled`, `saropaCapture.ai.enabled`, `saropaCapture.integrations.adapters`, `saropaCapture.integrations.screenshots.onWarning`, `saropaCapture.integrations.screenshots.onNavigation`).
* **Why it happens:** Extension renames or legacy-to-current setting migrations leaving both prefixes in `settings.json`.
* **What it costs:** Ambiguity over which prefix the active extension reads, potential shadowing/redundancy, and extra noise when auditing settings.

### 5.3 Sorting Conflicts & Ordering Inconsistencies
Sorting conflicts happen whenever tools, editors, or team members sort keys or arrays using incompatible rules:
1. **Top-level keys in `settings.json`:** Keys are neither strictly alphabetical nor grouped purely by prefix (`python.*`, `java.*`, `saropaLints.*`, `saropaLogCapture.*`, `workbench.*`, `files.*`, `explorer.*`, `dart.*`, `saropaWorkspace.*`, `saropaCapture.*`). Adding keys at the bottom creates sort churn if an alphabetical sort pass runs later.
2. **Array ordering in `dart.analysisExcludedFolders`:** Entries are not in a single strict sort order—dot-prefixed entries (`.claude`, `.crashlytics`, `.dart_tool`, `.dev`, `.github`, `.idea`, `.vs`, `.vscode`) appear in two separate clusters, and folders like `"doc"` and `"output"` appear after `"windows"`. Case-sensitive ASCII order, case-insensitive alphabetical order, and dot-first grouping all disagree on placement.
3. **Overlapping/unsorted globs in `files.watcherExclude` and `search.exclude`:** Broad globs (such as `"marketing_screenshots/phone/**": true` or `"**/lib/l10n/*.arb": true`) coexist with specific file entries (`marketing_screenshots/phone/...`, `assets/l10n/...`, `android/.gradle/...`, `.saropa*`) in non-alphabetical order.
4. **Priority-ordered arrays vs. alphabetical arrays:** Some arrays (such as adapter lists) may reflect intentional priority/pipeline order rather than alphabetical order—blindly alphabetizing every string array can break intent if not scoped carefully.

### 5.4 Analyzer Heap Sizing (`dart.analyzerVmAdditionalArgs`)
* **Observed issue:** `"dart.analyzerVmAdditionalArgs": ["--old_gen_heap_size=3072"]` sets a 3072 MB old-generation heap cap for the Dart analysis server VM.
* **Why it happens:** Increasing the analyzer VM heap helps avoid GC thrashing or OOM on large projects.
* **What it costs:** Reserving up to 3 GB for the analyzer VM increases peak host memory usage alongside Gradle/Android builds, emulators/devices, and `scrcpy`. Lowering it saves host RAM at the cost of potentially more frequent GC or analyzer restarts under heavy symbol loads.

---

## 6. Performance, Debugging & Feature Opportunities

### 6.1 Performance Opportunities
* **Deduplicate and tighten `files.watcherExclude` and `search.exclude`:** Remove redundant child entries already covered by broader parent wildcards (such as `marketing_screenshots/phone/**`), while verifying no needed file is accidentally excluded.
* **Tune `dart.analyzerVmAdditionalArgs` (`--old_gen_heap_size`) to host RAM budget:** Adjust based on available free RAM during concurrent Flutter/Gradle builds and device sessions.
* **Control `scrcpy` video/audio load during USB debugging:** Your flags (`--no-mouse-hover --turn-screen-off --stay-awake`) preserve screen-off/awake behavior; adding stream caps such as `--max-size=1024`, `--max-fps=30`, `--video-bit-rate=2M`, and `--no-audio` reduces USB/ADB bandwidth and phone encoder/RAM load (at the cost of lower preview resolution/fps/bitrate or no audio in the desktop window).
* **Reduce `stderr` / log spam from localization (`l10n`) builds:** Hundreds of repeated `ICU Syntax Warning` lines and `` replacement characters in `.arb` files bloat build output and log buffers.

### 6.2 Debugging Opportunities
* **Set `dart.evaluateGettersInDebugViews: false` and `dart.evaluateToStringInDebugViews: false` in `settings.json`:**
  * *Benefit:* Avoids running Dart getters and `.toString()` across visible objects over ADB on every pause, reducing freeze/hang risk.
  * *Cost:* Getters and `toString()` summaries do not auto-populate on pause; evaluate manually on demand or in the Debug Console.
* **Set `dart.debugExternalPackageLibraries: false` in `settings.json`:**
  * *Benefit:* Avoids hooking external package isolates (such as background database/query isolates) during routine debugging.
  * *Cost:* Cannot step into external package code or debug package isolates until toggled to `true`.
* **Gate or toggle `SAROPA_HALT_ON_ERROR` intentionally:** Avoid leaving unconditional error-halting on during known startup/initialization failures (`[core/no-app]`) unless actively debugging that specific error.
* **Use Drift slow-query diagnostics (`100ms` threshold) and transport checks:** Distinguish database/main-thread stalls from wedged ADB/VM connections.

### 6.3 New Features & `saropa_lints` Rules to Build
1. **`misplaced_dart_launch_setting` (`launch.json`):** Flags `evaluateGettersInDebugViews`, `evaluateToStringInDebugViews`, `debugExternalPackageLibraries`, and `sendLogsToClient` inside launch configurations and points to `settings.json` (`dart.*`) or removal.
2. **`duplicate_json_keys` (`settings.json`, `launch.json`):** Detects duplicate keys in JSON/JSONC objects and reports conflicting/shadowed lines.
3. **`conflicting_extension_setting_namespaces` (`settings.json`):** Detects co-occurring legacy and current prefixes (e.g., `saropaLogCapture.*` vs. `saropaCapture.*`).
4. **`json_key_and_array_sort_consistency` (`settings.json`, `launch.json`):** Enforces a configurable, unambiguous key/array sort comparator (documenting case-sensitive vs. case-insensitive vs. dot-first rules) with explicit allowlists/opt-outs for intentionally ordered lists.
5. **`redundant_exclude_glob` (`settings.json`):** Flags `files.watcherExclude`, `files.exclude`, and `search.exclude` entries shadowed by broader wildcards or stale versioned paths.
6. **`arb_icu_and_encoding_health` (`.arb` / `l10n`):** Detects ICU plural syntax warnings (`overridden by a later plural part`), missing plural categories/placeholders, non-UTF-8 or `` replacement characters, and untranslated message spikes.
7. **Pre-flight Debug Transport & Error-Loop Advisor:** A `saropa_lints` / `saropa-capture` check or quick-action that warns when `SAROPA_HALT_ON_ERROR=true` is combined with heavy device mirroring or known startup exceptions.

---

## 7. Escaping & Formatting Rules for Handover / Code Generation

When embedding markdown, JSON/JSONC, or code snippets in handover docs, prompts, or test fixtures:
* Use a four-backtick fence (`~~~~...~~~~`) around outer markdown blocks that contain inner triple-backtick code fences (` ```...``` `).
* Avoid unescaped raw triple-backticks inside string literals in Dart/Python/JS code or fixtures; escape or construct them cleanly so parsers and markdown renderers never close a block prematurely.
* Escape backslashes (`\\`) and quotes (`\"`) properly inside JSON string values, and avoid trailing commas where strict JSON is parsed.

---

## Closing note (2026-12-04)

Disposition of section 6.3. Implementation record: `plans/history/2026.12/2026.12.03/config_audit.md`. Shipped in v17.15.0 as `dart run saropa_lints:config_audit` (`lib/src/cli/config_audit/`) and the extension's **Check Config Files** (`extension/src/configAudit/`).

* Built: checks 1 (`misplaced_dart_launch_setting`), 2 (`duplicate_json_keys`), 3 (`conflicting_extension_setting_namespaces`), 5 (`redundant_exclude_glob`) and 6 (`arb_icu_and_encoding_health`).
* Dropped: check 4 (sort consistency; no single correct comparator) and check 7 (transport / error-loop advisor; depends on runtime state a static audit cannot observe).
* Out of scope, as documented in the check sources: stale versioned exclude paths (part of 5), locale plural categories and untranslated counts (part of 6).
* Sections 3 to 5, 6.1 and 6.2 are diagnosis and settings advice for the contacts workspace, not `saropa_lints` work items.