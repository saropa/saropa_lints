"""Intentionally-English manifest locales: kept in sync, never translated or counted."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import coverage_report  # noqa: E402
import generate_locales  # noqa: E402
from english_manifest import (  # noqa: E402
    EXT,
    english_manifest_drift,
    english_manifest_locales,
    sync_english_manifests,
)


class RealExtensionTest(unittest.TestCase):
    def test_zh_tw_is_listed_and_in_sync(self) -> None:
        # The drift guard: fails as soon as package.nls.json moves without the copy.
        self.assertIn("zh-tw", english_manifest_locales())
        self.assertEqual(english_manifest_drift(), [])

    def test_no_runtime_catalog_and_not_a_default_locale(self) -> None:
        # A runtime catalog or a default --locales entry would make it a translation.
        with mock.patch.object(sys, "argv", ["generate_locales.py"]):
            defaults = generate_locales.split_locales(generate_locales.parse_args().locales)
        for code in english_manifest_locales():
            self.assertFalse((EXT / "src" / "i18n" / "locales" / f"{code}.json").exists())
            self.assertNotIn(code, defaults)


class FixtureTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "scripts" / "i18n").mkdir(parents=True)
        self._write("scripts/i18n/english_manifest_locales.json", {"locales": ["zh-tw"]})
        self._write("package.nls.json", {"k": "World"})

    def _write(self, name: str, data: object) -> None:
        (self.root / name).write_text(json.dumps(data), encoding="utf-8")

    def test_sync_creates_then_repairs_the_copy(self) -> None:
        name = "package.nls.zh-tw.json"
        self.assertEqual(sync_english_manifests(self.root), [name])
        self.assertEqual(sync_english_manifests(self.root), [])
        self._write("package.nls.json", {"k": "Changed"})
        self.assertEqual(english_manifest_drift(self.root), [name])
        sync_english_manifests(self.root)
        self.assertEqual((self.root / name).read_bytes(),
                         (self.root / "package.nls.json").read_bytes())

    def test_root_without_a_list_has_no_english_locales(self) -> None:
        (self.root / "scripts" / "i18n" / "english_manifest_locales.json").unlink()
        self.assertEqual(english_manifest_drift(self.root), [])

    def test_requested_locale_is_removed_from_translation(self) -> None:
        self.assertEqual(
            generate_locales._translation_locales(["zh", "zh-tw"], self.root), ["zh"])

    def test_coverage_json_drops_the_locale(self) -> None:
        (self.root / "src" / "i18n").mkdir(parents=True)
        self._write("src/i18n/locale_coverage.json",
                    {"locales": {"zh-tw": {"coveragePct": 0, "missing": 9}}})
        # The README block is the real one; keep the test away from it.
        with mock.patch.object(coverage_report, "update_readme"):
            generate_locales.write_coverage_json({}, self.root)
        written = json.loads(
            (self.root / "src" / "i18n" / "locale_coverage.json").read_text(encoding="utf-8"))
        self.assertNotIn("zh-tw", written["locales"])

    def test_coverage_report_ignores_the_locale(self) -> None:
        rows = {"de": {"coveragePct": 100, "missing": 0},
                "zh-tw": {"coveragePct": 0, "missing": 9}}
        self.assertEqual(coverage_report.overall_pct(rows), 100)
        self.assertNotIn("zh-tw", coverage_report.render_markdown({"locales": rows}))


if __name__ == "__main__":
    unittest.main()
