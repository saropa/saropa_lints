#!/usr/bin/env python3
"""Generate extension locale files from English JSON sources.

Usage:
    py -3 extension/scripts/i18n/generate_locales.py              # English placeholders only
    py -3 extension/scripts/i18n/generate_locales.py --translate   # machine-translate via Google
    py -3 extension/scripts/i18n/generate_locales.py --translate --locales bn,de
"""

from __future__ import annotations

import argparse
import re  # pure-term check in _is_pure_dnt_term
import signal
import sys
import time
from collections.abc import Callable  # shipped-value filter type
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

# Force UTF-8 stdout/stderr so non-Latin translated text (Bengali, Arabic,
# Chinese, etc.) prints correctly on Windows consoles that default to cp1252.
if sys.stdout.encoding != "utf-8":
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]
if sys.stderr.encoding != "utf-8":
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]

from dictionaries import COGNATES, DO_NOT_TRANSLATE, TRANSLATIONS
from json_io import read_json, write_json
import coverage_report
from english_manifest import english_manifest_locales, sync_english_manifests
from check_locale_garbage import flatten, scan_catalog
from locale_catalog_check import (
    catalog_paths,
    find_extra_keys,
    find_missing_keys,
    find_stale_dictionary_entries,
    find_unbacked_values,
)
from bad_translations import detect, load_blocklist, prune_bad_cache_entries
from dnt_terms import strip_terms
from mt_fallback import (
    active_engine_name,
    cache_lookup,
    cache_lookup_any,
    cache_set,
    cache_unset,
    count_pending_translations,
    describe_engine_availability,
    engine_stats_for,
    fallback_log,
    load_mt_cache,
    _cache_value_problem,
    manual_block_reason,
    manual_blocked,
    manual_problems,
    manual_value,
    shippable_manual,
    load_provenance,
    low_quality_entries,
    prefetch_machine_translations,
    provenance_of,
    prune_all,
    prune_low_quality,
    request_stop,
    reset_engine_stats,
    save_mt_cache,
    rescue_on_refusal,
    save_provenance,
    should_skip_machine_translate,
    stop_requested,
)
from term_color import c
from tree_translate import apply_string_map, collect_unique_strings
from translator import HybridTranslator
from vram_report import print_vram_report


@dataclass
class LocaleStats:
    """Per-locale audit counters.

    ``translated`` and ``skipped`` together cover every string we are okay
    with leaving unchanged or rendering in the target language. ``missing``
    is the actionable number: strings that should have a translation but
    came back identical to English (no dict entry, MT off or failed).
    """

    total: int
    translated: int
    skipped: int
    missing: int
    # The English strings behind ``skipped``, so a catalog defect on one of them
    # moves it to missing instead of being counted in both columns.
    skipped_texts: frozenset[str] = frozenset()


def _check_dictionary_locale_integrity() -> list[str]:
    """Detect dictionary entries placed under the wrong locale section.

    Parses dictionaries.py via AST to extract which locale key each entry
    belongs to structurally (by source position), then compares against the
    runtime TRANSLATIONS dict. A mismatch means an edit tool placed an entry
    in the wrong locale's block — a silent misroute that makes the passthrough
    invisible to compute_stats.
    """
    import ast
    import pathlib

    src_path = pathlib.Path(__file__).parent / "dictionaries.py"
    tree = ast.parse(src_path.read_text(encoding="utf-8"))

    # Find the TRANSLATIONS = { ... } assignment.
    trans_node = None
    for node in ast.walk(tree):
        if isinstance(node, ast.Assign):
            for target in node.targets:
                if isinstance(target, ast.Name) and target.id == "TRANSLATIONS":
                    trans_node = node.value
                    break

    if trans_node is None or not isinstance(trans_node, ast.Dict):
        return []

    # Walk the AST dict: top-level keys are locale codes, values are dicts of entries.
    misroutes: list[str] = []
    for locale_key_node, locale_val_node in zip(trans_node.keys, trans_node.values):
        if not isinstance(locale_key_node, ast.Constant) or not isinstance(locale_val_node, ast.Dict):
            continue
        ast_locale = locale_key_node.value
        runtime_entries = TRANSLATIONS.get(ast_locale, {})
        # Track keys seen in this locale section to detect duplicates (Python
        # keeps only the last value, silently dropping earlier entries).
        seen_in_section: dict[str, int] = {}
        for entry_key_node in locale_val_node.keys:
            if not isinstance(entry_key_node, ast.Constant):
                continue
            entry_key = entry_key_node.value
            if entry_key in seen_in_section:
                # Duplicate key — the earlier entry on the listed line is dead code.
                misroutes.append(
                    f"  {ast_locale}: {entry_key!r} (line {entry_key_node.lineno}) "
                    f"— DUPLICATE of line {seen_in_section[entry_key]}; "
                    f"Python keeps only the last value"
                )
            seen_in_section[entry_key] = entry_key_node.lineno
            if entry_key not in runtime_entries:
                # AST says this key is under locale X, but runtime dict disagrees.
                # Find which locale the runtime dict actually holds this key under.
                actual_locale = next(
                    (loc for loc, entries in TRANSLATIONS.items()
                     if entry_key in entries and loc != ast_locale),
                    None,
                )
                hint = (
                    f" (runtime has it under {actual_locale!r})"
                    if actual_locale else ""
                )
                misroutes.append(
                    f"  {ast_locale}: {entry_key!r} (line {entry_key_node.lineno}) "
                    f"— present in AST but missing from runtime "
                    f"TRANSLATIONS[{ast_locale!r}]{hint}"
                )

    if misroutes:
        print(
            c("yellow", f"  ⚠ {len(misroutes)} dictionary entry(ies) appear misrouted "
                        "(source position does not match runtime key):"),
        )
        for line in misroutes:
            print(c("yellow", line))
        print()
    return misroutes


def _check_dictionary_drift(english_strings: set[str]) -> list[str]:
    """Warn when a curated dictionary key does not match any English source string.

    If the en.json wording changes (e.g., "Analyzer plugin" → "Analyzer Plugin"),
    the curated entry silently stops matching and MT takes over — causing the exact
    regression the dictionary was supposed to prevent. This check catches that drift
    at the start of every run.
    """
    # Curated passthroughs (English == translation) are intentional and harmless
    # even if the source disappears, so only flag entries that actually translate.
    orphans: list[str] = []
    for locale, entries in TRANSLATIONS.items():
        for en_key, translation in entries.items():
            if en_key == translation:
                # Passthrough — not a real translation, safe to ignore.
                continue
            if en_key not in english_strings:
                orphans.append(f"  {locale}: {en_key!r} → {translation!r}")
    if orphans:
        print(
            c("yellow", f"  ⚠ {len(orphans)} curated dictionary key(s) no longer "
                        "match any English source string (stale or renamed):"),
        )
        for line in orphans:
            print(c("yellow", line))
        print(
            c("gray", "    Fix: update the key in dictionaries.py to match "
                      "the current en.json / package.nls.json wording."),
        )
        print()
    return orphans


def _check_dnt_collisions(english_strings: set[str]) -> list[str]:
    """Warn when a DO_NOT_TRANSLATE entry appears as a substring of a longer source string.

    A DO_NOT_TRANSLATE entry forces every locale to keep the English verbatim.
    If the same word appears embedded in a longer translatable string, the
    passthrough is fine (it only matches exact strings), but it signals that the
    word may need real translation in those longer phrases — worth reviewing.

    Skips two known-safe patterns:
    - Prefix matches: the longer string starts with the keyword (format-string
      extensions like ``{grade} · {score}/100 · Gate failing``).
    - Short keywords inside long prose: a keyword ≤15 chars inside a string
      ≥5× longer is a word embedded in a sentence that MT translates fully.
    """
    collisions: list[str] = []
    for keyword in DO_NOT_TRANSLATE:
        for source in english_strings:
            # Skip exact matches — that's the intended passthrough.
            if source == keyword:
                continue
            if keyword not in source:
                continue
            # Skip format-string prefix extensions (e.g. score + "· Gate failing").
            if source.startswith(keyword):
                continue
            # Skip short keywords embedded in much longer prose — MT handles
            # the surrounding sentence. Empirical basis (2026-09-05): smallest
            # real ratio is 37.8× ("Web" in a 189-char string); 5× is a
            # conservative floor that avoids false alarms without masking
            # genuine collisions. Re-validate if adding keywords longer than
            # ~30 chars or source strings shorter than ~50 chars.
            if len(keyword) <= 15 and len(source) >= 5 * len(keyword):
                continue
            collisions.append(
                f"  DO_NOT_TRANSLATE {keyword!r} appears inside: "
                f"{source[:80]!r}{'…' if len(source) > 80 else ''}"
            )
    if collisions:
        print(
            c("yellow", f"  ⚠ {len(collisions)} DO_NOT_TRANSLATE collision(s) — "
                        "a passthrough keyword appears inside a longer source string:"),
        )
        for line in collisions:
            print(c("yellow", line))
        print(
            c("gray", "    Review: the longer string still gets translated normally, "
                      "but the keyword inside it may need a real translation in some locales."),
        )
        print()
    return collisions


