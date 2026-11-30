"""
Release gate: refuse to release when CI on main is not green.

publish.py runs only delta tests locally, so a release could be tagged while
the full suite on GitHub was already failing. This module reads the ci.yml run
for the current origin/main commit and passes only when its ``analyze`` and
``test`` jobs both succeeded. A run that is queued, in progress or not yet
created is waited for, so nobody has to babysit it. Everything else (failed,
canceled, no run after a grace period, wait limit reached, git or gh error,
unpushed commits) refuses: an unknown state is not a green one.

Read-only: it fetches, and queries git and gh. It changes nothing.
"""

from __future__ import annotations

import json
import time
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

# Seconds between polls: the test job takes minutes, so faster polling only
# adds noise and API calls.
_POLL_S = 20

# GitHub creates the run a little after a push; past this, none is coming.
_APPEAR_GRACE_S = 5 * 60

# Upper bound on the whole wait. Far above a normal run so that a slow runner
# queue does not trip it, but a stuck run cannot hold the publish forever.
_WAIT_LIMIT_S = 60 * 60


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


def _latest_run(project_dir: Path, sha: str) -> dict | None:
    """Return the newest push run of ci.yml on main for *sha*, if any."""
    # --event=push: a pull_request run tests a branch head, not main.
    runs = _run_json(project_dir, [
        "gh", "run", "list", "--workflow=ci.yml", "--branch=main",
        "--event=push", f"--commit={sha}", "--limit=1",
        "--json=databaseId,url",
    ])
    return runs[0] if runs else None


def evaluate_jobs(
    jobs: list[dict], url: str, run_done: bool,
) -> tuple[list[str], list[dict]]:
    """Split the gated jobs into (final problems, jobs still worth waiting for).

    Both lists empty means green. Judged per job, not per run, so an ignored
    job that is canceled or still queued neither blocks nor delays the release.
    """
    by_name = {job.get("name"): job for job in jobs}
    problems: list[str] = []
    pending: list[dict] = []
    for name in GATED_JOBS:
        job = by_name.get(name)
        if job is not None and job.get("status") == "completed":
            if job.get("conclusion") != "success":
                # Canceled, skipped and timed out prove nothing either.
                problems.append(
                    f"CI job '{name}' concluded '{job.get('conclusion')}': "
                    f"{job.get('url') or url}"
                )
        elif not run_done:
            # A job can be absent until GitHub schedules it, so while the run
            # is alive "missing" only means "not yet".
            pending.append(job or {"name": name, "status": "not started"})
        else:
            # A renamed or removed job must not silently disable the gate.
            problems.append(
                f"CI job '{name}' did not finish in the completed run: {url}"
            )
    return problems, pending


def _format_elapsed(seconds: float) -> str:
    """Format a duration as '4m 05s'."""
    minutes, secs = divmod(int(seconds), 60)
    return f"{minutes}m {secs:02d}s"


def _describe_job(job: dict) -> str:
    """Name a pending job with its running step, or its status if none."""
    # The step list arrives with the job query, so this costs no extra call.
    for step in job.get("steps") or []:
        if step.get("status") == "in_progress":
            return f"{job.get('name')}: {step.get('name')}"
    return f"{job.get('name')}: {job.get('status')}"


def _progress_line(pending: list[dict], elapsed: float) -> str:
    """One progress report: gated jobs done, percent, elapsed, current steps."""
    total = len(GATED_JOBS)
    done = total - len(pending)
    current = "; ".join(_describe_job(job) for job in pending)
    # Elapsed only: the remaining time is not knowable, so none is guessed.
    return (
        f"CI jobs done {done} of {total} ({done * 100 // total}%), "
        f"elapsed {_format_elapsed(elapsed)} - {current}"
    )


def _poll_once(
    project_dir: Path, run: dict, elapsed: float,
) -> tuple[list[str], list[dict]]:
    """Query the run's jobs once; refuse if still unfinished past the limit."""
    view = _run_json(project_dir, [
        "gh", "run", "view", str(run["databaseId"]), "--json=status,jobs",
    ])
    problems, pending = evaluate_jobs(
        view.get("jobs", []), run["url"], view.get("status") == "completed",
    )
    # A failure already found is reported as itself, not as a timeout.
    if pending and not problems and elapsed >= _WAIT_LIMIT_S:
        names = ", ".join(str(job.get("name")) for job in pending)
        raise CiGateError(
            f"Gave up after {_format_elapsed(elapsed)}; CI job(s) {names} "
            f"still not finished: {run['url']}"
        )
    return problems, pending


def _wait_for_ci(project_dir: Path, sha: str) -> tuple[list[str], str]:
    """Poll until CI has a verdict for *sha*; return (problems, run url).

    A failed gated job returns at once, without waiting for the other one.
    KeyboardInterrupt is deliberately not caught: the caller turns Ctrl+C into
    the Retry / Ignore / Abort choice.
    """
    started = time.monotonic()
    run: dict | None = None
    announced = False
    while True:
        elapsed = time.monotonic() - started
        run = run or _latest_run(project_dir, sha)
        if run is not None:
            problems, pending = _poll_once(project_dir, run, elapsed)
            if problems or not pending:
                return problems, run["url"]
            status = _progress_line(pending, elapsed)
        elif elapsed < _APPEAR_GRACE_S:
            status = (
                "Waiting for the ci run to appear, elapsed "
                f"{_format_elapsed(elapsed)}"
            )
        else:
            raise CiGateError(
                f"No ci run on main for commit {sha[:10]} after "
                f"{_format_elapsed(elapsed)}."
            )
        # Said once, on the first poll that actually has to wait.
        if not announced:
            announced = True
            print_info(
                "Waiting for CI. Press Ctrl+C to choose Retry / Ignore / Abort."
            )
        print_info(status)
        time.sleep(_POLL_S)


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
        problems, url = _wait_for_ci(project_dir, sha)
    except CiGateError as error:
        print_error(str(error))
        return False
    for problem in problems:
        print_error(problem)
    if problems:
        return False
    print_success(f"CI analyze and test passed for {sha[:10]}: {url}")
    return True
