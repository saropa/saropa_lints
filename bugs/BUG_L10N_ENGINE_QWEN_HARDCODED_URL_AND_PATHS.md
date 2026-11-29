# BUG (localization): saropa_lints: hard-coded Ollama URL, model options and machine paths

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_engine_qwen_hardcoded_url_and_paths`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_engine_qwen_hardcoded_url_and_paths.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_engine_qwen_hardcoded_url_and_paths.md`)
- File: `extension/scripts/i18n/qwen_engine.py` (71, 1182-1183), `semantic_check.py` (30), `bad_translations.py`, `nllb_engine.py` (235-252) (paths relative to `d:\src\saropa_lints`)
- Locales: all
- Severity: Low

## Summary

- lints 14: the Ollama URL is written twice and `OLLAMA_HOST` is not read; `num_ctx` 2048 and temperature 0.1 are literals (longest English string 535 characters).
- lints 15: `bad_translations --out` defaults to `D:\tmp\bad_translations.json`; the NLLB directory defaults to `<drive>\tools\meta_nllb` and is persisted in `.cache\nllb_config.txt`.

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 14, lints 15.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
