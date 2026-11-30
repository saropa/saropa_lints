# BUG: saropa_lints: most provenance records are gone and the first cause is unknown

Stub only. The full report and its status live in the translation hub.

- Hub ID: `saropa_lints_infra_provenance_entries_lost_cause_unknown.md`
- Full report: `d:\src\saropa_translate\bugs\qa_queue\saropa_lints_infra_provenance_entries_lost_cause_unknown.md`
- Severity: Critical
- Found: 2026-11-29, translation configuration audit (S0-L2 (plan section 0 status))

Open: the lost provenance records are not recovered and the first cause is unknown. Loads and saves are now guarded. 240 test keys were removed (352 -> 112 entries; translations unchanged). No older copy was found on D:, E:, F:, G: or the user folder. Windows shadow copies were not checked (needs elevation).
