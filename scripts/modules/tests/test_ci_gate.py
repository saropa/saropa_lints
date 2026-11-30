"""Tests for the release CI gate.

Run from repository root::

    python -m unittest scripts.modules.tests.test_ci_gate -v

No network, git or gh: every subprocess is faked, and so is the clock.
"""

from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.modules import (
    _ci_gate,
    _ci_wait,
    _git_ops,
    _publish_workflow,
    _release_guard,
    _utils,
)
from scripts.modules._timing import StepTimer

MOD = "scripts.modules._ci_wait"
GATE = "scripts.modules._ci_gate"
WORKFLOW = "scripts.modules._publish_workflow"
ROOT = Path(".")
URL = "https://github.com/o/r/actions/runs/1"


def job(name: str, conclusion: str = "success", status: str = "completed"):
    return {"name": name, "status": status, "conclusion": conclusion}


GREEN = [job("analyze"), job("test")]


class EvaluateJobsTest(unittest.TestCase):
    def test_green_ignores_other_jobs(self):
        jobs = GREEN + [job("test-macos", "failure")]
        self.assertEqual(_ci_wait.evaluate_jobs(jobs, URL, False), ([], []))

    def test_failure_is_final_while_the_other_job_still_runs(self):
        jobs = [job("analyze", "", "in_progress"), job("test", "failure")]
        problems, pending = _ci_wait.evaluate_jobs(jobs, URL, False)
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
            problems, pending = _ci_wait.evaluate_jobs(jobs, URL, True)
            self.assertEqual((len(problems), pending), (1, []))

    def test_missing_job_in_a_live_run_is_pending(self):
        problems, pending = _ci_wait.evaluate_jobs(
            [job("analyze")], URL, False,
        )
        self.assertEqual(problems, [])
        self.assertEqual([j["name"] for j in pending], ["test"])

    def test_progress_line(self):
        running = job("test", "", "in_progress")
        running["steps"] = [{"name": "Run tests", "status": "in_progress"}]
        self.assertEqual(
            _ci_wait._progress_line([running], 245),
            "CI jobs done 1 of 2 (50%), elapsed 4m 05s - test: Run tests",
        )


