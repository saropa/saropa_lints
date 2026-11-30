# Extension i18n pipeline

Generates the localized files from the English sources:

| English source | Generated per locale |
|---|---|
| `extension/package.nls.json` (manifest) | `extension/package.nls.<locale>.json` |
| `extension/src/i18n/locales/en.json` (runtime) | `extension/src/i18n/locales/<locale>.json` |

Locales: `ar, bn, de, es, fa, fil, fr, he, hi, id, it, ja, ko, nl, pl, pt, ru,
sw, th, tr, uk, ur, vi, zh`.

`zh` is Simplified Chinese. A Traditional Chinese display language (`zh-tw`,
`zh-hk`, `zh-mo`, or any `zh-Hant` tag) shows the extension's panels in English.

Manifest strings for `zh-tw` come from `package.nls.zh-tw.json`, an intentional
English copy of `package.nls.json`; without it VS Code trims the locale to `zh`.
Such locales are listed in `english_manifest_locales.json`. They are never
machine translated or counted in coverage. After editing `package.nls.json`, run
`python extension/scripts/i18n/generate_locales.py --sync-english` (a copy, no
translation; every translation run does it too). The manifest check fails on
drift. VS Code maps an OS language of `zh-HK`, `zh-MO` or `zh-Hant` to `zh-tw`,
so no other copy is needed.
New Portuguese machine translations are requested as Brazilian Portuguese.

## Rules (read first)

- Translating is a separate, explicit operation. Publish and CI never translate.
- Do not hand-edit generated locale files or `locale_coverage.json`.
- A run without a working engine aborts for a locale before it would overwrite
  an existing translation with English (`--allow-english-fallback` overrides).
  Exception: a shipped value that fails the hard checks, or whose source is a
  do-not-translate term or dictionary-pinned English, is replaced with English.
  Missing keys with no translation are still written as English, so do not run
  the generator without machine translation enabled.

## Adding a string

1. Add the key to `src/i18n/locales/en.json` (runtime) or `package.nls.json`
   (manifest).
2. Generate the translations (see Translating).
3. For a manifest string, run `--sync-english` (see above).
4. Run the catalog check (see Checks) and fix what it reports.

`{name}` tokens, `$(icon)` codicons, backticked code, markdown/command links and
do-not-translate terms must match English exactly.

## Translating

From the repository root:

```bash
py -3 extension/scripts/generate_translations.py                   # all locales
py -3 extension/scripts/generate_translations.py --locales bn,de   # a subset
py -3 extension/scripts/generate_translations.py --no-commit       # no auto-commit
```

The wrapper sets `SAROPA_I18N_MACHINE_TRANSLATE=1`, runs `generate_locales.py`
and commits the files the run changed.

Engines: **Qwen on a local Ollama is primary**; Google (`deep-translator`,
`pip install -r extension/scripts/i18n/requirements.txt`) is the per-string
fallback, and the primary when Qwen is unavailable or `SAROPA_SKIP_QWEN=1`.
Curated entries in `dictionaries.py` win over both.

`--mode` (a menu is shown on a terminal when omitted):

| Mode | Translates |
|---|---|
| `gaps` | untranslated strings only |
| `upgrade` | gaps, plus Google, English and legacy entries again with Qwen |
| `all` | everything except manual overrides |
| `audit` | nothing; writes the gap and low-quality report |

Manual overrides: `generate_locales.py --set LOCALE "English" "Translation"`,
`--unset LOCALE "English"`, `--show LOCALE [FILTER]`.

A manual value outranks dictionary entries and skip rules, is written exactly as
set (English included), and is never translated again or replaced. One that is
blank or whose `{token}`s differ from English is NOT written: the string gets the
dictionary entry, the shipped value or English. One that fails another check
(do-not-translate term, leaked token) is written as set. `--set` warns about both,
and every run and audit lists them.

Remove cache entries only through `drop_entry`. A save that lost a key any other
way is refused.

### Settings

| Environment variable | Effect |
|---|---|
| `OLLAMA_HOST` | Ollama address, in any form Ollama accepts, path prefix included (default `http://localhost:11434`) |
| `SAROPA_QWEN_MODEL` | model tag, instead of the one chosen from the GPU |
| `SAROPA_QWEN_NUM_CTX` | context size |
| `SAROPA_QWEN_TEMPERATURE` | sampling temperature |
| `SAROPA_QWEN_TIMEOUT` | seconds per request (default 90) |
| `SAROPA_QWEN_PARALLEL` | parallel requests |
| `SAROPA_SKIP_QWEN=1` | use Google only |

