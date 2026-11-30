# Translation audit fixes

Review of commits `88b2138f0` and `bc71fbb97` found seven defects in the new translation safeguards: manual overrides could be replaced, deliberate cache prunes were refused, an existing `.vsix` bypassed the content allowlist, and smaller faults affected Ollama address parsing, term removal, coverage counting and Linux test runs. All seven were confirmed against the code and fixed; none of the translation, machine-translation or publish pipelines was run.

## Changes

| Defect | Change |
|---|---|
| Manual override replaced when it failed the value check | `mt_fallback.py`: a `manual` entry in any engine keyspace wins, is never pending or re-fetched, and is listed after the run when it fails a check. `--set` warns, keeps one manual entry per string; `--unset` clears every keyspace. |
| Shrink guard refused legitimate prunes | `drop_entry` is the single deliberate removal path and lowers the guard baseline. Unexplained loss is still refused. Used by both prune modes, `--purge` and `--unset`. |
| Eight Ollama process tests failed on Linux | Orphan-detection test classes patch `sys.platform` to `win32`; one test pins the POSIX result. |
| Existing `.vsix` skipped the allowlist | `existing_vsix_problem` rejects an unlisted entry or unreadable archive before any prompt. The file is not deleted. |
| Bare `::1` raised at import; path prefix dropped | `ollama_config.py` brackets a bare IPv6 address and keeps the path. |
| Terms removed as substrings | `strip_terms` (Python) and `stripTerms` (parity test) remove whole words only. |
| Defective skipped string counted twice | `LocaleStats.skipped_texts` lets coverage move it from skipped to missing. |

CI job `extension-manifest-nls` gained a blocking step that runs `manifestNlsVerify.test.js` and `runtimeLocale.test.js`.

## Hardening pass

| Weak spot | Change |
|---|---|
| Leftover same-version `.vsix` offered after a packaging failure | `publish_extension` runs the allowlist, so every upload path does. A failed `package_extension` now counts as failure even with a file on disk; after Ignore, a bad file is not offered and a clean one is announced as an earlier build. Deletions of old or rejected packages are printed. |
| `--set` value altered, outranked or replaced | The override outranks dictionary entries and skip rules and is written as set, English included. Blank or wrong-`{token}` values are not written. `--set`, every run and every audit say so. `--set` also warns on a string that is not in the English source. `--show` and the audit read overrides from any keyspace. |
| Shrink guard compared counts | The guard tracks keys. Any key lost other than through `drop_entry` refuses the save; the 50% floor is gone. A test fails on direct `pop`, `del` or `clear` of the cache or provenance. |
| `stripTerms` relied on JSON file order (found in review) | Sorted longest first, as `dnt_terms.py` does. |

Behavior change: manual entries already in the cache now outrank dictionary entries.

## Finish Report (2026-11-29)

### Test evidence

- `scripts/modules/tests`: 315 tests, all pass.
- `extension/scripts/i18n/tests`: 312 tests, one failure, `test_no_echo_flags_ship` (shipped `id` value `compat.card.source.pluginNoEntry`, a catalog defect).
- Ollama process tests with `sys.platform` preset to `linux` on Windows: 8 failures before, 0 of 44 after. Not run on a Linux machine.
- `tsc -p tsconfig.test.json` and `tsc --noEmit -p .`: pass.
- Scoped mocha `out-test/test/i18n`: 41 failures both before and after the change (locale parity against committed catalogs); passing rose from 19 to 20 with the new test.
- The two tests added to CI: 7 pass when run alone.
- `verify_locales.py` and `check_locale_garbage.py`: output identical before and after the whole-word change.
- The new CI step has not run on GitHub.

### Bug files

Archived as fixed: cache load error, VSIX build output, manifest literals, validator blind spots, i18n README.

### Open items

- Lost provenance records are not recovered; the first cause is unknown.
- The NLLB model folder default is unchanged.
- `zh-tw` manifest strings are still Simplified Chinese.
- Committed catalogs still hold defective values and lack keys. The catalog check is report-only by decision.
- "Project Map" is not in the shared do-not-translate list.
- `locale_coverage.json` is not regenerated and shows 100 for `ar`, `bn`, `he`, `id`, `it` despite missing strings.
- A clean leftover `.vsix` from an earlier build is still offered after an ignored packaging failure, and the publish prompt defaults to yes.
- The shipped-catalog checks do not know about manual overrides: one equal to English, or one dropping a listed term, can be reported there.
- `restore_placeholders` still appends missing tokens to dictionary and machine values before the guard that follows it.

### Not verified

Extension UI changes from the reviewed commits are unverified: no Extension Development Host run took place.
