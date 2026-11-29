# BUG (localization): saropa_lints: 13 locales lack 9 keys and no automated step checks locale catalogs

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_infra_locale_catalogs_not_gated`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_infra_locale_catalogs_not_gated.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_infra_locale_catalogs_not_gated.md`)
- File: `scripts/modules/_extension_publish.py` (lines 237-300, 660-697) and `.github/workflows/ci.yml` (lines 280-299) (paths relative to `d:\src\saropa_lints`)
- Locales: `ja`, `ko`, `nl`, `pl`, `pt`, `ru`, `sw`, `th`, `tr`, `uk`, `ur`, `vi`, `zh` (gap); all (gates)
- Severity: High

## Summary

At HEAD 13 locales each lack 9 of 2,427 runtime keys (`debug.engine.conflictWarning`, eight `compat.card.*`); those strings show in English. Nothing automated blocks this.

- lints 2: the missing keys. The other 11 locales are complete and `package.nls` is complete in all 24.
- lints 3: CI runs only English-side key checks. `verify_locales.py`, `bad_translations.py --check`, the mocha parity test and the Python tests are in no workflow, hook or publish module.
- lints 4: both CI l10n checks skip `Release v...` pushes, and neither `publish.yml` nor `scripts/` calls them, although the job comment says publish mirrors CI.
- lints 5: the one publish locale gate (`--mode audit`) can be ignored interactively, omits `--fail-on-stale`, and reads the git-ignored `.cache`, so the result depends on the machine.
- lints 6: publish-existing-VSIX mode runs no locale audit.

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 2, lints 3, lints 4, lints 5, lints 6.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
