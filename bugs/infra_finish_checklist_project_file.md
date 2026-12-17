# BUG: The saropa_lints finish checklist has no project skill in this repo

**Status: Open**

Created: 2026-12-05
Area: Infrastructure
File: `.claude/skills/finish-saropa-lints/SKILL.md` (to be created)
Severity: Medium

---

## Summary

The global `/finish` skill (`C:\Users\craig\.claude\skills\finish\SKILL.md`) was split by project. It now holds only
the steps every project needs and calls a repo's `finish-<repo folder name>` skill for the rest. The saropa_lints variant
was removed from it. Until the `finish-saropa-lints` skill exists here, the global skill points at this note.

---

## Requested Change

1. Create `d:\src\saropa_lints\.claude\skills\finish-saropa-lints\SKILL.md` with `name: finish-saropa-lints` and a
   `description` in its frontmatter, followed by the text below, verbatim. It is a complete checklist: it replaces
   Sections 1-10 of the global skill.
2. Delete the saropa_lints fallback line in Step 0 of the global skill.
3. Close this note.

---

## saropa_lints Variant Text (verbatim)

~~~markdown
## LINTER VARIANT (saropa_lints)

### 1. Critical Note
State in chat ONLY: "This work will be reviewed by another AI." NEVER write this into the persisted finish-report file.

### 2. Scope (mandatory, first)
State whether this change touches:
- **(A)** Dart lint rules/analyzer (`lib/`, Dart `test/`, `example/`, `analysis_options*.yaml`)
- **(C)** docs/scripts only
Mark sections below `SKIPPED` if out of scope.

### 3. Deep Review + Test Audit (via `/code-review` skill)
**Review target (check FIRST):** `git diff HEAD`. If it does not cover all of the session's work (some or all already committed or pushed), review an explicit commit range instead: `<base>..HEAD`, where `<base>` is the commit before the session's first commit, plus any uncommitted work of the session. Pass the range to `/code-review`, and use the same target for the cost gate, the test audit and any changed-file list.

**Cost gate:** if the review target is trivial (≤1 changed file OR ≲40 changed lines), invoke `/code-review low`. Otherwise invoke `/code-review medium`.

**Code review:** Invoke the `/code-review` skill at the gated level. The skill handles the read-heavy diff analysis — correctness bugs, simplification/reuse opportunities, architecture compliance, and linter-specific concerns (rule file locations, overrides, heuristics, `tiers.dart` assignments, `LintImpact`, quick fixes). It reports structured findings via `ReportFindings`. Do NOT pass `--fix` — the main loop decides which findings to act on.

**Test audit (separate — feeds Section 4A):** After code-review completes, run the test audit independently. **Grep FIRST, read second.** Grep Dart `test/` for modified basenames, rule names, message strings, severity levels, or branch conditions; READ only the test files that match. For each matched test file, list it and whether the change breaks an assertion (naming which).

Then ACT on the code-review findings in the main loop: apply the fixes; if out-of-scope smells were flagged, STOP and report per **Refactoring**; carry the test audit into Section 4.

### 4. Testing Validation
**A. Act on the Section 3 test audit (MANDATORY)**
1. **Open the flagged test files** from the subagent's audit. Do NOT re-grep `test/` — the audit already did.
2. **Update test assertions** to pin NEW behavior. Do not delete/comment out.
3. **Run affected tests.** Run only the test files covering touched files, listed by path; never a whole suite, folder or test group. State command and result.
4. **Banned justifications for skipping:** "no testable behavior changed", "only message tweak", "rule config only".
**B. Write/extend tests**: Write Dart unit tests for new behavior (include false-positive guards).

### 5. Extension Localization (l10n) Validation
*MANDATORY if scope (B) VS Code extension is touched.*
**A. User-facing string audit:**
- **Localize:** Visible HTML text, labels, empty-states. Use `l10n('namespace.key')`.
- **Leave literal:** `console.*`, identifiers, CSS, URLs.
- **Reverse audit:** Remove dev strings from `en.json`.
**B. Catalog regeneration:** Run `py -3 extension\scripts\generate_translations.py`.
**C. Coverage gate:** Confirm 0 missing locales. State missing count.

### 6. Project Internal & Tracking
- Update CHANGELOG, README (rule counts), pubspec, and TODOs. Remove completed lint entries from Roadmap.
- **Bug-report archival (MANDATORY for `bugs/*.md` fixes):**
  1. Set `Status: Fixed` inside the bug file.
  2. `git mv bugs/<file>.md plans/history/<yyyy.mm>/<yyyy.mm.dd>/<file>.md` (match existing dotted-date siblings).
  3. Grep and repoint `bugs/<file>.md` references to the new `plans/history/...` path.
  4. Commit must include: `Closes bug: plans/history/.../<file>.md`.
  5. State explicitly in chat: `Bug archived: ...` or mark `SKIPPED [NO-BUG-FIXED]`.

