"""
The publish pipeline's two parallel groups.

Only read-only checks run together. Everything that rewrites sources (auto
fixes, format, version sync, badges, dependency resolution) happens before a
group starts, and nothing irreversible starts until the whole group passed.

Group 1 (before the version prompt): dart analyze | delta tests.
Group 2 (after the version bump):    dart analyze | dart doc |
                                     dry run -> rule catalog -> compile -> vsix

The dry run and the extension build share one lane because packaging writes
files under the project root and extension/, which the dry run enumerates.

Set SAROPA_SERIAL_STEPS=1 to run the same lanes one at a time.

Version:   1.0
Author:    Saropa
Copyright: (c) 2026 Saropa
"""

from __future__ import annotations

import os
import re
import shutil
from datetime import datetime
from pathlib import Path

from scripts.modules._extension_publish import (
    extension_exists,
    check_vsix_contents,
    extension_vsix_path,
    prepare_extension_package,
    vsce_package_cmd,
)
from scripts.modules._parallel import Cmd, Lane, run_group
from scripts.modules._publish_steps import (
    TEST_RUN_TIMEOUT_S,
    _available_ram_gb,
    _dart_test_env,
    _extract_dart_doc_summary,
    _find_delta_test_files,
    _is_mid_publish_stale_plugin,
    _log_shows_vm_crash,
    _log_transient_failure_reason,
    _print_dart_doc_summary,
    _test_concurrency,
    _try_fix_stale_plugin_cache,
    run_analysis,
    run_pub_get,
    run_tests,
)
from scripts.modules._pubdev_lint import (
    check_pubdev_lint_issues,
    fix_doc_angle_brackets,
    fix_doc_references,
)
from scripts.modules._utils import (
    clear_flutter_lock,
    is_windows,
    print_header,
    print_info,
    print_warning,
)

# Below this much free memory, concurrent dart processes are run one at a time.
_MIN_PARALLEL_RAM_GB = 4.0


def _max_parallel() -> int | None:
    """None = all lanes at once; 1 when asked for, or memory is short."""
    if os.environ.get("SAROPA_SERIAL_STEPS", "").strip() == "1":
        return 1
    free = _available_ram_gb()
    if free is not None and free < _MIN_PARALLEL_RAM_GB:
        print_warning(f"Only {free:.1f} GB RAM free; running steps one at a time.")
        return 1
    return None


def _log_dir(project_dir: Path) -> Path:
    """Same dated reports folder the other publish logs use."""
    return project_dir / "reports" / datetime.now().strftime("%Y%m%d")


def _analyze_lane(project_dir: Path) -> Lane:
    """dart analyze, keeping the mid-publish and stale-plugin-cache handling."""

    def accept(code: int, output: str) -> bool:
        # An unpublished plugin pin on a release commit is expected, not a lint.
        return code == 0 or _is_mid_publish_stale_plugin(project_dir, output)

    cmd = Cmd(["dart", "analyze", "--fatal-infos"], project_dir, accept=accept)
    return Lane(
        "analyze", [cmd],
        on_failure=lambda out: _try_fix_stale_plugin_cache(project_dir, out),
    )


# Joined spellings of dart test's concurrency option: -j8, -j=8,
# --concurrency=8. Group 1 is the flag, group 2 the level.
_JOINED_JOBS = re.compile(r"^(-j=?|--concurrency=)(\d+)$")


