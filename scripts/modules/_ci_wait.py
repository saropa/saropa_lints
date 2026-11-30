"""
Wait for the ci.yml run of one commit and judge its gated jobs.

Split from ``_ci_gate`` (which picks the commit). Read-only.
"""

from __future__ import annotations

import json
import time
from pathlib import Path

from scripts.modules._utils import get_shell_mode, log_write, safe_run

# Only these ci.yml jobs gate a release. Others are ignored on purpose:
# test-macos, for one, is often canceled for lack of a GitHub runner.
GATED_JOBS = ("analyze", "test")

# Seconds between polls: the test job takes minutes, so faster polling only
# adds noise and API calls.
_POLL_S = 20

# GitHub creates the run a little after a push; past this, none is coming.
_APPEAR_GRACE_S = 5 * 60

# Upper bound on the whole wait. Far above a normal run so that a slow runner
# queue does not trip it, but a stuck run cannot hold the publish forever.
_WAIT_LIMIT_S = 60 * 60

# Consecutive failures of one query before refusing. A long wait makes many
# calls, and one network blip must not end it.
_MAX_QUERY_FAILURES = 3


class CiGateError(Exception):
    """CI state could not be shown to be green; the message says why."""


def say(message: str) -> None:
    """Print at every output level, and mirror to the log.

    --output-level mutes print_*, which would make a long wait look hung.
    """
    print(f"  {message}", flush=True)
    log_write(f"  {message}")


def run_query(project_dir: Path, cmd: list[str], parse=str.strip):
    """Run a read-only git or gh query; a persistent failure refuses."""
    for attempt in range(1, _MAX_QUERY_FAILURES + 1):
        result = safe_run(
            cmd, cwd=project_dir, capture_output=True, text=True,
            shell=get_shell_mode(), encoding="utf-8", errors="replace",
        )
        if result.returncode != 0:
            detail = (
                f"failed (exit {result.returncode}). "
                f"{(result.stderr or '').strip()}"
            )
        else:
            try:
                return parse(result.stdout)
            except json.JSONDecodeError:
                detail = "returned unreadable output."
        message = f"`{' '.join(cmd)}` {detail}"
        if attempt < _MAX_QUERY_FAILURES:
            say(
                f"Query failed ({attempt} of {_MAX_QUERY_FAILURES}), "
                f"trying again: {message}"
            )
            time.sleep(_POLL_S)
    raise CiGateError(f"Could not check CI: {message}")


def _latest_run(project_dir: Path, sha: str) -> dict | None:
    """Return the newest push run of ci.yml on main for *sha*, if any."""
    # --event=push: a pull_request run tests a branch head, not main.
    runs = run_query(project_dir, [
        "gh", "run", "list", "--workflow=ci.yml", "--branch=main",
        "--event=push", f"--commit={sha}", "--limit=1",
        "--json=databaseId,url",
    ], json.loads)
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
    view = run_query(project_dir, [
        "gh", "run", "view", str(run["databaseId"]), "--json=status,jobs",
    ], json.loads)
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


def wait_for_ci(
    project_dir: Path, sha: str, started: float,
) -> tuple[list[str], str]:
    """Poll until CI has a verdict for *sha*; return (problems, run url).

    *started* is when the gate began waiting, so the overall limit spans newer
    commits too. KeyboardInterrupt is left for the caller's menu.
    """
    # Per commit: a newer commit's run needs its own time to appear.
    sha_started = time.monotonic()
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
        elif time.monotonic() - sha_started < _APPEAR_GRACE_S:
            status = (
                "Waiting for the ci run to appear, elapsed "
                f"{_format_elapsed(elapsed)}"
            )
        else:
            raise CiGateError(
                f"No ci run on main for commit {sha[:10]} after "
                f"{_format_elapsed(time.monotonic() - sha_started)}."
            )
        # Said once, on the first poll that actually has to wait.
        if not announced:
            announced = True
            say("Waiting for CI. Press Ctrl+C to choose Retry / Ignore / Abort.")
        say(status)
        time.sleep(_POLL_S)