def _check_cognate_drift(english_strings: set[str]) -> list[str]:
    """Warn when a COGNATES key does not match any English source string.

    Same purpose as ``_check_dictionary_drift``: if the English wording changes,
    the cognate passthrough silently stops matching and MT takes over for those
    locales — the audit then flags them as missing again.
    """
    orphans: list[str] = []
    for en_key, locales in COGNATES.items():
        if en_key not in english_strings:
            orphans.append(
                f"  COGNATES[{en_key!r}] ({', '.join(locales)}) — "
                f"no matching English source string"
            )
    if orphans:
        print(
            c("yellow", f"  ⚠ {len(orphans)} COGNATES key(s) no longer match "
                        "any English source string (stale or renamed):"),
        )
        for line in orphans:
            print(c("yellow", line))
        print(
            c("gray", "    Fix: update or remove the key in dictionaries.py "
                      "COGNATES to match the current en.json wording."),
        )
        print()
    return orphans


def _validate_cognates() -> list[str]:
    """Deep-validate COGNATES entries: conflict and redundancy checks.

    Returns a list of warning/error lines (empty = clean). Checks:
    1. A locale already has a *different* curated translation for the string —
       the cognate claim contradicts a hand-written translation. This is an
       error because the cognate is wrong for that locale.
    2. The string is also in DO_NOT_TRANSLATE — the cognate entry is redundant
       because DO_NOT_TRANSLATE already covers every locale.

    Runs AFTER the COGNATES merge into TRANSLATIONS (import-time). The conflict
    check still works because ``setdefault`` preserves pre-existing curated
    entries: if ``de`` already had ``"Source": "Quelle"``, the merge was a no-op
    and ``TRANSLATIONS["de"]["Source"]`` still returns ``"Quelle"`` (≠ en_key),
    which this check catches.
    """
    issues: list[str] = []
    dnt_set = set(DO_NOT_TRANSLATE)
    for en_key, locales in COGNATES.items():
        # Redundancy: already in DO_NOT_TRANSLATE (covers all locales).
        if en_key in dnt_set:
            issues.append(
                f"  COGNATES[{en_key!r}] is already in DO_NOT_TRANSLATE "
                f"(covers all locales) — remove from COGNATES"
            )
            continue
        for locale in locales:
            existing = TRANSLATIONS.get(locale, {}).get(en_key)
            # Conflict: a curated translation that differs from the passthrough
            # means the cognate claim is wrong for this locale.
            if existing is not None and existing != en_key:
                issues.append(
                    f"  COGNATES[{en_key!r}] claims {locale} is a cognate, "
                    f"but {locale} already has translation: {existing!r}"
                )
    if issues:
        print(
            c("yellow", f"  ⚠ {len(issues)} COGNATES issue(s):"),
        )
        for line in issues:
            print(c("yellow", line))
        print()
    return issues


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Generate extension locale JSON files.")
    parser.add_argument(
        "--locales",
        default=(
            "ar,bn,de,es,fa,fil,fr,he,hi,id,it,ja,ko,nl,pl,pt,ru,sw,th,tr,uk,ur,vi,zh"
        ),
        help=(
            "Comma-separated locale codes (default: full shipped set per "
            "plans/guides/EXTENSION_LOCALIZATION_GUIDE.md primary and secondary tiers)."
        ),
    )
    parser.add_argument(
        "--allow-english-fallback",
        action="store_true",
        help=(
            "Permit overwriting an existing non-English translation with the "
            "English source string (what happens when no MT engine is "
            "available). Without this flag the run aborts before writing."
        ),
    )
    parser.add_argument(
        "--fail-on-missing",
        action="store_true",
        help=(
            "Exit non-zero if any locale still has missing translations after "
            "this run. Used by the publish pipeline as a coverage gate so "
            "untranslated UI strings can never ship silently. Standalone dev "
            "runs omit this flag and always exit 0."
        ),
    )
    parser.add_argument(
        "--fail-on-drift",
        action="store_true",
        help=(
            "Exit non-zero if any curated dictionary key in dictionaries.py "
            "no longer matches an English source string. Catches stale keys "
            "that silently stop working after en.json renames. Pair with "
            "--fail-on-missing in the publish pipeline."
        ),
    )
    parser.add_argument(
        "--fail-on-stale",
        action="store_true",
        help=(
            "Exit non-zero if any dictionaries.py entry's English source text "
            "no longer exists in en.json / package.nls.json (a reworded string "
            "that would silently fall back to MT). Off by default: the audit "
            "only warns."
        ),
    )
    parser.add_argument(
        "--check-cognates",
        action="store_true",
        help=(
            "Validate COGNATES entries in dictionaries.py: warn when a cognate "
            "locale already has a different (non-passthrough) translation for "
            "the string, or when the entry overlaps with DO_NOT_TRANSLATE "
            "(redundant). Exits non-zero if any conflict is found."
        ),
    )
    parser.add_argument(
        "--mode",
        choices=["gaps", "upgrade", "all", "audit"],
        default=None,
        help=(
            "What to translate: 'gaps' = only untranslated strings; 'upgrade' = "
            "gaps PLUS re-translate low-quality (Google/English/NLLB) strings to Qwen; "
            "'all' = force re-translate everything except manual overrides; "
            "'audit' = translate nothing, only write the gaps + low-quality report "
            "to file. Omit on a terminal to choose from a menu (which also offers "
            "an abort option); defaults to 'gaps' non-interactively."
        ),
    )
    # Key-management subcommands — operate on the cache + provenance files only,
    # no translation run. Each returns immediately.
    parser.add_argument(
        "--show", nargs="+", metavar="LOCALE [FILTER]",
        help="List cached translations for LOCALE (English -> translation [engine]); optional FILTER substring.",
    )
    parser.add_argument(
        "--set", nargs=3, metavar=("LOCALE", "ENGLISH", "TRANSLATION"),
        help="Manually override one translation (provenance 'manual'; never re-translated).",
    )
    parser.add_argument(
        "--unset", nargs=2, metavar=("LOCALE", "ENGLISH"),
        help="Remove one cached translation so it is re-translated on the next run.",
    )
    parser.add_argument(
        "--sync-english", action="store_true",
        help=(
            "Only rewrite the intentionally-English manifest copies "
            "(english_manifest_locales.json) from package.nls.json. No translation."
        ),
    )
    parser.add_argument(
        "--strict-dnt",
        action="store_true",
        help=(
            "Treat DO_NOT_TRANSLATE collision warnings as errors (exit 1). "
            "Use in CI to block publishes when a passthrough keyword appears "
            "embedded in a longer translatable source string."
        ),
    )
    return parser.parse_args()


def split_locales(raw: str) -> list[str]:
    return [part.strip() for part in raw.split(",") if part.strip()]


def _sync_english(root: Path) -> None:
    """Refresh the intentionally-English manifest copies and name what changed."""
    for name in sync_english_manifests(root):
        print(f"[{c('blue', 'i18n')}] {c('green', 'wrote')} {name} (English copy)", flush=True)


def _translation_locales(locales: list[str], root: Path) -> list[str]:
    """*locales* without the intentionally-English manifest ones.

    Naming one in --locales must not machine translate it or give it coverage
    figures, so it is dropped here, before anything reads the list.
    """
    english = set(english_manifest_locales(root))
    for code in [loc for loc in locales if loc in english]:
        print(c("yellow", f"  {code}: manifest is intentionally English; not translated"))
    return [loc for loc in locales if loc not in english]


def compute_stats(
    mapping: dict[str, str], dict_table: dict[str, str]
) -> tuple[LocaleStats, list[str]]:
    """Return (stats, sorted missing-list) for a single locale's mapping.

    *dict_table* is the curated dictionary for the locale. When the dictionary
    explicitly stores ``"X": "X"``, that is a deliberate human decision to
    leave the string in English (proper nouns like ``OWASP``, brand names,
    filenames). Those entries count as translated, not missing — otherwise
    the audit keeps flagging strings the user already triaged.
    """
    translated = 0
    skipped: set[str] = set()
    missing: list[str] = []
    for src, out in mapping.items():
        if out != src:
            translated += 1
            continue
        # Output equals source. Three possibilities, in priority order:
        #   1. Curated passthrough: dict explicitly says "leave as English".
        #   2. Intentionally trivial: single letter / punctuation / pure {placeholder}.
        #   3. Genuinely missing: no dict entry and MT off/failed.
        if dict_table.get(src) == src:
            translated += 1
        elif should_skip_machine_translate(src):
            skipped.add(src)
        else:
            missing.append(src)
    return (
        LocaleStats(
            total=len(mapping),
            translated=translated,
            skipped=len(skipped),
            missing=len(missing),
            skipped_texts=frozenset(skipped),
        ),
        sorted(missing),
    )


def _pct(n: int, total: int) -> str:
    if total <= 0:
        return "  0%"
    # Same floor rule as the coverage JSON, so the audit table never prints 100%
    # for a locale that still has a gap.
    return f"{coverage_report.coverage_pct(n, total, total - n):4d}%"


