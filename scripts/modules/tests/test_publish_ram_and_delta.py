"""Tests for publish test runs: free RAM, delta mapping, concurrency, retries."""

from __future__ import annotations

import functools
import os
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

# Trimmed vm_stat output: 16 KiB pages and the page counters.
VM_STAT = """Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free:                               65536.
Pages active:                            100000.
Pages inactive:                           32768.
Pages speculative:                        16384.
"""


class TestParseVmStat(unittest.TestCase):
    """macOS free-memory parsing."""
    def test_sums_free_inactive_speculative(self) -> None:
        """Reclaimable pages count as available; active pages do not."""
        from scripts.modules._publish_steps import _parse_vm_stat

        # (65536+32768+16384) pages * 16384 B = 1.75 GiB
        self.assertAlmostEqual(_parse_vm_stat(VM_STAT), 1.75)

    def test_unparseable_returns_none(self) -> None:
        """Unknown must be None, not zero GB."""
        from scripts.modules._publish_steps import _parse_vm_stat

        self.assertIsNone(_parse_vm_stat("garbage"))


class TestDeltaUncommitted(unittest.TestCase):
    """Only uncommitted changes select tests."""
    def _root(self, d: str) -> Path:
        """Build a minimal test/ tree the mapping can resolve against."""
        root = Path(d)
        (root / "test" / "rules" / "core").mkdir(parents=True)
        (root / "test" / "rules" / "core" / "foo_rules_test.dart").write_text("")
        (root / "test" / "integrity").mkdir()
        (root / "test" / "integrity" / "x_test.dart").write_text("")
        (root / "test" / "config").mkdir()
        (root / "test" / "config" / "c_test.dart").write_text("")
        return root

    def _delta(self, root: Path, head: str, staged: str = "") -> list[str]:
        """Run the mapping with git output faked."""
        from scripts.modules import _publish_steps as ps

        def fake_run(cmd, **kw):
            """Answer each git diff variant with its own file list."""
            out = staged if "--cached" in cmd else head
            return subprocess.CompletedProcess(cmd, 0, stdout=out, stderr="")

        with mock.patch.object(ps, "safe_run", side_effect=fake_run), \
                mock.patch.dict(ps.os.environ, {"SAROPA_FULL_TESTS": ""}):
            return ps._find_delta_test_files(root)

    def test_uncommitted_rule_maps_to_tests(self) -> None:
        """A changed rule file selects its tests plus the integrity tests."""
        with tempfile.TemporaryDirectory() as d:
            got = self._delta(self._root(d), "lib/src/rules/core/foo_rules.dart\n")
            self.assertIn("test/rules/core/foo_rules_test.dart", got)
            self.assertIn("test/integrity/x_test.dart", got)

    def test_no_since_tag_union(self) -> None:
        """Commits since the last tag do not widen a clean tree."""
        from scripts.modules import _publish_steps as ps

        self.assertFalse(hasattr(ps, "_changed_since_last_tag"))
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(self._delta(self._root(d), ""), [])

    def test_broad_impact_runs_integrity_and_config_only(self) -> None:
        """A broad-impact file does not trigger the full suite."""
        with tempfile.TemporaryDirectory() as d:
            got = self._delta(self._root(d), "lib/src/tiers.dart\n")
            self.assertEqual(
                got, ["test/config/c_test.dart", "test/integrity/x_test.dart"]
            )

    def test_full_tests_env_returns_empty_delta(self) -> None:
        """The full-suite request bypasses delta mapping."""
        from scripts.modules import _publish_steps as ps

        with mock.patch.dict(ps.os.environ, {"SAROPA_FULL_TESTS": "1"}):
            self.assertEqual(ps._find_delta_test_files(Path(".")), [])


