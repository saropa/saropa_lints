# Vibrancy pub-skip status bar row and matching-SDK search

Two defects existed in the Package Vibrancy pub guard UI. A skipped pub query created its own footer status item that duplicated the existing Saropa section, and on an SDK mismatch the Explain dialog offered "Run pub get with project SDK", which ran the mismatched PATH SDK and could rewrite `pubspec.lock`.

## Changes (commits c6b780170, 4d012680c)

- The separate footer item and its `pubGuard.statusItem.*` strings were removed. A skip now appears as a Problems row in the Saropa status bar tooltip and menu, with an Explain link (`saropaLints.packageVibrancy.explainLastSkip`, added to the trusted-command list). The status bar re-renders on every guard outcome.
- On an SDK-version refusal, `guardPubCommand` searches for an installed Flutter SDK whose bundled Dart equals `.dart_tool/version` (or satisfies the lock constraint). Candidates are the `flutter` on PATH and the FVM caches (`~/fvm/versions`, `~/.fvm/versions`). Versions come from `bin/cache/dart-sdk/version`; no process is spawned and nothing is persisted. The match is used for that run only (`flutter-cli.ts`, `projectTool.ts`).
- With no match, Explain Last Vibrancy Skip offers "Open SDK settings" instead of running pub get. With no project SDK evidence (fresh project) the previous run behavior is kept.

## Tests run

From `extension/`: `npx tsc --noEmit -p .` clean; `npx tsc -p tsconfig.test.json` clean; scoped mocha 117 passing, 0 failing (sdk-toolchain 76, pub-guard-record 13, statusBarTooltip 17, sidebarToggleLabel 11).

## Review findings

- Dead code: no references to `pubGuard.statusItem.*` remain outside generated locale catalogs. All `pubGuard.explain.*` keys in `en.json` are referenced. The new `problem.pubSkipped` and `problem.explainPubSkip` keys are used.
- Test gap fixed: no test covered the new Problems row. A test was added to `statusBarTooltip.test.ts` asserting the row, the Explain link, its presence in the trusted-command list, and absence when no skip exists.
- CHANGELOG: a stray blank line separated the two `### Fixed (Extension)` bullets, and the status-bar bullet still described the removed "Run pub get with project SDK" action from the Explain link. Both were corrected.
- Comment coverage: one WHY comment was added for the `source: 'fvm'` label that the search assigns to a PATH-found SDK. Other added functions and branches already carried comments.
- `ruleCountCliRunner.ts` calls the guard without `findSdk`, so its behavior is unchanged (the search is opt-in).
- Known limits, not changed: FVM cache location is fixed to `~/fvm/versions` and `~/.fvm/versions`, so `FVM_CACHE_PATH`/`FVM_HOME` overrides and the Windows `%LOCALAPPDATA%\fvm` default are not searched. Matching against `.dart_tool/version` is exact string equality, so a prerelease Dart is matched only by an identical prerelease. The locale catalogs still contain the removed `pubGuard.statusItem.*` keys.

## Not verified

- Visual verification in the Extension Development Host (F5) has NOT happened: the Problems row, Explain link and "Open SDK settings" dialog have not been seen in light or dark themes, with or without a matching installed SDK.
- Locale catalogs were not regenerated; `extension/scripts/generate_translations.py` is a publish-time step. New keys `pubGuard.explain.openSettings`, `pubGuard.explain.noMatchingSdk`, `problem.pubSkipped` and `problem.explainPubSkip` are English-only in translated locales until then.
- The SDK search was exercised only against an injected fake filesystem, not a real Windows FVM install.

## Finish Report (2026-12-01)

Addendum covering the SDK search hardening and the "Use this SDK for the workspace" action.

### Changes