def print_summary(stats_by_locale: dict[str, LocaleStats]) -> None:
    """Render a per-locale coverage table to stdout (colored if TTY)."""
    print()
    print(c("bold", "i18n translation audit"))
    header = f"  {'locale':<6}  {'total':>5}  {'translated':>10}  {'skipped':>7}  {'missing':>7}  {'coverage':>8}"
    print(c("gray", header))
    print(c("gray", "  " + "-" * (len(header) - 2)))

    grand = LocaleStats(total=0, translated=0, skipped=0, missing=0)
    for locale, s in stats_by_locale.items():
        # ``coverage`` here means: of strings that *needed* translation
        # (total minus intentionally skipped), how many actually got one.
        needs = max(0, s.total - s.skipped)
        coverage = _pct(s.translated, needs)
        missing_str = str(s.missing)
        missing_colored = c("green" if s.missing == 0 else "yellow", f"{missing_str:>7}")
        translated_colored = c("green", f"{s.translated:>10}")
        print(
            f"  {c('cyan', f'{locale:<6}')}  {s.total:>5}  {translated_colored}  "
            f"{s.skipped:>7}  {missing_colored}  {coverage:>8}"
        )
        grand.total += s.total
        grand.translated += s.translated
        grand.skipped += s.skipped
        grand.missing += s.missing

    print(c("gray", "  " + "-" * (len(header) - 2)))
    needs_total = max(0, grand.total - grand.skipped)
    total_coverage = _pct(grand.translated, needs_total)
    print(
        f"  {c('bold', 'TOTAL '):<6}  {grand.total:>5}  "
        f"{c('green', f'{grand.translated:>10}')}  "
        f"{grand.skipped:>7}  "
        f"{c('green' if grand.missing == 0 else 'yellow', f'{grand.missing:>7}')}  "
        f"{total_coverage:>8}"
    )


def print_missing_samples(missing_by_locale: dict[str, list[str]], sample_size: int = 3) -> None:
    """List the first few missing strings per affected locale (terminal preview)."""
    affected = {k: v for k, v in missing_by_locale.items() if v}
    if not affected:
        print()
        print(c("green", "  All requested locales fully translated."))
        return
    print()
    print(c("bold", "Locales with missing translations (sample):"))
    for locale, missing in affected.items():
        preview = ", ".join(repr(m[:60]) for m in missing[:sample_size])
        more = f" (+{len(missing) - sample_size} more)" if len(missing) > sample_size else ""
        print(f"  {c('cyan', locale)} {c('yellow', f'[{len(missing)}]')}: {preview}{more}")


def _invert_missing(missing_by_locale: dict[str, list[str]]) -> list[tuple[str, list[str]]]:
    """Return [(english, [locales missing it])] sorted by miss-count desc, then alphabetical.

    The high-count rows are the highest-leverage fixes: one dictionary entry
    can resolve a string across many locales at once.
    """
    rev: dict[str, list[str]] = {}
    for locale, strings in missing_by_locale.items():
        for src in strings:
            rev.setdefault(src, []).append(locale)
    for locales in rev.values():
        locales.sort()
    return sorted(rev.items(), key=lambda kv: (-len(kv[1]), kv[0]))


def _escape_for_python_string(text: str) -> str:
    """Escape *text* so it can sit inside a Python double-quoted string literal."""
    return text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def _append_crossreverse_section(lines: list[str], inverted: list[tuple[str, list[str]]]) -> None:
    lines.append("## Cross-locale missing — most-missed first")
    lines.append("")
    lines.append("One row per unique English string. The `locales` column lists every locale that lacks a translation for it. Rows at the top are the highest-leverage fixes — a single dictionary entry covering an N-locale string resolves N gaps.")
    lines.append("")
    lines.append("| Missing in | English | Locales |")
    lines.append("|---:|---|---|")
    for src, locales in inverted[:1000]:
        preview = src.replace("|", "\\|").replace("\n", "\\n")
        lines.append(f"| {len(locales)} | `{preview}` | {', '.join(f'`{l}`' for l in locales)} |")
    if len(inverted) > 1000:
        lines.append(f"| | ... and {len(inverted) - 1000} more unique strings | |")
    lines.append("")


def _append_paste_ready_section(lines: list[str], missing_by_locale: dict[str, list[str]]) -> None:
    lines.append("## Paste-ready dictionary stubs")
    lines.append("")
    lines.append("Drop these into `extension/scripts/i18n/dictionaries.py` under the matching locale key, then fill in each right-hand value. After editing, re-run `generate_translations.py` to regenerate the locale JSON.")
    lines.append("")
    for locale, missing in missing_by_locale.items():
        if not missing:
            continue
        lines.append(f"### `{locale}` — {len(missing)} entries")
        lines.append("")
        lines.append("```python")
        for src in missing:
            lines.append(f'    "{_escape_for_python_string(src)}": "",')
        lines.append("```")
        lines.append("")


def _append_low_quality_section(
    lines: list[str], low_quality_by_locale: dict[str, list[str]]
) -> None:
    """List cached entries that rank below Qwen (Google/English/NLLB/legacy
    provenance) and would be re-translated by mode `[2] upgrade`."""
    lines.append("## Low-quality translations (upgrade candidates)")
    lines.append("")
    affected = {k: v for k, v in low_quality_by_locale.items() if v}
    if not affected:
        lines.append("- None — no cached entry ranks below Qwen for the requested locales.")
        lines.append("")
        return
    lines.append(
        "These came from the Google/English/NLLB/legacy engines and would be "
        "re-translated via Qwen by mode `[2] upgrade`. Each row is a source "
        "string still served by a sub-Qwen translation."
    )
    lines.append("")
    for locale, entries in affected.items():
        lines.append(f"### `{locale}` — {len(entries)} low-quality")
        lines.append("")
        for src in entries[:500]:
            preview = src.replace("\n", "\\n")
            lines.append(f"- `{preview}`")
        if len(entries) > 500:
            lines.append(f"- ... and {len(entries) - 500} more")
        lines.append("")


def timestamped_report_path(root: Path, filename: str) -> Path:
    """Build a datetime-stamped, day-bucketed path under reports/ for an audit output.

    Audit logs MUST be datetime-stamped so successive runs never overwrite each
    other — each audit stays a durable, attributable record instead of a single
    mutable file that loses every prior run's findings. Layout matches the repo
    convention: reports/<YYYYMMDD>/<YYYYMMDD_HHMMSS>_<filename>. Local wall-clock
    time is used so the stamp reads as the operator's run time, not UTC.
    """
    now = datetime.now()
    day = now.strftime("%Y%m%d")
    stamp = now.strftime("%Y%m%d_%H%M%S")
    out_dir = root / "reports" / day
    out_dir.mkdir(parents=True, exist_ok=True)
    return out_dir / f"{stamp}_{filename}"


def write_audit_report(
    stats_by_locale: dict[str, LocaleStats],
    missing_by_locale: dict[str, list[str]],
    report_path: Path,
    low_quality_by_locale: dict[str, list[str]] | None = None,
) -> None:
    """Write the full audit (counts + every missing string + actionable stubs) to a markdown file.

    When *low_quality_by_locale* is supplied (audit-only mode), an extra section
    lists the sub-Qwen cached entries an 'upgrade' run would re-translate. Regular
    translation runs pass None and omit that section.
    """
    lines: list[str] = []
    lines.append("# i18n Translation Audit")
    lines.append("")
    lines.append(f"Generated: {datetime.now(timezone.utc).isoformat(timespec='seconds')}")
    lines.append("")
    lines.append("| Locale | Total | Translated | Skipped | Missing | Coverage |")
    lines.append("|---|---:|---:|---:|---:|---:|")
    for locale, s in stats_by_locale.items():
        needs = max(0, s.total - s.skipped)
        coverage = _pct(s.translated, needs).strip()
        lines.append(
            f"| `{locale}` | {s.total} | {s.translated} | {s.skipped} | {s.missing} | {coverage} |"
        )
    lines.append("")
    lines.append("## Definitions")
    lines.append("")
    lines.append("- **Total**: unique English strings collected from `package.nls.json` and `src/i18n/locales/en.json`.")
    lines.append("- **Translated**: locale output differs from source English.")
    lines.append("- **Skipped**: source is a single letter, punctuation-only, or pure `{placeholder}` — intentionally unchanged.")
    lines.append("- **Missing**: source needs translation but came back identical (no dictionary entry, MT off or failed).")
    lines.append("- **Coverage**: `Translated / (Total - Skipped)`.")
    lines.append("")

    # Low-quality block sits before the missing-strings early-return so it is
    # emitted even when every locale is gap-free (an upgrade can still be due).
    if low_quality_by_locale is not None:
        _append_low_quality_section(lines, low_quality_by_locale)

    affected = {k: v for k, v in missing_by_locale.items() if v}
    if not affected:
        lines.append("## Missing strings")
        lines.append("")
        lines.append("- None — all locales fully covered.")
        report_path.parent.mkdir(parents=True, exist_ok=True)
        report_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return

    # High-leverage view first: fix strings missing in many locales before the per-locale dumps.
    _append_crossreverse_section(lines, _invert_missing(affected))

    # Per-locale lists, paste-ready dict stubs, then plain bulleted lists for grep.
    _append_paste_ready_section(lines, affected)

    lines.append("## Per-locale missing (plain list)")
    lines.append("")
    for locale, missing in affected.items():
        lines.append(f"### `{locale}` — {len(missing)} missing")
        lines.append("")
        for src in missing[:500]:
            preview = src.replace("\n", "\\n")
            lines.append(f"- `{preview}`")
        if len(missing) > 500:
            lines.append(f"- ... and {len(missing) - 500} more")
        lines.append("")

    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_coverage_json(stats_by_locale: dict[str, LocaleStats], root: Path) -> None:
    """Write per-locale coverage to a JSON the extension imports at build time.

    The UI language picker reads this file to badge incomplete locales (e.g.
    "4% translated") so a user can never silently select a near-English UI. The
    numbers come from the SAME LocaleStats the audit/translate run computes, so
    the badge can never drift from measured reality.

    A partial run (``--locales bn,de``) only has stats for the locales it touched.
    Merge into any existing file rather than overwriting so those runs update just
    their own entries and leave the rest intact. English is always 100% — it is
    the source, never a translation target, so it never appears in stats_by_locale
    and is injected here.
    """
    path = root / "src" / "i18n" / "locale_coverage.json"
    existing: dict[str, object] = {}
    if path.is_file():
        try:
            existing = read_json(path)
        except (ValueError, OSError):
            # A corrupt/partial prior file must not abort a translation run;
            # rebuild from scratch instead of crashing the caller.
            existing = {}
    locales: dict[str, dict[str, int]] = dict(existing.get("locales", {}))  # type: ignore[arg-type]
    locales["en"] = {"coveragePct": 100, "missing": 0}
    # An intentionally-English locale is not a translation target: drop any entry.
    for code in english_manifest_locales(root):
        locales.pop(code, None)
    for locale, s in stats_by_locale.items():
        needs = max(0, s.total - s.skipped)
        pct = coverage_report.coverage_pct(s.translated, needs, s.missing)
        locales[locale] = {"coveragePct": pct, "missing": s.missing}
    payload = {
        "generated": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "note": (
            "GENERATED by extension/scripts/i18n/generate_locales.py (audit or "
            "translate run). Do not hand-edit; the UI language picker badges any "
            "locale below 100% from coveragePct. English is the source and is "
            "always 100%."
        ),
        "locales": dict(sorted(locales.items())),
    }
    write_json(path, payload)
    # Keep the README coverage table in step with the JSON it is generated from,
    # so it never goes stale between runs. A failure here (README missing, markers
    # absent) must not abort a translation run that already paid for its work.
    try:
        coverage_report.update_readme(payload)
    except Exception as exc:  # noqa: BLE001 - README refresh is best-effort
        print(f"[i18n] README coverage block not updated: {exc}", flush=True)