class TestDeltaUntracked(unittest.TestCase):
    """A new file git does not track yet still selects tests."""

    def test_untracked_test_file_is_selected(self) -> None:
        """Run real git: diff alone would report this tree as clean."""
        from scripts.modules import _publish_steps as ps

        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as d:
            root = Path(d)
            # An empty commit gives "diff HEAD" a HEAD to compare against.
            # Identity, signing and hooks are pinned so no user config leaks in.
            for args in (
                ["init", "-q"],
                ["-c", "user.name=t", "-c", "user.email=t@example.invalid",
                 "-c", "commit.gpgsign=false", "-c", "core.hooksPath=none",
                 "commit", "-q", "--allow-empty", "-m", "base"],
            ):
                subprocess.run(
                    ["git", *args], cwd=root, check=True, capture_output=True)
            (root / "test").mkdir()
            (root / "test" / "new_test.dart").write_text("")
            with mock.patch.dict(ps.os.environ, {"SAROPA_FULL_TESTS": ""}):
                got = ps._find_delta_test_files(root)
        self.assertEqual(got, ["test/new_test.dart"])


class TestDeltaGitFailure(unittest.TestCase):
    """A failed git call is "unknown" (None), never "nothing changed" ([])."""

    def _delta(self, fake_run):
        """Run the mapping with a custom safe_run side effect."""
        from scripts.modules import _publish_steps as ps

        with mock.patch.object(ps, "safe_run", side_effect=fake_run), \
                mock.patch.object(ps, "print_warning"), \
                mock.patch.dict(ps.os.environ, {"SAROPA_FULL_TESTS": ""}):
            return ps._find_delta_test_files(Path("."))

    def test_nonzero_exit_from_either_call_returns_none(self) -> None:
        """Every git call is checked, not only the first."""
        # 124 is safe_run's timeout result; 128 is a git fatal error.
        for failing in ("HEAD", "--cached", "ls-files"):
            for code in (124, 128, 1):
                with self.subTest(failing=failing, code=code):
                    def fake_run(cmd, **kw):
                        """Fail only the git call under test."""
                        rc = code if failing in cmd else 0
                        return subprocess.CompletedProcess(cmd, rc, "", "")

                    self.assertIsNone(self._delta(fake_run))

    def test_launch_failure_returns_none(self) -> None:
        """A missing git binary is also unknown."""
        self.assertIsNone(self._delta(OSError("git missing")))


class TestParallelUnknownDelta(unittest.TestCase):
    """The parallel path must fail safe like the sequential one."""
    def test_unknown_delta_runs_full_suite_sequentially(self) -> None:
        """Unknown delta forces a full run outside the parallel group."""
        from scripts.modules import _parallel_steps as par

        with mock.patch.object(par, "check_pubdev_lint_issues", return_value=[]), \
                mock.patch.object(par, "_analyze_lane"), \
                mock.patch.object(par, "_find_delta_test_files", return_value=None), \
                mock.patch.object(par, "run_analysis", return_value=True), \
                mock.patch.object(par, "run_tests", return_value=False) as rt, \
                mock.patch.object(par, "run_group") as group, \
                mock.patch.object(par, "print_header"), \
                mock.patch.dict(par.os.environ, {"SAROPA_FULL_TESTS": ""}):
            ok = par.run_analysis_and_tests(Path("."))
        # The test failure propagates, and no parallel group is started.
        self.assertFalse(ok)
        rt.assert_called_once_with(Path("."), full=True)
        group.assert_not_called()


