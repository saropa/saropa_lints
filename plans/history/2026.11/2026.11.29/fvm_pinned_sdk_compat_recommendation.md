# Fix: compatibility card recommended a release the FVM-pinned Dart cannot run

- **Reported:** 2026-11-29, from an external project (FVM pin Flutter 3.32.8 = Dart 3.8.1, global Flutter 3.50.1 = Dart 3.14.0).
- **Symptom:** "saropa_lints 17.11.0 is the newest release and works with this project" although 17.11.0 needs Dart >=3.11.0.
- **Root cause (traced):** `readProjectFacts` (`extension/src/compat/projectFacts.ts`) took the Dart version from `.dart_tool/package_config.json` `generatorVersion`, which records the SDK that last ran `pub get`, not the pinned SDK. `recommend` also filtered only on that SDK and ignored the pubspec `environment: sdk:` floor.

## Changes

- `extension/src/compat/fvmPin.ts` (new): finds `.fvmrc` / `.fvm/` above the project, stopping at the home folder. It resolves the installed SDK through `.fvm/flutter_sdk`, then the FVM cache (`FVM_CACHE_PATH`, `FVM_HOME`, `%LOCALAPPDATA%\fvm` on Windows, `~/fvm` on all platforms, plus the XDG cache path on Linux). It reads Dart from `<sdk>/bin/cache/dart-sdk/version`.
- `extension/src/compat/pinResolution.ts` (new): compares `generatorVersion`, `flutterRoot` (after resolving links) and `.dart_tool/version` against the pin.
- `projectFacts.ts`: with a pin, the SDK facts come from the pinned SDK. The facts gain `fvm` (pinned, installed, mismatch) and `minDartVersion` (the pubspec floor).
- `recommend.ts`: a pinned SDK that is not installed returns `pinNotInstalled`, and a resolution mismatch returns `pinMismatch`. Both route `none` with no upgrade advice. The dependency route filters on the lower of the installed Dart and the pubspec floor.
- `compatCardHtml.ts`: a pin problem shows as a warning and disables Apply and Preview. `factSources.ts` links the SDK rows to the pin file.
- `compat/projectTool.ts` (new) and `setup.ts` `runProjectToolAsync` run `pub get` and `dart run` with the project's SDK. A pinned SDK that is not installed refuses instead of falling back to PATH. These paths now use it: `resolveDependencies` (Apply, Enable, upgrade), write_config (Enable, Initialize config, Set tier), Create baseline and `solverProbe`.
- `views/ruleCountCliRunner.ts`: the Welcome, About and rules-dashboard rule count uses the project's SDK. It is skipped when `guardPubCommand` says `dart run` could rewrite the lock (`record: false` added to `GuardOptions`).
- Decision for a pinned SDK that is not installed: report the Flutter version from the numeric pin, report Dart as unknown, give no advice, and never fall back to PATH or `.dart_tool/`.

## Follow-up: remaining PATH `dart run` sites

- `compat/projectTool.ts`: `projectToolSpawn` (user-started runs) and `autoProjectToolSpawn` (runs nobody clicked) turn `resolveProjectTool` into spawn arguments. A bare PATH tool keeps the caller's shell choice, so unpinned projects spawn as before. `autoProjectToolSpawn` also runs `guardPubCommand` (not recorded) in a pinned project and refuses with `compat.sdk.autoRunSkipped` when `dart run` would re-resolve and rewrite `pubspec.lock`.
- `setup.ts`: `runProjectTool` (sync, for the composite scaffold and cross-file), `refused` on `runProjectToolAsync` results, and `showToolRefusal`, which shows the reason as its own error instead of inside a truncated failure toast.
- User-started sites now on the project SDK: composite scaffold, the 4 cross-file commands, Find / Fix stale ignores, Check Accepted Findings, Explain Baseline, Audit, Project Health, Project Map report cards, Code Health (project vibrancy), and the Package Vibrancy `flutter pub get` / `flutter test` / guarded `dart pub` queries (`flutter-cli.ts`, which now also reaches the FVM cache).
- Automatic sites: scan on save (`scanOnSaveRunner.ts`), the scan daemon (`scanDaemonManager.ts` vets each new spawn; a refusal is not a crash and never feeds the respawn backoff; `listFiles` passes the refusal to `baselineScanRunner.ts`) and the fast baseline scan (`fastBaselineRunner.ts`). A refusal surfaces through the existing scan-failure status bar and warning.
- Left on PATH on purpose: Scan with Latest Engine (`externalEngine`) runs `dart pub global` with a separately configured SDK and never resolves the project; the Vibrancy save task runs a user-written terminal command; `dart --version` / `flutter --version` probes cannot touch the lock.

