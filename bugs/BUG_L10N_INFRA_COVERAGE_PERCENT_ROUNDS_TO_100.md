# BUG (localization): saropa_lints: locale coverage rounds up to 100 while strings are missing

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_infra_coverage_percent_rounds_to_100`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_infra_coverage_percent_rounds_to_100.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_infra_coverage_percent_rounds_to_100.md`)
- File: `extension/scripts/i18n/generate_locales.py` (line ~719) (paths relative to `d:\src\saropa_lints`)
- Locales: `ar`, `bn`, `he`, `id`, `it`
- Severity: Medium

## Summary

`locale_coverage.json` reports 100 for locales with 1 to 3 missing strings, and the language picker badges only below 100. Its `missing: 19` for `ja` through `zh` also differs from the 9 absent keys found in the catalogs.

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 7.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