def write_fallback_report(report_path: Path) -> int:
    """Write the per-string fallback report and return its entry count.

    Names every string the primary engine could not translate (served by Google,
    or left English) so the operator can act on each.
    """
    served = fallback_log()
    if not served:
        report_path.parent.mkdir(parents=True, exist_ok=True)
        report_path.write_text("# MT fallback report\n\nNo fallbacks — primary engine translated every string.\n", encoding="utf-8")
        return 0

    lines = ["# MT fallback report", ""]
    google = [(loc, t) for loc, eng, t in served if eng == "google"]
    english = [(loc, t) for loc, eng, t in served if eng == "english"]
    lines.append(f"- Served by Google (Qwen declined): {len(google)}")
    lines.append(f"- Left English (no engine produced a translation): {len(english)}")
    lines.append("")

    def _block(title: str, rows: list[tuple]) -> None:
        if not rows:
            return
        lines.append(f"## {title} ({len(rows)})")
        lines.append("")
        for row in rows:
            loc = row[0]
            text = row[-1]
            preview = text.replace("\n", " ⏎ ")
            if len(preview) > 160:
                preview = preview[:157] + "…"
            extra = f" [{row[1]} tokens]" if len(row) == 3 and isinstance(row[1], int) else ""
            lines.append(f"- `{loc}`{extra}: {preview}")
        lines.append("")

    _block("Left English — fix these first", english)
    _block("Served by Google fallback", google)

    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return len(served)


def _install_sigint() -> None:
    """First Ctrl-C requests a graceful stop (finish current string, flush cache +
    provenance, exit); a second Ctrl-C restores the default handler for an
    immediate abort. Lets the operator cancel a multi-hour run without losing
    work or seeing a traceback."""
    def handler(signum: int, frame: object) -> None:  # noqa: ARG001
        if stop_requested():
            signal.signal(signal.SIGINT, signal.SIG_DFL)
            raise KeyboardInterrupt
        request_stop()
        sys.stderr.write(c(
            "yellow",
            "\n  Stop requested — finishing the current string, saving, then exiting. "
            "Ctrl-C again to force-quit.\n",
        ))
        sys.stderr.flush()
    signal.signal(signal.SIGINT, handler)


def _choose_mode(args_mode: str | None) -> str:
    """Resolve translation mode: explicit --mode, else a TTY menu, else 'gaps'."""
    if args_mode:
        return args_mode
    if not sys.stdin.isatty():
        return "gaps"
    # Blank lines around the menu and before the prompt: without them the menu
    # ran straight into the preceding audit table and the wrapper's header lines,
    # so the whole block read as one crushed wall of text.
    print()
    print(c("bold", "Translation mode:"))
    print()
    print("  [1] Close gaps only (translate untranslated strings)  [default]")
    print("  [2] Close gaps + upgrade low-quality (re-translate Google/English/NLLB -> Qwen)")
    print("  [3] Re-translate everything (force; keeps manual overrides)")
    print("  [4] Audit only — write gaps + low-quality report to file, translate nothing")
    print("  [a] Abort — exit now, translate nothing, change no files")
    print()
    try:
        # Enter (empty input) selects [1] gaps; the default is also stated in the
        # prompt so it is discoverable without reading the menu's "[default]" tag.
        raw = input("  Choose [1/2/3/4/a] (default 1): ").strip().lower()
    except (EOFError, KeyboardInterrupt):
        # Treat an EOF/Ctrl-C at the prompt as an abort, not a silent default run.
        raw = "a"
    return {"1": "gaps", "2": "upgrade", "3": "all", "4": "audit", "a": "abort"}.get(raw, "gaps")


def _print_manual_problems() -> None:
    """List manual overrides that were not written, or fail the value checks.

    They are never replaced automatically, so these lists are the only prompt for
    the operator to fix them with --set or remove them with --unset.
    """
    sections = (
        ("red", manual_blocked(), "manual override(s) NOT written to the catalogs "
         "(they get the dictionary entry, the shipped value or English)"),
        ("yellow", manual_problems(), "manual override(s) written as set despite failing checks"),
    )
    for color, found, title in sections:
        if not found:
            continue
        print()
        print(c(color, f"  {len(found)} {title}:"))
        for locale, english, reason in found:
            # ascii() keeps a cp1252 console from crashing on non-Latin text.
            print(f"    [{locale}] {ascii(english[:60])}: {reason}")


def _manual_english(cache: dict[str, str], locale: str, texts: list[str]) -> set[str]:
    """Sources the operator deliberately set to the English text itself.

    Output equal to English otherwise reads as "untranslated", so these must be
    excused from shipped-value retention, the regression guard and the gap count.
    """
    return {s for s in texts if shippable_manual(cache, locale, s) == s}


def _report_set(root: Path, locale: str, english: str, translation: str) -> None:
    """Say at --set time everything that stops the value appearing as typed."""
    blocked = manual_block_reason(english, translation)
    if blocked:
        print(c("red", f"  WARNING: {blocked}. The value is stored but will NOT be written "
                       "to any catalog. Fix it and run --set again."))
    else:
        problem = _cache_value_problem(english, translation)
        if problem:
            print(c("yellow", f"  warning: {problem} (written to the catalogs as set)"))
    # A mistyped English string stores an override that no catalog ever reads.
    if english not in _source_strings(root):
        print(c("red", f"  WARNING: that is not a current English source string, so the "
                       f"override will not appear in the {locale} catalogs."))


def _source_strings(root: Path) -> list[str]:
    """All unique English source strings (package.nls + runtime en.json)."""
    unique: set[str] = set()
    collect_unique_strings(read_json(root / "package.nls.json"), unique)
    collect_unique_strings(read_json(root / "src" / "i18n" / "locales" / "en.json"), unique)
    return sorted(unique)


def _persist(cache: dict[str, str]) -> None:
    """Save value cache + provenance; a refused save exits via the rescue files."""
    with rescue_on_refusal(cache):
        save_mt_cache(cache)
        save_provenance()


def _run_key_command(args: argparse.Namespace, root: Path) -> int:
    """Handle --show / --set / --unset. Operates on the cache + provenance files
    only — no translation run. Returns an exit code."""
    cache = load_mt_cache()
    load_provenance()

    if args.set:
        locale, english, translation = args.set
        # The copy is overwritten from English, so an override could never show.
        if locale in english_manifest_locales(root):
            print(c("red", f"  {locale}: manifest is intentionally English; nothing stored"))
            return 1
        cache_set(cache, locale, english, translation)
        _persist(cache)
        print(c("green", f"  set [{locale}] {english!r} -> {translation!r} (manual)"))
        # Stored as written either way; say now what a run would report later.
        _report_set(root, locale, english, translation)
        return 0

    if args.unset:
        locale, english = args.unset
        existed = cache_unset(cache, locale, english)
        # Nothing removed means nothing to persist: rewriting both files for a
        # no-op unset only exposed them to a needless overwrite.
        if existed:
            _persist(cache)
        print(c("green" if existed else "yellow",
                f"  {'removed' if existed else 'no cached entry'}: [{locale}] {english!r}"))
        return 0

    # --show LOCALE [FILTER]
    locale = args.show[0]
    needle = args.show[1] if len(args.show) > 1 else None
    rows = 0
    for english in _source_strings(root):
        if needle and needle.lower() not in english.lower():
            continue
        # A manual value wins from any engine keyspace, so show that one.
        value, prov = manual_value(cache, locale, english), "manual"
        if value is None:
            value, prov = cache_lookup(cache, locale, english)
        if value is None:
            continue
        print(f"  [{prov or '?'}] {english[:48]!r} -> {value[:60]!r}")
        rows += 1
    print(c("bold", f"  {rows} cached entr{'y' if rows == 1 else 'ies'} for {locale}"
                    + (f" matching {needle!r}" if needle else "")))
    return 0


