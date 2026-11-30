"""Tests for the release CI gate.

Run from repository root::

    python -m unittest scripts.modules.tests.test_ci_gate -v

No network, git or gh: every subprocess is faked, and so is the clock.
"""

from __future__ import annotations

import json
import subprocess
import unittest
from pathlib import Path
from unittest import mock

from scripts.modules import _ci_gate, _publish_workflow, _utils

MOD = "scripts.modules._ci_gate"
WORKFLOW = "scripts.modules._publish_workflow"
ROOT = Path(".")
URL = "https://github.com/o/r/actions/runs/1"


def job(name: str, conclusion: str = "success", status: str = "completed"):
    return {"name": name, "status": status, "conclusion": conclusion}


GREEN = [job("analyze"), job("test")]


class EvaluateJobsTest(unittest.TestCase):
    def test_green_ignores_other_jobs(self):
        jobs = GREEN + [job("test-macos", "failure")]
        self.assertEqual(_ci_gate.evaluate_jobs(jobs, URL, False), ([], []))

    def test_failure_is_final_while_the_other_job_still_runs(self):
        jobs = [job("analyze", "", "in_progress"), job("test", "failure")]
        problems, pending = _ci_gate.evaluate_jobs(jobs, URL, False)
        self.assertEqual(len(problems), 1)
        self.assertIn("'test' concluded 'failure'", problems[0])
        self.assertIn(URL, problems[0])
        self.assertEqual([j["name"] for j in pending], ["analyze"])

    def test_skipped_timed_out_and_missing_refuse(self):
        for jobs in (
            [job("analyze", "skipped"), job("test")],
            [job("analyze"), job("test", "timed_out")],
            [job("analyze")],
        ):
            problems, pending = _ci_gate.evaluate_jobs(jobs, URL, True)
            self.assertEqual((len(problems), pending), (1, []))

    def test_missing_job_in_a_live_run_is_pending(self):
        problems, pending = _ci_gate.evaluate_jobs(
            [job("analyze")], URL, False,
        )
        self.assertEqual(problems, [])
        self.assertEqual([j["name"] for j in pending], ["test"])

    def test_progress_line(self):
        running = job("test", "", "in_progress")
        running["steps"] = [{"name": "Run tests", "status": "in_progress"}]
        self.assertEqual(
            _ci_gate._progress_line([running], 245),
            "CI jobs done 1 of 2 (50%), elapsed 4m 05s - test: Run tests",
        )


class CheckCiGreenTest(unittest.TestCase):
    """Drives check_ci_green with a fake git, gh and clock."""

    def check(self, *, ahead="0", subjects=None, appear_after=0, polls=None,
              jobs=GREEN, fail=None, branch="main"):
        # subjects maps a sha to its commit subject; "tip" is origin/main.
        subjects = subjects or {"tip": "fix: x"}
        # One job list per `gh run view`; the last one repeats.
        polls = list(polls or [jobs])
        self.queried: list[str] = []
        self.now = 0.0

        def fake(cmd, **_kwargs):
            line = " ".join(cmd)
            if fail and line.startswith(fail):
                return subprocess.CompletedProcess(cmd, 1, "", "boom")
            if cmd[:2] == ["git", "rev-list"]:
                out = ahead
            elif cmd[:2] == ["git", "rev-parse"]:
                out = "base" if cmd[2] == "tip~1" else "tip"
            elif cmd[:2] == ["git", "log"]:
                out = subjects[cmd[-1]]
            elif cmd[:3] == ["gh", "run", "list"]:
                self.queried.append(line)
                # The run is listed only after appear_after empty answers.
                found = len(self.queried) > appear_after
                out = json.dumps(
                    [{"databaseId": 1, "url": URL}] if found else [])
            elif cmd[:3] == ["gh", "run", "view"]:
                current = polls.pop(0) if len(polls) > 1 else polls[0]
                done = all(j["status"] == "completed" for j in current)
                out = json.dumps({
                    "status": "completed" if done else "in_progress",
                    "jobs": current,
                })
            else:
                out = ""
            return subprocess.CompletedProcess(cmd, 0, out, "")

        def sleep(seconds):
            self.now += seconds

        with (
            mock.patch(f"{MOD}.safe_run", side_effect=fake),
            mock.patch(f"{MOD}.time.sleep", side_effect=sleep),
            mock.patch(f"{MOD}.time.monotonic", side_effect=lambda: self.now),
        ):
            return _ci_gate.check_ci_green(ROOT, branch)

    def test_green_does_not_wait(self):
        self.assertTrue(self.check())
        self.assertIn("--commit=tip", self.queried[0])
        self.assertEqual(self.now, 0)

    def test_red(self):
        self.assertFalse(self.check(jobs=[job("analyze"),
                                          job("test", "failure")]))

    def test_waits_for_queued_and_running_jobs(self):
        polls = [
            [job("analyze", "", "queued")],
            [job("analyze"), job("test", "", "in_progress")],
            GREEN,
        ]
        self.assertTrue(self.check(polls=polls))
        self.assertEqual(self.now, 2 * _ci_gate._POLL_S)

    def test_waits_for_the_run_to_appear(self):
        self.assertTrue(self.check(appear_after=2))
        self.assertEqual(self.now, 2 * _ci_gate._POLL_S)

    def test_no_run_gives_up_after_the_grace_period(self):
        self.assertFalse(self.check(appear_after=10_000))
        self.assertEqual(self.now, _ci_gate._APPEAR_GRACE_S)

    def test_stuck_run_gives_up_at_the_limit(self):
        stuck = [job("analyze"), job("test", "", "in_progress")]
        self.assertFalse(self.check(jobs=stuck))
        self.assertEqual(self.now, _ci_gate._WAIT_LIMIT_S)

    def test_refusals_without_a_verdict(self):
        self.assertFalse(self.check(ahead="2"))
        self.assertFalse(self.check(branch="topic"))
        for command in ("git fetch", "gh run list", "gh run view"):
            self.assertFalse(self.check(fail=command), command)

    def test_release_commit_is_judged_by_its_parent(self):
        subjects = {"tip": "Release v1.2.3", "base": "fix: x"}
        self.assertTrue(self.check(subjects=subjects))
        self.assertIn("--commit=base", self.queried[0])


class RunCiGateTest(unittest.TestCase):
    """The Retry / Ignore / Abort menu around the check."""

    def gate(self, results, answers, auto_retry=0):
        with (
            mock.patch(f"{WORKFLOW}.check_ci_green",
                       side_effect=results) as check,
            mock.patch.object(_utils, "safe_input",
                              side_effect=answers) as ask,
            mock.patch.object(_utils, "_auto_retry_limit", auto_retry),
            mock.patch.object(_utils, "_auto_retry_counts", {}),
            mock.patch.object(_utils, "_non_interactive", False),
        ):
            _publish_workflow.run_ci_gate(ROOT, "main", mock.MagicMock())
        return check.call_count, ask.call_count

    def test_pass_asks_nothing(self):
        self.assertEqual(self.gate([True], []), (1, 0))

    def test_ignore_continues(self):
        self.assertEqual(self.gate([False], ["i"]), (1, 1))

    def test_retry_checks_again(self):
        self.assertEqual(self.gate([False, True], ["r"]), (2, 1))

    def test_abort_exits(self):
        for answer in ("a", ""):
            with self.assertRaises(SystemExit):
                self.gate([False], [answer])

    def test_ctrl_c_asks_even_with_an_auto_retry_budget(self):
        self.assertEqual(
            self.gate([KeyboardInterrupt], ["i"], auto_retry=3), (1, 1),
        )


if __name__ == "__main__":
    unittest.main()
