# BUG (localization): saropa_lints: the VSIX ships test and UX build output

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_infra_vsix_ships_test_build_output`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_infra_vsix_ships_test_build_output.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_infra_vsix_ships_test_build_output.md`)
- File: `extension/.vscodeignore` (line 4) (paths relative to `d:\src\saropa_lints`)
- Locales: all
- Severity: High

## Summary

`.vscodeignore` excludes `out/**` but not `out-test/`, `out-ux/`, `.pytest_cache` or `.watcher.log`. The local `saropa-lints-17.11.0.vsix` has 1,064 entries: 697 `out-test`, 303 `out-ux`, including two extra copies of all 25 runtime catalogs. `package.json` is at 17.11.9; a VSIX of that version was not listed.

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): lints 1.

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