- SDK search: candidates now include `FVM_CACHE_PATH/versions`, `FVM_HOME/versions` and the Windows default `%LOCALAPPDATA%\fvm\versions`, in addition to the home-directory defaults. Environment values are injected through `SdkSearchEnv`; joins use the target platform's path rules so Windows layouts are tested on any host.
- Relabel: an SDK found through the `flutter` on PATH now carries source `flutterPath` (new `pubGuard.source.flutterPath` key, "flutter on PATH") instead of `fvm`. The union was widened in `ResolvedDart`, `GuardSdkSource` and `sourceLabel`; all consumers compile, and none treat `flutterPath` as a bare PATH tool.
- Prerelease matching deliberately NOT loosened. pub compares `.dart_tool/version` verbatim, so treating `3.9.0-dev` as `3.9.0` would let pub re-resolve and rewrite `pubspec.lock`, defeating the guard. SemVer `+build` metadata is also left exact, because no trivially safe equivalence exists. The decision is documented at `sdkVersionMatches` and covered by a test.
- New action: when the SDK search finds a match for a skipped folder, the Explain dialog shows a second button, "Use this SDK for the workspace". One modal confirmation names the setting and path; confirming writes `dart.flutterSdkPath` (Flutter SDK root, Flutter projects) or `dart.sdkPath` (bundled `dart-sdk` root, Dart projects) at workspace-folder scope, resets the probe cache, shows an outcome message and runs `saropaLints.packageVibrancy.scan`. Cancel does nothing; a failed write is reported as a warning. Without a match the existing "Open SDK settings" action is unchanged.
- The sequencing is `useMatchedSdk` with injected collaborators; `buildExplainModel` carries the optional `secondary` action of kind `useMatchedSdk`.

### Verification

- `npx tsc --noEmit -p .` and `npx tsc -p tsconfig.test.json` clean.
- Scoped mocha (sdk-toolchain, pub-guard-record, statusBarTooltip, sidebarToggleLabel): 134 passing.

### Not verified

- Visual verification in the Extension Development Host (F5) has NOT happened: the second dialog button, the confirmation modal and the outcome message have not been seen in light or dark themes.
- The real folder-scoped settings write (`writeFolderSdkSetting`) and the command-bound UI wiring in `pub-guard-explain.ts` are not covered by unit tests; only the injected flow is.
- Locale catalogs were not regenerated; the new keys (`pubGuard.source.flutterPath`, `pubGuard.explain.useSdk`, `pubGuard.explain.matchingSdk`, `pubGuard.useSdk.*`) are English-only in translated locales until the publish-time regeneration.
- The new search locations were exercised only against an injected fake filesystem, not a real Windows FVM install.

### Addendum: hardening review and FVM install action

#### Finding: Flutter and Dart versions were compared with each other (defect, fixed)

- Evidence 1: `packages/flutter_tools/lib/src/dart/pub.dart` in the installed Flutter SDK (`D:\tools\flutter`, 3.50.1), `_updateVersionAndPackageConfig`, writes `.dart_tool/version` as `versionFromFile.frameworkVersion`, the Flutter framework version ("Updates the .dart_tool/version file to be equal to current Flutter version").
- Evidence 2: the Dart SDK's pub (`dartdev_aot.dart.snapshot`) contains no `.dart_tool/version` string; it does contain "The Dart SDK was updated since last package resolution." and reads `generatorVersion` from `package_config.json`. So pub never writes `.dart_tool/version`, and pub's own SDK-change trigger is `generatorVersion` (a Dart version).
- Evidence 3: the FVM SDK `~/fvm/versions/3.32.8` has `version` = `3.32.8`, `bin/cache/flutter.version.json` `frameworkVersion` = `3.32.8`, and `bin/cache/dart-sdk/version` = `3.8.1`. The PATH SDK `D:\tools\flutter` has no root `version` file at all; its Flutter version (3.50.1) exists only in `bin/cache/flutter.version.json`, beside Dart 3.14.0.
- Real project `.dart_tool/version` files under `D:\src\contacts` and `D:\src\saropa_dart_utils` could not be read (permission-denied); the conclusion rests on the tool source and SDK files above.
- Consequence: `checkSdkCompatibility` compared `.dart_tool/version` (Flutter, e.g. 3.32.8) with the Dart SDK version (e.g. 3.8.1), so every Flutter project with that file was refused, and the SDK search matched it against `bin/cache/dart-sdk/version`, which can never be equal. The earlier note that "pub compares `.dart_tool/version` verbatim" was incorrect.
- Fix: project evidence is read per unit. Flutter projects (pubspec depends on `sdk: flutter`) use `.dart_tool/version` as a Flutter version and compare it with the SDK's Flutter version (`bin/cache/flutter.version.json` `frameworkVersion`, else the legacy root `version` file). Pure Dart projects ignore `.dart_tool/version` and compare `package_config.json` `generatorVersion` with the Dart SDK version. When the selected SDK's Flutter version is unknown (bare PATH `dart`, standalone Dart SDK), the Dart pair is used, then the lock constraint. The guard, `choosePubGetSdk` and `findMatchingSdk` share one selector (`selectComparison`), so they cannot disagree. A Flutter mismatch has its own reason key, `pubGuard.flutterSdkMismatch`, so the message says "Flutter x" instead of "Dart x". The recorded evidence source gains `generatorVersion`.
- Same defect class, not changed (outside the pub-guard scope): `isDartSdkTooOld` in `debug/lspResolution.ts` also reads `.dart_tool/version` as a Dart version for the LSP "SDK too old" message.

