"""Tests for generate_locales.existing_translations (keep shipped value on MT failure)."""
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
import generate_locales as g  # noqa: E402
from test_manual_override import _Isolated  # noqa: E402  (temp cache, no engine)


class TestExistingTranslations(unittest.TestCase):
    def test_keeps_real_translation_only(self) -> None:
        en = {"a": "Mobile", "b": {"c": "Web", "d": "Same"}}
        old = {"a": "الجوال", "b": {"c": "Web", "d": "Same"}}
        # Values identical to English carry no translation to keep.
        self.assertEqual(g.existing_translations(en, old), {"Mobile": "الجوال"})

    def test_missing_or_blank_old_values_ignored(self) -> None:
        en = {"a": "One", "b": "Two"}
        self.assertEqual(g.existing_translations(en, {"a": "  "}), {})

    def test_first_value_wins_for_duplicate_source(self) -> None:
        en = {"a": "Open", "b": "Open"}
        self.assertEqual(g.existing_translations(en, {"a": "X", "b": "Y"}), {"Open": "X"})

    def test_rejected_first_value_does_not_hide_a_later_one(self) -> None:
        en = {"a": "Open", "b": "Open"}
        got = g.existing_translations(en, {"a": "bad", "b": "good"}, lambda _e, v: v != "bad")
        self.assertEqual(got, {"Open": "good"})


class TestBlankShippedValue(unittest.TestCase):
    def test_english_may_replace_blank_but_not_a_translation(self) -> None:
        en = {"a": "One", "b": "Two", "c": "Three"}
        old = {"a": "", "b": "  ", "c": "Drei"}
        self.assertEqual(g.find_english_regressions(en, old, en), ["c"])


class TestRetainShipped(unittest.TestCase):
    """_retain_shipped against a fixture catalog; every mapping value is English."""

    def retain(
        self, source: str, shipped: str,
        table: dict[str, str] | None = None, by_choice: set[str] | None = None,
    ) -> tuple[str, set[str]]:
        """(value that would be written, sources allowed to become English)."""
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "de.json"
            path.write_text(json.dumps({"a": shipped}), encoding="utf-8")
            mapping = {source: source}
            with mock.patch.dict(g.TRANSLATIONS, {"de": table or {}}),                     contextlib.redirect_stdout(io.StringIO()):
                allowed = g._retain_shipped(
                    "de", mapping, by_choice or set(), [({"a": source}, path)])
        return mapping[source], allowed

    def test_failed_translation_keeps_good_value(self) -> None:
        self.assertEqual(self.retain("Settings", "Einstellungen"), ("Einstellungen", set()))

    def test_do_not_translate_term_is_not_restored(self) -> None:
        self.assertEqual(self.retain("Daemon", "Dienst"), ("Daemon", {"Daemon"}))

    def test_dictionary_pin_is_not_restored(self) -> None:
        got = self.retain("Settings", "Einstellungen", table={"Settings": "Settings"})
        self.assertEqual(got, ("Settings", {"Settings"}))

    def test_manual_english_is_not_restored(self) -> None:
        got = self.retain("Settings", "Einstellungen", by_choice={"Settings"})
        self.assertEqual(got, ("Settings", {"Settings"}))

    def test_value_failing_hard_checks_is_not_restored(self) -> None:
        # The shipped value lost the {count} placeholder.
        source = "Found {count} issues"
        self.assertEqual(self.retain(source, "Probleme gefunden"), (source, {source}))

    def test_pure_term_detection(self) -> None:
        self.assertTrue(g._is_pure_dnt_term("Daemon"))
        for other in ("Daemons", "Daemon status", "Saropa Lints: {message}", "—"):
            self.assertFalse(g._is_pure_dnt_term(other), other)


class TestGeneratorRepairsBadValue(_Isolated):
    """main() end to end on a temporary tree with machine translation off."""

    def test_translated_term_is_replaced_without_tripping_the_guard(self) -> None:
        self._assert_english_written("Daemon", "Dienst")

    def test_blank_value_is_replaced_without_tripping_the_guard(self) -> None:
        self._assert_english_written("Settings", "  ")

    def _assert_english_written(self, source: str, shipped_value: str) -> None:
        for rel, data in (
            ("package.nls.json", {}),
            ("package.nls.de.json", {}),
            ("src/i18n/locales/en.json", {"a": source}),
            ("src/i18n/locales/de.json", {"a": shipped_value}),
        ):
            path = self.root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(data), encoding="utf-8")
        # main() derives the extension root from its own location.
        self._patch(g, "__file__", str(self.root / "scripts" / "i18n" / "generate_locales.py"))
        # Would rewrite the real README / read dictionaries.py from the temp tree.
        self._patch(g.coverage_report, "update_readme", mock.Mock())
        self._patch(g, "_install_sigint", mock.Mock())
        self._patch(g, "_check_dictionary_locale_integrity", mock.Mock(return_value=[]))
        env = {"SAROPA_I18N_MACHINE_TRANSLATE": "0", "SAROPA_SKIP_QWEN": "1"}
        out = io.StringIO()
        with mock.patch.dict(os.environ, env),                 mock.patch.dict(g.TRANSLATIONS, {"de": {}}),                 mock.patch.object(sys, "argv",
                                  ["generate_locales.py", "--locales", "de", "--mode", "gaps"]),                 contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = g.main()
        self.assertEqual(code, 0, out.getvalue())
        shipped = (self.root / "src/i18n/locales/de.json").read_text(encoding="utf-8")
        self.assertEqual(json.loads(shipped), {"a": source})


if __name__ == "__main__":
    unittest.main()