class TestRunTestsDeltaOnly(unittest.TestCase):
    """Which pass run_tests picks for each delta outcome."""
    def _run(self, full: str, delta: list[str] | None, force: bool = False):
        """Call run_tests with everything that spawns a process mocked."""
        from scripts.modules import _publish_steps as ps

        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root / "test").mkdir()
            with mock.patch.object(ps, "clear_flutter_lock"), \
                    mock.patch.object(ps, "_dart_test_env", return_value={}), \
                    mock.patch.object(ps, "_find_delta_test_files", return_value=delta), \
                    mock.patch.object(ps, "_generate_aggregate_targets", return_value=[]), \
                    mock.patch.object(ps, "_run_test_pass", return_value=True) as rp, \
                    mock.patch.dict(ps.os.environ, {"SAROPA_FULL_TESTS": full}):
                ok = ps.run_tests(root, full=force)
        return ok, rp

    def test_unknown_delta_runs_full_suite(self) -> None:
        """None from the mapping must not skip testing."""
        ok, rp = self._run("", None)
        self.assertTrue(ok)
        self.assertEqual(rp.call_args.kwargs["label"], "fast")

    def test_forced_full_ignores_delta(self) -> None:
        # A clean second reading must not downgrade a forced full run.
        ok, rp = self._run("", [], force=True)
        self.assertTrue(ok)
        self.assertEqual(rp.call_args.kwargs["label"], "fast")

    def test_clean_tree_skips_without_full_fallback(self) -> None:
        """An empty delta runs nothing."""
        ok, rp = self._run("", [])
        self.assertTrue(ok)
        rp.assert_not_called()

    def test_full_tests_runs_full_suite(self) -> None:
        """The environment switch alone selects the full pass."""
        ok, rp = self._run("1", [])
        self.assertTrue(ok)
        rp.assert_called_once()
        self.assertEqual(rp.call_args.kwargs["label"], "fast")

    def test_delta_runs_with_slow_excluded(self) -> None:
        """Slow tests are left to CI even in the delta pass."""
        ok, rp = self._run("", ["test/a_test.dart"])
        self.assertTrue(ok)
        self.assertEqual(rp.call_args.kwargs["label"], "delta")
        self.assertEqual(rp.call_args.kwargs["extra_args"][:2], ["-x", "slow"])


class TestFixedConcurrency(unittest.TestCase):
    """-j is derived from the CPU count; no dart process is spawned to pick it."""

    def _jobs(
        self, cpus: int | None, override: str = "",
        ram: float | None = None, platform: str = "win32",
    ) -> int:
        """Derive -j for a faked CPU count, free RAM and platform."""
        from scripts.modules import _publish_steps as ps

        # safe_run is mocked so any reintroduced probe fails the assertion.
        with mock.patch.object(ps.os, "cpu_count", return_value=cpus), \
                mock.patch.object(ps, "safe_run") as run, \
                mock.patch.object(ps, "_available_ram_gb", return_value=ram), \
                mock.patch.object(ps.sys, "platform", platform), \
                mock.patch.object(ps, "print_warning"), \
                mock.patch.dict(ps.os.environ, {"SAROPA_TEST_MAX_J": override}):
            jobs = ps._test_concurrency()
        run.assert_not_called()
        return jobs

    def test_cpu_count_capped_at_eight(self) -> None:
        """Unknown RAM adds no cap beyond the CPU-based one."""
        self.assertEqual(self._jobs(24), 8)
        self.assertEqual(self._jobs(4), 4)
        self.assertEqual(self._jobs(None), 8)

    def test_env_override(self) -> None:
        """The override is floored at 1; a typo falls back to the default."""
        self.assertEqual(self._jobs(24, "3"), 3)
        self.assertEqual(self._jobs(24, "0"), 1)
        self.assertEqual(self._jobs(24, "lots"), 8)

    def test_low_ram_caps_jobs(self) -> None:
        """Below 4 GB gives 2, below 8 GB gives 4, never above the CPU cap."""
        for ram, want in ((3.9, 2), (4.0, 4), (7.9, 4), (8.0, 8)):
            with self.subTest(ram=ram):
                self.assertEqual(self._jobs(24, ram=ram), want)
        self.assertEqual(self._jobs(1, ram=2.0), 1)

    def test_macos_ram_rule(self) -> None:
        """macOS allows one worker per whole GB, clamped to 2..8."""
        for ram, want in ((0.5, 2), (5.7, 5), (32.0, 8)):
            with self.subTest(ram=ram):
                got = self._jobs(24, ram=ram, platform="darwin")
                self.assertEqual(got, want)

    def test_override_beats_ram_cap(self) -> None:
        """An explicit level is honored even when memory is short."""
        self.assertEqual(self._jobs(24, "6", ram=1.0), 6)


