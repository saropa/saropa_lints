"""Tests for catalog_gate: no step is skipped and no cache or MT is involved.

Uses stand-in commands; the real step list is only inspected, never run.
"""
from __future__ import annotations

import contextlib
import io
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import catalog_gate as cg  # noqa: E402


class TestRunSteps(unittest.TestCase):
    def _run(self, todo: list[tuple[str, list[str]]]) -> list[str]:
        with contextlib.redirect_stdout(io.StringIO()):
            return cg.run_steps(todo, Path(__file__).parent)

    def test_every_step_runs_after_a_failure(self) -> None:
        bad = [sys.executable, "-c", "raise SystemExit(1)"]
        ok = [sys.executable, "-c", "pass"]
        self.assertEqual(self._run([("a", bad), ("b", ok), ("c", bad)]), ["a", "c"])

    def test_missing_tool_fails_the_step(self) -> None:
        self.assertEqual(self._run([("a", ["saropa-no-such-tool"])]), ["a"])

    def test_children_cannot_opt_into_translation(self) -> None:
        probe = "import os,sys; sys.exit('SAROPA_I18N_MACHINE_TRANSLATE' in os.environ)"
        with mock.patch.dict(os.environ, {"SAROPA_I18N_MACHINE_TRANSLATE": "1"}):
            self.assertEqual(self._run([("a", [sys.executable, "-c", probe])]), [])


class TestStepList(unittest.TestCase):
    def test_runs_the_committed_catalog_checks_and_never_the_generator(self) -> None:
        flat = " ".join(" ".join(cmd) for _name, cmd in cg.steps())
        for needed in ("verify_locales.py", "bad_translations.py --check",
                       "localeParity.test.js", "unittest discover",
                       "verify-manifest-nls-keys.mjs", "check_l10n_keys.py"):
            self.assertIn(needed, flat)
        self.assertNotIn("generate_", flat)
        self.assertNotIn("--purge", flat)


if __name__ == "__main__":
    unittest.main()