@dataclass
class CatalogReport:
    """Findings from reading the shipped locale catalogs.

    Kept separate from LocaleStats.missing (dictionary/cache gaps) because each
    class needs a different remedy and counting them together double-counted a
    key that was both absent and untranslated.
    """

    absent: dict[str, int]    # locale -> keys absent from its catalogs
    garbage: dict[str, int]   # locale -> corrupted strings (leaks, loops, scripts)
    stale: int                # dictionaries.py entries with no English source
    extra: int                # keys in a catalog that English no longer has
    # locale -> English source strings behind the absent/garbage keys, so coverage
    # can be counted in the same unit as the dictionary/cache gaps.
    defects: dict[str, set[str]] = field(default_factory=dict)


# Cap on per-locale / stale lines printed so a mass failure stays readable.
_GATE_LIST_LIMIT = 20


def _catalog_gate(
    locales: list[str],
    sorted_unique: list[str],
    root: Path,
    translations: dict[str, dict[str, str]] | None = None,
) -> CatalogReport:
    """Inspect the shipped locale catalogs themselves and return a CatalogReport.

    The dictionary/cache-based stats never open the catalogs, so a key absent
    from a locale JSON (or a leaked prompt / decoder loop inside one) passed
    the gate. Absent keys and garbage are gate-relevant; stale dictionary
    entries are gated only by --fail-on-stale; extra keys and hand text with no
    dictionary backing are warnings. *translations* is injectable for tests.
    Prints nothing when there are no findings.
    """
    table = TRANSLATIONS if translations is None else translations
    absent: dict[str, int] = {}
    garbage: dict[str, int] = {}
    extra_total = 0
    unbacked: dict[str, list[str]] = {}
    defects: dict[str, set[str]] = {}

    def note_defects(locale: str, en_tree: object, keys: list[str]) -> None:
        """Remember the English text behind each defective key of *locale*."""
        en_flat = flatten(en_tree)
        defects.setdefault(locale, set()).update(
            en_flat[k] for k in keys if isinstance(en_flat.get(k), str) and en_flat[k]
        )

    for locale in locales:
        for en_path, loc_path in catalog_paths(root, locale):
            if not loc_path.exists():
                # An absent catalog file means every key is missing.
                print(c("yellow", f"  catalog file missing: {loc_path.name}"))
                en_tree = read_json(en_path)
                keys = find_missing_keys(en_tree, {})
                absent[locale] = absent.get(locale, 0) + len(keys)
                note_defects(locale, en_tree, keys)
                continue
            en_tree, loc_tree = read_json(en_path), read_json(loc_path)
            keys = find_missing_keys(en_tree, loc_tree)
            note_defects(locale, en_tree, keys)
            if keys:
                absent[locale] = absent.get(locale, 0) + len(keys)
                print(c("yellow", f"  {loc_path.name}: {len(keys)} key(s) absent, e.g. {keys[:3]}"))
            for key, reason, value in scan_catalog(locale, loc_tree, en_tree):
                garbage[locale] = garbage.get(locale, 0) + 1
                note_defects(locale, en_tree, [key])
                print(c("yellow", f"  {loc_path.name}: {key}: {reason}: {value[:60]!r}"))
            extras = find_extra_keys(en_tree, loc_tree)
            extra_total += len(extras)
            if extras:
                print(c("gray", f"  warning: {loc_path.name}: {len(extras)} key(s) not in English, e.g. {extras[:3]}"))
            unbacked.setdefault(locale, []).extend(
                f"{loc_path.name}:{k}"
                for k in find_unbacked_values(en_tree, loc_tree, table.get(locale, {}))
            )
    stale = find_stale_dictionary_entries(table, sorted_unique)
    for locale, en_key in stale[:_GATE_LIST_LIMIT]:
        print(c("yellow", f"  stale dictionary entry [{locale}]: {en_key!r}"))
    if len(stale) > _GATE_LIST_LIMIT:
        print(c("yellow", f"  ... and {len(stale) - _GATE_LIST_LIMIT} more stale dictionary entries"))
    for locale, keys in unbacked.items():
        if not keys:
            continue
        print(c("gray", f"  warning [{locale}]: {len(keys)} catalog value(s) differ from English but "
                        "have no dictionaries.py entry (a regeneration could overwrite them):"))
        for k in keys[:_GATE_LIST_LIMIT]:
            print(c("gray", f"    {k}"))
        if len(keys) > _GATE_LIST_LIMIT:
            print(c("gray", f"    ... and {len(keys) - _GATE_LIST_LIMIT} more"))
    return CatalogReport(absent, garbage, len(stale), extra_total, defects)


def _fold_catalog_into_stats(
    stats_by_locale: dict[str, LocaleStats],
    report: CatalogReport,
    missing_by_locale: dict[str, list[str]],
) -> dict[str, LocaleStats]:
    """Coverage-only view of the stats that also charges catalog defects.

    write_coverage_json feeds the picker badges and README table; without this
    a locale with absent keys or garbage in its catalog still read 100%. The
    gate keeps the raw counters separate (see _gate_exit); this adjusted copy is
    only for coverage. A string that is both a dictionary/cache gap and a catalog
    defect counts once: adding the two counters reported 19 missing for locales
    whose catalogs lacked 9 keys.
    """
    out: dict[str, LocaleStats] = {}
    for locale, s in stats_by_locale.items():
        # Only strings not already counted as gaps change the numbers.
        added = report.defects.get(locale, set()) - set(missing_by_locale.get(locale, []))
        # A defective string already counted as skipped leaves that column, not
        # "translated": it was never in "translated" to begin with.
        from_skipped = added & s.skipped_texts
        out[locale] = LocaleStats(
            total=s.total,
            translated=max(0, s.translated - (len(added) - len(from_skipped))),
            skipped=s.skipped - len(from_skipped),
            missing=s.missing + len(added),
            skipped_texts=s.skipped_texts - from_skipped,
        )
    return out


def _gate_exit(
    stats_by_locale: dict[str, LocaleStats],
    report: CatalogReport,
    *,
    fail_on_missing: bool,
    fail_on_stale: bool,
) -> int:
    """Shared publish-gate decision for audit and normal modes (same order in both).

    Three independent counters, each with its own remedy, so nothing is counted
    twice and the operator knows which fix applies:
      1. dictionary gaps (stats.missing)  -> add dictionaries.py entries
      2. absent catalog keys              -> regenerate / restore the catalog
      3. garbage catalog strings          -> fix or retranslate the value
    Stale-dictionary failure is checked after them, in both modes.
    """
    gaps = sum(s.missing for s in stats_by_locale.values())
    absent = sum(report.absent.values())
    garbage = sum(report.garbage.values())
    if fail_on_missing and (gaps or absent or garbage):
        print()
        if gaps:
            print(c("red", f"  Coverage gate FAILED: {gaps} missing translation(s). Add curated "
                           "entries to dictionaries.py (COGNATES for words identical in specific "
                           "languages, DO_NOT_TRANSLATE for technical keywords) and re-audit."),
                  file=sys.stderr)
        if absent:
            print(c("red", f"  Catalog gate FAILED: {absent} key(s) absent from locale catalogs. "
                           "Regenerate the catalogs (or restore the keys) and commit them."),
                  file=sys.stderr)
        if garbage:
            print(c("red", f"  Garbage gate FAILED: {garbage} corrupted catalog string(s) (leaked "
                           "prompt, repeated loop or wrong script). Fix or retranslate those "
                           "values; dictionaries.py entries do not repair them."),
                  file=sys.stderr)
        return 1
    if fail_on_stale and report.stale > 0:
        print(c("red", f"  Stale gate FAILED: {report.stale} dictionary entr(ies) with no "
                       "matching English source."), file=sys.stderr)
        return 1
    return 0