class TestParallelCrashRetry(unittest.TestCase):
    """The delta lane lowers -j after a compiler crash, on every retry kind."""

    def _lane(self, jobs: int):
        """Build the real delta lane with its side effects mocked."""
        from scripts.modules import _parallel_steps as par

        with mock.patch.object(par, "clear_flutter_lock"), \
                mock.patch.object(par.shutil, "rmtree"), \
                mock.patch.object(par, "_dart_test_env", return_value={}), \
                mock.patch.object(par, "_test_concurrency", return_value=jobs):
            return par._delta_test_lane(Path("."), ["test/a_test.dart"])

    def _levels(self, jobs: int, crash: bool, failures: int) -> list[str]:
        """Fail the lane repeatedly in run_group; record -j of each attempt."""
        from scripts.modules import _parallel
        from scripts.modules import _parallel_steps as par

        lane = self._lane(jobs)
        seen: list[str] = []

        def fake_lanes(lanes, *_args):
            """Stand in for the process runner: no dart is started."""
            argv = lanes[0].cmds[0].argv
            seen.append(argv[argv.index("-j") + 1])
            return lanes if len(seen) <= failures else []

        reason = "Dart VM/compiler crash" if crash else None
        with mock.patch.object(_parallel, "run_lanes", side_effect=fake_lanes), \
                mock.patch.object(_parallel, "_show_failure"), \
                mock.patch.object(_parallel, "print_info"), \
                mock.patch.object(_parallel, "print_success"), \
                mock.patch.object(
                    _parallel, "prompt_step_failure", return_value="retry"), \
                mock.patch.object(par, "print_warning"), \
                mock.patch.object(par, "_log_shows_vm_crash", return_value=crash), \
                mock.patch.object(
                    par, "_log_transient_failure_reason", return_value=reason):
            self.assertTrue(_parallel.run_group("g", [lane], Path(".")))
        return seen

    def test_automatic_and_prompted_retries_halve_to_floor_one(self) -> None:
        """First retry is automatic, later ones prompted; both halve."""
        self.assertEqual(self._levels(8, True, 4), ["8", "4", "2", "1", "1"])

    def test_non_crash_retry_keeps_level(self) -> None:
        """An ordinary failure retried by the user keeps its concurrency."""
        self.assertEqual(self._levels(8, False, 2), ["8", "8", "8"])


class TestSequentialRetryAndTimeout(unittest.TestCase):
    """Crash retry floor and diagnostic-run ceiling on the sequential path."""

    def test_crash_retry_never_raises_jobs(self) -> None:
        """A run at -j 1 retries at 1, not 2; higher levels are halved."""
        from scripts.modules import _publish_steps as ps

        for jobs, want in ((1, 1), (2, 1), (8, 4)):
            with self.subTest(jobs=jobs), \
                    mock.patch.object(ps, "_test_concurrency", return_value=jobs), \
                    mock.patch.object(
                        ps, "_run_dart_test_to_file", side_effect=[1, 0]) as run, \
                    mock.patch.object(
                        ps, "_log_transient_failure_reason", return_value="crash"), \
                    mock.patch.object(ps, "_log_shows_vm_crash", return_value=True), \
                    mock.patch.object(ps, "print_info"), \
                    mock.patch.object(ps, "print_warning"), \
                    mock.patch.object(ps, "print_success"):
                ok = ps._run_test_pass(
                    Path("."), {}, Path("."), "d", "t", label="delta")
                self.assertTrue(ok)
                self.assertEqual(run.call_args.kwargs["concurrency"], want)

    def test_chain_stack_traces_run_has_test_timeout(self) -> None:
        """The diagnostic re-run uses the shared test ceiling."""
        from scripts.modules import _publish_steps as ps

        done = subprocess.CompletedProcess([], 0)
        with tempfile.TemporaryDirectory() as d, \
                mock.patch.object(ps, "_test_concurrency", return_value=2), \
                mock.patch.object(ps, "safe_run", return_value=done) as run, \
                mock.patch.object(ps, "_spinner_while"), \
                mock.patch.object(ps, "print_info"):
            self.assertTrue(ps._run_chain_stack_traces_and_check(Path(d), {}))
        self.assertEqual(
            run.call_args.kwargs["timeout"], ps.TEST_RUN_TIMEOUT_S)