class CheckCiGreenTest(unittest.TestCase):
    """Drives check_ci_green with a fake git, gh and clock."""

    def check(self, *, ahead="0", subjects=None, appear_after=0, polls=None,
              jobs=GREEN, fail=None, branch="main", fail_times=None,
              tips=None, interrupt=False, behind="0", conflicts="",
              require_current=False):
        # subjects maps a sha to its commit subject; "tip" is origin/main.
        subjects = subjects or {"tip": "fix: x"}
        # One job list per `gh run view`; the last one repeats.
        polls = list(polls or [jobs])
        # One origin/main sha per `git rev-parse`; the last one repeats.
        tips = list(tips or ["tip"])
        # fail_times bounds how often `fail` fails; None means every time.
        failures_left = [fail_times]
        self.queried: list[str] = []
        self.now = 0.0

        def fake(cmd, **_kwargs):
            line = " ".join(cmd)
            if fail and line.startswith(fail) and failures_left[0] != 0:
                if failures_left[0]:
                    failures_left[0] -= 1
                return subprocess.CompletedProcess(cmd, 1, "", "boom")
            if cmd[:2] == ["git", "rev-list"]:
                out = behind if cmd[-1].startswith("HEAD..") else ahead
            elif cmd[:2] == ["git", "ls-files"]:
                out = conflicts
            elif cmd[:2] == ["git", "rev-parse"]:
                if cmd[2] == "tip~1":
                    out = "base"
                else:
                    out = tips.pop(0) if len(tips) > 1 else tips[0]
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
            if interrupt:
                raise KeyboardInterrupt
            self.now += seconds

        with (
            mock.patch(f"{MOD}.safe_run", side_effect=fake),
            mock.patch(f"{GATE}.recovery_advice", return_value="advice"),
            mock.patch(f"{MOD}.time.sleep", side_effect=sleep),
            mock.patch(f"{MOD}.time.monotonic", side_effect=lambda: self.now),
        ):
            return _ci_gate.check_ci_green(
                ROOT, branch, require_current=require_current)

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
        self.assertEqual(self.now, 2 * _ci_wait._POLL_S)

    def test_waits_for_the_run_to_appear(self):
        self.assertTrue(self.check(appear_after=2))
        self.assertEqual(self.now, 2 * _ci_wait._POLL_S)

    def test_no_run_gives_up_after_the_grace_period(self):
        self.assertFalse(self.check(appear_after=10_000))
        self.assertEqual(self.now, _ci_wait._APPEAR_GRACE_S)

    def test_stuck_run_gives_up_at_the_limit(self):
        stuck = [job("analyze"), job("test", "", "in_progress")]
        self.assertFalse(self.check(jobs=stuck))
        self.assertEqual(self.now, _ci_wait._WAIT_LIMIT_S)

    def test_refusals_without_a_verdict(self):
        self.assertFalse(self.check(ahead="2"))
        self.assertFalse(self.check(branch="topic"))
        for command in ("git fetch", "gh run list", "gh run view"):
            self.assertFalse(self.check(fail=command), command)

    def test_transient_errors_are_tolerated(self):
        for command in ("git fetch", "gh run list", "gh run view"):
            self.assertTrue(self.check(fail=command, fail_times=2), command)
        self.assertFalse(self.check(fail="gh run view", fail_times=3))

    def test_moved_main_is_waited_for_again(self):
        subjects = {"tip": "fix: x", "new": "fix: y"}
        self.assertTrue(self.check(subjects=subjects, tips=["tip", "new"]))
        self.assertEqual(len(self.queried), 2)
        self.assertIn("--commit=new", self.queried[1])

    def test_moved_main_with_red_ci_refuses(self):
        subjects = {"tip": "fix: x", "new": "fix: y"}
        red = [job("analyze"), job("test", "failure")]
        self.assertFalse(self.check(
            subjects=subjects, tips=["tip", "new"], polls=[GREEN, red]))

    def test_ctrl_c_during_the_wait_propagates(self):
        stuck = [job("analyze"), job("test", "", "in_progress")]
        with self.assertRaises(KeyboardInterrupt):
            self.check(jobs=stuck, interrupt=True)

    def test_progress_is_shown_when_output_is_silenced(self):
        polls = [[job("analyze", "", "queued")], GREEN]
        with (
            mock.patch.object(_utils, "_output_level",
                              _utils.OutputLevel.SILENT),
            mock.patch("builtins.print") as printed,
        ):
            self.assertTrue(self.check(polls=polls))
        text = " ".join(str(c.args) for c in printed.call_args_list)
        self.assertIn("Ctrl+C", text)
        self.assertIn("CI jobs done", text)

    def test_behind_main_refuses_only_when_current_is_required(self):
        self.assertTrue(self.check(behind="2"))
        self.assertFalse(self.check(behind="2", require_current=True))
        # Refused before any CI query, not after the wait.
        self.assertEqual(self.queried, [])

    def test_unresolved_conflicts_refuse(self):
        self.assertFalse(self.check(conflicts="100644 abc 1 CHANGELOG.md"))

    def test_errors_are_shown_when_output_is_silenced(self):
        with (
            mock.patch.object(_utils, "_output_level",
                              _utils.OutputLevel.SILENT),
            mock.patch("builtins.print") as printed,
        ):
            self.assertFalse(self.check(branch="topic"))
        self.assertIn("topic", str(printed.call_args_list))

    def test_release_commit_is_judged_by_its_parent(self):
        subjects = {"tip": "Release v1.2.3", "base": "fix: x"}
        self.assertTrue(self.check(subjects=subjects))
        self.assertIn("--commit=base", self.queried[0])