def _halve_jobs(cmd: Cmd) -> int | None:
    """Halve the concurrency in the command's argv (floor 1); return it.

    Handles the split form the publish code builds (-j 8, --concurrency 8) and
    the joined forms. Returns None, leaving argv alone, when no level is found,
    so an unexpected command shape never aborts a retry.
    """
    for at, arg in enumerate(cmd.argv):
        joined = _JOINED_JOBS.match(arg)
        if joined:
            prefix, level = joined.groups()
        elif arg in ("-j", "--concurrency") and at + 1 < len(cmd.argv):
            # Split form: the level is the next element, rewritten in place.
            at += 1
            prefix, level = "", cmd.argv[at]
        else:
            continue
        # A non-numeric level is not something this can halve.
        if not level.isdigit():
            return None
        jobs = max(int(level) // 2, 1)
        cmd.argv[at] = f"{prefix}{jobs}"
        return jobs
    return None


def _delta_test_lane(project_dir: Path, files: list[str]) -> Lane:
    """The same delta test command run_tests uses, prepared up front."""
    clear_flutter_lock()
    # Stale kernels would hide tag changes (see run_tests).
    shutil.rmtree(project_dir / ".dart_tool" / "test", ignore_errors=True)
    env = _dart_test_env(project_dir)
    # Same -j and ceiling as the sequential path, so a slow but progressing
    # run is treated the same whichever path runs it.
    cmd = Cmd(
        ["dart", "test", "-j", str(_test_concurrency()), "-x", "slow", *files],
        project_dir, env=env, timeout=TEST_RUN_TIMEOUT_S,
    )
    lane = Lane("tests", [cmd])

    def transient(_output: str) -> bool:
        # VM crashes and Windows file locks are re-run once, as before.
        reason = _log_transient_failure_reason(lane.log_path)
        if reason:
            print_warning(f"Transient test failure, retrying: {reason}")
        return bool(reason)

    def fewer_workers(_output: str) -> None:
        # A compiler crash comes from too many workers; the same -j would
        # invite the same crash. Other failures keep their level.
        if not _log_shows_vm_crash(lane.log_path):
            return
        jobs = _halve_jobs(cmd)
        # Announce only a level that was actually changed.
        if jobs is not None:
            print_warning(f"Retrying tests with -j {jobs}")

    lane.on_failure = transient
    lane.before_retry = fewer_workers
    return lane


def run_analysis_and_tests(project_dir: Path) -> bool:
    """Steps 6 and 7: analysis and delta tests together.

    The full suite (--full-tests) stays sequential: it generates aggregate test
    files inside test/, which would change under a running analyzer.
    """
    if os.environ.get("SAROPA_FULL_TESTS", "").strip() == "1":
        return run_analysis(project_dir) and run_tests(project_dir)

    print_header("STEPS 6-7: ANALYSIS AND TESTS (PARALLEL)")
    # Doc auto-fix rewrites sources, so it runs before anything reads them.
    if check_pubdev_lint_issues(project_dir):
        fix_doc_angle_brackets(project_dir)
        fix_doc_references(project_dir)

    lanes = [_analyze_lane(project_dir)]
    files = _find_delta_test_files(project_dir)
    # None = git could not report the delta. The full suite must run, and it
    # cannot share a lane with the analyzer (see docstring), so go sequential.
    if files is None:
        return run_analysis(project_dir) and run_tests(project_dir, full=True)
    if files:
        print_info(f"Delta: {len(files)} test file(s) affected by changes")
        lanes.append(_delta_test_lane(project_dir, files))
    else:
        print_info("No uncommitted changes to test.")
    return run_group(
        "Analysis and tests", lanes, _log_dir(project_dir), _max_parallel(),
    )


def _doc_accept(code: int, output: str) -> bool:
    """Surface dart doc's warning count; the exit code decides success."""
    summary, warnings, _errors = _extract_dart_doc_summary(output)
    _print_dart_doc_summary(summary, warnings)
    return code == 0


def _dry_run_accept(code: int, output: str) -> bool:
    """Mirror pre_publish_validation: 65 is warnings only."""
    lowered = output.lower()
    if code not in (0, 65):
        # Windows reports a harmless invalid "nul" path as a failure.
        return is_windows() and "nul" in lowered and "path is invalid" in lowered
    for line in output.splitlines():
        # Show pub.dev's own pre-release caveat before the irreversible steps.
        if "pre-release" in line.lower() or "prerelease" in line.lower():
            print_warning(f"dart pub publish: {line.strip()}")
    return True


def _release_lane(project_dir: Path, version: str, package: bool) -> Lane:
    """Dry run, then (optionally) build the .vsix, strictly in that order."""
    cmds = [Cmd(["dart", "pub", "publish", "--dry-run"], project_dir,
                accept=_dry_run_accept)]
    if package:
        extension = project_dir / "extension"
        cmds += [
            # A stale catalog still ships, as in the sequential path.
            Cmd(["dart", "run", "saropa_lints:generate_rule_catalog"],
                project_dir, allow_failure=True),
            Cmd(["npm", "run", "compile"], extension),
            Cmd(vsce_package_cmd(project_dir, version), extension),
        ]
    return Lane("dry-run-and-vsix" if package else "dry-run", cmds)


def run_release_checks(
    project_dir: Path, version: str, with_extension: bool,
) -> bool:
    """Docs, dry run, final analysis gate and .vsix build, in parallel.

    Returns False if anything failed and was not retried to success; the
    caller must not commit, tag or publish in that case.
    """
    print_header("STEPS 10-11: DOCS, DRY RUN, CI GATE, PACKAGE (PARALLEL)")
    # The version bump changed pubspec.yaml. Resolve once here so the parallel
    # dart processes do not all rewrite .dart_tool at the same moment.
    if not run_pub_get(project_dir):
        return False
    package = with_extension and extension_exists(project_dir)
    # Locale audit (never translates) can prompt and writes into extension/.
    if package and not prepare_extension_package(project_dir, version):
        return False

    lanes = [
        _analyze_lane(project_dir),
        Lane("docs", [Cmd(["dart", "doc"], project_dir, accept=_doc_accept)]),
        _release_lane(project_dir, version, package),
    ]
    if not run_group(
        "Release checks", lanes, _log_dir(project_dir), _max_parallel(),
    ):
        return False
    if package and not extension_vsix_path(project_dir, version).is_file():
        print_warning("vsce reported success but the .vsix is missing.")
        return False
    # Same listing check as the sequential path; this lane runs vsce directly.
    if package and not check_vsix_contents(extension_vsix_path(project_dir, version)):
        return False
    return True
