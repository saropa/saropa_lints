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

## Not fixed (click-required PATH `dart run` sites, outside this change)

Composite scaffold (`setup.ts` sync `runInWorkspace`), cross-file, stale-ignore, accepted-findings, baseline-explain, audit, project-health, project-map and project-vibrancy CLI runners, scan-on-save, and the scan daemon all still spawn PATH `dart run`. Each needs a click or is gated by `saropaLints.enabled`.

## Tests

`extension/src/test/compat/fvmPin.test.ts` covers the bug report fixture, the pin lookup, the mismatch, the pubspec floor and the executable choice.

## Open

- The locale catalogs need regenerating for 9 new `en.json` keys: `py -3 d:\src\saropa_lints\extension\scripts\generate_translations.py`. Until then the runtime locale parity tests fail on those keys.
- Visual check at F5 has not been done.
