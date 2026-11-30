"""Tests for the NLLB phrase-level splitter and the fallback report.

Run from the repo root::

    python extension/scripts/i18n/tests/test_phrase_split.py

No model ever loads: ``_split_into_phrases`` is pure, and ``_translate_via_phrases``
is exercised with ``nllb_translate`` stubbed. These pin the contract that a single
over-gate sentence is broken on clause/line boundaries (so NLLB keeps the work
instead of dropping to Google) WITHOUT splitting mid-URL, and that the split
rejoins byte-identically.
"""

from __future__ import annotations

import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import nllb_engine as ne  # noqa: E402 — path injected above
import mt_fallback as mt  # noqa: E402


class TestPhraseSplit(unittest.TestCase):
    def _rejoins(self, text: str) -> None:
        # The split must be lossless: separators are captured, so "".join is the
        # source byte-for-byte. A lossy split would silently corrupt translations.
        self.assertEqual("".join(ne._split_into_phrases(text)), text)

    def test_comma_list_splits_and_rejoins(self) -> None:
        text = "unused files, circular dependencies, import stats, dead imports"
        parts = [p for p in ne._split_into_phrases(text) if p.strip()]
        self.assertGreater(len(parts), 1)
        self._rejoins(text)

    def test_url_is_never_split_midtoken(self) -> None:
        # The ':' and '.' inside a URL have no trailing space, so the clause
        # patterns must not break it (a split URL would 404).
        text = "https://pub.dev/packages/saropa_lints"
        self.assertEqual(ne._split_into_phrases(text), [text])

    def test_markdown_link_block_splits_on_newlines(self) -> None:
        text = "[Learn more](https://pub.dev/x)\n[About](command:saropaLints.showAbout)"
        parts = [p for p in ne._split_into_phrases(text) if p.strip()]
        self.assertEqual(len(parts), 2)
        self._rejoins(text)

    def test_no_delimiter_returns_single(self) -> None:
        # Nothing to split -> caller stops recursing and reports the input.
        self.assertEqual(ne._split_into_phrases("just plain words here"), ["just plain words here"])

    def test_newline_preferred_over_comma(self) -> None:
        # Strongest boundary wins: a paragraph break splits before commas do.
        text = "a, b\nc, d"
        parts = [p for p in ne._split_into_phrases(text) if p.strip()]
        self.assertEqual(len(parts), 2)


class TestStrongPhraseBoundary(unittest.TestCase):
    """Pin which boundaries pre-split a terminator-less string BEFORE the first
    NLLB call. Semicolons/colons/dashes/line-breaks qualify; a bare comma and any
    URL/version colon do not (those must keep their sentence context / token)."""

    def test_colon_is_a_strong_boundary(self) -> None:
        # The real incident: a colon-introduced list under the token gate that
        # degenerated and burned the full deadline before this routing existed.
        text = "Run project-wide checks that single-file analysis cannot do: unused files, circular deps"
        self.assertTrue(ne._has_strong_phrase_boundary(text))

    def test_semicolon_and_dash_and_newline_are_strong(self) -> None:
        self.assertTrue(ne._has_strong_phrase_boundary("first clause; second clause"))
        self.assertTrue(ne._has_strong_phrase_boundary("label — detail follows"))
        self.assertTrue(ne._has_strong_phrase_boundary("line one\nline two"))

    def test_bare_comma_is_not_strong(self) -> None:
        # A comma inside one sentence keeps the sentence context NLLB needs; comma
        # splitting still happens, but only as a deeper fallback, never pre-emptively.
        self.assertFalse(ne._has_strong_phrase_boundary("Show the count, then refresh"))

    def test_url_and_version_colon_are_not_strong(self) -> None:
        # ':' / '.' with no trailing whitespace must never count (a split URL 404s).
        self.assertFalse(ne._has_strong_phrase_boundary("See https://example.com/path now"))
        self.assertFalse(ne._has_strong_phrase_boundary("Requires version 1.2.3 or newer"))

    def test_plain_sentence_is_not_strong(self) -> None:
        self.assertFalse(ne._has_strong_phrase_boundary("Show the count then refresh the view"))


