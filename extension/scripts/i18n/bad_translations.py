#!/usr/bin/env python3
"""Detect (and optionally purge) machine translations that are mechanically wrong.

No network, no MT engine, stdlib only. Three entry points share one detector:

  * CLI report   python bad_translations.py            -> per-locale counts + candidates file
  * CLI gate     python bad_translations.py --check    -> exit 1 if any HARD flag ships
  * Auto-prune   prune_bad_cache_entries() is called by generate_locales.py on every
                 generation run, so a flagged cache entry becomes a gap that the normal
                 gap-fill re-translates -- no manual purge step.

HARD flags are unambiguous defects (safe to auto-delete). SOFT flags are heuristics
that need a human glance, so they are reported but never auto-purged.
Measured failure classes this targets (see project_i18n_mt_engine memory): NLLB bare
"ZZ" sentinel leaks, "⁇" for em-dash, hallucinated continuations on short labels,
Qwen word-sense errors on domain terms (via the blocklist).
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import unicodedata
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))  # sibling imports work whether run as script or module

from verify_locales import (  # noqa: E402  (path tweak above must run first)
    BACKTICK, PH, PRODUCT_NAMES, URL, WORD, discover, flatten, placeholder_problems, suspicious,
)
from dnt_terms import TERMS as DNT_TERMS, missing_terms  # noqa: E402

EXT = HERE.parent.parent
BLOCKLIST_PATH = HERE / "bad_translations_blocklist.json"

# Leaked shield sentinel (any digit-dropped variant), the "⁇" an engine emits for
# characters it cannot render, the raw shield code points, and LLM chat-template
# tokens. A bare "ZZ" is only a leak when English did not contain it.
#  "_PH0_" / "PH1__" / Cyrillic "ПХ0" are placeholder-shield variants an engine
# echoed back as text (seen in tr/uk/sw/ko output).
_LEAK_RE = re.compile(r"ZZ|q\d+q|⁇|[﷐﷑]|<\||\|>|\[/?INST\]|/no_think|_?PH\d+_*|ПХ\d")

# Characters that prove a locale's output is in its own script. A string that is
# real English prose but has none of these was left untranslated or mangled.
_SCRIPT_RANGES = {
    "ar": "؀-ۿ", "fa": "؀-ۿ", "ur": "؀-ۿ", "he": "֐-׿",
    "hi": "ऀ-ॿ", "bn": "ঀ-৿", "th": "฀-๿",
    "ja": "぀-ヿ一-鿿", "zh": "一-鿿", "ko": "가-힣ᄀ-ᇿ",
    "ru": "Ѐ-ӿ", "uk": "Ѐ-ӿ",
}
_SCRIPT_RE = {loc: re.compile(f"[{rng}]") for loc, rng in _SCRIPT_RANGES.items()}

# The check above only asks "is any of the locale's own script present", and only
# for the 12 non-Latin locales. This table drives the opposite check for EVERY
# locale (Latin ones included): a letter from a script the locale does not write.
_FOREIGN_SCRIPTS = {
    "Arabic": r"؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿",
    "Hebrew": r"֐-׿",
    "Cyrillic": r"Ѐ-ԯ",
    "Devanagari": r"ऀ-ॿ",
    "Bengali": r"ঀ-৿",
    "Thai": r"฀-๿",
    "Han": r"㐀-䶿一-鿿",
    "kana": r"぀-ヿ",
    "Hangul": r"ᄀ-ᇿ㄰-㆏가-힯",
}
_FOREIGN_RE = {name: re.compile(f"[{rng}]") for name, rng in _FOREIGN_SCRIPTS.items()}
# Non-Latin scripts each locale writes; a locale not listed writes none of them.
# ko keeps Han because single Han characters are legitimate there (longer runs are
# check_locale_garbage's rule).
_OWN_SCRIPTS = {
    "ar": {"Arabic"}, "fa": {"Arabic"}, "ur": {"Arabic"}, "he": {"Hebrew"},
    "hi": {"Devanagari"}, "bn": {"Bengali"}, "th": {"Thai"},
    "ja": {"Han", "kana"}, "zh": {"Han"}, "ko": {"Hangul", "Han"},
    "ru": {"Cyrillic"}, "uk": {"Cyrillic"},
}

# Output more than this many times the English length (plus slack) is a model
# running on past the source (hallucinated continuation), not a translation.
_BLOWUP_FACTOR = 4
_BLOWUP_SLACK = 10
# Low floor on purpose: NLLB's measured failure was hallucinated continuations on
# SHORT labels ("Refresh" -> a full invented sentence), so short sources must count.
_MIN_EN_LEN_FOR_BLOWUP = 3

# Qwen echoed its own numbered instructions ("Strict rules:\n1. Return ONLY the
# translated string...") into values, sometimes with no translation after them.
# UI copy never starts a line with "1.", so a numbered line the English lacks is
# the prompt. The second branch is the same leak with its newlines collapsed.
_PROMPT_LIST_RE = re.compile(r"(?m)^\s*[1-4]\.\s|\b1\.\s.*\b2\.\s.*\b3\.\s", re.S)

# NLLB looped words and clauses: "Linea Linea Linea Linea", "PR PR PR ...",
# "kwa kipindi kwa kipindi ...". One to three words repeated 3+ times in a row.
_LOOP_RE = re.compile(r"(?<!\w)((?:\w+[\s,]+){0,2}\w+)(?:[\s,]+\1(?!\w)){2,}", re.I)

# Whole-value length check for long sources, separate from the prose blowup above:
# a leaked prompt keeps the source's code spans and links, so prose stripping can
# hide it. Every 40+ character value above 2.5x English on 2026-11-27 was a leak or
# a loop; after the repairs the highest remaining ratio was 2.50.
_OVERLONG_MIN_EN = 40
_OVERLONG_FACTOR = 2.5

# CJK labels loop without spaces ("メニューメニューメヌー", "版本版本版本的版本"),
# which _LOOP_RE cannot see because it needs word breaks. Flag a 3+ character run
# repeated back to back, a 2-character run three times, or one character four
# times. Thai is left out: it legitimately doubles words (ที่ที่, นาทีที่).
# Measured 2026-11-27: 50 hits in the old zh/ja/ko catalogs, 0 after the repairs.
_CJK = "[぀-ヿ㐀-鿿가-힯]"
_CJK_LOOP_RE = re.compile(rf"({_CJK}{{3,}})\1|({_CJK}{{2}})\2\2|({_CJK})\3\3\3")

# Sentences NLLB invented ("Es el nombre de la persona que tiene", "là người có
# thể", "没有一个人"), shared with the TypeScript parity test. A phrase is excused
# only when the English matches its en_excuse regex.
INVENTED_PHRASES_PATH = HERE / "invented_phrases.json"
_invented_cache: dict[str, list[tuple[str, re.Pattern | None]]] | None = None


# Sindhi shares the Arabic script with Urdu, so the wrong-script check passes it, and
# NLLB wrote Sindhi into ur values ("Remove" shipped as a Sindhi word). These code
# points belong to Sindhi (some also to Saraiki or Pashto) and none is in the Urdu
# alphabet, whose own retroflex and nasal letters are U+0679, U+0688, U+0691, U+06BA.
# Sindhi text that uses only shared letters still passes.
_SINDHI_ONLY_RE = re.compile(
    "[ٺٻٽٿڀڃڄڇڊڌڍڏ"
    "ڙڦڪڱڳڻ۽۾]"
)


# Arabic code points Urdu does not write: yeh U+064A, kaf U+0643, teh marbuta
# U+0629, alef maksura U+0649 (Urdu uses U+06CC, U+06A9, U+06C1/U+06C3). Arabic
# words spelled only with shared letters still pass; a check on the "al-" article
# would also hit real Urdu such as "fi al-hal". Same set as ARABIC_IN_UR in the
# TS parity test.
_ARABIC_IN_UR_RE = re.compile("[\u064a\u0643\u0629\u0649]")

def _unexcused(rx: re.Pattern, en: str, loc: str) -> str | None:
    """First character of *loc* matching *rx* that English does not itself contain.

    Every match is examined: an excused letter earlier in the value must not hide
    a later one that English lacks.
    """
    return next((ch for ch in rx.findall(loc) if ch not in en), None)


def _foreign_script_flags(en: str, loc: str, locale: str) -> list[tuple[str, str]]:
    """HARD flag for letters of a script *locale* does not write.

    Only letters count (Unicode category L*), so shared punctuation such as the
    danda used by both Hindi and Bengali never trips it. A letter English itself
    contains (a language name in a picker) is excused.
    """
    own = _OWN_SCRIPTS.get(locale, set())
    for name, rx in _FOREIGN_RE.items():
        if name in own:
            continue
        for ch in rx.findall(loc):
            if ch not in en and unicodedata.category(ch).startswith("L"):
                return [("hard", f"foreign-script:{name} U+{ord(ch):04X}")]
    return []


def _brand_terms() -> tuple[str, ...]:
    """Do-not-translate terms from do_not_translate.json (stdlib-only loader).

    Previously imported from mt_fallback with a hard-coded five-term fallback
    tuple, which was one more divergent copy of the list.
    """
    return DNT_TERMS


def _strip_literals(s: str) -> str:
    """Remove placeholders, code spans, URLs and brand names so only prose remains."""
    s = BACKTICK.sub(" ", s)
    s = URL.sub(" ", s)
    s = PH.sub(" ", s)
    for term in _brand_terms():
        s = s.replace(term, " ")
    return s


def load_blocklist(path: Path = BLOCKLIST_PATH) -> list[dict]:
    """Known-wrong renderings: {locale, en_regex, bad_regex}. Missing file = empty."""
    if not path.is_file():
        return []
    return json.loads(path.read_text(encoding="utf-8")).get("entries", [])


def detect(en: str, loc: str, locale: str, blocklist: list[dict]) -> list[tuple[str, str]]:
    """Return [(severity, reason)] for one translation; severity is 'hard' or 'soft'."""
    out: list[tuple[str, str]] = []
    if not loc.strip():
        # Empty output for a non-empty source is never valid.
        return [("hard", "empty")] if en.strip() else []

    # Leaked sentinels / control tokens. A token is excused only if English itself
    # contains it (e.g. a source that legitimately says "PH2" or "ZZ").
    for m in _LEAK_RE.finditer(loc):
        # Strip the "_" wrapper the regex adds so "PH2" in English excuses "_PH2_".
        if m.group(0).strip("_") in en:
            continue
        out.append(("hard", f"leak:{m.group(0)}"))
        break

    # Placeholder / code span / link drift versus English.
    for msg in placeholder_problems(en, loc):
        out.append(("hard", f"placeholder:{msg}"))

    prose = _strip_literals(en)
    letters = WORD.findall(prose)
    # Wrong script: real English prose in, none of the locale's script out.
    rx = _SCRIPT_RE.get(locale)
    # Require >=2 words (WORD = 3+ letter runs): a lone acronym/token ("URL",
    # "JSON") is legitimately kept in Latin by a correct translation; flagging it
    # made prune delete it on every run so the pending count never settled.
    if rx and loc != en and len(letters) >= 2 and not rx.search(loc):
        out.append(("hard", "wrong-script"))

    out.extend(_foreign_script_flags(en, loc, locale))

    # Sindhi or Arabic letters in an Urdu value, unless English carries the letter.
    if locale == "ur":
        for label, ur_rx in (("sindhi", _SINDHI_ONLY_RE), ("arabic-letter", _ARABIC_IN_UR_RE)):
            ch = _unexcused(ur_rx, en, loc)
            if ch:
                out.append(("hard", f"{label}:U+{ord(ch):04X}"))

    # A do-not-translate term (do_not_translate.json, case-sensitive) translated or
    # dropped. Every shielded term is checked, not only the two product names:
    # those were the only terms enforced on output before. Product names keep
    # their own reason prefix because the shipped-catalog gates key on it.
    for name in missing_terms(en, loc):
        kind = "product-name" if name in PRODUCT_NAMES else "dnt-term"
        out.append(("hard", f"{kind}:{name}"))

    # Hallucinated continuation: output vastly longer than the source.
    # Compare PROSE to PROSE: placeholders/brands are stripped from both sides, or a
    # placeholder-heavy source ("{pkg} {to} needs {dep} {range}") looks short in
    # English but long in the locale and false-flags a correct translation.
    n_en = len(prose.strip())
    n_loc = len(_strip_literals(loc).strip())
    if n_en >= _MIN_EN_LEN_FOR_BLOWUP and n_loc > _BLOWUP_FACTOR * n_en + _BLOWUP_SLACK:
        out.append(("hard", f"blowup:{n_loc}>{_BLOWUP_FACTOR}x{n_en}"))
    out.extend(_mt_echo_flags(en, loc))
    out.extend(_invented_flags(en, loc, locale))

    # Known-wrong renderings of domain terms (data-driven; add entries as found).
    for entry in blocklist:
        if entry.get("locale") not in (locale, "*"):
            continue
        if re.search(entry["en_regex"], en, re.I) and re.search(entry["bad_regex"], loc):
            out.append(("hard", f"blocklist:{entry['bad_regex']}"))

    # Short-label heuristics (verify_locales) are noisy -> soft, never auto-purged.
    sus = suspicious(en, loc)
    if sus:
        out.append(("soft", f"label:{sus[1]}"))
    return out


def _strip_marks(s: str) -> str:
    """Drop combining marks so Devanagari/Bengali/Thai words stay whole for \\w.

    Python's \\w excludes vowel signs (category M*), so "संदेश संदेश संदेश" split
    into fragments and the loop check missed it. Removing the marks changes every
    copy of a word the same way, so a repeat is still a repeat.
    """
    return "".join(ch for ch in s if not unicodedata.category(ch).startswith("M"))


def _mt_echo_flags(en: str, loc: str) -> list[tuple[str, str]]:
    """HARD flags for a leaked MT prompt, a looped word/clause, or an overlong value.

    Each check is excused when the English itself has the pattern, so a source that
    really is a numbered list or repeats a word is never flagged.
    """
    out: list[tuple[str, str]] = []
    if _PROMPT_LIST_RE.search(loc) and not _PROMPT_LIST_RE.search(en):
        out.append(("hard", "prompt-leak"))
    loop = _LOOP_RE.search(_strip_marks(loc))
    if loop and not _LOOP_RE.search(_strip_marks(en)):
        out.append(("hard", f"loop:{loop.group(1)[:20]}"))
    # Whole-string lengths on purpose; see the _OVERLONG_* comment.
    if len(en) >= _OVERLONG_MIN_EN and len(loc) > _OVERLONG_FACTOR * len(en):
        out.append(("hard", f"overlong:{len(loc)}>{_OVERLONG_FACTOR}x{len(en)}"))
    # Spaceless loop; English never contains CJK, so no excuse check is needed.
    cjk = _CJK_LOOP_RE.search(loc)
    if cjk:
        out.append(("hard", f"loop:{cjk.group(0)[:20]}"))
    return out


def load_invented_phrases(path: Path | None = None) -> dict[str, list[tuple[str, re.Pattern | None]]]:
    """Locale -> [(lowercased phrase, compiled en_excuse or None)], cached.

    A missing file yields {} so the detector degrades instead of crashing a run.
    """
    global _invented_cache
    if path is None and _invented_cache is not None:
        return _invented_cache
    p = path or INVENTED_PHRASES_PATH
    table: dict[str, list[tuple[str, re.Pattern | None]]] = {}
    if p.is_file():
        data = json.loads(p.read_text(encoding="utf-8")).get("phrases", {})
        for locale, items in data.items():
            # An empty en_excuse means the phrase is never legitimate.
            table[locale] = [
                (it["phrase"].lower(), re.compile(it["en_excuse"], re.I) if it.get("en_excuse") else None)
                for it in items
            ]
    if path is None:
        _invented_cache = table
    return table


def _invented_flags(en: str, loc: str, locale: str) -> list[tuple[str, str]]:
    """HARD flag for a known NLLB-invented phrase that the English does not justify."""
    low = loc.lower()
    for phrase, excuse in load_invented_phrases().get(locale, []):
        # Excused when the English really talks about the same thing (e.g. "person").
        if phrase in low and not (excuse and excuse.search(en)):
            return [("hard", f"invented:{phrase[:30]}")]
    return []


def prune_bad_cache_entries(
    cache: dict[str, str], locale: str, texts: list[str], dict_table: dict[str, str],
) -> int:
    """Auto-prune hook: drop cached translations with a HARD flag so the next
    gap-fill re-translates them. Checks every engine namespace, since the cache
    key depends on the engine that produced the entry. Returns number removed."""
    from mt_fallback import _cache_key, _provenance, drop_entry  # lazy: heavy module
    blocklist = load_blocklist()
    removed = 0
    for text in texts:
        if not text or text in dict_table:
            continue  # curated dictionary entries are never machine output
        for engine in ("qwen", "nllb", "google"):
            key = _cache_key(locale, text, engine)
            val = cache.get(key)
            if val is None:
                continue
            if _provenance.get(key) == "manual":
                continue  # manual overrides are authoritative, never auto-deleted
            if any(sev == "hard" for sev, _ in detect(text, val, locale, blocklist)):
                # drop_entry tells the shrink guard this loss is deliberate, so
                # a large --purge is not refused at save time.
                drop_entry(cache, key)
                removed += 1
    return removed


def scan_shipped(ext: Path) -> dict[str, list[dict]]:
    """Scan shipped locale files (runtime + manifest) -> {locale: [finding]}."""
    blocklist = load_blocklist()
    fams, locales = discover(ext)
    found: dict[str, list[dict]] = {l: [] for l in locales}
    for fam, (src, pathfn) in fams.items():
        en = flatten(json.loads(src.read_text(encoding="utf-8")))
        for locale in locales:
            p = pathfn(locale)
            if not p.is_file():
                continue
            loc_map = flatten(json.loads(p.read_text(encoding="utf-8")))
            for key, ev in en.items():
                lv = loc_map.get(key)
                if not isinstance(lv, str) or not isinstance(ev, str):
                    continue
                for sev, reason in detect(ev, lv, locale, blocklist):
                    found[locale].append({"family": fam, "key": key, "severity": sev,
                                          "reason": reason, "en": ev, "value": lv})
    return found


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--check", action="store_true", help="exit 1 if any HARD flag ships")
    ap.add_argument("--purge", action="store_true",
                    help="delete HARD-flagged entries from the MT cache (next generate refills)")
    # No default path here: the old default was one developer's machine path
    # (D:\tmp\...). Unset means a timestamped file under <ext>/reports/, the
    # same convention (and helper) the generator's audit reports use.
    ap.add_argument("--out", default=None,
                    help="candidates JSON (default: <ext>/reports/<day>/<stamp>_bad_translations.json)")
    ap.add_argument("--ext", default=str(EXT))
    args = ap.parse_args(argv)

    found = scan_shipped(Path(args.ext))
    hard = Counter()
    soft = Counter()
    for locale, items in found.items():
        for it in items:
            (hard if it["severity"] == "hard" else soft)[locale] += 1
    print(f"{'locale':8}{'hard':>6}{'soft':>6}")
    for locale in sorted(found):
        print(f"{locale:8}{hard[locale]:>6}{soft[locale]:>6}")
    total_hard = sum(hard.values())
    print(f"TOTAL hard={total_hard} soft={sum(soft.values())}")

    if not args.check:
        if args.out:
            out = Path(args.out)
        else:
            # Lazy: generate_locales imports this module, and the report helper
            # is only needed when a candidates file is actually written.
            from generate_locales import timestamped_report_path
            out = timestamped_report_path(Path(args.ext), "bad_translations.json")
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(json.dumps(found, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"candidates -> {out}")

    if args.purge:
        # Purge works on the cache (the generator's source of truth); the shipped
        # files are rewritten from it on the next generate run.
        from mt_fallback import (
            load_mt_cache, load_provenance, rescue_on_refusal, save_mt_cache,
            save_provenance,
        )
        # Cache and provenance are gitignored, so a wrong purge is otherwise
        # unrecoverable. The guarded save copies BOTH files to rotated,
        # timestamped backups under .cache/backups/ before overwriting them; the
        # single .json.bak this used to write was overwritten by the next purge
        # and never covered provenance. A load error now raises instead of
        # purging (and then saving) an empty cache.
        cache = load_mt_cache()
        load_provenance()
        removed = 0
        for locale, items in found.items():
            # Only English sources that carry a HARD flag are candidates; the prune
            # re-runs the detector on the CACHED value, so a clean cache entry stays.
            texts = sorted({it["en"] for it in items if it["severity"] == "hard"})
            removed += prune_bad_cache_entries(cache, locale, texts, {})
        # A refused save must name its side files and exit, not print a traceback.
        with rescue_on_refusal(cache):
            save_mt_cache(cache)
            save_provenance()
        print(f"purged {removed} cache entr{'y' if removed == 1 else 'ies'}; "
              "run generate_translations.py to refill them")
    if args.check:
        return 1 if total_hard else 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
