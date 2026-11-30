#!/usr/bin/env python3
"""The one report of problems in the committed locale catalogs (CI and publish).

Why this exists: CI checked only the English side, and the only publish check
(``generate_locales.py --mode audit``) reads dictionaries plus the git-ignored MT
cache and differs per machine. 13 locales shipped without 9 keys and nothing
noticed. Every step here reads committed files only, never the MT cache, and
never translates. CI and the publish script both call this file, so the list of
checks lives in one place.

REPORT ONLY (owner decision): findings never block publishing or fail CI. The
exit code is only the signal both callers turn into a warning. Both callers also
run the manifest key check separately, and that one blocks.

Needs Python, Node and ``npm ci`` in extension/ (for the mocha parity test).
Every step runs even after a failure, so one run lists everything to fix.
Exit 0 when all steps pass, 1 otherwise.
"""
from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
EXT = HERE.parent.parent

# Stale entries printed before the list is cut off.
_STALE_LIST_LIMIT = 5


def steps() -> list[tuple[str, list[str]]]:
    """(name, command) pairs, run from the extension root in this order."""
    py = sys.executable
    node = "node"
    # Same heap size as the extension's own npm scripts; tsc runs out without it.
    heap = "--max-old-space-size=8192"
    return [
        ("manifest NLS keys", [node, "scripts/verify-manifest-nls-keys.mjs"]),
        ("l10n keys resolve against en.json", [py, "scripts/check_l10n_keys.py", "--check-params"]),
        ("locale audit (verify_locales)", [py, "scripts/i18n/verify_locales.py"]),
        ("bad translations", [py, "scripts/i18n/bad_translations.py", "--check"]),
        ("locale garbage", [py, "scripts/i18n/check_locale_garbage.py"]),
        ("stale dictionary entries", [py, "scripts/i18n/catalog_gate.py", "--stale"]),
        ("python i18n tests", [py, "-m", "unittest", "discover", "-s", "scripts/i18n/tests"]),
        ("compile extension tests", [node, heap, "node_modules/typescript/bin/tsc",
                                     "-p", "tsconfig.test.json"]),
        ("locale parity (mocha)", [node, "node_modules/mocha/bin/mocha",
                                   "out-test/test/i18n/localeParity.test.js"]),
    ]


def check_stale() -> int:
    """Fail when a curated dictionary entry no longer has an English source.

    Reads dictionaries.py and the two English files only. This is the same
    finding ``--fail-on-stale`` reports in the audit, without the audit's cache
    reads and report/coverage writes.
    """
    # Imported here so the other steps do not depend on the generator loading.
    from dictionaries import TRANSLATIONS
    from json_io import read_json
    from locale_catalog_check import find_stale_dictionary_entries
    from tree_translate import collect_unique_strings

    english: set[str] = set()
    for source in (EXT / "package.nls.json", EXT / "src" / "i18n" / "locales" / "en.json"):
        collect_unique_strings(read_json(source), english)
    stale = find_stale_dictionary_entries(TRANSLATIONS, english)
    for locale, text in stale[:_STALE_LIST_LIMIT]:
        # ascii() keeps a cp1252 console from crashing on non-Latin text.
        print(f"  stale dictionary entry [{locale}]: {ascii(text[:80])}")
    print(f"stale dictionary check: {len(stale)} finding(s)")
    return 1 if stale else 0


def run_steps(todo: list[tuple[str, list[str]]], cwd: Path = EXT) -> list[str]:
    """Run every step and return the names of those that did not pass."""
    # No child may translate, whatever the caller's shell has opted into.
    env = {k: v for k, v in os.environ.items() if k != "SAROPA_I18N_MACHINE_TRANSLATE"}
    # Children print non-Latin text; a cp1252 pipe would crash them instead.
    env["PYTHONIOENCODING"] = "utf-8"
    failed: list[str] = []
    for name, cmd in todo:
        # Flushed so the header lands above the child's own output in CI logs.
        print(f"\n=== {name}", flush=True)
        try:
            code = subprocess.run(cmd, cwd=cwd, env=env, check=False).returncode
        except OSError as exc:
            # A missing tool (no node) must be reported, never silently skipped.
            print(f"  could not run {cmd[0]}: {exc}")
            code = 1
        if code != 0:
            failed.append(name)
    return failed


def main(argv: list[str] | None = None) -> int:
    """Run every check, or only the stale check with ``--stale``."""
    args = sys.argv[1:] if argv is None else argv
    if args == ["--stale"]:
        return check_stale()
    # Without node_modules the compile and parity steps fail with an unhelpful
    # trace, so say why up front. The other checks still run and still report.
    if not (EXT / "node_modules").is_dir():
        print("catalog check: extension/node_modules is missing; run `npm ci` in extension/")
    todo = steps()
    failed = run_steps(todo)
    if failed:
        # "WARNING", not "FAILED": nothing is blocked by this result.
        print(f"\nCATALOG CHECK WARNING: {len(failed)} of {len(todo)} step(s) reported "
              f"findings or could not run: {', '.join(failed)}")
        return 1
    print(f"\nCATALOG CHECK OK: {len(todo)} step(s) passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
