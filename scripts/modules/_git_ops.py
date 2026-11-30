"""
Git operations for the publish workflow.

Handles branch detection, remote URL parsing, commit/push with retry,
tag creation, GitHub Actions publish trigger, and GitHub release creation.

Version:   1.0
Author:    Saropa
Copyright: (c) 2025-2026 Saropa
"""

# Commits, tags, pushes, and GitHub releases used by publish.py (retry + message cleanup).

from __future__ import annotations

import json
import re
import subprocess
import tempfile
from pathlib import Path

from scripts.modules.strip_commit_msg_trailers import strip_commit_message
from scripts.modules._extension_publish import (
    _fetch_marketplace_latest_version,
    extension_version_sync_error,
    get_extension_identity,
    set_extension_version,
)
from scripts.modules._release_guard import (
    recovery_advice,
    release_push_problem,
    report,
)
from scripts.modules._utils import (
    ExitCode,
    exit_with_error,
    hardened_env,
    is_non_interactive,
    is_windows,
    safe_input,
    safe_run,
    start_watchdog,
    Color,
    VERSION_RE as _VERSION_RE,
    extension_version_for,
    get_shell_mode,
    is_prerelease_version,
    print_colored,
    print_error,
    print_header,
    print_info,
    print_success,
    print_warning,
    run_command,
)


