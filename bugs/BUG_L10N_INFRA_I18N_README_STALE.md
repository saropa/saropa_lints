# BUG (localization): saropa_lints: i18n README describes old behavior

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_infra_i18n_readme_stale`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_infra_i18n_readme_stale.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_infra_i18n_readme_stale.md`)
- File: `extension/scripts/i18n/README.md` (lines 24 and 52) (paths relative to `d:\src\saropa_lints`)
- Locales: all
- Severity: Low

## Summary

The README says the parity test only warns on identical values until `FAIL_ON_IDENTICAL` is set (it is `true`), and that translation goes through Google (Qwen is primary).

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 16.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
