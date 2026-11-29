# BUG (localization): saropa_lints: manifest strings that cannot be translated, and a translated key nothing uses

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_infra_manifest_literals_and_orphan_nls_key`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_infra_manifest_literals_and_orphan_nls_key.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_infra_manifest_literals_and_orphan_nls_key.md`)
- File: `extension/package.json` and `extension/package.nls.json` (line 32) (paths relative to `d:\src\saropa_lints`)
- Locales: all
- Severity: Medium

## Summary

- lints 10: 18 contributed manifest strings are literal English instead of `%key%` (3 titles, 3 descriptions, 7 `markdownDescription`, 5 `enumDescriptions`; re-counted 18).
- lints 17: `command.toggleSeverityInline.title` is not referenced by `package.json` but is translated in 24 files.

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 10, lints 17.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