def _run_audit(
    locales: list[str],
    sorted_unique: list[str],
    mt_cache: dict[str, str],
    root: Path,
    *,
    fail_on_missing: bool = False,
    fail_on_stale: bool = False,
    translations: dict[str, dict[str, str]] | None = None,
) -> int:
    """Audit-only path: report translation gaps and low-quality (upgrade) entries
    WITHOUT translating, pruning, or writing any locale file. Reads the curated
    dictionaries + existing MT cache only — zero network calls — so it is safe to
    run anytime to preview what a gaps/upgrade run would change.

    With *fail_on_missing* (the publish pipeline's coverage gate) the exit code is
    non-zero when any gap remains, so the gate can prompt the operator without the
    audit ever translating anything itself.
    """
    print(
        f"[{c('blue', 'i18n')}] mode: {c('cyan', 'audit only')} "
        "(no translation, no files changed)",
        flush=True,
    )
    stats_by_locale: dict[str, LocaleStats] = {}
    missing_by_locale: dict[str, list[str]] = {}
    low_quality_by_locale: dict[str, list[str]] = {}
    for locale in locales:
        dict_table = (TRANSLATIONS if translations is None else translations).get(locale, {})
        # Build the mapping from dictionary + cache ONLY (never machine_translate),
        # so the audit makes no network calls. compute_stats then reads a gap as
        # "output still equals the English source".
        mapping: dict[str, str] = {}
        english_by_choice = _manual_english(mt_cache, locale, sorted_unique)
        for src in sorted_unique:
            # Same precedence as a real run: override, dictionary, cache.
            manual = shippable_manual(mt_cache, locale, src)
            if manual is not None:
                mapping[src] = manual
                continue
            if src and src in dict_table:
                mapping[src] = dict_table[src]
                continue
            # Engine-agnostic: probes all engine keyspaces (qwen, nllb, google)
            # so coverage does not depend on which engine is currently available.
            # A blocked override is never replaced by a machine value.
            blocked = manual_value(mt_cache, locale, src) is not None
            value = None if blocked else cache_lookup_any(mt_cache, locale, src)[0]
            mapping[src] = value if value is not None else src
        passthroughs = {**dict_table, **{s: s for s in english_by_choice}}
        stats, missing = compute_stats(mapping, passthroughs)
        stats_by_locale[locale] = stats
        missing_by_locale[locale] = missing
        # audit_only=True prevents the engine-availability probe that would
        # otherwise self-provision Ollama — audit must be read-only.
        low_quality_by_locale[locale] = low_quality_entries(
            mt_cache, locale, sorted_unique, dict_table, audit_only=True
        )
        lq = len(low_quality_by_locale[locale])
        miss_tag = (
            c("green", "ok") if stats.missing == 0 else c("yellow", f"{stats.missing} missing")
        )
        lq_tag = c("gray", "0 low-quality") if lq == 0 else c("yellow", f"{lq} low-quality")
        print(f"[{c('blue', 'i18n')}] {c('cyan', locale)}: {miss_tag}, {lq_tag}", flush=True)

    print_summary(stats_by_locale)
    print_missing_samples(missing_by_locale)
    report_path = timestamped_report_path(root, "i18n_translation_audit.md")
    write_audit_report(stats_by_locale, missing_by_locale, report_path, low_quality_by_locale)
    # Read the catalogs BEFORE writing coverage so the picker badges / README
    # reflect absent keys and garbage too (previously they claimed 100% while
    # corrupted text shipped).
    report = _catalog_gate(locales, sorted_unique, root, translations)
    write_coverage_json(_fold_catalog_into_stats(stats_by_locale, report, missing_by_locale), root)
    total_missing = sum(s.missing for s in stats_by_locale.values())
    total_lq = sum(len(v) for v in low_quality_by_locale.values())
    print()
    print(c("bold", f"  Audit log ({total_missing} gaps, {sum(report.absent.values())} absent keys, "
                    f"{sum(report.garbage.values())} garbage, {total_lq} low-quality):"))
    print(f"    {c('blue', str(report_path))}")
    print(c("gray", "    Sections: low-quality -> cross-locale rollup -> paste-ready stubs -> per-locale lists."))
    _print_manual_problems()

    # Coverage gate (publish only): a non-zero exit lets the caller prompt the
    # operator. The audit still translated nothing.
    return _gate_exit(stats_by_locale, report,
                      fail_on_missing=fail_on_missing, fail_on_stale=fail_on_stale)


# Non-TTY cadence: how many strings between plain progress lines when stdout is
# piped (CI, log capture), where a carriage-return animation would corrupt the
# captured log. Kept independent of mt_fallback's internal checkpoint constant so
# the two can be tuned separately.
_PROGRESS_LOG_EVERY = 25


def _fmt_duration(seconds: float) -> str:
    """Compact ``mm:ss`` (or ``h:mm:ss`` past an hour) for an ETA/elapsed value.

    Returns ``--:--`` for a nonpositive or NaN input so an unknown ETA (rate not
    yet established, division by zero) renders as a placeholder rather than ``0:00``,
    which would falsely read as "done".
    """
    if seconds <= 0 or seconds != seconds:  # nonpositive, or NaN (x != x)
        return "--:--"
    total = int(seconds)
    hours, rem = divmod(total, 3600)
    minutes, secs = divmod(rem, 60)
    if hours:
        return f"{hours:d}:{minutes:02d}:{secs:02d}"
    return f"{minutes:02d}:{secs:02d}"


class _TranslationProgress:
    """Live per-locale throughput + ETA reporter, driven by the prefetch loop.

    The MT phase is otherwise silent for minutes, so
    a 1000+ string locale shows nothing between "translating N strings" and the
    final "wrote" line. This redraws one carriage-return line with words-per-minute
    and a remaining-time estimate so the operator can see the run is alive and how
    long it has left.

    Output goes to stdout because that is the handle term_color enabled Windows VT
    processing on (so ``\\r`` and the clear-to-EOL escape render), and it keeps the
    bar consistent with the surrounding ``[i18n]`` lines. On a non-TTY stdout (CI /
    piped capture) it emits a plain newline-terminated line every
    ``_PROGRESS_LOG_EVERY`` strings instead, so the animation never corrupts a log.

    ETA extrapolates from elapsed time and the fraction of strings done rather than
    the word rate: word counts per string vary wildly (a 2-word label vs a 60-word
    paragraph), which would make a word-rate ETA jump around. Words-per-minute is
    still reported from the word tally, since that is the operator-requested metric.
    """

    _BAR_WIDTH = 24

    def __init__(self, locale: str) -> None:
        self._locale = locale
        self._words = 0
        self._start = time.monotonic()
        self._last_render = 0.0
        # Color/VT was enabled against stdout, so gate the animation on the same
        # handle; a piped stdout falls back to plain checkpoint lines.
        self._tty = sys.stdout.isatty()

    def __call__(self, done: int, total: int, source: str) -> None:
        self._words += len(source.split())
        now = time.monotonic()
        final = done >= total
        if self._tty:
            # Throttle redraws so a fast Google run (~5/s) doesn't thrash the line;
            # always draw the final frame so the completed bar is left on screen.
            if not final and (now - self._last_render) < 0.2:
                return
        elif not final and done % _PROGRESS_LOG_EVERY != 0:
            # Non-TTY: only at checkpoints and on the last string.
            return
        self._last_render = now

        elapsed = now - self._start
        wpm = (self._words / elapsed * 60.0) if elapsed > 0 else 0.0
        rate = (done / elapsed) if elapsed > 0 else 0.0
        eta = ((total - done) / rate) if rate > 0 else 0.0

        line = (
            f"  {c('cyan', self._locale)} {self._bar(done, total)} "
            f"{done}/{total}  {c('gray', f'{wpm:,.0f} wpm')}  "
            f"{c('gray', f'ETA {_fmt_duration(eta)}')}"
        )
        if self._tty:
            # \r returns to column 0; \033[K clears to EOL so a shorter later line
            # (fewer digits, smaller ETA) can't leave stale trailing characters.
            sys.stdout.write("\r" + line + "\033[K")
            if final:
                sys.stdout.write("\n")
        else:
            sys.stdout.write(line + "\n")
        sys.stdout.flush()

    def _bar(self, done: int, total: int) -> str:
        if total <= 0:
            return "[" + " " * self._BAR_WIDTH + "]"
        filled = min(self._BAR_WIDTH, int(self._BAR_WIDTH * done / total))
        return "[" + "#" * filled + "-" * (self._BAR_WIDTH - filled) + "]"


def find_english_regressions(
    en_tree: object, old_tree: object, new_tree: object,
    deliberate: set[str] | frozenset[str] = frozenset(),
) -> list[str]:
    """Return key paths where ``new_tree`` would replace an existing non-English
    translation in ``old_tree`` with the English source string from ``en_tree``.

    English strings in *deliberate* are meant to be written as English (operator
    override, do-not-translate, dictionary pin, or a defective shipped value
    being replaced) and are not regressions.

    A blank old value is a hard failure, not a translation, so English may
    replace it."""
    found: list[str] = []

    def walk(en: object, old: object, new: object, path: str) -> None:
        if isinstance(en, dict):
            for k, v in en.items():
                walk(v, old.get(k) if isinstance(old, dict) else None,
                     new.get(k) if isinstance(new, dict) else None, f"{path}.{k}" if path else k)
        elif isinstance(en, str):
            if (isinstance(old, str) and isinstance(new, str)
                    # strip(): existing_translations skips blanks, so they never
                    # reach *deliberate* and used to abort the locale here.
                    and old.strip() and old != en and new == en and en not in deliberate):
                found.append(path)

    walk(en_tree, old_tree, new_tree, "")
    return found


def existing_translations(
    en_tree: object, old_tree: object,
    acceptable: Callable[[str, str], bool] | None = None,
) -> dict[str, str]:
    """Map English source string -> the non-English value already shipped for it.

    Used to keep a good shipped translation when a (re-)translation attempt fails
    and the engine falls back to English: without it, one failed Qwen call on a
    pruned short label ("Mobile", "Web") trips the english-overwrite guard and
    aborts the whole locale run. First shipped value per source string wins.

    *acceptable* (english, shipped) filters out values not worth keeping, so a
    defective first value does not hide a good one under a later key."""
    found: dict[str, str] = {}

    def walk(en: object, old: object) -> None:
        if isinstance(en, dict):
            for k, v in en.items():
                walk(v, old.get(k) if isinstance(old, dict) else None)
        elif isinstance(en, str) and isinstance(old, str) and old != en and old.strip():
            if acceptable is None or acceptable(en, old):
                found.setdefault(en, old)

    walk(en_tree, old_tree)
    return found


def _shipped_values(
    en_tree: object, path: Path,
    acceptable: Callable[[str, str], bool] | None = None,
) -> dict[str, str]:
    """existing_translations() for one shipped locale file; {} if absent/unreadable."""
    if not path.exists():
        return {}
    try:
        old_tree = read_json(path)
    except Exception:  # unreadable existing file: nothing to keep
        return {}
    # Outside the try: a bug in *acceptable* must surface, not empty the result.
    return existing_translations(en_tree, old_tree, acceptable)


