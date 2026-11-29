# BUG (localization): saropa_lints: five do-not-translate lists with different contents

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_mt_all_do_not_translate_lists_diverge`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_mt_all_do_not_translate_lists_diverge.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_mt_all_do_not_translate_lists_diverge.md`)
- File: `extension/scripts/i18n/mt_fallback.py`, `dictionaries.py`, `verify_locales.py`, `check_locale_garbage.py`, `english_allowed.json` (paths relative to `d:\src\saropa_lints`)
- Locales: all
- Severity: Medium

## Summary

MT shield 26 terms, `DO_NOT_TRANSLATE` 20 strings, `PRODUCT_NAMES` 2 (Python and TypeScript copies), `english_allowed.json`, `PROTECTED_TOKENS`. Only the 2 product names are enforced on output. Not shielded: JSON (50 English strings), Project Map (10), Ollama (5), Markdown (3), Saropa Log Capture (1).

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 11.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
