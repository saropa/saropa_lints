"""
Keep commits the CI gate did not see out of a release push and tag.

The pre-commit gate records HEAD; push and tag then require that nothing but
release commits was added since (a manual ``git pull`` adds others). Also
words the recovery advice, which differs with what is left unpushed.
"""

from __future__ import annotations

import subprocess
from pathlib import Path

from scripts.modules._utils import (
    get_shell_mode,
    print_error,
    safe_run,
    visible_even_when_silent,
)

# Subject of the commit the publish script makes; ci.yml skips such commits.
RELEASE_SUBJECT_PREFIX = "Release v"

# HEAD at the last pre-commit gate. None: no gate ran (nothing to compare).
# "": the gate ran but HEAD could not be read, which refuses.
_approved_head: str | None = None

# `git pull --rebase --autostash` exits 0 even when restoring the stash
# conflicts, so the advice has to send the developer to look.
_PULL_THEN_PUBLISH = (
    "run `git pull --rebase --autostash`, check `git status` for conflicts "
    "(the pull reports success even when it leaves some), then publish again."
)


def _git(project_dir: Path, *args: str) -> subprocess.CompletedProcess:
    """Run one git command, capturing output."""
    return safe_run(
        ["git", *args], cwd=project_dir, capture_output=True, text=True,
        shell=get_shell_mode(), encoding="utf-8", errors="replace",
    )


def record_approved_head(project_dir: Path) -> None:
    """Remember HEAD as what the gate passed, or the developer ignored."""
    global _approved_head
    result = _git(project_dir, "rev-parse", "HEAD")
    _approved_head = result.stdout.strip() if result.returncode == 0 else ""


def recovery_advice(project_dir: Path) -> str:
    """Say how to get back to a publishable state from the current commits."""
    # Without a fetch, "unpushed" is judged against a stale origin.
    fetched = _git(project_dir, "fetch", "origin")
    head = _git(project_dir, "log", "-1", "--format=%s", "HEAD")
    unpushed = _git(
        project_dir, "log", "--format=%s", "HEAD", "--not", "--remotes=origin",
    )
    if any(r.returncode != 0 for r in (fetched, head, unpushed)):
        return (
            "Could not read git state; check `git status` and `git log` "
            "before publishing again."
        )
    subjects = unpushed.stdout.splitlines()
    if not any(s.startswith(RELEASE_SUBJECT_PREFIX) for s in subjects):
        # No unpushed release commit: a reset here would drop a real commit.
        return f"To recover, {_PULL_THEN_PUBLISH}"
    if head.stdout.startswith(RELEASE_SUBJECT_PREFIX):
        return (
            "To recover, undo the unpushed release commit with "
            f"`git reset --soft HEAD~1`, {_PULL_THEN_PUBLISH}"
        )
    # A merge or later commit sits on top, so HEAD~1 is not the right target.
    return (
        "An unpushed release commit lies under other commits (see `git log`). "
        f"Remove it by hand, then {_PULL_THEN_PUBLISH}"
    )


def release_push_problem(project_dir: Path) -> str | None:
    """Why HEAD must not be pushed or tagged, or None if it may be."""
    if _approved_head is None:
        return None
    if _approved_head:
        ancestor = _git(
            project_dir, "merge-base", "--is-ancestor", _approved_head, "HEAD",
        )
        added = _git(
            project_dir, "log", "--format=%s", f"{_approved_head}..HEAD",
        )
        if ancestor.returncode == 0 and added.returncode == 0 and all(
            s.startswith(RELEASE_SUBJECT_PREFIX)
            for s in added.stdout.splitlines()
        ):
            return None
    return (
        "HEAD has commits the CI gate did not check, so it will not be pushed "
        f"or tagged. {recovery_advice(project_dir)}"
    )


@visible_even_when_silent()
def report(problem: str) -> None:
    """Print a refusal; a silent output level must not hide why it stopped."""
    print_error(problem)
