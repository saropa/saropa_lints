"""One do-not-translate list (do_not_translate.json) feeds every stage.

Regression for five divergent lists: the MT shield, a bad_translations fallback
tuple, PRODUCT_NAMES in verify_locales and the TS parity test, and
check_locale_garbage. Pure functions only; no MT engine is called.
"""
from __future__ import annotations

import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import bad_translations as bt  # noqa: E402
import check_locale_garbage as garbage  # noqa: E402
import dnt_terms  # noqa: E402
import mt_fallback as mt  # noqa: E402
import verify_locales as vl  # noqa: E402


class TestSingleSource(unittest.TestCase):
    def test_every_stage_reads_the_same_list(self) -> None:
        self.assertIs(mt._DO_NOT_TRANSLATE, dnt_terms.TERMS)
        self.assertEqual(bt._brand_terms(), dnt_terms.TERMS)
        self.assertEqual(vl.PRODUCT_NAMES, dnt_terms.PRODUCT_NAMES)
        self.assertIs(bt.PRODUCT_NAMES, dnt_terms.PRODUCT_NAMES)

    def test_terms_are_longest_first(self) -> None:
        lengths = [len(t) for t in dnt_terms.TERMS]
        self.assertEqual(lengths, sorted(lengths, reverse=True))

    def test_audit_gaps_are_now_shielded(self) -> None:
        # Terms the 2026-11-29 audit found unshielded.
        for term in ("JSON", "Ollama", "Markdown", "Saropa Log Capture"):
            masked, originals = mt.shield_placeholders(f"Open {term} now")
            self.assertNotIn(term, masked)
            self.assertIn(term, originals)

    def test_longer_term_masks_as_one_unit(self) -> None:
        masked, originals = mt.shield_placeholders("Install Saropa Log Capture")
        self.assertEqual(originals, ["Saropa Log Capture"])
        self.assertEqual(masked, "Install ZZ0ZZ")


class TestLoaderValidation(unittest.TestCase):
    def load(self, data: dict):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "dnt.json"
            path.write_text(json.dumps(data), encoding="utf-8")
            return dnt_terms._load(path)

    def test_valid_file(self) -> None:
        terms, names = self.load({"terms": ["Dart", "Code Health"], "product_names": ["Code Health"]})
        self.assertEqual(terms, ("Code Health", "Dart"))
        self.assertEqual(names, ("Code Health",))

    def test_malformed_files_fail_loudly(self) -> None:
        # An empty list would silently disable the shield and every check.
        bad = [
            {"terms": [], "product_names": []},
            {"terms": ["Dart", "Dart"], "product_names": []},
            {"terms": ["Dart"], "product_names": ["Code Health"]},
            {"product_names": []},
        ]
        for data in bad:
            with self.subTest(data=data), self.assertRaises(ValueError):
                self.load(data)


class TestOutputCheck(unittest.TestCase):
    def test_missing_terms_counts_shielded_spans(self) -> None:
        self.assertEqual(dnt_terms.missing_terms("Copy JSON", "Copiar JSON"), [])
        self.assertEqual(dnt_terms.missing_terms("Copy JSON", "Copiar jeson"), ["JSON"])
        # "Daemons" is not shielded (letter after the term), so it may translate.
        self.assertEqual(dnt_terms.missing_terms("Kill Daemons", "Démons"), [])
        # Inflected forms keep the term as a substring and pass.
        self.assertEqual(dnt_terms.missing_terms("on GitHub", "na GitHubie"), [])
        # Counted: naming a term twice and keeping one is a defect.
        self.assertEqual(dnt_terms.missing_terms("Dart and Dart", "Dart und Pfeil"), ["Dart"])

    def test_detector_flags_every_term(self) -> None:
        reasons = [r for _, r in bt.detect("Open Drift Advisor", "Abrir asesor de deriva", "es", [])]
        self.assertIn("dnt-term:Drift Advisor", reasons)
        reasons = [r for _, r in bt.detect("Open Code Health", "Codezustand öffnen", "de", [])]
        self.assertIn("product-name:Code Health", reasons)

    def test_terms_are_not_untranslated_words(self) -> None:
        # verify_locales: an identical value made only of terms is not a defect.
        self.assertEqual(vl.real_words("Ollama JSON", set()), [])
        self.assertEqual(vl.real_words("Open Ollama", set()), ["Open"])

    def test_garbage_check_strips_terms(self) -> None:
        # Without the strip, the four Latin words of the terms would make this
        # look like an untranslated sentence in a CJK locale.
        self.assertFalse(garbage._looks_like_untranslated_sentence(
            "Saropa Log Capture and Drift Advisor."))
        # Real untranslated prose is still caught.
        self.assertTrue(garbage._looks_like_untranslated_sentence(
            "Open the report in a new window."))


if __name__ == "__main__":
    unittest.main()
