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
