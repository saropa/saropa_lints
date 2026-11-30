"""
Release gate: refuse to release when CI on main is not green.

publish.py runs only delta tests locally, so a release could be tagged while
the full suite on GitHub was already failing. This module reads the ci.yml run
for the current origin/main commit and passes only when its ``analyze`` and
``test`` jobs both succeeded. A run that is queued, in progress or not yet
created is waited for (see ``_ci_wait``). Everything else (failed, canceled,
no run after a grace period, wait limit reached, repeated git or gh errors,
unpushed commits) refuses: an unknown state is not a green one.

Read-only: it fetches, and queries git and gh. It changes nothing.
"""

from __future__ import annotations

import time
from pathlib import Path

from scripts.modules._ci_wait import CiGateError, run_query, say, wait_for_ci
from scripts.modules._release_guard import (
    RELEASE_SUBJECT_PREFIX,
    recovery_advice,
)
from scripts.modules._utils import (
    print_error,
    print_header,
    print_info,
    print_success,
    visible_even_when_silent,
)

# Bounds the walk back over release commits so it cannot loop on odd history.
_MAX_RELEASE_COMMITS = 5


def _commit_to_check(project_dir: Path, require_current: bool) -> str:
    """Return the origin/main commit whose CI run decides this release.

    Unpushed commits are refused: the release would push and tag them although
    CI never saw them. That also stops a stale red from blocking a fix, since
    pushing the fix gets it a run of its own.

    *require_current* also refuses a local main that is behind: after remote
    sync nothing pulls again, so the release push would be rejected.
    """
    run_query(project_dir, ["git", "fetch", "origin", "main"])
    # The release commit stages everything, conflict markers included.
    if run_query(project_dir, ["git", "ls-files", "-u"]):
        raise CiGateError(
            "Unresolved merge conflicts (see `git status`). Resolve them first."
        )
    ahead = run_query(
        project_dir, ["git", "rev-list", "--count", "origin/main..HEAD"],
    )
    if ahead != "0":
        raise CiGateError(
            f"{ahead} local commit(s) are not on origin/main, so CI has not "
            "tested them. Push, wait for the ci workflow to pass, then retry."
        )
    # Without the flag, behind is fine: remote sync pulls those commits in.
    if require_current:
        behind = run_query(
            project_dir, ["git", "rev-list", "--count", "HEAD..origin/main"],
        )
        if behind != "0":
            raise CiGateError(
                f"Local main is {behind} commit(s) behind origin/main, so the "
                "release push would be rejected (Ignore will not change that). "
                f"{recovery_advice(project_dir)}"
            )
    sha = run_query(project_dir, ["git", "rev-parse", "origin/main"])
    # Re-running a half-finished publish finds its own release commit on top.
    # CI skipped it, so judge the commit underneath. ("~1", not "^": the caret
    # is an escape character in the Windows shell.)
    for _ in range(_MAX_RELEASE_COMMITS):
        subject = run_query(project_dir, ["git", "log", "-1", "--format=%s", sha])
        if not subject.startswith(RELEASE_SUBJECT_PREFIX):
            break
        sha = run_query(project_dir, ["git", "rev-parse", f"{sha}~1"])
    return sha


def _verdict_for_current_main(
    project_dir: Path, require_current: bool,
) -> tuple[str, list[str], str]:
    """Wait for CI on origin/main; return (sha, problems, run url).

    The commit is read again after a green verdict: the wait can be long, and a
    commit pushed or made meanwhile has not been judged.
    """
    started = time.monotonic()
    sha = _commit_to_check(project_dir, require_current)
    while True:
        print_info(f"Checking the ci run for commit {sha[:10]}...")
        problems, url = wait_for_ci(project_dir, sha, started)
        if problems:
            return sha, problems, url
        # Raises if local commits appeared, or (if required) main moved ahead.
        latest = _commit_to_check(project_dir, require_current)
        if latest == sha:
            return sha, problems, url
        say(f"origin/main moved to {latest[:10]}; waiting for its CI run.")
        sha = latest


@visible_even_when_silent()
def check_ci_green(
    project_dir: Path, branch: str, *, require_current: bool = False,
) -> bool:
    """True only if CI proved the code being released; prints why if not."""
    print_header("CI GATE: ANALYZE AND TEST ON MAIN")
    try:
        # ci.yml only runs on pushes to main, so no other branch has a verdict.
        if branch != "main":
            raise CiGateError(
                f"Releases are gated on CI for main, but this is '{branch}'."
            )
        sha, problems, url = _verdict_for_current_main(
            project_dir, require_current,
        )
    except CiGateError as error:
        print_error(str(error))
        return False
    for problem in problems:
        print_error(problem)
    if problems:
        return False
    print_success(f"CI analyze and test passed for {sha[:10]}: {url}")
    return True
