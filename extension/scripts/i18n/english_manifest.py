"""Manifest locales that are intentionally English (``english_manifest_locales.json``).

VS Code resolves ``package.nls.<locale>.json`` by trimming the locale at each
``-``, so ``zh-tw`` without its own file shows the Simplified Chinese strings of
``package.nls.zh.json``. Each listed locale gets a copy of ``package.nls.json``
instead. The copies are written and checked here (and checked again by
verify-manifest-nls-keys.mjs); they never go near the MT engines, the cache or
the coverage figures.

The list is read from the extension root passed in, so a fixture root without
the file has no such locales. Stdlib only.
"""
from __future__ import annotations

import json
import shutil
from pathlib import Path

# The real extension root, for callers that have no root of their own.
EXT = Path(__file__).resolve().parents[2]

SYNC_COMMAND = "python extension/scripts/i18n/generate_locales.py --sync-english"


def english_manifest_locales(ext: Path = EXT) -> list[str]:
    """The listed locale codes; empty when *ext* has no list file.

    A list file that exists but cannot be parsed raises: treating it as empty
    would let the generator machine translate these locales.
    """
    path = ext / "scripts" / "i18n" / "english_manifest_locales.json"
    if not path.is_file():
        return []
    return list(json.loads(path.read_text(encoding="utf-8"))["locales"])


def english_manifest_drift(ext: Path = EXT) -> list[str]:
    """File names of the copies that are absent or differ from the English source.

    Compared as parsed JSON, so line-ending conversion on checkout is not drift.
    """
    locales = english_manifest_locales(ext)
    # No listed locales: do not require package.nls.json to exist at all.
    if not locales:
        return []
    source = json.loads((ext / "package.nls.json").read_text(encoding="utf-8"))
    drifted: list[str] = []
    for code in locales:
        copy = ext / f"package.nls.{code}.json"
        try:
            same = json.loads(copy.read_text(encoding="utf-8")) == source
        except (OSError, ValueError):
            # Missing or unreadable is drift too: the sync rewrites it.
            same = False
        if not same:
            drifted.append(copy.name)
    return drifted


def sync_english_manifests(ext: Path = EXT) -> list[str]:
    """Copy ``package.nls.json`` over every drifted copy; returns the names written."""
    drifted = english_manifest_drift(ext)
    for name in drifted:
        shutil.copyfile(ext / "package.nls.json", ext / name)
    return drifted