# Closing lines of a run that reached every test, and of one that did not.
_DONE_LOG = (
    "00:05 +9 -1: test/a_test.dart: foo [E]\n"
    "100:06 +20 ~1 -1: Some tests failed.\n"
)
_CUT_LOG = "00:05 +9 -1: test/a_test.dart: foo [E]\n"


class TestRetryScope(unittest.TestCase):
    """A prompted retry is narrowed only after a run that completed."""

    _FULL = ["-x", "slow", "test/aggregate/x_aggregate.dart", "test/b_test.dart"]

    def _retry(self, runs: list[tuple[int, str]]) -> tuple[list, list[int]]:
        """Play runs (exit code, log), retrying each failure; no dart starts.

        Returns the targets of every run and the narrowed count of every prompt.
        """
        from scripts.modules import _publish_steps as ps

        targets: list = []
        counts: list[int] = []

        def fake_run(_dir, _env, log_path, extra_args=None, concurrency=None):
            """Write the scripted log and return its exit code."""
            code, text = runs[len(targets)]
            targets.append(extra_args)
            log_path.write_text(text, encoding="utf-8")
            return code

        def fake_prompt(is_crash=False, failed_files=0):
            """Always retry, remembering what the prompt would claim."""
            counts.append(failed_files)
            return "retry"

        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root / "test").mkdir()
            (root / "test" / "a_test.dart").write_text("")
            with mock.patch.object(ps, "_run_dart_test_to_file", fake_run), \
                    mock.patch.object(ps, "_prompt_test_failure", fake_prompt), \
                    mock.patch.object(ps, "_test_concurrency", return_value=4), \
                    mock.patch.object(ps, "print_info"), \
                    mock.patch.object(ps, "print_warning"), \
                    mock.patch.object(ps, "print_error"), \
                    mock.patch.object(ps, "print_colored"), \
                    mock.patch.object(ps, "print_success"):
                # "fast" never auto-retries, so every rerun here is prompted.
                self.assertTrue(ps._run_test_pass(
                    root, {}, root, "d", "t", label="fast",
                    extra_args=list(self._FULL)))
        return targets, counts

    def test_completed_run_narrows_to_failed_files(self) -> None:
        """Original targets are replaced; options survive."""
        targets, counts = self._retry([(1, _DONE_LOG), (0, "")])
        self.assertEqual(targets[1], ["-x", "slow", "test/a_test.dart"])
        self.assertEqual(counts, [1])

    def test_incomplete_run_reruns_full_list(self) -> None:
        """Timeout, kill, crash and a missing closing line all rerun everything."""
        cases = {
            "timeout": (124, _DONE_LOG),
            "killed": (-9, _CUT_LOG),
            "watchdog": (1, _DONE_LOG + "[Killed by watchdog after 7200s.]\n"),
            "crash": (1, _DONE_LOG + "Crash when compiling\n"),
            "no closing line": (1, _CUT_LOG),
            "load failure": (
                1, "00:01 +0 -1: loading test/b_test.dart [E]\n" + _DONE_LOG),
            "unmapped aggregate": (
                1,
                "00:01 +0 -1: test/aggregate/x_aggregate.dart: (setUpAll) [E]\n"
                + _DONE_LOG),
        }
        for name, first in cases.items():
            with self.subTest(name):
                targets, counts = self._retry([first, (0, "")])
                self.assertEqual(targets[1], self._FULL)
                self.assertEqual(counts, [0])

    def test_incomplete_narrowed_retry_goes_back_to_full_list(self) -> None:
        """A narrowed run that times out does not stay narrowed."""
        targets, counts = self._retry(
            [(1, _DONE_LOG), (124, _CUT_LOG), (0, "")])
        self.assertEqual(targets[2], self._FULL)
        self.assertEqual(counts, [1, 0])

    def test_prompt_wording_matches_scope(self) -> None:
        """The [R]etry line names the scope that will actually run."""
        from scripts.modules import _publish_steps as ps

        for count, want in ((0, "full test list"), (2, "2 failed file(s) only")):
            with self.subTest(count=count), \
                    mock.patch.object(ps, "safe_input", return_value="a"), \
                    mock.patch.object(ps, "print_warning"), \
                    mock.patch.object(ps, "print_colored") as out:
                ps._prompt_test_failure(failed_files=count)
                self.assertIn(want, out.call_args_list[0].args[0])