def get_current_branch(project_dir: Path) -> str:
    """Get the current git branch name."""
    use_shell = get_shell_mode()
    result = safe_run(
        ["git", "rev-parse", "--abbrev-ref", "HEAD"],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    return result.stdout.strip() if result.returncode == 0 else "main"


def get_remote_url(project_dir: Path) -> str:
    """Get the git remote URL."""
    use_shell = get_shell_mode()
    result = safe_run(
        ["git", "remote", "get-url", "origin"],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    return result.stdout.strip() if result.returncode == 0 else ""


def extract_repo_path(remote_url: str) -> str:
    """Extract owner/repo from git remote URL."""
    match = re.search(r"github\.com[:/](.+?)(?:\.git)?$", remote_url)
    return match.group(1) if match else "owner/repo"


def tag_exists_on_remote(project_dir: Path, tag_name: str) -> bool:
    """Check if a git tag already exists on the remote."""
    use_shell = get_shell_mode()
    result = safe_run(
        ["git", "ls-remote", "--tags", "origin", tag_name],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    return bool(result.stdout.strip())


# Path to the workflow file we ensure is committed before release (so the tag sees it).
_PUBLISH_WORKFLOW_PATH = ".github/workflows/publish.yml"


def ensure_publish_workflow_committed(
    project_dir: Path, branch: str
) -> bool:
    """Commit and push the publish workflow file if it has uncommitted changes.

    Ensures the workflow used by GitHub Actions on tag push is on the remote
    so the script never leaves you to run git add/commit/push manually.

    Returns:
        True if nothing to do or commit+push succeeded; False if push failed.
    """
    use_shell = get_shell_mode()
    workflow_path = project_dir / _PUBLISH_WORKFLOW_PATH
    if not workflow_path.exists():
        return True

    result = safe_run(
        ["git", "status", "--porcelain", "--", _PUBLISH_WORKFLOW_PATH],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if result.returncode != 0 or not result.stdout.strip():
        return True

    print_info(
        f"Uncommitted changes in {_PUBLISH_WORKFLOW_PATH}; "
        "committing and pushing..."
    )
    if (
        run_command(
            ["git", "add", _PUBLISH_WORKFLOW_PATH],
            project_dir,
            "Staging publish workflow",
        ).returncode
        != 0
    ):
        return False
    if (
        run_command(
            ["git", "commit", "-m", "chore: update publish workflow"],
            project_dir,
            "Committing publish workflow",
        ).returncode
        != 0
    ):
        return False
    if not _push_with_retry(project_dir, branch):
        return False
    print_success(f"Pushed {_PUBLISH_WORKFLOW_PATH} to origin/{branch}.")
    return True


def _read_package_json_version(pkg_path: Path) -> str | None:
    """Read semver version from a package.json file, or None if absent/unparseable."""
    if not pkg_path.exists():
        return None
    match = re.search(
        rf'"version"\s*:\s*"({_VERSION_RE})"',
        pkg_path.read_text(encoding="utf-8"),
    )
    return match.group(1) if match else None


def _verify_versions_on_disk(
    project_dir: Path, version: str,
) -> bool:
    """Assert pubspec.yaml and package.json on disk carry the expected version.

    Safety net: catches the case where the upstream version-write was
    silently skipped (e.g. the guard in apply_version_and_rename_unreleased
    compared against a stale snapshot and no-oped). Prints a status line
    for every file checked so the operator sees exactly what was verified.
    """
    # Lazy import to break circular dependency with _version_changelog
    # (_version_changelog imports tag_exists_on_remote from this module).
    from scripts.modules._version_changelog import (
        get_version_from_pubspec,
        set_version_in_pubspec,
    )

    # --- pubspec.yaml (mandatory, self-healing) ---
    pubspec_path = project_dir / "pubspec.yaml"
    try:
        actual = get_version_from_pubspec(pubspec_path)
    except ValueError as exc:
        print_error(f"Cannot read pubspec version: {exc}")
        return False

    if actual != version:
        # Self-heal (same policy as package.json below): the publish
        # script owns this field and `version` is the already-validated
        # target, so a skipped/stale upstream write is fixed in place
        # instead of dead-ending at the Retry/Abort menu — a Retry
        # cannot fix it, because nothing re-runs the write. The re-read
        # afterwards proves the write landed; if it still mismatches we
        # fail as before rather than commit a wrong version.
        set_version_in_pubspec(pubspec_path, version)
        try:
            actual = get_version_from_pubspec(pubspec_path)
        except ValueError as exc:
            print_error(f"Cannot read pubspec version after fix: {exc}")
            return False
        if actual != version:
            print_error(
                f"pubspec.yaml version mismatch: "
                f"expected {version}, found {actual}. "
                f"Auto-correction failed."
            )
            return False
        print_warning(
            f"pubspec.yaml had a stale version — auto-corrected to {version}."
        )
    print_success(f"Verified pubspec.yaml version is {version}")

    # --- extension/package.json (self-healing) ---
    # package.json uses the converted extension version (same major.minor,
    # patch = 10*P + slot), not the raw pub.dev version. The publish
    # script owns this file's version field, so a mismatch is always safe
    # to fix in-place — no need to bail and make the user retry.
    expected_ext = extension_version_for(version)
    pkg_path = project_dir / "extension" / "package.json"
    pkg_version = _read_package_json_version(pkg_path)
    if pkg_version is None:
        print_warning(
            "extension/package.json not found or has no parseable version — "
            "skipping package.json verification."
        )
    elif pkg_version != expected_ext:
        # Self-heal: write the correct version instead of failing.
        # set_extension_version() converts internally, so pass raw version.
        if set_extension_version(project_dir, version):
            print_warning(
                f"extension/package.json had {pkg_version}, "
                f"expected {expected_ext} — auto-corrected."
            )
        else:
            print_error(
                f"extension/package.json version mismatch: "
                f"expected {expected_ext}, found {pkg_version}. "
                f"Auto-correction failed."
            )
            return False
    else:
        print_success(f"Verified extension/package.json version is {expected_ext}")

    # Fail loudly before any publishing if the extension would go below the
    # Marketplace version. Reuses the existing Marketplace lookup.
    if pkg_path.exists():
        publisher, name = get_extension_identity(project_dir)
        live = (
            _fetch_marketplace_latest_version(f"{publisher}.{name}")
            if publisher and name else None
        )
        sync_err = extension_version_sync_error(
            version, _read_package_json_version(pkg_path), live,
        )
        if sync_err:
            print_error(sync_err)
            return False
    return True


def _is_head_pushed(project_dir: Path) -> bool:
    """Check whether HEAD has already been pushed to origin.

    Returns True if origin/<branch> contains HEAD's SHA — meaning an
    amend would diverge local history from the remote.

    Returns False (safe to amend) when:
    - the remote is unreachable (can't confirm it's pushed)
    - HEAD is detached (no tracking branch)
    - the branch has no upstream on origin
    This is the safe default: blocking an amend on a network failure
    would stall the publish with no self-heal path.
    """
    use_shell = get_shell_mode()
    # Get current branch name. Returns "HEAD" when detached.
    branch_result = safe_run(
        ["git", "rev-parse", "--abbrev-ref", "HEAD"],
        cwd=project_dir, capture_output=True, text=True, shell=use_shell,
    )
    if branch_result.returncode != 0:
        return False
    branch = branch_result.stdout.strip()
    # Detached HEAD has no remote branch to diverge from.
    if branch == "HEAD":
        return False
    # Check if origin/<branch> contains HEAD. Fails (returncode != 0)
    # when origin/<branch> doesn't exist or remote is unreachable.
    contains_result = safe_run(
        ["git", "merge-base", "--is-ancestor", "HEAD", f"origin/{branch}"],
        cwd=project_dir, capture_output=True, text=True, shell=use_shell,
    )
    return contains_result.returncode == 0


def _heal_committed_package_json(
    project_dir: Path,
    version: str,
    pkg_actual: str,
    expected_ext: str,
) -> bool:
    """Fix a wrong package.json version in HEAD by amending the commit.

    Called only when the committed tree has the wrong extension version.
    set_extension_version() converts the raw *version* internally, so
    pass the pub.dev version, not the already-converted form.

    Refuses to amend if HEAD has already been pushed — amending a pushed
    commit would diverge local history from the remote.
    """
    if _is_head_pushed(project_dir):
        print_error(
            f"HEAD commit has {pkg_actual} in package.json (expected "
            f"{expected_ext}), but HEAD is already pushed — cannot amend. "
            f"Fix package.json manually and create a new commit."
        )
        return False

    if not set_extension_version(project_dir, version):
        print_error(
            f"HEAD commit extension/package.json version mismatch: "
            f"expected {expected_ext}, found {pkg_actual}. "
            f"Auto-correction failed."
        )
        return False

    # Stage the corrected file, then amend HEAD to include it.
    stage_result = run_command(
        ["git", "add", "extension/package.json"],
        cwd=project_dir,
        description="Stage corrected package.json",
        allow_failure=True,
    )
    if stage_result.returncode != 0:
        print_error("git add extension/package.json failed after self-heal.")
        return False

    amend_result = run_command(
        ["git", "commit", "--amend", "--no-edit"],
        cwd=project_dir,
        description="Amend commit with corrected package.json",
        allow_failure=True,
    )
    if amend_result.returncode != 0:
        print_error(
            f"Fixed package.json on disk ({pkg_actual} → "
            f"{expected_ext}) but commit amend failed."
        )
        return False

    print_warning(
        f"HEAD commit had {pkg_actual} in package.json, "
        f"expected {expected_ext} — auto-corrected and "
        f"commit amended."
    )
    return True


def _verify_versions_in_commit(
    project_dir: Path, version: str,
) -> bool:
    """Verify HEAD commit's pubspec.yaml and package.json carry the expected version.

    Last-resort gate before tagging. Self-heals package.json mismatches
    by amending the commit (the publish script owns that field).

    **Ordering note:** this runs from ``create_git_tag`` (step 13), AFTER
    ``git_commit_and_push`` (step 12) has already pushed HEAD. The self-heal
    path in ``_heal_committed_package_json`` checks ``_is_head_pushed`` and
    refuses to amend if HEAD is on the remote — the caller must fix the
    file and create a new commit instead.
    """
    use_shell = get_shell_mode()

    # --- pubspec.yaml in the committed tree (mandatory) ---
    result = safe_run(
        ["git", "show", "HEAD:pubspec.yaml"],
        cwd=project_dir, capture_output=True, text=True, shell=use_shell,
    )
    if result.returncode != 0:
        print_error("Cannot read pubspec.yaml from HEAD commit.")
        return False

    match = re.search(
        rf"^version:\s*({_VERSION_RE})", result.stdout, re.MULTILINE,
    )
    if not match:
        print_error("No version field found in HEAD:pubspec.yaml.")
        return False

    actual = match.group(1)
    if actual != version:
        print_error(
            f"HEAD commit pubspec.yaml version mismatch: "
            f"expected {version}, found {actual}."
        )
        return False
    print_success(f"Verified HEAD:pubspec.yaml version is {version}")

    # --- extension/package.json in the committed tree ---
    result = safe_run(
        ["git", "show", "HEAD:extension/package.json"],
        cwd=project_dir, capture_output=True, text=True, shell=use_shell,
    )
    if result.returncode != 0:
        print_warning(
            "extension/package.json not found in HEAD commit — "
            "skipping package.json verification."
        )
        return True

    pkg_match = re.search(
        rf'"version"\s*:\s*"({_VERSION_RE})"', result.stdout,
    )
    if not pkg_match:
        print_warning(
            "No parseable version in HEAD:extension/package.json — "
            "skipping package.json verification."
        )
        return True

    # Compare against the converted extension version, not the raw pub.dev
    # version — package.json carries the mapped patch form.
    expected_ext = extension_version_for(version)
    pkg_actual = pkg_match.group(1)
    if pkg_actual != expected_ext:
        if not _heal_committed_package_json(
            project_dir, version, pkg_actual, expected_ext,
        ):
            return False

    print_success(
        f"Verified HEAD:extension/package.json version is {expected_ext}",
    )
    return True


def run_preflight_version_check(
    project_dir: Path, version: str,
) -> bool:
    """Visible pre-flight step: verify all version files before committing.

    Runs as its own pipeline step with a header banner so the operator
    sees the verification status prominently in the publish log. This is
    the early warning — git_commit_and_push and create_git_tag run their
    own gates as a safety net, but this step catches problems before any
    git operations begin.
    """
    print_header("PREFLIGHT: VERSION VERIFICATION")
    print_info(f"Checking all version files match {version}...")
    if not _verify_versions_on_disk(project_dir, version):
        # Only reaches here if auto-correction itself failed.
        print_error(
            "Preflight failed — auto-correction could not resolve "
            "the version mismatch above."
        )
        return False
    print_success("Preflight version check passed")
    return True


def git_commit_and_push(
    project_dir: Path, version: str, branch: str
) -> bool:
    """Step 12: Commit changes and push to remote."""
    print_header("STEP 12: COMMITTING CHANGES")

    tag_name = f"v{version}"
    use_shell = get_shell_mode()

    # Final safety net: strip any surviving "— Unreleased" suffix from
    # versioned CHANGELOG headings before staging.  The version-sync step
    # already does this, but an intermediate step (orphan recovery, manual
    # edit, retry loop) can re-introduce the suffix.  Stripping here
    # guarantees the committed changelog never carries it.
    changelog_path = project_dir / "CHANGELOG.md"
    if changelog_path.exists():
        from scripts.modules._version_changelog import strip_unreleased_suffix

        original = changelog_path.read_text(encoding="utf-8")
        cleaned = strip_unreleased_suffix(original)
        if cleaned != original:
            changelog_path.write_text(cleaned, encoding="utf-8")
            print_info(
                'Stripped residual "— Unreleased" suffix from CHANGELOG heading'
            )

    # Capture instead of run_command so git's per-file "CRLF will be replaced
    # by LF" warnings (one stderr line per touched file — dozens on a locale
    # regen) don't flood the log. They are not errors: core.autocrlf is set
    # immediately below, so the normalization is intended. Collapse them to a
    # single count line and pass through any other stderr unchanged.
    print_info("Staging changes...")
    result = safe_run(
        ["git", "add", "-A"],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if result.returncode != 0:
        if result.stderr.strip():
            print_warning(result.stderr.strip())
        print_error("Staging changes failed")
        return False

    crlf_count = 0
    other_stderr: list[str] = []
    for line in (result.stderr or "").splitlines():
        if "CRLF will be replaced by LF" in line:
            crlf_count += 1
        elif line.strip():
            other_stderr.append(line)
    if crlf_count:
        print_info(f"Normalized {crlf_count} files (CRLF -> LF)")
    for line in other_stderr:
        print_warning(line)
    print_success("Staging changes completed")

    # Gate: verify pubspec.yaml and package.json carry the target version
    # before committing. Catches the silent-skip bug in
    # apply_version_and_rename_unreleased.
    if not _verify_versions_on_disk(project_dir, version):
        return False

    # The verify step may have auto-corrected pubspec.yaml / package.json
    # AFTER the staging above, which would leave the fix out of the commit.
    # Re-stage just those two files so the healed versions are committed.
    for rel in ("pubspec.yaml", "extension/package.json"):
        if (project_dir / rel).exists():
            run_command(["git", "add", rel], project_dir, f"Re-staging {rel}")

    result = safe_run(
        ["git", "status", "--porcelain"],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )

    if result.stdout.strip():
        result = run_command(
            ["git", "commit", "-m", f"Release {tag_name}"],
            project_dir,
            f"Committing: Release {tag_name}",
        )
        if result.returncode != 0:
            return False
    else:
        print_success("No changes to commit.")
        # Ensure HEAD (commit that will be tagged) has no AI attribution
        _strip_ai_attribution_from_head(project_dir, use_shell)

    # Pushed even with nothing new to commit: after a failed push, a retry of
    # this step finds a clean tree and must not report success unpushed.
    # No rebase (max_retries=0): it would put commits that arrived after the
    # CI gate under the release tag.
    return _push_with_retry(project_dir, branch, max_retries=0)


def _strip_ai_attribution_from_head(project_dir: Path, use_shell: bool) -> None:
    """If HEAD commit message contains AI attribution, amend to remove it."""
    result = safe_run(
        ["git", "log", "-1", "--format=%B"],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if result.returncode != 0:
        return
    original = result.stdout
    stripped = strip_commit_message(original)
    if stripped == original:
        return
    with tempfile.NamedTemporaryFile(
        mode="w",
        suffix=".txt",
        delete=False,
        encoding="utf-8",
    ) as f:
        f.write(stripped)
        f.flush()
        tmp = f.name
    try:
        run_command(
            ["git", "commit", "--amend", "-F", tmp],
            project_dir,
            "Stripping AI attribution from HEAD commit message",
        )
        print_success("Stripped AI attribution from HEAD commit message.")
    finally:
        Path(tmp).unlink(missing_ok=True)


def _push_with_retry(
    project_dir: Path, branch: str, max_retries: int = 2
) -> bool:
    """Push to remote, pulling and retrying if rejected.

    On hard failure (missing remote, auth error, network outage),
    prompt the dev to fix the underlying issue and retry instead
    of aborting the entire publish. Without the prompt, a transient
    git error mid-release leaves the dev with a release commit and
    no clean recovery path.
    """
    use_shell = get_shell_mode()

    # Outer loop = interactive retry after dev fixes a hard failure.
    # Inner loop = automatic rebase-retry when push is rejected as
    # non-fast-forward. Reset the rebase counter on each outer retry.
    while True:
        # max_retries=0 marks the release push. Checked before every attempt:
        # the developer may have pulled by hand while a prompt was waiting.
        if max_retries == 0 and (problem := release_push_problem(project_dir)):
            report(problem)
            return False
        outcome = _attempt_push_with_rebase(
            project_dir, branch, use_shell, max_retries
        )
        if outcome:
            return True
        # Unattended, the prompt's default is retry, which would loop forever
        # on a rejection that is no longer cleared by rebasing.
        if is_non_interactive() or not _prompt_retry_or_abort("Push failed"):
            return False


def _attempt_push_with_rebase(
    project_dir: Path,
    branch: str,
    use_shell: bool,
    max_retries: int,
) -> bool:
    """Single push attempt with auto-rebase on non-fast-forward."""
    for attempt in range(max_retries + 1):
        print_info(f"Pushing to {branch}...")
        try:
            result = safe_run(
                ["git", "push", "origin", branch],
                cwd=project_dir,
                capture_output=True,
                text=True,
                shell=use_shell,
            )
        except KeyboardInterrupt:
            # Push may have already landed on the remote before the
            # interrupt — must not let this crash publish.py with a raw
            # traceback (same failure class fixed for `gh run watch`).
            # safe_run() already kills the child on any exception.
            print()
            print_warning(
                f"Push to {branch} interrupted — it may have already "
                f"landed on the remote. Check `git log origin/{branch}` "
                f"before retrying."
            )
            return False
        if result.returncode == 0:
            print_success(f"Pushed to {branch}")
            return True

        output = (result.stdout or "") + (result.stderr or "")
        if "rejected" in output and (
            "fetch first" in output or "non-fast-forward" in output
        ):
            if attempt < max_retries:
                print_warning(
                    "Push rejected - pulling and retrying..."
                )
                pull_result = safe_run(
                    ["git", "pull", "--rebase", "origin", branch],
                    cwd=project_dir,
                    capture_output=True,
                    text=True,
                    shell=use_shell,
                )
                if pull_result.returncode != 0:
                    print_error("Failed to pull remote changes.")
                    return False
                print_success("Rebased remote changes")
                continue
            if max_retries:
                print_error("Push failed after retries.")
            else:
                report(
                    f"Push rejected: origin/{branch} has commits the CI gate "
                    "did not see. Do not retry; abort. "
                    f"{recovery_advice(project_dir)}"
                )
            return False

        print_error(f"Push failed (exit code {result.returncode})")
        if output:
            print_colored(output, Color.RED)
        return False

    return False


def _prompt_retry_or_abort(context: str) -> bool:
    """Ask the dev to retry the failed step or abort the publish.

    Returns True to retry, False to abort. Empty input defaults to
    retry so the dev can fix the underlying issue (e.g. re-add a
    missing remote, fix auth) then mash Enter. EOF and Ctrl+C abort.
    """
    print()
    try:
        raw = safe_input(
            f"  {context}. [r]etry after fixing the issue, "
            f"or [a]bort? [r]: "
        ).strip().lower()
    except (EOFError, KeyboardInterrupt):
        print()
        return False
    if raw in ("a", "abort", "n", "no"):
        return False
    print_info("Retrying...")
    return True


def create_git_tag(project_dir: Path, version: str) -> bool:
    """Step 13: Create and push git tag."""
    print_header("STEP 13: CREATING GIT TAG")

    tag_name = f"v{version}"
    use_shell = get_shell_mode()

    # Tagging pushes HEAD's history: same rule as the release push.
    if problem := release_push_problem(project_dir):
        report(problem)
        return False

    # Gate: verify the commit being tagged actually has the right version.
    # This is the last-resort safety net — even if disk was correct at
    # commit time, this catches staging errors or history rewrites.
    if not _verify_versions_in_commit(project_dir, version):
        return False

    # Check if tag exists locally
    result = safe_run(
        ["git", "tag", "-l", tag_name],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if result.stdout.strip():
        print_warning(f"Tag {tag_name} already exists locally.")
    else:
        result = run_command(
            [
                "git", "tag", "-a", tag_name,
                "-m", f"Release {tag_name}",
            ],
            project_dir,
            f"Creating tag {tag_name}",
        )
        if result.returncode != 0:
            return False

    # Check if tag exists on remote — may need moving on retry
    result = safe_run(
        ["git", "ls-remote", "--tags", "origin", tag_name],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if result.stdout.strip():
        # Tag exists remotely. Check if it already points to HEAD.
        remote_sha = result.stdout.strip().split()[0]
        head_result = safe_run(
            ["git", "rev-parse", "HEAD"],
            cwd=project_dir,
            capture_output=True, text=True, shell=use_shell,
        )
        head_sha = head_result.stdout.strip()

        if remote_sha == head_sha:
            # Tag already points to the right commit. Still move the major
            # tag: this is the re-run path after a release whose first run
            # died after the exact-tag push, and the major tag's push only
            # warns on failure, so a re-run is the only way to repair it.
            print_info(
                f"Tag {tag_name} already on remote at HEAD."
            )
            return _move_major_version_tag(project_dir, version)

        # Tag points to a stale commit (e.g. failed CI after a fix).
        # Destructive: ask the user before moving.
        print_warning(
            f"Tag {tag_name} exists on remote but points to "
            f"{remote_sha[:10]}, not HEAD ({head_sha[:10]})."
        )
        from scripts.modules._utils import safe_input
        choice = safe_input(
            f"  Move tag {tag_name} to HEAD? [y/N]: ", "n",
        ).strip().lower()
        if choice != "y":
            print_error("Tag not moved. Aborting.")
            return False

        # Delete remote tag, then fall through to re-push below.
        del_result = safe_run(
            ["git", "push", "origin", f":refs/tags/{tag_name}"],
            cwd=project_dir,
            capture_output=True, text=True, shell=use_shell,
        )
        if del_result.returncode != 0:
            print_error(
                f"Failed to delete remote tag: "
                f"{del_result.stderr.strip()}"
            )
            return False
        # Delete and re-create local tag at HEAD
        safe_run(
            ["git", "tag", "-d", tag_name],
            cwd=project_dir,
            capture_output=True, text=True, shell=use_shell,
        )
        result2 = safe_run(
            ["git", "tag", "-a", tag_name,
             "-m", f"Release {tag_name}"],
            cwd=project_dir,
            capture_output=True, text=True, shell=use_shell,
        )
        if result2.returncode != 0:
            print_error(
                f"Failed to re-create tag: "
                f"{result2.stderr.strip()}"
            )
            return False
        print_success(f"Tag {tag_name} moved to HEAD.")

    # Push tag to remote (new or re-created after move)
    try:
        result = run_command(
            ["git", "push", "origin", tag_name],
            project_dir,
            f"Pushing tag {tag_name}",
        )
    except KeyboardInterrupt:
        # The tag may have already landed on the remote before the
        # interrupt — must not crash with a raw traceback.
        print()
        print_warning(
            f"Tag push interrupted — {tag_name} may have already "
            f"landed on the remote. Check `git ls-remote --tags "
            f"origin {tag_name}` before retrying."
        )
        return False
    if result.returncode != 0:
        return False

    return _move_major_version_tag(project_dir, version)


def _move_major_version_tag(project_dir: Path, version: str) -> bool:
    """Point the moving major tag (e.g. v16) at this release.

    GitHub Actions consumers write `uses: saropa/saropa_lints@v16` and expect
    it to track the newest 16.x. That is the ecosystem convention, and it is
    the form every guide and generated workflow would otherwise have to avoid.
    Without this the repo only ever has exact tags, so `@v16` does not resolve
    at all and the action is unusable at the reference people actually write.

    Force-moving a tag is the intended behavior here, unlike the exact release
    tag: `v16` is defined as "latest 16.x", so it is expected to move on every
    release and nothing should be pinned to it expecting immutability. Anyone
    needing an immutable reference uses the exact tag, which this never
    touches.

    A failure here does not fail the release. The package is already published
    and the exact tag already pushed by the time this runs; a missing major
    tag is a papercut for action consumers, not a broken release, and aborting
    would leave the release half-done for a worse reason than it fixes.
    """
    # A pre-release is not "the latest 16.x" that `@v16` promises; moving the
    # tag to one would put every consumer of `@v16` on a beta.
    if is_prerelease_version(version):
        print_info(f"{version} is a pre-release; leaving the major tag alone.")
        return True

    major = version.split(".")[0]
    if not major.isdigit():
        print_warning(
            f"Could not derive a major version from '{version}'; "
            f"skipping the moving tag."
        )
        return True

    major_tag = f"v{major}"
    use_shell = get_shell_mode()
    print_info(f"Moving {major_tag} to this release (Actions consumers use it).")

    # -f locally and --force on push: this tag is meant to move. Target the
    # exact release tag's commit, not HEAD: they differ when the exact tag
    # already existed locally at another commit (create_git_tag only warns).
    # `~0` peels to the commit, not `^{commit}`: with shell=True on Windows,
    # cmd.exe eats the caret, so the tag was never created and v17 stayed
    # behind the releases.
    result = safe_run(
        ["git", "tag", "-f", major_tag, "-m", f"Latest {major_tag}.x release",
         f"v{version}~0"],
        cwd=project_dir,
        capture_output=True, text=True, shell=use_shell,
    )
    if result.returncode != 0:
        print_warning(
            f"Could not create {major_tag} locally: {result.stderr.strip()}"
        )
        return True

    result = safe_run(
        ["git", "push", "--force", "origin", major_tag],
        cwd=project_dir,
        capture_output=True, text=True, shell=use_shell,
    )
    if result.returncode != 0:
        print_warning(
            f"Could not push {major_tag}: {result.stderr.strip()}\n"
            f"  `uses: saropa/saropa_lints@{major_tag}` will not resolve "
            f"until it is pushed. The release itself is unaffected."
        )
        return True

    print_success(f"{major_tag} now points at v{version}.")
    return True


# One watch window for the publish workflow. Successful runs take 6 to 15
# minutes (analyze + full test suite) and the workflow sets no job timeout, so
# the former 10-minute ceiling expired on healthy runs. Expiry is not a
# failure: the run state is re-queried.
_CI_WATCH_WINDOW_S = 60 * 60
# Pause before re-watching, so a `gh` that exits at once (network, auth) cannot
# spin the loop.
_CI_REWATCH_PAUSE_S = 30
# Unattended runs have nobody to press Abort, so they stop after this long.
_CI_UNATTENDED_LIMIT_S = 2 * _CI_WATCH_WINDOW_S


def _find_workflow_run(
    project_dir: Path, tag_name: str,
) -> str | None:
    """Poll GitHub Actions until the publish run for *tag_name* appears.

    A tag-triggered run reports the tag as headBranch. The run must also match
    the tagged commit, so a run left over from before a tag was moved is not
    picked up. Runs of any conclusion are returned: the caller reads the real
    state, which lets a run that was re-run on GitHub be found again. There is
    deliberately no "any recent run" fallback, which could report another tag's
    success as this release's. Retries every 30 seconds for up to 10 minutes.

    Returns the newest matching run's database ID as a string, or None.
    """
    import time

    use_shell = get_shell_mode()
    max_wait = 600
    interval = 30
    # `rev-list -n 1` peels an annotated tag to its commit without a caret,
    # which cmd.exe would eat under shell=True.
    rev = safe_run(
        ["git", "rev-list", "-n", "1", tag_name],
        cwd=project_dir, capture_output=True, text=True, shell=use_shell,
    )
    tag_sha = rev.stdout.strip() if rev.returncode == 0 else ""

    for elapsed in range(0, max_wait + 1, interval):
        if elapsed > 0:
            mins, secs = divmod(elapsed, 60)
            max_mins = max_wait // 60
            print_info(
                f"  Waiting for workflow to appear "
                f"({mins}m {secs:02d}s / {max_mins}m)..."
            )
            time.sleep(interval)

        result = safe_run(
            [
                "gh", "run", "list",
                "--workflow=publish.yml",
                "--limit=20",
                "--json=databaseId,headBranch,headSha",
            ],
            cwd=project_dir,
            capture_output=True,
            text=True,
            shell=use_shell,
        )
        if result.returncode != 0:
            continue

        try:
            runs = json.loads(result.stdout)
        except json.JSONDecodeError:
            continue

        # gh lists newest first, so the first match is the current run.
        for run in runs:
            if run.get("headBranch") != tag_name:
                continue
            if tag_sha and run.get("headSha") != tag_sha:
                continue
            return str(run["databaseId"])

    return None


def _query_run_state(project_dir: Path, run_id: str) -> tuple[str, str]:
    """Return the run's (status, conclusion); ("unknown", "") if unreadable.

    This is the only source of truth for success or failure. The exit code of
    `gh run watch` is not: it is non-zero on a timeout or a network drop too.
    """
    result = safe_run(
        ["gh", "run", "view", run_id, "--json=status,conclusion"],
        cwd=project_dir, capture_output=True, text=True,
        shell=get_shell_mode(),
    )
    if result.returncode != 0:
        return "unknown", ""
    try:
        data = json.loads(result.stdout)
    except json.JSONDecodeError:
        return "unknown", ""
    return data.get("status") or "unknown", data.get("conclusion") or ""


def _prompt_keep_watching() -> bool:
    """Ask whether to keep watching an unfinished run. Enter keeps watching."""
    print_colored("  [K]eep watching  [default]", Color.CYAN)
    print_colored("  [A]bort  (the workflow keeps running on GitHub)", Color.CYAN)
    # safe_input returns its default on Ctrl+C / EOF, so that default is abort;
    # a plain Enter returns "" and falls back to keep watching.
    raw = safe_input("  Choice [K/a]: ", "a").strip().lower() or "k"
    return not raw.startswith("a")


def _follow_publish_run(
    project_dir: Path, run_id: str, run_url: str,
) -> str:
    """Watch a run until GitHub reports it completed, or watching is stopped.

    Returns "success", "failed" (completed with any other conclusion), or
    "stopped" (still unfinished; the user, or the unattended limit, gave up).
    """
    import time

    started = time.monotonic()
    watched = False
    while True:
        # Query before watching so a finished run is reported without a watch.
        status, conclusion = _query_run_state(project_dir, run_id)
        if status == "completed":
            return "success" if conclusion == "success" else "failed"

        if watched:
            print_warning(
                f"Publish workflow {run_id} has not finished "
                f"(status: {status}). This is not a failure."
            )
            print_colored(f"  URL: {run_url}", Color.DIM)
            if is_non_interactive():
                if time.monotonic() - started >= _CI_UNATTENDED_LIMIT_S:
                    return "stopped"
            elif not _prompt_keep_watching():
                return "stopped"

        try:
            if watched:
                time.sleep(_CI_REWATCH_PAUSE_S)
            print_info(f"Watching workflow run {run_id}...")
            safe_run(
                ["gh", "run", "watch", run_id, "--exit-status"],
                cwd=project_dir,
                capture_output=True,
                text=True,
                shell=get_shell_mode(),
                timeout=_CI_WATCH_WINDOW_S,
            )
        except KeyboardInterrupt:
            # Ctrl+C only stops the local watch; fall through to the re-query
            # and the keep-watching / abort choice.
            print()
            print_warning("Watch interrupted; the workflow is still on GitHub.")
        watched = True


def _report_workflow_failure(
    project_dir: Path, run_id: str, repo_path: str,
) -> None:
    """Print details about a failed GitHub Actions workflow run."""
    import json

    use_shell = get_shell_mode()
    print_error("GitHub Actions publish workflow FAILED!")
    print_colored(
        f"  View logs: gh run view {run_id} --log",
        Color.DIM,
    )
    print_colored(
        f"  URL: https://github.com/{repo_path}"
        f"/actions/runs/{run_id}",
        Color.DIM,
    )

    log_result = safe_run(
        ["gh", "run", "view", run_id, "--json=jobs"],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if log_result.returncode == 0:
        try:
            data = json.loads(log_result.stdout)
            for job in data.get("jobs", []):
                for step in job.get("steps", []):
                    if step.get("conclusion") == "failure":
                        print_error(
                            f"  Failed step: {step['name']}"
                        )
        except (json.JSONDecodeError, KeyError):
            pass


def _pubdev_credentials_path() -> Path:
    """Location of the credentials file written by `dart pub login`."""
    import os
    import sys

    if sys.platform == "win32":
        base = Path(os.environ.get("APPDATA", Path.home()))
        return base / "dart" / "pub-credentials.json"
    if sys.platform == "darwin":
        return (Path.home() / "Library" / "Application Support"
                / "dart" / "pub-credentials.json")
    xdg = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    return Path(xdg) / "dart" / "pub-credentials.json"


def _pubdev_login_valid() -> bool:
    """True if stored credentials exist and can be used or refreshed."""
    import time

    path = _pubdev_credentials_path()
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False
    if data.get("refreshToken"):
        return True
    expiry = data.get("expiration")
    return bool(data.get("accessToken")) and (
        not isinstance(expiry, (int, float)) or expiry / 1000 > time.time()
    )


def _ensure_pubdev_login(project_dir: Path) -> bool:
    """Run interactive `dart pub login` when credentials are missing/expired."""
    if _pubdev_login_valid():
        return True
    print_warning("pub.dev credentials missing or expired.")
    print_info("  Running `dart pub login`. Open the URL it prints.")
    # Inherit the terminal so the URL and prompts are visible.
    rc = safe_run(
        ["dart", "pub", "login"], cwd=project_dir, shell=get_shell_mode(),
        tty=True, timeout=600,
    ).returncode
    if rc != 0 or not _pubdev_login_valid():
        print_error("pub.dev login failed. Publish aborted.")
        return False
    print_success("Logged in to pub.dev.")
    return True


_AUTH_PROMPT_RE = re.compile(r"authorize|\baccounts\.google\.com\b")


def _is_auth_prompt_line(line: str) -> bool:
    """True for a `dart pub publish` output line that asks the user to sign in."""
    return _AUTH_PROMPT_RE.search(line.lower()) is not None


def _offer_local_publish(project_dir: Path) -> bool:
    """Offer to publish from the local machine when CI publish fails.

    Callers must first confirm the CI run has completed without success;
    publishing while it is still running risks a double publish.

    Falls back to `dart pub publish --force` using the developer's
    local pub.dev credentials (from `dart pub login`). This bypasses
    GitHub Actions OIDC entirely.
    """
    print()
    print_warning("CI publish failed. You can publish locally instead.")
    print_info(
        "  This uses your local pub.dev credentials "
        "(from `dart pub login`)."
    )
    choice = safe_input(
        "  Publish locally with `dart pub publish --force`? [y/N]: ",
        "n",
    ).strip().lower()
    # Opt-in only: safe_input returns the default on Ctrl+C / EOF, so a "yes"
    # default would publish when the user was trying to get out.
    if choice != "y":
        return False

    if not _ensure_pubdev_login(project_dir):
        return False

    print_info("Publishing locally...")
    # Stream output so a mid-publish auth prompt (URL to open in a browser)
    # is shown immediately instead of hanging silently. Everything else is
    # captured to keep the file-tree listing out of the scrollback.
    proc = subprocess.Popen(
        ["dart", "pub", "publish", "--force"],
        cwd=project_dir,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=get_shell_mode(),
        stdin=subprocess.DEVNULL,
        env=hardened_env(),
        start_new_session=not is_windows(),
    )
    # Auth is a browser flow (URL printed, no stdin); cap a stuck upload.
    watchdog = start_watchdog(proc, 1200, "dart pub publish --force")
    captured: list[str] = []
    assert proc.stdout is not None
    try:
        for raw in proc.stdout:
            captured.append(raw)
            if _is_auth_prompt_line(raw):
                print_warning(f"  {raw.strip()}")
        proc.wait()
    finally:
        watchdog.set()
    result = subprocess.CompletedProcess(
        proc.args, proc.returncode, "".join(captured), "",
    )
    if result.returncode == 0:
        # Surface only the pub.dev confirmation line, not the full tree.
        for line in (result.stdout or "").splitlines():
            stripped = line.strip()
            if stripped and ("Successfully uploaded" in stripped
                            or "Published" in stripped.lower()
                            or "pub.dev" in stripped):
                print_info(f"  {stripped}")
        print_success("Published to pub.dev locally!")
        return True

    # On failure, show the actual errors (not the tree).
    output = (result.stdout or "") + (result.stderr or "")
    error_lines = [
        ln.strip() for ln in output.splitlines()
        if ln.strip() and not ln.strip().startswith("|") and not ln.strip().startswith("'--")
    ]
    for line in error_lines[-20:]:
        print_error(line)
    print_error(
        f"Local publish failed (exit {result.returncode}). "
        f"Run `dart pub publish --force` manually to see errors."
    )
    return False


def _print_manual_finish(version: str, run_url: str) -> None:
    """Print how to finish the release by hand after leaving step 14.

    The script has no resume mode: running the full publish again sees the tag
    on the remote and bumps to the next version.
    """
    tag_name = f"v{version}"
    prerelease = " --prerelease" if is_prerelease_version(version) else ""
    notes_code = (
        "from pathlib import Path; "
        "from scripts.modules._version_changelog "
        "import validate_changelog_version as v; "
        f"Path('release_notes.tmp.md').write_text("
        f"v(Path('.'), '{version}'), encoding='utf-8')"
    )
    print()
    print_warning(
        f"{tag_name} is already pushed. Do NOT re-run the full publish for it: "
        f"that bumps to the next version."
    )
    print_info(f"  1. Wait for CI to succeed: {run_url}")
    print_info("  2. From the project root, create the GitHub release:")
    print_colored(f'     python -c "{notes_code}"', Color.CYAN)
    print_colored(
        f'     gh release create {tag_name} --title "Release {tag_name}" '
        f"--notes-file release_notes.tmp.md{prerelease}",
        Color.CYAN,
    )
    print_info(
        "  3. Publish the extension: python scripts/publish.py, then choose "
        "'Publish existing .vsix'."
    )


def _prompt_after_ci_failure(allow_local: bool) -> str:
    """Menu after a failed or missing run. Returns "check", "local" or "abort"."""
    print()
    print_colored(
        "  [C]heck again  (re-read GitHub; picks up a re-run and continues "
        "the release)  [default]",
        Color.CYAN,
    )
    if allow_local:
        print_colored("  [L]ocal publish  (dart pub publish --force)", Color.CYAN)
    print_colored("  [A]bort  (stop the publish)", Color.CYAN)
    options = "C/l/a" if allow_local else "C/a"
    # Default on Ctrl+C / EOF is abort; a plain Enter checks again.
    raw = safe_input(f"  Choice [{options}]: ", "a").strip().lower() or "c"
    if raw.startswith("a"):
        return "abort"
    if raw.startswith("l") and allow_local:
        return "local"
    return "check"


def publish_to_pubdev_step(
    project_dir: Path, version: str,
) -> bool:
    """Step 14: Wait for GitHub Actions publish workflow.

    Returns True when the workflow (or an explicitly chosen local publish)
    succeeds. Never re-pushes the tag. Interactive abort exits here, so the
    caller's generic Retry / Abort menu is not stacked on top; unattended
    runs return False and let the caller's auto-retry decide.
    """
    print_header("STEP 14: PUBLISHING TO PUB.DEV VIA GITHUB ACTIONS")

    tag_name = f"v{version}"
    repo_path = extract_repo_path(get_remote_url(project_dir))
    actions_url = f"https://github.com/{repo_path}/actions"

    print_info(
        "Tag push triggered GitHub Actions publish workflow."
    )
    print_colored(f"  Monitor: {actions_url}", Color.DIM)
    print()

    while True:
        run_id = _find_workflow_run(project_dir, tag_name)
        run_url = f"{actions_url}/runs/{run_id}" if run_id else actions_url
        if not run_id:
            outcome = "missing"
            print_warning(f"No publish workflow found for tag {tag_name}.")
        else:
            outcome = _follow_publish_run(project_dir, run_id, run_url)

        if outcome == "success":
            print_success("GitHub Actions publish workflow succeeded!")
            return True
        if outcome == "failed":
            _report_workflow_failure(project_dir, run_id, repo_path)

        # An unfinished ("stopped") run gets no menu and no local publish,
        # which would risk a double publish.
        if outcome != "stopped" and not is_non_interactive():
            # Local publish needs a confirmed failure; a "missing" run may
            # still be queued.
            choice = _prompt_after_ci_failure(allow_local=outcome == "failed")
            if choice == "check":
                continue
            if choice == "local":
                # The run may have been re-run while the menu was waiting.
                if _query_run_state(project_dir, run_id)[0] != "completed":
                    print_warning("Cannot confirm the run is still finished.")
                    continue
                if _offer_local_publish(project_dir):
                    return True
                continue

        _print_manual_finish(version, run_url)
        if is_non_interactive():
            return False
        exit_with_error("Publish stopped at step 14.", ExitCode.PUBLISH_FAILED)


def create_github_release(
    project_dir: Path, version: str, release_notes: str
) -> tuple[bool, str | None]:
    """Step 15: Create GitHub release."""
    print_header("STEP 15: CREATING GITHUB RELEASE")

    tag_name = f"v{version}"
    use_shell = get_shell_mode()

    # Check if release exists
    result = safe_run(
        ["gh", "release", "view", tag_name],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if result.returncode == 0:
        return False, (
            f"Release {tag_name} already exists. "
            f"This version has already been published."
        )

    # Use --notes-file to avoid "command line is too long" on Windows
    notes_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            suffix=".md",
            delete=False,
            encoding="utf-8",
        ) as f:
            f.write(release_notes)
            notes_path = Path(f.name)
        release_cmd = [
            "gh", "release", "create", tag_name,
            "--title", f"Release {tag_name}",
            "--notes-file", str(notes_path),
        ]
        if is_prerelease_version(version):
            # A prerelease-suffixed version (e.g. "1.2.3-beta.1") marks the
            # GitHub release as a prerelease so it's excluded from "latest".
            release_cmd.append("--prerelease")
        result = safe_run(
            release_cmd,
            cwd=project_dir,
            capture_output=True,
            text=True,
            shell=use_shell,
        )
    finally:
        if notes_path is not None and notes_path.exists():
            notes_path.unlink(missing_ok=True)

    if result.returncode == 0:
        print_success(f"Created GitHub release {tag_name}")
        return True, None

    error_output = (result.stderr or "") + (result.stdout or "")
    if any(
        s in error_output.lower()
        for s in ["401", "bad credentials", "authentication"]
    ):
        return False, (
            "GitHub CLI auth failed. Clear GITHUB_TOKEN env var "
            "and run: gh auth status"
        )
    return False, (
        f"Release failed (exit code {result.returncode})"
        f"{': ' + error_output.strip() if error_output.strip() else ''}"
    )


def post_publish_commit(
    project_dir: Path, next_version: str, branch: str
) -> bool:
    """Commit and push the post-publish version bump.

    Stages only pubspec.yaml and CHANGELOG.md — never uses
    'git add -A' to avoid picking up unrelated changes.
    """
    use_shell = get_shell_mode()

    result = safe_run(
        ["git", "add", "pubspec.yaml", "CHANGELOG.md"],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if result.returncode != 0:
        return False

    result = safe_run(
        ["git", "commit", "-m", f"chore: bump version to {next_version}"],
        cwd=project_dir,
        capture_output=True,
        text=True,
        shell=use_shell,
    )
    if result.returncode != 0:
        print_warning("Could not commit version bump.")
        return False

    return _push_with_retry(project_dir, branch)
