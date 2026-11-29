# BUG (localization): saropa_lints: broad identical-to-English suppressions and narrow wrong-script coverage

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_infra_validator_suppressions_and_script_coverage`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_infra_validator_suppressions_and_script_coverage.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_infra_validator_suppressions_and_script_coverage.md`)
- File: `extension/scripts/i18n/english_allowed.json`, `verify_locales.py` (lines 119-148), `bad_translations.py` (line ~47) (paths relative to `d:\src\saropa_lints`)
- Locales: all
- Severity: Medium

## Summary

- lints 12: 365 key entries covering 465 keys, 4 namespaces wildcarded (`statusBar.tooltip.*` 50, `scanResources.*` 37, `lintsSwitch.*` 15, `statusBar.quickPick.*` 2), and 1,173 `reviewed_ok` pairs. `reviewed_ok` also skips the suspicious-label check.
- lints 13: the wrong-script check covers 12 non-Latin locales only; the blocklist has 2 entries, both `de`.

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 12, lints 13.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
