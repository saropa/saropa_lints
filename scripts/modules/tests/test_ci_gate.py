"""Tests for the release CI gate.

Run from repository root::

    python -m unittest scripts.modules.tests.test_ci_gate -v

No network, git or gh: every subprocess is faked.
"""

from __future__ import annotations

import json
import subprocess
import unittest
from pathlib import Path
from unittest import mock

from scripts.modules import _ci_gate

MOD = "scripts.modules._ci_gate"
ROOT = Path(".")
URL = "https://github.com/o/r/actions/runs/1"


def job(name: str, conclusion: str = "success", status: str = "completed"):
    return {"name": name, "status": status, "conclusion": conclusion}


GREEN = [job("analyze"), job("test")]


class EvaluateJobsTest(unittest.TestCase):
    def test_green_ignores_other_jobs(self):
        jobs = GREEN + [job("test-macos", "failure")]
        self.assertEqual(_ci_gate.evaluate_jobs(jobs, URL), [])

    def test_failed_job_is_named_with_url_and_listed_first(self):
        jobs = [job("analyze", "", "in_progress"), job("test", "failure")]
        problems = _ci_gate.evaluate_jobs(jobs, URL)
        self.assertIn("'test' concluded 'failure'", problems[0])
        self.assertIn(URL, problems[0])
        self.assertIn("has not finished", problems[1])

    def test_skipped_timed_out_and_missing_refuse(self):
        for jobs in (
            [job("analyze", "skipped"), job("test")],
            [job("analyze"), job("test", "timed_out")],
            [job("analyze")],
        ):
            self.assertEqual(len(_ci_gate.evaluate_jobs(jobs, URL)), 1)


class CheckCiGreenTest(unittest.TestCase):
    """Drives check_ci_green with a fake git and gh."""

    def check(self, *, ahead="0", subjects=None, runs=None, jobs=GREEN,
              fail=None, branch="main"):
        # subjects maps a sha to its commit subject; "tip" is origin/main.
        subjects = subjects or {"tip": "fix: x"}
        runs = [{"databaseId": 1, "url": URL}] if runs is None else runs
        self.queried: list[str] = []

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
                out = json.dumps(runs)
            elif cmd[:3] == ["gh", "run", "view"]:
                out = json.dumps({"jobs": jobs})
            else:
                out = ""
            return subprocess.CompletedProcess(cmd, 0, out, "")

        with mock.patch(f"{MOD}.safe_run", side_effect=fake):
            return _ci_gate.check_ci_green(ROOT, branch)

    def test_green(self):
        self.assertTrue(self.check())
        self.assertIn("--commit=tip", self.queried[0])

    def test_red(self):
        self.assertFalse(self.check(jobs=[job("analyze"),
                                          job("test", "failure")]))

    def test_refusals_without_a_verdict(self):
        self.assertFalse(self.check(runs=[]))
        self.assertFalse(self.check(ahead="2"))
        self.assertFalse(self.check(branch="topic"))
        for command in ("git fetch", "gh run list", "gh run view"):
            self.assertFalse(self.check(fail=command), command)

    def test_release_commit_is_judged_by_its_parent(self):
        subjects = {"tip": "Release v1.2.3", "base": "fix: x"}
        self.assertTrue(self.check(subjects=subjects))
        self.assertIn("--commit=base", self.queried[0])


if __name__ == "__main__":
    unittest.main()
