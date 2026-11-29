# BUG (localization): saropa_lints: most provenance records are gone and the first cause is unknown

Filed by saropa_translate, the translation hub (ruling D35). The full report, its evidence and
its status live there; this file only points at it.

- Hub ID: `saropa_lints_infra_provenance_entries_lost_cause_unknown`
- Full report: https://github.com/saropa/saropa_translate/blob/main/bugs/saropa_lints_infra_provenance_entries_lost_cause_unknown.md
  (on the PC: `D:\src\saropa_translate\bugs\saropa_lints_infra_provenance_entries_lost_cause_unknown.md`)
- File: `extension/scripts/i18n/.cache/mt_provenance.json` (git-ignored data file) (paths relative to `d:\src\saropa_lints`)
- Locales: all
- Severity: Critical

## Summary

`mt_provenance.json` holds 352 entries. 240 of them are dummy keys of `test_parallel_prefetch.py` (re-counted by key hash for this report: 240 of 352). `mt_strings.json` is 17.6 MB. Plan section 0 records about 90,000 entries on 2026-11-20; what that figure counted is unverified. What first destroyed the entries is unverified.

Audit identifiers covered (`reports/config_audit_2026-11-29.md`): S0-L2 (plan section 0 status).

Status is kept only in the full report. When this is fixed here, add the fixing commit to the
full report so the hub can close it.
