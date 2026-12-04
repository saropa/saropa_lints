# PROPOSAL: bug reports carry runnable examples so smaller models can fix rules

**Status: Open**

Created: 2026-12-04
Type: Infrastructure
Files: `bugs/ISSUE_REPORT_GUIDE.md`, new script under `scripts/` or `bin/`

---

## Summary

A false-positive report should hold everything needed to change a rule without design work. A command should prove the report's examples.

---

## Motivation

In a review of 39 false-positive reports, none was complete enough for a small model. None gave a case that must stay reported. Several reproducers did not match what the rule checks, found by reading the source. A run would catch both.

---

## Proposed Template Requirements

1. Rule file and method to change.
2. The exact change.
3. One must-not-flag example (the false positive).
4. One must-flag example (a real hit that stays reported).
5. Examples are links to local files in the project checkout, as a relative path with a line. No web pages or repository URLs. Inline code only where no local file exists.

---

## Proposed Command

One command takes a report file, resolves its two examples, runs only the named rule on them, and prints pass or fail for each. It fails when a required part is missing.

Before the fix: the must-not-flag example is reported and the must-flag example is reported. After the fix: only the must-flag example is reported.

Whether an existing script can be extended for this was not checked.

---

## Acceptance

- The guide's bug report template lists the five requirements.
- The command exists and the guide names it.
- A report with a reproducer that does not trigger the rule fails the command.