### Cache and provenance

`.cache/mt_strings.json` (translations) and `.cache/mt_provenance.json` (which
engine produced each, or `manual`) are git-ignored and local to one machine.

- Only a missing file counts as empty. An unreadable or malformed file stops the
  run and is left untouched.
- A save is refused if the run never loaded the file, if the file changed or was
  deleted since the load, or if it lost any key other than through `drop_entry`.
- The five newest pre-save copies of each file are kept in `.cache/backups/`,
  plus up to three older ones holding keys the newer copies lack.
- A refused save exits and writes the in-memory data to
  `.cache/mt_strings.rescue.*.json` and `.cache/mt_provenance.rescue.*.json`.

## Do-not-translate terms

`do_not_translate.json` is the one list of terms that stay verbatim (case
sensitive). The MT shield, the Python checks and the TypeScript parity test all
read it. `product_names` is the subset the parity test also hard-fails on.
"Project Map" is not a do-not-translate term; it stays translatable.

## Checks

One command runs the locale catalog checks that CI (`ci.yml`, job
`extension-manifest-nls`) and the publish script run. It reads committed files
only and never translates:

```bash
npm ci --prefix extension          # once
python extension/scripts/i18n/catalog_gate.py
```

| Step | Reports |
|---|---|
| `verify-manifest-nls-keys.mjs` | unresolved `%key%`, literal manifest text, unused `package.nls.json` key, drifted English copy |
| `check_l10n_keys.py --check-params` | `l10n()` keys or parameters that do not match `en.json` |
| `verify_locales.py` | missing, extra, empty, placeholder mismatch, identical to English, suspicious short label, drifted English copy |
| `bad_translations.py --check` | leaked prompt or sentinel, loop, run-on, wrong or foreign script, dropped term, blocklisted rendering |
| `check_locale_garbage.py` | leaked prompt text, repeated characters, wrong script |
| `catalog_gate.py --stale` | `dictionaries.py` entry whose English text no longer exists |
| `unittest discover scripts/i18n/tests` | pipeline tests |
| `localeParity.test.ts` | missing keys, placeholders, identical values, MT echo, product names |

**The catalog check only reports.** Its findings, and a crash of the check
itself, are warnings: CI stays green (warning annotation) and publish continues
without a prompt. It exits 1 on findings so the callers can print the warning.
The publish script runs it before packaging and before publishing an existing
`.vsix`. An existing `.vsix` that holds files outside the runtime allowlist is
rejected before any upload and left on disk.

Two checks block, run separately from this report:

- `verify-manifest-nls-keys.mjs`: CI, and the publish script (retry or abort).
- `check_l10n_keys.py --check-params`: CI only.

Publish also runs `generate_locales.py --mode audit --fail-on-missing
--fail-on-drift --check-cognates`. The audit reads dictionaries and the local
cache, so its result differs per machine; on a failure it prompts retry, ignore
or abort.

### Allowlist (`english_allowed.json`)

| Field | Exempts |
|---|---|
| `values` | exact English values, from the identical check |
| `words` | words that do not count as untranslated English |
| `keys` | exact key names, from the identical check (no wildcards) |
| `reviewed_ok` | `{locale: [keys]}`, from the identical check only |
| `reviewed_label_ok` | `{locale: [keys]}`, from the suspicious check only |

Add a known-wrong rendering to `bad_translations_blocklist.json`, and an invented
sentence to `invented_phrases.json`. A flagged cache entry is dropped and
translated again on the next generation run; manual overrides are never dropped.

## Coverage

`generate_locales.py` (audit or translation run) writes
`src/i18n/locale_coverage.json` and the coverage block in the root `README.md`.
A string counts as missing when the dictionary and cache have no translation or
the committed catalog lacks it or holds garbage. Percentages are rounded down,
so 100 means nothing is missing. The language picker badges anything below 100.

```bash
python extension/scripts/i18n/coverage_report.py
```

## Other tools

```bash
python extension/scripts/i18n/migrate_manifest_nls.py   # move manifest text to %key%
python extension/scripts/i18n/audit_coverage.py         # writes extension/reports/i18n_coverage_report.md
```

## UI language setting

- `saropaLints.uiLanguage` is written to **User** settings from the sidebar
  picker, so saves succeed on all hosts and the same language applies in every
  workspace (product default).
- A per-workspace UI language is not implemented. It needs a product decision and
  a safe workspace-write path (workspace saves failed on some hosts with "not a
  registered configuration").
