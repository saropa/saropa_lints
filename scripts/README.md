# Publish Scripts

## Overview

`publish.py` is the single entry point for the saropa_lints release workflow.
It drives both the Dart package (pub.dev) and VS Code extension (Marketplace + Open VSX)
through an interactive, step-by-step pipeline.

## Usage

```bash
python scripts/publish.py
```

### Run VS Code extension locally (Extension Development Host)

```bash
python scripts/dev/run_extension_local.py
python scripts/dev/run_extension_local.py --compile-only --no-logo
```

Uses `scripts/modules/_utils` (Saropa logo, colors, progress), validates Node 18+ / npm / `dist/extension.js`,
runs `npm ci` when `extension/package-lock.json` exists, then launches VS Code (or Cursor) with
`--extensionDevelopmentPath` and **opens this repo** as the host folder (`--new-window` so the folder is not lost to an empty restored session). See `python scripts/dev/run_extension_local.py --help`.

`publish.py` has no CLI flags; it prompts for one of eight modes:

| # | Mode | What it does |
|---|------|--------------|
| 1 | Full publish | Audit, format, analyze, test, version, release, extension |
| 2 | Audit only | Tier integrity, DX checks — no publish |
| 3 | Fix doc comments | Auto-fix angle brackets and doc references |
| 4 | Skip audit | Full publish minus the audit step |
| 5 | Analyze only | Run `dart analyze`, write log, exit |
| 6 | Extension only | Package .vsix, optionally publish to stores |
| 7 | Publish existing .vsix | Publish newest `*.vsix` from project root without re-packaging |
| 8 | CI fallback playbook | Print manual release commands, URLs, and upload file paths |

## Architecture

```
publish.py                      <- thin entry point (~200 lines)
  |
  +-- modules/_publish_workflow.py   <- pipeline orchestration
  |     |
  |     +-- modules/_publish_steps.py    <- step implementations (format, test, analyze, docs)
  |     +-- modules/_ci_gate.py          <- requires green CI on main (can be ignored at the prompt)
  |     +-- modules/_ci_wait.py          <- waits for the CI run and judges its jobs
  |     +-- modules/_release_guard.py    <- keeps unchecked commits out of release push and tag
  |     +-- modules/_git_ops.py          <- git commit, tag, push, GitHub release
  |     +-- modules/_version_changelog.py <- version prompt, sync, changelog management
  |     +-- modules/_extension_publish.py <- extension build, publish, store verification
  |     +-- modules/_rule_metrics.py     <- rule/category counts, badges, coverage
  |     +-- modules/_code_comment_metrics.py <- aggregate comment-line stats (publish banner)
  |     +-- modules/_comment_coverage_report.py <- per-file worst list + scan progress bar
  |     +-- modules/_pubdev_lint.py      <- pub.dev doc-comment lint fixes
  |     +-- modules/_timing.py           <- step timer and summary
  |
  +-- modules/_audit.py             <- pre-publish audit orchestrator
  |     +-- modules/_audit_checks.py     <- individual audit checks
  |     +-- modules/_audit_dx.py         <- DX message quality checks
  |     +-- modules/_tier_integrity.py   <- tier assignment validation
  |     +-- modules/_us_spelling.py      <- American English spelling check
  |     +-- modules/_roadmap_implemented.py <- roadmap status validation
  |     +-- modules/_duplicated_messages.py <- duplicate message detection
  |
  +-- modules/_utils.py             <- colors, exit codes, output, run_command
```

## Module Responsibilities

| Module | Purpose |
|--------|---------|
| `publish.py` | Entry point: mode selection, setup, delegates to workflow |
| `_publish_workflow.py` | Pipeline orchestration: wires steps together with timing |
| `_publish_steps.py` | Low-level steps: prerequisites, format, analyze, test, docs, validation |
| `_ci_gate.py` | Release gate: ci.yml `analyze` and `test` jobs must pass on origin/main unless ignored at the prompt |
| `_ci_wait.py` | Polls the ci.yml run with progress output; retries failed git/gh queries |
| `_release_guard.py` | Refuses push or tag of commits added after the CI gate; recovery advice |
| `_git_ops.py` | Git operations: commit, push, tag, GitHub release |
| `_version_changelog.py` | Version prompting (cross-platform), semver parsing, changelog sync |
| `_extension_publish.py` | Extension: compile, package .vsix, publish, store verification |
| `_rule_metrics.py` | Rule/category counts, test coverage, roadmap summary, badge sync |
| `_pubdev_lint.py` | Detect and auto-fix pub.dev doc-comment lint issues |
| `_timing.py` | Step timing tracker with summary table |
| `_audit.py` | Pre-publish audit orchestrator |
| `_audit_checks.py` | Individual audit checks (prefix, message length, etc.) |
| `_audit_dx.py` | Developer experience message quality validation |
| `_tier_integrity.py` | Verify all rules are assigned to tiers |
| `_us_spelling.py` | American English spelling enforcement (skips `extension/scripts/i18n/` — translation tables, not US-maintained prose) |
| `_roadmap_implemented.py` | Verify roadmap status matches implementation |
| `_duplicated_messages.py` | Detect duplicate lint messages |
| `_utils.py` | Shared utilities: colors, exit codes, output helpers, run_command |

## Exit Codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | Prerequisites failed |
| 2 | Working tree check failed |
| 3 | Tests failed |
| 4 | Analysis failed |
| 5 | Changelog validation failed |
| 6 | Pre-publish validation failed |
| 7 | Publish failed |
| 8 | Git operations failed |
| 9 | GitHub release failed |
| 10 | User canceled |
| 11 | Audit failed |

## Standalone Scripts

Scripts in this directory that can run independently:

| Script | Purpose |
|--------|---------|
| `bulk_rule_metadata.py` | Bulk metadata operations |
| `export_saropa_rules_for_gap.py` | Export rules for external tools |
| `list_rules_without_fixes.py` | Query rules lacking quick fixes |
| `pubdev_snapshot.py` | `snapshot`: cache pub.dev facts for every tracked package (`reports/pubdev_snapshot.json`, gitignored, has `fetched_at`). `apply`: offline refresh of machine-derivable fields in `extension/src/vibrancy/data/known_issues.json`; status changes are only flagged. `apply` also prints per-kind flags: revived, stale (age plus a corroborating signal; pubPoints>=140 exempt), bounded-entry rechecks, replacement-target problems (404/discontinued/chain/cycle), dead-data, retracted/advisories (snapshot format 2; `advisories` fires only when latest is inside an unfixed OSV range, fixed-in-latest ones print as INFO), and stale-as-of (`--strict` exits 1; `--refresh-as-of-only-verified` withholds as_of on flagged entries). `snapshot` writes atomically (temp file + rename), keeps prior good data when a re-fetch fails, and exits 2 if any package could not be fetched; `apply` accepts format-1 and format-2 snapshots and rejects a malformed `--as-of` (exit 2). `selftest` runs built-in checks. Flags: `--dry-run`, `--only PKG`, `--concurrency`, `--retries`. Run `python scripts/dev/pubdev_snapshot.py --help` |

Historical scripts in `scripts/historical/` are not part of the build.

## Python script tests

From the repo root (no extra packages; uses `unittest`, same as CI):

```bash
python -m unittest discover -s scripts/modules/tests -t . -v
```

## Troubleshooting

**GitHub release fails with "Bad credentials":**

If `GITHUB_TOKEN` is set (even if invalid), it overrides `gh auth login`. Fix:
```powershell
$env:GITHUB_TOKEN = ""        # PowerShell
```
```bash
unset GITHUB_TOKEN             # Bash
```
Then verify: `gh auth status`
