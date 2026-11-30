# BUG: saropa_lints: Traditional Chinese resolves to Simplified, and pt/zh carry no region

Status: Fixed

Stub only. The full report and its status live in the translation hub.

- Hub ID: `saropa_lints_mt_all_region_and_script_variants_collapsed.md`
- Full report: `d:\src\saropa_translate\bugs\qa_queue\saropa_lints_mt_all_region_and_script_variants_collapsed.md`
- Severity: Medium
- Found: 2026-11-29, translation configuration audit (lints 8, lints 9)

Resolution: Traditional tags show English runtime panels; `zh-tw` manifest strings are an English copy (`package.nls.zh-tw.json`); the Portuguese prompt names Brazilian Portuguese. VS Code trims `pt-br` to `pt` and maps an OS `zh-HK`/`zh-Hant` to `zh-tw`.