class TestHalveJobs(unittest.TestCase):
    """The argv rewrite behind the parallel crash retry."""

    def test_argv_forms(self) -> None:
        """Split and joined spellings are rewritten, with a floor of 1."""
        from scripts.modules._parallel import Cmd
        from scripts.modules._parallel_steps import _halve_jobs

        for before, after in (
            (["-j", "8"], ["-j", "4"]),
            (["-j8"], ["-j4"]),
            (["-j=8"], ["-j=4"]),
            (["--concurrency=8"], ["--concurrency=4"]),
            (["--concurrency", "1"], ["--concurrency", "1"]),
        ):
            with self.subTest(argv=before):
                cmd = Cmd(["dart", "test", *before, "a_test.dart"], Path("."))
                self.assertIsNotNone(_halve_jobs(cmd))
                self.assertEqual(cmd.argv[2:-1], after)

    def test_no_level_leaves_argv_alone(self) -> None:
        """A command naming no level is not an error."""
        from scripts.modules._parallel import Cmd
        from scripts.modules._parallel_steps import _halve_jobs

        cmd = Cmd(["dart", "test"], Path("."))
        self.assertIsNone(_halve_jobs(cmd))
        self.assertEqual(cmd.argv, ["dart", "test"])


class FakeDartCase(unittest.TestCase):
    """A real "dart" executable on PATH that records its argv; no SDK runs."""

    def setUp(self) -> None:
        """Make a throwaway project dir that doubles as the tool's PATH entry."""
        # A just-killed process can hold the directory for a moment on Windows.
        tmp = tempfile.TemporaryDirectory(
            prefix="saropa-fake-dart-", ignore_cleanup_errors=True)
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = os.environ.copy()
        self.env["PATH"] = f"{self.root}{os.pathsep}{self.env.get('PATH', '')}"

    def install(self, body: str) -> None:
        """Write the fake; body runs after this call's argv is recorded."""
        script = self.root / "fake_dart.py"
        script.write_text(
            "import pathlib, sys, time\n"
            "log = pathlib.Path(__file__).with_name('calls.txt')\n"
            "with log.open('a') as f:\n"
            "    f.write(' '.join(sys.argv[1:]) + '\\n')\n"
            "calls = len(log.read_text().splitlines())\n"
            + body,
            encoding="utf-8",
        )
        # Windows resolves "dart" to dart.bat; elsewhere a shell script.
        if os.name == "nt":
            (self.root / "dart.bat").write_text(
                f'@"{sys.executable}" "{script}" %*\n@exit /b %ERRORLEVEL%\n')
        else:
            shim = self.root / "dart"
            shim.write_text(
                f'#!/bin/sh\nexec "{sys.executable}" "{script}" "$@"\n')
            shim.chmod(0o755)

    def calls(self) -> list[str]:
        """The argument line of every start of the fake."""
        return (self.root / "calls.txt").read_text().splitlines()

    def lane(self):
        """The real delta lane, pointed at the fake through its environment."""
        from scripts.modules import _parallel_steps as par

        with mock.patch.object(par, "clear_flutter_lock"), \
                mock.patch.object(par, "_dart_test_env", return_value=self.env), \
                mock.patch.object(par, "_test_concurrency", return_value=8):
            return par._delta_test_lane(self.root, ["test/a_test.dart"])