class TestSubGateRouting(unittest.TestCase):
    """nllb_translate must pre-split a terminator-less, UNDER-gate string on its
    strong boundary, so a colon list never reaches the single-shot call that used
    to time out. The model is stubbed; no inference runs."""

    def test_colon_string_routes_to_phrase_split_before_single_shot(self) -> None:
        text = "Do this: alpha and beta"  # one sentence, has a colon, short
        # Neutralize an ambient SAROPA_SKIP_NLLB=1 (the suite often runs with it)
        # so the routing under test is actually reached rather than short-circuited.
        with mock.patch.dict(os.environ, {"SAROPA_SKIP_NLLB": "0"}), \
             mock.patch.object(ne, "_ensure_model", return_value=True), \
             mock.patch.object(ne, "_translate_via_phrases", return_value="SPLIT") as via_phrases, \
             mock.patch.object(ne, "_translate_batch_with_deadline") as single_shot:
            out = ne.nllb_translate(text, "de")
        self.assertEqual(out, "SPLIT")
        via_phrases.assert_called_once()
        # The whole point: the degenerating single-shot path is never reached.
        single_shot.assert_not_called()


class TestTranslateViaPhrases(unittest.TestCase):
    def test_translates_each_clause_and_rejoins(self) -> None:
        # Stub prefixes each clause (a genuine change, not a case-only echo the
        # guard would reject). Separators/newlines must survive the rejoin.
        text = "alpha\nbeta\ngamma"
        with mock.patch.object(ne, "nllb_translate", side_effect=lambda s, t: "x" + s):
            out = ne._translate_via_phrases(text, "ar")
        self.assertEqual(out, "xalpha\nxbeta\nxgamma")

    def test_returns_none_when_unsplittable(self) -> None:
        with mock.patch.object(ne, "nllb_translate", side_effect=lambda s, t: "x" + s):
            self.assertIsNone(ne._translate_via_phrases("oneword", "ar"))

    def test_partial_failure_keeps_english_clause(self) -> None:
        # A clause NLLB can't do stays English while the rest translate — never a
        # silent drop of the whole string.
        def stub(s: str, t: str):
            return None if "beta" in s else "x" + s

        with mock.patch.object(ne, "nllb_translate", side_effect=stub):
            out = ne._translate_via_phrases("alpha\nbeta\ngamma", "ar")
        self.assertEqual(out, "xalpha\nbeta\nxgamma")


class TestFallbackLog(unittest.TestCase):
    def setUp(self) -> None:
        mt.reset_engine_stats()  # also clears the fallback log

    def test_english_left_is_recorded(self) -> None:
        # Qwen (the primary engine) and Google both fail -> string left English -> must be reported.
        with mock.patch.object(mt, "_primary_engine", return_value="qwen"), \
             mock.patch.object(mt, "_mt_env_enabled", return_value=True), \
             mock.patch.object(mt, "_qwen_fetch", return_value=None), \
             mock.patch.object(mt, "_google_fetch", return_value=None):
            mt.machine_translate("Untranslatable thing", "ar", cache={})
        self.assertIn(("ar", "english", "Untranslatable thing"), mt.fallback_log())

    def test_google_fallback_under_qwen_is_recorded(self) -> None:
        # Qwen declined, Google produced it -> reported as a google fallback.
        with mock.patch.object(mt, "_primary_engine", return_value="qwen"), \
             mock.patch.object(mt, "_mt_env_enabled", return_value=True), \
             mock.patch.object(mt, "_qwen_fetch", return_value=None), \
             mock.patch.object(mt, "_google_fetch", return_value="ترجمة"):
            mt.machine_translate("Hello there", "ar", cache={})
        self.assertIn(("ar", "google", "Hello there"), mt.fallback_log())

    def test_qwen_success_not_recorded(self) -> None:
        with mock.patch.object(mt, "_primary_engine", return_value="qwen"), \
             mock.patch.object(mt, "_mt_env_enabled", return_value=True), \
             mock.patch.object(mt, "_qwen_fetch", return_value="ترجمة جيدة"):
            mt.machine_translate("Hello there", "ar", cache={})
        self.assertEqual(mt.fallback_log(), [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
