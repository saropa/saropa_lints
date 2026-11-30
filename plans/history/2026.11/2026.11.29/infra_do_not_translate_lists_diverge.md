# BUG: saropa_lints: five do-not-translate lists with different contents

Status: Fixed

Stub only. The full report and its status live in the translation hub.

- Hub ID: `saropa_lints_mt_all_do_not_translate_lists_diverge.md`
- Full report: `d:\src\saropa_translate\bugs\qa_queue\saropa_lints_mt_all_do_not_translate_lists_diverge.md`
- Severity: Medium
- Found: 2026-11-29, translation configuration audit (lints 11)

Resolution: one shared list, `extension/scripts/i18n/do_not_translate.json`. "Project Map" is not a do-not-translate term; it stays translatable.
