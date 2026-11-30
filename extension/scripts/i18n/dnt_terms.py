"""Loader for do_not_translate.json, the one list of terms MT must leave verbatim.

Before this module, five stages each kept their own copy (the MT shield, a
bad_translations fallback tuple, PRODUCT_NAMES in verify_locales and in the
TypeScript parity test, and check_locale_garbage's PROTECTED_TOKENS), with
different contents: "JSON", "Ollama", "Markdown" and "Saropa Log Capture" were
not shielded at all, and only two product names were checked on output. Every
stage now reads the same file through this module (the TS test reads the JSON
directly).

Stdlib only, so the detectors keep working without the MT dependencies.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

DNT_PATH = Path(__file__).resolve().parent / "do_not_translate.json"


def _load(path: Path = DNT_PATH) -> tuple[tuple[str, ...], tuple[str, ...]]:
    """Return ``(terms, product_names)`` from *path*, validated.

    Raises ValueError on a malformed file: a silently empty term list would
    disable the shield and every output check at once, so it must fail loudly.
    """
    data = json.loads(path.read_text(encoding="utf-8"))
    terms = data.get("terms")
    names = data.get("product_names")
    if not isinstance(terms, list) or not terms or not all(isinstance(t, str) and t for t in terms):
        raise ValueError(f"{path}: 'terms' must be a non-empty list of non-empty strings")
    if not isinstance(names, list) or not all(isinstance(n, str) and n for n in names):
        raise ValueError(f"{path}: 'product_names' must be a list of non-empty strings")
    # A duplicate would shield the same span twice and hides an editing mistake.
    dupes = sorted({t for t in terms if terms.count(t) > 1})
    if dupes:
        raise ValueError(f"{path}: duplicate terms {dupes}")
    # Product names are gated on output, so they must also be shielded before MT;
    # otherwise the gate would fail values the shield never protected.
    missing = [n for n in names if n not in terms]
    if missing:
        raise ValueError(f"{path}: product_names not listed in terms: {missing}")
    # Longest first, so a shorter term cannot shield inside a longer one ("Saropa
    # Lints" must be masked as a unit before bare "Saropa" grabs its first word).
    # sorted() is stable, so equal lengths keep the file's order.
    ordered = tuple(sorted(terms, key=len, reverse=True))
    return ordered, tuple(names)


# Shielded before MT and checked on output, longest first.
TERMS, PRODUCT_NAMES = _load()


# Word-boundary pattern per term (no ASCII letter on either side): exactly the
# spans the MT shield masks. "Daemon" is shielded, "Daemons" is not.
TERM_PATTERNS: dict[str, re.Pattern[str]] = {
    t: re.compile(rf"(?<![A-Za-z]){re.escape(t)}(?![A-Za-z])") for t in TERMS
}


def strip_terms(text: str) -> str:
    """*text* with every do-not-translate term blanked, as whole words only.

    Plain substring removal also cut a term out of longer words ("PIDs",
    "Daemons"), leaving fragments that changed what the word counts saw.
    Patterns run longest first, so "Saropa Lints" goes as one unit.
    """
    for pattern in TERM_PATTERNS.values():
        text = pattern.sub(" ", text)
    return text


def missing_terms(english: str, value: str, terms: tuple[str, ...] = TERMS) -> list[str]:
    """Terms the shield protected in *english* that *value* lost, in *terms* order.

    English side: word-boundary count, i.e. only the spans the shield masked, so
    "Flutter Daemons" (not shielded) is free to translate. Value side: plain
    substring count, because inflecting languages glue suffixes onto a kept name
    (Polish "GitHubie", Japanese "DartSDK"), which is correct output. Counting
    (not presence) means a value naming a term twice cannot drop one of the two.
    """
    return [t for t in terms if value.count(t) < len(TERM_PATTERNS[t].findall(english))]