class TestRealRunnerCrashRetry(FakeDartCase):
    """The real lane runner restarts a crashed process with fewer workers."""

    def test_each_crash_restarts_with_half_the_jobs(self) -> None:
        """Process, log file, crash detection and argv rewrite are all real."""
        from scripts.modules import _parallel

        # Crash twice (one automatic retry, one prompted), then pass.
        self.install(
            "if calls <= 2:\n"
            "    print('Corrupt heap'); sys.exit(1)\n"
        )
        lane = self.lane()
        with mock.patch.object(
                _parallel, "prompt_step_failure", return_value="retry") as ask:
            self.assertTrue(
                _parallel.run_group("g", [lane], self.root / "logs"))
        ask.assert_called_once()
        self.assertEqual(
            self.calls(),
            [f"test -j {j} -x slow test/a_test.dart" for j in (8, 4, 2)],
        )


class TestRealTimeout(FakeDartCase):
    """A run stopped at its ceiling is a failure on both test paths."""

    def test_parallel_lane_timeout_fails_group(self) -> None:
        """A hung test process is killed and the group reports failure."""
        from scripts.modules import _parallel

        self.install("time.sleep(60)\n")
        lane = self.lane()
        lane.cmds[0].timeout = 3
        with mock.patch.object(
                _parallel, "prompt_step_failure", return_value="abort"):
            self.assertFalse(
                _parallel.run_group("g", [lane], self.root / "logs"))
        # The command was started, and never counted as passed.
        self.assertEqual(len(self.calls()), 1)
        self.assertEqual(lane.next_index, 0)

    def test_parallel_timeout_ignores_accept_rule(self) -> None:
        """An accept hook cannot turn a timed-out command into a pass."""
        from scripts.modules import _parallel

        self.install("time.sleep(60)\n")
        lane = self.lane()
        lane.cmds[0].timeout = 1
        lane.cmds[0].accept = lambda _code, _out: True
        self.assertEqual(
            _parallel.run_lanes([lane], self.root / "logs"), [lane])

    def _sequential(self, watchdog) -> tuple[int, str]:
        """Run the sequential test runner against the fake."""
        from scripts.modules import _publish_steps as ps

        log = self.root / "run.log"
        with mock.patch.object(ps, "start_watchdog", watchdog), \
                mock.patch.object(ps, "TEST_RUN_TIMEOUT_S", 1), \
                mock.patch.object(ps, "print_colored"):
            code = ps._run_dart_test_to_file(
                self.root, self.env, log, concurrency=1)
        return code, log.read_text(encoding="utf-8")

    def test_sequential_watchdog_kill_is_failure(self) -> None:
        """The real watchdog kills the tree; the log says why."""
        from scripts.modules._utils import start_watchdog

        self.install("time.sleep(60)\n")
        # The default 30 s tick is too slow for a test; the logic is unchanged.
        code, log = self._sequential(
            functools.partial(start_watchdog, heartbeat=0.2))
        self.assertNotEqual(code, 0)
        self.assertIn("Killed by watchdog", log)

    def test_sequential_exit_zero_after_timeout_is_failure(self) -> None:
        """Covers the race where the process exits 0 as the watchdog fires."""
        self.install("pass\n")
        fired = threading.Event()
        fired.timed_out = True
        code, log = self._sequential(lambda *_a, **_k: fired)
        self.assertEqual(code, 124)
        self.assertIn("Killed by watchdog", log)


if __name__ == "__main__":
    unittest.main()