#### Review of commit 022325e4d

- Relative or quoted PATH entries could yield a relative or quoted "matched" SDK root, which "Use this SDK for the workspace" would then write to settings. PATH entries are now unquoted and relative entries dropped (`absolutePathDirs`), so a written value is always absolute.
- A rejected rescan after a successful settings write escaped as an unhandled command error. It is now caught and reported as a warning; the write still counts as applied.
- Setting scope: the write targets `ConfigurationTarget.WorkspaceFolder` for the folder containing the project, which overrides a user- or workspace-level value for that folder only (multi-root safe). A project outside any open folder is refused with a message; an unwritable settings file surfaces as the existing failure warning.
- Setting values match Dart-Code's convention: `dart.flutterSdkPath` = Flutter SDK root, `dart.sdkPath` = Dart SDK root (the folder containing `bin/dart`, here `<flutter>/bin/cache/dart-sdk`).
- Known limit, not changed: for a Flutter project that also has `dart.sdkPath` set, the extension's resolver still prefers `dart.sdkPath`, so writing `dart.flutterSdkPath` alone does not change the selected `dart`; the guard's search still finds the same match on the rescan.
- Spelling: a British spelling of "mislabeled" in an `lspResolution.ts` comment was changed to the American form.
- Tests added for the real settings wiring (`writeFolderSdkSetting` with an injected fake API: section `dart`, folder scope, key, value and `ConfigurationTarget.WorkspaceFolder`) and for the rescan command id (`VIBRANCY_SCAN_COMMAND`, moved to `pub-guard-record.ts`, asserted against `contributes.commands` in `extension/package.json`).

#### New action: Install Flutter <version> with FVM

- Offered in Explain Last Vibrancy Skip next to "Open SDK settings" only when no installed SDK matches, the project is a Flutter project, `fvm` is on PATH (existence check of `fvm`, or `fvm.exe`/`fvm.bat`/`fvm.cmd` on Windows; no spawn), and the project's exact Flutter version from `.dart_tool/version` is well formed. Not offered for Dart projects or when only a Dart version or lock constraint is known.
- One modal confirmation shows the exact command `fvm install <version>`; on confirm, a named terminal is created, shown and sent the command, then an information message says to rescan and use Explain Last Vibrancy Skip once it finishes. Cancel runs nothing.
- `buildExplainModel` takes an `ExplainExtras` object (`matchedSdkRoot`, `fvmInstallVersion`) and returns secondary action kind `installWithFvm`; the flow is `installWithFvm` with an injected confirm, terminal runner and notifier.

#### Verification

- `npx tsc --noEmit -p .` and `npx tsc -p tsconfig.test.json` clean.
- Scoped mocha (sdk-toolchain, pub-guard-record, statusBarTooltip, sidebarToggleLabel): 164 passing, 0 failing; with `compat/projectToolSpawn` added: 173 passing.

