# BUG (localization): saropa_lints: Traditional Chinese resolves to Simplified, and pt/zh carry no region

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_mt_all_region_and_script_variants_collapsed`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_mt_all_region_and_script_variants_collapsed.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_mt_all_region_and_script_variants_collapsed.md`)
- File: `extension/src/i18n/runtime.ts` (lines 92-104) and `extension/scripts/i18n/qwen_engine.py` (line 126) (paths relative to `d:\src\saropa_lints`)
- Locales: `zh`, `pt`
- Severity: Medium

## Summary

- lints 8: `zh-tw`, `zh-hk`, `zh-hant` resolve to the Simplified `zh` catalog.
- lints 9: `pt` and `zh` catalogs carry no region and the prompt says "Portuguese" with no variant. The VS Code manifest fallback from `pt-br`/`zh-tw` to these files is unverified.

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 8, lints 9.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
