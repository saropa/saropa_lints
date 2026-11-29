"""Tests for scripts.modules._rule_count_sync."""

from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.modules import _rule_count_sync as sync

_ROOT = Path(__file__).resolve().parents[3]


def _write(root: Path, name: str, text: str) -> None:
    """Create a fixture file, keeping line endings exactly as given."""
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.encode("utf-8"))


class RealRepoCoverageTests(unittest.TestCase):
    """Guard against the original bug: README reworded, sync silently inert."""

    def test_every_target_matches_the_checked_in_files(self) -> None:
        files = sync._Files(_ROOT)
        missed = sync._sync_exact(files, 9999)
        missed += sync._sync_tiers(files, sync._cumulative_tier_counts(_ROOT))
        missed += sync._sync_claims(files, 9999)
        # Edits stay in memory: save() is deliberately not called.
        self.assertEqual(missed, [])


class SyncRuleCountsTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)

    def test_rewrites_each_style_and_preserves_crlf(self) -> None:
        _write(
            self.root,
            "README.md",
            "badge/saropa_lints-2332-blue\r\nprovides **2,332** lint rules\r\n"
            "2,100+ lint rules, 1,670 custom rules elsewhere\r\n",
        )
        _write(self.root, "doc/guides/a.md", "**Pedantic** (1450+ rules)\n")
        totals = dict.fromkeys(sync._TIERS, 2200)
        with mock.patch.object(sync, "_cumulative_tier_counts", return_value=totals):
            sync.sync_rule_counts(self.root, 2412)
        self.assertEqual(
            (self.root / "README.md").read_bytes(),
            b"badge/saropa_lints-2412-blue\r\nprovides **2,412** lint rules\r\n"
            b"2,400+ lint rules, 1,670 custom rules elsewhere\r\n",
        )
        # A stale tier cell becomes the tier figure, not the total claim.
        self.assertEqual(
            (self.root / "doc/guides/a.md").read_text(encoding="utf-8"),
            "**Pedantic** (~2200 rules)\n",
        )

    def test_nothing_to_match_fails_and_warns(self) -> None:
        _write(self.root, "README.md", "no counts here\n")
        with mock.patch.object(sync, "print_warning") as warn, mock.patch.object(
            sync, "print_success"
        ) as success:
            self.assertFalse(sync.sync_rule_counts(self.root, 2373))
        self.assertTrue(warn.called)
        success.assert_not_called()


class SyncGithubAboutTests(unittest.TestCase):
    """gh is always mocked: these tests must never touch the real repository."""

    def _run(self, description: str, count: int):
        view = subprocess.CompletedProcess(
            [], 0, json.dumps({"description": description}), ""
        )
        done = subprocess.CompletedProcess([], 0, "", "")
        with mock.patch.object(sync, "_gh", side_effect=[view, done]) as gh:
            ok = sync.sync_github_about(_ROOT, count)
        return ok, gh

    def test_replaces_only_the_number(self) -> None:
        ok, gh = self._run("2350+ advanced lint rules for Flutter & Dart.", 2412)
        self.assertTrue(ok)
        self.assertEqual(
            gh.call_args.args[-1], "2400+ advanced lint rules for Flutter & Dart."
        )

    def test_unchanged_figure_is_not_written(self) -> None:
        ok, gh = self._run("2350+ advanced lint rules.", 2373)
        self.assertTrue(ok)
        self.assertEqual(gh.call_count, 1)

    def test_missing_figure_and_gh_error_only_warn(self) -> None:
        self.assertFalse(self._run("Lint rules.", 2373)[0])
        with mock.patch.object(sync, "_gh", side_effect=OSError("no gh")):
            self.assertFalse(sync.sync_github_about(_ROOT, 2373))


if __name__ == "__main__":
    unittest.main()