class RunCiGateTest(unittest.TestCase):
    """The Retry / Ignore / Abort menu around the check."""

    def gate(self, results, answers, auto_retry=0,
             level=_utils.OutputLevel.NORMAL):
        with (
            mock.patch(f"{WORKFLOW}.check_ci_green",
                       side_effect=results) as check,
            mock.patch.object(_utils, "safe_input",
                              side_effect=answers) as ask,
            mock.patch.object(_utils, "_auto_retry_limit", auto_retry),
            mock.patch.object(_utils, "_auto_retry_counts", {}),
            mock.patch.object(_utils, "_non_interactive", False),
            mock.patch.object(_utils, "_output_level", level),
        ):
            self.timer = StepTimer()
            _publish_workflow.run_ci_gate(ROOT, "main", self.timer)
        return check.call_count, ask.call_count

    def test_pass_asks_nothing(self):
        self.assertEqual(self.gate([True], []), (1, 0))
        self.assertEqual(self.timer.ignored_steps(), [])

    def test_ignore_continues_and_is_recorded(self):
        self.assertEqual(self.gate([False], ["i"]), (1, 1))
        self.assertEqual(self.timer.ignored_steps(), ["CI gate"])
        with mock.patch.object(_publish_workflow, "print_warning") as warn:
            _publish_workflow.warn_if_ci_gate_ignored(self.timer)
        warn.assert_called_once()

    def test_menu_is_shown_when_output_is_silenced(self):
        with mock.patch("builtins.print") as printed:
            self.gate([False], ["i"], level=_utils.OutputLevel.SILENT)
        text = str(printed.call_args_list)
        for expected in ("[R]etry", "[I]gnore", "[A]bort", "NOT confirmed"):
            self.assertIn(expected, text)

    def test_ignored_warning_is_repeated_when_publish_fails_later(self):
        timer = StepTimer()
        with timer.step("CI gate") as record:
            record.ignored = True
        ctx = mock.MagicMock()
        with (
            mock.patch.object(_publish_workflow, "run_ci_gate"),
            mock.patch.object(_publish_workflow, "_run_step_with_retry",
                              side_effect=SystemExit(1)),
            mock.patch.object(_publish_workflow,
                              "warn_if_ci_gate_ignored") as warn,
            mock.patch.object(timer, "print_summary"),
        ):
            with self.assertRaises(SystemExit):
                _publish_workflow.run_full_publish(ctx, "full", timer)
        warn.assert_called_once_with(timer)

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


class ReleasePushTest(unittest.TestCase):
    """The release commit must not be rebased onto commits CI never judged."""

    def test_rejected_push_does_not_pull(self):
        rejected = subprocess.CompletedProcess(
            [], 1, "", "! [rejected] main -> main (fetch first)")
        with (
            mock.patch.object(_git_ops, "safe_run",
                              return_value=rejected) as run,
            mock.patch.object(_git_ops, "recovery_advice", return_value="x"),
        ):
            self.assertFalse(_git_ops._attempt_push_with_rebase(
                ROOT, "main", False, 0))
        self.assertEqual(run.call_count, 1)

    def test_unattended_push_failure_does_not_loop(self):
        with (
            mock.patch.object(_git_ops, "_attempt_push_with_rebase",
                              return_value=False) as attempt,
            mock.patch.object(_git_ops, "is_non_interactive",
                              return_value=True),
        ):
            self.assertFalse(_git_ops._push_with_retry(ROOT, "main", 0))
        attempt.assert_called_once()

    def test_clean_tree_is_still_pushed_without_rebase(self):
        clean = subprocess.CompletedProcess([], 0, "", "")
        with (
            mock.patch.object(_git_ops, "safe_run", return_value=clean),
            mock.patch.object(_git_ops, "_verify_versions_on_disk",
                              return_value=True),
            mock.patch.object(_git_ops, "_strip_ai_attribution_from_head"),
            mock.patch.object(_git_ops, "run_command", return_value=clean),
            mock.patch.object(_git_ops, "_push_with_retry",
                              return_value=False) as push,
        ):
            # A project dir without files: nothing on disk is read or written.
            missing = Path("no-such-dir")
            self.assertFalse(
                _git_ops.git_commit_and_push(missing, "1.0.0", "main"))
        push.assert_called_once_with(missing, "main", max_retries=0)