### 7. Persist Finish Report (Mandatory, before commit)
Write a durable engineering record.
- **Voice:** 3rd person, objective.
- **Banned Voice:** "mine", "this turn", "the user asked". No chat transcripts.
- **Case A (Closes Bug or `plans/**/*.md`):** Append report under `## Finish Report (<yyyy-mm-dd>)`.
  - **Plan Move:** If FULLY complete, `git mv <plan>.md plans/history/<yyyy.mm>/<yyyy.mm.dd>/<plan>.md` and repoint refs. If PARTIALLY complete, split remaining items into NEW `<plan>_<remaining>.md`, then move original to history.
- **Case B (Closes nothing):** CREATE `plans/history/<yyyy.mm>/<yyyy.mm.dd>/<task-slug>.md`. Start with 2-sentence objective defect summary, then report.

### 8. Manual Test Handoff (MANDATORY, Addressed to USER)
Immediately before every Section 9 gate call, output the block below. A message containing `## Handoff reflection` MUST end with that call.
**`## What to test`**: Walkthrough to verify changes (e.g., snippet to add to `example/`, analyzer run).
**`## False-positive guards`**: Name nearby valid patterns the rule must NOT flag.
**`## Not yet verified`**: List anything partially shipped.
**`## Open questions for you`**: Re-read session. List EVERY unanswered user prompt. If none, state: "All questions answered — none outstanding."
**`## Handoff reflection`**: Answer all four, honestly and specifically — no reassurance, no glossing:
1. **Least confident about:** List 5–6 things glossed over or assumed-but-unverified in this change.
2. **If this breaks in 3 months, the most likely reason is:** Name the scaling limit or edge case most likely to fail.
3. **Unstated assumptions:** Assumptions made but never written down (architectural biases, input shape, environment).
4. **One unrequested feature:** A bleeding-edge addition worth considering next (brainstorm only — do NOT build it).

### 9. Reflection Gate (Interactive — STOP here and wait)
**ALWAYS ASK — NO EXCEPTIONS.** Every message that emits a handoff reflection, on every pass, ends with this gate, whatever the size of the change (docs-only, one-line, scripts-only included). Listing weak spots or a feature idea in prose without asking is a violation. Never skip it, never commit before the user has answered No to both, never judge it unnecessary. If there is genuinely nothing to harden or build, still ask, recommending No.

After emitting the Section 8 block, STOP and ask the user via one `AskUserQuestion` call holding TWO separate questions, each `multiSelect: false`:

1. **Harden?** — whether to address the least-confident items, unstated assumptions, and scaling risks from the handoff reflection (Section 8.1–8.3) with concrete fixes, guards, or documented constraints, not just comments.
2. **Build the unrequested feature?** — whether to build the feature brainstormed in Section 8.4 as a minimal, shippable slice.

Rules for both questions:
- Options are exactly **Yes** and **No**.
- **Each question carries a recommendation.** Decide Yes or No for this specific change, list the recommended option FIRST, and append " (Recommended)" to its label. The two recommendations are decided independently; never default both to Yes.
- The recommended option's description gives the one-line reason. Each other description says what that choice leaves undone or costs.
- The question text stands alone: name the actual weak spots (question 1) and the actual feature (question 2) from the latest reflection, in plain words.
- Commit is never an option. It always happens, after both are answered No.

**HARD STOP — do NOT emit any further output after the AskUserQuestion call. Do NOT assume the user's answer. Do NOT continue until the user has actually responded.** Once the tool returns an answer, treat it as genuine — including Yes to both. Do NOT re-ask "did you really mean that?" and do NOT treat a same-turn answer as a tool failure requiring a re-ask. If an answer is ambiguous prose, ask it with `AskUserQuestion`.

When the user responds:
- **Any Yes:** do every item answered Yes, in order (1 then 2), loop back through Sections 3–7 for the new changes, emit a fresh Section 8 block reflecting on the new work, and ask this gate again. Repeat until the user answers No to both.
- **No to both:** go to Section 10.

### 10. Commit & Finalization
- Commit task files + report. Include concise diff summary.
- **After No to both (for the latest listed items):** commit anything uncommitted, then emit the final message: the Section 8 block WITHOUT `## Handoff reflection`. It must not introduce new weak spots or unrequested features, under any heading.
- End with `# TASK IS COMPLETE` ONLY after No to both, and ONLY if the final message asks the user NOTHING (no question mark aimed at the user, no "Proceed?", no choice offered, no unresolved item under "Open questions for you"). If any question is outstanding, ask it with `AskUserQuestion` and do not print `# TASK IS COMPLETE`. Before sending, re-read the last paragraph: a question there means the banner is forbidden.
- **Banner is ALSO forbidden when any of these is true** (the banner claims the TASK is done, not that the checklist ran): (a) `## Not yet verified` lists anything; (b) the session created or left any open file in `bugs/` or an active `plans/*.md` with unresolved items or decisions; (c) a plan/proposal was archived or marked Closed while items in it remain open; (d) any test, build or visual check the work depends on was not run. In those cases end with a plain line stating what is unfinished and where it is tracked. Never print the banner "for the checklist steps" while work is outstanding.
- **Asking (hard):** every question to the user is an `AskUserQuestion` call. Never ask in prose and never print a banner announcing that an answer is pending. While work is still running, end with one plain line stating what is running. `# TASK IS COMPLETE` appears only in the final message after all selected work is done and verified.
~~~