def _is_pure_dnt_term(source: str) -> bool:
    """True when *source* is only do-not-translate term(s) plus separators.

    Its correct translation is the English itself, so output equal to English is
    a result, not a failure. Narrower than should_skip_machine_translate on
    purpose: other skipped strings ("L{line}") may carry a real hand translation.
    """
    rest = strip_terms(source)
    # rest == source means no term was present (plain punctuation is not a term).
    return rest != source and re.fullmatch(r"[\s·—…▶↪]*", rest) is not None


def _retain_shipped(
    locale: str,
    mapping: dict[str, str],
    english_by_choice: set[str],
    catalogs: list[tuple[object, Path]],
) -> set[str]:
    """Restore shipped translations into *mapping* where translation failed.

    Output equal to English means either "the engine failed" or "English is the
    answer". Restoring in the second case brought a bad shipped value (a
    translated "Daemon") back on every run. A shipped value is therefore never
    restored when English is intended (manual override, dictionary entry equal to
    the source, do-not-translate term) or when it fails the hard checks.

    *catalogs* is (English tree, shipped locale file) pairs. Returns the sources
    allowed to replace a shipped value with English, for the overwrite guard,
    which would otherwise abort the locale on exactly these repairs.
    """
    dict_table = TRANSLATIONS.get(locale, {})
    intended = set(english_by_choice) | {
        s for s, v in mapping.items()
        if v == s and (dict_table.get(s) == s or _is_pure_dnt_term(s))
    }
    blocklist = load_blocklist()

    def passes(english: str, value: str) -> bool:
        # Only unambiguous defects disqualify; soft flags are heuristics.
        return not any(sev == "hard" for sev, _ in detect(english, value, locale, blocklist))

    shipped: set[str] = set()  # sources with any shipped translation
    kept: dict[str, str] = {}  # sources with a shipped translation worth keeping
    for en_tree, path in catalogs:
        shipped |= set(_shipped_values(en_tree, path))
        kept.update(_shipped_values(en_tree, path, passes))
    rejected = shipped - set(kept)

    for source, value in list(mapping.items()):
        if value == source and source in kept and source not in intended:
            mapping[source] = kept[source]
    # Named so that a shipped translation never turns into English silently.
    dropped = sorted(s for s in rejected - intended if mapping.get(s) == s)
    if dropped:
        # ascii() keeps a cp1252 console from crashing on non-Latin text.
        print(c("yellow", f"  {locale}: {len(dropped)} defective shipped value(s) not kept; "
                          f"writing English, e.g. {ascii(dropped[:3])}"))
    return intended | rejected


def _guard_english_overwrite(
    locale: str, en_tree: object, path: Path, new_tree: object,
    deliberate: set[str] | frozenset[str] = frozenset(),
) -> list[str]:
    if not path.exists():
        return []
    try:
        old_tree = read_json(path)
    except Exception:  # unreadable existing file: nothing to protect
        return []
    return find_english_regressions(en_tree, old_tree, new_tree, deliberate)