class ReleaseGuardTest(unittest.TestCase):
    """Runs real git in a throwaway repo pair: the advice must really work."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.git(root, "init", "-q", "--bare", "-b", "main", "origin.git")
        self.mine, self.other = root / "mine", root / "other"
        self.git(root, "clone", "-q", "origin.git", "mine")
        self.commit(self.mine, "a.txt", "feat: base")
        self.git(self.mine, "push", "-q", "origin", "main")
        self.git(root, "clone", "-q", "origin.git", "other")
        # The module global must not leak between tests.
        patcher = mock.patch.object(_release_guard, "_approved_head", None)
        patcher.start()
        self.addCleanup(patcher.stop)

    def git(self, cwd, *args):
        done = subprocess.run(
            ["git", "-c", "user.name=t", "-c", "user.email=t@example.com",
             "-c", "core.hooksPath=no-hooks", *args],
            cwd=cwd, capture_output=True, text=True, check=True)
        return done.stdout.strip()

    def commit(self, repo, name, subject):
        (repo / name).write_text(subject, encoding="utf-8")
        self.git(repo, "add", name)
        self.git(repo, "commit", "-q", "-m", subject)

    def others_push(self):
        self.commit(self.other, "b.txt", "fix: other")
        self.git(self.other, "push", "-q", "origin", "main")

    def test_release_commit_alone_may_be_pushed(self):
        _release_guard.record_approved_head(self.mine)
        self.commit(self.mine, "v.txt", "Release v1.0.1")
        self.assertIsNone(_release_guard.release_push_problem(self.mine))

    def test_manual_pull_is_refused_and_advice_recovers(self):
        _release_guard.record_approved_head(self.mine)
        self.commit(self.mine, "v.txt", "Release v1.0.1")
        self.others_push()
        self.git(self.mine, "pull", "-q", "--rebase")
        problem = _release_guard.release_push_problem(self.mine)
        self.assertIn("git reset --soft HEAD~1", problem)
        self.git(self.mine, "reset", "-q", "--soft", "HEAD~1")
        self.git(self.mine, "pull", "-q", "--rebase", "--autostash")
        self.assertEqual(
            self.git(self.mine, "log", "-1", "--format=%s"), "fix: other")
        self.assertTrue((self.mine / "v.txt").exists())

    def test_advice_without_a_release_commit_does_not_reset(self):
        self.others_push()
        advice = _release_guard.recovery_advice(self.mine)
        self.assertNotIn("reset", advice)
        self.assertIn("git pull --rebase --autostash", advice)

    def test_advice_for_a_merged_release_commit_is_manual(self):
        self.commit(self.mine, "v.txt", "Release v1.0.1")
        self.others_push()
        self.git(self.mine, "pull", "-q", "--no-rebase", "--no-edit")
        advice = _release_guard.recovery_advice(self.mine)
        self.assertNotIn("reset --soft", advice)
        self.assertIn("by hand", advice)

    def test_push_retry_checks_again_after_a_manual_pull(self):
        _release_guard.record_approved_head(self.mine)
        self.others_push()
        self.git(self.mine, "pull", "-q", "--rebase")
        with mock.patch.object(_git_ops,
                               "_attempt_push_with_rebase") as attempt:
            self.assertFalse(_git_ops._push_with_retry(self.mine, "main", 0))
        attempt.assert_not_called()


if __name__ == "__main__":
    unittest.main()