#### Not verified

- Visual verification in the Extension Development Host (F5) has NOT happened: the FVM button, its confirmation, the terminal and the follow-up message, and the Flutter mismatch wording have not been seen in light or dark themes.
- The terminal binding and the `vscode.window` dialogs in `pub-guard-explain.ts` are not unit-tested; only the injected flows are.
- A real `fvm install` was not run, and no real Flutter project's `.dart_tool/version` was read (permission-denied).
- Locale catalogs were not regenerated; new keys (`pubGuard.flutterSdkMismatch`, `pubGuard.rule.flutterSdkMismatch`, `pubGuard.projectSource.generatorVersion`, `pubGuard.explain.installWithFvm`, `pubGuard.explain.fvmInstallHint`, `pubGuard.useSdk.rescanFailed`, `pubGuard.fvmInstall.*`) are English-only in translated locales until the publish-time regeneration.

### Addendum 2: LSP SDK check, dual-setting write, dialog tests

#### Fixed: `isDartSdkTooOld` compared a Flutter version with a Dart floor

- `debug/lspResolution.ts` read `.dart_tool/version` as a Dart version and compared it with Dart 3.9. For Flutter projects that file holds the Flutter version, so Flutter 3.9 to 3.34 (Dart below 3.9) was wrongly judged new enough. For pure Dart projects pub does not write the file at all.
- It now reuses `readSdkEvidence` and `selectComparison` through the new `isProjectSdkBelow` in `sdk-toolchain.ts`: Flutter evidence is compared with the new `MIN_LSP_FLUTTER` (3.35, the first Flutter release bundling Dart 3.9), Dart evidence (`generatorVersion`) with `MIN_LSP_DART`. No evidence yields false. The module is loaded lazily inside the function because `sdk-toolchain` already imports `lspResolution`.
- The mapping Flutter 3.35 = Dart 3.9 is taken from the release history, not read from an SDK on disk in this change.
- Tests: Flutter below, at and above the floor; the units regression (Flutter 3.9.0 is old); Flutter project falling back to `generatorVersion`; pure Dart below and above; stray `.dart_tool/version` ignored in a Dart project; no evidence; missing folder. `isProjectSdkBelow` has its own unit tests.

#### Changed: "Use this SDK for the workspace" with `dart.sdkPath` set

- Dart-Code prefers `dart.sdkPath`, so for a Flutter project that also sets it, writing only `dart.flutterSdkPath` left the old dart selected. When the effective `dart.sdkPath` (folder, workspace or user level, read through the folder-scoped configuration) is non-empty, one confirmation now names both settings and both are written: `dart.flutterSdkPath` = Flutter SDK root, `dart.sdkPath` = `<flutter>/bin/cache/dart-sdk`. Otherwise behavior is unchanged. Pure Dart projects still write only `dart.sdkPath`.
- Writes are sequential; a failure on the second names that setting and skips the cache reset and rescan, and the first write stands.
- New keys: `pubGuard.useSdk.confirmBoth`, `pubGuard.useSdk.doneBoth` (English only).
- Tests: both-settings flow with order of calls, single-setting flow, Dart project, cancel, partial failure, `settingsToWrite`, `useSdkConfirmMessage`.

#### Added: dialog and terminal wiring tests

- `pub-guard-explain.ts` now routes every vscode call through an injectable `ExplainEnv` (`realEnv()` binds the real API; `explainLastSkip(env = realEnv())`). New `pub-guard-explain.test.ts` asserts: buttons per model kind, dismissed or unknown choice does nothing, `workbench.action.openSettings` receives `dart.flutterSdkPath` for Flutter and `dart.sdkPath` for Dart, `fvm install <version>` is sent exactly once to a terminal that is shown first and only after confirmation, PATH second confirmation, pub get success and failure reporting, multi-root picker, and the use-SDK writes.

#### Not verified

