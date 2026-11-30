"""Tests for the CHANGELOG Overview / [log]-link publish gate.

Run from repository root::

    python -m unittest discover -s scripts/modules/tests -t . -v

These pin ``check_changelog_overview``: every released ``## [X.Y.Z]``
section must open with a user-facing Overview paragraph that ends in a
``[log](url)`` link to THAT version's row on the saropa.com changelog pages
(see CHANGELOG.md MAINTENANCE NOTES). The gate defaults to retry so the
author can fix the section in place; these tests cover the detection
logic the prompt loop sits on top of.
"""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path


class TestCheckChangelogOverview(unittest.TestCase):
    """Pin the contract of ``check_changelog_overview``."""

    def setUp(self) -> None:
        from scripts.modules._version_changelog import (
            check_changelog_overview,
        )

        self._check = check_changelog_overview

    def _write(self, content: str) -> Path:
        fh = tempfile.NamedTemporaryFile(
            "w", suffix=".md", delete=False, encoding="utf-8",
        )
        fh.write(content)
        fh.close()
        return Path(fh.name)

    def _log(self, version: str) -> str:
        # Spelled out here (not via changelog_page_url) so the tests pin the
        # real URL shape instead of echoing the implementation.
        major = version.split(".")[0]
        anchor = "v" + version.replace(".", "-")
        return (
            f"[log](https://saropa.com/developers/saropa-lints/changelog/"
            f"{major}.x/#{anchor})"
        )

    def test_valid_section_has_no_problems(self) -> None:
        # Intro paragraph ending in a version-pinned [log] link == valid.
        path = self._write(
            f"## [13.13.0]\n\nAdds a thing. {self._log('13.13.0')}\n\n"
            "### Added\n\n- a bullet.\n"
        )
        self.assertEqual(self._check(path, "13.13.0"), [])

    def test_leading_separator_before_intro_is_tolerated(self) -> None:
        # The repo's layout often puts a `---` between the heading and the
        # body; that separator must not be mistaken for the intro prose.
        path = self._write(
            f"## [9.9.9]\n\n---\n\nSummary line. {self._log('9.9.9')}\n\n"
            "### Fixed\n\n- fix.\n"
        )
        self.assertEqual(self._check(path, "9.9.9"), [])

    def test_missing_section_is_reported(self) -> None:
        path = self._write("## [1.0.0]\n\nReal. " + self._log("1.0.0") + "\n")
        problems = self._check(path, "2.0.0")
        self.assertEqual(len(problems), 1)
        self.assertIn("No [2.0.0] section", problems[0])

    def test_missing_intro_and_link_both_reported(self) -> None:
        # Current [Unreleased] shape after rename: straight into ### with
        # no Overview and no link — both defects must surface in one pass.
        path = self._write(
            "## [13.13.0]\n\n### Fixed\n\n- something fixed.\n"
        )
        problems = self._check(path, "13.13.0")
        self.assertEqual(len(problems), 2)
        joined = " ".join(problems)
        self.assertIn("no Overview intro paragraph", joined)
        self.assertIn("no [log](...) link", joined)

    def test_intro_present_but_link_missing(self) -> None:
        path = self._write(
            "## [5.0.0]\n\nA perfectly good summary sentence.\n\n"
            "### Added\n\n- bullet.\n"
        )
        problems = self._check(path, "5.0.0")
        self.assertEqual(len(problems), 1)
        self.assertIn("no [log](...) link", problems[0])

    def test_link_present_but_wrong_version(self) -> None:
        # The retired GitHub form, copy-pasted into the section being
        # published, must be rejected.
        path = self._write(
            "## [13.12.2]\n\nFixes stuff. "
            "[log](https://github.com/saropa/saropa_lints/blob/"
            "main/CHANGELOG.md)\n\n### Fixed\n\n- fix.\n"
        )
        problems = self._check(path, "13.12.2")
        self.assertEqual(len(problems), 1)
        self.assertIn("not the v13.12.2 changelog URL", problems[0])

    def test_link_pinned_to_prior_tag_is_reported(self) -> None:
        # Forgetting to bump the anchor in the link from the previous release.
        path = self._write(
            f"## [13.13.0]\n\nNew release. {self._log('13.12.9')}\n\n"
            "### Added\n\n- bullet.\n"
        )
        problems = self._check(path, "13.13.0")
        self.assertEqual(len(problems), 1)
        self.assertIn("not the v13.13.0 changelog URL", problems[0])

    def test_anchor_prefix_of_longer_version_is_reported(self) -> None:
        # "#v1-2-10" contains "#v1-2-1"; only an exact match may pass.
        path = self._write(f"## [1.2.1]\n\nFix. {self._log('1.2.10')}\n")
        self.assertEqual(len(self._check(path, "1.2.1")), 1)

    def test_anchor_rule_for_prerelease_and_build(self) -> None:
        from scripts.modules._version_changelog import changelog_page_url

        self.assertTrue(
            changelog_page_url("17.0.1-beta.9").endswith("17.x/#v17-0-1-beta-9")
        )
        self.assertTrue(
            changelog_page_url("1.0.0+5").endswith("1.x/#v1-0-0-build-5")
        )

    def test_missing_file_is_reported(self) -> None:
        problems = self._check(Path("does_not_exist_xyz.md"), "1.0.0")
        self.assertEqual(len(problems), 1)
        self.assertIn("not found", problems[0])

    def test_real_project_unreleased_will_gate(self) -> None:
        # Finds the first published ## [X.Y.Z] section in the real CHANGELOG
        # and verifies it passes the overview gate. Dynamically discovered
        # so old-version archiving doesn't break this test every release.
        import re

        repo_root = Path(__file__).resolve().parents[3]
        changelog = repo_root / "CHANGELOG.md"
        # Find the first ## [X.Y.Z] heading (skip any — Unreleased suffix).
        text = changelog.read_text(encoding="utf-8")
        match = re.search(
            r"^## \[(\d+\.\d+\.\d+)\]\s*$", text, re.MULTILINE
        )
        self.assertIsNotNone(match, "No published section found in CHANGELOG")
        version = match.group(1)  # type: ignore[union-attr]
        # A real published section with a correct changelog link passes clean.
        self.assertEqual(self._check(changelog, version), [])


if __name__ == "__main__":
    unittest.main()
