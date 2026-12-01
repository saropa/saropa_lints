# Handover: package API diff and usage contract

**For:** agents and maintainers of other Saropa packages, `saropa_dart_utils` first.
**Date:** 2026-12-01
**Plan status:** Draft, awaiting consumer answers.

## Read first

- Plan: https://github.com/saropa/saropa_lints/blob/main/plans/PLAN_package_api_diff_and_usage.md
- This file: https://github.com/saropa/saropa_lints/blob/main/plans/HANDOVER_package_api_diff_and_usage.md

## Context

`saropa_lints` ships a VS Code extension that scans a Dart or Flutter project's dependencies. It
suggests new package features by reading changelog text and searching the project for matching names.
That misses changes, adds noise and cannot say what is new to a particular user.

The plan replaces the facts underneath:

- Compare the public API of two versions of a package.
- Count, with the Dart analyzer, which of a package's APIs a project uses and where.
- Write both as versioned JSON that other tools can read, with a command-line tool to produce it.

Nothing is built. The command, files and fields named in the plan do not exist yet, so do not write
code against them. A prototype comes first and may change the schema.

## What we need from you

1. Check the proposed contract (plan section 4) against what your tool needs.
2. Answer the questions below. Correct any that rest on a wrong assumption about your repository.
3. Add your own questions.
4. Give one real example: a suggestion your tool makes today, and what data would have made it better.

Do not edit `saropa_lints` code or the plan. Do not start building a consumer yet.

## Questions for you

Our reading of `saropa_dart_utils` comes from `tool/suggest_saropa_utils.dart`,
`tool/suggest_saropa_utils_lib.dart` and its suite integration guide.

| # | Question | Our proposed answer |
|---|---|---|
| Q1 | What is the code scanning work in progress, and where is it written down? | The existing regex scanner in `tool/`; we found no written plan for more |
| Q2 | Will the scanner read files from us, or only produce its own output? | Read `usage.json` and the diff files |
| Q3 | Are versioned JSON files plus a CLI enough, or do you need a Dart library? | JSON and CLI; no dependency on `saropa_lints` or the analyzer |
| Q4 | Do you need the static type of arbitrary expressions in user code, to confirm a pattern match? | Not from this contract; type-aware detection belongs in a lint rule pack |
| Q5 | Which usage facts do you need about `saropa_dart_utils` itself? | Per API: reference counts, named arguments, file, line, column |
| Q6 | Is usage of `dart:` and Flutter SDK APIs needed (for example, hand-written code beside `String` calls)? | Flutter yes; `dart:` later |
| Q7 | Should the data say which of your utilities replaces a hand-written pattern, and who owns that table? | You own it, as you own the rule-to-symbol map; we do not copy it |
| Q8 | Should your suggestions appear in the Saropa Lints extension? In what shape? | Yes, later, as your own JSON file; shape to be agreed |
| Q9 | Is an API id of public library plus qualified name stable enough to key your data on? | Yes |
| Q10 | Which Dart SDK and `analyzer` versions must the producer run under in your repository? | Your pubspec shows Dart `>=3.13.0` and dev `analyzer ^14.7.0`, both inside our range |
| Q11 | Is a missing or stale file acceptable if you are told which command to run? | Yes; consumers never start analysis themselves |
| Q12 | Will you publish a runnable command for your scanner, so another tool can invoke it? | Add an executable in `bin/` when integration starts |

## How to answer

Either fill in the section below and commit only this file, or return the same block as text to the
person who gave you this handover. Keep one block per repository. Mark anything you have not checked
as "unverified".

```
### <repository name>, <date>, <who answered>

Answers
- Q1: agree | disagree | unknown. <answer>. Evidence: <file:line or "unverified">
- Q2: ...

Our questions
- N1: <question>. Why it blocks us: <one line>. Our preferred answer: <one line>

Example
- Today: <suggestion>
- Better with: <data>

Contract changes requested
- <field or rule>: <change and reason>
```

## Responses

None yet.

## Folding answers into the plan

The `saropa_lints` agent that receives answers will:

1. Record each response block under Responses, unaltered.
2. Verify claims about code before changing the plan.
3. Update plan section 4 for contract changes, and section 5 for new work items.
4. Answer each N question here, directly under its block.
5. Move anything needing the maintainer's decision into plan section 7, with a recommendation.
6. Change the plan status from draft only when Q1, Q2, Q3 and Q7 are answered and the maintainer
   accepts the result.