- Visual verification in the Extension Development Host (F5) has NOT happened: the two-setting confirmation modal and its outcome message have not been seen in light or dark themes.
- `realEnv()` (the binding to `vscode.window` and `vscode.commands`) is not unit-tested; the tests exercise the dialog logic against a fake.
- Locale catalogs were not regenerated; `pubGuard.useSdk.confirmBoth` and `pubGuard.useSdk.doneBoth` are English-only in translated locales.
- The whole suite was not run; the `out-test/test/i18n` locale-parity tests fail independently of this change.
- Scoped mocha (sdk-toolchain, pub-guard-record, pub-guard-explain, statusBarTooltip, sidebarToggleLabel, compat/projectToolSpawn, debug/lspResolution): 211 passing, 0 failing; both typechecks clean.

### Addendum 3: engine floor units, stray Flutter version file, settings rollback

#### Fixed: "Scan with latest engine" floor compared a Flutter version with a Dart floor

- `readProjectDartVersion` in `externalEngine/externalEngine.ts` read `.dart_tool/version` as a Dart version and compared it with Dart 3.11. For Flutter projects that file holds the Flutter version (for example 3.35), which is numerically above 3.11, so a Flutter project on Dart 3.5 was judged new enough.
- It now returns the major and minor of pub's `generatorVersion` through the shared `readSdkEvidence` (loaded lazily because of the `sdk-toolchain` and `lspResolution` import cycle). The caller's contract (`[major, minor]` or undefined) is unchanged.
- Behavior with no `generatorVersion`: undefined, so nothing is flagged. With no files at all this equals the previous behavior; with only a Flutter `.dart_tool/version` the previous result (the Flutter number read as Dart) is intentionally gone.
- Tests: Flutter 3.35 with generatorVersion 3.5 needs the engine; generatorVersion 3.11 with Flutter 3.41 does not; pure Dart with generatorVersion 3.8; no generatorVersion for Flutter and for pure Dart yields undefined and no flag.

#### Fixed: stray `.dart_tool/version` set `flutterVersion` for a pure Dart project

- `compat/projectFacts.ts` now sets `facts.flutterVersion` from `.dart_tool/version` only when the project's own pubspec depends on the Flutter SDK (`usesFlutterSdk(parseDepSpecs(...))`, the same detector `readProjectEvidence` uses). A missing or unparseable pubspec keeps the Flutter default, so existing behavior for those cases is unchanged. The FVM-pin branch is untouched.
- Tests: pure Dart with a stray file leaves `flutterVersion` undefined (`dartVersion` still read); a Flutter project still gets it. The existing full-project test now declares the Flutter dependency.

#### Fixed: half-applied "Use this SDK for the workspace" writes

- `useMatchedSdk` captures each setting's workspace-folder-level value before writing it (new injected `readSetting`; production binding `readFolderSdkSetting` reads `inspect().workspaceFolderValue`). When a later write fails, applied writes are restored newest first; a previously unset setting is cleared by writing undefined. The warning says nothing was changed (`pubGuard.useSdk.failedRolledBack`). If a restore fails, the warning (`pubGuard.useSdk.failedRestoreFailed`) names the setting left changed and its value. A failure on the first write keeps the existing message. Cache reset and rescan still run only on success.
- New keys, English only: `pubGuard.useSdk.failedRolledBack`, `pubGuard.useSdk.failedRestoreFailed`.
- Tests: second write fails with first restored to its prior value; prior unset cleared; restore failure gives the distinct message naming the setting; first-write failure restores nothing; success path unchanged; `readFolderSdkSetting` returns the folder-level value or undefined.

#### Not verified

- Visual verification in the Extension Development Host (F5) has NOT happened; the new warnings have not been seen.
- Locale catalogs were not regenerated; the two new `pubGuard.useSdk` keys are English-only in translated locales.
- `readFolderSdkSetting` and the `realEnv()` binding run against a fake `vscode` slice, not the real settings API; whether `inspect().workspaceFolderValue` round-trips through a real settings.json is untested.
- The whole suite was not run; the `out-test/test/i18n` locale-parity tests fail independently of this change.
