# BUG: saropa_lints: Traditional Chinese resolves to Simplified, and pt/zh carry no region

Stub only. The full report and its status live in the translation hub.

- Hub ID: `saropa_lints_mt_all_region_and_script_variants_collapsed.md`
- Full report: `d:\src\saropa_translate\bugs\qa_queue\saropa_lints_mt_all_region_and_script_variants_collapsed.md`
- Severity: Medium
- Found: 2026-11-29, translation configuration audit (lints 8, lints 9)

Open: for zh-tw the manifest strings are still Simplified Chinese. Runtime panels fall back to English and the pt prompt names Brazilian Portuguese.