## Tests

`extension/src/test/compat/projectToolSpawn.test.ts` covers the spawn decision (unpinned unchanged, FVM cache path, Windows quoting, refusal, the automatic-run guard). The cross-file, stale-ignore, accepted-findings and Explain Baseline suites stub the new wrappers, and the cross-file, Explain Baseline and baseline-scan suites cover a refused run. `extension/src/test/compat/fvmPin.test.ts` covers the bug report fixture, the pin lookup, the mismatch, the pubspec floor and the executable choice.

## Open

- Translations: the 9 keys from this fix and `compat.sdk.autoRunSkipped` are hand-written for all 24 runtime locales in `extension/scripts/i18n/manual_translations_fvm_pin.py` (merged by `dictionaries.py`, so a regeneration keeps them) and written to `extension/src/i18n/locales/*.json`. Unverified by native speakers.
- Visual check at F5 has not been done (compat card pin warnings; each refusal toast; scan-on-save warning in a pinned project with a stale lock).

## Finish Report (2026-11-29)

Scope: commits 2a4cb164c, 1f868668d and fe88e700a (VS Code extension).

### Defects found in review and fixed

- `compat/fvmPin.ts` `findPinDir`: the home-folder guard compared paths case-sensitively. On Windows a lower-case drive letter from VS Code did not match `os.homedir()`, so FVM's global `~/.fvm` could read as a project pin. The comparison is now case-insensitive on Windows.
- `compat/projectFacts.ts` `readSdkFacts`: with an uninstalled pin and a numeric release, the `meta` pin was derived from the PATH Flutter. No `meta` pin is reported in that case.
- `scanOnSave/scanDaemonManager.ts`: `dispose()` during the awaited SDK vetting was followed by a daemon spawn that nothing disposed. The pending spawn is now abandoned.

### Found and not fixed

- `setup.ts`: Enable, Initialize config, Set tier, Create baseline and `resolveDependencies` ignore the `refused` flag, so the refusal reason appears inside a generic failure message. `resolveDependencies` can also match the refusal text as a Flutter SDK error and attempt a second, equally refused, `flutter pub get`.
- `vibrancy/services/sdk-toolchain.ts` `shellSafeCommand` quotes only on a space, so an SDK path containing `&`, `^` or parentheses without a space breaks under `cmd.exe`.
- `compat/projectTool.ts`: a Dart-Code SDK setting overrides the FVM pin for spawned commands, while the card reads its SDK facts from the pin.
- `compat/fvmPin.ts`: a cache location set only through FVM's own configuration file is not read.
- `vibrancy/services/flutter-cli.ts`: `planPubGet` resolves without the FVM-cache step, so the PATH confirmation in `pub-guard-explain.ts` can appear although the cached pinned SDK is what runs.
- `src/test/vibrancy/services/flutter-cli.test.ts` is not listed in `tsconfig.test.json` and does not run.

### Verification

- Both TypeScript checks pass.
- Affected mocha suites (compat, scanOnSave, scanResources, audit, systemHealth and the matching views, vibrancy services and root suites): 882 passing, 0 failing.
- i18n suites: 19 passing, 41 failing on locale parity (missing, identical and echoed keys). No machine translation was run.
- Added tests: Windows home guard and uninstalled-pin `meta` pin (`test/compat/fvmPin.test.ts`), dispose during spawn vetting (`test/scanOnSave/scanDaemonManagerDispose.test.ts`).
- No Extension Development Host check was performed; the surfaces listed under Open remain unverified.
