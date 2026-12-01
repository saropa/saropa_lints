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

- SDK search: candidates now include `FVM_CACHE_PATH/versions`, `FVM_HOME/versions` and the Windows default `%LOCALAPPDATA%vmersions`, in addition to the home-directory defaults. Environment values are injected through `SdkSearchEnv`; joins use the target platform's path rules so Windows layouts are tested on any host.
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
