"""
Release gate: refuse to release when CI on main is not green.

publish.py runs only delta tests locally, so a release could be tagged while
the full suite on GitHub was already failing. This module reads the ci.yml run
for the current origin/main commit and passes only when its ``analyze`` and
``test`` jobs both succeeded. Everything else (failed, still running, no run,
git or gh error, unpushed commits) refuses: an unknown state is not a green one.

Read-only: it fetches, and queries git and gh. It changes nothing.
"""

from __future__ import annotations

import json
from pathlib import Path

from scripts.modules._utils import (
    get_shell_mode,
    print_error,
    print_header,
    print_info,
    print_success,
    safe_run,
)

# Only these ci.yml jobs gate a release. Others are ignored on purpose:
# test-macos, for one, is often canceled for lack of a GitHub runner.
GATED_JOBS = ("analyze", "test")

# ci.yml skips analyze and test for commits whose message starts with this, so
# such a commit never has a verdict of its own.
_RELEASE_SUBJECT_PREFIX = "Release v"

# Bounds the walk back over release commits so it cannot loop on odd history.
_MAX_RELEASE_COMMITS = 5


class CiGateError(Exception):
    """CI state could not be shown to be green; the message says why."""


def _run(project_dir: Path, cmd: list[str]) -> str:
    """Run a read-only git or gh command and return its trimmed stdout."""
    result = safe_run(
        cmd, cwd=project_dir, capture_output=True, text=True,
        shell=get_shell_mode(), encoding="utf-8", errors="replace",
    )
    # A failed query must refuse the release, never be read as "no problem".
    if result.returncode != 0:
        detail = (result.stderr or "").strip()
        raise CiGateError(
            f"Could not check CI: `{' '.join(cmd)}` failed "
            f"(exit {result.returncode}). {detail}"
        )
    return result.stdout.strip()


def _run_json(project_dir: Path, cmd: list[str]):
    """Like _run, for gh commands that print JSON."""
    output = _run(project_dir, cmd)
    try:
        return json.loads(output)
    except json.JSONDecodeError as error:
        raise CiGateError(
            f"Could not check CI: `{' '.join(cmd)}` returned unreadable output."
        ) from error


def _commit_to_check(project_dir: Path) -> str:
    """Return the origin/main commit whose CI run decides this release.

    Unpushed commits are refused: the release would push and tag them although
    CI never saw them. That also stops a stale red from blocking a fix, since
    pushing the fix gets it a run of its own.
    """
    _run(project_dir, ["git", "fetch", "origin", "main"])
    # Being behind origin/main is fine: remote sync pulls those commits in.
    ahead = _run(
        project_dir, ["git", "rev-list", "--count", "origin/main..HEAD"],
    )
    if ahead != "0":
        raise CiGateError(
            f"{ahead} local commit(s) are not on origin/main, so CI has not "
            "tested them. Push, wait for the ci workflow to pass, then retry."
        )
    sha = _run(project_dir, ["git", "rev-parse", "origin/main"])
    # Re-running a half-finished publish finds its own release commit on top.
    # CI skipped it, so judge the commit underneath. ("~1", not "^": the caret
    # is an escape character in the Windows shell.)
    for _ in range(_MAX_RELEASE_COMMITS):
        subject = _run(project_dir, ["git", "log", "-1", "--format=%s", sha])
        if not subject.startswith(_RELEASE_SUBJECT_PREFIX):
            break
        sha = _run(project_dir, ["git", "rev-parse", f"{sha}~1"])
    return sha


def _latest_run(project_dir: Path, sha: str) -> dict:
    """Return the newest push run of ci.yml on main for *sha*."""
    # --event=push: a pull_request run tests a branch head, not main.
    runs = _run_json(project_dir, [
        "gh", "run", "list", "--workflow=ci.yml", "--branch=main",
        "--event=push", f"--commit={sha}", "--limit=1",
        "--json=databaseId,url",
    ])
    if not runs:
        raise CiGateError(
            f"No ci run on main for commit {sha[:10]}. If it was just pushed, "
            "wait for the run to appear and pass, then retry."
        )
    return runs[0]


def evaluate_jobs(jobs: list[dict], url: str) -> list[str]:
    """Return why the gated jobs are not green; an empty list means they are.

    Judged per job, not per run, so an ignored job that is canceled or still
    queued neither blocks nor delays the release.
    """
    by_name = {job.get("name"): job for job in jobs}
    failed: list[str] = []
    other: list[str] = []
    for name in GATED_JOBS:
        job = by_name.get(name)
        if job is None:
            # A renamed or removed job must not silently disable the gate.
            other.append(f"CI job '{name}' is not in the run: {url}")
        elif job.get("status") != "completed":
            other.append(
                f"CI job '{name}' has not finished "
                f"({job.get('status')}); wait and retry: {url}"
            )
        elif job.get("conclusion") != "success":
            # Canceled, skipped and timed out prove nothing either.
            failed.append(
                f"CI job '{name}' concluded '{job.get('conclusion')}': {url}"
            )
    # Real failures first: they need a fix, not just patience.
    return failed + other


def check_ci_green(project_dir: Path, branch: str) -> bool:
    """True only if CI proved the code being released; prints why if not."""
    print_header("CI GATE: ANALYZE AND TEST ON MAIN")
    try:
        # ci.yml only runs on pushes to main, so no other branch has a verdict.
        if branch != "main":
            raise CiGateError(
                f"Releases are gated on CI for main, but this is '{branch}'."
            )
        sha = _commit_to_check(project_dir)
        print_info(f"Checking the ci run for commit {sha[:10]}...")
        run = _latest_run(project_dir, sha)
        view = _run_json(project_dir, [
            "gh", "run", "view", str(run["databaseId"]), "--json=jobs",
        ])
        problems = evaluate_jobs(view.get("jobs", []), run["url"])
    except CiGateError as error:
        print_error(str(error))
        return False
    for problem in problems:
        print_error(problem)
    if problems:
        return False
    print_success(f"CI analyze and test passed for {sha[:10]}: {run['url']}")
    return True
