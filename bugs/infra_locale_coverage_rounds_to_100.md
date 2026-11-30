# BUG: saropa_lints: locale coverage rounds up to 100 while strings are missing

Stub only. The full report and its status live in the translation hub.

- Hub ID: `saropa_lints_infra_coverage_percent_rounds_to_100.md`
- Full report: `d:\src\saropa_translate\bugs\qa_queue\saropa_lints_infra_coverage_percent_rounds_to_100.md`
- Severity: Medium
- Found: 2026-11-29, translation configuration audit (lints 7)

Open: the code rounds down, but the committed locale_coverage.json is not regenerated and still shows 100 for ar, bn, he, id and it.
