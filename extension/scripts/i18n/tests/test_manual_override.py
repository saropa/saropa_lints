"""A --set override reaches the written catalog as typed, or says why it cannot.

No model, network or real file: every cache path and the extension root point at
a temporary directory, MT is disabled, and the README refresh is stubbed.

    python extension/scripts/i18n/tests/test_manual_override.py
"""
from __future__ import annotations

import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import coverage_report  # noqa: E402
import generate_locales as g  # noqa: E402
import mt_fallback as m  # noqa: E402
import translator as t  # noqa: E402

# One source per situation the override has to survive.
_TOKEN = "Found {count} issues"  # placeholder source
_SKIPPED = "L{line}"  # matches a skip rule, so MT never touches it
_PLAIN = "Mobile"  # has an old shipped translation


class _Isolated(unittest.TestCase):
    """Temp cache files, fresh guard state, Google as the nominal engine."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        cache_dir = self.root / ".cache"
        for target, name, value in (
            (m, "_CACHE_DIR", cache_dir),
            (m, "_CACHE_PATH", cache_dir / "mt_strings.json"),
            (m, "_PROVENANCE_PATH", cache_dir / "mt_provenance.json"),
            (m, "_provenance", {}),
            (m, "_known_keys", {}),
            (m, "_backed_up", set()),
            # A stamp left by another test would read as a foreign write here.
            (m, "_disk_stamp", {}),
        ):
            self._patch(target, name, value)
        # Never probe Ollama: a probe can start the daemon and pull a model.
        self._patch(m, "_primary_engine", mock.Mock(return_value="google"))
        m.reset_engine_stats()
        self.addCleanup(m.reset_engine_stats)
        self.cache: dict[str, str] = {}

    def _patch(self, target, name: str, value) -> None:
        patcher = mock.patch.object(target, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)

    def translate(self, source: str, table: dict[str, str] | None = None) -> str:
        """What the generator would write for *source*."""
        with mock.patch.dict(t.TRANSLATIONS, {"de": table or {}}):
            return t.HybridTranslator("de", self.cache, cache_only=True).translate_text(source)


class TestPrecedence(_Isolated):
    def test_manual_beats_dictionary_and_skip_rules(self) -> None:
        m.cache_set(self.cache, "de", _PLAIN, "Handy")
        m.cache_set(self.cache, "de", _SKIPPED, "Z{line}")
        self.assertEqual(self.translate(_PLAIN, {_PLAIN: "Mobil"}), "Handy")
        self.assertEqual(self.translate(_SKIPPED), "Z{line}")
        self.assertEqual(m.machine_translate(_SKIPPED, "de", cache=self.cache), "Z{line}")

    def test_broken_placeholders_are_blocked_not_repaired(self) -> None:
        # Previously the missing token was appended to the operator's text.
        m.cache_set(self.cache, "de", _TOKEN, "Probleme gefunden")
        self.assertEqual(self.translate(_TOKEN), _TOKEN)
        entry = "{count} Probleme"
        self.assertEqual(self.translate(_TOKEN, {_TOKEN: entry}), entry)
        self.assertEqual(
            m.manual_blocked(), [("de", _TOKEN, "placeholders differ from English")])
        self.assertEqual(m.manual_problems(), [])
        # The override itself is kept for the operator to fix.
        self.assertEqual(m.manual_value(self.cache, "de", _TOKEN), "Probleme gefunden")

    def test_blank_value_is_blocked(self) -> None:
        m.cache_set(self.cache, "de", _PLAIN, "  ")
        self.assertEqual(self.translate(_PLAIN), _PLAIN)
        self.assertEqual(m.manual_blocked(), [("de", _PLAIN, "value is blank")])


class TestSetCommandWarnings(_Isolated):
    def _set(self, english: str, value: str) -> str:
        """Run the --set report and return what it printed."""
        out = io.StringIO()
        with mock.patch.object(g, "_source_strings", return_value=[_TOKEN, _PLAIN]), \
                contextlib.redirect_stdout(out):
            g._report_set(self.root, "de", english, value)
        return out.getvalue()

    def test_warnings(self) -> None:
        self.assertIn("NOT be written", self._set(_TOKEN, "Probleme"))
        self.assertIn("not a current English source", self._set("Mobil", "Handy"))
        self.assertEqual(self._set(_PLAIN, "Handy"), "")


class TestGeneratorRun(_Isolated):
    """main() end to end against a two-file temporary extension tree."""

    def setUp(self) -> None:
        super().setUp()
        en = {"a": _PLAIN, "b": _TOKEN}
        self.write("package.nls.json", {})
        self.write("src/i18n/locales/en.json", en)
        # Old shipped translations that a rerun would normally keep.
        self.write("package.nls.de.json", {})
        self.write("src/i18n/locales/de.json", {"a": "Mobil", "b": "{count} alt"})
        # main() derives the extension root from its own location.
        self._patch(g, "__file__", str(self.root / "scripts" / "i18n" / "generate_locales.py"))
        # It rewrites the REAL repository README otherwise.
        self._patch(coverage_report, "update_readme", mock.Mock())
        self._patch(g, "_install_sigint", mock.Mock())
        # Reads dictionaries.py next to __file__, which the temp tree lacks.
        self._patch(g, "_check_dictionary_locale_integrity", mock.Mock(return_value=[]))
        env = mock.patch.dict(os.environ, {
            "SAROPA_I18N_MACHINE_TRANSLATE": "0", "SAROPA_SKIP_QWEN": "1"})
        env.start()
        self.addCleanup(env.stop)

    def write(self, rel: str, data: dict) -> None:
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(data), encoding="utf-8")

    def run_main(self, *argv: str) -> tuple[int, str]:
        out = io.StringIO()
        with mock.patch.object(sys, "argv", ["generate_locales.py", *argv]), \
                mock.patch.dict(t.TRANSLATIONS, {"de": {}}), \
                contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = g.main()
        return code, out.getvalue()

    def shipped(self) -> dict:
        return json.loads((self.root / "src/i18n/locales/de.json").read_text(encoding="utf-8"))

    def test_english_override_wins_and_blocked_override_is_reported(self) -> None:
        self.assertEqual(self.run_main("--set", "de", _PLAIN, _PLAIN)[0], 0)
        self.assertIn("NOT be written", self.run_main("--set", "de", _TOKEN, "kaputt")[1])
        code, out = self.run_main("--locales", "de", "--mode", "gaps")
        self.assertEqual(code, 0, out)
        # English by choice replaces "Mobil"; the broken override leaves the old
        # shipped value in place.
        self.assertEqual(self.shipped(), {"a": _PLAIN, "b": "{count} alt"})
        self.assertIn("NOT written", out)
        self.assertIn("placeholders differ from English", out)
        coverage = json.loads(
            (self.root / "src/i18n/locale_coverage.json").read_text(encoding="utf-8"))
        # The deliberate English value is not a gap.
        self.assertEqual(coverage["locales"]["de"]["missing"], 0, out)

    def test_refused_save_exits_with_side_file(self) -> None:
        refused = mock.Mock(side_effect=m.CacheSaveRefused("changed"))
        self._patch(g, "save_mt_cache", refused)
        for argv in (("--set", "de", _PLAIN, "Handy"), ("--locales", "de", "--mode", "gaps")):
            with self.subTest(argv[0]), self.assertRaises(SystemExit) as ctx:
                self.run_main(*argv)
            self.assertIn(".rescue.", str(ctx.exception))

    def test_audit_reports_blocked_override(self) -> None:
        self.run_main("--set", "de", _TOKEN, "kaputt")
        out = self.run_main("--locales", "de", "--mode", "audit")[1]
        self.assertIn("NOT written", out)


if __name__ == "__main__":
    unittest.main()