def main() -> int:
    args = parse_args()

    root = Path(__file__).resolve().parents[2]

    # Pure file copy: returns before the cache or any engine is touched.
    if args.sync_english:
        _sync_english(root)
        return 0

    # Key-management subcommands operate on the cache only — no translation run.
    if args.show or args.set or args.unset:
        return _run_key_command(args, root)

    locales = split_locales(args.locales)
    if not locales:
        print(c("red", "No locales provided."))
        return 1
    locales = _translation_locales(locales, root)
    if not locales:
        # Only English-copy locales were named: refresh them (audit writes nothing).
        if args.mode != "audit":
            _sync_english(root)
        return 0

    # Graceful Ctrl-C + persistent provenance for the translation run.
    _install_sigint()
    load_provenance()

    # Load the source strings + cache BEFORE the menu so the pre-menu audit and
    # the translation run share one read (moved up from after _choose_mode).
    package_en_path = root / "package.nls.json"
    runtime_en_path = root / "src" / "i18n" / "locales" / "en.json"

    package_en = read_json(package_en_path)
    runtime_en = read_json(runtime_en_path)

    mt_cache = load_mt_cache()
    unique_en: set[str] = set()
    collect_unique_strings(package_en, unique_en)
    collect_unique_strings(runtime_en, unique_en)
    sorted_unique = sorted(unique_en)

    # Structural check: detect dictionary entries placed under the wrong locale
    # section (e.g., an edit tool matching an ambiguous anchor and inserting into
    # the neighboring locale's block).
    misroutes = _check_dictionary_locale_integrity()
    if misroutes:
        print(
            c("red", "  Dictionary integrity gate FAILED: fix the misrouted entries "
                     "in dictionaries.py before continuing."),
            file=sys.stderr,
        )
        return 1

    # Early warning: curated dictionary keys that no longer match any English
    # source string — the translation silently stops being used and MT takes over.
    drift_orphans = _check_dictionary_drift(unique_en)
    if args.fail_on_drift and drift_orphans:
        print(
            c("red", f"  Dictionary drift gate FAILED: {len(drift_orphans)} orphaned "
                     "key(s). Update dictionaries.py to match the current en.json / "
                     "package.nls.json wording, then re-run."),
            file=sys.stderr,
        )
        return 1

    # Warn when COGNATES keys no longer match any English source string — same
    # drift hazard as curated dictionary entries.
    cognate_orphans = _check_cognate_drift(unique_en)
    if args.fail_on_drift and cognate_orphans:
        print(
            c("red", f"  COGNATES drift gate FAILED: {len(cognate_orphans)} orphaned "
                     "key(s). Update COGNATES in dictionaries.py to match the current "
                     "en.json wording, then re-run."),
            file=sys.stderr,
        )
        return 1

    # Warn (or error with --strict-dnt) if a DO_NOT_TRANSLATE keyword appears
    # embedded in a longer source string — the passthrough is exact-match only,
    # but the collision suggests the keyword may need real translation.
    dnt_collisions = _check_dnt_collisions(unique_en)
    if dnt_collisions and getattr(args, "strict_dnt", False):
        print(
            c("red", f"  ✗ --strict-dnt: {len(dnt_collisions)} collision(s) "
                      "treated as errors. Fix the DO_NOT_TRANSLATE list or the "
                      "source strings before publishing."),
            file=sys.stderr,
        )
        return 1

    # Deep COGNATES validation: conflict and redundancy checks.
    if args.check_cognates:
        cognate_issues = _validate_cognates()
        if cognate_issues:
            print(
                c("red", f"  --check-cognates: {len(cognate_issues)} issue(s) found. "
                          "Fix COGNATES in dictionaries.py before publishing."),
                file=sys.stderr,
            )
            return 1
        if not cognate_orphans:
            print(c("green", "  ✓ COGNATES: all entries valid, no conflicts."))

    # Interactive launches preview the current gap/low-quality state with a
    # read-only audit BEFORE the menu, so the mode choice is informed by what is
    # actually missing. Skipped when --mode is explicit or stdout is piped (CI),
    # where the audit would only add noise and an extra report write.
    if args.mode is None and sys.stdin.isatty():
        _run_audit(locales, sorted_unique, mt_cache, root)

    mode = _choose_mode(args.mode)

    if mode == "abort":
        # Interactive escape hatch ([a] at the menu): nothing translated, no cache
        # pruned, no locale file rewritten. Exit 0 — an abort is not a failure.
        print(c("yellow", "  Aborted — nothing translated, no files changed."))
        return 0

    if mode == "audit":
        # Read-only path: report gaps + low-quality entries to file and exit
        # before any MT engine is touched. Honors --fail-on-missing so the publish
        # coverage gate can run an audit (never a translation) and still gate.
        return _run_audit(
            locales, sorted_unique, mt_cache, root,
            fail_on_missing=args.fail_on_missing, fail_on_stale=args.fail_on_stale,
        )

    # Every writing run refreshes the English copies along with the catalogs.
    _sync_english(root)

    # The engine-availability announcement is deferred to the first locale with
    # actual pending work (below) — describe_engine_availability() calls
    # qwen_model_available(), which self-provisions Ollama (starts the daemon,
    # pulls a multi-GB model on first use). Printing it here unconditionally
    # meant a fully-cached run (nothing left to translate) paid that cost anyway.
    engine_announced = False
    vram_reported = False
    mode_label = {
        "gaps": "gaps only", "upgrade": "gaps + upgrade low-quality to Qwen",
        "all": "force re-translate all",
    }[mode]
    print(f"[{c('blue', 'i18n')}] mode: {c('cyan', mode_label)}  (Ctrl-C to stop gracefully)", flush=True)

    # Fresh engine tally + over-gate input log so the report reflects only this run.
    reset_engine_stats()
    try:
        import qwen_engine
        qwen_engine.reset_run_state()
    except ImportError:
        pass
    stats_by_locale: dict[str, LocaleStats] = {}
    missing_by_locale: dict[str, list[str]] = {}
    interrupted_locale: str | None = None

    try:
        for locale in locales:
            # Cooperative stop: a graceful Ctrl-C breaks here between locales (and
            # prefetch breaks between strings), so the partial cache already saved
            # is consistent and the run resumes cleanly next time.
            if stop_requested():
                break
            dict_table = TRANSLATIONS.get(locale, {})
            # Apply the chosen mode by pruning the cache before counting gaps:
            # 'upgrade' drops low-quality (Google/English/NLLB) entries so Qwen redoes
            # them; 'all' drops everything except manual overrides. 'gaps' prunes
            # nothing. Each pruned entry becomes a gap the prefetch below refills.
            if mode == "upgrade":
                n = prune_low_quality(mt_cache, locale, sorted_unique, dict_table)
                if n:
                    print(f"[{c('blue', 'i18n')}] {c('cyan', locale)}: upgrade -> cleared "
                          f"{n} low-quality entr{'y' if n == 1 else 'ies'} for re-translation", flush=True)
            elif mode == "all":
                n = prune_all(mt_cache, locale, sorted_unique, dict_table)
                if n:
                    print(f"[{c('blue', 'i18n')}] {c('cyan', locale)}: force -> cleared "
                          f"{n} entr{'y' if n == 1 else 'ies'} for re-translation", flush=True)
            # Always (every mode): drop cached translations with an unambiguous
            # defect (leaked sentinels, prompt echo, wrong script, hallucinated
            # length, placeholder drift, blocklisted terms) so they are refilled as
            # gaps instead of shipping. Manual overrides are never touched.
            n_bad = prune_bad_cache_entries(mt_cache, locale, sorted_unique, dict_table)
            if n_bad:
                print(f"[{c('blue', 'i18n')}] {c('cyan', locale)}: cleared {n_bad} "
                      f"defective translation{'' if n_bad == 1 else 's'} for re-translation", flush=True)
            pending = count_pending_translations(
                locale, sorted_unique, cache=mt_cache, dict_table=dict_table
            )
            # ``prefetch`` is just the MT phase — explicit count tells the user
            # how many network calls are about to happen (or none, if all cached).
            if pending == 0:
                phase = c("gray", "all cached, mapping…")
            else:
                if not engine_announced:
                    print(f"[{c('blue', 'i18n')}] {describe_engine_availability()}", flush=True)
                    engine_announced = True
                engine = active_engine_name(locale)
                # Once per run, after the model is loaded so its VRAM is counted:
                # show who else holds VRAM and how to free it (report only).
                if engine == "qwen" and not vram_reported:
                    print_vram_report()
                    vram_reported = True
                engine_label = {"qwen": "Qwen", "google": "Google"}.get(engine or "", "MT")
                phase = c("gray", f"translating {pending} new strings via {engine_label}…")
            print(f"[{c('blue', 'i18n')}] {c('cyan', locale)}: {phase}", flush=True)

            # Live words-per-minute + ETA bar for the otherwise-silent MT phase.
            # Only when there is real work to translate; an all-cached locale
            # (pending == 0) prints nothing extra.
            progress = _TranslationProgress(locale) if pending else None
            # Prefetch checkpoints to disk, so a save can be refused mid-locale.
            with rescue_on_refusal(mt_cache):
                prefetch_machine_translations(
                    locale,
                    sorted_unique,
                    cache=mt_cache,
                    dict_table=dict_table,
                    progress=progress,
                )
            # Engine mix for the strings this run actually translated.
            mix = engine_stats_for(locale)
            real = {k: v for k, v in mix.items() if k != "cached"}
            if real:
                parts = ", ".join(f"{k}:{v}" for k, v in sorted(real.items()))
                print(f"[{c('blue', 'i18n')}] {c('cyan', locale)}: engines -> {parts}", flush=True)

            # Prefetch above already attempted every pending string; mapping must
            # only read its results, not re-run failed strings through Qwen+Google.
            translator = HybridTranslator(locale, mt_cache, cache_only=True)
            # One ``translate_text`` per distinct English string (MT + cache), not per JSON leaf.
            mapping = {s: translator.translate_text(s) for s in sorted_unique}

            package_out_path = root / f"package.nls.{locale}.json"
            runtime_out_path = root / "src" / "i18n" / "locales" / f"{locale}.json"

            # A string whose retranslation failed comes back as English. Keep the
            # shipped translation for it (the guard below would otherwise abort
            # the locale), unless English is intended or the shipped value is bad.
            english_by_choice = _manual_english(mt_cache, locale, sorted_unique)
            english_ok = _retain_shipped(
                locale, mapping, english_by_choice,
                [(package_en, package_out_path), (runtime_en, runtime_out_path)],
            )
            package_out = apply_string_map(package_en, mapping)
            runtime_out = apply_string_map(runtime_en, mapping)

            # Persist the cache BEFORE the english-regression guard: the guard can
            # abort the locale (return 1) and previously that discarded every
            # translation made since the last periodic checkpoint, so a 319-string
            # Qwen run with 4 unrelated failures re-paid for all 319 on the retry.
            # The cache holds only engine output, so saving it here is always safe.
            _persist(mt_cache)

            if not getattr(args, "allow_english_fallback", False):
                regressions = (
                    _guard_english_overwrite(
                        locale, package_en, package_out_path, package_out, english_ok)
                    + _guard_english_overwrite(
                        locale, runtime_en, runtime_out_path, runtime_out, english_ok)
                )
                if regressions:
                    print(c("red", (
                        f"  ✗ {locale}: aborting — {len(regressions)} existing translation(s) "
                        "would be overwritten with English (no machine translation engine "
                        "produced a result; check SAROPA_I18N_MACHINE_TRANSLATE / "
                        "deep_translator / Qwen / NLLB availability). Examples: "
                        + ", ".join(regressions[:5])
                        + ". Nothing was written for this locale. Fix the engine, or pass "
                        "--allow-english-fallback to overwrite anyway.")), file=sys.stderr)
                    # This exit skips the summary, so report overrides here.
                    _print_manual_problems()
                    return 1
            write_json(package_out_path, package_out)
            write_json(runtime_out_path, runtime_out)

            passthroughs = {**dict_table, **{s: s for s in english_by_choice}}
            stats, missing = compute_stats(mapping, passthroughs)
            stats_by_locale[locale] = stats
            missing_by_locale[locale] = missing
            # Persist after every locale so a Ctrl-C in a later locale cannot
            # discard already-paid-for MT calls. Cheap (two small JSON writes).
            _persist(mt_cache)

            missing_tag = (
                c("green", "ok") if stats.missing == 0 else c("yellow", f"{stats.missing} missing")
            )
            print(
                f"[{c('blue', 'i18n')}] {c('cyan', locale)}: "
                f"{c('green', 'wrote')} {package_out_path.name}, {runtime_out_path.name} "
                f"({stats.translated}/{max(1, stats.total - stats.skipped)} translated, {missing_tag})",
                flush=True,
            )
    except KeyboardInterrupt:
        # Hard abort (second Ctrl-C). Capture which locale was in flight so the
        # user can resume meaningfully; its stats are not in stats_by_locale yet.
        interrupted_locale = locales[len(stats_by_locale)] if len(stats_by_locale) < len(locales) else None
        _persist(mt_cache)

    # Cooperative stop (first Ctrl-C): the loop broke cleanly, no exception. Flush
    # and report the same way as a hard interrupt so the run is resumable.
    if stop_requested() and interrupted_locale is None:
        interrupted_locale = locales[len(stats_by_locale)] if len(stats_by_locale) < len(locales) else None
        _persist(mt_cache)

    if stats_by_locale:
        print_summary(stats_by_locale)
        print_missing_samples(missing_by_locale)
        report_path = timestamped_report_path(root, "i18n_translation_audit.md")
        write_audit_report(stats_by_locale, missing_by_locale, report_path)
        # Refresh the picker's coverage source so newly-completed locales drop
        # their badge and regressed ones gain one, straight from this run's stats.
        # Catalogs were just written; read them back so coverage also charges
        # absent keys / garbage, and reuse the report for the final gate.
        catalog_report = _catalog_gate(locales, sorted_unique, root)
        write_coverage_json(_fold_catalog_into_stats(stats_by_locale, catalog_report, missing_by_locale), root)
        total_missing = sum(s.missing for s in stats_by_locale.values())
        print()
        # Make this line easy to find in the scrollback when scanning for "what to fix".
        print(c("bold", f"  Missing-translations log ({total_missing} entries):"))
        print(f"    {c('blue', str(report_path))}")
        print(c("gray", "    Sections: cross-locale rollup -> paste-ready stubs -> per-locale lists."))

        fb_path = timestamped_report_path(root, "i18n_mt_fallbacks.md")
        fb_count = write_fallback_report(fb_path)
        if fb_count:
            print()
            print(c("bold", f"  MT fallback report ({fb_count} string(s) primary engine did not translate):"))
            print(f"    {c('blue', str(fb_path))}")

    # Outside the stats block: a run interrupted in its first locale still reports.
    _print_manual_problems()

    if interrupted_locale is not None:
        print()
        print(
            c("yellow", f"  Interrupted during '{interrupted_locale}'. "
                       f"MT cache saved; rerun the same command to resume."),
            file=sys.stderr,
        )
        # Standard convention: shells treat 128 + SIGINT(2) = 130 as Ctrl-C exit.
        return 130

    # Coverage gate (publish only): block the release rather than ship English
    # placeholders or corrupted text in a translated bundle. Dev runs omit the
    # flags and always succeed so iterating on English strings is never gated.
    # An empty run (no stats) still reads the catalogs so the gate can't be skipped.
    if not stats_by_locale:
        catalog_report = _catalog_gate(locales, sorted_unique, root)
    return _gate_exit(stats_by_locale, catalog_report,
                      fail_on_missing=args.fail_on_missing, fail_on_stale=args.fail_on_stale)


if __name__ == "__main__":
    raise SystemExit(main())
