# Rating popup simplification

The extension's "please rate" popup was over-built: four buttons, two links inside the message, a scan threshold that grew after each deferral, and a guard against overlapping calls. The objective was a single popup, shown once, that offers the two store review pages and nothing else.

## Behavior before

- Shown after the second successful scan.
- Buttons: Rate on Marketplace, Rate on Open VSX, Not now, Don't ask again.
- The message linked to the store page and the issue tracker.
- "Not now" or closing the popup brought it back 10 scans later.
- The dismissed and deferred state was written only after an answer.

## Behavior after

- Shown once, after a successful scan. A new user now sees it at the first scan rather than the second.
- Buttons: Rate on Marketplace, Rate on Open VSX. Each opens that store's review page.
- The message names the extension from its manifest display name and has no links.
- The "shown" flag is saved before the popup appears, so an unanswered popup does not return.
- Failures are logged and never reach the scan.

## Suppression rules

The popup is not shown when any of these holds:

| Condition | Meaning |
|-----------|---------|
| `saropaLints.rate.shown` is true | The new popup already appeared. |
| `saropaLints.rate.dismissed` is true | The earlier popup was answered with a rating button or "Don't ask again". |
| `saropaLints.rate.deferred` is above 0 | The earlier popup was closed or answered "Not now". |
| `saropaLints.rate.scanCount` is 2 or more | The earlier popup appeared, answered or not. |
| `upgradePackNudge.enabled` is false | Proactive nudges are off. The shown flag is not written, so turning the setting on again still allows the popup. |

The earlier threshold was 2 in every release tag from v17.4.0 through v17.11.1.

## Files

- `extension/src/ratePrompt.ts`
- `extension/src/test/views/ratePrompt.test.ts`
- `extension/src/extension.ts` (comment only)
- `extension/src/i18n/locales/*.json` (`rate.nudge` keys)
- `extension/scripts/i18n/manual_translations.py`
- `lib/src/cli/rate_prompt.dart` (comments only)
- `test/cli/rate_prompt_test.dart`
- `CHANGELOG.md` (one bullet)

## Verification

| Check | Result |
|-------|--------|
| `npx tsc --noEmit -p .` | Passed |
| `npx tsc -p tsconfig.test.json` | Passed |
| Mocha: ratePrompt, manifestNlsVerify, runtimeLocale, baselineExplainSurface | 26 passing |
| Mocha: localeParity | Fails. All 24 translated runtime catalogs lack `rate.nudge.message`. |
| `npm run compile` | Passed, fresh `dist/extension.js` |
| `check_l10n_keys.py --check-params` | Passed, 1977 keys |
| `manual_translations.build()` | 11 sources, 24 locales, no row misalignment |
| `dart test test/cli/rate_prompt_test.dart` | All 10 tests passed |
| `dart analyze` on the changed Dart files | No issues found |

## Not verified

- No Extension Development Host run.
- No screenshot.
- The popup, its two buttons and the pages they open were not exercised in a real editor.
- Display in a non-English editor.

## Known follow-ups

- 24 locales lack `rate.nudge.message` until translated, and show the English text meanwhile. The locale parity test fails on this; CI only reports it, and the publish locale audit prompts on gaps.
- The review URL formats exist twice: as the exported constants and as strings built in the popup from the manifest.
